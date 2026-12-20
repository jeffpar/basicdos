;
; BASIC-DOS Command Processor: Overlay Builder
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This tool (which is only used to build COMMAND) creates COMMAND.OVL, the
; code that can take the place of the core's tail on a 64K machine (see
; tail.asm).
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	devapi.inc
	include	dosapi.inc

BUFLEN		equ	0C000h		; more than any core and overlay
;
; The record that init.asm puts in the image (following "OVL:").
;
OVLREC		struc
OR_RESEND	dw	?		; end of the resident portion
OR_TAIL		dw	?		; start of the tail
OR_INIT		dw	?		; end of the tail
OR_BEG		dw	?		; start of the overlay's modules
OR_END		dw	?		; end of the overlay's modules
OVLREC		ends

CODE    SEGMENT

	org	100h
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; Copies the overlay's modules from OVL.COM, where they're linked in the
; tail's place, to COMMAND.OVL, which is exactly as long as the tail, and
; whose last word makes the checksum of COMMAND's transient portion (see
; resSum) zero when the overlay is loaded.
;
; Inputs:
;	None
;
; Outputs:
;	None (it ends the program, with exit code 0, or 1 on an error)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (program entry)
;
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	mov	sp,offset stack
	mov	dx,offset comname
	call	load			; SI -> COMMAND.COM's OVLREC
	mov	di,offset rec
	mov	cx,size OVLREC / 2
	rep	movsw			; save it
	mov	si,[rec].OR_RESEND
	mov	cx,[rec].OR_TAIL
	call	sum
	push	dx			; save the checksum of what precedes it
	mov	dx,offset ovlname
	call	load			; SI -> OVL.COM's OVLREC
	pop	bp			; BP = checksum
;
; Both links must agree about everything that precedes the overlay, and the
; overlay (and its checksum) must fit in the tail.
;
	mov	ax,[rec].OR_RESEND
	cmp	ax,[si].OR_RESEND
	jne	mismatch
	mov	bx,[rec].OR_TAIL
	cmp	bx,[si].OR_BEG
	jne	mismatch
	mov	di,[rec].OR_END
	sub	di,[rec].OR_BEG
	add	di,bx			; DI = end of the overlay
	cmp	di,[si].OR_END
	jne	mismatch
	mov	cx,[rec].OR_INIT
	dec	cx
	dec	cx			; CX = room for the overlay
	mov	ax,di
	sub	ax,cx			; does it fit?
	ja	toobig			; no (AX = # bytes too many)
	neg	ax
	xchg	cx,ax			; CX = # bytes to fill
	add	di,offset buffer - 100h
	mov	al,0
	rep	stosb			; DI -> last word
	mov	si,bx
	mov	cx,[rec].OR_INIT
	dec	cx
	dec	cx
	call	sum
	add	dx,bp
	neg	dx
	mov	[di],dx			; now the sum of everything is zero

	mov	dx,offset outname
	sub	cx,cx
	mov	ah,DOS_HDL_CREATE
	int	21h
	jc	nowrite
	xchg	bx,ax			; BX = handle
	mov	dx,[rec].OR_TAIL
	mov	cx,[rec].OR_INIT
	sub	cx,dx			; CX = # bytes
	add	dx,offset buffer - 100h
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	nowrite
	cmp	ax,cx			; did it write everything?
	jne	nowrite			; no
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jc	nowrite
	mov	ax,DOS_PSP_RETURN SHL 8	; exit code 0
	int	21h

mismatch:
	mov	dx,offset emmatch
	jmp	short abort
nowrite:
	mov	dx,offset emwrite
	jmp	short abort
noread:	mov	dx,offset emread
	jmp	short abort
toobig:	mov	di,offset embytes + 4
tb1:	sub	dx,dx
	mov	cx,10
	div	cx
	add	dl,'0'
	dec	di
	mov	[di],dl
	test	ax,ax
	jnz	tb1
	mov	dx,offset embig
abort:	mov	ah,DOS_TTY_PRINT
	int	21h
	mov	ax,(DOS_PSP_RETURN SHL 8) + 1
	int	21h			; exit code 1
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load
;
; Reads an image and finds its OVLREC.
;
; Inputs:
;	DS:DX -> filename
;
; Outputs:
;	SI -> OVLREC (it ends the program on an error)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	load
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	noread
	xchg	bx,ax			; BX = handle
	mov	dx,offset buffer
	mov	cx,BUFLEN
	mov	ah,DOS_HDL_READ
	int	21h
	jc	noread
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	cx			; CX = # bytes read
	mov	di,dx
	mov	al,'O'
lo1:	repne	scasb
	jne	noread			; it's not the right file
	cmp	word ptr [di],'LV'
	jne	lo1
	cmp	byte ptr [di+2],':'
	jne	lo1
	lea	si,[di+3]
	ret
ENDPROC	load

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sum
;
; Adds the words in part of the image (as resSum does, in res.asm).
;
; Inputs:
;	SI = first offset in COMMAND
;	CX = ending offset
;
; Outputs:
;	DX = sum
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	main
;
DEFPROC	sum
	sub	cx,si
	shr	cx,1			; CX = # words
	add	si,offset buffer - 100h
	sub	dx,dx
su1:	lodsw
	add	dx,ax
	loop	su1
	ret
ENDPROC	sum

comname	db	"OBJ\COMMAND.COM",0
ovlname	db	"OBJ\OVL.COM",0
outname	db	"OBJ\COMMAND.OVL",0

emread	db	"Unable to read COMMAND.COM or OVL.COM",13,10,'$'
emwrite	db	"Unable to write COMMAND.OVL",13,10,'$'
emmatch	db	"COMMAND.COM and OVL.COM don't match",13,10,'$'
embig	db	"The overlay is too big (by "
embytes	db	"     bytes)",13,10,'$'

	even
rec	OVLREC	<>
buffer	equ	$
stack	equ	buffer + BUFLEN + 256
	COMHEAP	<BUFLEN + 256>		; COMHEAP must be the last item

CODE	ENDS

	end	main
