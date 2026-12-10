;
; BASIC-DOS Code Generator: Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Generates code for these commands:
;
;	CLEAR				(genClear: reset variables)
;	DATA				(genData: data for READ)
;	DEF				(genDefFn: user-defined functions,
;					via genDef in gensys.asm)
;	DIM				(genDim: dimension arrays)
;	ERASE				(genErase: erase arrays)
;	OPTION BASE			(genOption: set the lower bound of
;					subsequently dimensioned arrays)
;
; and for array element references (genArrayRef), which genExpr and genLet
; use (gengfx.asm has genArrayVar, for the arrays that GET and PUT use), and
; for the variables of READ (see genRead in genmisc.asm), INPUT, and LINE
; INPUT (see genReadVars).  See arr.asm for the array functions that the
; generated code calls, and sys.asm for the READ and RESTORE functions.
;
; See gencmd.asm for an overview of all the gen*.asm files.  Like gencmd.asm,
; these functions are called while generating code, with DS:BX -> TOKLETs and
; ES:DI -> code block.
;
; NOTE: Unlike genExpr, these functions must NOT use ENTER, because they
; call functions (eg, genPushVarPtr) that access genCode's local variables.
;
	DOSFUNC equ 1
	GENDEFS equ 1
	include	cmd.inc
	include	arr.inc
	include	gen.inc
	include	8086.inc

CODE    SEGMENT

	EXTNEAR	<addVar,findVar,genExpr,genCvtType,genCallCS,genPushImm>
	EXTNEAR	<genPushVarPtr,getNextToken,getNextSymbol,peekNextSymbol>
	EXTNEAR	<setVar,removeVar,allocTempVars,updateTempVars,freeTempVars>
	EXTNEAR	<allocFunc,freeFunc,ensureRoom,shrinkBlock,getNextLine>
	EXTNEAR	<genCommands,genPushBPOffset,genPopBPOffset,setVarDouble>
	EXTNEAR	<genLong,clearVars>
	EXTNEAR	<dimArray,getElemPtr,getElemVal,eraseArray,setOptBase>
	EXTNEAR	<genPushSlot,genPushLong>
	EXTNEAR	<readData,strToLong,strVal,setStr,setVarLong>
	EXTNEAR	<genPushImmByteAH>
	EXTABS	<TOK_BASE>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genDefFn
;
; Generate code for "DEF fn(parms)=expr".
;
; We rely on genExpr to generate the code for "expr", which requires us to
; create a temp var block containing all the variables in "parms", so when
; genExpr calls findVar (via addVar), it searches the temp var block first.
;
; Note that we do NOT require the function name to begin with "FN" like
; MSBASIC does.
;
; DEF can redefine a function that already exists, hence the call to removeVar,
; which marks the existing var data as DEAD but keeps the function's code,
; since code generated earlier may still call it.  addVar doesn't reuse DEAD
; space, so each redefinition uses more memory, until the vars are freed.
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
;	genDef
;
DEFPROC	genDefFn
	LOCVAR	segVars,word
	LOCVAR	fnParms,byte
	LOCVAR	fnType,byte
	LOCVAR	fnBlock,byte
	LOCVAR	fnNameLen,word
	LOCVAR	fnNameOff,word
	LOCVAR	fnParmOff,word
;
; Unlike other "gen" functions, if this function generates anything, it
; goes into a new code block, not the current code block, so we save and
; restore ES:DI before the ENTER and after LEAVE (since we depend on LEAVE
; to "CLEANUP" any data left on the stack in the event of an error).
;
	mov	es:[BLK_FREE],di
	push	es
	push	di
	ENTER

	mov	si,ds:[PSP_HEAP]
	test	[si].GEN_FLAGS,GEN_DEF
	jnz	gd1x			; nested DEF fn not allowed
	or	[si].GEN_FLAGS,GEN_DEF

	mov	al,CLS_VAR
	call	getNextToken
	jbe	gd1x
	and	ah,VAR_TYPE		; convert CLS_VAR_* to VAR_*
;
; We're going to save the VAR_FUNC var info on the stack until we have a
; complete description for addVar; we already have the return type (AH), but
; we also need the parameter count and the generated code for the expression.
;
	sub	dx,dx
	mov	[segVars],dx
	mov	[fnType],ah
	mov	[fnBlock],1
	mov	[fnParms],dl
	mov	[fnNameLen],cx
