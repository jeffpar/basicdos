;
; BASIC-DOS Generators for Function Blocks
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Generates function blocks (genFnBlock, for genDefFn) and their LOCAL,
; RETURN, and GOSUB statements, and the code that reads their locals (see
; chkLocal).  This module is linked after INIT.OBJ, so it's outside
; COMMAND's core (see CMD.LRF), and it's separate from genmisc.asm only
; because genmisc.asm has no symbol space for it.
;
	GENDEFS equ 1
	include	cmd.inc
	include	gen.inc
	include	8086.inc

CODE	SEGMENT

	EXTNEAR	<getNextToken,getNextSymbol,getNextLine,genCommands>
	EXTNEAR	<addVar,findVar,setVar,allocTempVars,updateTempVars>
	EXTNEAR	<freeTempVars,genFnReturn,gplRet,rtError>
	EXTNEAR	<genGoto,ensureRoom,emitJmp>

	ASSUME	CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genLocal
;
; Generate code for "LOCAL var[,var...]" in a DEF block, before any other
; statement.  Each var is added to the DEF's temp var block (see genFnBlock)
; as a VAR_PARM whose data is its type and a
; negative offset from BP (see scanVars), and the generated code makes room for
; it on the stack, filled with zeros: an XOR AX,AX for the first LOCAL, and a
; PUSH AX for every word, and then the frame's LEA SP (see genFnBlock), which
; follows them.  The offsets must fit in a signed byte, so the locals can
; have 128 bytes at most (eg, 32 longs or strings).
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
;	KEYWORD_TOKENS (LOCAL)
;
DEFPROC	genLocal
	mov	si,ds:[PSP_HEAP]
	test	[si].GEN_FLAGS,GEN_FRAME; in a function block?
	jnz	glc0			; yes
	stc
	ret
;
; Any code after the prologue (see genDefFn) must be earlier LOCALs' code,
; followed by the frame's LEA SP, which we generate again after this LOCAL's.
;
glc0:	sub	di,4			; ES:DI -> the frame's LEA SP
	push	di
	mov	cx,di
	mov	di,size FBLK + 3	; ES:DI -> past PUSH BP and MOV BP,SP
	IFDEF	MAXDEBUG
	inc	di			; (and the INT 3 before them)
	ENDIF
	sub	cx,di			; CX = # bytes after the prologue
	jnz	glc1			; there was an earlier LOCAL
	pop	di
	mov	ax,OP_ZERO_AX
	stosw
	sub	dx,dx			; DX = size of the locals so far
	jmp	short glc3
glc1:	cmp	word ptr es:[di],OP_ZERO_AX
	jne	glc1a			; something else came first
	scasw
	dec	cx
	dec	cx
	mov	dx,cx
	add	dx,dx			; DX = size of the locals so far
	mov	al,OP_PUSH_AX
	repe	scasb			; and the rest must be PUSHes
glc1a:	pop	di
	jne	glc9			; something else came first

glc3:	mov	al,CLS_VAR
	call	getNextToken		; DS:SI -> name, CX = length
	jbe	glc9
	and	ah,VAR_TYPE		; AH = var type
	add	dx,4			; a long or string has 4 bytes
	cmp	ah,VAR_DOUBLE
	jne	glc4
	add	dx,4			; and a double has 8
glc4:	cmp	dx,128			; does its offset fit in a signed byte?
	ja	glc9			; no
;
; addVar adds a var to the last var block, so we make the temp var block the
; only one (and the only one that findVar searches after PREDEF_VARS) until
; addVar returns.
;
	push	dx
	push	ax
	push	es
	push	di
	mov	di,ds:[PSP_HEAP]
	mov	es,[di].VBLKDEF.BDEF_NEXT
	sub	di,di
	xchg	di,es:[BLK_NEXT]	; DI = the other var blocks
	push	si
	call	findVar			; a parameter or local of that type
	pop	si			; already (or a predefined var)?
	cmc
	jc	glc4a			; yes
	mov	ah,VAR_PARM
	call	addVar			; DX:SI -> var data
