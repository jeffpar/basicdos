;
; BASIC-DOS Code Generator: Records and Other Uncommon Statements
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Generates code for these statements, which (unlike those in genfile.asm and
; genmisc.asm) aren't part of COMMAND's overlay (see tail.asm), so they need
; more than 64K of memory:
;
;	FIELD				(genField)
;	GET #, PUT #			(genGetFile, genPutFile, via genGet
;					and genPut)
;	GET, PUT			(file or graphics generators)
;	INPUT from the keyboard		(genInputKbd, via genInput)
;	IOCTL #				(genIoctl)
;	KEY n,string			(genKeyDef, via genKey)
;	LSET, RSET			(genLset, genRset)
;	MID$ statement			(genMidSet, via genLet)
;	PRINTF #			(genPrintfFile, via genPrintf)
;	PROMPT$ =			(genSetPrompt, via genLet)
;	SWAP				(genSwap)
;	WIDTH device,width		(genWidthDev, via genWidth)
;
; See filerec.asm and filemisc.asm for the runtime functions (and strvar.asm
; for INPUT's).
;
	include	cmd.inc
	include	gen.inc
	include	arr.inc
	include	8086.inc

CODE	SEGMENT

	EXTNEAR	<addVar,compError,fieldVar,fileIoctl,fileRecord,genArrayRef>
	EXTNEAR	<genCvtType,genEvState,genExpr,genFileNum,genFileOut>
	EXTNEAR	<genGetGfx,genLong,genPrintArgs,genPrintfArgs,genPushVarPtr>
	EXTNEAR	<genPutGfx,genStr,genWriteEnd,getKeyword,getNextSymbol>
	EXTNEAR	<getNextToken,keyDef,lsetStr,midSet,peekNextSymbol>
	EXTNEAR	<setField,setPrompt,skipToken,swapVars,widthDev>
	EXTNEAR	<genCallCS,genPushImm,genPushImmLong,genPushImmByteAL>
	EXTNEAR	<genPushImmByteAH,genInputLine,genReadVars>
	EXTNEAR	<inputDone,inputItem,patchJmp>
	EXTABS	<TOK_AS>

FIELD_MAX	equ	16		; max fields per FIELD statement

	ASSUME	CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genField
;
; Generate code for "FIELD [#]n,width AS var$[,width AS var$]...", which
; reserves a FIELD table in the code (a count byte, followed by a 5-byte entry
; for each field), calls fieldVar to fill in each entry, and then calls
; setField to make it the file's FIELD table.  The fields are counted first
; (by counting the AS keywords), so that the table can be reserved.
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
;	KEYWORD_TOKENS (FIELD)
;
DEFPROC	genField
	push	bx
	sub	cx,cx			; CX = # fields
	mov	si,ds:[PSP_HEAP]
gf1:	cmp	bx,[si].TOKLET_END
	jae	gf2
	cmp	[bx].TOKLET_LEN,2
	jne	gf1a
	push	si
	mov	si,[bx].TOKLET_OFF
	mov	ax,[si]
	pop	si
	and	ax,0DFDFh
	cmp	ax,'SA'			; AS?
	jne	gf1a
	inc	cx
gf1a:	add	bx,size TOKLET
	jmp	gf1
gf2:	pop	bx
	jcxz	gf9
	cmp	cx,FIELD_MAX
	ja	gf9
	mov	ax,5
	mul	cx			; AX = size of the entries
	push	ax
	inc	ax
	xchg	dx,ax			; DX = size of the table
	mov	al,OP_JMP		; JMP over the table
	stosb
	xchg	ax,dx
	stosw
	pop	dx			; DX = size of the entries
	mov	al,cl
	stosb				; store the # fields
	push	es
	lea	ax,[di-1]
	push	ax			; save the pointer to the table
	push	di			; and to the 1st entry
	add	di,dx			; skip over the entries
	call	genFileNum		; push the file number
	jc	gfX
	cmp	al,','
	jne	gfX
gf3:	pop	cx
	pop	ax
	pop	dx			; DX:CX -> next entry
	push	dx
	push	ax
	push	cx
	GENPUSH	dx,cx			; push the pointer to the entry
	call	genExpr			; push the width
	jbe	gfX
	mov	al,VAR_LONG
	call	genCvtType
	jc	gfX
	call	getKeyword
	cmp	al,TOK_AS
	jne	gfX
	call	genStrVar		; push the pointer to the variable
	jc	gfX
	GENCALL	fieldVar
	pop	cx
	add	cx,5			; advance to the next entry
	push	cx
	call	peekNextSymbol
	jbe	gf4
	cmp	al,','			; another field?
	jne	gf4			; no
	call	skipToken
	jmp	gf3
gf4:	pop	cx			; discard the entry pointer
	pop	cx
	pop	dx			; DX:CX -> table
	GENPUSH	dx,cx			; push the pointer to the table
	GENCALL	setField
	clc
	ret
gfX:	add	sp,6
gf9:	stc
	ret
ENDPROC	genField

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genLset
;
; Generate code for "LSET var$ = string" or (via genRset) "RSET var$ =
; string" (see lsetStr).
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
;	KEYWORD_TOKENS (LSET, and RSET via genRset)
;
DEFPROC	genLset
	mov	dx,0			; DX = 0 for LSET
	jmp	short gls1
	DEFLBL	genRset,near
	mov	dx,1			; DX = 1 for RSET
gls1:	push	dx
	call	genStrVar		; push the pointer to the variable
	jc	gls8
	mov	al,CLS_SYM
	call	getNextToken
	jbe	gls8
	cmp	al,'='
	jne	gls8
	call	genExpr			; push the string
	jbe	gls8
	mov	al,VAR_STR
	call	genCvtType
	jc	gls8
	pop	ax
	GENPUSHB al			; push the flag
	GENCALL	lsetStr
	clc
	ret
gls8:	pop	dx
	stc
	ret
ENDPROC	genLset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genMidSet
;
; Generate code for "MID$(var$,start[,length]) = string" (see midSet); genLet
; comes here, via genUpper, after MID$.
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
;	genLet
;
DEFPROC	genMidSet
	mov	al,CLS_SYM
	call	getNextToken
	jbe	gms8
	cmp	al,'('
	jne	gms8
	call	genStrVar		; push the pointer to the variable
	jc	gms9
	mov	al,CLS_SYM
	call	getNextToken
	jbe	gms8
	cmp	al,','
	jne	gms8
	call	genLong			; start
	jc	gms9
	cmp	al,')'			; is the length omitted?
	je	gms2			; yes
	cmp	al,','
	jne	gms8
	call	genLong			; length
	jc	gms9
	cmp	al,')'
	jne	gms8
	jmp	short gms3
gms2:	GENPUSH	0,255			; the default length
gms3:	mov	al,CLS_SYM
	call	getNextToken
	jbe	gms8
	cmp	al,'='
	jne	gms8
	call	genExpr			; push the string
	jbe	gms8
	mov	al,VAR_STR
	call	genCvtType
	jc	gms9
	GENCALL	midSet
	ret
gms8:	stc
gms9:	ret
ENDPROC	genMidSet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genStrVar
;
; Generate code to push a pointer to a string variable (or array element),
; for FIELD, LSET, and RSET.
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
;	genField, genLset, genMidSet
;
DEFPROC	genStrVar
	call	genVarRef		; AH = variable type
	jc	gsv9
	cmp	ah,VAR_STR		; string variable?
	je	gsv9			; yes (and carry is clear)
	mov	al,BERR_TYPE		; "Type mismatch"
	jmp	compError
gsv9:	ret
ENDPROC	genStrVar

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genVarRef
;
; Generate code to push a pointer to a variable (or array element), for
; FIELD, LSET, RSET, and SWAP.
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	If carry clear, AH = type of the variable (VAR_LONG, VAR_STR, etc)
;
; Modifies:
;	Any
;
; Called by:
;	genStrVar, genSwap
;
DEFPROC	genVarRef
	mov	al,CLS_VAR
	call	getNextToken
	jbe	gvr8
	and	ah,VAR_TYPE		; convert CLS_VAR_* to VAR_*
	mov	al,ARRAY_PTR
	call	genArrayRef		; array element?
	jc	gvr9			; error
	jnz	gvr7			; yes (AH = element type)
	call	addVar			; DX:SI -> var data
	jc	gvr9
	mov	cx,cs
	cmp	dx,cx			; constants (in CS) can't be set
	je	gvr8
	push	ax
	call	genPushVarPtr
	pop	ax
gvr7:	clc
	ret
gvr8:	stc
gvr9:	ret
ENDPROC	genVarRef

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genSwap
;
; Generate code for "SWAP var1,var2", which exchanges the values of two
; variables (or array elements) of the same type (see swapVars).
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
;	KEYWORD_TOKENS (SWAP)
;
DEFPROC	genSwap
	call	genVarRef		; push pointer to the 1st variable
	jc	gsw9
	push	ax			; AH = its type
	call	getNextSymbol
	jbe	gsw8
	cmp	al,','
	jne	gsw8
	call	genVarRef		; push pointer to the 2nd variable
	pop	dx			; DH = type of the 1st
	jc	gsw9
	cmp	ah,dh			; are the types the same?
	jne	gsw7			; no
	GENPUSHB ah			; push the type
	GENCALL	swapVars
	clc
	ret
gsw8:	pop	ax
gsw7:	stc
gsw9:	ret
ENDPROC	genSwap

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genGetFile
;
; Generate code for "GET #n[,rec]" or (via genPutFile) "PUT #n[,rec]" (see
; fileRecord); genGet and genPut call us when the next token is '#'.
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
;	genGet, genPut (via genPutFile)
;
DEFPROC	genGetFile
	mov	dx,0			; DX = 0 for GET
	jmp	short grc1
	DEFLBL	genPutFile,near
	mov	dx,1			; DX = 1 for PUT
grc1:	push	dx
	call	genFileNum		; push the file number
	jc	grc8
	cmp	al,','			; record number?
	jne	grc2			; no
	call	genExpr			; push the record number
	jbe	grc8
	mov	al,VAR_LONG
	call	genCvtType
	jc	grc8
	jmp	short grc3
grc2:	GENPUSH	-1,-1			; push -1 for the next record
grc3:	pop	dx
	GENPUSH	dx			; push the flag
	GENCALL	fileRecord
	clc
	ret
grc8:	pop	dx
	stc
	ret
ENDPROC	genGetFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genGet
;
; Process "GET".  GET and PUT are both file statements (GET # and PUT #) and
; graphics statements (see gengfx.asm), so these keywords come here, where we
; decide which kind of statement it is and then jump to its generator
; (genGetGfx or genGetFile).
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
;	KEYWORD_TOKENS (GET)
;
DEFPROC	genGet
	call	peekNextSymbol
	jbe	gge0			; not a symbol, so GET #
	cmp	al,'('			; graphics GET?
	jne	gge0			; no
	jmp	genGetGfx
gge0:	jmp	genGetFile
ENDPROC	genGet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genPut
;
; Process "PUT", which is either a file statement (PUT #) or a graphics
; statement (see genGet), by jumping to genPutGfx or genPutFile.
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
;	KEYWORD_TOKENS (PUT)
;
DEFPROC	genPut
	call	peekNextSymbol
	jbe	gpe0			; not a symbol, so PUT #
	cmp	al,'('			; graphics PUT?
	jne	gpe0			; no
	jmp	genPutGfx
gpe0:	jmp	genPutFile
ENDPROC	genPut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genIoctl
;
; Generate code for "IOCTL [#]n,code[,value|string[,value]]", which sends an
; IOCTL request to the device or volume open as file n: a numeric value is
; passed in CX, a string's data is passed in DS:SI (with its length in CX),
; and a second value is passed in DX (see fileIoctl).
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
;	KEYWORD_TOKENS (IOCTL)
;
DEFPROC	genIoctl
	call	genFileNum		; push the file number
	jc	gio9
	cmp	al,','			; a comma must follow
	jne	gio8
	call	genExpr			; push the code
	jbe	gio8
	push	ax
	mov	al,VAR_LONG
	call	genCvtType
	pop	ax
	jc	gio9
	mov	dl,VAR_NONE		; DL = type of the first value (none)
	cmp	al,','			; is there a value?
	jne	gio2			; no
	call	genExpr			; push the value (or string)
	jbe	gio8
	cmp	dl,VAR_STR		; is it a string?
	je	gio1			; yes
	push	ax
	mov	al,VAR_LONG
	call	genCvtType		; no, so it must be a long
	pop	ax
	jc	gio9
	mov	dl,VAR_LONG
gio1:	cmp	al,','			; is there a second value?
	jne	gio2			; no
	push	dx
	call	genExpr			; push the second value
	jbe	gio7
	mov	al,VAR_LONG
	call	genCvtType
	pop	dx
	jc	gio9
	jmp	short gio3
gio7:	pop	dx
	jmp	short gio8
gio2:	push	dx
	GENPUSH	0,0			; push a zero
	pop	dx
	cmp	dl,VAR_NONE		; was there a first value?
	jne	gio3			; yes
	push	dx
	GENPUSH	0,0			; no, so push a zero for it, too
	pop	dx
gio3:	mov	al,dl
	GENPUSHB al			; push the type of the first value
	GENCALL	fileIoctl
	clc
	ret
gio8:	stc
gio9:	ret
ENDPROC	genIoctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genKeyDef
;
; Generate code for "KEY n,string" (see keyDef), or for "KEY(n) ON|OFF|STOP"
; (see genEvState); genKey comes here, via genUpper, when KEY isn't followed
; by ON or OFF.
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
;	genKey (through genUpper), genWidthDev (via gkd8, via gkd9)
;
DEFPROC	genKeyDef
	call	genLong			; the key number
	jc	gkd9
	cmp	al,','
	jne	gkd7
	call	genStr			; the string
	jc	gkd9
	GENCALL	keyDef
	ret
gkd7:	mov	cl,0			; (KEY, not TIMER)
	jmp	genEvState		; (see event.asm)
gkd8:	stc
gkd9:	ret
ENDPROC	genKeyDef

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genWidthDev
;
; Generate code for "WIDTH device,width" (see widthDev); genWidth comes here,
; via genUpper, when WIDTH is followed by a string.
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
;	genWidth
;
DEFPROC	genWidthDev
	call	genStr			; the device name
	jc	gkd9
	cmp	al,','
	jne	gkd8
	call	genLong			; the width
	jc	gkd9
	GENCALL	widthDev
	ret
ENDPROC	genWidthDev

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genPrintfFile
;
; Generate code for "PRINTF #n,USING ..." (genPrintf calls us when PRINTF is
; followed by '#'), which prints the values like PRINTF, with the file as
; STDOUT.  Since only genPrintf calls us, genPrintfArgs (which, like
; genPrintf, is outside COMMAND's core) must be loaded.
;
; Inputs:
;	DS:BX -> TOKLETs (at the '#')
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genPrintf
;
DEFPROC	genPrintfFile
	call	genFileOut		; DX:CX -> redirection word
	jc	gpff9
	push	dx
	push	cx
	call	genPrintfArgs		; generate the rest of PRINTF
	jmp	genWriteEnd
gpff9:	ret
ENDPROC	genPrintfFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genInputKbd
;
; Generate code for INPUT from the keyboard: the same code that genInput
; generates, except that the item function is inputItem, and then:
;
;	call	inputDone
;	jnc	$+7
;	jmp	(the beginning of the statement)
;
; so if the line doesn't match the variables, the statement starts over.
;
; Inputs:
;	DL = 0
;	DH = 1 to stay on the line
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
;	genInput
;
DEFPROC	genInputKbd
	push	es
	push	di			; save the statement's address
	call	genInputLine
	jc	gik8
	mov	cx,offset inputItem
	call	genReadVars		; read the variables
	jc	gik8
	GENCALL	inputDone		; (genReadVars made sure there's room)
	mov	ax,OP_JNC_5
	stosw				; skip the JMP if the line was OK
	mov	si,di
	pop	ax
	pop	dx			; DX:AX -> statement
	call	patchJmp
	add	di,5			; (carry clear)
	ret
gik8:	pop	ax
	pop	dx			; (carry still set)
	ret
ENDPROC	genInputKbd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genSetPrompt
;
; Generate code for "PROMPT$ = string" (after genLet has consumed PROMPT$).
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
;	genLet
;
DEFPROC	genSetPrompt
	call	getNextSymbol
	jbe	gsp9
	cmp	al,'='
	jne	gsp9
	call	genExpr
	jc	gsp9
	mov	al,VAR_STR
	call	genCvtType
	jc	gsp9
	GENCALL	setPrompt
	ret
gsp9:	stc
	ret
ENDPROC	genSetPrompt

CODE	ENDS

	end
