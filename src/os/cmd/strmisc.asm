;
; BASIC-DOS String Functions (Miscellaneous)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The string functions that don't extract, search, or convert strings (HEX$,
; OCT$, UCASE$, LCASE$, INKEY$, DATE$, TIME$, and FRE) moved here from
; STRHELP.ASM when it reached MASM's symbol space limit.
;
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<allocStr,compactStrs,isTempStr,newStr,getStrLen>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strHex (HEX$)
;
; Returns a value as a string of hexadecimal digits.  Its strBase entry,
; which strOct uses, takes the base in BL.  Negative values are treated as
; unsigned 32-bit values (eg, HEX$(-1) is "FFFFFFFF").
;
; Inputs:
;	32-bit return value
;	32-bit value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	PREDEF_VARS, strOct (via strBase)
;
DEFPROC	strHex,FAR
	mov	bl,16
	DEFLBL	strBase,near
	RETVAR	retBase,dword
	ARGVAR	baseNum,dword
	LOCVAR	baseBuf,byte,12
	ENTER
	mov	si,[baseNum].LW
	mov	dx,[baseNum].HW		; DX:SI = value
	mov	bh,PF_LONG
	sub	cx,cx
	push	ss
	pop	es
	lea	di,[baseBuf]
	push	di
	DOSUTIL	ITOA			; AL = # of digits
	pop	si
	mov	cl,al
	mov	ch,0
	call	newStr
	mov	[retBase]._OFF,ax
	mov	[retBase]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strHex

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strOct (OCT$)
;
; Returns a value as a string of octal digits (see strHex).
;
; Inputs:
;	32-bit return value
;	32-bit value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	MID_DATA (the PREDEF_VARS entry for OCT$ that follows it)
;
DEFPROC	strOct,FAR
	mov	bl,8
	jmp	strBase
