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
; compatible) Ethernet adapter, which a DEVICE= line in CONFIG.BD loads,
; optionally with the adapter's port in hex (eg, "DEVICE=BD\SYS\NE2000.SYS
; 320"; by default, NE_PORT), /V to report the adapter's port and address
; (or why the driver isn't installed), and /P to receive every frame, not
; only those sent to the adapter's address or to every host (for a raw
; context; see TCP.SYS).  If no adapter answers at the port, the driver
; isn't installed.  Programs don't open ETH (every request fails); instead,
; TCP.SYS finds the driver in DD_LIST and calls the entries that follow its
; DDH (see ETHX in eth.inc).  The driver doesn't use the adapter's
; interrupt: TCP.SYS polls for frames (ETHX_RECV), and ETHX_SEND waits until
; the adapter has sent the last frame.
;
	DOSFUNC equ 1
	include	macros.inc
	include	version.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	eth.inc
	include	ne2000.inc

DEV	group	CODE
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
	dw	offset eth_stat

	DEFWORD	nic_port,NE_PORT	; the adapter's base port
	DEFBYTE	nic_dcr,0		; its DCR (DCR_WTS for word transfers)
	DEFBYTE	nic_next,NE_RXSTART+1	; the next page to read
	DEFBYTE	nic_frame,0		; the page after the frame being read
