;
; BASIC-DOS NE2000 Driver (NE2000.SYS)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; NE2000.SYS is a character driver named ETH for a Novell NE2000 (or
; compatible) Ethernet adapter, which a DEVICE= line in CONFIG.SYS loads,
; optionally with the adapter's port in hex (eg, "DEVICE=EXT\SYS\NE2000.SYS
; 320"; by default, NE_PORT).  If no adapter answers there, the driver isn't
; installed.  Programs don't open ETH (every request fails); instead, TCP.SYS
; finds the driver in DD_LIST and calls the entries that follow its DDH (see
; ETHX in eth.inc).  The driver doesn't use the adapter's interrupt: TCP.SYS
; polls for frames (ETHX_RECV), and ETHX_SEND waits until the adapter has
; sent the last frame.
;
	include	macros.inc
	include	dev.inc
	include	devapi.inc
	include	eth.inc
	include	ne2000.inc

CODE	segment word public 'CODE'

;
; A character driver named "ETH", whose ETHX entries follow its DDH.
;
ETH	DDH	<-1,-1,DDATTR_COLON+DDATTR_CHAR,offset ne_init,0,2020202020485445h>
	dw	offset eth_addr		; ETHX (see eth.inc)
	dw	offset eth_send
	dw	offset eth_recv
	dw	offset eth_read
	dw	offset eth_done

	DEFWORD	nic_port,NE_PORT	; the adapter's base port
	DEFBYTE	nic_next,NE_RXSTART+1	; the next page to read
	DEFBYTE	nic_frame,0		; the page after the frame being read
nic_mac	db	6 dup (0)		; the adapter's address (from its PROM)

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_req
;
; Driver request: every request (other than INIT; see ne_init) fails, since
; TCP.SYS uses our exports (see ETHX) instead.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	DDP_STATUS = DDERR_UNKCMD error
;
; Modifies:
;	None
;
; Called by:
;	ne_init (sets DDH_REQUEST)
;
DEFPROC	ne_req,far
	mov	es:[bx].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	ret
ENDPROC	ne_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_addr (ETHX_ADDR)
;
; Copies the adapter's address.
;
; Inputs:
;	ES:DI -> 6-byte buffer
;
; Outputs:
;	DI advanced
;
; Modifies:
;	DI
;
; Called by:
;	ETH (see ETHX)
;
DEFPROC	eth_addr,far
	push	cx
	push	si
	push	ds
	push	cs
	pop	ds
	mov	si,offset nic_mac
	mov	cx,size nic_mac
	rep	movsb
	pop	ds
	pop	si
	pop	cx
	ret
ENDPROC	eth_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_send (ETHX_SEND)
;
; Once the adapter has sent its last frame, copies a frame's two parts to its
; transmit buffer, and sends at least ETH_MIN bytes (any padding is whatever
; the buffer holds).
;
; Inputs:
;	DS:SI -> first part (CX bytes, including the header)
;	ES:DI -> second part (BX bytes, which can be zero)
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ETH (see ETHX)
;
DEFPROC	eth_send,far
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	mov	dx,cs:[nic_port]
es1:	in	al,dx
	test	al,CR_TXP		; still sending?
	jnz	es1			; yes
	mov	ax,cx
	add	ax,bx			; AX = frame length
	push	ax
	push	bx
	push	cx
	xchg	cx,ax			; CX = frame length
	mov	bl,CR_STA OR CR_RWRITE
	mov	ax,NE_TXPAGE SHL 8
	call	nic_dma			; DX -> NE_DATA
	pop	cx
	call	nic_out			; copy the first part
	pop	cx
	push	ds
	push	es
	pop	ds
	mov	si,di
	call	nic_out			; and the second
	pop	ds
	pop	ax			; AX = frame length
	cmp	ax,ETH_MIN		; long enough?
	jae	es2			; yes
	mov	al,ETH_MIN
