;
; BASIC-DOS Code Generator
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This is the core of the code generator: genCode runs the code for a line or
; program, genMore generates it as it runs, genCommands dispatches each command
; to its generator, and compError reports compile-time errors.  The token and
; line helpers that all the gen*.asm files share (eg, getNextToken) are in
; gentok.asm; expressions (genExpr) and the code-emitting helpers (eg,
; GENCALL's genCallCS) are in genemit.asm, except for genPushImm (see
; genPushVarPtr); and the label helpers (addLabel, findLabel) are in
; genflow.asm.
;
; Generates code for these commands:
;
;	DEFDBL/DEFINT/DEFSTR		(genDefDbl, genDefInt, genDefStr)
;	LET				(genLet)
;	All DOS commands		(genDOS, generates call to callDOS)
;
; The other gen*.asm files include:
;
;	gencon.asm			console I/O (CLS, COLOR, ECHO, INPUT,
;					LINE INPUT, PRINT, WRITE)
;	gendef.asm			definitions (DATA, DEF, DIM, ERASE,
;					OPTION BASE) and array element
;					references
;	genmisc.asm			less common statements (DEF SEG,
;					ERROR, ON, POKE, RANDOMIZE, READ,
;					RESTORE, RESUME, SCREEN, SWAP,
;					WIDTH), outside the core
;	genblk.asm			function blocks (DEF ... RETURN,
;					and LOCAL), outside the core
;	genflow.asm			control (END, FOR/NEXT, GOSUB, GOTO,
;					IF/THEN/ELSE, RETURN, WHILE/WEND)
;	genfpu.asm			floating-point support
;	gengfx.asm			graphics (CIRCLE, DRAW, GET, LINE,
;					MOUSE, PAINT, PRESET, PSET, PUT)
;	genprtf.asm			PRINTF (and its runtime function)
;	genexp.asm			expressions (genExpr)
;	gensys.asm			system (BEEP, CHAIN, DEF SEG, KEY,
;					PLAY, SOUND)
;	genfile.asm			file I/O (CLOSE, FIELD, GET #, OPEN,
;					PUT #, etc), outside the core
;	genemit.asm			code-emitting helpers (genCallCS,
;					genPushImmLong, etc)
;	gentok.asm			line and token helpers (getNextToken,
;					peekNextToken, validateOp, etc)
;	genrgn.asm			regions (generating a forward jump's
;					line first; see genMore), outside the
;					core
;
	GFXDEFS equ 1
	include	cmd.inc
	include	gen.inc
	include	8086.inc

CODE    SEGMENT

	EXTNEAR	<allocCode,ensureRoom,keepCode,genRedir,genRedirEnd>
	EXTNEAR	<addVar,chkColon,setVarLong,setVarDouble>
	EXTNEAR	<setStr,compactStrs,genArrayRef,checkCtl,genRegion>
	EXTNEAR	<memError,strPath,setPath,callDOS,rtError,printErr>
	EXTNEAR	<genExpr,genCvtType,genCallCS,genPushImmLong,genFuncExpr>
	EXTNEAR	<chkLocal,chkUpper>
	EXTNEAR	<getNextLine,getNextSymbol,getNextToken,peekNextToken>
	EXTNEAR	<getLineNum,genMidSet,codeSeg,strPrompt,genSetPrompt>
	EXTNEAR	<printCRLF,isProgram,isStrVar,initRegions>
	EXTBYTE	<MID_DATA,TRUE_DATA,FALSE_DATA>
	EXTABS	<TOK_REM,TOK_ELSE>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genCode
;
; Rather than generating all the code for a program before running it, which
; delays the start of a large program, we generate only a "cap" (a call to
; genMore) and run that; genMore then generates the code for each line as the
; program reaches it (see genMore).  If the loaded program's code was kept
; when it last ran, we simply run that code again (see genInit).
;
; Inputs:
;	AL = GEN flags (eg, GEN_BATCH)
;	DS:BX -> heap
;	DS:SI -> INPUTBUF (for single line) or null (for TBLKs)
;
; Outputs:
;	Carry clear if successful
;
; Modifies:
;	Any
;
; Called by:
;	cmdPipe, cmdRun, genMore (via gc5), parseCmd, runLine
;
DEFPROC	genCode
	LOCVAR	pCode,dword		; original start of generated code
	ENTER
	call	genInit			; ES:DI -> code to run
	jbe	gc9			; (carry set only if there was an error)
	ASSUME	ES:NOTHING
	mov	[pCode]._OFF,di
	mov	dx,es
	call	codeSeg
	mov	[pCode]._SEG,dx
;
; The memory model for the generated code is simple: CS is the current
; code block, SS is the heap, DS is the first var block (if any; see addVar),
; and ES is scratch.
;
; Since a BAS file can run another BAS file, we save the caller's ON ERROR
; state (see rtError), and then record the SP that the code will start with
; (which genMore also uses to end the program if it finds an error, and which
; CHAIN uses to replace the program; see doChain).  rtError also needs the
; STDOUT that the code starts with, which is 5 bytes above that SP (as it is
; after a GOSUB; see doGosub).
;
	mov	si,ds:[PSP_HEAP]
	push	[si].ERR_SP
	push	[si].ERR_NUM
	push	[si].ERR_ADDR._OFF
	push	[si].ERR_ADDR._SEG
	sub	ax,ax
	mov	[si].ERR_NUM,ax
	mov	[si].ERR_ADDR._SEG,ax
	push	bp
	push	ds
	push	word ptr ds:[PSP_PFT][STDIN]
	mov	ax,sp
	sub	ax,4			; (the CALL below pushes 4 bytes)
	mov	[si].ERR_SP,ax
	mov	ds,[si].VBLKDEF.BDEF_NEXT
	ASSUME	DS:NOTHING
	call	[pCode]			; execute the code buffer
	clc
gc5:	pop	ax			; (genMore arrives here with carry set)
	pop	ds
	ASSUME	DS:DATA
	push	ds			; ES may hold a code alias of a code
	pop	es			; block, which freeing the code frees
	pop	bp
	mov	si,ds:[PSP_HEAP]
	pop	[si].ERR_ADDR._SEG
	pop	[si].ERR_ADDR._OFF
	pop	[si].ERR_NUM
	pop	[si].ERR_SP
	pushf
	call	keepCode		; free (or keep) the code
	call	compactStrs		; free any leftover temp strings
	popf
	jnc	gc9
	mov	al,BERR_SYNTAX		; "Syntax error" (unless an error was
	call	compError		; already reported)

gc9:	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].ERR_CODE,0	; (preserves carry)
	LEAVE
	ret
