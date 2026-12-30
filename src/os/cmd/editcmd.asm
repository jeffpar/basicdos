;
; BASIC-DOS Program Line Editing Commands
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; AUTO, DELETE, EDIT, and LLIST, and editPrompt, which the main loop calls
; when AUTO or EDIT has set a line to edit (see EDIT_STATE).  The program's
; text blocks and the other editing functions (eg, LIST) are in edit.asm.
; cmdPipe and runLine, which pipe the output of BASIC statements typed at the
; prompt, are here, too, as are isProgram, which lets a command (at the
; prompt or in a BAT file) that isn't valid BASIC run a program named like
; its keyword (see genCommands), isStrVar, which lets a string variable alone
; (eg, "PATH$") print its value, showUsage, which displays a command's usage
; after a usage error (see cmdUsage), setName, longLine, and loadDisk (see
; cmdLoad), and listVars, for LIST VARS (which cmdList reaches through genUpper).
;
; This module is not part of COMMAND's core (see CMD.LRF and HEAP.ASM): when
; only the core is loaded, cmdDOS refuses these commands with "Not enough
; memory" (see genUpper), so EDIT_STATE stays zero and the main loop never
; calls editPrompt, and parseCmd calls genCode instead of cmdPipe.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	arr.inc
	include	pcjs.inc

CODE    SEGMENT

	EXTNEAR	<chkProgram,getRange,usageError,freeCache,walkLines,delLine>
	EXTNEAR	<findLine,putNum,parseLine,storeLine,printCRLF,listLine>
	EXTNEAR	<chkOut,chkColon,genCode,parseDOS,callDOS,syntaxMsg>
	EXTNEAR	<getVarLen,writeStr,findProgram,tryProgram,peekNextToken>
	EXTNEAR	<findVar,genPrintArgs,getToken,openError>
	EXTNEAR	<genEnd,genLet,genNext,genReturn,genWend>
	EXTNEAR	<firstLine,nextLine,readInput,cmdUsage>
	EXTSTR	<COM_EXT>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

EDIT_LINE	equ	EDIT_STATE+0	; line # to edit at the next prompt
EDIT_INC	equ	EDIT_STATE+2	; AUTO increment (0 if not AUTO)
MAX_LINE	equ	65529		; largest line # (see edit.asm)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdLlist
;
; Process "LLIST [line][-[line]]", which lists lines like LIST, but to the
; printer (PRN), reporting any printer error afterward (see chkOut).  The
; range is parsed before PRN becomes STDOUT, so that errors aren't printed.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (LLIST)
;
DEFPROC	cmdLlist
	mov	al,'-'
	call	getRange		; AX = 1st line #, DX = last line #
	jc	ll9
	mov	cl,ds:[PSP_PFT][STDPRN]
	xchg	cl,ds:[PSP_PFT][STDOUT]	; make PRN STDOUT
	push	cx
	mov	si,offset listLine
	call	walkLines
	pop	cx
	mov	ds:[PSP_PFT][STDOUT],cl	; and restore STDOUT
	mov	bx,STDPRN
	jmp	chkOut
ll9:	ret
ENDPROC	cmdLlist

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdAuto
;
; Process "AUTO [line][,increment]", which prompts for program lines
; beginning with the given line # (default 10), which is advanced by the
; increment (default 10) after each line is entered (see editPrompt).
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (AUTO)
;
DEFPROC	cmdAuto
	call	chkProgram
	jc	au9
	mov	al,','
	call	getRange		; AX = line #, DX = increment
	jc	au9
	jcxz	au1			; no comma, so use the default
	cmp	dx,-1			; was an increment specified?
	jne	au2			; yes
au1:	mov	dx,10
au2:	test	ax,ax			; was a line # specified?
	jnz	au3			; yes
	mov	ax,10
au3:	mov	[bx].EDIT_LINE,ax
	mov	[bx].EDIT_INC,dx