es2:	sub	dx,NE_DATA - NE_TBCR	; DX -> NE_TBCR
	out	dx,al
	inc	dx
	mov	al,ah
	out	dx,al
	sub	dx,NE_TBCR + 1		; DX -> NE_CR
	mov	al,CR_STA OR CR_TXP OR CR_NODMA
	out	dx,al
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	eth_send

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_recv (ETHX_RECV)
;
; If the adapter has stored a frame (ie, CURR isn't the next page to read),
; reads its ring header, and starts a remote read of the frame.
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear if there's a frame, with CX = its length; otherwise, carry
;	set
;
; Modifies:
;	CX
;
; Called by:
;	ETH (see ETHX)
;
DEFPROC	eth_recv,far
	push	ax
	push	bx
	push	dx
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	dx,[nic_port]
	mov	al,CR_STA OR CR_NODMA OR CR_PAGE1
	out	dx,al
	add	dx,NE_CURR
	in	al,dx
	mov	ah,al			; AH = the next page it will store
	sub	dx,NE_CURR		; DX -> NE_CR
	mov	al,CR_STA OR CR_NODMA
	out	dx,al
	cmp	ah,[nic_next]		; has it stored a frame?
	stc
	je	ev9			; no
	mov	ah,[nic_next]
	mov	al,0			; AX = the frame's ring header
	push	ax
	mov	cx,NE_RXHDR
	mov	bl,CR_STA OR CR_RREAD
	call	nic_dma			; DX -> NE_DATA
	in	al,dx			; (receive status)
	in	al,dx
	mov	[nic_frame],al		; the next frame's page
	in	al,dx
	mov	cl,al
	in	al,dx
	mov	ch,al
	sub	cx,NE_RXHDR		; CX = the frame's length
	pop	ax
	mov	al,NE_RXHDR		; AX = the frame
	call	nic_dma
	clc
ev9:	pop	ds
	ASSUME	DS:NOTHING
	pop	dx
	pop	bx
	pop	ax
	ret
ENDPROC	eth_recv

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_read (ETHX_READ)
;
; Reads the next bytes of the frame that eth_recv started.
;
; Inputs:
;	CX = count
;	ES:DI -> buffer
;
; Outputs:
;	DI advanced
;
; Modifies:
;	DI
;
; Called by:
;	ETH (see ETHX)
;
DEFPROC	eth_read,far
	push	ax
	push	cx
	push	dx
	mov	dx,cs:[nic_port]
	add	dx,NE_DATA
	jcxz	er9
er1:	in	al,dx
	stosb
	loop	er1
er9:	pop	dx
	pop	cx
	pop	ax
	ret
ENDPROC	eth_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_done (ETHX_DONE)
;
; Ends the remote read of the frame that eth_recv started, and gives its
; pages back to the adapter (BNRY trails the next page to read).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ETH (see ETHX)
;
DEFPROC	eth_done,far
	push	ax
	push	dx
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	dx,[nic_port]
	mov	al,CR_STA OR CR_NODMA
	out	dx,al			; (ends the remote read)
	mov	al,[nic_frame]
	mov	[nic_next],al
	dec	ax
	cmp	al,NE_RXSTART		; before the ring?
	jae	ed1			; no
	mov	al,NE_RXSTOP - 1	; yes, so its last page
ed1:	add	dx,NE_BNRY
	out	dx,al
	pop	ds
	ASSUME	DS:NOTHING
	pop	dx
	pop	ax
	ret
ENDPROC	eth_done

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_out
;
; Writes bytes to the adapter's data port (for a remote write).
;
; Inputs:
;	DS:SI -> bytes
;	CX = length
;	DX -> NE_DATA
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	eth_send
;
DEFPROC	nic_out
	jcxz	no9
no1:	lodsb
	out	dx,al
	loop	no1
no9:	ret
ENDPROC	nic_out

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_dma
;
; Starts a remote read or write of the adapter's memory.
;
; Inputs:
;	AX = adapter address
;	BL = command (CR_STA plus CR_RREAD or CR_RWRITE)
;	CX = count
;
; Outputs:
;	DX -> NE_DATA
;
; Modifies:
;	AX, DX
;
; Called by:
;	eth_recv, eth_send
;
DEFPROC	nic_dma
	mov	dx,cs:[nic_port]
	add	dx,NE_RSAR
	out	dx,al
	inc	dx
	mov	al,ah
	out	dx,al
	inc	dx			; DX -> NE_RBCR
	mov	al,cl
	out	dx,al
	inc	dx
	mov	al,ch
	out	dx,al
	sub	dx,NE_RBCR + 1		; DX -> NE_CR
	mov	al,bl
	out	dx,al
	add	dx,NE_DATA
	ret
ENDPROC	nic_dma

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_init
;
; Gets the adapter's port from DDPI_BUFPTR's arguments (if any), and if an
; adapter answers there, resets it, sets it up (with internal loopback until
; it has its address), reads its address from its PROM, and starts it;
; otherwise, the driver isn't installed (DDPI_END is zero).  Everything from
; here on is discarded.
;
; Inputs:
;	ES:BX -> DDPI
;
; Outputs:
;	DDPI updated
;
; Modifies:
;	Any
;
; Called by:
;	ETH (DDH_REQUEST, for DDC_INIT)
;
DEFPROC	ne_init,far
	push	es
	push	bx
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ds:[0].DDH_REQUEST,offset ne_req
	les	si,es:[bx].DDPI_BUFPTR	; ES:SI -> arguments
	sub	dx,dx			; DX = port (none yet)
	mov	cl,4
ni1:	lods	byte ptr es:[si]
	test	al,al			; the end?
	jz	ni4			; yes
	cmp	al,' '			; a blank?
	jbe	ni1			; yes, so skip it
ni2:	cmp	al,'a'			; lower-case?
	jb	ni2a			; no
	sub	al,'a' - 'A'
ni2a:	sub	al,'0'
	cmp	al,10			; a decimal digit?
	jb	ni3			; yes
	sub	al,'A' - '0' - 10
	cmp	al,10			; below A?
	jb	ni4			; yes, so not a hex digit
	cmp	al,16			; above F?
	jae	ni4			; yes
ni3:	shl	dx,cl
	or	dl,al
	lods	byte ptr es:[si]
	jmp	ni2
ni4:	test	dx,dx			; was a port given?
	jz	ni5			; no
	mov	[nic_port],dx
ni5:	mov	dx,[nic_port]
	add	dx,NE_RESET
	in	al,dx
	out	dx,al			; reset the adapter, if any
	sub	dx,NE_RESET		; DX -> NE_CR
	mov	al,CR_STP OR CR_NODMA
	out	dx,al
	in	al,dx
	sub	bx,bx			; BX = end of driver (none)
	cmp	al,CR_STP OR CR_NODMA	; is an adapter there?
	jne	ni9			; no
	mov	si,offset NIC_INIT
	mov	cx,NIC_INIT_LEN
ni6:	lodsw
	mov	dx,[nic_port]
	add	dl,al			; DX -> register AL
	mov	al,ah
	out	dx,al
	loop	ni6
	add	dx,NE_DATA		; (a remote read of the PROM has begun)
	mov	di,offset nic_mac
	mov	cl,size nic_mac
ni7:	in	al,dx
	mov	[di],al
	inc	di
	in	al,dx			; (each PROM byte is doubled)
	loop	ni7
	sub	dx,NE_DATA		; DX -> NE_CR
	mov	al,CR_STP OR CR_NODMA OR CR_PAGE1
	out	dx,al
	mov	si,offset nic_mac
	mov	cl,size nic_mac
ni8:	inc	dx			; DX -> NE_PAR + n
	lodsb
	out	dx,al
	loop	ni8
	inc	dx			; DX -> NE_CURR
	mov	al,NE_RXSTART + 1
	out	dx,al
	sub	dx,NE_CURR		; DX -> NE_CR
	mov	al,CR_STA OR CR_NODMA
	out	dx,al
	add	dx,NE_TCR
	mov	al,0
	out	dx,al			; (no loopback)
	mov	bx,offset ne_init	; we keep everything before this
ni9:	mov	cx,bx
	pop	bx
	pop	es
	ASSUME	DS:NOTHING
	mov	es:[bx].DDPI_END._OFF,cx
	mov	es:[bx].DDPI_END._SEG,cs
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	ne_init
;
; NIC_INIT's pairs (register, value) set up the adapter, and begin a remote
; read of its address (the first 12 bytes of its PROM).  The last one sets
; NE_CR, so it leaves DX at the base port.
;
NIC_INIT	db	NE_DCR,DCR_FT1 OR DCR_LS
		db	NE_RCR,0		; (only frames for us)
		db	NE_TCR,TCR_LOOP
		db	NE_TPSR,NE_TXPAGE
		db	NE_PSTART,NE_RXSTART
		db	NE_PSTOP,NE_RXSTOP
		db	NE_BNRY,NE_RXSTART
		db	NE_ISR,0FFh
		db	NE_IMR,0
		db	NE_RSAR,0,NE_RSAR+1,0
		db	NE_RBCR,12,NE_RBCR+1,0
		db	NE_CR,CR_STA OR CR_RREAD
NIC_INIT_LEN	equ	($ - NIC_INIT) / 2

CODE	ends

	end
