;
; BASIC-DOS Code Generator Function Calls
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Generates code for calls to predefined and user-defined functions in
; expressions (see genExpr in genexp.asm).
;
	GENDEFS equ 1
	include	cmd.inc
	include	gen.inc

CODE    SEGMENT

	EXTNEAR	<genExpr,genCvtType,genPushSlot,getVar,holdStr,swapArgs>
	EXTNEAR	<genCallCS,genCallFar,genPushImmLong,genPushBPOffset>
	EXTNEAR	<genPushLong,genPushZeroLong,chkUpper,loadOvl>
	EXTNEAR	<getNextSymbol,peekNextSymbol,memError,codeSeg>
	EXTBYTE	<STR_DATA,VAL_DATA,TIMER_DATA>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genFuncExpr
;
; Generate code for "func(parm1,parm2,...)".  The func variable has already
; been parsed and DX:SI has been set to the corresponding function data.
;
; NOTE: Function data for predefined functions is actually at CS:SI, but
; since we must also support user-defined functions, we can't assume that.
; This is why we must use the loadFuncData helper function, instead of simple
; LODSW CS: instructions.
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;	DX:SI -> function data
;
; Outputs:
;	Carry clear if successful, AH = return type
;
; Modifies:
;	Any
;
; Called by:
;	genExpr, genLet
;
DEFPROC	genFuncExpr
	LOCVAR	nFuncParms,byte
	LOCVAR	nFuncType,byte
	LOCVAR	pFuncData,dword
	LOCVAR	fLongs,word
	ENTER
	sub	cx,cx			; CX = 0 if no parms supplied
	mov	[pFuncData]._OFF,si
	mov	[pFuncData]._SEG,dx
;
; Without the FPU driver, there are no doubles, but VAL and STR$ can still
; convert between strings and longs (see strVal and strStr), and TIMER can
; return whole seconds (see getTimer), so for them, a VAR_DOUBLE return value
; or parameter is a VAR_LONG instead (see gfeLong).
;
	mov	[fLongs],cx
	cmp	word ptr ss:[PSP_FPUTBL]._SEG,cx
	jne	gfeA			; FPU driver present
	mov	ax,cs
	cmp	dx,ax			; predefined function?
	jne	gfeA			; no
	cmp	si,offset VAL_DATA
	je	gfeL
	cmp	si,offset TIMER_DATA
	je	gfeL
	cmp	si,offset STR_DATA
	jne	gfeA
gfeL:	inc	[fLongs]
gfeA:	call	loadFuncData
	call	gfeLong
	mov	word ptr [nFuncType],ax	; nFuncType = AL, nFuncParms = AH
;
; NOTE: peekNextSymbol can "fail" for any number of reasons, including
; the fact that not all operators that may follow an unparenthesized function
; reference are symbols (eg, "MOD").  So we must be very forgiving here.
;
	call	peekNextSymbol		; check for parenthesis
	jbe	gfe0
	cmp	al,'('
	jne	gfe0
	inc	cx			; CX = 1 if one or more parms supplied
	call	getNextSymbol		; consume the parenthesis
;
; For VAR_LONG functions, the generated stack frame needs to begin with room
; for a VAR_LONG return value; we use genPushLong instead of genPushZeroLong
; because it generates less code AND it doesn't matter what value gets pushed.
; For VAR_DOUBLE functions, the return value is a pointer to a slot in our
; code block, where the function will store its result.
;
gfe0:	cmp	[nFuncType],VAR_DOUBLE
	jne	gfe0a
	push	cx
	call	genPushSlot
	pop	cx
	jmp	short gfe1
gfe0a:	call	genPushLong

gfe1:	dec	[nFuncParms]		; more parameters?
	jl	gfe6			; no
	jcxz	gfe3			; yes, but no (more) have been supplied

	call	genParm			; process parameter expression
	jbe	gfe2x			; no value supplied (or an error)

	push	ax			; save last symbol from genExpr
	call	loadFuncData		; AL = parameter type
	cmp	al,VAR_LSKIP		; optional VAR_LONG we can skip?
	jne	gfe1b			; no
	mov	al,VAR_LONG
	cmp	dl,VAR_STR		; was a string supplied instead?
	jne	gfe1b			; no
	push	cx
	push	dx
	mov	al,ah
	cbw
	cwd
	xchg	cx,ax			; DX:CX = default value
	call	genPushImmLong		; push the default value
	GENCALL	swapArgs		; and move it below the string
	pop	dx
	pop	cx
	dec	[nFuncParms]		; the string is the next parameter
	call	loadFuncData		; AL = its type
;
; A string passed to a user-defined function must be held (see holdStr),
; since the function may use its parameter more than once.
;
gfe1b:	cmp	al,VAR_STR		; string parameter?
	jne	gfe1c			; no
	mov	si,cs
	cmp	[pFuncData]._SEG,si	; for a user-defined function?
	je	gfe1c			; no
	push	cx
	push	dx
	GENCALL	holdStr
	pop	dx
	pop	cx
