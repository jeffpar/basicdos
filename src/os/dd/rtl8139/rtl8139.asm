;
; BASIC-DOS RTL8139 Driver (RTL8139.SYS)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; RTL8139.SYS is a character driver named ETH for a Realtek RTL8139 PCI
; Ethernet adapter (including D-Link's DFE-530TX+ and DFE-538TX, which have
; D-Link's own IDs; see RT_IDS), which a DEVICE= line in CONFIG.BD loads,
; optionally with /V to report the adapter's port and address (or why the
; driver isn't installed), and /P to receive every frame, not only those
; sent to the adapter's address or to every host (for a raw context; see
; TCP.SYS).  Like E100.SYS, it finds the adapter on a PCI bus (with
; configuration mechanism #1, so it needs an 80386 or later), uses its
; I/O ports (BAR 0), and gets a DMA block from CPU at startup, since the
; adapter is a bus master: it reads the frames we send from the block, and
; writes the frames it receives, one after another, in the block's 8K receive
; buffer.  Programs don't open ETH (every request fails); instead, TCP.SYS
; finds the driver in DD_LIST and calls the entries that follow its DDH (see
; ETHX in eth.inc).  The driver doesn't use the adapter's interrupt: TCP.SYS
; polls for frames (ETHX_RECV), and ETHX_SEND waits until the adapter has sent
; the last frame.
;
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	version.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	eth.inc
	include	pci.inc
	include	rtl8139.inc

DEV	group	CODE
CODE	segment word public 'CODE'

;
; A character driver named "ETH", whose ETHX entries follow its DDH.
;
ETH	DDH	<-1,-1,DDATTR_COLON+DDATTR_CHAR,offset rt_init,0,2020202020485445h>
	dw	offset eth_addr		; ETHX (see eth.inc)
	dw	offset eth_send
	dw	offset eth_recv
	dw	offset eth_read
	dw	offset eth_done
	dw	offset eth_stat

	DEFWORD	rt_port,0		; the adapter's port (from BAR 0)
	DEFWORD	rt_sel,0		; the DMA block's selector (or segment)
	DEFWORD	rt_tx,12		; the last TSD used (0, 4, 8, or 12)
	DEFWORD	rt_cur,DMA_RX		; the next frame in the receive buffer
	DEFWORD	rt_pos,0		; the next byte of it to read
	DEFWORD	rt_rcr,RCR_LOW		; RTR_RCR's low word (see rt_init)
	DEFLONG	rt_phys,0		; the DMA block's physical address
rt_mac	db	6 dup (0)		; the adapter's address
rt_stats ETHS	<0,0,0,0,0,0,0,0,0>	; the adapter's counters

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rt_req
;
; Driver request: every request (other than INIT; see rt_init) fails, since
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
;	rt_init (sets DDH_REQUEST)
;
DEFPROC	rt_req,far
	mov	es:[bx].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	ret
ENDPROC	rt_req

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
	mov	si,offset rt_mac
	mov	cx,size rt_mac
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
; Once the adapter has sent its last frame, or failed to (see rt_wait), copies
; a frame's two parts to the transmit buffer, with zeros after a frame shorter
; than ETH_MIN (the adapter doesn't pad them), and starts sending it.  The
; adapter uses its 4 TSDs in turn, but all of their TSADs point to our one
; buffer.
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
	push	di
	push	ds
	push	es
	push	ds
	push	es
	push	di
	push	cx
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	es,[rt_sel]
	cmp	[rt_stats].ETHS_TX,0	; was a frame sent before?
	je	es1			; no
	call	rt_wait			; wait until it's done
es1:	inc	[rt_stats].ETHS_TX
	pop	cx
	pop	dx			; DX = second part's offset
	pop	ax			; AX = its segment
	pop	ds			; DS:SI -> first part
	ASSUME	DS:NOTHING
	mov	di,DMA_TX
	rep	movsb
	mov	ds,ax
	mov	si,dx			; DS:SI -> second part
	mov	cx,bx
	rep	movsb
	mov	cx,DMA_TX + ETH_MIN
	sub	cx,di			; is the frame too short?
	jbe	es2			; no
	mov	al,0
	rep	stosb
es2:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	dx,[rt_tx]
	add	dx,4
	and	dx,12			; DX = the next TSD
	mov	[rt_tx],dx
	add	dx,RTR_TSD
	lea	ax,[di-DMA_TX]		; AX = the frame's length
	mov	cx,TSD_THRESH
	call	rt_out
	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	di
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
; If there's a frame in the receive buffer, and it's OK, starts reading it.
; The adapter stores only good frames, so one that isn't OK means that we've
; lost our place in the buffer, and we restart the receiver (dropping every
; waiting frame).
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
	push	es
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	dx,[rt_port]
	add	dx,RTR_CMD
	in	al,dx
	ASSERT	RCMD_EMPTY,EQ,1
	shr	al,1			; is the receive buffer empty?
	jc	ev9			; yes
	mov	es,[rt_sel]
	mov	bx,[rt_cur]
	mov	ax,es:[bx+RX_STAT]
	mov	cx,es:[bx+RX_LEN]
	sub	cx,ETH_CRC		; CX = the frame's length
	test	al,RXS_OK		; is it good?
	jz	ev2			; no
	cmp	cx,ETH_MAX		; and a possible length?
	ja	ev2			; no
	add	bx,RX_DATA
	mov	[rt_pos],bx
	inc	[rt_stats].ETHS_RX
	clc
	jmp	short ev9
ev2:	test	al,RXS_ALIGN
	jz	ev3
	inc	[rt_stats].ETHS_ALIGN
ev3:	test	al,RXS_CRC
	jz	ev4
	inc	[rt_stats].ETHS_CRC
ev4:	inc	[rt_stats].ETHS_BAD
	call	rt_start
	stc
ev9:	pop	es
	pop	ds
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
	push	cx
	push	si
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	si,[rt_pos]
	add	[rt_pos],cx
	mov	ds,[rt_sel]
	ASSUME	DS:NOTHING
	rep	movsb
	pop	ds
	pop	si
	pop	cx
	ret
ENDPROC	eth_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_done (ETHX_DONE)
;
; Gives the frame's part of the receive buffer back to the adapter, and if the
; buffer had overflowed, clears that, so that the adapter can store frames
; again.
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
	push	bx
	push	dx
	push	ds
	push	es
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	es,[rt_sel]
	mov	bx,[rt_cur]
	lea	ax,[bx+RX_DATA+3]
	add	ax,es:[bx+RX_LEN]
	and	ax,(RX_SIZE - 1) AND NOT 3
	mov	[rt_cur],ax		; the next frame (on a dword boundary)
	sub	ax,16
	mov	dx,[rt_port]
	add	dx,RTR_CAPR
	out	dx,ax
	add	dx,RTR_ISR - RTR_CAPR
	in	ax,dx
	and	ax,RISR_OVER		; did it overflow?
	jz	ed9			; no
	out	dx,ax
	inc	[rt_stats].ETHS_OVER
ed9:	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	dx
	pop	bx
	pop	ax
	ret
ENDPROC	eth_done

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_stat (ETHX_STAT)
;
; Copies the adapter's counters, after adding the RTL8139's count of missed
; frames to ours (and clearing it).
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
	mov	dx,[rt_port]
	add	dx,RTR_MPC
	in	ax,dx
	add	[rt_stats].ETHS_MISSED,ax
	sub	ax,ax
	sub	cx,cx
	mov	dx,RTR_MPC
	call	rt_out
	mov	si,offset rt_stats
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
; rt_out
;
; Writes a dword to one of the adapter's registers (without interrupts, since
; another session's EAX could otherwise replace ours).
;
; Inputs:
;	CX:AX = value
;	DX = register (RTR_*)
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX (and EAX's high word), CX, DX
;
; Called by:
;	eth_send, eth_stat, rt_init, rt_start, rt_wait
;
DEFPROC	rt_out
	ASSUME	DS:CODE
	add	dx,[rt_port]
	pushf
	cli
	xchg	ax,cx
	db	66h,0C1h,0E0h,10h	; SHL EAX,16
	xchg	ax,cx			; (EAX's high word stays)
	db	66h
	out	dx,ax			; OUT DX,EAX
	popf
	ret
ENDPROC	rt_out

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rt_start
;
; Restarts the receiver, with an empty receive buffer, and sets up both the
; receiver and the transmitter (which must be enabled first).
;
; Inputs:
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	eth_recv, rt_init
;
DEFPROC	rt_start
	ASSUME	DS:CODE
	mov	dx,[rt_port]
	add	dx,RTR_CMD
	mov	al,RCMD_TE
	out	dx,al			; stop the receiver
	mov	al,RCMD_TE OR RCMD_RE
	out	dx,al			; and start it
	mov	ax,[rt_phys].LW
	mov	cx,[rt_phys].HW
	ASSERT	DMA_RX,EQ,0
	mov	dx,RTR_RBSTART
	call	rt_out
	mov	ax,[rt_rcr]
	sub	cx,cx
	mov	[rt_cur],cx
	mov	dx,RTR_RCR
	call	rt_out
	mov	ax,TCR_LOW
	mov	cx,TCR_HIGH
	mov	dx,RTR_TCR
	call	rt_out
	mov	dx,[rt_port]
	add	dx,RTR_CAPR
	mov	ax,-16
	out	dx,ax
	ret
ENDPROC	rt_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rt_wait
;
; Waits (for at least 65536 port reads) until the adapter has sent the last
; frame, and adds its result to our counters.  If it was aborted (by too many
; collisions), the transmitter stops until TCR_CLRABT is set, which sends the
; frame again, so we wait for that once, too.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, DI
;
; Called by:
;	eth_send
;
DEFPROC	rt_wait
	ASSUME	DS:CODE
	mov	di,2			; DI = tries
rw1:	mov	dx,[rt_port]
	add	dx,[rt_tx]
	add	dx,RTR_TSD + 2
	sub	cx,cx
rw2:	in	ax,dx			; AX = TSD's high word
	test	ah,high TSD_ABORT
	jnz	rw3			; it was aborted
	dec	dx
	dec	dx
	in	ax,dx			; AX = TSD's low word
	inc	dx
	inc	dx
	test	ah,TSD_DONE
	loopz	rw2
	test	ah,TSD_OK
	jz	rw8			; it wasn't sent
	in	ax,dx
	and	ax,TSD_COLLS
	mov	al,ah
	mov	ah,0
	add	[rt_stats].ETHS_COLL,ax
	ret
rw3:	mov	ax,TCR_LOW OR TCR_CLRABT
	mov	cx,TCR_HIGH
	mov	dx,RTR_TCR
	call	rt_out
	dec	di
	jnz	rw1
rw8:	inc	[rt_stats].ETHS_TXERR
	ret
ENDPROC	rt_wait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rt_init
;
; Checks DDPI_BUFPTR's arguments for /V and /P (which changes rt_rcr, to
; receive every frame, and fills the group address filter; anything else is a
; syntax error; DDPI_VERBOSE, from a V boot key, also acts as /V), and on an
; 80386 or later with a PCI bus, looks for the adapter (see RT_IDS) on one of
; the first PCI_BUSES buses, gets its port from BAR 0, and the DMA block from
; CPU,
; enables its ports and bus mastering, resets it (which also reads its address
; from its EEPROM), sets up its transmit buffer, and starts it; otherwise, or
; if the reset doesn't finish, the driver isn't installed (DDPI_END is zero).
; With /V, we report the port and the adapter's address (so that a real
; adapter can be checked), or why the driver isn't installed.  Everything from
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
DEFPROC	rt_init,far
	push	es
	push	bx
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ds:[0].DDH_REQUEST,offset rt_req
	mov	al,es:[bx].DDPI_VERBOSE
	mov	[rt_verbose],al		; nonzero for a V boot key
	les	si,es:[bx].DDPI_BUFPTR	; ES:SI -> arguments
ni1:	lods	byte ptr es:[si]
	test	al,al			; the end?
	jz	ni2			; yes
	cmp	al,' '			; a blank?
	jbe	ni1			; yes, so skip it
	cmp	al,dl			; a switch?
	jne	ni1a			; no, so it's a syntax error
	lods	byte ptr es:[si]
	or	al,20h
	cmp	al,'p'			; /P?
	jne	ni1b			; no
	or	byte ptr [rt_rcr],RCR_AAP OR RCR_AM
	jmp	ni1
ni1b:	cmp	al,'v'			; /V?
	jne	ni1a			; no, so it's a syntax error
	mov	[rt_verbose],al
	jmp	ni1
ni1a:	jmp	ni13
ni2:	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU	; AH = CPUF_* flags
	mov	si,offset RT_NONE
	and	ah,CPUF_HWTYPE
	cmp	ah,CPUTYPE_80386 SHL 6	; can there be a PCI bus?
	jb	ni2a			; no
;
; Write an address to PCI_ADDR, and if a dword read gives it back, there's a
; PCI bus, so look for the adapter (function 0 of each device, BX).
;
	sub	bx,bx
	mov	al,bl
	call	pci_sel
	mov	dl,low PCI_ADDR
	db	66h
	in	ax,dx			; IN EAX,DX
	db	66h,0C1h,0E8h,10h	; SHR EAX,16
	cmp	ax,PCI_ENABLE		; is there a PCI bus?
	jne	ni2a			; no
ni3:	mov	al,PCI_VENDOR
	call	pci_sel
	in	ax,dx
	xchg	cx,ax			; CX = vendor ID
	inc	dx
	inc	dx
	in	ax,dx			; AX = device ID
	mov	si,offset RT_IDS
ni3a:	cmp	cx,[si]			; is it one of ours?
	jne	ni3b			; no
	cmp	ax,[si+2]
	je	ni4			; yes
ni3b:	add	si,4
	cmp	si,offset RT_IDS + RT_IDS_LEN
	jb	ni3a
	add	bx,8			; the next device
	cmp	bh,PCI_BUSES
	jb	ni3
	mov	si,offset RT_NONE
ni2a:	jmp	ni9
ni4:	mov	si,offset RT_NONE
	mov	al,PCI_BAR0
	call	pci_sel
	in	ax,dx
	test	al,1			; is it an I/O BAR?
	jz	ni2a			; no
	and	al,0FCh
	mov	[rt_port],ax
	push	bx
	mov	di,DMA_LEN
	sub	si,si			; SI:DI = length
	mov	bx,ds			; BX = owner (our block)
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_LOW
	call	far ptr DDINT_CPU	; AX = selector, DX:CX = address
	pop	bx
	mov	si,offset RT_NOMEM
	jc	ni2a
	mov	[rt_sel],ax
	mov	[rt_phys].LW,cx
	mov	[rt_phys].HW,dx
	mov	al,PCI_CMD
	call	pci_sel
	in	ax,dx
	or	al,PCICMD_IO OR PCICMD_MASTER
	out	dx,ax
	mov	dx,[rt_port]
	add	dx,RTR_CMD
	mov	al,RCMD_RST
	out	dx,al
	sub	cx,cx
ni5:	in	al,dx
	test	al,RCMD_RST		; is the reset done?
	loopnz	ni5			; no
	mov	si,offset RT_NORESP
	jnz	ni8			; it never was
	mov	dx,[rt_port]
	mov	di,offset rt_mac
	push	ds
	pop	es
	mov	cx,size rt_mac
	ASSERT	RTR_IDR,EQ,0
ni6:	in	al,dx
	stosb
	inc	dx
	loop	ni6
	mov	bx,RTR_TSAD
ni7:	mov	ax,DMA_TX
	sub	cx,cx
	add	ax,[rt_phys].LW
	adc	cx,[rt_phys].HW
	mov	dx,bx
	call	rt_out
	add	bx,4
	cmp	bx,RTR_TSAD + 4 * 4
	jb	ni7
	call	rt_start
;
; With /P, the adapter accepts frames for a group only if its filter selects
; them, so select them all.
;
	test	byte ptr [rt_rcr],RCR_AAP ; /P?
	jz	ni7a			; no
	mov	ax,-1
	mov	cx,ax
	mov	dx,RTR_MAR
	call	rt_out
	mov	dx,RTR_MAR + 4
	call	rt_out
ni7a:	mov	dx,[rt_port]
	add	dx,RTR_IMR
	sub	ax,ax
	out	dx,ax			; (no interrupts)
	mov	bx,offset rt_init	; we keep everything before this
	jmp	short ni10
ni8:	push	si
	mov	cx,[rt_sel]
	mov	dx,-1
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU
	pop	si
ni9:	sub	bx,bx			; BX = end of driver (none)
ni10:	cmp	[rt_verbose],0		; /V?
	jne	ni10a			; yes
	jmp	ni14
ni10a:	test	bx,bx			; installed?
	jz	ni12			; no, so report why (SI)
	push	bx
	mov	si,offset rt_mac + size rt_mac
	mov	cx,size rt_mac
ni11:	dec	si
	mov	al,[si]
	mov	ah,0
	push	ax
	loop	ni11
	push	[rt_port]
	DOSUTIL	PRINTF
	db	"RTL8139 "
	VERSION_STR
	db	" port %xh address %02x:%02x:%02x:%02x:%02x:%02x",13,10,13,10,0
	add	sp,(size rt_mac + 1) * 2
	pop	bx
	jmp	short ni14
ni12:	PRINTF	<"RTL8139 not installed - %s",13,10,13,10>,si
	jmp	short ni14
ni13:	PRINTF	<"RTL8139 not installed - syntax error",13,10>
	sub	bx,bx			; (nothing to keep)
ni14:	mov	cx,bx
	pop	bx
	pop	es
	ASSUME	DS:NOTHING
	mov	es:[bx].DDPI_END._OFF,cx
	mov	es:[bx].DDPI_END._SEG,cs
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	rt_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pci_sel
;
; Selects a PCI configuration register (a dword write to PCI_ADDR).
;
; Inputs:
;	AL = register (a multiple of 4)
;	BX = bus (BH), and device and function (BL)
;
; Outputs:
;	DX -> PCI_DATA
;
; Modifies:
;	AX (and EAX's high word), DX
;
; Called by:
;	rt_init
;
DEFPROC	pci_sel
	push	ax
	mov	ah,high PCI_ENABLE
	mov	al,bh			; AX = enable bit and bus
	db	66h,0C1h,0E0h,10h	; SHL EAX,16
	pop	ax			; (EAX's high word stays)
	mov	ah,bl			; AX = device, function, and register
	mov	dx,PCI_ADDR
	db	66h
	out	dx,ax			; OUT DX,EAX
	mov	dl,low PCI_DATA
	ret
ENDPROC	pci_sel

;
; RT_IDS are the vendor and device IDs that we look for: Realtek's, D-Link's
; (DFE-530TX+ and DFE-538TX, and DFE-690TXD), and Accton's (SMC 1211TX).
;
RT_IDS		dw	10ECh,8139h
		dw	1186h,1300h
		dw	1186h,1340h
		dw	1113h,1211h
RT_IDS_LEN	equ	$ - RT_IDS

RT_NONE		db	"no adapter",0
RT_NOMEM	db	"insufficient memory",0
RT_NORESP	db	"adapter not responding",0
rt_verbose	db	0		; nonzero for /V

CODE	ends

	end