;
; Copy the function name onto the stack, because if this is a function block,
; the buffer containing the name will be overwritten before we can call addVar.
;
	inc	cx
	and	cl,NOT 1		; increase length to next EVEN value
	sub	sp,cx
	mov	di,sp			; ES:DI is available for reuse
	mov	[fnNameOff],di
	push	ss			; since we saved them on entry above
	pop	es
	rep	movsb
;
; The parameter list is next, and it's optional.
;
	call	getNextSymbol
	jbe	gd3			; assume it's a block
	dec	[fnBlock]		; switch assumption to non-block
	cmp	al,'='
	je	gd3			; no parameters
	cmp	al,'('
	jne	gd1x			; command appears to be invalid
;
; Allocate a temp var block and then work through all the parameters.
;
	call	allocTempVars		; returns original var block in DX
	mov	[segVars],dx

	sub	dx,dx			; DX = parm offset
	mov	[fnParmOff],sp		; top of parm info on stack
gd1:	mov	al,CLS_VAR
	call	getNextToken
	jz	gd1x			; ran out of parameters
	jb	gd2
	mov	dl,ah
	and	dl,VAR_TYPE		; DL = parm type
	mov	ah,VAR_PARM
	inc	dh
	jz	gd1x			; too many parameters
	push	dx
	call	addVar
	pop	ax
	push	ax
	jc	gd1x			; unable to add the parameter
;
; AX contains the parm info that was in DX prior to calling addVar
; (AL = parm type, AH = parm offset).  Store AX in the var data (DX:SI).
;
	inc	[fnParms]
	call	setVar
	xchg	dx,ax			; restore DX (done with the var data)
	call	getNextSymbol
	jbe	gd1x
	cmp	al,','
	je	gd1
	cmp	al,')'
	je	gd2
gd1x:	jmp	short gd3x

gd2:	inc	[fnBlock]		; revert to block assumption
	call	getNextSymbol
	jbe	gd2a			; no symbols, assumption is good
	dec	[fnBlock]		; more symbols, so revert to non-block
	cmp	al,'='			; expression to follow?
	jne	gd3x			; no
;
; Time to add the original var block(s) back to the chain, so that genExpr
; has access to both the parameter variables we just added and all globals.
;
gd2a:	mov	dx,[segVars]
	call	updateTempVars
;
; Similar to what we did with allocTempVars (if there was a parameter list),
; we call allocFunc to create a fresh code buffer for genExpr.
;
gd3:	call	allocFunc
	jc	gd3x
	mov	ax,CODE_ROOM
	call	ensureRoom		; make sure there's room for a line
	jc	gd3x

	push	di
	IFDEF	MAXDEBUG
	mov	al,OP_INT03
	stosb
	ENDIF
	mov	al,OP_PUSH_BP
	stosb
	mov	ax,OP_MOV_BP_SP
	stosw
;
; At this point, if we're defining a "function expression", then all we
; do is call genFnReturn.  Otherwise, if we're defining a "function block",
; then we must call genCommands and getNextLine in a loop until a RETURN
; (which also calls genFnReturn) ends the block.
;
	mov	si,ds:[PSP_HEAP]
	mov	al,[fnParms]		; set DEF_PARMS in case
	mov	[si].DEF_PARMS,al	; genExpr encounters any VAR_PARMs
	mov	al,[fnType]		; and DEF_TYPE for genFnReturn
	mov	[si].DEF_TYPE,al

	cmp	[fnBlock],0		; function expression?
	jne	gd3a			; no
	call	genFnReturn		; yes
	jnc	gd3c
gd3x:	jmp	gd8

gd3a:	push	si
	mov	ax,CODE_ROOM
	call	ensureRoom		; make sure there's room for a line
	jc	gd3b
	call	getNextLine		; function block
	jc	gd3b			; ran out of lines before RETURN
	call	genCommands		; generate some code
gd3b:	pop	si
	jc	gd3x
	test	[si].GEN_FLAGS,GEN_DEF	; did a RETURN clear GEN_DEF?
	jnz	gd3a			; not yet
