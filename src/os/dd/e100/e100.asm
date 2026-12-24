;
; BASIC-DOS E100 Driver (E100.SYS)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; E100.SYS is a character driver named ETH for an Intel EtherExpress PRO/100
; (an 82557, 82558, or 82559 PCI Ethernet adapter), which a DEVICE= line in
; CONFIG.BD loads, optionally with /V to report the adapter's port and
; address (or why the driver isn't installed), and /P to receive every
; frame, not only those sent to the adapter's address or to every host (for
; a raw context; see TCP.SYS).  It finds the adapter on a PCI bus (with
; configuration mechanism #1, so it needs an 80386 or later),
; and uses its I/O ports (BAR 1).  The adapter is a bus master: it reads its
; commands and writes received frames in a DMA block that the driver gets
; from CPU at startup, using the block's physical address, in real mode or
; protected mode.  Programs don't open ETH (every request fails); instead,
; TCP.SYS finds the driver in DD_LIST and calls the entries that follow its
; DDH (see ETHX in eth.inc).  The driver doesn't use the adapter's interrupt:
; TCP.SYS polls for frames (ETHX_RECV), and ETHX_SEND waits until the
; adapter has sent the last frame.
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
	include	e100.inc

DEV	group	CODE
CODE	segment word public 'CODE'

;
; A character driver named "ETH", whose ETHX entries follow its DDH.
;
ETH	DDH	<-1,-1,DDATTR_COLON+DDATTR_CHAR,offset e1_init,0,2020202020485445h>
	dw	offset eth_addr		; ETHX (see eth.inc)
	dw	offset eth_send
	dw	offset eth_recv
	dw	offset eth_read
	dw	offset eth_done
	dw	offset eth_stat

	DEFWORD	e1_port,0		; the adapter's CSR port (from BAR 1)
	DEFWORD	e1_sel,0		; the DMA block's selector (or segment)
	DEFWORD	e1_cur,DMA_RFD		; the next RFD to read
	DEFWORD	e1_pos,0		; the next byte of its frame to read
	DEFLONG	e1_phys,0		; the DMA block's physical address
e1_mac	db	6 dup (0)		; the adapter's address (EEPROM)
e1_stats ETHS	<0,0,0,0,0,0,0,0,0>	; the adapter's counters
;
; E1_TALLY's pairs (dump offset, ETHS offset) add the 82557's counters (the
; low words of its total collisions, CRC errors, alignment errors, resource
; errors, and overruns) to ours.
;
E1_TALLY	db	8*4,ETHS_COLL
		db	10*4,ETHS_CRC
		db	11*4,ETHS_ALIGN
		db	12*4,ETHS_MISSED
		db	13*4,ETHS_MISSED
E1_TALLY_LEN	equ	($ - E1_TALLY) / 2

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; e1_req
;
; Driver request: every request (other than INIT; see e1_init) fails, since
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
;	e1_init (sets DDH_REQUEST)
;
DEFPROC	e1_req,far
	mov	es:[bx].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	ret
ENDPROC	e1_req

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
	mov	si,offset e1_mac
	mov	cx,size e1_mac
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
; Once the adapter has sent its last frame (counting it as an error if it
; wasn't sent), copies a frame's two parts to the TCB, and starts the CU on
; it (the adapter pads a frame shorter than ETH_MIN).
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
	push	bp
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	mov	bp,sp			; BP -> ES, DS, and DI
	push	cx
	push	bx
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	es,[e1_sel]
	mov	bx,DMA_TCB
	cmp	[e1_stats].ETHS_TX,0	; was a frame sent before?
	je	es1			; no
	call	e1_wait			; wait until it's done
	test	byte ptr es:[bx+1],high CB_OK
	jnz	es1			; it was sent
	inc	[e1_stats].ETHS_TXERR
es1:	inc	[e1_stats].ETHS_TX
	mov	di,bx			; ES:DI -> TCB
	sub	ax,ax
	stosw				; CB_STATUS
	mov	ax,CB_EL OR CB_TX
	stosw				; CB_CMD
	sub	ax,ax
	stosw
	stosw				; CB_LINK (unused)
	dec	ax
	stosw
	stosw				; CB_PARMS: no TBD array
	pop	bx
	pop	cx
	mov	ax,cx
	add	ax,bx
	or	ah,high TCB_EOF
	stosw				; the frame's length
	mov	ax,TCB_THRESH
	stosw				; (and no TBDs)
	push	ds
	mov	ds,[bp+2]		; DS:SI -> first part
	ASSUME	DS:NOTHING
	rep	movsb
	mov	ds,[bp]
	mov	si,[bp+4]		; DS:SI -> second part
	mov	cx,bx
	rep	movsb
	pop	ds
	ASSUME	DS:CODE
	mov	ax,DMA_TCB
	mov	bl,CUC_START
	call	e1_exec
	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	pop	bp
	ret
ENDPROC	eth_send

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_recv (ETHX_RECV)
;
; If the adapter has stored a frame in the next RFD, and it's OK, starts
; reading it; a frame that isn't OK is dropped.  Otherwise, if the RU isn't
; ready (ie, it filled the last free RFD, and dropped frames after that),
; restarts it at that RFD.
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
	mov	es,[e1_sel]
	mov	bx,[e1_cur]
	mov	ax,es:[bx+CB_STATUS]
	test	ah,high CB_C		; has it stored a frame?
	jnz	ev2			; yes
	mov	dx,[e1_port]		; DX -> CSR_STAT
	in	al,dx
	and	al,RUS_MASK
	cmp	al,RUS_READY		; is the RU ready?
	je	ev1			; yes
	inc	[e1_stats].ETHS_OVER
	xchg	ax,bx			; AX = the RFD
	mov	bl,RUC_START
	call	e1_exec
ev1:	stc
	jmp	short ev9
ev2:	test	ah,high CB_OK		; is the frame OK?
	jnz	ev3			; yes
	inc	[e1_stats].ETHS_BAD
	push	cs
	call	near ptr eth_done	; drop it
	stc
	jmp	short ev9
ev3:	mov	cx,es:[bx+RFD_COUNT]
	and	ch,3Fh			; CX = the frame's length
	lea	ax,[bx+CB_DATA]
	mov	[e1_pos],ax
	inc	[e1_stats].ETHS_RX	; (carry clear)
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
	mov	si,[e1_pos]
	add	[e1_pos],cx
	mov	ds,[e1_sel]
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
; Gives the frame's RFD back to the adapter, as the new end of the ring (EL),
; before taking EL off the RFD before it.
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
;	ETH (see ETHX), eth_recv
;
DEFPROC	eth_done,far
	push	ax
	push	bx
	push	ds
	push	es
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	es,[e1_sel]
	mov	bx,[e1_cur]
	sub	ax,ax
	mov	es:[bx+CB_STATUS],ax
	mov	es:[bx+RFD_COUNT],ax
	mov	word ptr es:[bx+CB_CMD],CB_EL
	cmp	bx,DMA_RFD		; the first RFD?
	jne	ed1			; no
	add	bx,RFD_LEN * RFD_MAX	; yes, so the one before it is the last
ed1:	mov	es:[bx+CB_CMD-RFD_LEN],ax
	add	bx,RFD_LEN
	cmp	bx,DMA_LEN		; past the last?
	jb	ed2			; no
	sub	bx,RFD_LEN * RFD_MAX
ed2:	mov	[e1_cur],bx
	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	bx
	pop	ax
	ret
ENDPROC	eth_done

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_stat (ETHX_STAT)
;
; Copies the adapter's counters, after adding the 82557's to them (see
; E1_TALLY), which it dumps and resets.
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
	push	bx
	push	cx
	push	dx
	push	si
	push	ds
	push	es
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	es,[e1_sel]
	mov	bx,DMA_DUMP + DUMP_SIG
	mov	word ptr es:[bx],0
	push	bx
	mov	bl,CUC_DUMPRESET
	call	e1_exec
	pop	bx
	call	e1_wait			; is the dump done?
	jz	et2			; no
	mov	si,offset E1_TALLY
	mov	cx,E1_TALLY_LEN
et1:	lodsw				; AL = dump offset, AH = ETHS offset
	mov	bl,al
	mov	bh,0
	mov	dx,es:[bx+DMA_DUMP]
	mov	bl,ah
	add	word ptr [e1_stats+bx],dx
	loop	et1
et2:	pop	es
	mov	si,offset e1_stats
	mov	cx,size ETHS / 2
	rep	movsw
	pop	ds
	ASSUME	DS:NOTHING
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	eth_stat

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; e1_exec
;
; Once the adapter has accepted its last command, gives it another, with the
; physical address of a DMA block offset as its pointer (or, at e1_cmd, the
; pointer in DX:AX).
;
; Inputs:
;	AX = DMA block offset (or DX:AX = pointer, at e1_cmd)
;	BL = command (a CUC and/or RUC)
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	eth_send, eth_recv, eth_stat, e1_init
;
DEFPROC	e1_exec
	ASSUME	DS:CODE
	sub	dx,dx
	add	ax,[e1_phys].LW
	adc	dx,[e1_phys].HW		; DX:AX = physical address
	DEFLBL	e1_cmd,near
	push	dx
	push	ax
	mov	dx,[e1_port]
	add	dx,CSR_CMD
	sub	cx,cx
ex1:	in	al,dx
	test	al,al			; has the last command been accepted?
	loopnz	ex1			; not yet
	add	dx,CSR_PTR - CSR_CMD
	pop	ax
	out	dx,ax
	inc	dx
	inc	dx
	pop	ax
	out	dx,ax
	sub	dx,CSR_PTR + 2 - CSR_CMD
	mov	al,bl
	out	dx,al
	ret
ENDPROC	e1_exec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; e1_wait
;
; Waits (for at least 65536 port reads) until the adapter sets bit 15 of a
; word in the DMA block: a CB's C bit, or the signature of a counter dump.
;
; Inputs:
;	ES:BX -> word
;	DS = our data
;
; Outputs:
;	ZF clear if set, ZF set if not
;
; Modifies:
;	AL, CX, DX
;
; Called by:
;	eth_send, eth_stat, e1_init
;
DEFPROC	e1_wait
	ASSUME	DS:CODE
	mov	dx,[e1_port]
	sub	cx,cx
ew1:	test	byte ptr es:[bx+1],80h	; is bit 15 set?
	jnz	ew9			; yes
	in	al,dx			; (a short delay)
	loop	ew1
ew9:	ret
ENDPROC	e1_wait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; e1_init
;
; Checks DDPI_BUFPTR's arguments for /V and /P (which changes E1_CONFIG, to
; receive every frame; anything else is a syntax error; DDPI_VERBOSE, from a
; V boot key, also acts as /V), and on an 80386 or later with a PCI bus,
; looks for the adapter (an Intel device in E1_IDS, on one of the first
; PCI_BUSES buses), gets its port from BAR 1, and the DMA block from
; CPU, enables its ports and bus mastering, resets it, reads its address from
; its EEPROM, sets up the DMA block's RFD ring, and sets up the adapter (CU
; and RU bases of zero, so that pointers are physical addresses, E1_CONFIG,
; its address, and the dump address), and starts its RU; otherwise, or if the
; adapter doesn't finish the setup, the driver isn't installed (DDPI_END is
; zero).  With /V, we report the port and the adapter's address (so that a
; real adapter can be checked), or why the driver isn't installed.  Everything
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
DEFPROC	e1_init,far
	push	es
	push	bx
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ds:[0].DDH_REQUEST,offset e1_req
	mov	al,es:[bx].DDPI_VERBOSE
	mov	[e1_verbose],al		; nonzero for a V boot key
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
	or	byte ptr [E1_CONFIG+15],CFG15_PRO
	or	byte ptr [E1_CONFIG+21],CFG21_GROUPS
	jmp	ni1
