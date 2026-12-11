;
; BASIC-DOS Find Utility
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: FIND [-C] [-I] [-N] [-R] [-V] string [files...]
;
; Displays every line of input (or of the specified files, which may include
; wildcards) that contains string, which must be quoted if it contains spaces
; (otherwise, it's the first argument that isn't a switch; see getArgs).  -C
; displays only the number of lines, -I ignores case, -N adds line numbers, -R
; treats string as a regular expression (see reCompile), and -V selects lines
; that do NOT contain string.  The exit code is 0 if any lines were selected,
; 1 if none, and 2 if an error occurred.
;
	UTILWALK equ 1
	UTILRE equ 1
	include	utilvars.inc

FINDVARS	struc
FV_UV		db	size UTILVARS dup (?)
FV_RE		db	RE_MAX dup (?)	; -R: the compiled RE
FINDVARS	ends
;
; Without -R, the space for the RE holds setSkips' table instead.
;
FV_SKIP		equ	FV_RE		; slide for each byte at a window's end
FV_SHIFT	equ	FV_RE+256	; slide after a failed comparison

CODE    SEGMENT

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; FIND's entry point: parses the arguments, compiles the string as an RE if
; -R was specified, and displays the selected lines (or counts) of STDIN or
; of each file, exiting with 0 if any line was selected, 1 if none, or 2 on
; an error.
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (runs the program)
;
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	mov	bp,ds:[PSP_HEAP]	; BP -> FINDVARS
	call	getArgs
	cmp	[bp].UV_STR,0		; was a string specified?
	je	m7			; no
	CHKSW	'R'			; is it a regular expression?
	jnz	m0r			; yes
	call	setSkips
	jmp	short m0
m0r:	mov	si,[bp].UV_STR
	mov	bx,si
	add	bx,[bp].UV_STRLEN
	mov	byte ptr [bx],0		; null-terminate it
	mov	dl,0
	lea	di,[bp].FV_RE
	call	reCompile
	mov	si,offset BAD_RE
	jc	m8
m0:	inc	[bp].UV_ERR		; assume no lines will be selected
	mov	[bp].UV_PREFIX,offset COLON+2
	cmp	[bp].UV_NFILES,0	; any files?
	jne	m1			; yes
	call	findLines		; no, so read STDIN
	jmp	short m9

m1:	mov	[bp].UV_PREFIX,offset COLON
	mov	cx,offset findFile
	call	eachFile
	jmp	short m9

m7:	jmp	usageError
m8:	call	writeErr
	mov	[bp].UV_ERR,2
m9:	jmp	exit
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setSkips
;
; Builds the skip table that matchLine's Boyer-Moore-Horspool search uses.
; When the byte at the end of a window doesn't end a match, the table says
; how far the window can slide: the string's length for a byte that isn't
; in the string, or the distance from the byte's last position in the string
; to the string's end.  The string's last byte gets 0 (a candidate), and its
; slide is saved in FV_SHIFT instead.  With -I, the string is converted to
; upper case, and both cases of each letter get its slide.
;
; Inputs:
;	BP -> FINDVARS
;
; Outputs:
;	FV_SKIP and FV_SHIFT updated
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	main
;
DEFPROC	setSkips
	lea	di,[bp].FV_SKIP
	mov	cx,256
	mov	ax,[bp].UV_STRLEN
	push	di
	rep	stosb
	pop	di
	mov	si,[bp].UV_STR
	xchg	cx,ax			; CX = length
	jcxz	sk9
	mov	bh,0
sk1:	lodsb
	CHKSW	'I'			; ignoring case?
	jz	sk2			; no
	call	toUpper
	mov	[si-1],al
sk2:	mov	bl,al
	dec	cx			; CX = slide for this byte
	jnz	sk3			; it's not the last byte
	mov	al,[bx+di]
	mov	[bp].FV_SHIFT,al
sk3:	mov	[bx+di],cl
	CHKSW	'I'
	jz	sk4
	cmp	bl,'A'			; is it an upper-case letter?
	jb	sk4			; no
	cmp	bl,'Z'
	ja	sk4			; no
	mov	[bx+di+20h],cl		; so its lower case gets the same slide
sk4:	inc	cx			; (undo the DEC above)
	loop	sk1
sk9:	ret
ENDPROC	setSkips

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findFile
;
; Displays the name of a file (for eachFile) and a colon, followed by its
; lines (or with -C, its count).
;
; Inputs:
;	BP -> UTILVARS
;	DX -> file name
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	main (passes it to eachFile)
;
DEFPROC	findFile
	PRINTF	<"%s">,dx
	CHKSW	'C'			; displaying only counts?
	jnz	findLines		; yes, so the count completes the line
	PRINTF	<":",13,10>