gfe1c:	call	gfeLong
	push	cx
	call	genCvtType		; convert to the parameter type
	pop	cx
	pop	ax			; restore last symbol
	jc	gfe9			; error

	cmp	ah,CLS_SYM		; was last token a symbol?
	jne	gfe9			; no, error
	cmp	al,')'			; yes, closing parenthesis?
	je	gfe3a			; yes, so no parms remain

	cmp	al,','			; comma?
	jne	gfe9			; no, error
	test	cl,cl			; are more parameters allowed?
	jz	gfe9			; no
	jmp	gfe1
;
; genExpr fails without a value, too, so it's an error unless the only token
; was the one that ends the value (eg, the ')' in "MID$(S$,2,)").
;
gfe2x:	shr	dh,1			; more than one token?
	jnz	gfe9			; yes, so the value is invalid
;
; No parameter value was supplied, so if the parameter isn't optional,
; that's an error.  An optional VAR_STR parameter's default must be zero,
; which pushes a null (empty) string.
;
gfe3:	call	loadFuncData
	and	al,0DCh			; VAR_CHAR, VAR_LSKIP, VAR_STR -> VAR_LONG
	cmp	al,VAR_LONG		; TODO: currently supports default values
	jne	gfe9			; for VAR_LONG and VAR_STR parameters only
	mov	al,ah			; AL = default value
	cmp	al,PARM_REQUIRED	; is the parameter optional?
	je	gfe9			; no (gfe9 sets carry)
	cbw
	cwd				; DX:AX = default value
	xchg	cx,ax			; DX:CX
	call	genPushImmLong		; push it
gfe3a:	sub	cx,cx			; zero number of remaining parms
	jmp	gfe1			; continue processing parameters

gfe6:	jcxz	gfe7
	cmp	al,')'
	jne	gfe9			; something is malformed
gfe7:	call	loadFuncData		; AX = function address offset
	xchg	cx,ax
	call	loadFuncData		; AX = function address segment
	xchg	dx,ax
	test	dx,dx
	jz	gfe7a
	push	es
	mov	es,dx
	cmp	es:[BLK_PAD],0		; does it need the overlay?
	pop	es
	je	gfe7b			; no
	call	loadOvl			; (see genDefFn)
	jc	gfeM
gfe7b:	call	codeSeg			; DX = function block's code segment
	jmp	short gfe8
;
; A predefined function outside COMMAND's core isn't there if only the core
; was loaded, unless it's in the overlay (see genUpper).
;
gfe7a:	xchg	dx,cx
	call	chkUpper		; is the function loaded?
	xchg	dx,cx			; (CX = its address)
	jc	gfeM			; no
	mov	dx,cs
gfe8:	GENCALL	dx,cx			; generate call to function DX:CX
	mov	ah,[nFuncType]		; AH = return type
	jmp	short gfe10		; GENCALL should have cleared carry
gfeM:	call	memError		; report "Not enough memory"
gfe9:	stc
gfe10:	LEAVE
	ret

	DEFLBL	loadFuncData,near
	push	ds
	lds	si,[pFuncData]
	lodsw
	mov	[pFuncData]._OFF,si
	pop	ds
	ret
;
; gfeLong changes a VAR_DOUBLE type in AL to VAR_LONG, if fLongs is set.
;
gfeLong:
	cmp	al,VAR_DOUBLE
	jne	gfl9
	cmp	byte ptr [fLongs],0
	je	gfl9
	mov	al,VAR_LONG
gfl9:	ret
ENDPROC	genFuncExpr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genParm
;
; Generate code for a parameter expression (see genExpr), which may begin with
; a file number's '#' (eg, INPUT$(1,#1)).
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Same as genExpr
;
; Modifies:
;	Any
;
; Called by:
;	genFuncExpr
;
DEFPROC	genParm
	call	peekNextSymbol
	jbe	gpm1			; not a symbol
	cmp	al,'#'			; a file number's '#'?
	jne	gpm1			; no
	call	getNextSymbol		; yes, so skip it
gpm1:	jmp	genExpr
ENDPROC	genParm

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genFuncParm
;
; Generate code for accessing parameter N (of CL parameters).
;
; For example, if CL is 3 and the parameter # is 2, calculate the
; parameter offset ((count - parm #) * 4 + 6) and generate the code:
;
;	push	[bp+(offset+2)]
;	push	[bp+(offset+0)]
;
; Inputs:
;	CL = parm count
;	DX:SI -> parm data
;	ES:DI -> code block
;
; Outputs:
;	If carry clear, AH = parm type (from parm data)
;
; Modifies:
;	AX, DI
;
; Called by:
;	genExpr
;
DEFPROC	genFuncParm
	call	getVar			; AL = parm type, AH = parm #
	sub	cl,ah
	jc	gfp9			; parm # inconsistency
	mov	ah,al
	push	ax
	mov	ch,0
	add	cx,cx
	add	cx,cx
	add	cx,8			; adjust CX for high word first
	call	genPushBPOffset
	dec	cx
	dec	cx			; then back down to the low word
	call	genPushBPOffset
	pop	ax
	clc
gfp9:	ret
ENDPROC	genFuncParm

CODE	ENDS

	end
