;
; BASIC-DOS String Support Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFUNC equ 1
	include	cmd.inc
	include	str.inc

CODE    SEGMENT

	EXTNEAR	<allocStrSpace,freeBlock,rtError>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;
; A string value is a far pointer to a length byte (1-255) followed by the
; string's characters; an empty string is a null pointer.  String constants
; live in code blocks, and all other strings live in the string pool, which
; consists of zero or more string blocks (SBLKs).  Each string in the pool is
; an entry with a 5-byte header preceding the length byte:
;
;	tag (STR_FREE, STR_TEMP, STR_HELD, or STR_OWNED)
;	owner (far pointer to the variable that owns the string, if STR_OWNED)
;
; A tag of zero (STR_PAD) is a single byte of padding instead.  Entries are
; allocated from the end of a block (BLK_FREE), and when a string is freed, it
; becomes a STR_FREE entry, unless it's at the end of its block, in which case
; BLK_FREE simply moves back.
;
; A STR_TEMP string is the result of a string operation (eg, concatenation or
; LEFT$), and every function that consumes a string value calls releaseStr,
; which frees the string if it's a STR_TEMP.  Assigning a STR_TEMP string to
; a variable simply changes its tag to STR_OWNED and sets its owner; all other
; strings (eg, constants and strings owned by other variables) are copied.
; A STR_HELD string is a STR_TEMP string passed to a user-defined function,
; which must not be freed until the function returns, since the function may
; use its parameter more than once, or the string of a function's local
; variable (see setStr), which is on the stack only until the function returns.
;
; When there's no room at the end of any block, compactStrs moves STR_OWNED
; strings down over any free space (updating their owners), frees any STR_TEMP
; or STR_HELD strings that are no longer referenced (eg, those passed to a
; user-defined function that has since returned), and frees any empty blocks.
;
; Moving a string while an expression is being evaluated would be a problem
; if a pointer to it was waiting on the stack.  However, all such pointers live
; on the stack, which is small, so compactBlock scans the stack for pointers
; into the block, and any string that is referenced is "pinned" (ie, not moved
; or freed).  That makes it safe to compact the pool at any time.
;
MAX_PINS	equ	16		; max pinned strings per block

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; allocStr
;
; Allocates a STR_TEMP string with the given length.  We first look for room
; at the end of a block; failing that, we compact the pool, and if that doesn't
; leave a block with a quarter of its size to spare (so that we don't compact
; again soon), we allocate a new block (or failing that, settle for any block
; with enough room).
;
; Inputs:
;	CX = length (1-255)
;
; Outputs:
;	ES:DI -> length byte of new string (if there's no room, an error is
;	reported and the program is aborted)
;
; Modifies:
;	AX, DI, ES
;
; Called by:
;	doFields, evalAddStr, fileIoctlStr, fileMkd, fillStr, getSubStr,
;	lsetStr, newStr, readData, setStr, strChr, strHistory, strTab,
;	strUCase
;
DEFPROC	allocStr
	push	bx
	push	cx
	push	dx
	push	si
	mov	dx,cx
	add	dx,STR_HDR+1		; DX = size of entry
	mov	bl,0			; BL = pass #
al1:	mov	si,ss:[PSP_HEAP]
	mov	ax,ss:[si].SBLKDEF.BDEF_NEXT
al2:	test	ax,ax			; end of chain?
	jz	al4			; yes
	mov	es,ax
	mov	ax,es:[BLK_SIZE]
	mov	cx,ax
	sub	ax,es:[BLK_FREE]	; AX = room at end of block
	cmp	bl,1			; pass 1 requires extra room
	jne	al3
	shr	cx,1
	shr	cx,1
	sub	ax,cx			; (a quarter of the block)
al3:	cmp	ax,dx			; (AX can be negative now)
	jge	al6
	mov	ax,es:[BLK_NEXT]
	jmp	al2
al4:	inc	bl
	cmp	bl,1			; pass 0 failed?
	jne	al5			; no
	call	compactStrs
	jmp	al1
al5:	cmp	bl,2			; pass 1 failed?
	jne	al8			; no, pass 2 failed, so give up
	push	ds
	push	ss
	pop	ds
	call	allocStrSpace		; ES:DI -> new block
	pop	ds
	jc	al1			; no new block, so try pass 2