nic_mac	db	6 dup (0)		; the adapter's address (from its PROM)
nic_stats ETHS	<0,0,0,0,0,0,0,0,0>	; the adapter's counters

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
; transmit buffer, waits until the adapter has them all, and sends at least
; ETH_MIN bytes (any padding is whatever the buffer holds).  The copy is an
; even number of bytes (the frame's length, rounded up), as word transfers
; need, so the first part must be even unless the second is empty.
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
;
; Count the last frame's collisions, and whether it was sent (unless there
; wasn't one), and this frame.
;
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	cmp	[nic_stats].ETHS_TX,0	; was a frame sent before?
	je	es1b			; no
	add	dx,NE_TSR
	in	al,dx
	test	al,TSR_PTX		; was it sent?
	jnz	es1a			; yes
	inc	[nic_stats].ETHS_TXERR
es1a:	inc	dx			; DX -> NE_NCR
	in	al,dx
	mov	ah,0
	add	[nic_stats].ETHS_COLL,ax
	sub	dx,NE_NCR		; DX -> NE_CR
es1b:	inc	[nic_stats].ETHS_TX
	pop	ds
	ASSUME	DS:NOTHING
	mov	ax,cx
	add	ax,bx			; AX = frame length
	push	ax
	push	bx
	push	cx
	inc	ax
	and	al,0FEh			; AX = bytes to copy (even)
	xchg	cx,ax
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
	call	nic_wait		; DX -> NE_ISR
	pop	ax			; AX = frame length
	cmp	ax,ETH_MIN		; long enough?
	jae	es2			; yes
	mov	al,ETH_MIN
es2:	sub	dx,NE_ISR - NE_TBCR	; DX -> NE_TBCR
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
; If the receive ring has overflowed, recovers (see below), dropping every
; frame in it.  If the adapter has stored a frame (ie, CURR isn't the next
; page to read), reads its ring header, and if the header is consistent,
; starts a remote read of the frame; otherwise, drops every frame.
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
	add	dx,NE_ISR
	in	al,dx
	sub	dx,NE_ISR		; DX -> NE_CR
	test	al,ISR_CNT		; is a tally counter half full?
	jz	ev0			; no
	call	nic_tally
ev0:	test	al,ISR_OVW		; has the ring overflowed?
	jz	ev3			; no
	inc	[nic_stats].ETHS_OVER
;
; A DP8390 whose ring overflows stops receiving until it's recovered, the
; way its datasheet describes: once any frame being sent is gone, stop it,
; wait at least 1.6ms (for any frame being received), clear RBCR, start it
; in loopback mode, free at least one frame (we free them all), clear OVW,
; and end loopback mode.
;
ev1:	in	al,dx
	test	al,CR_TXP		; still sending?
	jnz	ev1			; yes
	mov	al,CR_STP OR CR_NODMA
	out	dx,al
	mov	cx,2000h
ev2:	in	al,dx			; (each read takes at least 360ns)
	loop	ev2
	add	dx,NE_RBCR
	mov	al,0
	out	dx,al
	inc	dx
	out	dx,al			; (RBCR is zero)
	add	dx,NE_TCR - (NE_RBCR + 1)
	mov	al,TCR_LOOP
	out	dx,al
	call	nic_sync		; start it, and free the ring
	add	dx,NE_ISR
	mov	al,ISR_OVW
	out	dx,al
	add	dx,NE_TCR - NE_ISR
	mov	al,0
	out	dx,al			; (no loopback)
	sub	dx,NE_TCR		; DX -> NE_CR
ev3:	call	nic_curr		; AH = the next page it will store
	cmp	ah,[nic_next]		; has it stored a frame?
	stc
	je	ev9			; no
	mov	ah,[nic_next]
	mov	al,0			; AX = the frame's ring header
	mov	cx,NE_RXHDR
	mov	bl,CR_STA OR CR_RREAD
	call	nic_dma			; DX -> NE_DATA
	call	nic_inw			; (AL = receive status)
	mov	bl,ah			; BL = the next frame's page
	call	nic_inw
	xchg	cx,ax			; CX = the frame's length (with header)
;
; Some DP8390s occasionally store a bad header, whose next page would wedge
; the ring, so the next page must be in the ring, and the frame's length
; must need all the pages before it, or all but one (some adapters store
; the frame's CRC after its length).
;
	mov	[nic_frame],bl
	cmp	bl,NE_RXSTART		; is the next page in the ring?
	jb	ev7			; no
	cmp	bl,NE_RXSTOP
	jae	ev7			; no
	sub	bl,[nic_next]		; BL = pages to the next frame
	ja	ev4
	je	ev7			; (none)
	add	bl,NE_RXSTOP - NE_RXSTART
ev4:	mov	ax,cx
	add	ax,0FFh			; AH = pages the length needs
	sub	bl,ah
	cmp	bl,1			; does the next page fit the length?
	ja	ev7			; no
	sub	cx,NE_RXHDR		; CX = the frame's length
	mov	ah,[nic_next]
	mov	al,NE_RXHDR		; AX = the frame
	mov	bl,CR_STA OR CR_RREAD
	call	nic_dma
	inc	[nic_stats].ETHS_RX	; (carry clear)
	jmp	short ev9
ev7:	inc	[nic_stats].ETHS_BAD
	call	nic_sync		; drop every frame
	stc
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
; Reads the next bytes of the frame that eth_recv started.  With word
; transfers, an odd count reads its last byte by itself, so only a frame's
; last read can have one.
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
;	ETH (see ETHX), ne_init
;
DEFPROC	eth_read,far
	push	ax
	push	cx
	push	dx
	mov	dx,cs:[nic_port]
	add	dx,NE_DATA
	test	cs:[nic_dcr],DCR_WTS	; word transfers?
	jz	er3			; no
	shr	cx,1			; CX = words (carry set if odd)
	jcxz	er2
er1:	in	ax,dx
	stosw
	loop	er1
er2:	adc	cx,cx			; CX = 1 if there's an odd byte
er3:	jcxz	er9
er4:	in	al,dx
	stosb
	loop	er4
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
;	ETH (see ETHX), nic_sync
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
; eth_stat (ETHX_STAT)
;
; Copies the adapter's counters, after adding its tally counters to them.
;
; Inputs:
;	ES:DI -> ETHS buffer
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
DEFPROC	eth_stat,far
	push	ax
	push	cx
	push	dx
	push	si
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	dx,[nic_port]
	call	nic_tally
	mov	si,offset nic_stats
	mov	cx,size ETHS / 2
	rep	movsw
	pop	ds
	ASSUME	DS:NOTHING
	pop	si
	pop	dx
	pop	cx
	pop	ax
	ret
ENDPROC	eth_stat

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_tally
;
; Adds the adapter's tally counters (alignment errors, CRC errors, and
; missed frames), which reading clears, to its counters, and clears ISR_CNT.
;
; Inputs:
;	DS = our data
;	DX -> NE_CR
;
; Outputs:
;	None
;
; Modifies:
;	CX
;
; Called by:
;	eth_recv, eth_stat
;
DEFPROC	nic_tally
	ASSUME	DS:CODE
	push	ax
	push	si
	mov	si,offset nic_stats + ETHS_ALIGN
	mov	cx,3
	add	dx,NE_CNTR0
nt1:	in	al,dx
	mov	ah,0
	add	[si],ax
	inc	si
	inc	si
	inc	dx
	loop	nt1
	sub	dx,NE_CNTR0 + 3 - NE_ISR
	mov	al,ISR_CNT
	out	dx,al
	sub	dx,NE_ISR		; DX -> NE_CR
	pop	si
	pop	ax
	ret
ENDPROC	nic_tally

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_curr
;
; Gets CURR (the next page the adapter will store a frame in), selecting
; register page 1 and then page 0 again, which also starts the adapter (if
; it's stopped) and ends any remote DMA.
;
; Inputs:
;	DX -> NE_CR
;
; Outputs:
;	AH = CURR
;
; Modifies:
;	AX
;
; Called by:
;	eth_recv, nic_sync
;
DEFPROC	nic_curr
	mov	al,CR_STA OR CR_NODMA OR CR_PAGE1
	out	dx,al
	add	dx,NE_CURR
	in	al,dx
	mov	ah,al
	sub	dx,NE_CURR
	mov	al,CR_STA OR CR_NODMA
	out	dx,al
	ret
ENDPROC	nic_curr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_sync
;
; Starts the adapter (if it's stopped), and drops every frame in its receive
; ring, by making CURR the next page to read.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	DX -> NE_CR
;
; Modifies:
;	AX, DX
;
; Called by:
;	eth_recv
;
DEFPROC	nic_sync
	ASSUME	DS:CODE
	mov	dx,[nic_port]
	call	nic_curr		; AH = CURR
	mov	[nic_frame],ah
	push	cs
	call	near ptr eth_done
	ret
ENDPROC	nic_sync

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_inw
;
; Reads a word from the adapter's data port (for a remote read), as one word
; or two bytes.
;
; Inputs:
;	DX -> NE_DATA
;
; Outputs:
;	AX = word
;
; Modifies:
;	AX
;
; Called by:
;	eth_recv
;
DEFPROC	nic_inw
	test	cs:[nic_dcr],DCR_WTS	; word transfers?
	jz	iw1			; no
	in	ax,dx
	ret
iw1:	in	al,dx
	mov	ah,al
	in	al,dx
	xchg	al,ah
	ret
ENDPROC	nic_inw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_out
;
; Writes bytes to the adapter's data port (for a remote write), rounding the
; count up to an even number.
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
;	eth_send, ne_init
;
DEFPROC	nic_out
	inc	cx
	shr	cx,1			; CX = words
	jcxz	no9
	test	cs:[nic_dcr],DCR_WTS	; word transfers?
	jz	no2			; no
no1:	lodsw
	out	dx,ax
	loop	no1
	ret
no2:	lodsw
	out	dx,al
	mov	al,ah
	out	dx,al
	loop	no2
no9:	ret
ENDPROC	nic_out

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_wait
;
; Waits (for at least 20ms) until a remote write has finished (ie, until the
; adapter has stored every byte that the PC wrote).
;
; Inputs:
;	DX -> NE_DATA
;
; Outputs:
;	DX -> NE_ISR
;
; Modifies:
;	AL, CX, DX
;
; Called by:
;	eth_send, ne_init
;
DEFPROC	nic_wait
	sub	dx,NE_DATA - NE_ISR	; DX -> NE_ISR
	sub	cx,cx
nw1:	in	al,dx
	test	al,ISR_RDC		; has it finished?
	loopz	nw1			; no
	ret
ENDPROC	nic_wait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nic_dma
;
; Starts a remote read or write of the adapter's memory (clearing RDC, which
; the adapter sets when it's done).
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
;	eth_recv, eth_send, ne_init
;
DEFPROC	nic_dma
	push	ax
	mov	dx,cs:[nic_port]
	add	dx,NE_ISR
	mov	al,ISR_RDC
	out	dx,al
	inc	dx			; DX -> NE_RSAR
	pop	ax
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
; Gets the adapter's port (in hex), /V, and /P (which changes NIC_INIT's RCR
; value, and fills the group address filter) from DDPI_BUFPTR's arguments (if
; any; anything else is a syntax error; DDPI_VERBOSE, from a V boot key, also
; acts as /V), and if an adapter answers at the port, resets it (waiting until
; it's done), sets it up (with internal loopback until it has its address),
; reads its address from its PROM, picks word or byte transfers (whichever can
; store and read back NIC_TEST bytes), and starts it; otherwise, or if neither
; can, the driver isn't installed (DDPI_END is zero).  With /V, we report the
; port and the adapter's address (so that the adapter's port and memory can be
; checked on real hardware), or why the driver isn't installed.  Everything
; from here on is discarded.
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
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ds:[0].DDH_REQUEST,offset ne_req
	mov	ch,es:[bx].DDPI_VERBOSE	; CH = nonzero for /V (or a V boot key)
	les	si,es:[bx].DDPI_BUFPTR	; ES:SI -> arguments
	mov	cl,4
	mov	dh,0			; DH = nonzero once there's a port
ni1:	lods	byte ptr es:[si]
ni1a:	test	al,al			; the end?
	jz	ni4			; yes
	cmp	al,' '			; a blank?
	jbe	ni1			; yes, so skip it
	cmp	al,dl			; a switch?
	jne	ni2			; no
	lods	byte ptr es:[si]
	or	al,20h
	cmp	al,'p'			; /P?
	jne	ni1c			; no
	mov	byte ptr [NIC_RCR],RCR_PRO OR RCR_AM OR RCR_AB
	jmp	ni1
ni1c:	cmp	al,'v'			; /V?
	jne	ni1b			; no, so it's a syntax error
	mov	ch,al
	jmp	ni1
ni1b:	jmp	ni13
ni2:	test	dh,dh			; a second port?
	jnz	ni1b			; yes, so it's a syntax error
	inc	dh
	sub	bx,bx			; BX = port
ni2a:	cmp	al,'a'			; lower-case?
	jb	ni2b			; no
	sub	al,'a' - 'A'
ni2b:	sub	al,'0'
	cmp	al,10			; a decimal digit?
	jb	ni3			; yes
	sub	al,'A' - '0' - 10
	cmp	al,10			; below A?
	jb	ni1b			; yes, so not a hex digit
	cmp	al,16			; above F?
	jae	ni1b			; yes
ni3:	shl	bx,cl
	or	bl,al
	lods	byte ptr es:[si]
	cmp	al,' '			; the end, or a blank?
	jbe	ni1a			; yes
	cmp	al,dl			; a switch?
	je	ni1a			; yes
	jmp	ni2a
ni4:	mov	[ne_verbose],ch
	test	dh,dh			; was a port given?
	jz	ni5			; no
	mov	[nic_port],bx
ni5:	mov	dx,[nic_port]
	add	dx,NE_RESET
	in	al,dx
	out	dx,al			; reset the adapter, if any
	sub	dx,NE_RESET - NE_ISR	; DX -> NE_ISR
	sub	cx,cx
ni6:	in	al,dx
	test	al,ISR_RST		; has the reset finished?
	loopz	ni6			; not yet
	sub	dx,NE_ISR		; DX -> NE_CR
	mov	al,CR_STP OR CR_NODMA
	out	dx,al
	in	al,dx
	cmp	al,CR_STP OR CR_NODMA	; is an adapter there?
	mov	si,offset NE_NONE
	jne	ni9a			; no
	mov	si,offset NIC_INIT
	mov	cx,NIC_INIT_LEN
ni7:	lodsw
	mov	dx,[nic_port]
	add	dl,al			; DX -> register AL
	mov	al,ah
	out	dx,al
	loop	ni7
	add	dx,NE_DATA		; (a remote read of the PROM has begun)
	mov	di,offset nic_mac
	mov	cl,size nic_mac
ni8:	in	al,dx
	mov	[di],al
	inc	di
	in	al,dx			; (each PROM byte is doubled)
	loop	ni8
;
; Write NIC_TEST bytes (NIC_INIT's first ones) to the transmit buffer and
; read them back (over the next ones), with word transfers, and if they
; don't match (eg, in an 8-bit slot), with byte transfers.  If those don't
; match either, it isn't an NE2000 (eg, an NE1000, which has 8K of memory,
; at 2000h-3FFFh).
;
	mov	al,DCR_FT1 OR DCR_LS OR DCR_WTS
ni9:	mov	[nic_dcr],al
	mov	dx,[nic_port]
	add	dx,NE_DCR
	out	dx,al
	mov	si,offset NIC_INIT
	mov	cx,NIC_TEST
	mov	bl,CR_STA OR CR_RWRITE
	mov	ax,NE_TXPAGE SHL 8
	call	nic_dma			; DX -> NE_DATA
	call	nic_out
	call	nic_wait
	mov	cx,NIC_TEST
	mov	bl,CR_STA OR CR_RREAD
	mov	ax,NE_TXPAGE SHL 8
	call	nic_dma
	push	ds
	pop	es
	mov	di,si			; DI -> NIC_INIT + NIC_TEST
	push	cs
	call	near ptr eth_read	; (CX = NIC_TEST still)
	mov	si,offset NIC_INIT
	mov	di,offset NIC_INIT + NIC_TEST
	repe	cmpsb			; did it store them?
	je	ni10			; yes
	mov	al,DCR_FT1 OR DCR_LS
	cmp	[nic_dcr],al		; byte transfers already?
	jne	ni9			; no, so try them
	mov	si,offset NE_NOMEM
ni9a:	sub	bx,bx			; BX = end of driver (none)
	jmp	short ni12
ni10:	mov	dx,[nic_port]		; DX -> NE_CR
	mov	al,CR_STP OR CR_NODMA OR CR_PAGE1
	out	dx,al
	mov	si,offset nic_mac
	mov	cl,size nic_mac
ni11:	inc	dx			; DX -> NE_PAR + n
	lodsb
	out	dx,al
	loop	ni11
	inc	dx			; DX -> NE_CURR
	mov	al,NE_RXSTART + 1
	out	dx,al
;
; With /P, the adapter accepts frames for a group only if its filter selects
; them, so select them all.
;
	test	byte ptr [NIC_RCR],RCR_PRO ; /P?
	jz	ni11b			; no
	mov	al,0FFh
	mov	cl,8
ni11a:	inc	dx			; DX -> NE_MAR + n
	out	dx,al
	loop	ni11a
	sub	dx,NE_MAR + 7 - NE_CURR
ni11b:	sub	dx,NE_CURR		; DX -> NE_CR
	mov	al,CR_STA OR CR_NODMA
	out	dx,al
	add	dx,NE_TCR
	mov	al,0
	out	dx,al			; (no loopback)
	mov	bx,offset ne_init	; we keep everything before this
ni12:	cmp	[ne_verbose],0		; /V?
	jne	ni12c			; yes
	jmp	ni14
ni12c:	test	bx,bx			; installed?
	jz	ni12b			; no, so report why (SI)
	push	bx
	mov	si,offset nic_mac + size nic_mac
	mov	cx,size nic_mac
ni12a:	dec	si
	mov	al,[si]
	mov	ah,0
	push	ax
	loop	ni12a
	push	[nic_port]
	DOSUTIL	PRINTF
	db	"NE2000 "
	VERSION_STR
	db	" port %xh address %02x:%02x:%02x:%02x:%02x:%02x",13,10,13,10,0
	add	sp,(size nic_mac + 1) * 2
	pop	bx
	jmp	short ni14
ni12b:	PRINTF	<"NE2000 not installed - %s at %xh",13,10,13,10>,si,[nic_port]
	jmp	short ni14
ni13:	PRINTF	<"NE2000 not installed - syntax error",13,10>
	sub	bx,bx			; (nothing to keep)
ni14:	mov	cx,bx
	pop	bx
	pop	es
	ASSUME	DS:NOTHING
	mov	es:[bx].DDPI_END._OFF,cx
	mov	es:[bx].DDPI_END._SEG,cs
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	ne_init
;
; NIC_INIT's pairs (register, value) set up the adapter (with byte transfers,
; for its PROM), and begin a remote read of its address (the first 12 bytes
; of its PROM).  The last one sets NE_CR, so it leaves DX at the base port.
;
NIC_INIT	db	NE_DCR,DCR_FT1 OR DCR_LS
		db	NE_RCR
NIC_RCR		db	RCR_AB		; (frames for us, and broadcasts)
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
NIC_TEST	equ	8		; bytes in the memory test (even)

NE_NONE		db	"no adapter",0
NE_NOMEM	db	"memory test failed",0
ne_verbose	db	0		; nonzero for /V

CODE	ends

	end
