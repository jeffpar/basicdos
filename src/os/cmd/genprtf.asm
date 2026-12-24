;
; BASIC-DOS Code Generator: PRINTF
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Generates code for PRINTF (genPrintf; see genfile.asm for PRINTF #) and for
; PRINT USING (genPrintUsing), and provides their runtime functions (printfArgs
; and printUsing).
;
; See gencmd.asm for an overview of all the gen*.asm files.  Like gencmd.asm,
; these functions are called while generating code, with DS:BX -> TOKLETs and
; ES:DI -> code block.
;
; This module is not part of COMMAND's core (see CMD.LRF and HEAP.ASM): when
; only the core is loaded, genCommands refuses PRINTF with "Not enough memory"
; (genPrintfFile is reached only through genPrintf), and genPrint reaches
; genPrintUsing through genUpper.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	gen.inc
	include	8086.inc

CODE    SEGMENT

	EXTNEAR	<genExpr,getNextToken,peekNextSymbol,genPushImmByte>
	EXTNEAR	<genPrintVal,genPrintfFile,releaseStr,genCvtType,rtError>
	EXTABS	<TOK_USING>
;
; cvtUsing's field flags
;
PU_COMMA	equ	01h		; the field has a comma
PU_PERIOD	equ	02h		; the field has a period
PU_DOUBLE	equ	04h		; the field's value is a double

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genPrintf
;
; Generate code for "PRINTF [#n,] USING format;[value[,value]...]", which
; prints the values using the format's specifiers (see sprintf.asm); since
; the values are typed, a specifier's size modifiers are ignored.  As with
; PRINT, a newline follows the output unless the list ends with a separator.
;
; The format is pushed like the first value, so the runtime function
; (printfArgs) finds it just above the end-of-args marker.
;
; Inputs:
;	BX = offset of next TOKLET
;	ES:DI -> next unused location in code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genPrintfFile (via genPrintfArgs), KEYWORD_TOKENS (PRINTF)
;
; genPrintUsing generates "PRINT USING template;[value[,value]...]" the same
; way, with a runtime function (printUsing) that converts the template to a
; format first (see cvtUsing).
;
DEFPROC	genPrintUsing
	mov	si,offset printUsing	; SI = runtime function
	jmp	short gpf1
ENDPROC	genPrintUsing

DEFPROC	genPrintf
	call	peekNextSymbol
	jbe	genPrintfArgs
	cmp	al,'#'			; PRINTF #?
	jne	genPrintfArgs		; no
	jmp	genPrintfFile		; yes (see genfile.asm)
	DEFLBL	genPrintfArgs,near
	mov	si,offset printfArgs	; SI = runtime function
gpf1:	push	si
	mov	al,CLS_KEYWORD
	call	getNextToken		; USING must follow
	jb	gpf8			; not a keyword
	stc
	jz	gpf8			; no more tokens
	cmp	al,TOK_USING
	stc
	jne	gpf8			; not USING
	GENPUSHB VAR_NONE		; push end-of-args marker
	call	genExpr			; generate the format expression
	jc	gpf8
	stc
	jz	gpf8			; no format
	push	ax
	mov	al,VAR_STR
	call	genCvtType		; the format must be a string
	pop	ax
	jc	gpf8
	jmp	genPrintVal		; continue with the values
gpf8:	pop	si
	ret
ENDPROC	genPrintf

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; printfArgs
;
; Used by "PRINTF [#n,] USING format;[value[,value]...]".  The values (with
; their types and separators) are pushed as for printArgs, preceded by the
; format (a VAR_STR), so it's just above the end-of-args marker.
;
; DOS_UTL_TPRINTF wants the format at DS:BX (null-terminated) and the values
; as typed parameters (a type word, then the 4-byte value) pushed right to
; left, so we copy the format to the stack and then push the values again,
; from the last to the first.  The output ends with a newline unless the list
; ends with a separator.
;
; Inputs:
;	format and values pushed as described above
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genPrintf
;
; printUsing (PRINT USING) is the same, except that its format is a template,
; which cvtUsing converts.
;
DEFPROC	printUsing,FAR
	mov	dx,1			; DL = 1: convert the template
	jmp	short pfa0
ENDPROC	printUsing

DEFPROC	printfArgs,FAR
	mov	dx,0			; DL = 0: the format is ready
pfa0:	push	bp			; preserve BP (see genEnd)
	mov	bp,sp
	add	bp,6			; BP -> last item pushed
	push	ds			; [bp-8] = caller's DS
	push	ss
	pop	ds
	mov	al,[bp]			; AL = type of last item
	cmp	al,VAR_LONG		; is it a separator?
	sbb	ax,ax			; AX = -1 if so (no newline), 0 if not
	push	ax			; [bp-10] = newline flag
	mov	bx,bp			; BX -> first item
;
; Find the end-of-args marker, which the format precedes, counting the
; values (and the format) in DH for cvtUsing.
;
pfa1:	mov	al,[bx]
	test	al,al			; end-of-args marker?
	jz	pfa2			; yes
	add	bx,2
	cmp	al,VAR_LONG		; separator?
	jb	pfa1			; yes
	add	bx,4
	inc	dh
	jmp	pfa1
pfa2:	push	bx			; [bp-12] = offset of marker
	mov	ax,sp
	push	ax			; [bp-14] = SP to restore afterward
	lds	si,[bx-4]		; DS:SI -> format string
	mov	cx,ds
	jcxz	pfa3			; null pointer (empty string)
	lodsb
	mov	cl,al
	mov	ch,0			; CX = length
	dec	dl			; PRINT USING?
	jnz	pfa3			; no
	call	cvtUsing		; yes, DS:SI -> format (CX = length)
;
; Reserve room for the format and its null, keeping SP even (an odd length
; would otherwise leave SP odd, which ENTER asserts against in DEBUG builds).
;
pfa3:	sub	sp,cx
	dec	sp
	and	sp,not 1
	mov	di,sp
	mov	bx,di			; SS:BX -> format copy on stack
	push	ss
	pop	es
	rep	movsb
	mov	al,0
	stosb				; null-terminate the copy
	push	ss
	pop	ds
	mov	dx,[bp-12]
	sub	dx,6			; DX -> format's type
	mov	si,bp			; SI -> first item
;
; Push the values as typed parameters, from the last to the first.
;
pfa4:	cmp	si,dx			; reached the format?
	jae	pfa6			; yes
	mov	al,[si]
	add	si,2
	cmp	al,VAR_LONG		; separator?
	jb	pfa4			; yes
	push	word ptr [si+2]		; push value (high word first)
	push	word ptr [si]
	push	ax			; push type (low byte)
	add	si,4
	jmp	pfa4
pfa6:	DOSUTIL	TPRINTF			; DS:BX -> format, typed parameters
	mov	sp,[bp-14]		; discard parameters and format copy
	pop	bx			; (BX -> marker, not needed)
	pop	dx			; DX = newline flag
	pop	ds
;
; Release any strings (including the format), then clean up the stack.
;
pfa7:	mov	al,[bp]
	test	al,al			; end-of-args marker?
	jz	pfa8			; yes
	add	bp,2
	cmp	al,VAR_LONG		; separator?
	jb	pfa7			; yes
	cmp	al,VAR_STR		; string?
	jne	pfa7a			; no
	les	di,[bp]
	call	releaseStr
pfa7a:	add	bp,4
	jmp	pfa7
pfa8:	test	dx,dx			; newline?
	jnz	pfa9			; no
	PRINTF	<13,10>
pfa9:	mov	bx,bp
	sub	bx,sp
	sub	bx,4			; BX = # bytes to clean off stack
	pop	bp			; restore BP
	pop	dx			; remove return address
	pop	cx
	add	sp,bx			; clean the stack
	push	cx			; restore the return address
	push	dx
	ret
ENDPROC	printfArgs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cvtUsing
;
; Converts a PRINT USING template to a PRINTF format, in LINEBUF.  A numeric
; field is a series of "#" with an optional period, and with a comma anywhere
; before the period to print commas between the thousands; any other character
; is printed as-is.  The field's width (commas and period included) becomes
; the specifier's width: "%wd" for a long (followed by a period and a zero
; for each decimal place) or "%w.pf" for a double.  As in MSBASIC, the
; template is reused while values remain, and the output ends at the first
; field without a value.
;
; MSBASIC's other fields (eg, "+", "**", "$$", "^^^^", "!", "&") aren't
; supported, and a number that doesn't fit widens its field (without a "%").
;
; Inputs:
;	DS:SI -> template (CX characters, at least one)
;	DH = # values + 1
;	SS:BP -> last item pushed (see printfArgs)
;
; Outputs:
;	DS:SI -> format in LINEBUF (CX characters)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	printUsing
;
DEFPROC	cvtUsing
	mov	di,ss:[PSP_HEAP]
	lea	di,[di].LINEBUF+255
	push	di			; [bp-18] = LINEBUF's last byte
	sub	di,255
	push	di			; save the format's offset
	push	ss
	pop	es			; ES:DI -> LINEBUF