au9:	ret
ENDPROC	cmdAuto

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdDelete
;
; Process "DELETE [line][-[line]]", which deletes the specified range of
; lines (at least one line # must be specified).
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (DELETE)
;
DEFPROC	cmdDelete
	call	chkProgram
	jc	de9
	mov	al,'-'
	call	getRange		; AX = 1st line #, DX = last line #
	jc	de9
	inc	dx			; was a last line # specified?
	jnz	de1			; yes
	test	ax,ax			; was a 1st line # specified?
	jnz	de1			; yes
	jmp	usageError		; no
de1:	dec	dx
	call	freeCache		; (the program must be recompiled)
	mov	si,offset delLine
	jmp	walkLines
de9:	ret
ENDPROC	cmdDelete

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdEdit
;
; Process "EDIT line", which displays the line for editing at the next prompt
; (see editPrompt).
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (EDIT)
;
DEFPROC	cmdEdit
	call	chkProgram
	jc	ed9
	mov	al,'-'
	call	getRange		; AX = line #
	jc	ed9
	xchg	dx,ax			; DX = line #
	call	findLine
	jc	ed8			; not found
	jne	ed8			; not found
	mov	[bx].EDIT_LINE,dx
	mov	word ptr [bx].EDIT_INC,0
	ret
ed8:	PRINTF	<"Undefined line number",13,10>
	stc
ed9:	ret
ENDPROC	cmdEdit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; editPrompt
;
; Called by the main loop instead of prompting for a command when there's a
; line to edit (see cmdAuto and cmdEdit): the input buffer is filled with the
; line # and the line's text (if any), and displayed for editing.  If AUTO is
; active, a numbered line is added to the program and the next line # is set;
; anything else (including a numbered line with no text) ends AUTO.
;
; Inputs:
;	AX = line # to edit
;	BX -> CMDHEAP
;	DS = ES = SS
;
; Outputs:
;	Carry set if the input was processed; otherwise, carry clear (and the
;	input in INPUTBUF should be processed as usual)
;
; Modifies:
;	Any but BX
;
; Called by:
;	main
;
DEFPROC	editPrompt
	xchg	dx,ax			; DX = line #
	call	findLine		; ES:DI -> line, if any
	mov	si,di
	jc	ep1			; not found
	je	ep2			; found (CX = length)
ep1:	sub	cx,cx			; no text
ep2:	push	ds
	push	es
	push	ds
	pop	es
	lea	di,[bx].INPUTBUF.INP_DATA
	xchg	ax,dx
	call	putNum			; store the line # and a space
	pop	ds
	add	si,3			; DS:SI -> line's text
	lea	ax,[bx].INPUTBUF.INP_DATA + 254
	sub	ax,di			; AX = room left (INP_CNT max is 254)
	cmp	cx,ax
	jbe	ep3
	xchg	cx,ax
ep3:	rep	movsb
	pop	ds
	lea	ax,[bx].INPUTBUF.INP_DATA
	sub	di,ax
	xchg	ax,di
	mov	[bx].INPUTBUF.INP_CNT,al
	lea	dx,[bx].INPUTBUF
	mov	[bx].INPUT_BUF,dx
	sub	ax,ax
	mov	[bx].EDIT_LINE,ax	; (so that CTRLC ends any editing)
	xchg	ax,[bx].EDIT_INC	; AX = AUTO increment, if any
	push	ax
	DOSUTIL	EDITLN,2		; display and edit the line
	call	printCRLF
	pop	dx			; DX = AUTO increment
	test	dx,dx			; AUTO?
	jz	ep9			; no (carry clear)
	lea	si,[bx].INPUTBUF.INP_DATA
	mov	cl,[bx].INPUTBUF.INP_CNT
	push	dx
	call	parseLine		; AX = line #, CX = length of text
	pop	dx
	jc	ep8			; not a numbered line, so AUTO is done
	jcxz	ep7			; no text, so AUTO is done
	push	ax
	push	dx
	call	storeLine
	pop	dx
	pop	ax
	jc	ep7
	add	ax,dx			; AX = next line #
	jc	ep7
	cmp	ax,MAX_LINE
	ja	ep7
	mov	[bx].EDIT_LINE,ax
	mov	[bx].EDIT_INC,dx
ep7:	stc
	jmp	short ep9
ep8:	clc
ep9:	push	ss
	pop	es
	ret
ENDPROC	editPrompt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdPipe
;
; Runs a line typed at the prompt that genCode would run (see parseCmd).  If
; a pipe symbol (outside quotes) follows the line's last command-ending colon
; (see chkColon), as in "FOR I=1 TO 9:PRINT I:NEXT | MORE", then parseDOS runs
; the line as a pipeline whose first command is everything before the pipe
; symbol, which it defers until the rest of the pipeline is running (see
; runLine); otherwise, genCode runs the line as usual.  A string variable
; alone followed by '>' (eg, "PATH$ > FILE") is run the same way, so that its
; output is redirected.
;
; TOKENBUF has the line's DOS tokens (where '<' and '>' are symbols, too), so
; we replace all the tokens before the pipe symbol with one token, which we
; mark CLS_KEYWORD for parseDOS.
;
; Inputs:
;	BX -> CMDHEAP
;	SI -> input buffer (see INPUT_BUF)
;	DI -> TOKENBUF
;
; Outputs:
;	Same as genCode (or parseDOS)
;
; Modifies:
;	Any
;
; Called by:
;	parseCmd
;
DEFPROC	cmdPipe
	push	bx
	mov	cl,[si].INP_CNT		; CL = # chars in the line
	mov	ch,0			; CH = quote flag
	lea	bx,[si].INP_DATA
	mov	dx,bx			; DX -> start of the line
	sub	si,si			; SI -> pipe symbol (none yet)
cp1:	mov	al,[bx]
	cmp	al,'"'
	jne	cp2
	not	ch
cp2:	test	ch,ch			; inside quotes?
	jnz	cp4			; yes
	cmp	al,'|'			; pipe symbol?
	jne	cp3			; no
	test	si,si			; the first since the last colon?
	jnz	cp4			; no
	mov	si,bx			; yes
cp3:	cmp	al,':'
	jne	cp4
	call	chkColon		; does the colon end a command?
	jc	cp4			; no
	sub	si,si			; yes, so forget any pipe symbol
cp4:	inc	bx
	dec	cl
	jnz	cp1
	xchg	ax,si			; AX -> pipe symbol, if any
	pop	bx
	test	ax,ax
	jnz	cp4a			; pipe symbol
;
; Without a pipe symbol, a string variable alone (see isStrVar) followed by
; '>' (eg, "PATH$ > FILE" or "PATH$ >> FILE") has its output redirected the
; same way, since the '>' would otherwise be a comparison.
;
	cmp	[di].TOK_CNT,2		; at least two tokens?
	jb	cp9			; no
	mov	si,[di].TOK_DATA[size TOKLET].TOKLET_OFF
	cmp	byte ptr [si],'>'	; output redirection symbol?
	jne	cp9			; no
	push	si
	push	bx
	mov	si,[di].TOK_DATA[0].TOKLET_OFF
	mov	cl,[di].TOK_DATA[0].TOKLET_LEN
	mov	ch,0
	dec	cx			; CX = length without the suffix
	call	isStrVar		; a string variable?
	pop	bx
	pop	ax			; AX -> '>'
	jc	cp9			; no
cp4a:
;
; Find the pipe symbol's TOKLET, and move it (and the rest) after the first
; TOKLET, which becomes everything before the pipe symbol.  The pipe symbol
; must be within TOK_MAX tokens of the line's start; if not, it remains a
; syntax error.
;
	mov	cl,[di].TOK_CNT
	mov	ch,0
	lea	si,[di].TOK_DATA
cp5:	cmp	[si].TOKLET_OFF,ax	; the pipe symbol's TOKLET?
	je	cp6			; yes
	add	si,size TOKLET
	loop	cp5
	jmp	short cp9		; not found
cp6:	push	di
	inc	cx
	mov	[di].TOK_CNT,cl		; CL = # TOKLETs that remain
	dec	cx
	add	cx,cx			; CX = # words to move
	lea	di,[di].TOK_DATA[size TOKLET]
	rep	movsw
	pop	di
	sub	ax,[di].TOK_DATA[0].TOKLET_OFF
	mov	[di].TOK_DATA[0].TOKLET_LEN,al
	mov	[di].TOK_DATA[0].TOKLET_CLS,CLS_KEYWORD
	jmp	parseDOS		; (AH is zero, as parseDOS requires)
cp9:	mov	al,GEN_IMM
	mov	si,[bx].INPUT_BUF
	jmp	genCode
ENDPROC	cmdPipe

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; runLine
;
; Runs the BASIC statements before the pipe symbol of a line that cmdPipe
; gave to parseDOS, which calls us like a deferred internal command (see
; pd9e), once the rest of the pipeline is running and STDOUT is the pipe.
;
; Inputs:
;	BX -> CMDHEAP
;	SI -> statements (ie, the first token; see cmdPipe)
;	CX = length of statements
;
; Outputs:
;	Same as genCode
;
; Modifies:
;	Any
;
; Called by:
;	parseDOS
;
DEFPROC	runLine
	add	cx,si			; CX -> pipe symbol
	mov	si,[bx].INPUT_BUF
	lea	ax,[si].INP_DATA
	sub	cx,ax			; CL = # chars before the pipe symbol
	xchg	cl,[si].INP_CNT		; end the line there (for now)
	push	cx
	push	si
	mov	al,GEN_IMM
	call	genCode
	pop	si
	pop	cx
	mov	[si].INP_CNT,cl		; restore the line's length
	ret
ENDPROC	runLine

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; isProgram
;
; Decides whether a command that begins with a BASIC keyword runs a program
; instead, but only for the first command of a line typed at the prompt or
; in a BAT file (not in a BAS file).  Before the keyword's generator runs
; (CX nonzero), a keyword alone (eg, "VIEW") is a program only if it's in
; the current directory (eg, VIEW.EXE), unless it's a flow-control keyword
; that's often alone (END, NEXT, RETURN, STOP, SYSTEM, or WEND); after a
; command fails (CX zero; eg, "VIEW FILE.TXT"), it's a program if
; findProgram finds it (eg, in PATH$).
; tryProgram and findProgram use LINEBUF, so we copy the line (which TOKLETs
; refer to) back to LINEBUF afterward, as getNextLine did; LINE_LEN may end
; the line at a ":>" (see genRedir), but nothing reads LINEBUF beyond that.
;
; Inputs:
;	CX = keyword's generator (before it runs), or 0 (after a failure)
;	DS:BX -> TOKLET after the keyword
;	DS:DX -> command's first TOKLET
;
; Outputs:
;	Carry clear if the command runs a program, set if not
;
; Modifies:
;	AX, SI
;
; Called by:
;	genCommands
;
DEFPROC	isProgram
	mov	si,ds:[PSP_HEAP]
	test	[si].GEN_FLAGS,GEN_IMM OR GEN_BATCH
	jz	ip8			; neither the prompt nor a BAT file
	lea	ax,[si].TOKENBUF.TOK_DATA
	cmp	dx,ax			; the line's first command?
	jne	ip8			; no
	push	cx
	push	dx
	mov	dx,offset findProgram	; after a failure, search PATH$, too
	jcxz	ip1
	cmp	cx,offset genEnd	; END, STOP, or SYSTEM?
	je	ip7			; yes, so it's not a program
	cmp	cx,offset genNext	; NEXT?
	je	ip7			; yes
	cmp	cx,offset genReturn	; RETURN?
	je	ip7			; yes
	cmp	cx,offset genWend	; WEND?
	je	ip7			; yes
	mov	al,CLS_ANY
	call	peekNextToken		; is the keyword alone?
	jnz	ip7			; no, so its generator decides
	mov	dx,offset tryProgram	; yes: the current directory only
ip1:	push	bx
	push	di
	push	es
	push	ds
	pop	es
	mov	cl,[bx - size TOKLET].TOKLET_LEN
	mov	ch,0			; CX = length of the keyword
	mov	si,[bx - size TOKLET].TOKLET_OFF
	mov	bx,ds:[PSP_HEAP]
	lea	di,[bx].LINEBUF
	push	di
	push	cx
	rep	movsb			; copy the keyword to LINEBUF
	mov	[di],cl			; and null-terminate it
	pop	cx
	pop	si			; DS:SI -> keyword, CX = length
	DOSUTIL	STRUPR
	xchg	ax,dx			; AX = tryProgram or findProgram
	mov	dx,offset COM_EXT
	call	ax			; is there a program by that name?
	pushf
	push	ds
	mov	cx,[bx].LINE_LEN
	lea	di,[bx].LINEBUF
	lds	si,[bx].LINE_PTR	; DS:SI -> line (after any '@')
	rep	movsb			; copy the line back to LINEBUF
	pop	ds
	mov	[di],cl			; and null-terminate it
	popf
	pop	es
	pop	di
	pop	bx
	jmp	short ip9
ip7:	stc
ip9:	pop	dx
	pop	cx
	ret
ip8:	stc
	ret
ENDPROC	isProgram

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; isStrVar
;
; Decides whether a variable name alone as a command (eg, "PATH$") prints its
; value instead: only if the name ends with '$' and is an existing string
; variable or a function with no parameters that returns a string (eg, PATH$
; or DATE$, but not LEFT$), so that a misspelled name (eg, "PTAH$") remains a
; DOS command, which reports "Unable to find PTAH$".  Any other name alone
; calls a user-defined function with no parameters (see genLet).
;
; Inputs:
;	DS:SI -> variable name, CX = length (without its suffix)
;	DS:DX -> command's first TOKLET
;
; Outputs:
;	Carry clear if the name prints its value or calls a function, with
;	BX = DX and CX = genPrintArgs or genLet; carry set if not
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	cmdPipe, genCommands
;
DEFPROC	isStrVar
	push	dx
	mov	bx,cx
	cmp	byte ptr [si+bx],'$'	; is the suffix '$'?
	jne	isv5			; no
	mov	ah,VAR_STR
	call	findVar			; DX:SI -> variable data
	jc	isv9			; no such variable
	cmp	ah,VAR_STR		; a string variable?
	je	isv8			; yes (carry clear)
	cmp	ah,VAR_FUNC		; a function (eg, not TRUE)?
	jne	isv7			; no
;
; A function's data begins with its return type and parameter count, so
; this compare checks both (eg, PATH$ returns a string, with no parameters).
;
	push	ds
	mov	ds,dx
	cmp	word ptr [si],VAR_STR	; a string and no parameters?
	pop	ds
	jne	isv7			; no
isv8:	mov	cx,offset genPrintArgs
	jmp	short isv9

isv5:	mov	ah,VAR_FUNC		; (see findVar)
	call	findVar			; DX:SI -> function data
	jc	isv9			; no such function
	cmp	ah,VAR_FUNC		; a function?
	jne	isv7			; no
	mov	ax,cs
	cmp	dx,ax			; a predefined function (eg, RND)?
	je	isv7			; yes
	push	ds
	mov	ds,dx
	cmp	byte ptr [si+1],0	; no parameters?
	pop	ds
	jne	isv7			; no
	mov	cx,offset genLet	; yes (carry clear)
	jmp	short isv9
isv7:	stc
isv9:	pop	dx
	mov	bx,dx			; rewind to the variable
	ret
ENDPROC	isStrVar

SU_NAMELEN	equ	12		; longest name we give HELP
SU_BUFLEN	equ	6 + SU_NAMELEN	; room for "HELP ", the name, and a pad
					; byte (to keep the stack word-aligned)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pipeUsage
;
; Displays the usage of a pipeline's deferred command, if it had a usage error,
; while the pipe is still open, so that the next command gets it (eg, "MODE X
; | MORE"); cmdDone has restored the original STDOUT, so replace it again.
;
; Inputs:
;	BP -> CMDHEAP
;	DS = SS
;	Stack (from the top): our return address, the command's flags, and what
;	parseDOS pushed (see pd9e)
;
; Outputs:
;	If there was a usage error, the command's carry flag is set (and
;	EXIT_CODE is 1)
;
; Modifies:
;	Any but BP
;
; Called by:
;	parseDOS (via callUpper)
;
DEFPROC	pipeUsage
	cmp	[bp].EXIT_CODE,ERR_USAGE
	jne	pu9			; not a usage error
	mov	bx,sp
	or	byte ptr [bx+2],1	; set the command's carry flag
	mov	si,[bx+4]		; SI = pipe handle
	mov	dl,ds:[PSP_PFT][si]
	mov	ds:[PSP_PFT][STDOUT],dl
	mov	cx,[bx+16]		; CX = length of first command
	mov	si,[bx+18]		; SI -> first command
	mov	bx,bp
	jmp	cmdUsage		; (ERRORLEVEL becomes 1)
pu9:	ret
ENDPROC	pipeUsage

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; showUsage
;
; Displays the usage of a command with a usage error (see cmdUsage) by
; running "HELP name", which displays the command's help (starting with its
; usage line), where name is the command's name without any path or extension
; (eg, LS for A:\BD\BAS\LS.BAS), or if HELP can't display it, "Syntax error".
;
; Inputs:
;	DS:SI -> command (may be preceded by whitespace)
;	CX = length of command
;
; Outputs:
;	Carry set
;
; Modifies:
;	Any but BX
;
; Called by:
;	cmdUsage
;
DEFPROC	showUsage
	push	bx
	sub	sp,SU_BUFLEN
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> buffer
	mov	ax,('E' SHL 8) OR 'H'
	stosw
	mov	ax,('P' SHL 8) OR 'L'
	stosw
	mov	al,' '
	stosb				; "HELP "
	mov	bx,di			; BX -> name