ENDPROC	genCode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genInit
;
; Resets the code generator and prepares the code for genCode to run: a new
; code block containing only "mov bp,sp" and a cap (see genMore), or, if the
; loaded program's code was kept when it last ran (see keepCode), that code,
; which is complete.  CHAIN uses this, too, once it has replaced the program
; (see doChain).
;
; Inputs:
;	AL = GEN flags (eg, GEN_BATCH)
;	DS:BX -> heap
;	DS:SI -> INPUTBUF (for single line) or null (for TBLKs)
;
; Outputs:
;	If carry and ZF clear, ES:DI -> code to run; otherwise, ZF is set if
;	there's nothing to run, or carry if there wasn't enough memory (which
;	was reported)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	doChain, genCode
;
DEFPROC	genInit
	test	al,GEN_BATCH
	jz	gi1
	or	al,GEN_ECHO
gi1:	mov	[bx].GEN_FLAGS,al
	sub	cx,cx
	mov	[bx].ERR_CODE,cl
	mov	[bx].LINE_NUM,cx
	mov	[bx].LINE_LBL,cx
	mov	[bx].LBL_DATA[0],cx	; (see addLabel)
	mov	byte ptr [bx].GFX_DATA.GFX_MODE,cl	; see gfxInit
	mov	dx,ds
	test	si,si
	jnz	gi4
	mov	[bx].DATA_STATE.DATA_SEG,cx	; start READ at the first DATA item
;
; As in MSBASIC (see GRPRST), a program starts without a VIEW or WINDOW, with
; DRAW's default scale, angle, and color, and with the screen's center as the
; last point (GF_CENTER); GFX_FLAGS follows GFX_SCALE.
;
	mov	word ptr [bx].GFX_DATA.GFX_SCALE,GF_CENTER SHL 8
	mov	[bx].GFX_DATA.GFX_ANGLE,cx
	mov	byte ptr [bx].GFX_DATA.GFX_COLOR,cl
	mov	dx,[bx].TBLKDEF.BLK_NEXT
	test	dx,dx			; anything to run?
	jz	gi9			; no (TODO: display a message?)
	xchg	cx,[bx].CODE_CACHE
	jcxz	gi2			; the program's code wasn't kept
	or	[bx].GEN_FLAGS,GEN_DONE	; it was, and it's complete
	mov	[bx].LINE_PTR._SEG,dx	; (see keepCode)
	mov	[bx].CBLKDEF.BDEF_NEXT,cx; the code is running again
	mov	es,cx
	mov	di,size CBLK		; ES:DI -> the code (carry and ZF clear)
gi9:	ret
;
; Like MSBASIC (see CLEARC), a program starts with the default types for all
; variables (ie, any DEFINT, DEFDBL, or DEFSTR from before is forgotten).
; However, a BAT file starts with an implied DEFINT A-Z, since batch files
; rarely need floating-point variables.
;
; TODO: Since DEFVARS isn't reset when a program ends, a BAT file's types
; (implied or not) remain in effect at the prompt afterward; revisit whether
; the prompt should start over with the default types.
;
gi2:	push	ds
	pop	es
	lea	di,[bx].DEFVARS
	mov	cl,26
	test	al,GEN_BATCH
	mov	al,ch
	jz	gi3
	mov	al,VAR_LONG		; implied DEFINT A-Z
gi3:	rep	stosb			; (and CX is zero again)
	mov	si,size TBLK
gi4:	mov	[bx].LINE_PTR._OFF,si
	mov	[bx].LINE_PTR._SEG,dx
	mov	[bx].LINE_LEN,cx	; CX = previous length (0)
;
; allocCode sizes the code block for the text: a single line, or the size of
; a program's text block (a program with more than one gets CBLKLEN bytes).
;
	mov	cl,[si].INP_CNT		; CX = length of a single line
	mov	ax,ds
	cmp	ax,dx			; is it a single line?
	je	gi4a			; yes
	mov	es,dx
	mov	cx,es:[BLK_FREE]	; CX = size of the text block
	cmp	es:[BLK_NEXT],0		; is it the only one?
	je	gi4a			; yes
	mov	ch,CBLKLEN SHR 8	; no, so CX >= CBLKLEN
