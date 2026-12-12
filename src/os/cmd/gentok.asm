;
; BASIC-DOS Code Generator Token Helpers
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The line and token helpers that genCode (see gencmd.asm) and all the other
; gen*.asm files share (eg, getNextLine, getNextToken, and validateOp).
;
	DOSFUNC equ 1
	GENDEFS equ 1
	include	cmd.inc
	include	gen.inc

CODE    SEGMENT

	EXTNEAR	<addLabel,printLine,genCallCS,genPushImmLong,genEvCheck>
	EXTWORD	<KEYWORD_TOKENS,KEYOP_TOKENS>
	EXTBYTE	<OPDEFS,RELOPS>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getNextLine
;
; Advances to the next line (in the program's text blocks, or the line in
; INPUTBUF), adding its label (if any) with addLabel, and for a BAT file,
; generating code to print the line when ECHO is on (unless it starts with
; '@'); then the line is copied to LINEBUF and tokenized into TOKENBUF.
;
; Inputs:
;	DS = heap segment
;
; Outputs:
;	If carry clear, DS:BX -> TOKLET array (TOKLET_END set to end)
;
; Modifies:
;	Any
;
; Called by:
;	genDefFn, genMore, genRegion
;
DEFPROC	getNextLine
	mov	bx,ds:[PSP_HEAP]	; DS:BX -> heap
	mov	cx,[bx].LINE_LEN
	lds	si,[bx].LINE_PTR
	ASSUME	DS:NOTHING

	mov	dx,ds
	mov	ax,ss
	cmp	ax,dx			; is LINE_PTR in the heap?
	jne	gnl0			; no
	test	cx,cx			; yes, we must be using INPUTBUF
	stc				; have we already processed it?
	jnz	gnl4x			; yes
	mov	cl,[si].INP_CNT		; CX = length
	lea	si,[si].INP_DATA	; DS:SI -> line
	jmp	short gnl4

gnl0:	add	si,cx			; advance to the next line
gnl1:	cmp	si,ds:[BLK_FREE]	; still working the same TBLK?
	jb	gnl2			; yes
	mov	dx,ds:[BLK_NEXT]	; no, advance to next TBLK in chain
	cmp	dx,1			; is there another segment?
	jb	gnl4x			; no
	mov	ds,dx
	mov	si,size TBLK		; DS:SI -> next line
gnl2:	inc	ss:[bx].LINE_NUM
	lodsw
	mov	ss:[bx].LINE_LBL,ax
	test	ax,ax			; is there a label #?
	jz	gnl3			; no
	call	addLabel		; yes, add it to the LBLREF table
gnl3:	lodsb				; AL = length byte
	mov	ah,0
	xchg	cx,ax			; CX = length of line
	jcxz	gnl1
;
; As a preliminary matter, if we're processing a BAT file, then generate
; code to print the line, unless it starts with a '@' (after any whitespace,
; since our BAT files indent every line), in which case, skip over the '@'.
;
gnl4:
	IFDEF	MAXDEBUG
	DPRINTF	<"%.*ls\r\n">,cx,si,ds
	ENDIF
	push	si
	push	cx
gnl4a:	lodsb
	cmp	al,'@'			; a '@' (after any whitespace)?
	je	gnl4b			; yes
	cmp	al,CHR_SPACE		; whitespace?
	ja	gnl4c			; no
	loop	gnl4a
gnl4c:	pop	cx			; no '@', so the line is unchanged
	pop	si
	jmp	short gnl5
gnl4b:	pop	ax			; discard the original CX and SI
	pop	ax
	dec	cx			; CX = length after the '@'
	jz	gnl1
	jmp	short gnl6