;
; Fall into findLines.
;
ENDPROC	findFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findLines
;
; Displays each line of input that contains the string (or matches the RE),
; or with -V, each line that doesn't.  With -N, each line is preceded by its
; line number, and with -C, only the count of those lines is displayed (after
; UV_PREFIX).
;
; Inputs:
;	BP -> UTILVARS
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	findFile (also falls into it), main
;
DEFPROC	findLines
	sub	ax,ax
	mov	[bp].UV_COUNT,ax
	mov	[bp].UV_LINENO,ax
fl1:	call	readLine		; DX -> line, CX = length
	jc	fl8
	inc	[bp].UV_LINENO
	call	matchLine		; AL = 1 if match, 0 if not
	xor	al,[bp].UV_SW+('V'-'A')	; invert the result if -V
	jz	fl1
	inc	[bp].UV_COUNT
	and	[bp].UV_ERR,2		; exit code 1 becomes 0
	CHKSW	'C'			; displaying only counts?
	jnz	fl1			; yes
	CHKSW	'N'			; displaying line numbers?
	jz	fl2			; no
	push	cx
	push	dx
	PRINTF	<"[%u]">,[bp].UV_LINENO
	pop	dx
	pop	cx
fl2:	call	writeOut
	jmp	fl1
fl8:	CHKSW	'C'
	jz	fl9
	PRINTF	<"%s%u",13,10>,[bp].UV_PREFIX,[bp].UV_COUNT
fl9:	ret
ENDPROC	findLines

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; matchLine
;
; Checks whether a line contains the string (with -I, ignoring case) or, with
; -R, matches the compiled RE.  The string search is Boyer-Moore-Horspool: a
; window the string's length slides along the line by the amounts in FV_SKIP
; (see setSkips) until the byte at its end matches the string's last byte,
; and only then are the rest of their bytes compared.
;
; Inputs:
;	BP -> UTILVARS
;	DX -> line
;	CX = length
;
; Outputs:
;	AL = 1 if the line contains the string (or matches the RE), 0 if not
;
; Modifies:
;	AX, BX, SI, DI
;
; Called by:
;	findLines
;
DEFPROC	matchLine
	CHKSW	'R'			; matching a regular expression?
	jz	ml0			; no
	push	cx
	push	dx
	call	setLine			; SI -> line
	lea	bx,[bp].FV_RE
	call	reSearch		; carry clear if it matches
	pop	dx
	pop	cx
	sbb	al,al
	inc	ax			; AL = 1 if it matches, 0 if not
	ret
ml0:	push	cx
	push	dx
	mov	di,dx
	add	dx,cx			; DX -> end of line
	mov	cx,[bp].UV_STRLEN
	jcxz	ml7			; an empty string always matches
	dec	cx			; CX = length - 1
	add	di,cx			; DI -> end of the first window
	lea	bx,[bp].FV_SKIP
	mov	ah,0
	jmp	short ml2
ml1:	add	di,ax			; slide the window
ml2:	cmp	di,dx			; is the window past the line?
	jae	ml8			; yes
	mov	al,[di]
	xlat				; AL = slide (0 if last byte matches)
	or	al,al
	jnz	ml1
	push	cx
	push	di
	mov	si,di
	sub	si,cx			; SI -> start of the window
	mov	di,[bp].UV_STR
	CHKSW	'I'			; ignoring case?
	jnz	ml4			; yes
	repe	cmpsb			; (ZF is set if CX is zero)
	jmp	short ml6
ml4:	or	cx,cx			; any more bytes to compare?
	jz	ml6			; no (and ZF is set)
ml3:	lodsb
	call	toUpper
	scasb
	loope	ml3
ml6:	pop	di
	pop	cx
	je	ml7			; match
	mov	al,[bp].FV_SHIFT
	jmp	ml1
ml8:	mov	al,0
	db	3Dh			; CMP AX,imm16 skips the next MOV
ml7:	mov	al,1
	pop	dx
	pop	cx
	ret
ENDPROC	matchLine

SW_LIST	db	"CINRV"
SW_LEN	equ	$ - SW_LIST

	include	utilproc.inc

BAD_RE		db	"Invalid expression",13,10,0
COLON		db	": ",0

	COMHEAP	<size FINDVARS + STACK_LEN>

CODE	ENDS

	end	main