al6:	mov	di,es:[BLK_FREE]
	add	es:[BLK_FREE],dx
	mov	al,STR_TEMP
	stosb
	sub	ax,ax
	stosw				; zero the owner
	stosw
	xchg	ax,dx
	sub	al,STR_HDR+1
	mov	es:[di],al		; set the length
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
al8:	jmp	strNoSpace
ENDPROC	allocStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; compactStrs
;
; Compacts every string block (see compactBlock), freeing any that end up
; empty.
;
; Inputs:
;	None
;
; Outputs:
;	None (but ES is zero if it was a block that was freed, since reloading
;	a freed selector would fault in protected mode)
;
; Modifies:
;	None
;
; Called by:
;	allocStr, cmdFile, ctrlc, genCode, strFre
;
DEFPROC	compactStrs
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	push	ss
	pop	ds			; DS -> heap
	mov	si,ds:[PSP_HEAP]
	lea	si,[si].SBLKDEF		; DS:SI -> head of SBLK chain
	mov	ax,[si].BDEF_NEXT
cs1:	test	ax,ax
	jz	cs9
	mov	es,ax
	push	es:[BLK_NEXT]
	call	compactBlock
	cmp	es:[BLK_FREE],size SBLK	; is the block empty now?
	jne	cs2			; no
	mov	bx,sp			; (DS = SS)
	mov	ax,es
	cmp	[bx+2],ax		; is it the caller's ES?
	jne	cs1a			; no
	mov	word ptr [bx+2],0	; yes, so return ES = 0 instead
cs1a:	push	si
	call	freeBlock		; free block ES in chain at DS:SI
	pop	si
cs2:	pop	ax
	jmp	cs1
cs9:	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	compactStrs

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
;	cmdMem, PREDEF_VARS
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

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; compactBlock
;
; First, we collect the offsets of any pointers into this block from the
; stack; those strings are pinned.  Then we walk the block, moving unpinned
; STR_OWNED strings down and updating their owners, skipping STR_FREE entries,
; padding, and unpinned STR_TEMP and STR_HELD strings (ie, freeing them), and
; padding any gap that precedes a pinned string.
;
; Inputs:
;	DS = SS (heap)
;	ES = block segment
;
; Outputs:
;	BLK_FREE updated
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	compactStrs
;
DEFPROC	compactBlock
	push	si
	push	bp
	sub	sp,MAX_PINS * 2
	mov	bp,sp			; SS:BP -> array of pinned offsets
	mov	bx,ds:[PSP_HEAP]
	lea	bx,[bx].STACK + size STACK - 4
	lea	si,[bp + MAX_PINS * 2]	; scan from above the array
	sub	dx,dx			; DX = # pins
	mov	ax,es
cb1:	cmp	si,bx			; done scanning the stack?
	ja	cb4			; yes
	cmp	[si+2],ax		; pointer into this block?
	jne	cb3			; no
	cmp	dx,MAX_PINS		; room for another pin?
	jb	cb2			; yes
	mov	dx,-1			; no, so pin everything
	jmp	short cb4
cb2:	mov	di,dx
	add	di,di
	mov	cx,[si]
	mov	[bp+di],cx		; record the offset
	inc	dx
cb3:	inc	si
	inc	si
	jmp	cb1

cb4:	mov	si,size SBLK		; SI = source
	mov	di,si			; DI = destination
cb5:	cmp	si,es:[BLK_FREE]
	jae	cb9
	mov	cl,es:[si]		; CL = tag
	test	cl,cl			; padding?
	jnz	cb6			; no
	inc	si
	jmp	cb5
cb6:	mov	bl,es:[si+STR_HDR]
	mov	bh,0
	add	bx,STR_HDR+1		; BX = size of entry
	cmp	cl,STR_FREE
	je	cb8			; skip free entries
	lea	ax,[si+STR_HDR]		; AX = offset of length byte
	call	isPinned
	je	cb7			; pinned
	cmp	cl,STR_OWNED
	jne	cb8			; unreferenced STR_TEMP or STR_HELD
	cmp	si,di			; does it need to move?
	je	cb7a			; no
	push	ds
	push	es
	pop	ds
	mov	cx,bx
	rep	movsb			; move it (SI and DI advance by BX)
	sub	di,bx			; ES:DI -> moved entry
	push	si
	lea	ax,[di+STR_HDR]
	lds	si,es:[di+1]		; DS:SI -> owner
	mov	[si]._OFF,ax		; update the owner
	mov	[si]._SEG,es
	pop	si
	pop	ds
	add	di,bx
	jmp	cb5