su1:	lodsb
	cmp	al,CHR_SPACE		; whitespace?
	jbe	su1			; yes
	dec	si
	mov	dx,SU_NAMELEN		; DL = room left, DH = 0 (no extension)
su2:	lodsb
	cmp	al,'\'			; a path separator?
	je	su3			; yes
	cmp	al,'/'
	je	su3
	cmp	al,':'			; or a drive?
	jne	su4			; no
su3:	mov	di,bx			; yes, so the name starts after it
	mov	dx,SU_NAMELEN
	jmp	short su6
su4:	cmp	al,'.'			; an extension?
	jne	su5			; no
	inc	dh			; yes, so the name ends here
su5:	test	dh,dh			; in the extension?
	jnz	su6			; yes
	test	dl,dl			; any room left?
	jz	su6			; no
	dec	dx
	stosb
su6:	loop	su2
	cmp	di,bx			; is there a name?
	je	su8			; no
	mov	cx,di
	mov	di,sp
	sub	cx,di			; CX = length of the command
	sub	ax,ax
	push	ax			; no handler
	push	ax			; or keyword ID
	push	cx
	push	ss
	push	di
	push	cs
	call	callDOS			; run "HELP name"
	mov	bx,ss:[PSP_HEAP]
	mov	al,1			; a usage error sets ERRORLEVEL to 1
	xchg	al,ss:[bx].EXIT_CODE
	test	al,al			; did HELP display the usage?
	jz	su9			; yes