gd3c:	call	shrinkBlock
;
; ES contains the generated code, so we're ready to add the VAR_FUNC now.
; But first, call freeTempVars and restore var block to its original state,
; if we allocated a temp block for parameters.
;
	cmp	[segVars],0
	je	gd3d
	call	freeTempVars
gd3d:	mov	cx,[fnNameLen]
	mov	si,[fnNameOff]		; DS:SI -> function name on stack
	mov	ah,VAR_FUNC
	call	removeVar		; remove any existing function var
	jc	gd7			; error (predefined)
	mov	ah,VAR_FUNC
	mov	al,[fnParms]
	call	addVar			; add new function var
	jc	gd7			; error (eg, out of memory)
;
; DX:SI -> VAR_FUNC var data.  Set the function return type and # parameters,
; followed by each of the parameters types and offsets.
;
	mov	di,[fnParmOff]		; DI = top of parm info on stack
	mov	ax,word ptr [fnType]
gd4:	call	setVar
	dec	[fnParms]
	jl	gd5
	dec	di
	dec	di
	mov	ax,[di]			; AH = parm offset
	mov	ah,PARM_REQUIRED	; which we replace with parm flags
	jmp	gd4

gd5:	pop	di			; ES:DI -> generated code
	mov	ax,di
	call	setVar
	mov	ax,es
	call	setVar			; function address updated
	clc
	jmp	short gd9

gd7:	call	freeFunc		; on error, free the code block in ES
;
; Error paths converge here.  Even if parameter info is still pushed on the
; stack, the LEAVE macro automatically cleans up the stack.
;
gd8:	stc
gd9:	pushf
	mov	si,ds:[PSP_HEAP]	; the DEF is no longer in progress
	and	[si].GEN_FLAGS,NOT GEN_DEF
	popf
	LEAVE	CLEANUP
	pop	di
	pop	es
	RETURN