gnl4x:	jmp	short gnl9
;
; Once a program traps events (ie, has an event block, which only event.asm
; sets, so it's loaded), each line also begins with a call to evCheck.
;
gnl5:	cmp	ss:[bx].EVT_SEG,0	; does the program trap events?
	je	gnl5a			; no
	call	genEvCheck		; yes (see event.asm)
;
; One of the annoying things about the ECHO state is that, since we can't
; be sure what the state of ECHO will be at runtime, we must inject printLine
; before every line.  The lines of a DEF function block are the exception,
; since they run in the middle of an expression (eg, PRINT ADD(1,2)), even
; after the BAT file ends (see genDefFn), when ECHO may have changed.
;
gnl5a:	mov	al,ss:[bx].GEN_FLAGS
	and	al,GEN_ECHO OR GEN_DEF
	cmp	al,GEN_ECHO		; echo, but not in a function block?
	jne	gnl6			; no
	push	cx
	lea	cx,[si-1]
	GENPUSH	ds,cx			; DS:CX -> string (at the length byte)
	GENCALL	printLine
	pop	cx
;
; Ready to process the line of code at DS:SI with length CX.
;
gnl6:	mov	ss:[bx].LINE_PTR._OFF,si
	mov	ss:[bx].LINE_PTR._SEG,ds
	mov	ss:[bx].LINE_LEN,cx

	push	es
	push	di			; save code gen pointer
	push	ss
	pop	es			; ES = heap
;
; Copy the line (at DS:SI with length CX) to LINEBUF, so that we can use a
; single segment (DS) to address both LINEBUF and TOKENBUF once ES has been
; restored to the code gen segment.
;
	push	cx
	push	es
	lea	di,[bx].LINEBUF		; ES:DI -> LINEBUF
	push	di
	rep	movsb
	xchg	ax,cx			; AL = 0
	stosb				; null-terminate for good measure
	pop	si
	pop	ds
	pop	cx			; DS:SI -> LINEBUF (with length CX)

	lea	di,[bx].TOKENBUF	; ES:DI -> TOKENBUF
	DOSUTIL	TOKEN2
	mov	bx,di
	add	bx,TOK_DATA		; DS:BX -> TOKLET array
	pop	di
	pop	es			; restore code gen pointer
	jc	gnl9

	add	ax,ax
	add	ax,ax
	add	ax,bx
	mov	si,ds:[PSP_HEAP]
	mov	[si].TOKLET_END,ax
gnl9:	ret
ENDPROC	getNextLine

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getLineNum
;
; Returns the line # that errors in the current line report (see compError):
; the line's label #, if any, otherwise its position in the file (or zero for
; a command typed at the prompt).
;
; Inputs:
;	None
;
; Outputs:
;	CX = line #
;
; Modifies:
;	CX, SI
;
; Called by:
;	compError, pushCtl
;
DEFPROC	getLineNum
	mov	si,ss:[PSP_HEAP]
	mov	cx,ss:[si].LINE_LBL	; CX = the line's label #, if any
	jcxz	gln1
	ret
gln1:	mov	cx,ss:[si].LINE_NUM	; otherwise, its position in the file
	ret
ENDPROC	getLineNum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getNextSymbol
;
; Call getNextToken with AL = CLS_SYM, updating BX and preserving CX, DX, SI.
;
; Inputs:
;	DS:BX -> TOKLETs
;
; Outputs:
;	Same as getNextToken
;
; Modifies:
;	AX, BX
;
; Called by:
;	dblFnCall, genArrayRef, genCommands, genCommon, genDefFn, genDefInt,
;	genDim, genErase, genFor, genFuncExpr, genLet, genNext, genOn, genParm,
;	genSetPrompt, genSwap, genSymbol, peekNextSymbol
;
DEFPROC	getNextSymbol
	push	cx
	push	si
	mov	al,CLS_SYM
	call	getNextToken
	pop	si
	pop	cx
	ret