;
; The entry is pinned, so pad any gap preceding it and resume after it.
;
cb7:	mov	cx,si
	sub	cx,di
	mov	al,STR_PAD
	rep	stosb
cb7a:	add	si,bx
	mov	di,si
	jmp	cb5
cb8:	add	si,bx
	jmp	cb5

cb9:	mov	es:[BLK_FREE],di
	add	sp,MAX_PINS * 2
	pop	bp
	pop	si
	ret
;
; isPinned returns ZF set if the offset in AX is one of the DX offsets at
; SS:BP (or if DX is -1).
;
isPinned:
	cmp	dx,-1
	je	ip9
	push	cx
	push	di
	mov	cx,dx
	mov	di,bp
	jcxz	ip8
ip1:	cmp	[di],ax
	je	ip7
	inc	di
	inc	di
	loop	ip1
ip8:	inc	cx			; clear ZF
ip7:	pop	di
	pop	cx
ip9:	ret
ENDPROC	compactBlock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; freeStr
;
; Frees a string in the pool (if it's at the end of the block, the block's
; BLK_FREE moves back).
;
; Inputs:
;	ES:DI -> length byte of string in the pool
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	freeVarStr, releaseStr, setStr
;
DEFPROC	freeStr
	push	ax
	push	di
	mov	byte ptr es:[di-STR_HDR],STR_FREE
	mov	al,es:[di]
	mov	ah,0
	inc	ax
	add	di,ax			; DI -> end of entry
	cmp	di,es:[BLK_FREE]	; at the end of the block?
	jne	fs9			; no
	sub	di,ax
	sub	di,STR_HDR		; DI -> start of entry
	mov	es:[BLK_FREE],di	; so just move BLK_FREE back
fs9:	pop	di
	pop	ax
	ret
ENDPROC	freeStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; releaseStr
;
; Frees the string if it's a STR_TEMP string; every function that consumes
; a string value should call this when it's done with the value.
;
; Inputs:
;	ES:DI = string value
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	doChain, doPlay, dosCall, evalAddStr, evalEQStr, fileCvd, fileIoctl,
;	findSpec, getSubStr, gfxDraw, gfxPaint, inputLine, keyDef, lsetStr,
;	midSet, openFile, printArgs, printfArgs, setPath, strAsc, strInstr,
;	strLen, strToChar, strToLong, strVal, widthDev, writeValue
;
DEFPROC	releaseStr
	call	isTempStr
	je	freeStr			; yes
	ret
ENDPROC	releaseStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; isTempStr
;
; Checks whether a string value is a STR_TEMP string in the pool.
;
; Inputs:
;	ES:DI = string value
;
; Outputs:
;	ZF set if the string is a STR_TEMP string in the pool
;
; Modifies:
;	None
;
; Called by:
;	evalAddStr, holdStr, releaseStr, setStr, strUCase
;
DEFPROC	isTempStr
	test	di,di			; empty string?
	jz	its8			; yes
	cmp	es:[BLK_SIG],SIG_SBLK	; in the pool?
	jne	its9			; no
	cmp	byte ptr es:[di-STR_HDR],STR_TEMP
	ret
its8:	cmp	di,1			; clear ZF
its9:	ret
ENDPROC	isTempStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; holdStr
;
; Changes the string on top of the caller's stack from STR_TEMP to STR_HELD
; (see the description of the pool above), leaving it on the stack.
;
; Inputs:
;	string value on stack (NOT popped)
;
; Outputs:
;	None
;
; Modifies:
;	DI, ES
;
; Called by:
;	genFuncExpr (generated code)
;
DEFPROC	holdStr,FAR
	push	bp
	mov	bp,sp
	les	di,[bp+6]
	call	isTempStr
	jne	hs9
	mov	byte ptr es:[di-STR_HDR],STR_HELD
hs9:	pop	bp
	ret