ni1b:	cmp	al,'v'			; /V?
	jne	ni1a			; no, so it's a syntax error
	mov	[e1_verbose],al
	jmp	ni1
ni1a:	jmp	ni13
ni2:	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU	; AH = CPUF_* flags
	mov	si,offset E1_NONE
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
	cmp	ax,INTEL_VENDOR
	jne	ni3b
	inc	dx
	inc	dx
	in	ax,dx			; AX = device ID
	mov	di,offset E1_IDS
	mov	cx,E1_IDS_LEN
	push	ds
	pop	es
	repne	scasw			; is it one of ours?
	je	ni4			; yes
ni3b:	add	bx,8			; the next device
	cmp	bh,PCI_BUSES
	jb	ni3
ni2a:	jmp	ni9
ni4:	mov	al,PCI_BAR1
	call	pci_sel
	in	ax,dx
	test	al,1			; is it an I/O BAR?
	jz	ni2a			; no
	and	al,0FCh
	mov	[e1_port],ax
	push	bx
	mov	di,DMA_LEN
	sub	si,si			; SI:DI = length
	mov	bx,ds			; BX = owner (our block)
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_LOW
	call	far ptr DDINT_CPU	; AX = selector, DX:CX = address
	pop	bx
	mov	si,offset E1_NOMEM
	jc	ni2a
	mov	[e1_sel],ax
	mov	[e1_phys].LW,cx
	mov	[e1_phys].HW,dx
	mov	al,PCI_CMD
	call	pci_sel
	in	ax,dx
	or	al,PCICMD_IO OR PCICMD_MASTER
	out	dx,ax
	call	e1_reset