gi4a:	call	allocCode
	jc	gi8
	ASSUME	ES:NOTHING		; ES:DI -> code block
;
; addLabel's maps (and if genRegion is loaded, its table of regions) go at the
; end of the first code block, beyond the LBLREF table (and BLK_SIZE), where
; allocBlock zeroed them.  A single line is generated in order (see genMore),
; so it doesn't need the table.
;
	mov	ax,es:[BLK_SIZE]
	sub	ax,LBL_MAPLEN * 2
	mov	dx,ds
	cmp	dx,[bx].LINE_PTR._SEG	; generating a single line?
	je	gi5			; yes
	mov	dx,offset genRegion
	cmp	dx,ds:[PSP_CODESIZE]	; is genRegion loaded (see genUpper)?
	jae	gi5			; no
	call	initRegions		; yes, so reserve its table
gi5:	mov	es:[BLK_SIZE],ax
	mov	es:[CBLK_REFS],ax
	push	di
	mov	ax,OP_MOV_BP_SP		; make it easy for endProgram
	stosw				; to reset the stack and return
	GENCALL	genMore			; and cap the code
	mov	es:[BLK_FREE],di
	pop	di
	test	di,di			; (carry and ZF clear)
	ret
gi8:	jmp	memError
ENDPROC	genInit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; compError
;
; Reports a compile-time error (eg, "NEXT without FOR"), with the same error
; numbers and messages as runtime errors (see rtError), unless an error was
; already reported (eg, by memError).  Either way, ERR_CODE is set, so genCode
; reports nothing more when the failure ends the program.
;
; The message includes the current line # (see getLineNum), or the line # in
; CX for compErrLine (eg, the line of a FOR without a NEXT; see checkCtl),
; unless the line # is zero (eg, for a command typed at the prompt).
; compErrMsg just displays the message (eg, for syntaxMsg), leaving ERR_CODE
; alone.
;
; Inputs:
;	AL = error number (eg, 1 for "NEXT without FOR"), or DL (compErrMsg)
;	CX = line # (compErrLine and compErrMsg only)
;
; Outputs:
;	Carry set
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	checkCtl (via compErrLine), cmdUsage (via compErrMsg), genCode,
;	genCvtType, genExpr, genNext, genPoint, genResume, genStrVar, genWend
;
DEFPROC	compError
	call	getLineNum		; CX = line #
	DEFLBL	compErrLine,near
	mov	si,ss:[PSP_HEAP]
	mov	dl,al			; DL = error number
	xchg	ss:[si].ERR_CODE,al
	test	al,al			; was an error already reported?
	jnz	ce9			; yes
	DEFLBL	compErrMsg,near
	call	printErr
	call	printCRLF
ce9:	stc
	ret
ENDPROC	compError

GEN_MIN	equ	768			; min stack space for generating code

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genMore
;
; The generated code calls genMore (with a far CALL) from a 5-byte placeholder,
; which is either the cap at the end of the code generated so far (see
; genCode), or a JMP that hasn't been patched yet (eg, a forward GOTO, or the
; JMP that skips a FOR or WHILE loop whose NEXT or WEND hasn't been generated
; yet; see genJmp5).  We generate lines, starting where the code ends, until
; the placeholder has been overwritten (or patched), cap the code again, and
; return to the placeholder.
;
; That's all we do if genRegion (in genrgn.asm, outside the core) isn't
; loaded, or if we're generating a single line (eg, at the prompt).  Otherwise,
; genRegion takes over, generating a forward jump's line (and the lines after
; it) first, as a new region of the program, rather than every line before it.
;
; Either way, an error (eg, a syntax error) isn't found until the program
; reaches it, and then we end the program, returning to genCode with carry
; set.
;
; Since we generate the code on the program's stack, which may be deep in
; GOSUBs by now (GOSUB leaves only GOSUB_MIN bytes; see doGosub), we first
; make sure that GEN_MIN bytes are left, which is more than enough for a
; complex line (eg, nested IFs and function calls take about 330 bytes);
; otherwise, it's an "Out of memory" error.
;
; Inputs:
;	Return address -> byte following the placeholder
;
; Outputs:
;	DS -> first var block (if any; see genCode)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	chkPlace, doChain, genInit, genJmp5 (each generates a call to it),
;	genRegion (also via genMoreErr, via genMoreSeq)
;
DEFPROC	genMore,FAR
	mov	bx,ss:[PSP_HEAP]
	lea	ax,[bx].STACK + GEN_MIN
	cmp	sp,ax			; is there enough stack space?
	jae	gm0			; yes
	mov	al,BERR_NOMEMORY	; "Out of memory"
	jmp	rtError
gm0:	mov	dx,offset genRegion
	cmp	dx,ss:[PSP_CODESIZE]	; is genRegion loaded (see genUpper)?
	jae	genMoreSeq		; no, so generate the lines in order
	jmp	dx			; yes (see genrgn.asm)
	DEFLBL	genMoreSeq,near
	push	bp
	mov	bp,sp
	sub	word ptr [bp+2],5	; return to the placeholder
	push	ss
	pop	ds
	ASSUME	DS:DATA
	mov	bx,ds:[PSP_HEAP]
	mov	ax,[bx].CBLKDEF.BDEF_NEXT