ENDPROC	holdStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swapArgs
;
; Swaps the two 32-bit values on top of the caller's stack (eg, to insert a
; default parameter before a parameter that has already been pushed).
;
; Inputs:
;	2 32-bit values on stack (NOT popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	genFuncExpr (generated code)
;
DEFPROC	swapArgs,FAR
	push	bp
	mov	bp,sp
	mov	ax,[bp+6]
	xchg	ax,[bp+10]
	mov	[bp+6],ax
	mov	ax,[bp+8]
	xchg	ax,[bp+12]
	mov	[bp+8],ax
	pop	bp
	ret
ENDPROC	swapArgs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setStr
;
; Sets a string variable.  The variable's current string (if any) is freed,
; and then the variable either adopts the new string (if it's STR_TEMP) or
; gets a copy of it.
;
; Inputs:
;	pointer to target string variable and then source string value on the
;	stack (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	doFields, genLet (generated code), genReadVars (generated code),
;	lsetStr
;
DEFPROC	setStr,FAR
	ARGVAR	pTargetVar,dword
	ARGVAR	pSource,dword
	ENTER
	push	ds
	lds	si,[pTargetVar]		; DS:SI -> variable
	les	di,[si]			; ES:DI = current value
	mov	ax,es
	cmp	di,[pSource]._OFF	; is the variable being set to itself?
	jne	ss1			; no
	cmp	ax,[pSource]._SEG
	je	ss9			; yes, nothing to do
ss1:	sub	ax,ax
	mov	[si]._OFF,ax		; set the variable to empty
	mov	[si]._SEG,ax
	test	di,di			; did it have a value?
	jz	ss2			; no
	cmp	es:[BLK_SIG],SIG_SBLK
	jne	ss2
	call	freeStr			; free the variable's string
ss2:	les	di,[pSource]
	test	di,di			; empty string?
	jz	ss9			; yes, so we're done
	call	isTempStr		; STR_TEMP string?
	je	ss3			; yes, so adopt it
	mov	cl,es:[di]
	mov	ch,0
	call	allocStr		; ES:DI -> new string
	push	di
	lds	si,[pSource]
	movsb				; copy the length byte
	mov	cl,es:[di-1]
	rep	movsb			; and the characters
	pop	di
;
; A local's string (see genLocal) is STR_HELD instead, so compactBlock leaves
; it alone while the local is on the stack and frees it after that.
;
ss3:	mov	ax,ss
	cmp	ax,[pTargetVar]._SEG	; is the variable a local?
	mov	al,STR_OWNED
	jne	ss4			; no
	dec	ax			; yes (AL = STR_HELD)
ss4:	mov	es:[di-STR_HDR],al
	mov	ax,[pTargetVar]._OFF
	mov	es:[di-STR_HDR+1],ax
	mov	ax,[pTargetVar]._SEG
	mov	es:[di-STR_HDR+3],ax
	lds	si,[pTargetVar]
	mov	[si]._OFF,di
	mov	[si]._SEG,es
ss9:	pop	ds
	LEAVE
	RETURN
ENDPROC	setStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalAddStr
;
; Concatenates two strings.  If A is a STR_TEMP string at the end of its
; block, and there's enough room after it, then B is simply appended to A;
; otherwise, a new string is allocated.
;
; Inputs:
;	string value A and then string value B on the stack (popped)
;
; Outputs:
;	string value A + B on the stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	EVAL_STR
;
DEFPROC	evalAddStr,FAR
	ARGVAR	pA,dword
	ARGVAR	pB,dword
	ENTER
	push	ds
	les	di,[pA]
	lds	si,[pB]
	test	si,si			; is B empty?
	jz	ea0			; yes, so the result is A
	test	di,di			; is A empty?
	jnz	ea1			; no
	mov	[pA]._OFF,si		; yes, so the result is B
	mov	[pA]._SEG,ds
ea0:	jmp	short ea9
ea1:	mov	al,es:[di]
	mov	ah,0
	mov	cl,[si]
	mov	ch,0			; CX = length of B
	add	ax,cx			; AX = length of A + B
	cmp	ax,255
	ja	ea10
	call	isTempStr		; is A a STR_TEMP string?
	jne	ea3			; no
	cmp	di,si			; is B the same string?
	jne	ea2			; no
	mov	dx,ds
	mov	bx,es
	cmp	dx,bx
	je	ea3			; yes
ea2:	mov	bl,es:[di]
	mov	bh,0			; BX = length of A
	lea	dx,[bx+di+1]		; DX -> end of A
	cmp	dx,es:[BLK_FREE]	; is A at the end of its block?
	jne	ea3			; no
	mov	dx,es:[BLK_SIZE]
	sub	dx,es:[BLK_FREE]
	cmp	dx,cx			; enough room for B?
	jb	ea3			; no
	add	es:[BLK_FREE],cx
	mov	es:[di],al		; update the length of A
	add	di,bx
	inc	di			; ES:DI -> end of A
	inc	si			; DS:SI -> chars of B
	rep	movsb			; append B
	jmp	short ea8

ea3:	xchg	cx,ax			; CX = length of A + B
	call	allocStr		; ES:DI -> new string
	push	di
	inc	di
	lds	si,[pA]
	lodsb
	mov	cl,al
	rep	movsb			; copy A
	lds	si,[pB]
	lodsb
	mov	cl,al
	rep	movsb			; copy B
	pop	di
	push	es
	push	di
	les	di,[pA]
	call	releaseStr
	pop	[pA]._OFF		; the result is the new string
	pop	[pA]._SEG
ea8:	les	di,[pB]
	call	releaseStr
ea9:	pop	ds
	LEAVE
	ret	4			; clean off the B value
ea10:	jmp	strTooLong
ENDPROC	evalAddStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalEQStr
;
; Comparing strings requires comparing corresponding bytes until the bytes
; are unequal or until the end of both strings is reached.  The result of the
; final byte comparison determines the return value.
;
; Null pointers indicate empty strings and can be detected by checking either
; the segment OR the offset for zero; both will be zero, but it's sufficient to
; check only one, since non-null pointers never have a zero segment OR offset.
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	EVAL_STR, evalGEStr (via evalGE, via evalRelStr),
;	evalGTStr (via evalGT, via evalRelStr),
;	evalLEStr (via evalLE, via evalRelStr),
;	evalLTStr (via evalLT, via evalRelStr),
;	evalNEStr (via evalNE, via evalRelStr)
;
DEFPROC	evalEQStr,FAR
	mov	bx,offset evalEQ
	DEFLBL	evalRelStr,near
	ARGVAR	pStrA,dword
	ARGVAR	pStrB,dword
	ENTER
	push	ds
	sub	cx,cx			; CL = len of strA, CH = len of strB
	lds	si,[pStrA]
	les	di,[pStrB]
	test	si,si
	jz	es1
	lodsb
	mov	cl,al
es1:	test	di,di
	jz	es2
	mov	ch,es:[di]
	inc	di
;
; We're ready to start comparing corresponding bytes; the lengths in CL and CH
; determine whether we can really fetch another byte from DS:[SI] and ES:[DI],
; respectively; otherwise, the zeros we preload in AL and AH are used instead.
;
es2:	sub	ax,ax
	jcxz	es5			; end of both strings has been reached
	test	cl,cl
	jz	es3
	lodsb				; AL = next byte from strA
	dec	cx			; CL = CL - 1
es3:	test	ch,ch
	jz	es4
	mov	ah,es:[di]		; AH = next byte from strB
	inc	di			;
	dec	ch			; CH = CH - 1
es4:	cmp	al,ah
	je	es2
es5:	jmp	bx

evalEQ:	je	evalT
	jmp	short evalF
evalNE:	jne	evalT
	jmp	short evalF
evalLT:	jb	evalT
	jmp	short evalF
evalGT:	ja	evalT
	jmp	short evalF
evalLE:	jbe	evalT
	jmp	short evalF
evalGE:	jb	evalF

evalT:	mov	ax,-1
	jmp	short evalX

evalF:	sub	ax,ax
evalX:	les	di,[pStrA]
	call	releaseStr
	les	di,[pStrB]
	call	releaseStr
	cwd
	mov	[pStrA].LW,ax
	mov	[pStrA].HW,dx
	pop	ds
	LEAVE
	ret	4
ENDPROC	evalEQStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalNEStr
;
; Compares two strings, returning -1 if they're not equal, otherwise 0 (see
; evalEQStr).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	EVAL_STR
;
DEFPROC	evalNEStr,FAR
	mov	bx,offset evalNE
	jmp	evalRelStr
ENDPROC	evalNEStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalLTStr
;
; Compares two strings, returning -1 if the first is less than the second,
; otherwise 0 (see evalEQStr).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	EVAL_STR
;
DEFPROC	evalLTStr,FAR
	mov	bx,offset evalLT
	jmp	evalRelStr
ENDPROC	evalLTStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalGTStr
;
; Compares two strings, returning -1 if the first is greater than the second,
; otherwise 0 (see evalEQStr).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	EVAL_STR
;
DEFPROC	evalGTStr,FAR
	mov	bx,offset evalGT
	jmp	evalRelStr
ENDPROC	evalGTStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalLEStr
;
; Compares two strings, returning -1 if the first is less than or equal to the
; second, otherwise 0 (see evalEQStr).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	EVAL_STR
;
DEFPROC	evalLEStr,FAR
	mov	bx,offset evalLE
	jmp	evalRelStr
ENDPROC	evalLEStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalGEStr
;
; Compares two strings, returning -1 if the first is greater than or equal to
; the second, otherwise 0 (see evalEQStr).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	EVAL_STR
;
DEFPROC	evalGEStr,FAR
	mov	bx,offset evalGE
	jmp	evalRelStr
ENDPROC	evalGEStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; Runtime errors
;
; These report the error (see rtError), using MSBASIC's error numbers.
;
strNoSpace:
	mov	al,BERR_NOSTRS		; "Out of string space"
	jmp	short strError
strTooLong:
	mov	al,BERR_STRLONG		; "String too long"
	jmp	short strError
	DEFLBL	strIllegal,near
	mov	al,BERR_ILLFUNC		; "Illegal function call"
strError:
	jmp	rtError

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getByteArg
;
; Checks that a 32-bit argument is a byte (0-255).
;
; Inputs:
;	DX:AX = 32-bit value
;
; Outputs:
;	AX = value (if it's not 0-255, an Illegal function call error occurs)
;
; Modifies:
;	AX
;
; Called by:
;	fillStr, keyDef, strChr, strInput, strInstr, strLeft, strMid, strRight,
;	strString, widthDev
;
DEFPROC	getByteArg
	test	dx,dx
	jnz	strIllegal
	cmp	ax,255
	ja	strIllegal
	ret
ENDPROC	getByteArg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getStrLen
;
; Gets the length of a string value.
;
; Inputs:
;	SS:SI -> string value
;
; Outputs:
;	CX = length of string
;
; Modifies:
;	CX, DI, ES
;
; Called by:
;	strInstr, strLeft, strLen, strMid, strRight, strUCase
;
DEFPROC	getStrLen
	les	di,ss:[si]
	sub	cx,cx
	test	di,di
	jz	gsl9
	mov	cl,es:[di]
gsl9:	ret
ENDPROC	getStrLen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSubStr
;
; Returns the substring of the string value at SS:SI with the given offset
; and length (which must be within the string), releasing the string value
; unless the substring is the entire string.
;
; Inputs:
;	SS:SI -> string value
;	AX = offset of substring (0-based)
;	CX = length of substring
;
; Outputs:
;	DX:AX = substring value
;
; Modifies:
;	AX, CX, DX, DI, ES
;
; Called by:
;	strLeft, strMid, strRight
;
DEFPROC	getSubStr
	jcxz	gss8			; empty substring
	les	di,ss:[si]
	test	ax,ax			; does it start at the beginning?
	jnz	gss2			; no
	cmp	cl,es:[di]		; and is it the entire string?
	jne	gss2			; no
	xchg	ax,di			; yes, the result is the string itself
	mov	dx,es
	ret
gss2:	push	ax
	call	allocStr		; ES:DI -> new string
	pop	ax
	push	ds
	push	si
	lds	si,ss:[si]		; DS:SI -> string value
	add	si,ax
	inc	si			; DS:SI -> 1st char of substring
	push	di
	mov	cl,es:[di]
	mov	ch,0
	inc	di
	rep	movsb
	pop	di
	pop	si
	pop	ds
	push	es
	push	di
	les	di,ss:[si]
	call	releaseStr
	pop	ax
	pop	dx
	ret
gss8:	les	di,ss:[si]
	call	releaseStr
	sub	ax,ax
	cwd
	ret
ENDPROC	getSubStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; newStr
;
; Allocates a string and copies the characters at SS:SI to it.
;
; Inputs:
;	SS:SI -> characters
;	CX = # of characters (zero for an empty string)
;
; Outputs:
;	DX:AX = string value
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	fileItem, strArg, strCurDir, strDir, strHex, strInkey, strInput,
;	strPath, strStr, strTime
;
DEFPROC	newStr
	sub	ax,ax
	cwd
	jcxz	ns9
	call	allocStr		; ES:DI -> new string
	push	ds
	push	ss
	pop	ds
	push	di
	inc	di
	rep	movsb
	pop	ax
	mov	dx,es
	pop	ds
ns9:	ret
ENDPROC	newStr

CODE	ENDS

	end