ENDPROC	strOct

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strUCase (UCASE$)
;
; Returns a string with its lower-case letters converted to upper case (in
; place, if it's a temporary string).  Its strCase entry, which strLCase
; uses, flips the case of the characters from BL through BH.
;
; Inputs:
;	32-bit return value
;	string value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	strLCase (via strCase),
;	TIMER_DATA (the PREDEF_VARS entry for UCASE$ that follows it)
;
DEFPROC	strUCase,FAR
	mov	bx,('z' SHL 8) OR 'a'	; BL = 'a', BH = 'z'
	DEFLBL	strCase,near
	RETVAR	retCase,dword
	ARGVAR	pCaseStr,dword
	ENTER
	push	ds
	lea	si,[pCaseStr]
	call	getStrLen		; CX = length, ES:DI = string
	jcxz	sc9
	call	isTempStr		; can we modify the string in place?
	je	sc1			; yes
	push	bx
	call	allocStr		; ES:DI -> new string
	pop	bx
	lds	si,[pCaseStr]
	push	di
	movsb
	mov	cl,es:[di-1]
	rep	movsb			; copy the string
	pop	di
	mov	[pCaseStr]._OFF,di	; and use the copy instead
	mov	[pCaseStr]._SEG,es
sc1:	push	di
	mov	cl,es:[di]
	inc	di
sc2:	mov	al,es:[di]
	cmp	al,bl
	jb	sc3
	cmp	al,bh
	ja	sc3
	xor	al,20h			; flip the case
	mov	es:[di],al
sc3:	inc	di
	loop	sc2
	pop	di
sc9:	mov	ax,[pCaseStr]._OFF
	mov	[retCase]._OFF,ax
	mov	ax,[pCaseStr]._SEG
	mov	[retCase]._SEG,ax
	pop	ds
	LEAVE
	RETURN
ENDPROC	strUCase

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strLCase (LCASE$)
;
; Returns a string with its upper-case letters converted to lower case (see
; strUCase).
;
; Inputs:
;	32-bit return value
;	string value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	FALSE_DATA (the PREDEF_VARS entry for LCASE$ that follows it)
;
DEFPROC	strLCase,FAR
	mov	bx,('Z' SHL 8) OR 'A'	; BL = 'A', BH = 'Z'
	jmp	strCase
ENDPROC	strLCase

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strInkey (INKEY$)
;
; Returns the next key (if any) without waiting; extended keys (eg, cursor
; keys and function keys) are returned as two characters: a null and the
; scan code.
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	FALSE_DATA (the PREDEF_VARS entry for INKEY$ that follows it)
;
DEFPROC	strInkey,FAR
	RETVAR	retInkey,dword
	LOCVAR	keyBuf,word
	ENTER
	sub	cx,cx
	mov	dl,0FFh
	mov	ah,DOS_TTY_IO
	int	21h			; ZF set if no key
	jz	sk8
	inc	cx
	mov	byte ptr [keyBuf],al
	test	al,al			; extended key?
	jnz	sk8			; no
	mov	ah,DOS_TTY_IO
	int	21h
	mov	byte ptr [keyBuf+1],al	; scan code
	inc	cx
sk8:	lea	si,[keyBuf]
	call	newStr
	mov	[retInkey]._OFF,ax
	mov	[retInkey]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strInkey

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strDate (DATE$)
;
; Returns the date as "MM-DD-YYYY" (using strTime's strDT code).
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	pv4 (the PREDEF_VARS entry for DATE$)
;
DEFPROC	strDate,FAR
	RETVAR	retDate,dword
	LOCVAR	dateBuf,byte,10
	ENTER
	push	ss
	pop	es
	lea	di,[dateBuf]
	mov	ah,DOS_MSC_GETDATE
	int	21h			; CX = year, DH = month, DL = day
	mov	bx,'--'
	mov	al,dh
	call	putDigits		; "MM-"
	mov	al,dl
	call	putDigits		; "DD-"
	xchg	ax,cx
	mov	cl,100
	div	cl			; AL = century, AH = year
	push	ax
	call	put2Digits		; "YY"
	pop	ax
	mov	al,ah
	call	put2Digits		; "YY"
	mov	cx,10
	jmp	short strDT
ENDPROC	strDate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strTime (TIME$)
;
; Returns the time as "HH:MM:SS".  Its strDT entry, which strDate uses,
; returns the CX characters in the frame's buffer as a new string.
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	pv4 (the PREDEF_VARS entry for TIME$), strDate (via strDT)
;
DEFPROC	strTime,FAR
	RETVAR	retTime,dword
	LOCVAR	timeBuf,byte,10
	ENTER
	push	ss
	pop	es
	lea	di,[timeBuf]
	mov	ah,DOS_MSC_GETTIME
	int	21h			; CH = hour, CL = min, DH = sec
	mov	bx,'::'
	mov	al,ch
	call	putDigits		; "HH:"
	mov	al,cl
	call	putDigits		; "MM:"
	mov	al,dh
	call	put2Digits		; "SS"
	mov	cx,8
	DEFLBL	strDT,near
	lea	si,[timeBuf]
	call	newStr
	mov	[retTime]._OFF,ax
	mov	[retTime]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strTime

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; putDigits
;
; Stores AL as two decimal digits at ES:DI, followed by BL.
;
; Inputs:
;	AL = value (0-99)
;	BL = character to store after the digits
;	ES:DI -> buffer
;
; Outputs:
;	ES:DI -> next byte of the buffer
;
; Modifies:
;	AX, DI
;
; Called by:
;	strDate, strTime
;
DEFPROC	putDigits
	call	put2Digits
	mov	al,bl
	stosb
	ret
ENDPROC	putDigits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put2Digits
;
; Stores AL as two decimal digits at ES:DI.
;
; Inputs:
;	AL = value (0-99)
;	ES:DI -> buffer
;
; Outputs:
;	ES:DI -> next byte of the buffer
;
; Modifies:
;	AX, DI
;
; Called by:
;	putDigits, strDate, strTime
;
DEFPROC	put2Digits
	aam				; AH = tens, AL = ones
	xchg	al,ah
	add	ax,'00'
	stosw
	ret
ENDPROC	put2Digits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strFre (FRE)
;
; Compacts the string pool and then returns the amount of free memory, in
; bytes, or if the argument is negative (eg, FRE(-1)), the amount of memory
; owned by this session (ie, by our PSP), which other sessions can't change
; (eg, for leak checks while other sessions are running).
;
; Inputs:
;	32-bit return value
;	32-bit value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	PREDEF_VARS
;
DEFPROC	strFre,FAR
	RETVAR	retFre,dword
	ARGVAR	freArg,dword
	LOCVAR	freType,word
	ENTER
	push	ds
	call	compactStrs
	mov	ax,1			; AX = 1 (free blocks)
	cmp	[freArg].HW,0		; negative argument?
	jge	fr0			; no
	mov	al,3			; AX = 3 (our own blocks)
fr0:	mov	[freType],ax
	sub	cx,cx			; CX = memory block #
	mov	[retFre].LW,cx
	mov	[retFre].HW,cx		; total bytes (none yet)
fr1:	mov	dx,[freType]		; DL = type of block
	DOSUTIL	QRYMEM			; SI:DX = size (in bytes)
	jc	fr8
	add	[retFre].LW,dx
	adc	[retFre].HW,si
	inc	cx
	jmp	fr1
fr8:	pop	ds
	LEAVE
	RETURN
ENDPROC	strFre

CODE	ENDS

	end
