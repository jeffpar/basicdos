;
; BASIC-DOS String Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The BASIC string functions (eg, LEFT$, MID$, and STR$) moved here from
; STR.ASM, which keeps the string pool and string comparison support; the
; functions that don't extract, search, or convert strings (HEX$, OCT$,
; UCASE$, LCASE$, INKEY$, DATE$, TIME$, and FRE) are in STRMISC.ASM, since
; this module reached MASM's symbol space limit.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	fpu.inc

CODE    SEGMENT

	EXTNEAR	<allocStr,compactStrs,isTempStr,releaseStr,newStr>
	EXTNEAR	<getByteArg,getStrLen,getSubStr,strIllegal>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; callFPUFunc
;
; Calls the FPU driver's function at the specified FPUTBL offset, passing
; all other registers through (unlike callFPU, which uses CX).
;
; Inputs:
;	BX = FPUTBL offset (eg, FPU_DTOA)
;	Other registers as required by the function
;
; Outputs:
;	As returned by the function, or carry set if there's no FPUTBL
;
; Modifies:
;	BX, plus whatever the function modifies
;
; Called by:
;	inputItem, strStr, strVal
;
DEFPROC	callFPUFunc
	cmp	word ptr ss:[PSP_FPUTBL]._SEG,0
	stc
	je	cff9			; no FPUTBL
	push	ds
	push	si
	lds	si,ss:[PSP_FPUTBL]
	push	ds
	push	word ptr [si+bx]	; push the FPUTBL function address
	mov	bx,sp
	lds	si,ss:[bx+4]		; restore SI and DS
	call	dword ptr ss:[bx]
	pop	bx			; (POPs don't modify flags)
	pop	bx
	pop	bx			; (the function may return SI)
	pop	ds
cff9:	ret
ENDPROC	callFPUFunc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strToChar
;
; Converts a string value on the stack to the code of its first character
; (zero if empty), for functions that accept either (eg, STRING$).
;
; Inputs:
;	string value on the stack
;
; Outputs:
;	32-bit character code on the stack (in place of the string value)
;
; Modifies:
;	AX, DI, ES
;
; Called by:
;	genCvtType
;
DEFPROC	strToChar,FAR
	RETVAR	pStrChr,dword
	ENTER
	les	di,[pStrChr]
	sub	ax,ax
	test	di,di
	jz	stc8
	mov	al,es:[di+1]
	call	releaseStr
stc8:	mov	[pStrChr].LW,ax
	mov	[pStrChr].HW,0
	LEAVE
	RETURN
ENDPROC	strToChar

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strLen (LEN)
;
; Returns the length of the string.
;
; Inputs:
;	32-bit return value
;	string value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	PREDEF_VARS (LEN)
;
DEFPROC	strLen,FAR
	RETVAR	retLen,dword
	ARGVAR	pLenStr,dword
	ENTER
	lea	si,[pLenStr]
	call	getStrLen
	les	di,[pLenStr]
	call	releaseStr
	mov	[retLen].LW,cx
	mov	[retLen].HW,0
	LEAVE
	RETURN
ENDPROC	strLen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strArg (ARG$)
;
; Returns an argument from the command line that ran the current BAS or BAT
; file: ARG$(0) is the file's name (as typed), ARG$(1) is the first argument,
; and so on, and ARG$ without a number returns all the arguments.  Arguments
; are separated by whitespace, and a quoted argument (whose quotes are
; removed) can contain whitespace.  The result is empty if there's no such
; argument (or no BAS or BAT file is running).
;
; Inputs:
;	32-bit return value
;	32-bit argument # (popped; negative for all the arguments)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	PREDEF_VARS (ARG$)
;
DEFPROC	strArg,FAR
	RETVAR	retArg,dword
	ARGVAR	argNum,dword
	ENTER
	sub	cx,cx			; CX = length of result (none yet)
	mov	bx,ss:[PSP_HEAP]
	mov	si,ss:[bx].CMD_CHAINS	; SS:SI -> CHAINS frame, if any
	test	si,si			; is a BAS or BAT file running?
	jz	ag9			; no
	mov	si,ss:[si]		; SS:SI -> command line (CH_ARGS)
	lods	byte ptr ss:[si]
	cbw
	mov	di,si
	add	di,ax			; DI -> end of command line
	mov	dx,[argNum].LW		; DX = argument #
	test	byte ptr [argNum].HW.HB,80h
	jz	ag1			; not negative
	mov	dx,1			; negative, so find the 1st argument
ag1:	sub	cx,cx
	cmp	si,di			; skip whitespace
	jae	ag9			; no (more) arguments
	cmp	byte ptr ss:[si],' '
	ja	ag2
	inc	si
	jmp	ag1
ag2:	push	si
	call	argToken		; SS:SI -> token, CX = length
	pop	ax			; AX -> start of token
	test	dx,dx			; is this the argument we want?
	jz	ag3			; yes
	mov	si,bx			; no, so skip it
	dec	dx
	jmp	ag1
ag3:	test	byte ptr [argNum].HW.HB,80h
	jz	ag9			; return just this argument
	xchg	si,ax			; return all the arguments
	mov	cx,di
	sub	cx,si
ag4:	mov	bx,si			; (without trailing whitespace)
	add	bx,cx
	cmp	byte ptr ss:[bx-1],' '
	ja	ag9
	loop	ag4
ag9:	call	newStr
	mov	[retArg]._OFF,ax
	mov	[retArg]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strArg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; argToken
;
; Returns the token at SS:SI (up to DI) for strArg: if the token is quoted,
; SI is advanced past the opening quote, and the length in CX stops before
; the closing quote; BX -> character after the token.
;
; Inputs:
;	SS:SI -> token
;	DI -> end of command line
;
; Outputs:
;	SI -> token's first character (after any opening quote)
;	CX = length of token
;	BX -> character after the token (and any closing quote)
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	strArg
;
DEFPROC	argToken
	mov	al,' '			; AL = terminator (whitespace)
	cmp	byte ptr ss:[si],'"'	; quoted?
	jne	at1			; no
	mov	al,'"'			; yes, so the terminator is a quote
	inc	si
at1:	mov	bx,si
at2:	cmp	bx,di			; end of command line?
	jae	at4			; yes
	mov	ah,ss:[bx]
	cmp	al,'"'
	je	at3
	cmp	ah,al			; whitespace?
	jbe	at4			; yes
	jmp	short at3a
at3:	cmp	ah,al			; closing quote?
	je	at4			; yes
at3a:	inc	bx
	jmp	at2
at4:	mov	cx,bx
	sub	cx,si			; CX = length of token
	cmp	al,'"'			; quoted?
	jne	at9			; no
	cmp	bx,di			; did we stop at a closing quote?
	jae	at9			; no
	inc	bx			; yes, so skip it
at9:	ret
ENDPROC	argToken

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strAsc (ASC)
;
; Returns the code of the string's first character; an empty string is an
; "Illegal function call".
;
; Inputs:
;	32-bit return value
;	string value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, DI, ES
;
; Called by:
;	PREDEF_VARS (ASC)
;
DEFPROC	strAsc,FAR
	RETVAR	retAsc,dword
	ARGVAR	pAscStr,dword
	ENTER
	les	di,[pAscStr]
	test	di,di
	jz	sa9
	mov	al,es:[di+1]
	mov	ah,0
	call	releaseStr
	mov	[retAsc].LW,ax
	mov	[retAsc].HW,0
	LEAVE
	RETURN
sa9:	jmp	strIllegal
ENDPROC	strAsc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strChr (CHR$)
;
; Returns a 1-character string with the character code.
;
; Inputs:
;	32-bit return value
;	32-bit character code (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, CX, DX, DI, ES
;
; Called by:
;	PREDEF_VARS (CHR$)
;
DEFPROC	strChr,FAR
	RETVAR	retChr,dword
	ARGVAR	chrCode,dword
	ENTER
	mov	ax,[chrCode].LW
	mov	dx,[chrCode].HW
	call	getByteArg
	xchg	dx,ax			; DL = character code
	mov	cx,1
	call	allocStr
	mov	es:[di+1],dl
	mov	[retChr]._OFF,di
	mov	[retChr]._SEG,es
	LEAVE
	RETURN
ENDPROC	strChr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strLeft (LEFT$)
;
; Returns the string's leftmost characters (up to the length).
;
; Inputs:
;	32-bit return value
;	string value (popped)
;	32-bit length (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	pv4 (LEFT$)
;
DEFPROC	strLeft,FAR
	RETVAR	retLeft,dword
	ARGVAR	pLeftStr,dword
	ARGVAR	leftLen,dword
	ENTER
	mov	ax,[leftLen].LW
	mov	dx,[leftLen].HW
	call	getByteArg		; AX = requested length
	lea	si,[pLeftStr]
	call	getStrLen		; CX = string length
	cmp	cx,ax
	jb	sl1
	xchg	cx,ax			; CX = substring length
sl1:	sub	ax,ax			; AX = substring offset
	call	getSubStr
	mov	[retLeft]._OFF,ax
	mov	[retLeft]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strLeft

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strRight (RIGHT$)
;
; Returns the string's rightmost characters (up to the length).
;
; Inputs:
;	32-bit return value
;	string value (popped)
;	32-bit length (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	FALSE_DATA (RIGHT$)
;
DEFPROC	strRight,FAR
	RETVAR	retRight,dword
	ARGVAR	pRightStr,dword
	ARGVAR	rightLen,dword
	ENTER
	mov	ax,[rightLen].LW
	mov	dx,[rightLen].HW
	call	getByteArg		; AX = requested length
	lea	si,[pRightStr]
	call	getStrLen		; CX = string length
	cmp	ax,cx
	jb	sr1
	mov	ax,cx
sr1:	sub	cx,ax			; CX = substring offset
	xchg	cx,ax			; AX = offset, CX = length
	call	getSubStr
	mov	[retRight]._OFF,ax
	mov	[retRight]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strRight

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strMid (MID$)
;
; The length is optional; PARM_OPT_REST (ie, -2) means the rest of the string.
;
; Inputs:
;	32-bit return value
;	string value (popped)
;	32-bit position (1-based, popped)
;	32-bit length (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	MID_DATA (MID$)
;
DEFPROC	strMid,FAR
	RETVAR	retMid,dword
	ARGVAR	pMidStr,dword
	ARGVAR	midPos,dword
	ARGVAR	midLen,dword
	ENTER
	mov	ax,[midPos].LW
	mov	dx,[midPos].HW
	call	getByteArg
	dec	ax			; AX = offset
	jl	sm9			; position must be 1 or more
	xchg	bx,ax			; BX = offset
	mov	ax,[midLen].LW
	mov	dx,[midLen].HW
	cmp	ax,-2			; PARM_OPT_REST (sign-extended)?
	jne	sm1
	cmp	dx,-1
	jne	sm1
	mov	ax,255			; use the rest of the string
	sub	dx,dx
sm1:	call	getByteArg		; AX = requested length
	lea	si,[pMidStr]
	call	getStrLen		; CX = string length
	sub	cx,bx			; CX = # chars from offset to end
	ja	sm2
	sub	cx,cx			; offset is past the end
sm2:	cmp	cx,ax
	jb	sm3
	xchg	cx,ax			; CX = substring length
sm3:	xchg	ax,bx			; AX = offset
	call	getSubStr
	mov	[retMid]._OFF,ax
	mov	[retMid]._SEG,dx
	LEAVE
	RETURN
sm9:	jmp	strIllegal
ENDPROC	strMid

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strInstr (INSTR)
;
; Returns the position (1-based) of string B in string A, starting at the
; given position, or zero if not found.  Like MSBASIC, if B is empty, the
; result is the starting position (unless A is empty or the starting position
; is past the end of A).
;
; Inputs:
;	32-bit return value
;	32-bit starting position (popped)
;	string value A (popped)
;	string value B (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	FALSE_DATA (INSTR)
;
DEFPROC	strInstr,FAR
	RETVAR	retInstr,dword
	ARGVAR	instrPos,dword
	ARGVAR	pInstrA,dword
	ARGVAR	pInstrB,dword
	ENTER
	push	ds
	mov	ax,[instrPos].LW
	mov	dx,[instrPos].HW
	call	getByteArg
	dec	ax			; AX = offset
	jl	si10			; position must be 1 or more
	xchg	bx,ax			; BX = offset
	lea	si,[pInstrB]
	call	getStrLen
	mov	dx,cx			; DX = length of B
	lea	si,[pInstrA]
	call	getStrLen		; CX = length of A
	sub	ax,ax			; AX = result (zero)
	cmp	bx,cx			; offset within A?
	jae	si8			; no
	inc	bx			; BX = position
	test	dx,dx			; is B empty?
	jz	si7			; yes, result is the position
	dec	bx			; BX = offset
	sub	cx,bx			; CX = # chars from offset to end
	sub	cx,dx			; CX = # positions to try - 1
	jb	si8			; B is longer than the rest of A
	inc	cx
	lds	si,[pInstrA]
	lea	si,[si+bx+1]		; DS:SI -> 1st char to try
	les	di,[pInstrB]
	inc	di			; ES:DI -> 1st char of B
si1:	push	cx
	push	si
	push	di
	mov	cx,dx
	repe	cmpsb
	pop	di
	pop	si
	pop	cx
	je	si6			; match
	inc	si
	inc	bx
	loop	si1
	jmp	short si8		; no match
si6:	inc	bx			; BX = position
si7:	xchg	ax,bx			; AX = result
si8:	push	ax
	les	di,[pInstrA]
	call	releaseStr
	les	di,[pInstrB]
	call	releaseStr
	pop	ax
	mov	[retInstr].LW,ax
	mov	[retInstr].HW,0
	pop	ds
	LEAVE
	RETURN
si10:	jmp	strIllegal
ENDPROC	strInstr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strStr (STR$)
;
; Without the FPU driver, there are no doubles, so STR$ takes a long instead
; (see genFuncExpr).
;
; Inputs:
;	32-bit return value
;	pointer to double (popped), or a long if there's no FPU driver
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	STR_DATA (STR$)
;
DEFPROC	strStr,FAR
	RETVAR	retStr,dword
	ARGVAR	pStrNum,dword
	LOCVAR	strBuf,byte,32
	ENTER
	push	ds
	push	ss
	pop	es
	mov	ax,[pStrNum].LW
	mov	bx,[pStrNum].HW		; BX:AX = long (if no FPU driver)
	cmp	word ptr ss:[PSP_FPUTBL]._SEG,0
	je	sst4			; no FPU driver
;
; If the double is an integer that fits in 32 bits (eg, STR$(I)), we format
; it with ITOA, which is much faster than FPU_DTOA.  Such a double is zero or
; has an exponent from 0 to 30, and no fraction bits are shifted out when its
; mantissa is shifted right by 52-exponent.
;
	lds	si,[pStrNum]		; DS:SI -> double
	mov	dx,[si+6]
	mov	ax,dx
	add	ax,ax			; AX = double without its sign
	or	ax,[si+4]
	or	ax,[si+2]
	or	ax,[si]
	mov	bx,ax			; BX:AX = zero if the double is zero
	jz	sst4
	mov	ax,dx
	and	ax,7FF0h
	mov	cl,4
	shr	ax,cl			; AX = biased exponent
	neg	ax
	add	ax,1075			; AX = # bits to shift (52-exponent)
	cmp	ax,22
	jb	sst8			; too large
	cmp	ax,52
	ja	sst8			; too small
	xchg	di,ax
	mov	ax,[si]
	mov	bx,[si+2]
	mov	cx,[si+4]
	and	dx,000Fh
	or	dl,10h			; DX:CX:BX:AX = mantissa
	sub	si,si			; SI = fraction bits
sst2:	shr	dx,1
	rcr	cx,1
	rcr	bx,1
	rcr	ax,1
	adc	si,0
	dec	di
	jnz	sst2
	test	si,si			; any fraction bits?
	jnz	sst8			; yes
	lds	si,[pStrNum]
	test	byte ptr [si+7],80h
	jz	sst4
	neg	bx
	neg	ax
	sbb	bx,0			; BX:AX = negative value
sst4:	xchg	si,ax
	mov	dx,bx			; DX:SI = value
	lea	di,[strBuf]		; ES:DI -> buffer
	mov	bx,((PF_LONG OR PF_SIGN OR PF_HASH) SHL 8) OR 10
	sub	cx,cx
	DOSUTIL	ITOA			; AX = # of characters
	xchg	cx,ax
	jmp	short sst9

sst8:	lds	si,[pStrNum]		; DS:SI -> double
	lea	di,[strBuf]		; ES:DI -> buffer
	mov	cx,32			; CX = size of buffer
	sub	dx,dx			; DX = width (none)
	mov	ax,(PF_HASH SHL 8) OR 0FFh
	mov	bx,FPU_DTOA		; AL = precision (none)
	call	callFPUFunc		; AH = flags (PF_HASH)
	lea	cx,[strBuf]
	sub	di,cx			; DI = # chars
	xchg	cx,di
sst9:	lea	si,[strBuf]
	call	newStr
	mov	[retStr]._OFF,ax
	mov	[retStr]._SEG,dx
	pop	ds
	LEAVE
	RETURN
ENDPROC	strStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strVal (VAL)
;
; Like MSBASIC, blanks (spaces, tabs, and linefeeds) are ignored, and if the
; string doesn't begin with a number, the result is zero.  The &H (hex) and
; &O (octal) prefixes are supported too (as is & alone, for octal, and 0x,
; for hex); such a value is converted to decimal digits for FPU_ATOD.
;
; Without the FPU driver, there are no doubles, so VAL returns a long instead
; (see genFuncExpr), converting only an integer (eg, "3.9" is 3).
;
; Inputs:
;	pointer to double result (in a slot), or 32-bit return value if there's
;	no FPU driver
;	string value (popped)
;
; Outputs:
;	double (or 32-bit) result updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genReadVars (generated code), VAL_DATA (VAL)
;
DEFPROC	strVal,FAR
	RETVAR	pValNum,dword
	ARGVAR	pValStr,dword
	LOCVAR	valBuf,byte,256
	ENTER
	push	ds
	push	ss
	pop	es
	lea	di,[valBuf]		; ES:DI -> buffer
	lds	si,[pValStr]
	sub	cx,cx
	test	si,si
	jz	sv3
	lodsb
	mov	cl,al
sv1:	lodsb
	cmp	al,' '
	je	sv2
	cmp	al,CHR_TAB
	je	sv2
	cmp	al,CHR_LINEFEED
	je	sv2
	stosb
sv2:	loop	sv1
sv3:	mov	al,0
	stosb				; null-terminate the buffer
	les	di,[pValStr]
	call	releaseStr
	push	ss
	pop	ds
	lea	si,[valBuf]		; DS:SI -> buffer
	mov	bl,10			; BL = base 10 (if no prefix)
	mov	ax,[si]
	or	ah,20h			; lower-case the 2nd character
	cmp	ax,'x0'			; "0x" hex prefix?
	je	sv3a			; yes
	cmp	al,'&'			; hex or octal prefix?
	jne	sv5			; no
sv3a:	inc	si
	lodsb
	and	al,NOT 20h		; upper-case the prefix letter
	mov	bl,16
	cmp	al,'H'
	je	sv4
	cmp	al,'X'
	je	sv4
	mov	bl,8
	cmp	al,'O'
	je	sv4
	dec	si			; no letter, so it's octal
sv4:	mov	cx,-1			; CX = length (buffer is null-terminated)
	DOSUTIL	ATOI32			; DX:AX = value
	cmp	word ptr ss:[PSP_FPUTBL]._SEG,0
	je	sv8			; no FPU driver, so it's the result
	xchg	si,ax			; DX:SI = value
	push	ss
	pop	es
	lea	di,[valBuf]		; ES:DI -> buffer
	mov	bx,((PF_LONG OR PF_SIGN) SHL 8) OR 10
	sub	cx,cx
	DOSUTIL	ITOA			; AL = # of characters
	mov	ah,0
	add	di,ax
	mov	byte ptr es:[di],0	; null-terminate the decimal digits
	lea	si,[valBuf]		; DS:SI -> buffer
sv5:	cmp	word ptr ss:[PSP_FPUTBL]._SEG,0
	je	sv4			; no FPU driver, so convert a long
	les	di,[pValNum]		; ES:DI -> result
	mov	bx,FPU_ATOD
	call	callFPUFunc
	jnc	sv9
	les	di,[pValNum]		; no number, so the result is zero
	sub	ax,ax
	mov	cx,4
	rep	stosw
	jmp	short sv9
sv8:	mov	[pValNum].LW,ax
	mov	[pValNum].HW,dx
sv9:	pop	ds
	LEAVE
	RETURN
ENDPROC	strVal

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strSpace (SPACE$)
;
; Returns a string of spaces with the length.
;
; Inputs:
;	32-bit return value
;	32-bit length (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	FALSE_DATA (SPACE$), STR_DATA (SPC)
;
DEFPROC	strSpace,FAR
	RETVAR	retSpace,dword
	ARGVAR	spaceLen,dword
	ENTER
	mov	bl,' '
	mov	ax,[spaceLen].LW
	mov	dx,[spaceLen].HW
	call	fillStr
	mov	[retSpace]._OFF,ax
	mov	[retSpace]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strSpace

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strString (STRING$)
;
; Returns a string of the character with the length.
;
; Inputs:
;	32-bit return value
;	32-bit length (popped)
;	32-bit character code (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	pv6 (STRING$)
;
DEFPROC	strString,FAR
	RETVAR	retString,dword
	ARGVAR	stringLen,dword
	ARGVAR	stringChr,dword
	ENTER
	mov	ax,[stringChr].LW
	mov	dx,[stringChr].HW
	call	getByteArg
	xchg	bx,ax			; BL = character code
	mov	ax,[stringLen].LW
	mov	dx,[stringLen].HW
	call	fillStr
	mov	[retString]._OFF,ax
	mov	[retString]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strString

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fillStr
;
; Allocates a string of the length, filled with the character.
;
; Inputs:
;	DX:AX = length
;	BL = character
;
; Outputs:
;	DX:AX = new string value, filled with the character
;
; Modifies:
;	AX, CX, DX, DI, ES
;
; Called by:
;	strSpace, strString
;
DEFPROC	fillStr
	call	getByteArg
	xchg	cx,ax			; CX = length
	sub	ax,ax
	cwd
	jcxz	fl9
	call	allocStr		; ES:DI -> new string
	push	di
	inc	di
	mov	al,bl
	rep	stosb
	pop	ax
	mov	dx,es
fl9:	ret
ENDPROC	fillStr

CODE	ENDS

	end