gm1:	mov	es,ax			; find the last code block
	mov	ax,es:[BLK_NEXT]
	test	ax,ax
	jnz	gm1
	mov	di,es:[BLK_FREE]
	sub	di,5			; ES:DI -> cap

gm2:	mov	ax,CODE_ROOM
	call	ensureRoom		; make sure there's room for a line
	jc	gm8
	call	getNextLine
	jc	gm6			; no more lines
	call	genRedir		; any ":>" redirection?
	jc	gm8			; yes, but it's invalid
	push	ax
	push	dx
	push	cx
	call	genCommands		; generate code
	pop	cx
	pop	dx
	pop	ax
	jc	gm8
	test	ax,ax			; was the line redirected?
	jz	gm3			; no
	mov	si,ds:[PSP_HEAP]
	mov	[si].LINE_LEN,ax	; restore the line's length
	call	genRedirEnd		; and end the redirection
	jc	gm8
;
; A line may generate no code at all (eg, REM or DATA), in which case the cap
; is still there, or it may generate another placeholder in the cap's place
; (eg, "GOTO 100"), in which case we keep going, too.  If some other code
; happens to begin with a far CALL to the same offset, we just generate more.
;
gm3:	lds	si,dword ptr [bp+2]	; DS:SI -> placeholder
	cmp	byte ptr [si],OP_CALLF	; still a call to genMore?
	jne	gm4			; no
	cmp	word ptr [si+1],offset genMore
gm4:	push	ss
	pop	ds
	je	gm2			; yes, so generate another line
	GENCALL	genMore			; cap the code again
	mov	bx,ds:[PSP_HEAP]
gm5:	mov	es:[BLK_FREE],di
	mov	ds,[bx].VBLKDEF.BDEF_NEXT
	ASSUME	DS:NOTHING
	pop	bp
	ret

gm6:	push	ss
	pop	ds
	ASSUME	DS:DATA
	call	checkCtl		; any FOR without NEXT (etc)?
	jc	gm8			; yes
	mov	al,OP_RETF		; terminate the code
	stosb
	mov	bx,ds:[PSP_HEAP]
	or	[bx].GEN_FLAGS,GEN_DONE
	jmp	gm5
;
; To end the program, we reset SP the same way that END does (see genEnd),
; discard genCode's return address, and finish up in genCode.
;
	DEFLBL	genMoreErr,near		; (DS = heap; see genRegion)
gm8:	mov	bx,ds:[PSP_HEAP]
	mov	sp,[bx].ERR_SP
	pop	ax
	pop	ax
	stc
	jmp	gc5
ENDPROC	genMore

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genCommands
;
; Generate code for one or more commands.
;
; As in MSBASIC, a command that begins with a variable (or array element)
; followed by '=' is an implicit LET.  This applies only to commands processed
; here (eg, in BAS/BAT files, after THEN or ELSE, or after a colon); a command
; line must still use LET, because parseCmd sends any non-keyword command to
; parseDOS.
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
;	genBlock, genDefFn, genMore, genRegion
;
DEFPROC	genCommands
	mov	ax,CODE_ROOM
	call	ensureRoom		; make sure there's room for a command
	jnc	gcInit
	ret
;
; Of the keywords with no generator, REM and ELSE end the commands, and we
; leave ELSE for the caller (genIf), returning AX = CLS_KEYWORD and its ID.
; Any other (eg, RANDOM, from OPEN, or a function like ABS) is the name of a
; program to run if it's alone, and a syntax error if not, unless isProgram
; finds a program by that name (see gcs3n).
;
gcs7:	cmp	al,TOK_REM		; REM?
	je	gcs8			; yes
	cmp	al,TOK_ELSE		; ELSE?
	je	gcs8			; yes
	jmp	gcs3n			; (CX = 0)
gcs8:	sub	bx,size TOKLET		; (this clears carry, too)
gcr9:	ret
;
; If the next token is a colon that a previous command didn't consume (eg,
; "CLS:PRINT"), skip it; otherwise, it must be a DOS command.
;
gcs0:	cmp	ah,CLS_SYM
	jne	gcs1
	mov	si,[bx].TOKLET_OFF
	cmp	byte ptr [si],':'
	jne	gcs1
	add	bx,size TOKLET
	jmp	genCommands

gcs1:	test	ah,CLS_VAR		; variable (ie, implicit LET)?
	jz	gcs1c			; no
	push	bx
	mov	bx,dx
	mov	al,CLS_VAR
	call	getNextToken
	jbe	gcs1a
	call	getNextSymbol
	jbe	gcs1a
	cmp	al,'='			; assignment?
	je	gcs1L			; yes
	cmp	al,'('			; array element assignment?
	jne	gcs1a			; no
gcs1L:	pop	ax			; discard saved BX
	mov	bx,dx			; rewind to the variable
	mov	cx,offset genLet
	jmp	short gcs3