ENDPROC	getNextSymbol

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getNextToken
;
; Return the next token if it matches the criteria in AL (ignores whitespace).
; A keyword (or keyword operator) matches only criteria that include CLS_SYM
; (eg, CLS_KEYWORD or CLS_ANY), so asking for CLS_VAR alone (a variable name)
; leaves a keyword where it is (eg, the ELSE in "NEXT ELSE", or the WINDOW in
; "DIM WINDOW(9)", which is then a syntax error, as in MSBASIC).
;
; Inputs:
;	AL = CLS bits
;	DS:BX -> TOKLETs
;
; Outputs:
;	If the next token matches:
;	  AH = CLS of token
;	  AL = 1st character of token (upper-cased)
;	  CX = length of token
;	  SI = offset of token (or offset of TOKDEF if CLS_KEYWORD)
;	  BX = offset of next TOKLET
;	  ZF and CF clear
;	If NO next token matches:
;	  ZF set if no more tokens (AX is zero)
;	  CF set if no matching token (AH is CLS)
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	genArrayVar, genBlock, genChain, genCommands, genCommon, genDefFn,
;	genDefInt, genDim, genEcho, genErase, genExpr, genFor, genGoto, genLet,
;	genLineGfx, genLset, genMidSet, genMouse, genNext, genOn, genOpen,
;	genOption, genPrintf, genPutGfx, genReadVars, genTimer, genVarRef,
;	getKeyword, getNextSymbol, peekNextToken
;
DEFPROC	getNextToken
	push	dx
	push	di
gnt0:	mov	di,ds:[PSP_HEAP]
	cmp	bx,[di].TOKLET_END
	jb	gnt0a
	sub	ax,ax
	jmp	gnt9			; no more tokens (ZF set, CF clear)

gnt0a:	mov	ah,[bx].TOKLET_CLS
	test	ah,al
	jnz	gnt1
	cmp	ah,CLS_WHITE		; whitespace token?
gnt0b:	stc
	jne	gnt0c			; no (CF set)
	add	bx,size TOKLET		; yes, so ignore it
	jmp	gnt0
gnt0c:	jmp	gnt9

gnt1:	cmp	al,CLS_KEYWORD		; looking for keyword?
	jne	gnt1a			; no
	cmp	ah,CLS_VAR		; yes, undecorated CLS_VAR?
	jne	gnt0b			; no, can't be a keyword then

gnt1a:	mov	si,[bx].TOKLET_OFF
	mov	cl,[bx].TOKLET_LEN
	mov	ch,0
	add	bx,size TOKLET
	mov	dl,al			; DL = requested CLS
	mov	al,[si]			; AL = 1st character of token
	cmp	al,'a'			; ensure 1st character is upper-case
	jb	gnt2
	sub	al,20h