su8:	call	syntaxMsg
su9:	add	sp,SU_BUFLEN
	pop	bx
	stc
	ret
ENDPROC	showUsage

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setName
;
; Record the name of the program being loaded (eg, DONKEY for a filespec of
; C:\BD\DEMOS\SIEVE.BAS) in our PSP_FCB1, padded with spaces, which DOS reports
; (eg, in START's list) while PSP_BASIC is set (see cmdRunFlags).  It's not
; part of COMMAND's core, so if only the core was loaded, cmdLoad skips it,
; and the name stays zero (see init.asm).  A BAS or BAT file run by another
; restores its caller's name when it ends (see saveChains).
;
; Inputs:
;	BX -> CMDHEAP
;	DS:SI -> filespec (ending with a null)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DI, ES
;
; Called by:
;	cmdLoad
;
DEFPROC	setName
	push	si
	mov	di,si			; DI -> name (so far)
sn1:	lodsb
	cmp	al,':'			; the end of a drive?
	je	sn2			; yes
	cmp	al,[bx].PATH_CHAR	; or of a directory?
	jne	sn3			; no
sn2:	mov	di,si			; DI -> name after it
sn3:	test	al,al
	jnz	sn1
	mov	si,di
	push	ss
	pop	es
	mov	di,PSP_FCB1 + 1		; ES:DI -> name in PSP_FCB1
	mov	cx,8
sn4:	lodsb
	cmp	al,'.'			; the end of the name?
	je	sn5			; yes
	test	al,al			; or of the filespec?
	jz	sn5			; yes
	stosb
	loop	sn4
sn5:	mov	al,' '
	rep	stosb			; pad the rest with spaces
	pop	si
	ret
ENDPROC	setName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; longLine
;
; Reports a line that's too long for LINEBUF (ie, over 255 characters), with
; its label # or, if it has none, its position in the file (see getLineNum),
; and then reads the rest of it one byte at a time, so that its terminator
; ends up at the end of LINEBUF.
;
; If the "line" starts with a CTRLZ, it's just whatever follows the text (eg,
; padding), so we read (and ignore) the rest of the file instead.
;
; Inputs:
;	BX -> CMDHEAP
;	DS:SI -> LINEBUF (full)
;
; Outputs:
;	If carry clear, CX = # bytes in LINEBUF, and AL = 1 (or both are zero
;	if there are no more lines); otherwise, the file couldn't be read
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	cmdLoad (via callUpper)
;
DEFPROC	longLine
	push	di
	push	es
	push	si
	cmp	byte ptr [si],CHR_CTRLZ	; is this the end of the text?
	je	lo6			; yes
	DOSUTIL	ATOI32D			; DS:SI -> decimal string
	jc	lo1			; no label #
	cmp	byte ptr [si],'\'	; the start of a path (see cmdLoad)?
	jne	lo3			; no, so AX = label #