cu1:	push	si
	push	cx			; save the template, to reuse it
	mov	dl,dh			; DL = # values left + 1
cu2:	jcxz	cu9			; end of the template
	lodsb
	dec	cx
	cmp	al,'#'			; start of a field?
	je	cu4			; yes
	cmp	al,'.'			; maybe, if "#" follows a period
	jne	cu3
	jcxz	cu3			; (nothing follows it)
	cmp	byte ptr [si],'#'
	je	cu4
cu3:	cmp	al,'%'			; "%" must be doubled in a format
	jne	cu3a
	call	cuPut
cu3a:	call	cuPut
	jmp	cu2
cuIllegal:
	mov	al,BERR_ILLFUNC		; "Illegal function call"
cuError:
	jmp	rtError
;
; At the end of the template, start over if there are more values, unless
; it has no fields to print them.
;
cu9:	cmp	dl,1			; any values left?
	jbe	cu9a			; no
	cmp	dl,dh			; did this pass print any?
	je	cuIllegal		; no
	mov	dh,dl
	pop	cx
	pop	si
	jmp	cu1
cu9a:	pop	cx
	pop	si			; discard the template
	mov	cx,di
	pop	si			; SI -> LINEBUF
	sub	cx,si			; CX = the format's length
	pop	ax			; discard the limit
	push	ss
	pop	ds
	ret