ENDPROC	genDefFn
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genFnReturn
;
; Generate code for a DEF's expression, or for "RETURN value" in a DEF block
; (see genReturn), that returns the value, converted to the function's type.
;
; A RETURN after an IF on its line (ie, in the IF's THEN or ELSE commands)
; returns early, and the block goes on; any other RETURN ends the block, by
; clearing GEN_DEF (see genDefFn).
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> function block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genDefFn, genReturn
;
DEFPROC	genFnReturn
	call	genExpr
	jc	gfr9
	mov	si,ds:[PSP_HEAP]
	mov	al,[si].DEF_TYPE
	call	genCvtType		; convert to the function's type
	jc	gfr9
;
; genExpr generates code that leaves the result on the stack, so to return
; it, we must generate code that pops that result into the return variable on
; the stack (which genFuncExpr allocated prior to the call).
;
; Since doubles are always passed by reference, the return variable of a
; VAR_DOUBLE function is a pointer to a slot in the caller's code block, so
; we generate code that copies the result to the slot (with setVarDouble).
;
	mov	cl,[si].DEF_PARMS
	mov	ch,0
	add	cx,cx
	add	cx,cx
	add	cx,6			; CX = offset of the return variable
	cmp	[si].DEF_TYPE,VAR_DOUBLE
	jne	gfr1
	mov	ax,OP_POP_DX_AX		; DX:AX -> result
	stosw
	inc	cx
	inc	cx
	call	genPushBPOffset		; push the return variable (a pointer
	dec	cx			; to the caller's slot)
	dec	cx
	call	genPushBPOffset
	mov	ax,OP_PUSH_DX OR (OP_PUSH_AX SHL 8)
	stosw				; push the pointer to the result
	push	cx
	GENCALL	setVarDouble
	pop	cx
	inc	cx
	inc	cx
	jmp	short gfr2
gfr1:	call	genPopBPOffset
	inc	cx
	inc	cx
	call	genPopBPOffset
gfr2:	mov	ax,OP_POP_BP OR (OP_RETF_N SHL 8)
	stosw
	sub	cx,8
	xchg	ax,cx
	stosw
;
; IF isn't a variable name, so any 2-letter CLS_VAR TOKLET before BX that
; reads IF (in either case) is an IF keyword.
;
	mov	dx,ds:[PSP_HEAP]
	mov	si,dx
	add	si,TOKENBUF + TOK_DATA	; SI -> the line's TOKLETs
gfr3:	cmp	si,bx			; any TOKLETs left before BX?
	jae	gfr5			; no, so the block ends
	lodsw
	xchg	cx,ax			; CX = TOKLET_CLS and TOKLET_LEN
	lodsw				; AX = TOKLET_OFF
	cmp	cx,(2 SHL 8) OR CLS_VAR	; a 2-letter identifier?
	jne	gfr3			; no
	push	si
	xchg	si,ax
	lodsw
	pop	si
	and	ax,0DFDFh		; upper-case both letters
	cmp	ax,'FI'			; IF (little-endian)?
	jne	gfr3			; no
	ret				; yes (carry clear), so it goes on
gfr5:	mov	si,dx
	and	[si].GEN_FLAGS,NOT GEN_DEF	; (and clears carry)
gfr9:	ret
ENDPROC	genFnReturn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genArrayRef
;
; If the variable is followed by a parenthesis and isn't a function, it's
; an array reference, so we generate code to push the array variable, the
; subscripts (converted to longs), and the element type and # of subscripts,
; followed by a call to the appropriate array function.
;
; Inputs:
;	AL = ARRAY_VAL, ARRAY_PTR, or ARRAY_DIM
;	AH = element type (VAR_LONG, VAR_DOUBLE, or VAR_STR)
;	CX = length of name
;	DS:SI -> name
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Carry set if error; otherwise:
;	ZF set if not an array reference (AH, CX, and SI are preserved)
;	ZF clear if code was generated (AH = element type)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	genDim, genExpr, genLet, genReadVars, genVarRef
;
DEFPROC	genArrayRef
	push	si
	push	cx
	push	ax			; AL = mode, AH = element type
	cmp	al,ARRAY_DIM		; DIM?
	je	gar2			; yes, so it must be an array
	call	peekNextSymbol		; next symbol a parenthesis?
	jbe	gar1			; no
	cmp	al,'('
	jne	gar1			; no
	mov	ah,VAR_FUNC		; (see findVar)
	call	findVar			; is the variable a function?
	jc	gar2			; it doesn't exist, so it's not
	cmp	ah,VAR_FUNC
	jne	gar2			; no
gar1:	pop	ax
	pop	cx
	pop	si
	cmp	al,al			; ZF set (not an array), CF clear
	ret

gar2:	pop	ax
	pop	cx
	pop	si
	push	ax
	mov	al,1
	call	findArray		; DX:SI -> array variable
	jc	gar8
	call	genPushVarPtr
	call	getNextSymbol		; consume the parenthesis
	jbe	gar8
	cmp	al,'('
	jne	gar8
	sub	cx,cx			; CX = # of subscripts
gar3:	push	cx
	call	genExpr			; DL = subscript type
	pop	cx
	jbe	gar8			; no subscript
	push	ax			; AX = last token
	push	cx
	mov	al,VAR_LONG
	call	genCvtType		; convert subscript to a long
	pop	cx
	pop	ax
	jc	gar8
	inc	cx
	cmp	ah,CLS_SYM		; was the last token a symbol?
	jne	gar8			; no
	cmp	al,','			; another subscript?
	je	gar3			; yes
	cmp	al,')'			; end of subscripts?
	jne	gar8			; no
	pop	ax
	push	ax
	mov	dl,cl
	mov	dh,ah			; DX = element type and # subscripts
	GENPUSH	dx
	pop	ax
	push	ax
	mov	cx,offset dimArray
	cmp	al,ARRAY_DIM
	je	gar4
	mov	cx,offset getElemPtr
	cmp	al,ARRAY_PTR
	je	gar4
	cmp	ah,VAR_DOUBLE		; doubles are passed by reference
	je	gar4
	mov	cx,offset getElemVal
gar4:	GENCALL	cx
	pop	ax			; AH = element type
	or	al,1			; ZF clear, CF clear
	ret
gar8:	pop	ax
	stc
	ret
ENDPROC	genArrayRef

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findArray
;
; Array variables are named with the array's name followed by a character
; indicating the element type ('%' for VAR_LONG, '#' for VAR_DOUBLE, and '$'
; for VAR_STR), so that (for example) A, A(), and A$() are all different.
;
; Inputs:
;	AL = 0 to find the array variable, 1 to add it (if it doesn't exist)
;	AH = element type
;	CX = length of name
;	DS:SI -> name
;
; Outputs:
;	If carry clear, DX:SI -> array variable
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	genArrayRef, genArrayVar, genErase
;
DEFPROC	findArray
	push	di
	push	es
	sub	sp,32
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> name buffer on stack
	cmp	cx,30
	jbe	fa1
	mov	cx,30
fa1:	push	di
	rep	movsb			; copy the name
	xchg	dx,ax			; DL = mode, DH = element type
	mov	al,'%'
	cmp	dh,VAR_LONG
	je	fa2
	mov	al,'$'
	cmp	dh,VAR_STR
	je	fa2
	mov	al,'#'
fa2:	stosb				; followed by the type character
	pop	si			; DS:SI -> name buffer (DS = SS)
	mov	cx,di
	sub	cx,si			; CX = length of array variable name
	mov	ah,VAR_ARRAY
	test	dl,dl
	jz	fa3
	call	addVar
	jmp	short fa4
fa3:	call	findVar
fa4:	jc	fa8
	add	sp,32
	pop	es
	pop	di
	ret
fa8:	add	sp,32
	pop	es
	pop	di
	stc
	ret
ENDPROC	findArray

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genClear
;
; Generate code for "CLEAR [[n][,[m][,k]]]" (see clearVars in arr.asm); the
; values (eg, MSBASIC's memory and stack sizes) are evaluated but ignored.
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
;	KEYWORD_TOKENS (CLEAR)
;
DEFPROC	genClear
gcl1:	call	peekNextSymbol
	jz	gcl8			; no more tokens
	jc	gcl2			; not a symbol, so it's an expression
	cmp	al,','
	jne	gcl8			; (eg, a colon)
	mov	si,ds:[PSP_HEAP]
	mov	bx,[si].TOKLET_NEXT	; consume the comma
	jmp	gcl1
gcl2:	call	genLong
	jc	gcl9
	push	ax
	mov	ax,OP_POP_DX_AX
	stosw				; discard the value
	pop	ax
	cmp	al,','			; did a comma follow the expression?
	je	gcl1			; yes
gcl8:	GENCALL	clearVars
	clc
gcl9:	ret
ENDPROC	genClear

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genDim
;
; Generate code for "DIM array(bounds)[,array(bounds)]...".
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
;	KEYWORD_TOKENS (DIM)
;
DEFPROC	genDim
gdm1:	mov	al,CLS_VAR
	call	getNextToken
	jbe	gdm8
	and	ah,VAR_TYPE		; AH = element type
	mov	al,ARRAY_DIM
	call	genArrayRef
	jc	gdm9
	call	getNextSymbol		; another array?
	jbe	gdm9			; no
	cmp	al,','
	je	gdm1
gdm8:	stc
gdm9:	ret
ENDPROC	genDim

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genErase
;
; Generate code for "ERASE array[,array]...".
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
;	KEYWORD_TOKENS (ERASE)
;
DEFPROC	genErase
ger1:	mov	al,CLS_VAR
	call	getNextToken
	jbe	ger7
	and	ah,VAR_TYPE		; AH = element type
	mov	al,0
	call	findArray		; DX:SI -> array variable
	jc	ger8
	call	genPushVarPtr
	GENCALL	eraseArray
	call	getNextSymbol		; another array?
	jbe	ger8			; no
	cmp	al,','
	je	ger1
ger7:	stc				; not a comma (or an array), so it's an error
ger8:	ret
ENDPROC	genErase

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genOption
;
; Generate code for "OPTION BASE 0" or "OPTION BASE 1".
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
;	KEYWORD_TOKENS (OPTION)
;
DEFPROC	genOption
	mov	al,CLS_KEYWORD
	call	getNextToken
	jbe	gop8
	cmp	al,TOK_BASE
	jne	gop8
	mov	al,CLS_NUM
	call	getNextToken
	jbe	gop8
	cmp	cx,1			; must be a single digit
	jne	gop8
	mov	ah,[si]
	sub	ah,'0'
	cmp	ah,1			; 0 or 1
	ja	gop8
	mov	al,OP_MOV_AL
	stosw				; "MOV AL,xx" where XX is value in AH
	GENCALL	setOptBase
	ret
gop8:	stc
	ret
ENDPROC	genOption

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genData
;
; Process "DATA [item][,item]...", which generates no code, since readData
; finds DATA items in the program's text at runtime; we just skip the rest of
; the statement (ie, up to a colon, which genCommands consumes).
;
; Inputs:
;	DS:BX -> TOKLETs
;
; Outputs:
;	Carry clear
;
; Modifies:
;	BX, SI
;
; Called by:
;	KEYWORD_TOKENS (DATA)
;
DEFPROC	genData
	mov	si,ds:[PSP_HEAP]
gdt1:	cmp	bx,[si].TOKLET_END	; any tokens left?
	jae	gdt9			; no
	cmp	[bx].TOKLET_CLS,CLS_SYM
	jne	gdt2
	push	si
	mov	si,[bx].TOKLET_OFF
	cmp	byte ptr [si],':'	; end of the statement?
	pop	si
	je	gdt9			; yes
gdt2:	add	bx,size TOKLET
	jmp	gdt1
gdt9:	clc
	ret
ENDPROC	genData

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genReadVars
;
; Generates code that assigns an item to each variable (or array element)
; in a list, much like LET, for READ (see genRead), INPUT, and LINE INPUT
; (see genInput): the item function pushes the item as a string, and for a
; numeric variable, we convert it with strVal (VAL), or with strToLong if
; there's no FPU driver (and therefore no doubles).  INPUT's item function
; (fileItem) also takes the variable's type, since numeric items end at a
; space, but string items don't.
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;	CX = item function (eg, readData)
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genInput, genInputFile, genRead
;
DEFPROC	genReadVars
	push	cx			; save the item function
	jmp	short grd1
grd8:	pop	ax
grd9:	pop	cx
	stc
	ret
grd1:	mov	al,CLS_VAR
	call	getNextToken
	jbe	grd9
	and	ah,VAR_TYPE		; convert CLS_VAR_* to VAR_*
	mov	al,ARRAY_PTR
	call	genArrayRef		; array element?
	jc	grd9			; error
	jnz	grd2			; yes (AH = element type)
	call	addVar			; DX:SI -> var data
	jc	grd9
	mov	cx,cs
	cmp	dx,cx			; constants (in CS) cannot be read
	je	grd9
	push	ax
	call	genPushVarPtr
	pop	ax
grd2:	push	ax			; save the var type (AH)
	cmp	ah,VAR_STR		; string variable?
	jne	grd3			; no
	call	genPushLong		; (room for the item)
	call	grdItem			; push the next item
	mov	cx,offset setStr
	jmp	short grd6

grd3:	cmp	word ptr ss:[PSP_FPUTBL]._SEG,0
	je	grd4			; no FPU driver
	call	genPushSlot		; (room for the value)
	call	genPushLong		; (room for the item)
	call	grdItem
	GENCALL	strVal			; convert the item to a double
	mov	dl,VAR_DOUBLE
	jmp	short grd5
grd4:	call	genPushLong		; (room for the value)
	call	genPushLong		; (room for the item)
	call	grdItem
	GENCALL	strToLong		; convert the item to a long
	mov	dl,VAR_LONG

grd5:	pop	ax
	push	ax
	mov	al,ah			; AL = var type
	call	genCvtType		; convert the value to the var type
	jc	grd8
	pop	ax
	push	ax
	mov	cx,offset setVarDouble
	cmp	ah,VAR_DOUBLE
	je	grd6
	mov	cx,offset setVarLong
grd6:	GENCALL	cx			; set the var
	pop	ax
	call	peekNextSymbol		; another var?
	jbe	grd7			; no
	cmp	al,','
	jne	grd7
	mov	si,ds:[PSP_HEAP]
	mov	bx,[si].TOKLET_NEXT	; consume the comma
	jmp	grd1
grd7:	pop	cx
	clc
	ret
;
; Generate a call to the item function (on the stack, below the var type),
; pushing the var type first for any function but readData.
;
grdItem:
	mov	si,sp
	mov	cx,[si+4]		; CX = item function
	cmp	cx,offset readData
	je	gri1
	mov	ah,[si+3]		; AH = var type
	GENPUSHB ah
	mov	si,sp
	mov	cx,[si+4]
gri1:	GENCALL	cx
	ret
ENDPROC	genReadVars

CODE	ENDS

	end
