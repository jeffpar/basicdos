;
; BASIC-DOS CD-ROM Controller (CDC) Device Driver
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This driver supports an ATAPI CD-ROM drive on the PC AT's secondary ATA
; interface (ports 170h-177h), for the CD-ROM drive driver (CDD), which
; reads the disc through the far entries that follow our DDH (see CDCX in
; cdc.inc); a driver for another kind of CD-ROM controller can take its place
; by providing the same entries.  It's a character device only so that it
; has no drive letter, and it answers no requests (other than INIT).
;
; There's no sector buffer: a sector (read with a 1-sector READ) is a stream
; of words from the drive's data port (see rd_start), of which the caller
; keeps only the bytes it wants (eg, a file's bytes go straight to the
; caller's buffer).  We poll the drive, with its interrupts disabled, instead
; of waiting for IRQ 15.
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
; ATAPI ports (on the secondary interface), status bits, and commands.
;
CD_DATA		equ	170h		; data
CD_ERROR	equ	171h		; error (in) or features (out)
CD_COUNTLO	equ	174h		; byte count (low byte)
CD_COUNTHI	equ	175h		; byte count (high byte)
CD_SELECT	equ	176h		; drive select
CD_STATUS	equ	177h		; status (in) or command (out)
CD_CONTROL	equ	376h		; device control (out)

CDS_ERR		equ	01h		; status: error (see CD_ERROR)
CDS_DRQ		equ	08h		; status: data request
CDS_BSY		equ	80h		; status: busy
CDC_NIEN	equ	02h		; control: no interrupts

CDCMD_PACKET	equ	0A0h		; send a packet command
CDCMD_IDPACKET	equ	0A1h		; identify packet device
CDP_SENSE	equ	03h		; packet command: request sense
CDP_READ	equ	28h		; packet command: read (10)
SENSE_ATTN	equ	06h		; sense key: unit attention (new disc)
SENSE_LEN	equ	18		; length of (fixed-format) sense data

CD_TIMEOUT	equ	1092		; ticks that the drive has (a minute)
CD_INITWAIT	equ	18		; ticks that it has at initialization

	DEFLONG	cd_lba,0		; LBA of the sector being read
	DEFWORD	cd_left,0		; bytes of the sector not read yet
	DEFWORD	cd_ticks,CD_INITWAIT	; ticks that cd_wait waits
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
; there's no disc).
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
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	push	ds
	pop	es
	mov	di,offset cd_pkt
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
	mov	ax,MC_CHANGED
	jmp	short cs8
cs7:	mov	ax,MC_UNCHANGED
cs8:	clc
cs9:	pop	es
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
	mov	dx,CD_DATA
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
	mov	dx,CD_DATA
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
	mov	dx,CD_DATA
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
	call	cd_wait
	jc	cc7
	mov	dx,CD_SELECT
	mov	al,[cd_drv]
	out	dx,al
	call	cd_wait
	jc	cc7
	mov	dl,CD_ERROR AND 0FFh
	mov	al,0
	out	dx,al			; features: PIO (no DMA)
	mov	dl,CD_COUNTLO AND 0FFh
	out	dx,al			; most bytes at a time: a sector
	inc	dx
	mov	al,CD_SECBYTES SHR 8
	out	dx,al
	mov	dl,CD_STATUS AND 0FFh
	mov	al,CDCMD_PACKET
	out	dx,al
	call	cd_wait
	jc	cc7
	test	al,CDS_DRQ		; is the drive ready for the packet?
	jz	cc8			; no
	mov	dl,CD_DATA AND 0FFh
	mov	si,offset cd_pkt
	mov	cx,size cd_pkt / 2
cc1:	lodsw
	out	dx,ax
	loop	cc1
	DEFLBL	cd_next,near
	call	cd_wait
	jc	cc7
	test	al,CDS_ERR		; did the command fail?
	jnz	cc8			; yes
	test	al,CDS_DRQ		; is there data?
	mov	ax,0
	jz	cc7			; no (and carry is clear)
	mov	dx,CD_COUNTHI
	in	al,dx
	mov	ah,al
	dec	dx
	in	al,dx			; AX = # bytes
cc7:	ret
cc8:	mov	dx,CD_ERROR
	in	al,dx			; AL = sense key (in bits 7-4)
	and	al,0F0h
	cmp	al,20h			; is the drive not ready (eg, no disc)?
	mov	al,DDERR_NOTREADY
	je	cc9			; yes
	mov	al,DDERR_RDFAULT
cc9:	stc
	ret
ENDPROC	cd_cmd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cd_wait
;
; Waits until the drive isn't busy, for up to cd_ticks timer ticks.
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear, AL = status
;	If carry set, AL = DDERR_NOTREADY (the drive is still busy)
;
; Modifies:
;	AX
;
; Called by:
;	cd_cmd, ddcdc_init
;
DEFPROC	cd_wait
	push	bx
	push	cx
	push	dx
	push	bp
	mov	bx,[cd_ticks]
	sub	bp,bp
cw1:	mov	dx,CD_STATUS
	in	al,dx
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
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	cd_wait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdc_init
;
; Driver initialization: looks for an ATAPI CD-ROM drive (the master, then
; the slave) on the secondary interface, and disables its interrupts.  If
; there's none, the driver isn't needed (and neither is the CDD driver).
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
	mov	dx,CD_STATUS
	in	al,dx
	inc	al			; nothing there (FFh)?
	jz	ci8			; right, so no secondary interface
	mov	dx,CD_CONTROL
	mov	al,CDC_NIEN
	out	dx,al			; we poll, so no interrupts
	mov	al,0A0h			; try the master drive first
ci1:	mov	[cd_drv],al
	mov	dx,CD_SELECT
	out	dx,al
	call	cd_wait
	jc	ci3
	mov	dl,CD_STATUS AND 0FFh
	mov	al,CDCMD_IDPACKET
	out	dx,al
	call	cd_wait
	jc	ci3
	test	al,CDS_DRQ		; any identification data?
	jz	ci3			; no
	mov	dl,CD_DATA AND 0FFh
	in	ax,dx			; AX = general configuration
	xchg	si,ax
	mov	cx,255
ci2:	in	ax,dx			; (discard the rest of the data)
	loop	ci2
	call	cd_wait
	and	si,0DF00h		; an ATAPI (bits 15-14 = 10b) CD-ROM
	cmp	si,8500h		; (bits 12-8 = 05h) device?
	je	ci7			; yes
ci3:	mov	al,[cd_drv]
	add	al,10h			; try the slave drive next
	cmp	al,0B0h
	je	ci1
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