lo1:	sub	dx,dx			; count the lines loaded so far
	call	firstLine
lo2:	inc	dx			; (carry unchanged)
	xchg	ax,dx
	jc	lo3			; AX = position of this line
	xchg	dx,ax
	call	nextLine
	jmp	lo2
lo3:	PRINTF	<"Line buffer overflow in line %u",13,10>,ax
	pop	si
	push	si
	add	si,size LINEBUF - 1
lo4:	mov	cx,1
	call	readInput
	jc	lo9
	test	ax,ax			; end of file?
	mov	al,CHR_LINEFEED
	jz	lo5			; yes, so end the line there
	mov	al,[si]
	cmp	al,CHR_RETURN
	je	lo5
	cmp	al,CHR_LINEFEED
	jne	lo4
lo5:	mov	[si],al
	mov	cx,size LINEBUF
	mov	al,1
	jmp	short lo8
lo6:	mov	cx,size LINEBUF
	call	readInput
	jc	lo9
	mov	cx,ax
	test	ax,ax			; end of file?
	jnz	lo6			; no
lo8:	clc
lo9:	pop	si
	pop	es
	pop	di
	ret
ENDPROC	longLine
;
; The size of loadDisk's buffer for PCjs's reply, which holds about 25 lines
; of matches (PCjs ends a longer list with how many more there are).
;
LOAD_REPLY	equ	2048

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; loadDisk
;
; Used by "LOAD drive: [disk]" (see cmdLoad), which asks PCjs to put a disk in
; the drive: one whose name contains every word of disk, or that has a file of
; that name (eg, PKUNZIP.EXE, or with wildcards), or the disk numbered disk in
; the drive's last list of matches, or no disk (NONE); without a disk, it asks
; for the disk in the drive.  The request is "LOAD" followed by the command's
; text (see PCJS_REPLY), and PCjs's reply (the disk, or a numbered list of the
; matches, none of which is loaded) is displayed.  Anything but a disk loaded
; (or reported) is a failure: several matches, no match ("Unable to find X"),
; no such drive ("Invalid drive"), or no PCjs ("Unable to load X").
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	cmdLoad (via genUpper)
;
DEFPROC	loadDisk
	mov	dl,[bx].CMD_ARG
	call	getToken		; DS:SI -> the drive (eg, "A:")
	push	si			; save the start of the text