;
; Read the first 3 words of the EEPROM (our address), finding the address
; length with the first.
;
	sub	si,si			; SI = word address
	mov	cl,0			; CL = address bits (not known yet)
	mov	di,offset e1_mac
ni5:	mov	bx,si
	call	ee_read
	mov	[di],ax
	inc	di
	inc	di
	inc	si
	cmp	si,3
	jb	ni5
;
; Set up the RFD ring (each RFD's link is the next one's physical address),
; whose last RFD is the end of the list, and the configure and IA setup CBs.
;
	mov	es,[e1_sel]
	mov	di,DMA_RFD
	mov	cx,RFD_MAX
ni6:	sub	ax,ax
	stosw				; CB_STATUS
	cmp	cx,1			; the last one?
	jne	ni6a			; no
	mov	ah,high CB_EL
ni6a:	stosw				; CB_CMD
	lea	ax,[di+RFD_LEN-CB_LINK]
	jne	ni6b
	mov	ax,DMA_RFD
ni6b:	cwd
	add	ax,[e1_phys].LW
	adc	dx,[e1_phys].HW
	stosw
	xchg	ax,dx
	stosw				; CB_LINK
	mov	ax,-1
	stosw
	stosw				; (unused)
	inc	ax
	stosw				; RFD_COUNT
	mov	ax,RFD_LEN - CB_DATA
	stosw				; RFD_SIZE
	add	di,RFD_LEN - CB_DATA
	loop	ni6
	mov	di,DMA_TCB
	sub	ax,ax
	stosw				; CB_STATUS
	mov	al,CB_CONFIG
	stosw				; CB_CMD
	mov	ax,DMA_IA
	cwd
	add	ax,[e1_phys].LW
	adc	dx,[e1_phys].HW
	stosw
	xchg	ax,dx
	stosw				; CB_LINK
	mov	si,offset E1_CONFIG
	mov	cx,E1_CONFIG_LEN
	rep	movsb
	mov	di,DMA_IA
	sub	ax,ax
	stosw				; CB_STATUS
	mov	ax,CB_EL OR CB_IASETUP
	stosw				; CB_CMD
	stosw
	stosw				; CB_LINK (unused, since EL is set)
	mov	si,offset e1_mac
	movsw
	movsw
	movsw
