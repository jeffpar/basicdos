;
; BASIC-DOS CD-ROM Controller (CDC) Device Driver
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This driver supports an ATAPI CD-ROM drive on either of the PC AT's ATA
; interfaces (secondary, ports 170h-177h, or primary, ports 1F0h-1F7h), for
; the CD-ROM drive driver (CDD), which reads the disc through the far entries
; that follow our DDH (see CDCX in cdc.inc); a driver for another kind of
; CD-ROM controller can take its place by providing the same entries.  It's a
; character device only so that it has no drive letter, and it answers no
; requests (other than INIT).
;
; There's no sector buffer here (but CDD has one): a sector (read with a
; 1-sector READ) is a stream of words from the drive's data port (see
; rd_start), of which the caller keeps only the bytes it wants (eg, a file's
; whole sectors go straight to the reader's buffer).  We poll the drive
; instead of waiting for its IRQ, so the interface's interrupts are disabled,
; but only during a command (see cd_cmd), since a hard disk on the same
; interface needs them (the BIOS waits for its IRQ).
;
	BIOSAPI equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	cdc.inc

DEV	group	CODE,DATA

CODE	segment para public 'CODE'

	public	CDC
CDC 	DDH	<offset DEV:ddcdc_end+16,,DDATTR_COLON+DDATTR_CHAR,offset ddcdc_init,-1,2020202020434443h>
	dw	offset DEV:cdc_start		; CDCX (see cdc.inc)
	dw	offset DEV:cdc_xfer
	dw	offset DEV:cdc_end
	dw	offset DEV:cdc_status

;
; ATAPI ports (relative to an interface's first port; the low bytes of the
; two interfaces differ only in bit 7), status bits, and commands.
;
CD_PRIMARY	equ	1F0h		; primary interface's first port
CD_SECONDARY	equ	170h		; secondary interface's first port
CDR_DATA	equ	0		; data
CDR_ERROR	equ	1		; error (in) or features (out)
CDR_COUNTLO	equ	4		; byte count (low byte)
CDR_COUNTHI	equ	5		; byte count (high byte)
CDR_SELECT	equ	6		; drive select
CDR_STATUS	equ	7		; status (in) or command (out)
CDR_CONTROL	equ	206h		; device control (out)

CDS_ERR		equ	01h		; status: error (see CDR_ERROR)
CDS_DRQ		equ	08h		; status: data request
CDS_BSY		equ	80h		; status: busy
CDC_ENABLE	equ	08h		; control: interrupts (bit 3 always set)
CDC_NIEN	equ	0Ah		; control: no interrupts

CDCMD_PACKET	equ	0A0h		; send a packet command
CDCMD_IDPACKET	equ	0A1h		; identify packet device
CDP_SENSE	equ	03h		; packet command: request sense
CDP_READ	equ	28h		; packet command: read (10)
SENSE_ATTN	equ	06h		; sense key: unit attention (new disc)
SENSE_LEN	equ	18		; length of (fixed-format) sense data

CD_TIMEOUT	equ	1092		; ticks that the drive has (a minute)
CD_INITWAIT	equ	18		; ticks that it has at initialization
CD_ATTNS	equ	4		; most unit attentions that we clear

	DEFLONG	cd_lba,0		; LBA of the sector being read
	DEFWORD	cd_left,0		; bytes of the sector not read yet
	DEFWORD	cd_ticks,CD_INITWAIT	; ticks that cd_wait waits
	DEFWORD	cd_base,CD_SECONDARY	; interface's first port (ie, data)
	DEFWORD	cd_ctlp,0		; interface's device control port
	DEFBYTE	cd_hold,0		; 2nd byte of the last word read
	DEFBYTE	cd_drv,0A0h		; drive select (A0h master, B0h slave)
	DEFBYTE	cd_pkt,0,12		; packet command
	DEFBYTE	cd_sense,0,3		; sense data (through the sense key)

        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdc_req
;
; Driver request: every request (other than INIT; see ddcdc_init) fails,
; since the CDD driver uses our exports (see CDCX) instead.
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
;	ddcdc_init (sets DDH_REQUEST)
;
DEFPROC	ddcdc_req,far
	mov	es:[bx].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	ret
ENDPROC	ddcdc_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cdc_start (CDCX_START)
;
; Starts reading a sector of the disc (see cdc_xfer and cdc_end).
;
; Inputs:
;	DX:AX = LBA
;
; Outputs:
;	If carry clear, CX = # bytes in the sector (CD_SECBYTES)
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX
;
; Called by:
;	CDC (see CDCX), cdc_status (via cdc_ret), cdc_xfer (via cdc_ret)
;
DEFPROC	cdc_start,far
	push	dx
	push	si
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[cd_lba].LW,ax
	mov	[cd_lba].HW,dx
	call	rd_start
	mov	cx,[cd_left]
	DEFLBL	cdc_ret,near
	pop	ds
	ASSUME	DS:NOTHING
	pop	si
	pop	dx
	ret
ENDPROC	cdc_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cdc_xfer (CDCX_XFER)
;
; Reads bytes of the sector (or sectors) to a buffer, or skips them.
;
; Inputs:
;	CX = # bytes
;	ES:DI -> buffer (or ES = 0 to skip the bytes)
;
; Outputs:
;	If carry clear, AX = # bytes left in the sector, and DI advanced
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	CDC (see CDCX)
;
DEFPROC	cdc_xfer,far
	push	dx
	push	si
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ax,es
	test	ax,ax			; is there a buffer?
	jnz	cx1			; yes
	call	rd_skip
	jmp	short cx2
cx1:	call	rd_copy
cx2:	jc	cx9
	mov	ax,[cd_left]
cx9:	jmp	cdc_ret
ENDPROC	cdc_xfer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cdc_end (CDCX_END)
;
; Finishes reading the sector (discarding whatever's left of it).
;
; Inputs:
;	None
;
; Outputs:
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX
;
; Called by:
;	CDC (see CDCX)
;
DEFPROC	cdc_end,far
	push	cx
	push	dx
	push	si
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	call	rd_end
	pop	ds
	ASSUME	DS:NOTHING
	pop	si
	pop	dx
	pop	cx
	ret
ENDPROC	cdc_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cdc_status (CDCX_STATUS)
;
; Asks the drive if it's ready (TEST UNIT READY); if not, the sense data says
; whether the disc has changed (UNIT ATTENTION) or the drive isn't ready (eg,
; there's no disc).  A drive can have several unit attentions to report (eg,
; a reset and a new disc), each of which fails one command, so we ask again
; (up to CD_ATTNS times) until there are no more.
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear, AX = MC_UNCHANGED (ready) or MC_CHANGED (new disc)
;	If carry set, AL = DDERR_* error code (eg, DDERR_NOTREADY)
;
; Modifies:
;	AX, CX
;
; Called by:
;	CDC (see CDCX)
;
DEFPROC	cdc_status,far
	push	dx
	push	si
	push	ds
	push	di
	push	es
	push	bx
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	push	ds
	pop	es
	mov	bx,CD_ATTNS		; BX = # unit attentions to clear
cs1:	mov	di,offset cd_pkt
	mov	cx,size cd_pkt / 2
	sub	ax,ax
	rep	stosw			; zero packet (TEST UNIT READY)
	call	cd_cmd
	jnc	cs7
	mov	[cd_pkt],CDP_SENSE
	mov	[cd_pkt+4],SENSE_LEN
	call	cd_cmd			; AX = # bytes of sense data
	jc	cs9
	mov	[cd_left],ax
	mov	di,offset cd_sense
	mov	cx,size cd_sense
	call	rd_copy			; read the sense key (in byte 2)
	jc	cs9
	call	rd_end
	jc	cs9
	mov	al,[cd_sense+2]
	and	al,0Fh			; AL = sense key
	cmp	al,SENSE_ATTN		; has the disc changed?
	mov	al,DDERR_NOTREADY
	stc
	jne	cs9			; no, so the drive isn't ready
	dec	bx			; ask again?
	jnz	cs1			; yes
	jmp	short cs6
cs7:	mov	ax,MC_UNCHANGED
	cmp	bl,CD_ATTNS		; any unit attentions?
	je	cs9			; no (and carry is clear)
cs6:	mov	ax,MC_CHANGED
	clc
cs9:	pop	bx
	pop	es
	pop	di
	jmp	cdc_ret
ENDPROC	cdc_status

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_start
;
; Starts reading the sector at cd_lba (READ, with a 1-sector transfer), which
; the drive then sends as a stream of words from its data port (see rd_byte,
; rd_copy, and rd_skip), until rd_end finishes it.
;
; Inputs:
;	cd_lba = LBA
;
; Outputs:
;	If carry clear, cd_left = CD_SECBYTES
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	cdc_start, rd_byte
;
DEFPROC	rd_start
	mov	si,offset cd_pkt
	mov	word ptr [si],CDP_READ
	mov	ax,[cd_lba].HW
	xchg	al,ah
	mov	[si+2],ax		; LBA (big-endian)
	mov	ax,[cd_lba].LW
	xchg	al,ah
	mov	[si+4],ax
	mov	word ptr [si+6],0
	mov	word ptr [si+8],1	; transfer length (big-endian, at 7-8)
	call	cd_cmd			; AX = # bytes of data
	jc	rs9
	mov	[cd_left],ax
	cmp	ax,CD_SECBYTES		; a whole sector?
	je	rs9			; yes (and carry is clear)
	call	rd_end
	mov	al,DDERR_RDFAULT
	stc
rs9:	ret
ENDPROC	rd_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_end
;
; Finishes reading the sector (discarding whatever's left of it), and waits
; for the drive to finish the command.
;
; Inputs:
;	cd_left = # bytes not read yet
;
; Outputs:
;	If carry clear, cd_left is zero
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	cdc_end, cdc_status, rd_byte, rd_start
;
DEFPROC	rd_end
	mov	cx,[cd_left]
	shr	cx,1			; CX = # words not read yet
	mov	dx,[cd_base]
	jcxz	re2
re1:	in	ax,dx
	loop	re1
re2:	mov	[cd_left],cx
	jmp	cd_next
ENDPROC	rd_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_byte
;
; Reads the next byte of the sector, continuing with the next sector if the
; sector has been read (eg, for a path table entry that spans two sectors).
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear, AL = byte
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX
;
; Called by:
;	rd_copy, rd_skip
;
DEFPROC	rd_byte
	test	byte ptr [cd_left],1	; is the 2nd byte of a word left?
	jnz	rb2			; yes
	cmp	[cd_left],0		; has the sector been read?
	jne	rb1			; no
	push	cx
	push	dx
	push	si
	call	rd_end
	jc	rb0
	add	[cd_lba].LW,1
	adc	[cd_lba].HW,0
	call	rd_start
rb0:	pop	si
	pop	dx
	pop	cx
	jc	rb9
rb1:	push	dx
	mov	dx,[cd_base]
	in	ax,dx
	pop	dx
	mov	[cd_hold],ah
	dec	[cd_left]
	ret
rb2:	mov	al,[cd_hold]
	dec	[cd_left]
rb9:	ret
ENDPROC	rd_byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_skip
;
; Skips bytes of the sector (or sectors).
;
; Inputs:
;	CX = # bytes
;
; Outputs:
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX
;
; Called by:
;	cdc_xfer
;
DEFPROC	rd_skip
	clc
	jcxz	rk9
rk1:	call	rd_byte
	jc	rk9
	loop	rk1
rk9:	ret
ENDPROC	rd_skip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_copy
;
; Copies bytes of the sector (or sectors) to a buffer, a word at a time when
; it can.
;
; Inputs:
;	CX = # bytes
;	ES:DI -> buffer
;
; Outputs:
;	If carry clear, DI advanced
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	cdc_status, cdc_xfer
;
DEFPROC	rd_copy
rc1:	jcxz	rc8
	test	byte ptr [cd_left],1	; is the 2nd byte of a word left?
	jnz	rc3			; yes
	push	bx
	push	dx
	mov	bx,cx
	shr	bx,1			; BX = # words wanted
	mov	ax,[cd_left]
	shr	ax,1			; AX = # words left in the sector
	cmp	bx,ax
	jbe	rc2
	xchg	bx,ax			; BX = # words to copy
rc2:	test	bx,bx
	jz	rc2b
	sub	cx,bx
	sub	cx,bx
	sub	[cd_left],bx
	sub	[cd_left],bx
	mov	dx,[cd_base]
rc2a:	in	ax,dx
	stosw
	dec	bx
	jnz	rc2a
	pop	dx
	pop	bx
	jmp	rc1
rc2b:	pop	dx
	pop	bx
rc3:	call	rd_byte
	jc	rc9
	stosb
	dec	cx
	jmp	rc1
rc8:	clc
rc9:	ret
ENDPROC	rd_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cd_cmd
;
; Sends the packet command in cd_pkt to the drive, and waits for its data (up
; to a sector) or for it to finish.  cd_next is the same, except that it just
; waits (eg, after a sector's data has been read; see rd_end).
;
; The interface's interrupts are disabled until the command finishes (or
; fails), since we poll; they're enabled again for any other drive on the
; interface (eg, a hard disk that the BIOS reads).
;
; Inputs:
;	cd_pkt = packet command
;
; Outputs:
;	If carry clear, AX = # bytes of data the drive has ready (or zero)
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	cdc_status, rd_end (via cd_next), rd_start
;
DEFPROC	cd_cmd
	call	cd_wait			; DX = status port
	jc	cc6
	dec	dx			; DX = drive select port
	mov	al,[cd_drv]
	out	dx,al
	mov	al,CDC_NIEN
	call	cd_ctl			; we poll, so no interrupts
	call	cd_wait			; DX = status port
	jc	cc6
	sub	dl,CDR_STATUS - CDR_ERROR
	mov	al,0
	out	dx,al			; features: PIO (no DMA)
	add	dl,CDR_COUNTLO - CDR_ERROR
	out	dx,al			; most bytes at a time: a sector
	inc	dx
	mov	al,CD_SECBYTES SHR 8
	out	dx,al
	inc	dx
	inc	dx			; DX = command port
	mov	al,CDCMD_PACKET
	out	dx,al
	call	cd_wait			; DX = status port
	jc	cc6
	test	al,CDS_DRQ		; is the drive ready for the packet?
	jz	cc8			; no
	sub	dl,CDR_STATUS		; DX = data port
	mov	si,offset cd_pkt
	mov	cx,size cd_pkt / 2
cc1:	lodsw
	out	dx,ax
	loop	cc1
	DEFLBL	cd_next,near
	call	cd_wait			; DX = status port
	jc	cc6
	test	al,CDS_ERR		; did the command fail?
	jnz	cc8			; yes
	test	al,CDS_DRQ		; is there data?
	mov	ax,0
	jz	cc6			; no (and carry is clear)
	dec	dx
	dec	dx			; DX = byte count (high byte) port
	in	al,dx
	mov	ah,al
	dec	dx
	in	al,dx			; AX = # bytes
	ret
cc8:	sub	dl,CDR_STATUS - CDR_ERROR
	in	al,dx			; AL = sense key (in bits 7-4)
	and	al,0F0h
	cmp	al,20h			; is the drive not ready (eg, no disc)?
	mov	al,DDERR_NOTREADY
	je	cc9			; yes
	mov	al,DDERR_RDFAULT
cc9:	stc
;
; The command has finished (or failed), so interrupts are enabled again
; (cd_ctl doesn't change the flags).
;
cc6:	xchg	cx,ax
	mov	al,CDC_ENABLE
	call	cd_ctl
	xchg	ax,cx
	ret
ENDPROC	cd_cmd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cd_ctl
;
; Writes the interface's device control port.
;
; Inputs:
;	AL = CDC_ENABLE or CDC_NIEN
;
; Outputs:
;	None (the flags are unchanged)
;
; Modifies:
;	DX
;
; Called by:
;	cd_cmd, ddcdc_init
;
DEFPROC	cd_ctl
	mov	dx,[cd_ctlp]
	out	dx,al
	ret
ENDPROC	cd_ctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cd_wait
;
; Waits until the drive isn't busy, for up to cd_ticks timer ticks.  A drive
; has 400ns to set its status after a command (or drive select), so we read
; the status port a few times before believing it.
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear, AL = status and DX = status port
;	If carry set, AL = DDERR_NOTREADY (the drive is still busy)
;
; Modifies:
;	AX, DX
;
; Called by:
;	cd_cmd, ddcdc_init
;
DEFPROC	cd_wait
	push	bx
	push	cx
	push	bp
	mov	bx,[cd_ticks]
	sub	bp,bp
cw1:	mov	dx,[cd_base]
	add	dl,CDR_STATUS
	mov	cx,5
cw2:	in	al,dx			; (only the last read counts)
	loop	cw2
	test	al,CDS_BSY		; is the drive busy?
	jz	cw9			; no (and carry is clear)
	mov	ah,TIME_GETTICKS
	int	INT_TIME		; DX = low word of the tick count
	cmp	dx,bp			; another tick?
	je	cw1			; no
	mov	bp,dx
	dec	bx			; out of ticks?
	jnz	cw1			; no
	mov	al,DDERR_NOTREADY
	stc
cw9:	pop	bp
	pop	cx
	pop	bx
	ret
ENDPROC	cd_wait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdc_init
;
; Driver initialization: looks for an ATAPI CD-ROM drive (the master, then
; the slave) on the secondary interface, and then on the primary.  If there's
; none, the driver isn't needed (and neither is the CDD driver).
;
; Any other drive (eg, a hard disk) rejects IDENTIFY PACKET DEVICE, and its
; interface's interrupts are disabled only while we ask.
;
; Inputs:
;	ES:BX -> DDPI
;
; Outputs:
;	DDPI's DDPI_END updated
;
; Modifies:
;	Any
;
; Called by:
;	CDC
;
DEFPROC	ddcdc_init,far
	push	es
	push	bx
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ds:[0].DDH_REQUEST,offset DEV:ddcdc_req
	sub	bx,bx			; BX = end of driver (none)
ci1:	mov	dx,[cd_base]
	add	dx,CDR_CONTROL
	mov	[cd_ctlp],dx
	sub	dx,CDR_CONTROL - CDR_STATUS
	in	al,dx
	inc	al			; nothing there (FFh)?
	jz	ci5			; right, so no interface
ci2:	mov	al,CDC_NIEN
	call	cd_ctl			; we poll, so no interrupts
	mov	dx,[cd_base]
	add	dl,CDR_SELECT
	mov	al,[cd_drv]
	out	dx,al
	sub	si,si			; SI = general configuration (none)
	call	cd_wait			; DX = status port
	jc	ci4
	mov	al,CDCMD_IDPACKET
	out	dx,al
	call	cd_wait
	jc	ci4
	test	al,CDS_DRQ		; any identification data?
	jz	ci4			; no
	sub	dl,CDR_STATUS		; DX = data port
	in	ax,dx			; AX = general configuration
	xchg	si,ax
	mov	cx,255
ci3:	in	ax,dx			; (discard the rest of the data)
	loop	ci3
	call	cd_wait
ci4:	mov	al,CDC_ENABLE
	call	cd_ctl
	and	si,0DF00h		; an ATAPI (bits 15-14 = 10b) CD-ROM
	cmp	si,8500h		; (bits 12-8 = 05h) device?
	je	ci7			; yes
	xor	[cd_drv],10h		; try the other drive
	test	[cd_drv],10h		; is that the slave?
	jnz	ci2			; yes
ci5:	xor	byte ptr [cd_base],CD_PRIMARY XOR CD_SECONDARY
	js	ci1			; try the primary interface next
	jmp	short ci8
ci7:	mov	[cd_ticks],CD_TIMEOUT
	mov	bx,offset ddcdc_init	; we keep everything before this
ci8:	mov	cx,bx
	pop	bx
	pop	es
	mov	es:[bx].DDPI_END._OFF,cx
	ret
ENDPROC	ddcdc_init

CODE	ends

DATA	segment para public 'DATA'

ddcdc_end	db	16 dup(0)

DATA	ends

	end