lq1:	add	si,cx
	xchg	ax,si			; AX -> the end of the text so far
	inc	dx
	call	getToken		; is there another token?
	jnc	lq1			; yes
	pop	si			; DS:SI -> the text
	xchg	cx,ax
	sub	cx,si			; CX = its length
	cmp	cx,size LINEBUF - 6	; does it fit, with "LOAD " and a null?
	jb	lq2			; yes
	mov	cx,size LINEBUF - 6
lq2:	lea	di,[bx].LINEBUF
	mov	ax,'L' OR ('O' SHL 8)
	stosw
	mov	ax,'A' OR ('D' SHL 8)
	stosw
	mov	al,' '
	stosb				; LINEBUF = "LOAD ",
	rep	movsb			; followed by the text
	mov	[di],cl			; and a null
	push	es
	push	bx
	mov	bx,LOAD_REPLY SHR 4
	mov	ah,DOS_MEM_ALLOC
	int	21h			; AX = the reply buffer's segment
	pop	bx
	jc	lq8			; (AX = ERR_NOMEMORY)
	mov	es,ax
	ASSUME	ES:NOTHING
	push	bx
	sub	di,di			; ES:DI -> the reply buffer
	mov	si,LOAD_REPLY		; SI = its size
	lea	dx,[bx].LINEBUF		; DS:DX -> the request
	mov	ax,PCJS_REPLY
	mov	bx,PCJS_SIG1
	mov	cx,PCJS_SIG2
	int	21h			; ask PCjs (without it, DOS fails this)
	pop	bx
	jc	lq5			; the request failed (AX = error)
	push	ax			; AX = 0, or the number of matches
	push	ds
	push	es
	pop	ds			; DS:0 -> the reply
	ASSUME	DS:NOTHING
	sub	di,di
	mov	cx,LOAD_REPLY
	mov	al,0
	repne	scasb
	lea	cx,[di-1]		; CX = the reply's length
	sub	dx,dx			; DS:DX -> the reply
	push	bx
	mov	bx,STDOUT
	mov	ah,DOS_HDL_WRITE
	int	21h			; display it
	pop	bx
	pop	ds
	ASSUME	DS:DATA
	pop	ax
