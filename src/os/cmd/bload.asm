;
; BASIC-DOS BLOAD and BSAVE Statements
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; BLOAD and BSAVE read and write MSBASIC's memory image files: a 7-byte
; header (see BSV_*), the bytes of the memory, and an end-of-file character.
; The memory is in the DEF SEG segment, with the limits that PEEK and POKE
; have (see defSeg and getSeg).
; This module is linked after INIT.OBJ (see CMD.LRF), so if only the core was
; loaded, genCommands reports "Not enough memory" for either statement.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	gen.inc

CODE    SEGMENT

	EXTNEAR	<chkWord,defSeg,defSegBasic,genCallCS,genLong,genLongs>
	EXTNEAR	<genPushImmLong>
	EXTNEAR	<genStr,getSeg,releaseStr,rtError,rtOpenErr,strIllegal>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;
; The header of a memory image file
;
BSV_ID		equ	0	; signature (BSVID)
BSV_SEG		equ	1	; segment of the memory
BSV_OFF		equ	3	; and its offset
BSV_LEN		equ	5	; length of the memory
BSV_SIZE	equ	7

BSVID		equ	0FDh

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genBload
;
; Generate code for "BLOAD file[,offset]".  Without an offset, the code
; pushes 65536, which no offset can be (see bload).
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (BLOAD)
;
DEFPROC	genBload
	call	genStr			; push the filename
	jc	gbl9
	cmp	al,','			; is there an offset?
	jne	gbl1			; no
	call	genLong			; yes, so push it
	jnc	gbl2
gbl9:	ret
gbl1:	GENPUSH	1,0
gbl2:	GENCALL	bload
	ret
ENDPROC	genBload

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genBsave
;
; Generate code for "BSAVE file,offset,length".
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (BSAVE)
;
DEFPROC	genBsave
	call	genStr			; push the filename
	jc	gbs9
	cmp	al,','
	stc
	jne	gbs9
	mov	si,offset bsave
	mov	cl,2
	jmp	genLongs		; push the offset and the length
gbs9:	ret
ENDPROC	genBsave

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bload
;
; Used by "BLOAD file[,offset]", which loads a memory image file at DEF
; SEG:offset, or, without an offset, at the segment and offset that it was
; saved from (see blImage).  As with POKE, memory that can't be written (see
; getSeg) is left as it is.
;
; An error is a runtime error, as for OPEN (see openFile): "Bad file mode"
; if the file isn't a memory image, or "Input past end" if it's shorter than
; its header says.
;
; Inputs:
;	string value (popped)
;	32-bit offset (popped), or 65536 if there was none
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genBload
;
DEFPROC	bload,FAR
	ARGVAR	blName,dword
	ARGVAR	blOff,dword
	ENTER
	cmp	[blOff].HW,1		; was an offset given?
	je	bl1			; no
	mov	ax,[blOff].LW
	mov	bx,[blOff].HW
	call	chkWord			; yes, so it must be a valid one
bl1:	les	di,[blName]
	call	bsName			; DS:DX -> the filename
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	bl8
	xchg	bx,ax			; BX = handle
	mov	di,ds:[PSP_HEAP]
	push	[di].PEEK_SEG.LW	; save DEF SEG (see blImage)
	push	[di].PEEK_SEG.HW
	push	di
	call	blImage			; AL = error # (0 if none)
	pop	di
	pop	[di].PEEK_SEG.HW
	pop	[di].PEEK_SEG.LW
	call	bsClose
	LEAVE
	RETURN
bl8:	jmp	rtOpenErr
ENDPROC	bload

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; blImage (bload internal function, using its frame)
;
; Reads a memory image file's header and then its memory.
;
; Inputs:
;	BX = handle
;	DS:DX -> LINEBUF (DS = SS)
;
; Outputs:
;	AL = error # (0 if none)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	bload
;
DEFPROC	blImage
	mov	cx,BSV_SIZE
	mov	ah,DOS_HDL_READ
	int	21h			; read the header
	jc	bli7
	mov	si,dx			; SI -> header
	cmp	ax,cx
	jne	bli8
	cmp	byte ptr [si].BSV_ID,BSVID
	jne	bli8			; it's not a memory image
	mov	di,[blOff].LW		; DI = offset
	cmp	[blOff].HW,1		; was an offset given?
	jne	bli1			; yes
;
; No, so the memory returns to the segment and offset that it was saved
; from: defSeg selects the segment (and bload restores DEF SEG afterwards).
; BASIC's own segment is saved as FFFFh (see bsave), which isn't where it is.
;
	mov	di,[si].BSV_OFF
	push	bx
	push	si
	mov	ax,[si].BSV_SEG
	cmp	ax,-1			; saved from BASIC's own segment?
	jne	bli0			; no
	push	cs
	call	defSegBasic		; yes, so that's where it returns
	jmp	short bli0a
bli0:	sub	cx,cx
	push	cx
	push	ax			; (a 32-bit arg)
	push	cs
	call	defSeg
bli0a:	pop	si
	pop	bx
bli1:	mov	cx,[si].BSV_LEN
	jcxz	bli5			; no memory
	dec	cx
	mov	ax,di
	add	ax,cx			; AX = offset of the last byte
	jc	bli6			; which must be in the segment
	push	bx
	call	getSeg			; ES = segment
	pop	bx
	jc	bli5			; past its end, or read-only, so
	jnz	bli5			; nothing is loaded (see pokeByte)
	inc	cx			; CX = length
	push	ds
	push	es
	pop	ds
	mov	dx,di			; DS:DX -> the memory
	mov	ah,DOS_HDL_READ
	int	21h
	pop	ds
	jc	bli7
	cmp	ax,cx			; was all of it there?
	mov	al,BERR_INPUTEND	; "Input past end"
	jb	bli9			; no