;
; The CU and RU bases are zero, so every pointer is a physical address.
;
	sub	ax,ax
	cwd				; DX:AX = zero
	mov	bl,CUC_CUBASE OR RUC_RUBASE
	call	e1_cmd
	mov	ax,DMA_TCB
	mov	bl,CUC_START
	call	e1_exec
	mov	bx,DMA_IA
	call	e1_wait			; did it finish the setup?
	mov	si,offset E1_NORESP
	jz	ni8			; no
	mov	ax,DMA_DUMP
	mov	bl,CUC_DUMPADDR
	call	e1_exec
	mov	ax,DMA_RFD
	mov	bl,RUC_START
	call	e1_exec
	mov	bx,offset e1_init	; we keep everything before this
	jmp	short ni10
ni8:	call	e1_reset		; stop the adapter
	push	si
	mov	cx,[e1_sel]
	mov	dx,-1
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU
	pop	si
ni9:	sub	bx,bx			; BX = end of driver (none)
ni10:	cmp	[e1_verbose],0		; /V?
	jne	ni10a			; yes
	jmp	ni14
ni10a:	test	bx,bx			; installed?
	jz	ni12			; no, so report why (SI)
	push	bx
	mov	si,offset e1_mac + size e1_mac
	mov	cx,size e1_mac
ni11:	dec	si
	mov	al,[si]
	mov	ah,0
	push	ax
	loop	ni11
	push	[e1_port]
	DOSUTIL	PRINTF
	db	"E100 "
	VERSION_STR
	db	" port %xh address %02x:%02x:%02x:%02x:%02x:%02x",13,10,13,10,0
	add	sp,(size e1_mac + 1) * 2
	pop	bx
	jmp	short ni14
ni12:	PRINTF	<"E100 not installed - %s",13,10,13,10>,si
	jmp	short ni14
ni13:	PRINTF	<"E100 not installed - syntax error",13,10>
	sub	bx,bx			; (nothing to keep)
ni14:	mov	cx,bx
	pop	bx
	pop	es
	ASSUME	DS:NOTHING
	mov	es:[bx].DDPI_END._OFF,cx
	mov	es:[bx].DDPI_END._SEG,cs
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	e1_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; e1_reset
;
; Resets the adapter (a PORT software reset, written a word at a time, low
; word first), waits at least 10us, and masks its interrupts.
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
;	e1_init
;
DEFPROC	e1_reset
	ASSUME	DS:CODE
	mov	dx,[e1_port]
	add	dx,CSR_PORT
	sub	ax,ax
	out	dx,ax
	inc	dx
	inc	dx
	out	dx,ax
	mov	cx,1000