lq5:	pushf
	push	ax
	mov	ah,DOS_MEM_FREE
	int	21h			; free the reply buffer
	pop	ax
	popf
	jc	lq6			; the request failed
	neg	ax			; carry set if there were choices
	jmp	short lq9
;
; The request's error is ERR_NOFILE ("Unable to find X") if no disk matched,
; or ERR_BADDRIVE ("Invalid drive") if there's no such drive; anything else
; (eg, ERR_INVALID from DOS, without PCjs) is reported as "Unable to load X".
;
lq6:	cmp	ax,ERR_NOFILE		; no disk matched?
	je	lq8			; yes
	cmp	ax,ERR_BADDRIVE		; no such drive?
	je	lq8			; yes
	mov	ax,ERR_BADFORMAT	; no, so the disk can't be loaded
lq8:	lea	si,[bx].LINEBUF + 5	; DS:SI -> "drive: disk"
	call	openError		; report the error (and set carry)
lq9:	pop	es
	ASSUME	ES:DATA
	ret
ENDPROC	loadDisk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listVars
;
; List preserved strings, then live scalar variables, array dimensions, and
; functions in allocation order.
; Dead bytes, temporary parameters, and COMMON records are skipped.
; Type suffixes distinguish variables with the same name but different types.
;
; Inputs:
;	DS:BX -> CMDHEAP
;
; Outputs:
;	Variable names and values written to STDOUT
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	cmdList (through genUpper)
;
DEFPROC	listVars
	push	bx
	call	listKeep
	mov	ax,[bx].VBLKDEF.BDEF_NEXT
lv0:	test	ax,ax
	jnz	lv0a
	pop	bx
	clc
	ret
lv0a:	mov	es,ax
	mov	di,size VBLK
lv1:	cmp	di,es:[BLK_FREE]	; end of used space?
	jb	lv1a
	jmp	lv8
lv1a:	mov	al,es:[di]
	inc	di
	cmp	al,VAR_DEAD
	je	lv1			; deleted variable byte
	ja	lv1b			; live variable
	jmp	lv8
