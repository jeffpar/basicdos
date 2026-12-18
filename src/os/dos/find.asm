;
; BASIC-DOS Find Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFFB equ 1
	include	macros.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTNEAR	<chk_filename,fmt_name,get_bpb,get_dirent,scb_release>
	EXTBYTE	<scb_locked>
	EXTWORD	<scb_active>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_ffirst (REG_AH = 4Eh)
;
; Finds the first file that matches the filespec and attributes, and fills in
; the DTA (an FFB) with it.  Its dsk_ffill entry (used by dsk_fnext) fills in
; the DTA from the DIRENT at DS:SI.
;
; Inputs:
;	REG_CX = attribute bits
;	REG_DS:REG_DX -> filespec
;
; Outputs:
;	If found, carry clear, DTA filled in
;	If not found, carry set, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	dsk_fnext (via dsk_ffill), FUNCTBL
;
DEFPROC	dsk_ffirst,DOS
	LOCK_SCB
	mov	al,[bp].REG_CL
	or	al,DIRATTR_SEARCH	; AL = search attributes
	mov	ah,80h			; AH = 80h (filespec)
	mov	si,dx
	mov	ds,[bp].REG_DS		; DS:SI -> filespec
	call	chk_filename
	jc	ff8
	mov	ah,[bp].REG_CL
;
; Fill in the DTA with the relevant bits
;
	DEFLBL	dsk_ffill,near
	ASSUME	DS:NOTHING, ES:NOTHING	; DS:SI -> DIRENT
	mov	bx,[scb_active]
	les	di,cs:[bx].SCB_DTA	; ES:DI -> DTA (FFB)
	stosw				; FFB_DRIVE, FFB_SATTR
	push	cx
	push	si
	mov	cx,size FCB_NAME
	lea	si,[bx].SCB_FILENAME + 1; FFB_FILESPEC
	REPS	MOVS,ES,CS,BYTE
	X32	<mov ax,cs:[bx].SCB_DIRCLN>
	X32	<stosw>			; FFB_DIRCLN
	pop	si
	pop	cx
	add	di,size FFB_RESERVED + 2 - CLN_SIZE
;
; The DTA can be anywhere (eg, EXISTS uses one on the stack), so verify at
; assembly time that the fields stored above leave DI at FFB_DIRNUM.
;
	ASSERT	<2 + size FCB_NAME + 2 + size FFB_RESERVED>,EQ,<FFB_DIRNUM>
	xchg	ax,cx
	stosw				; FFB_DIRNUM
	mov	al,[si].DIR_ATTR
	stosb				; FFB_ATTR
	mov	ax,[si].DIR_TIME
	stosw				; FFB_TIME
	mov	ax,[si].DIR_DATE
	stosw				; FFB_DATE
	mov	ax,[si].DIR_SIZE._OFF
	stosw				; FFB_SIZE
	mov	ax,[si].DIR_SIZE._SEG
	stosw
	call	fmt_name		; FFB_NAME
	sub	ax,ax
	stosb
	jnc	ff9
ff8:	mov	[bp].REG_AX,ax
ff9:	UNLOCK_SCB_RET
ENDPROC	dsk_ffirst

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_fnext (REG_AH = 4Fh)
;
; Finds the next file that matches the search in the DTA (from dsk_ffirst), and
; fills in the DTA with it.
;
; Inputs:
;	DTA -> data from previous dsk_ffirst/dsk_fnext
;
; Outputs:
;	If found, carry clear, DTA filled in
;	If not found, carry set, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	dsk_fnext,DOS
	LOCK_SCB
	mov	bx,[scb_active]
	lds	si,cs:[bx].SCB_DTA	; DS:SI -> DTA (FFB)
	ASSUME	DS:NOTHING
	mov	dl,[si].FFB_DRIVE
	push	si
	lea	si,[si].FFB_FILESPEC
	lea	di,[bx].SCB_FILENAME + 1
	mov	cx,size FFB_FILESPEC
	rep	movsb
	ASSERT	<FFB_FILESPEC + size FFB_FILESPEC>,EQ,<FFB_DIRCLN>
	X32	<lodsw>			; AX = FFB_DIRCLN
	X32	<mov es:[bx].SCB_DIRCLN,ax>
	pop	si
	call	get_bpb			; DL = drive #
	jc	fn8
	mov	bl,[si].FFB_SATTR	; BL = search attributes
	mov	dh,bl
	or	bl,DIRATTR_SEARCH
	mov	ax,[si].FFB_DIRNUM	; AX = prev DIRENT #
	inc	ax			; AX = next DIRENT #
	call	get_dirent
	jc	fn8
	xchg	cx,ax			; CX = DIRENT #
	mov	ax,dx			; AL = drive #, AH = search attributes
	jmp	dsk_ffill
fn8:	mov	[bp].REG_AX,ax
	UNLOCK_SCB_RET
ENDPROC	dsk_fnext


DOS	ends

	end