;
; Any CLS_VAR with additional bits specifying the variable type (eg,
; CLS_VAR_LONG, CLS_VAR_STR) is done, once we remove the type suffix from
; its length (the type is part of a variable's identity, not its name).
; Any vanilla CLS_VAR, however, must be further identified.  We now check for
; keyword operators (like NOT) and all other keywords.  Failing that, we
; assume it's a variable, so we look up the variable's implicit type and
; update the CLS bits accordingly.
;
gnt2:	cmp	ah,CLS_VAR
	je	gnt2v
	test	ah,CLS_VAR		; decorated CLS_VAR (eg, CLS_VAR_LONG)?
	jz	gnt7			; no
	dec	cx			; yes, so drop the type suffix
	jmp	short gnt8
gnt2v:

	push	ax
	push	dx
	cmp	cx,3			; KEYOPs are 2 or 3 characters
	ja	gnt2a			; so skip them if it's longer
	mov	dx,offset KEYOP_TOKENS	; see if token is a KEYOP
	DOSUTIL	TOKID			; CS:DX -> TOKTBL
	jc	gnt2a
	mov	ah,CLS_SYM		; AL = TOKDEF_ID, SI -> TOKDEF
	jnc	gnt2b
;
; The names of DOS commands (eg, DIR) are keywords only where a keyword was
; requested (eg, at the start of a command); anywhere else (eg, in an
; expression), they're variable names, as in MSBASIC (eg, PRINT DIR+1).
;
gnt2a:	push	si			; save the token offset
	mov	dx,offset KEYWORD_TOKENS; see if token is a KEYWORD
	DOSUTIL	TOKID			; CS:DX -> TOKTBL
	jc	gnt2d			; not a keyword
	cmp	al,KEYWORD_BASIC	; BASIC keyword?
	jae	gnt2e			; yes
	push	bp
	mov	bp,sp
	cmp	byte ptr [bp+4],CLS_KEYWORD; DOS command, but was CLS_KEYWORD
	pop	bp			; (in the saved DL) requested?
	jne	gnt2d			; no, so it's a variable name
gnt2e:	pop	dx			; discard the token offset
	mov	ah,CLS_KEYWORD		; AL = TOKDEF_ID, SI -> TOKDEF
gnt2b:	pop	dx			; DL = requested CLS
	test	dl,CLS_SYM		; can it be a keyword (or KEYOP)?
	pop	dx
	jnz	gnt8			; yes
	sub	bx,size TOKLET		; no, so leave the token (CF set)
	stc
	jmp	short gnt9
gnt2d:	pop	si			; restore the token offset
gnt2c:	pop	dx			; neither KEYOP nor KEYWORD
	pop	ax
	cmp	dl,CLS_KEYWORD		; and did we request a KEYWORD?
	stc
	je	gnt9			; yes, return error

	push	bx
	push	ax
	lea	bx,[di].DEFVARS
	sub	al,'A'			; convert 1st letter to DEFVARS index
	xlat				; look up the default VAR type
	test	al,al			; has a default been set?
	jnz	gnt4			; yes
	mov	al,VAR_LONG		; no, default to VAR_LONG
	cmp	word ptr ss:[PSP_FPUTBL]._SEG,0
	je	gnt4			; if there's no FPU driver
	mov	al,VAR_DOUBLE		; otherwise, VAR_DOUBLE
gnt4:	mov	ah,al
	or	ah,CLS_VAR
	pop	bx			; we're really popping AX
	mov	al,bl			; and restoring AL
	pop	bx
	jmp	short gnt8
;
; If we're about to return a CLS_SYM that happens to be a colon, then return
; ZF set (but not carry) to end the caller's token scan.
;
gnt7:	cmp	ah,CLS_SYM
	jne	gnt8

	cmp	al,':'
	je	gnt9

gnt8:	or	ah,0			; return both ZF and CF clear
gnt9:	pop	di
	pop	dx
	ret
ENDPROC	getNextToken

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; peekNextSymbol
;
; Peek and return the next symbol, if any.
;
; Inputs and outputs are the same as getNextSymbol, but we also save the
; offset of the next TOKLET, in case the caller wants to consume the token.
;
; Inputs:
;	DS:BX -> TOKLETs
;
; Outputs:
;	Same as getNextSymbol, except that BX is unchanged, and TOKLET_NEXT
;	is the offset of the next TOKLET
;
; Modifies:
;	AX
;
; Called by:
;	genArgs, genArrayRef, genChain, genClear, genDefSeg, genField,
;	genFileNum, genFuncExpr, genGet, genInput, genLineGfx, genOptArg,
;	genPaint, genParm, genPrint, genPrintf, genPut, genPutGfx, genReadVars,
;	genVW, genWrite
;
DEFPROC	peekNextSymbol
	push	bx
	call	getNextSymbol
	jmp	short peekReturn
ENDPROC	peekNextSymbol

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; peekNextToken
;
; Peek and return the next token, if it matches the criteria in AL.
;
; Inputs and outputs are the same as getNextToken, but we also save the
; offset of the next TOKLET, in case the caller wants to consume the token.
;
; Inputs:
;	AL = CLS bits
;	DS:BX -> TOKLETs
;
; Outputs:
;	Same as getNextToken, except that BX is unchanged, and TOKLET_NEXT
;	is the offset of the next TOKLET
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	genChain, genClose, genCommands, genDef, genInput, genKey, genLine,
;	genOn, genOnEvent, genOpen, genPoint, genPrint, genRestore, genResume,
;	genView, genVW, genWidth, isProgram, peekNextSymbol (via peekReturn),
;	validateOp
;
DEFPROC	peekNextToken
	push	bx
	call	getNextToken
	DEFLBL	peekReturn,near
	push	bx
	mov	bx,ds:[PSP_HEAP]
	pop	ds:[bx].TOKLET_NEXT	; save BX in TOKLET_NEXT in case the
	pop	bx			; caller wants to advance after peeking
	ret
ENDPROC	peekNextToken

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; validateOp
;
; This must also check for operators that are multi-character.  It must remap
; "<>" and "><" to 'U', "<=" and "=<" to 'L', and ">=" and "=>" to 'G'.
;
; See RELOPS for the complete list of multi-character operators we remap.
;
; Inputs:
;	AL = operator
;
; Outputs:
;	If carry clear:
;		AL = operator
;		AH = precedence
;		CX = # args
;		DX = operator index
;
; Modifies:
;	AH, CX, DX
;
; Called by:
;	genExpr
;
DEFPROC	validateOp
	push	si
	xchg	dx,ax			; DL = operator to validate
	mov	al,CLS_SYM
	call	peekNextToken
	jbe	vo2

	mov	dh,al			; DX = potential 2-character operator
	mov	si,offset RELOPS
vo1:	lods	word ptr cs:[si]
	test	al,al
	jz	vo2
	cmp	ax,dx			; match?
	lods	byte ptr cs:[si]
	jne	vo1
	mov	bx,ds:[PSP_HEAP]
	mov	bx,[bx].TOKLET_NEXT	; load TOKLET saved by peekNextToken
	xchg	dx,ax			; DL = (new) operator to validate

vo2:	mov	ah,dl			; AH = operator to validate
	mov	si,offset OPDEFS
vo3:	lods	byte ptr cs:[si]
	test	al,al
	stc
	jz	vo9			; not valid
	cmp	al,ah			; match?
	je	vo7			; yes
	add	si,size OPDEF - 1
	jmp	vo3

vo7:	lods	byte ptr cs:[si]	; AL = precedence, AH = operator
	sub	cx,cx			; default to 0 args
	cmp	al,2			; precedence <= 2?
	jbe	vo8			; yes
	inc	cx			; no, so op requires at least 1 arg
	test	al,1			; odd precedence?
	jnz	vo8			; yes, just 1 arg
	inc	cx			; no, op requires 2 args
vo8:	xchg	dx,ax
	lods	byte ptr cs:[si]	; AL = operator index
	cbw
	xchg	dx,ax			; DX = operator index, AX = op/prec
vo9:	xchg	al,ah			; AL = operator, AH = precedence
	pop	si
	ret
ENDPROC	validateOp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkColon
;
; A colon (outside quotes) ends a DOS command, so that other commands can
; follow it (eg, "DIR *.COM:PRINT 1"), unless it separates two digits (eg,
; "TIME 12:30"), or it follows a word of letters and digits that starts after
; whitespace (eg, the drive in "DIR A:" or the device in "COPY CON: TEST.TXT",
; "DIR > NUL:", or "PIPE:name"), or that follows the switch character (eg,
; the value of a switch, as in "FORMAT A: /F:720" or "LINK4 X.EXE/ALIGN:16"),
; or that is the command itself and only one letter (eg, "A:").  A word that
; follows a redirection symbol keeps its colon only if whitespace, the end of
; the line, or the switch character follows it (eg, the device in "DIR>PRN:"),
; so "DIR >X:PRINT 1" still ends at the colon.
;
; Inputs:
;	DS:BX -> colon
;	DX -> start of command
;
; Outputs:
;	Carry set if the colon is part of the command, clear if it ends it
;
; Modifies:
;	AX
;
; Called by:
;	cmdPipe, genDOS, parseCmd
;
DEFPROC	chkColon
	mov	al,[bx-1]
	sub	al,'0'
	cmp	al,10			; does a digit precede the colon?
	jae	cc1			; no
	mov	al,[bx+1]
	sub	al,'0'
	cmp	al,10			; and follow it?
	jb	cc9			; yes (carry set)
;
; Look for the start of the letters and digits (if any) preceding the colon.
;
cc1:	push	si
	mov	si,bx			; SI -> colon
cc2:	cmp	si,dx			; at the start of the command?
	je	cc5			; yes
	dec	si
	mov	al,[si]
	or	al,20h			; (lower-case letters; digits stay)
	sub	al,'0'
	cmp	al,10			; a digit?
	jb	cc2			; yes
	sub	al,'a'-'0'
	cmp	al,26			; a letter?
	jb	cc2			; yes
	inc	si
	cmp	si,bx			; any letters or digits?
	je	cc8			; no (carry clear)
	mov	al,[si-1]
	cmp	al,'>'			; a redirection symbol before them?
	jne	cc3			; no
	mov	al,[bx+1]		; yes, so check what follows the colon
cc3:	cmp	al,' '+1		; is whitespace (or the end) there?
	jb	cc8			; yes (carry set)
	mov	si,ds:[PSP_HEAP]
	cmp	al,[si].SWITCH_CHAR	; or the switch character?
	jmp	short cc6
cc5:	inc	si
	cmp	si,bx			; is the command one letter (eg, "A:")?
cc6:	clc
	jne	cc8			; no
	stc
cc8:	pop	si
cc9:	ret
ENDPROC	chkColon

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; splitCmd
;
; Like MS-DOS, if a command is one word consisting of a DOS command followed by
; PATHCHAR (eg, "CD\" or "DIR\EXT"), split it into two words (eg, "CD" and
; "\").  A word that begins with PATHCHAR (eg, "\DOS\EDIT") or with something
; other than a DOS command (eg, "TOOLS\MASM") is left alone.
;
; Inputs:
;	BX -> CMDHEAP
;	DS:DI -> TOKBUF (with at least one token)
;	ES = DS
;
; Outputs:
;	TOKBUF updated
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	callDOS, main
;
DEFPROC	splitCmd
	cmp	[di].TOK_CNT,1		; just one word?
	jne	sp9			; no
	push	si
	push	di
	mov	si,[di].TOK_DATA[0].TOKLET_OFF
	mov	cl,[di].TOK_DATA[0].TOKLET_LEN
	mov	ch,0
	mov	al,[bx].PATH_CHAR
	mov	di,si
	repne	scasb			; look for PATHCHAR
	mov	dx,di
	pop	di
	jne	sp8			; none
	dec	dx			; DX -> PATHCHAR
	mov	cx,dx
	sub	cx,si			; CX = length before PATHCHAR
	jcxz	sp8			; the word begins with PATHCHAR
	push	dx
	mov	dx,offset KEYWORD_TOKENS
	DOSUTIL	TOKID			; AX = keyword ID, if any
	pop	dx
	jc	sp8			; not a keyword
	cmp	ax,KEYWORD_BASIC	; DOS command (eg, CD or DIR)?
	jae	sp8			; no
	inc	[di].TOK_CNT
	mov	[di].TOK_DATA[size TOKLET].TOKLET_OFF,dx
	mov	al,cl
	xchg	al,[di].TOK_DATA[0].TOKLET_LEN
	sub	al,cl
	mov	ah,al			; AH = length from PATHCHAR on
	mov	al,CLS_STR
	mov	word ptr [di].TOK_DATA[size TOKLET].TOKLET_CLS,ax
sp8:	pop	si
sp9:	ret
ENDPROC	splitCmd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; skipToken
;
; Consumes the token that peekNextSymbol (or peekNextToken) just returned.
;
; Inputs:
;	None
;
; Outputs:
;	BX = offset of next TOKLET
;
; Modifies:
;	BX, SI
;
; Called by:
;	genField, genFileNum, genLineGfx, genLineInput, genOpen, genOptArg,
;	genPaint, genPoint, genPrint, genPutGfx, genView, genVW
;
DEFPROC	skipToken
	mov	si,ds:[PSP_HEAP]
	mov	bx,[si].TOKLET_NEXT
	ret
ENDPROC	skipToken

CODE	ENDS

	end