lv1b:	mov	ah,al
	and	ah,VAR_TYPE
	and	al,VAR_NAMELEN
	mov	cl,al
	mov	ch,0
	mov	si,di			; ES:SI -> name
	add	di,cx			; ES:DI -> value
	mov	bl,ah
	call	getVarLen
	add	ax,di			; AX -> next variable
	push	ax
	cmp	bl,VAR_PARM		; a parameter or COMMON record?
	ja	lv1d			; no
	jmp	lv7
lv1d:	PRINTF	<"%.*ls">,cx,si,es
	cmp	bl,VAR_ARRAY
	jne	lv1e
	push	es
	call	listDims
	pop	es
	jmp	short lv3a
;
; A function is listed with its return type's suffix and its parameter
; count (eg, ADD%(2) = function), since its parameter names aren't kept.
;
lv1e:	cmp	bl,VAR_FUNC
	jne	lv2
	mov	bx,es:[di]		; BL = return type, BH = parm count
	sub	di,di			; DI = 0 for a function (see lv3)
lv2:	mov	al,'%'
	cmp	bl,VAR_LONG
	je	lv3
	mov	al,'$'
	cmp	bl,VAR_STR
	je	lv3
	mov	al,'#'
lv3:	test	di,di			; a function?
	jnz	lv3b			; no
	mov	bl,bh
	mov	bh,0			; BX = parm count
	PRINTF	<"%c(%u) = function",13,10>,ax,bx
lv3a:	jmp	short lv7
lv3b:	PRINTF	<"%c = ">,ax
	cmp	bl,VAR_LONG
	jne	lv4
	mov	ax,es:[di].LW
	mov	dx,es:[di].HW
	PRINTF	<"%ld">,ax,dx
	jmp	short lv6
lv4:	cmp	bl,VAR_DOUBLE
	jne	lv5
	PRINTF	<"%f">,di,es
	jmp	short lv6
lv5:	PRINTF	<34>
	push	ds
	lds	si,es:[di]
	mov	ax,ds
	test	ax,ax
	jz	lv5a			; empty string has a null pointer
	call	writeStr		; do not release the owned string
lv5a:	pop	ds
	PRINTF	<34>
lv6:	call	printCRLF
lv7:	pop	di			; next variable
	jmp	lv1
lv8:	mov	ax,es:[BLK_NEXT]
	jmp	lv0
ENDPROC	listVars

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listKeep
;
; List strings stored in CMDHEAP that survive loads and variable resets.
; Each keepStr entry contains a buffer offset and a null-terminated name;
; a zero offset ends the table.  Add future preserved strings here.
;
; Inputs:
;	DS:BX -> CMDHEAP
;
; Outputs:
;	Preserved string names and quoted values written to STDOUT
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	listVars, loadDisk (via lk1, via lk9)
;
DEFPROC	listKeep
	mov	si,offset keepStr
lk0:	mov	di,cs:[si]
	test	di,di
	jz	lk9
	add	di,bx			; DS:DI -> length-prefixed value
	add	si,2			; CS:SI -> variable name
	PRINTF	<"%ls = ",34>,si,cs
	push	si
	mov	si,di
	call	writeStr
	pop	si
	PRINTF	<34,13,10>
lk1:	cmp	byte ptr cs:[si],0
	lea	si,[si+1]		; advance without changing flags
	jne	lk1
	jmp	lk0
lk9:	ret
ENDPROC	listKeep

keepStr	label	word
	dw	PATH_BUF
	db	'PATH$',0
	dw	PROMPT_BUF
	db	'PROMPT$',0
	dw	0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listDims
;
; Display array bounds without expanding or changing its elements.
;
; Inputs:
;	ES:DI -> array variable's far pointer
;
; Outputs:
;	Parenthesized lower and upper bounds written to STDOUT
;
; Modifies:
;	AX, CX, DX, DI, ES
;
; Called by:
;	listVars
;
DEFPROC	listDims
	mov	ax,es:[di]._SEG
	test	ax,ax
	jnz	ld0
	PRINTF	<"() = undimensioned",13,10>
	ret
ld0:	les	di,es:[di]
	mov	cl,es:[ABLK_DIMS]
	mov	ch,0
	mov	dx,es:[ABLK_BASE]
	mov	di,size ABLK
	PRINTF	<"(">
ld1:	mov	ax,es:[di]
	add	ax,dx
	dec	ax			; upper bound = base + count - 1
	PRINTF	<"%u TO %u">,dx,ax
	add	di,2
	loop	ld2
	PRINTF	<")",13,10>
	ret
ld2:	PRINTF	<", ">
	jmp	ld1
ENDPROC	listDims

CODE	ENDS

	end
