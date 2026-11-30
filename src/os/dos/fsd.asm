;
; BASIC-DOS File System Driver Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	include	macros.inc
	include	disk.inc
	include	dev.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTNEAR	<dev_request,dev_xfer,sfb_rdret>
	EXTWORD	<dos_data,scb_active>

;
; The services for a volume without a FAT (BPB_FATS is zero; eg, a CD-ROM),
; whose driver supplies its DIRENTs and reads its files (see DDC_FINDENT in
; dev.inc).  A machine with 64K or less doesn't keep this module, which
; follows multi.asm (see basdos.lrf), and set_fault makes each jump to it
; fall through instead, so that every volume there is treated as having a FAT.
;
	DEFBYTE	fsd_dirent,0,DIRENT_SIZE ; for DDC_FINDENT (see find_dirent)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_dirent
;
; The driver of a volume without a FAT (eg, a CD-ROM) supplies the volume's
; DIRENTs, so we give it the name and attributes to match, and it returns the
; next match in fsd_dirent (see DDC_FINDENT in dev.inc).
;
; Inputs:
;	Same as get_dirent
;
; Outputs:
;	Same as get_dirent
;
; Modifies:
;	AX, BX, CX, SI, DS
;
; Called by:
;	get_dirent
;
DEFPROC	find_dirent,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	push	dx
	push	di
	push	es
	xchg	dx,ax			; DX = 1st DIRENT # (or -1)
	push	es
	pop	ds
	ASSUME	DS:DOS
	push	di			; save the BPB pointer
	mov	si,[scb_active]
	push	[si].SCB_DIRCLN		; save the directory
	lea	si,[si].SCB_FILENAME+1	; DS:SI -> name to match
	mov	di,offset fsd_dirent	; ES:DI -> DIRENT buffer
	mov	cx,size DIR_NAME
	rep	movsb
	mov	[di],bl			; DIR_ATTR = search attributes
	pop	bx			; BX = directory
	pop	di			; DI -> BPB again
	mov	al,[di].BPB_DRIVE
	mov	ah,DDC_FINDENT
	les	di,[di].BPB_DEVICE	; ES:DI -> driver
	mov	cx,size DIRENT
	mov	si,offset fsd_dirent	; DS:SI -> DIRENT buffer
	call	dev_request		; AX = bytes returned, DX = DIRENT #
	jc	fd9
	test	ax,ax			; was a DIRENT returned?
	xchg	ax,dx			; AX = DIRENT #
	jnz	fd9			; yes (and carry is clear)
	mov	ax,ERR_NOFILE
	stc
fd9:	pop	es
	pop	di
	pop	dx
	ret
ENDPROC	find_dirent


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_read
;
; The rest of sfb_read, for a file on a volume without a FAT: the driver
; reads the file at the file's position on the volume (see sfb_open) plus
; CURPOS, a 32-bit byte position that the driver gets in place of an LBA and
; offset (see DDC_FINDENT).
;
; Inputs:
;	BX -> SFB
;	CX = # bytes to read (limited to the file's size)
;	DS:DI -> BPB
;	TMP_ES:TMP_DX -> data buffer
;
; Outputs:
;	Continues in sfb_read (at sfb_rdret), with:
;	On success, carry clear, AX = bytes read
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX, SI, DI, ES
;
; Called by:
;	sfb_read
;
DEFPROC	fsd_read,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	dx,[bx].SFB_CURPOS.LW
	mov	ax,[bx].SFB_CURPOS.HW
	add	dx,[bx+SFB_HINTCLN]
	adc	ax,[bx+SFB_HINTIDX]
	push	bx
	xchg	bx,ax			; BX:DX = position
	mov	ah,DDC_READ
	call	dev_xfer		; AX = bytes read
	pop	bx
	jc	fr9
	add	[bx].SFB_CURPOS.LW,ax
	adc	[bx].SFB_CURPOS.HW,0	; (carry is clear)
fr9:	jmp	sfb_rdret
ENDPROC	fsd_read

DOS	ends

	end