bli5:	mov	al,0
bli9:	ret
bli6:	mov	al,BERR_ILLFUNC		; "Illegal function call"
	ret
bli7:	mov	al,BERR_DEVIO		; "Device I/O error"
	ret
bli8:	mov	al,BERR_FILEMODE	; "Bad file mode"
	ret
ENDPROC	blImage

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bsave
;
; Used by "BSAVE file,offset,length", which saves length bytes at DEF
; SEG:offset in a memory image file.  All of the memory must be in the
; segment (see getSeg).  An error is a runtime error, as for OPEN (see
; openFile), and a short write is "Disk full".
;
; Inputs:
;	string value (popped)
;	32-bit offset (popped)
;	32-bit length (popped)
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genBsave
;
DEFPROC	bsave,FAR
	ARGVAR	bsFile,dword
	ARGVAR	bsOff,dword
	ARGVAR	bsLen,dword
	ENTER
	mov	ax,[bsLen].LW
	mov	bx,[bsLen].HW
	call	chkWord
	xchg	cx,ax			; CX = length
	mov	ax,[bsOff].LW
	mov	bx,[bsOff].HW
	call	chkWord
	jcxz	bs1
	dec	cx
	add	ax,cx			; AX = offset of the last byte
	jc	bs7			; which must be in the segment
bs1:	call	getSeg			; ES = segment
	jc	bs7
	push	es
	les	di,[bsFile]
	call	bsName			; DS:DX -> the filename
	mov	ah,DOS_HDL_CREATE
	sub	cx,cx
	int	21h
	pop	es
	jc	bs8
	xchg	bx,ax			; BX = handle
;
; Build the header in LINEBUF, with DEF SEG's segment (which PEEK_SEG stores
; NOT; see defSeg).
;
	mov	si,dx
	mov	di,ds:[PSP_HEAP]
	mov	ax,[di].PEEK_SEG.HW
	not	ax
	mov	byte ptr [si].BSV_ID,BSVID
	mov	[si].BSV_SEG,ax
	mov	ax,[bsOff].LW
	mov	[si].BSV_OFF,ax
	mov	ax,[bsLen].LW
	mov	[si].BSV_LEN,ax
	mov	cx,BSV_SIZE
	call	bsWrite			; write the header,
	jc	bs2
	push	ds
	push	es
	pop	ds
	mov	dx,[bsOff].LW
	mov	cx,[bsLen].LW
	call	bsWrite			; the memory,
	pop	ds
	jc	bs2
	mov	dx,si
	mov	byte ptr [si],CHR_CTRLZ
	mov	cx,1
	call	bsWrite			; and the end-of-file character
bs2:	call	bsClose
	LEAVE
	RETURN
bs7:	jmp	strIllegal
bs8:	jmp	rtOpenErr
ENDPROC	bsave

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bsClose
;
; Closes a memory image file, and then reports the error in AL, or a failed
; close, if any.
;
; Inputs:
;	BX = handle
;	AL = error # (0 if none)
;
; Outputs:
;	None (a runtime error occurs if AL is non-zero or the close fails)
;
; Modifies:
;	AX
;
; Called by:
;	bload, bsave
;
DEFPROC	bsClose
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
	jnc	bsc1
	test	al,al			; was there already an error?
	jnz	bsc1			; yes
	mov	al,BERR_DEVIO		; "Device I/O error"
bsc1:	test	al,al
	jz	bsc9
	jmp	rtError
bsc9:	ret
ENDPROC	bsClose

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bsWrite
;
; Writes bytes to a memory image file.
;
; Inputs:
;	BX = handle
;	DS:DX -> the bytes, CX = # bytes
;
; Outputs:
;	Carry clear and AL = 0 if they were all written; otherwise, carry set
;	and AL = error #
;
; Modifies:
;	AX
;
; Called by:
;	bsave
;
DEFPROC	bsWrite
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	bsw8
	sub	ax,cx			; were they all written?
	jz	bsw9			; yes (AL = 0, and carry is clear)
	mov	al,BERR_DISKFULL	; no ("Disk full", and carry is set)
	ret
bsw8:	mov	al,BERR_DEVIO		; "Device I/O error"
bsw9:	ret
ENDPROC	bsWrite

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bsName
;
; Copies a filename to LINEBUF, with a null after it, and releases the
; string.
;
; Inputs:
;	ES:DI = string value
;
; Outputs:
;	DS:DX -> the filename (DS = SS)
;
; Modifies:
;	AX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	bload, bsave
;
DEFPROC	bsName
	call	releaseStr		; (which leaves the string intact)
	mov	si,di
	push	es
	pop	ds			; DS:SI -> string, if any
	push	ss
	pop	es
	mov	di,ss:[PSP_HEAP]
	lea	di,[di].LINEBUF
	mov	dx,di
	sub	cx,cx
	test	si,si			; empty string?
	jz	bsn1			; yes
	lodsb
	mov	cl,al
	rep	movsb
bsn1:	xchg	ax,cx
	stosb				; null-terminate it
	push	ss
	pop	ds
	ret
ENDPROC	bsName

CODE	ENDS

	end