;
; Count the field's characters: BL = those before the period (commas
; included), BH = those after it, and AH = PU flags.
;
cu4:	dec	si
	inc	cx			; back to the field's 1st character
	xor	bx,bx
	mov	ah,bl
cu5:	jcxz	cu7
	lodsb
	dec	cx
	test	ah,PU_PERIOD
	jnz	cu5c
	cmp	al,'.'
	jne	cu5a
	or	ah,PU_PERIOD
	jmp	cu5
cu5a:	cmp	al,','
	jne	cu5b
	or	ah,PU_COMMA
	mov	al,'#'			; a comma is another position
cu5b:	cmp	al,'#'
	jne	cu6
	inc	bx
	jmp	cu5
cu5c:	cmp	al,'#'
	jne	cu6
	inc	bh
	jmp	cu5
cu6:	dec	si
	inc	cx			; (not part of the field)
;
; cuNum prints widths of two digits, so limit a field to 99 characters
; (MSBASIC's limit is 24 digits).
;
cu7:	mov	al,bl
	add	al,bh
	cmp	al,98			; too wide (with a period)?
	ja	cuIllegal		; yes
	dec	dl			; any values left?
	jz	cu9a			; no, so the output ends here
;
; Find the value's type: it's value #DL, counting from the last item pushed.
;
	push	bx
	push	cx
	mov	cl,dl
	mov	bx,bp
cu8:	mov	al,ss:[bx]
	inc	bx
	inc	bx
	cmp	al,VAR_LONG		; separator?
	jb	cu8			; yes
	add	bx,4
	dec	cl
	jnz	cu8
	pop	cx
	pop	bx			; AL = the value's type
	cmp	al,VAR_STR		; a string in a numeric field?
	mov	al,BERR_TYPE
	je	cuError			; yes ("Type mismatch")
	jb	cu8a
	or	ah,PU_DOUBLE
cu8a:	mov	al,'%'
	call	cuPut
	mov	al,bl
	test	ah,PU_DOUBLE
	jz	cu8b
	test	bh,bh
	jz	cu8b
	add	al,bh			; a double's width includes its
	inc	ax			; decimals and their period
cu8b:	test	al,al			; (no width if it's zero)
	jz	cu8c
	call	cuNum
cu8c:	test	ah,PU_COMMA
	jz	cu8d
	mov	al,','
	call	cuPut
cu8d:	mov	al,'d'
	test	ah,PU_DOUBLE
	jz	cu8e
	mov	al,'.'
	call	cuPut
	mov	al,bh
	call	cuNum
	mov	al,'f'
cu8e:	call	cuPut
;
; A long's period and zeros are literal, and so is a period that ends a
; double's field (eg, "##.").
;
	test	ah,PU_PERIOD
	jz	cu8h
	test	ah,PU_DOUBLE
	jz	cu8f
	test	bh,bh
	jnz	cu8h
cu8f:	mov	al,'.'
cu8g:	call	cuPut
	mov	al,'0'
	dec	bh
	jns	cu8g
cu8h:	jmp	cu2
ENDPROC	cvtUsing

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cuNum
;
; Adds a number to cvtUsing's format.
;
; Inputs:
;	AL = number (0-99)
;	ES:DI -> next byte of the format
;
; Outputs:
;	DI updated
;
; Modifies:
;	AL, DI
;
; Called by:
;	cvtUsing
;
DEFPROC	cuNum
	push	ax
	aam
	xchg	al,ah			; AL = tens, AH = ones
	test	al,al			; (a leading zero means zero padding)
	jz	cn1
	or	al,'0'
	call	cuPut
cn1:	mov	al,ah
	or	al,'0'
	call	cuPut
	pop	ax
	ret
ENDPROC	cuNum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cuPut
;
; Adds a character to cvtUsing's format, unless LINEBUF is full.
;
; Inputs:
;	AL = character
;	ES:DI -> next byte of the format
;	[BP-18] = offset of LINEBUF's last byte
;
; Outputs:
;	DI updated
;
; Modifies:
;	DI
;
; Called by:
;	cvtUsing, cuNum
;
DEFPROC	cuPut
	stosb
	cmp	di,[bp-18]		; room for more (and the null)?
	jbe	cup9			; yes
	mov	al,BERR_STRLONG		; no ("String too long")
	jmp	rtError
cup9:	ret
ENDPROC	cuPut

CODE	ENDS

	end