glc4a:	mov	es:[BLK_NEXT],di
	pop	di
	pop	es
	pop	ax			; AH = var type
	jc	glc8
	mov	al,ah
	pop	cx			; CX = size of the locals
	push	cx
	mov	ah,cl
	neg	ah			; AL = type, AH = offset
	call	setVar
	mov	cx,2			; CX = # words for a long or string
	cmp	al,VAR_DOUBLE
	jne	glc5
	add	cx,cx			; or 4 for a double
glc5:	mov	al,OP_PUSH_AX
	rep	stosb
	pop	dx
	call	getNextSymbol		; another local?
	jbe	glc6			; no
	cmp	al,','
	je	glc3
glc9:	stc				; not a comma, so it's an error
glc6:	pushf
	mov	ax,OP_LEA_SP_BP16
	stosw
	sub	ax,ax
	sub	ax,dx			; AX = -(size of the locals)
	stosw
	popf
	ret
glc8:	pop	dx
	stc
	ret
ENDPROC	genLocal

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genFnBlock
;
; Generates a function block's lines (for genDefFn, in its frame), until a
; RETURN ends the block (see blkReturn).
;
; While the block is generated, its name is a function in the DEF's temp var
; block (which hides any older function of that name) whose address is
; callSelf, so the block can call itself; genDefFn frees the temp block and
; then adds the function with its real address.  On an error, we free the
; temp block ourselves, so that function doesn't outlive the block.
;
; The block's code starts with a LEA SP,[BP-size] that makes room for its
; frame: any locals (see genLocal), and then the slots of any doubles that
; the code writes (see genFrameSlot), so that each call of the function (eg,
; a recursive one) has its own; every RETURN restores SP (see blkReturn).
;
; Inputs:
;	BP -> genDefFn's frame
;	ES:DI -> function block (after its prologue)
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genDefFn (via genUpper)
;
DEFPROC	genFnBlock
	DEFFN_VARS			; (genDefFn's; see gen.inc)
	mov	ax,OP_LEA_SP_BP16
	stosw
	sub	ax,ax			; (no frame yet)
	stosw
	mov	si,ds:[PSP_HEAP]
	or	[si].GEN_FLAGS,GEN_FRAME
	test	[si].GEN_FLAGS,GEN_TEMPS; does the DEF have a temp var block?
	jnz	gfb1			; yes
	call	allocTempVars		; no, so allocate one
	jnc	gfb0
	mov	si,ds:[PSP_HEAP]	; and if that fails, restore the var
	mov	[si].VBLKDEF.BDEF_NEXT,dx; blocks that it took away (see
	ret				; allocBlock, which preserves DX)
gfb0:	call	updateTempVars		; with the other var blocks after it
;
; addVar adds a var to the last var block, so we make the temp var block the
; only one (as genLocal does) until addVar returns.
;
gfb1:	push	es
	push	di
	mov	di,ds:[PSP_HEAP]
	mov	es,[di].VBLKDEF.BDEF_NEXT
	sub	di,di
	xchg	di,es:[BLK_NEXT]	; DI = the other var blocks
	mov	cx,[fnNameLen]
	mov	si,[fnNameOff]		; DS:SI -> function name on stack
	mov	ah,VAR_FUNC
	mov	al,[fnParms]
	call	addVar			; DX:SI -> var data
	jc	gfb3
	mov	ax,cs
	cmp	dx,ax			; a predefined function?
	stc
	je	gfb3			; yes (which can't be redefined)
;
; As genDefFn does, set the return type and # parameters, then each of the
; parameter types (with PARM_REQUIRED), and then the address.
;
	mov	bx,[fnParmOff]		; BX = top of parm info on stack
	mov	ax,word ptr [fnType]
	mov	cl,ah			; CL = # parameters
gfb2:	call	setVar
	dec	cl
	jl	gfb2a
	dec	bx
	dec	bx
	mov	ax,[bx]			; AL = parm type
	mov	ah,PARM_REQUIRED
	jmp	gfb2
gfb2a:	mov	ax,offset callSelf
	call	setVar
	sub	ax,ax			; (segment zero: in COMMAND)
	call	setVar
gfb3:	mov	es:[BLK_NEXT],di	; restore the other var blocks
	pop	di
	pop	es
	jc	gfb9

gfb4:	mov	ax,CODE_ROOM
	call	ensureRoom		; make sure there's room for a line
	jc	gfb8
	call	getNextLine
	jc	gfb8			; ran out of lines before RETURN
	call	genCommands		; generate some code
	jc	gfb8
	mov	si,ds:[PSP_HEAP]
	test	[si].GEN_FLAGS,GEN_DEF	; did a RETURN clear GEN_DEF?
	jnz	gfb4			; not yet (carry clear)
	ret
gfb8:	call	freeTempVars
gfb9:	stc
	ret
ENDPROC	genFnBlock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; blkReturn
;
; Generate code for "RETURN value" in a function block (for genReturn), with
; genFnReturn, inserting a MOV SP,BP before its POP BP, which discards the
; block's frame (see genFnBlock).
;
; A RETURN after an IF on its line (ie, in the IF's THEN or ELSE commands)
; returns early, and the block goes on; any other RETURN ends the block, by
; clearing GEN_DEF (see genFnBlock).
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
;	genReturn
;
DEFPROC	blkReturn
	call	genFnReturn		; ES:DI -> past POP BP and RETF n
	jc	brt9
	mov	ax,OP_MOV_SP_BP
	xchg	ax,es:[di-4]		; AX = POP BP and RETF
	mov	dx,es:[di-2]		; DX = RETF's operand
	mov	es:[di-2],ax
	xchg	ax,dx
	stosw
	mov	si,ds:[PSP_HEAP]
;
; IF isn't a variable name, so any 2-letter CLS_VAR TOKLET before BX that
; reads IF (in either case) is an IF keyword.
;
	mov	dx,si
	add	si,TOKENBUF + TOK_DATA	; SI -> the line's TOKLETs
brt2:	cmp	si,bx			; any TOKLETs left before BX?
	jae	brt3			; no, so the block ends
	lodsw
	xchg	cx,ax			; CX = TOKLET_CLS and TOKLET_LEN
	lodsw				; AX = TOKLET_OFF
	cmp	cx,(2 SHL 8) OR CLS_VAR	; a 2-letter identifier?
	jne	brt2			; no
	push	si
	xchg	si,ax
	lodsw
	pop	si
	and	ax,0DFDFh		; upper-case both letters
	cmp	ax,'FI'			; IF (little-endian)?
	jne	brt2			; no
	ret				; yes (carry clear), so it goes on
brt3:	mov	si,dx
	and	[si].GEN_FLAGS,NOT GEN_DEF	; (and clears carry)
brt9:	ret
ENDPROC	blkReturn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; callSelf
;
; A function block's calls to itself call us (see genFnBlock), so that a
; recursive function can't overflow the stack: as doGosub does, we make sure
; there's still enough stack, but only half of GOSUB_MIN, so that recursion
; can go deeper, and then jump to the function, which starts its function
; block (see allocFunc), the block that called us.
;
; Inputs:
;	The function's parameters and return variable (see genFuncExpr)
;
; Outputs:
;	As for the function
;
; Modifies:
;	AX, BX, DX (and as for the function)
;
; Called by:
;	Generated code
;
DEFPROC	callSelf,FAR
	pop	ax			; AX = return offset
	pop	dx			; DX = return segment (function code)
	mov	bx,ss:[PSP_HEAP]
	lea	bx,[bx].STACK + GOSUB_MIN / 2
	cmp	sp,bx			; is there still enough stack space?
	jb	cls9			; no
	push	dx
	push	ax			; push the return address back
	push	dx
	mov	ax,size FBLK
	push	ax
	ret				; and "return" to the function
cls9:	mov	al,BERR_NOMEMORY	; "Out of memory"
	jmp	rtError
ENDPROC	callSelf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkLocal
;
; chkVarSeg jumps here when DX is zero, which means SI is a local's offset
; from BP (see scanVars), so we discard chkVarSeg's return address and
; generate code for its caller instead: localLong for genPushVarLong (which
; pushed AX), or localPtr for genPushVarPtr.
;
; Inputs:
;	SI = local's offset from BP
;	ES:DI -> code block
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX, SI, DI
;
; Called by:
;	chkVarSeg
;
DEFPROC	chkLocal
	pop	ax			; AX = chkVarSeg's return address
	cmp	ax,offset gplRet	; called by genPushVarLong?
	je	localLong		; yes
ENDPROC	chkLocal			; no, so fall into localPtr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; localPtr
;
; Generates code to push a far pointer to a local (for genPushVarPtr).
;
; Inputs:
;	SI = local's offset from BP
;	ES:DI -> code block
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI
;
; Called by:
;	chkLocal
;
DEFPROC	localPtr
	mov	al,OP_PUSH_SS		; "PUSH SS"
	stosb
	mov	ax,OP_LEA_AX_BP8	; "LEA AX,[BP+offset]"
	stosw
	mov	ax,si
	mov	ah,OP_PUSH_AX		; "PUSH AX"
	stosw
	ret
ENDPROC	localPtr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; localLong
;
; Generates code to push a local's 4-byte data (for genPushVarLong, which
; pushed AX): "PUSH [BP+offset+2]" and "PUSH [BP+offset]".
;
; Inputs:
;	SI = local's offset from BP
;	ES:DI -> code block
;	Stack: AX (popped)
;
; Outputs:
;	None
;
; Modifies:
;	DX, SI, DI
;
; Called by:
;	chkLocal
;
DEFPROC	localLong
	lea	dx,[si+2]
	call	llo1
	mov	dx,si
	call	llo1
	pop	ax
	ret
llo1:	mov	ax,OP_PUSH_BP8
	stosw
	xchg	ax,dx
	stosb
	ret
ENDPROC	localLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genSubJmp
;
; Generate the JMP to a GOSUB's line in a function block (for genGosub and
; genOn; elsewhere, genGoto generates it).  A function block's labels are
; its own (see firstBlock), and only its GOTOs use them, so the line is in
; the program's code, outside the block: the JMP goes to a stub in the code
; block of the DEF's line (where genDefFn left it), which the program skips,
; and the stub jumps to the line (see genGoto), so that, as for any other
; GOSUB, the line can be generated before or after the stub.
;
; Inputs:
;	BP -> genDefFn's frame
;	DS:BX -> TOKLETs
;	ES:DI -> code (or function) block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genGosub (via genUpper), genOn
;
DEFPROC	genSubJmp
	mov	si,ds:[PSP_HEAP]
	test	[si].GEN_FLAGS,GEN_FRAME; in a function block?
	jz	gsj8			; no
	push	es
	push	di
	les	di,dword ptr [bp+2]	; ES:DI -> the DEF's code block
	mov	ax,CODE_ROOM
	call	ensureRoom
	jc	gsj1
	mov	ax,(5 SHL 8) OR OP_JMPS	; JMP $+7 (around the stub)
	stosw
	push	di
	call	genGoto			; the stub (always 5 bytes)
	pop	ax
	mov	dx,es			; DX:AX -> stub
	mov	[bp+2],di		; genDefFn restores ES:DI from here
	mov	[bp+4],es
gsj1:	pop	di
	pop	es
	jc	gsj9
	call	emitJmp			; JMP stub
	clc
gsj9:	ret
gsj8:	jmp	genGoto
ENDPROC	genSubJmp

CODE	ENDS

	end