;
; A string variable alone (eg, "PATH$") prints its value, if isStrVar finds a
; string variable or string function by that name (otherwise, as with any
; other name, it's a DOS command).
;
gcs1a:	pop	bx
	jnz	gcs1c			; not alone (ZF set if alone)
	mov	ax,offset isStrVar
	call	callUpper		; string variable? (CX = genPrintArgs)
	jnc	gcs3			; yes
gcs1c:	jmp	short gcs1b

gcInit:	mov	dx,bx			; DX -> the command's TOKLETs
	mov	al,CLS_KEYWORD
	call	getNextToken
	jb	gcs0
	je	gcr9			; out of tokens
	mov	cx,cs:[si].CTD_FUNC	;
	cmp	al,KEYWORD_BASIC	; BASIC keyword?
	jb	gcs2			; no
	jcxz	gcs7			; no command address
;
; A keyword alone (eg, "VIEW") may be the name of a program to run instead
; (eg, VIEW.EXE), if isProgram finds it in the current directory (for the
; first command of a line typed at the prompt or in a BAT file).  Otherwise,
; if the keyword's command fails (eg, "CIRCLE" or "VIEW FILE.TXT") without
; an error of its own (eg, "NEXT without FOR"), then the keyword may still be
; the name of a program to run (eg, CIRCLE.BAS), so we discard any code the
; generator produced and treat the command as a DOS command instead: always
; if the keyword is alone, and otherwise only if isProgram finds a program
; by that name (as above, but in PATH$, too).  If the generator isn't
; loaded, a keyword that isn't alone is "Not enough memory" (see gcs3).
;
	xchg	dx,cx
	call	chkUpper		; can the generator be loaded?
	xchg	dx,cx			; (CX = its address)
	jc	gcs3n			; no
	call	gcs3p			; is it a program (CX = generator)?
	jnc	gcs1d			; yes
	push	dx			; save the command's TOKLETs
	push	bx			; the TOKLET after the keyword
	push	di			; and the code
	call	cx			; call the generator function
	jc	gcs3c
	call	gcs10			; does the command end properly?
gcs3c:	pop	si
	pop	ax
	pop	dx
	jnc	gcs5			; yes
	mov	di,si			; no, so discard its code
	xchg	bx,ax
	mov	si,ds:[PSP_HEAP]
	cmp	[si].ERR_CODE,0		; did it report an error?
	stc
	jne	gcs5			; yes
	sub	cx,cx			; CX = 0 (the generator was loaded)
;
; CX is zero here unless the keyword's generator isn't loaded (and zero for
; a keyword with no generator; see gcs7).
;
gcs3n:	push	cx
	mov	al,CLS_ANY
	call	peekNextToken		; any tokens after the keyword?
	pop	cx
	jz	gcs1d			; no, so treat the keyword as a command
	test	cx,cx			; was the generator loaded?
	jnz	gcs3			; no, so report "Not enough memory"
	call	gcs3p			; is it a program (CX = 0)?
	jnc	gcs1d			; yes
gcs3q:	ret				; no, so it's a syntax error
gcs3p:	mov	ax,offset isProgram
	DEFLBL	callUpper,near		; (call AX if it's loaded)
	cmp	ax,ss:[PSP_CODESIZE]	; is it loaded (see genUpper)?
	cmc				; (carry set if not)
	jc	gcs3q			; no
	jmp	ax
;
; A failed keyword lookup may leave BX on the first token (eg, a leading
; path character or a quote).  genDOS expects BX past that token, so rewind
; and consume it explicitly, skipping any leading whitespace as usual.
;
gcs1b:	mov	bx,dx
	mov	al,CLS_ANY
	call	getNextToken
gcs1d:	sub	ax,ax			; call genDOS w/o an ID
;
; For non-BASIC keywords, generate callDOS code with a pointer to the
; full command-line and the keyword handler.  callDOS will then perform
; the traditional parse-and-execute logic.
;
gcs2:	cbw				; AX = keyword ID
	mov	dx,cx			; DX = handler address
	mov	cx,offset genDOS

gcs3:	cmp	cx,ds:[PSP_CODESIZE]	; generator loaded (see genUpper)?
	jb	gcs3a			; yes
	call	memError		; no, so report "Not enough memory"
	jmp	short gcs4		; (with carry set)
gcs3a:	call	cx			; call dedicated generator function
gcs4:	jc	gcs5
	call	gcs10			; does the command end properly?
gcs5:	mov	es:[BLK_FREE],di	; (MOV leaves carry alone)
	jc	gcs9
	jmp	genCommands
gcs9:	ret
;
; A command must be followed by a colon or the end of the line (or by a
; keyword with no generator, like ELSE, which ends the commands for the
; caller); anything else (eg, the END in "PRINT 2 END") is a syntax error,
; rather than the start of another command.  Since getNextToken consumes the
; colon that ends a scan, the command may have consumed the colon already.
; This returns carry set for a syntax error (and clear otherwise).
;
gcs10:	cmp	[bx - size TOKLET].TOKLET_CLS,CLS_SYM
	jne	gcs10a
	mov	si,[bx - size TOKLET].TOKLET_OFF
	cmp	byte ptr [si],':'	; did the command end with a colon?
	je	gcs11			; yes (carry clear)
gcs10a:	mov	al,CLS_ANY
	call	peekNextToken		; ZF set if a colon or no more tokens
	je	gcs11			; (and carry clear)
	jb	gcs12
	cmp	ah,CLS_KEYWORD		; keyword?
	jne	gcs12			; no
	cmp	cs:[si].CTD_FUNC,0	; yes, but does it have a generator?
	je	gcs11			; no (eg, ELSE; carry clear)
gcs12:	stc				; syntax error
gcs11:	ret
ENDPROC	genCommands

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genUpper
;
; Jumps to a generator that isn't part of COMMAND's core (ie, one in a module
; linked after INIT.ASM; see CMD.LRF and HEAP.ASM).  When there's too little
; memory for the entire image, the loader loads only the core (see CD_CORESIZE
; in dosapi.inc), and PSP_CODESIZE then ends at the core, so a generator at
; or beyond it isn't there, and we report "Not enough memory" instead, unless
; chkUpper can load it (see tail.asm).
;
; genCommands makes the same check before calling any keyword's generator,
; genFuncExpr makes it before calling a predefined function, and LOAD makes
; it before calling loadTokens (see load.asm), so this is for keywords whose
; generator chooses between a core function and an upper one (eg, genLine;
; see gencon.asm), for cmdDOS, which calls every built-in command's handler
; through here (eg, cmdAuto), for LIST VARS (listVars), and for the double
; generators that genfpu.asm passes along to gendbl.asm.  It uses SS, since
; DS may not be ours while generating code.  To move more functionality out
; of the core, link its modules after INIT.OBJ, and make sure nothing in the
; core calls them except through one of these checks.
;
; Inputs:
;	DX = address of the generator (or command handler)
;	Everything else as the generator expects (eg, DS:BX -> TOKLETs), except
;	AX, which loadTail modifies
;
; Outputs:
;	Whatever the generator returns, or carry set if it isn't loaded
;
; Modifies:
;	Whatever the generator modifies
;
; Called by:
;	cmdDir, cmdDOS, cmdExit, cmdList, cmdLoad, cmdMem, cmdRun,
;	genConstDouble, genDef, genInput, genKey, genLet, genLine, genPrint, genWidth, genWrite
;
DEFPROC	genUpper
	call	chkUpper		; is it loaded (or can it be)?
	jc	gu8			; no
	jmp	dx
gu8:	jmp	memError		; (which sets carry)
ENDPROC	genUpper

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genDOS
;
; Generate code for DOS commands.
;
; Inputs:
;	AL = keyword ID
;	DX = handler offset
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
;	genCommands
;
DEFPROC	genDOS
	push	ax
	GENPUSH	dx			; push handler offset
	pop	dx
	GENPUSH	dx			; push keyword ID
	mov	si,ds:[PSP_HEAP]
	mov	ax,[bx - size TOKLET].TOKLET_OFF
	lea	cx,[si].LINEBUF
	sub	ax,cx			; AX = # bytes preceding command
;
; A colon ends the command, unless it's part of a drive or time (see
; chkColon); quoted colons are inside string tokens, so they never get here.
;
	mov	dx,bx			; DX -> next TOKLET
gd1:	cmp	dx,[si].TOKLET_END	; any tokens left?
	jae	gd2			; no
	push	bx
	mov	bx,dx
	add	dx,size TOKLET
	mov	bx,[bx].TOKLET_OFF	; BX -> token
	cmp	byte ptr [bx],':'	; colon?
	jne	gd1a			; no
	push	ax
	push	dx
	lea	dx,[si].LINEBUF
	add	dx,ax			; DX -> start of command
	call	chkColon
	pop	dx
	pop	ax
	jc	gd1a			; the colon is part of the command
	lea	cx,[si].LINEBUF
	sub	bx,cx
	mov	cx,bx			; CX = end of command (the colon)
	pop	bx
	mov	bx,dx
	sub	bx,size TOKLET		; BX -> colon (for genCommands)
	jmp	short gd3
gd1a:	pop	bx
	jmp	gd1
gd2:	mov	[si].TOKLET_END,bx	; mark the tokens fully processed
	mov	cx,[si].LINE_LEN	; CX = end of command (end of line)
gd3:	sub	cx,ax			; CX = length of command
	push	ax
	GENPUSH	cx			; push length of command line
	mov	cx,[si].LINE_PTR._OFF
	pop	ax
	add	cx,ax
	mov	dx,[si].LINE_PTR._SEG	; DX:CX -> command line
	GENPUSH	dx,cx			; push pointer to command line
	GENCALL	callDOS
	ret
ENDPROC	genDOS

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genDefInt
;
; Process "DEFINT".  In BASIC-DOS, "DEFINT" really means "DEFLONG", but we'll
; continue using the original keyword.
;
; NOTE: Originally, I was concerned about parsing and updating letter ranges
; as we go, because if a syntax error occurs midway, we'll end up with partial
; changes.  Then I tried the same thing in MSBASIC, and I ended up with partial
; changes.  So there you go.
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
;	genDefDbl (via genDefVar), genDefStr (via genDefVar),
;	KEYWORD_TOKENS (DEFINT)
;
DEFPROC	genDefInt
	mov	al,VAR_LONG

	DEFLBL	genDefVar,near
	push	ax			; save the type (AL)
gdi1:	call	getCharToken		; check for char
	jbe	gdi8
	mov	dl,al			; DL = 1st char of range
	mov	dh,al			; DH = last char of range

	call	getNextSymbol		; check for hyphen
	jc	gdi9			; error
	jz	gdi3			; no more tokens
	cmp	al,'-'
	je	gdi2
	sub	bx,size TOKLET		; we'll revisit this token below
	jmp	short gdi3

gdi2:	call	getCharToken		; check for another char
	jbe	gdi8
	mov	dh,al			; DH = new last char of range
	cmp	dh,dl			; is the range in order?
	jb	gdi8			; no, report error
;
; For every letter from DL through DH, set DEFVARS[DL] to the type.
;
gdi3:	pop	ax
	push	ax			; AL = new default for each letter
	push	bx
	mov	cl,dh
	sub	cl,dl
	mov	ch,0
	inc	cx			; CX = # of letters to set
	mov	bx,ds:[PSP_HEAP]
	lea	bx,[bx].DEFVARS
	sub	dl,'A'
	add	bl,dl
	adc	bh,ch			; BX -> 1st letter
gdi3a:	mov	[bx],al
	inc	bx
	loop	gdi3a
	pop	bx

	call	getNextSymbol		; check for comma
	jbe	gdi7			; no more tokens (or a ':' or keyword)
	cmp	al,','
	je	gdi1
	sub	bx,size TOKLET		; leave any other symbol for the caller
gdi7:	clc
	jmp	short gdi9

gdi8:	stc
gdi9:	pop	cx			; discard the type
	ret

	DEFLBL	getCharToken,near
	mov	al,CLS_VAR		; token must be CLS_VAR
	call	getNextToken
	jbe	gct8
	dec	cx
	jnz	gct8			; and it must have a length of 1
	inc	cx
	ret
gct8:	stc
	ret
ENDPROC	genDefInt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genDefDbl
;
; Process "DEFDBL".  In BASIC-DOS, floating-point comes in only one flavor,
; and this is it.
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
;	KEYWORD_TOKENS (DEFDBL)
;
DEFPROC	genDefDbl
	mov	al,VAR_DOUBLE
	jmp	genDefVar
ENDPROC	genDefDbl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genDefStr
;
; Process "DEFSTR".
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
;	KEYWORD_TOKENS (DEFSTR)
;
DEFPROC	genDefStr
	mov	al,VAR_STR
	jmp	genDefVar
ENDPROC	genDefStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genLet
;
; Generate code to "LET" a variable equal some expression.  We'll start with
; 32-bit integer ("long") variables.  We'll also start with the assumption
; that it's OK to alloc the variable at "gen" time, so that the only code we
; have to generate (and execute later) is code that sets the variable, using
; its preallocated location.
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
;	genCommands, KEYWORD_TOKENS (LET)
;
DEFPROC	genLet
	mov	al,CLS_VAR
	call	getNextToken
	jbe	gl9

	and	ah,VAR_TYPE		; convert CLS_VAR_* to VAR_*
	mov	al,1			; ARRAY_PTR
	call	genArrayRef		; array element?
	jc	gl9			; error
	jnz	gl1			; yes (AH = element type)
	call	addVar			; DX:SI -> var data
	jc	gl9

	mov	cx,cs
	cmp	dx,cx			; constants (in CS) cannot be "let"
	je	gl2			; except for PATH$
	cmp	ah,VAR_FUNC		; a user-defined function?
	je	gl3			; yes, so call it
	push	ax			; AH is still var type (from addVar)
	call	genPushVarPtr
	pop	ax
gl1:	push	ax
	call	getNextSymbol
	pop	cx			; CH is now the var type
	jbe	gl9

	cmp	al,'='
	jne	gl9

	call	genExpr
	jc	gl9
;
; Like MSBASIC, assigning a long to a double variable (or vice versa) converts
; the value to the variable's type; all other mismatches are errors.
;
	push	cx
	mov	al,ch
	call	genCvtType		; (or a "Type mismatch" error)
	pop	cx
	jc	gl9
	mov	dx,offset setVarDouble
	cmp	ch,VAR_DOUBLE		; doubles are copied by reference
	je	gl8
	mov	dx,offset setStr
	cmp	ch,VAR_STR		; strings are adopted or copied
	je	gl8
	mov	dx,offset setVarLong
gl8:	mov	cx,dx
	GENCALL	cx
	ret

gl9:	stc
	ret
;
; A user-defined function used as a command (eg, "SHOW(X,Y)", or "SHOW" alone
; for a function without parameters; see isStrVar) is called, and its value
; is discarded.
;
gl3:	call	genFuncExpr
	jc	gl9
	mov	ax,OP_POP_DX_AX
	stosw
	ret
;
; PATH$ is a function, but it can also be assigned (see setPath), and so can
; PROMPT$ (see genSetPrompt), and MID$ can be the target of a MID$ statement
; (see genMidSet).
;
; TRUE and FALSE are constants, but programs written for other BASICs often
; define them (eg, FALSE=0: TRUE=NOT FALSE), so an assignment to either one
; is accepted and generates no code (ie, the expression's code is discarded).
;
gl2:	cmp	si,offset MID_DATA	; a MID$ statement?
	mov	dx,offset genMidSet
	je	gl2u			; yes
	mov	dx,offset genSetPrompt
	cmp	word ptr cs:[si+2],offset strPrompt
	je	gl2u			; PROMPT$
	cmp	word ptr cs:[si+2],offset strPath
	je	gl2p			; PATH$
	cmp	si,offset TRUE_DATA
	je	gl2c
	cmp	si,offset FALSE_DATA
	jne	gl9			; TODO: Generate a better error message
gl2c:	push	di
	call	gl2e
	pop	di			; discard the expression's code
	ret
gl2e:	call	getNextSymbol
	jbe	gl9
	cmp	al,'='
	jne	gl9
	jmp	genExpr
gl2p:	call	gl2e
	jc	gl9
	mov	al,VAR_STR
	call	genCvtType
	jc	gl9
	GENCALL	setPath
	ret
gl2u:	jmp	genUpper
ENDPROC	genLet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genPushVarPtr
;
; Generates code to push the far pointer DX:SI to a variable (pushing DS if
; DX is the first var block; see chkVarSeg), or if DX is zero, a local's
; pointer (SS and BP plus SI; see scanVars and chkLocal).  Its genPushImm entry
; generates code to push the immediate value in DX.
;
; Inputs:
;	DX:SI = value to push
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX, DI
;
; Called by:
;	dblConst (via genPushImm), dblPushSlot (via genPushImm), genArgs (via
;	genPushImm), genArrayRef (also via genPushImm), genArrayVar, genClose
;	(via genPushImm), genDOS (via genPushImm), genDosCall (via genPushImm),
;	genEnd (via genPushImm), genErase, genEvState (via genPushImm),
;	genExpr, genField (via genPushImm), genFileOut (via genPushImm), genFor
;	(also via genPushImm), genGetFile (via genPushImm), genInput (via
;	genPushImm), genInputFile (via genPushImm), genIoctl (via genPushImm),
;	genLet, genLineGfx (via genPushImm), genLprint (via genPushImm),
;	genMidSet (via genPushImm), genNext (via genPushImm), genOnEvent (via
;	genPushImm), genOpen (via genPushImm), genOptArg (via genPushImm),
;	genPaint (via genPushImm), genPutGfx (via genPushImm), genRandomize
;	(via genPushImm), genReadVars, genRedir (via genPushImm), genRedirEnd
;	(via genPushImm), genTimer (via genPushImm), genVarRef, genView (via
;	genPushImm), genVW (via genPushImm)
;
DEFPROC	genPushVarPtr
	call	chkVarSeg
	je	gpv1
	call	genPushImm
	jmp	short gpv2
gpv1:	mov	al,OP_PUSH_DS
	stosb
gpv2:	mov	dx,si
	DEFLBL	genPushImm,near
	mov	al,OP_MOV_AX
	stosb
	xchg	ax,dx
	stosw
	mov	al,OP_PUSH_AX
	stosb
	ret
ENDPROC	genPushVarPtr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genPushVarLong
;
; Generates code to push 4-byte variable data onto stack (eg, a VAR_LONG
; integer or a VAR_STR pointer).
;
; DX:SI points to the variable data, and if DX is the first var block (see
; chkVarSeg), then the generated code can assume DS:SI; otherwise, we must
; generate code to load the segment as well.  If DX is zero, SI is a local's
; offset from BP (see scanVars), so chkLocal generates a pair of PUSHes.
;
; The generated code will then use a pair of LODSW instructions to load the
; variable data into AX:DX and push it on the stack (yes, ordinarily we'd use
; DX:AX, but that's not the natural order a pair of LODSW provides).
;
; Inputs:
;	DX:SI -> var data
;
; Outputs:
;	None
;
; Modifies:
;	DX, SI, DI
;
; Called by:
;	genExpr
;
DEFPROC	genPushVarLong
	push	ax
	call	chkVarSeg
	DEFLBL	gplRet,near		; (see chkLocal)
	je	gpl1
	mov	al,OP_MOV_AX
	stosb
	xchg	ax,dx
	stosw
	mov	ax,OP_MOV_ES_AX
	stosw
gpl1:	mov	al,OP_MOV_SI		; "MOV SI,offset var data"
	stosb
	xchg	ax,si
	stosw
	je	gpl2
	mov	al,OP_SEG_ES
	stosb
gpl2:	mov	ax,OP_LODSW OR (OP_XCHG_DX SHL 8)
	stosw
	je	gpl3
	mov	al,OP_SEG_ES
	stosb
gpl3:	mov	ax,OP_LODSW OR (OP_PUSH_AX SHL 8)
	stosw
	mov	al,OP_PUSH_DX
	stosb
	pop	ax
	ret
ENDPROC	genPushVarLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkVarSeg
;
; Checks whether DX is the first var block, which the generated code can
; access through DS (see genCode).  The first block doesn't exist until the
; first var is added (see addVar), so we check the chain itself.
; While a DEF with parameters (or locals) is being generated, the first block
; is a temp block for them (see allocTempVars), so globals don't match, and
; the generated code loads their segment instead, which is slower but still
; correct (and the parameters and locals themselves are accessed through BP).
; A zero DX is a local's, so chkLocal generates the caller's code instead.
;
; Inputs:
;	DX = segment of var data
;
; Outputs:
;	ZF set if DX is the first var block
;
; Modifies:
;	None
;
; Called by:
;	genPushVarLong, genPushVarPtr
;
DEFPROC	chkVarSeg
	test	dx,dx			; a local (see scanVars)?
	jnz	cvs1			; no
	jmp	chkLocal		; yes (which won't return here)
cvs1:	push	si
	mov	si,ds:[PSP_HEAP]
	cmp	dx,[si].VBLKDEF.BDEF_NEXT
	pop	si
	ret
ENDPROC	chkVarSeg



CODE	ENDS

	end