er1:	in	al,dx			; (each read takes at least 100ns)
	loop	er1
	sub	dx,CSR_PORT + 2 - CSR_MASK
	mov	al,MASK_M
	out	dx,al
	ret
ENDPROC	e1_reset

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
;	e1_init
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

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ee_read
;
; Reads a word from the adapter's serial EEPROM (a 93C46 with 6 address bits,
; or a larger one with up to 8): a start bit, the read opcode (10b), and the
; address (MSB first), after which the EEPROM drives a dummy zero, and then
; the word's 16 bits (MSB first).  If the address length isn't known yet, the
; address must be zero, and the dummy zero ends it.
;
; Inputs:
;	BL = word address
;	CL = address bits (or 0 if not known yet)
;	DS = our data
;
; Outputs:
;	AX = word
;	CL = address bits
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	e1_init
;
DEFPROC	ee_read
	ASSUME	DS:CODE
	mov	dx,[e1_port]
	add	dx,CSR_EECTL
	mov	ah,EE_DI
	call	ee_clk			; the start bit
	call	ee_clk			; and the opcode (10b)
	mov	ah,0
	call	ee_clk
	mov	ch,cl			; CH = address bits (or 0)
	mov	cl,EE_ADDRMAX
	sub	cl,ch
	shl	bl,cl			; BL = address, from bit 7
	mov	bh,0			; BH = address bits sent
eb1:	mov	ah,0
	shl	bl,1
	jnc	eb2
	mov	ah,EE_DI
eb2:	call	ee_clk			; carry set if EEDO is high
	sbb	al,al			; AL = 0 for the dummy zero
	inc	bh
	test	ch,ch			; do we know the length?
	jz	eb3			; no
	cmp	bh,ch			; all the bits?
	jb	eb1			; no
	jmp	short eb4
eb3:	test	al,al			; the dummy zero?
	jz	eb4			; yes
	cmp	bh,EE_ADDRMAX
	jb	eb1
eb4:	mov	cl,bh			; CL = address bits
	mov	ah,0
	mov	bx,1			; (a marker bit, for 16 data bits)
eb5:	call	ee_clk
	rcl	bx,1			; shift EEDO in
	jnc	eb5			; until the marker comes out
	mov	al,0
	out	dx,al			; (EECS low)
	call	ee_delay
	xchg	ax,bx			; AX = word
	ret
ENDPROC	ee_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ee_clk
;
; Clocks a bit into the EEPROM (EESK low and then high, with EECS set), and
; gets the EEPROM's output after the rising edge.
;
; Inputs:
;	AH = EE_DI for a 1, or zero
;	DX -> CSR_EECTL
;
; Outputs:
;	Carry set if EEDO is high
;
; Modifies:
;	AL
;
; Called by:
;	ee_read
;
DEFPROC	ee_clk
	mov	al,EE_CS
	or	al,ah
	out	dx,al			; (EESK low)
	call	ee_delay
	or	al,EE_SK
	out	dx,al			; (EESK high)
	call	ee_delay
	in	al,dx
	and	al,EE_DO
	add	al,256 - EE_DO		; carry set if EEDO
	ret
ENDPROC	ee_clk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ee_delay
;
; Waits at least 1us (the EEPROM's slowest clock is 1MHz).
;
; Inputs:
;	DX -> CSR_EECTL
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ee_clk
;
DEFPROC	ee_delay
	push	ax
	push	cx
	mov	cx,16
ey1:	in	al,dx			; (each read takes at least 100ns)
	loop	ey1
	pop	cx
	pop	ax
	ret
ENDPROC	ee_delay

;
; E1_IDS are the device IDs that we look for (82557/8/9, 82559ER, and the
; ICH2's 82562).
;
E1_IDS		dw	1229h,1209h,2449h
E1_IDS_LEN	equ	($ - E1_IDS) / 2
;
; E1_CONFIG is the configure command's 22 bytes (the 82557's defaults, with
; frames shorter than ETH_MIN padded, and broadcasts received).
;
E1_CONFIG	db	16h,08h,00h,00h,00h,00h,32h,03h,01h,00h,2Eh,00h
		db	60h,00h,0F2h,48h,00h,40h,0F2h,80h,3Fh,05h
E1_CONFIG_LEN	equ	$ - E1_CONFIG

E1_NONE		db	"no adapter",0
E1_NOMEM	db	"insufficient memory",0
E1_NORESP	db	"adapter not responding",0
e1_verbose	db	0		; nonzero for /V

CODE	ends

	end
