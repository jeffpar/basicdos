;
; BASIC-DOS Command Processor
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	IF DETOK
	EXTNEAR	<chkExt,getCurDir,chkColon,splitCmd,findProgram>
	EXTNEAR	<openInput,openError,closeInput,closeError>
	EXTNEAR	<openHandle,syncFiles,openPipe,addPipe,endPipes>
	EXTNEAR	<waitPipes>
	EXTNEAR	<pipeStages>
	ENDIF
	EXTNEAR	<freeAllText,genCode,keepCode,freeAllVars,cmdLoad,chkProgram>
	EXTNEAR	<freeIdleVars,resetVars,findVar,cmdPipe,runLine,usageError>
	EXTNEAR	<arcSpec,callUpper>
	EXTNEAR	<enterLine,editPrompt,genUpper,runFile,showPrompt,readCmd>
	EXTNEAR	<saveChains,restoreChains,compactStrs,cmdInit>
	EXTNEAR	<saveMode,restoreMode,runTransient,transParas,resSum,resParas>
	EXTNEAR	<showCursor,hideCursor,rtError,compErrMsg,showUsage>
	EXTNEAR	<buildEnv,freeEnv,cmdFile,getFileName,envNext>
	EXTWORD	<CMD_REFS,CODE_DS,TRANS_SUM>
	EXTWORD	<KEYWORD_TOKENS>
	EXTSTR	<COM_EXT,EXE_EXT,BAS_EXT,BAT_EXT,DIR_DEF>
	EXTSTR	<VER_FINAL,VER_DEBUG>
	EXTABS	<TOK_START>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; COMMAND's main loop: after startup (cmdInit and endInit), it runs any
; startup command, and then repeatedly prompts for a command (or displays a
; program line to edit), passes a numbered program line to enterLine, and
; tokenizes and runs anything else (parseCmd).  For COMMAND /C, it returns
; ERRORLEVEL as the exit code once the command has run (see cmdExitCode).
;
; Inputs:
;	None
;
; Outputs:
;	None (it doesn't return)
;
; Modifies:
;	Any
;
; Called by:
;	ctrlc (via m1), entry
;
DEFPROC	main
	call	cmdInit			; BX -> CMDHEAP, AL = startup length
	call	endInit
	test	al,al			; any startup command?
	jnz	m2			; yes

;
; As in PC DOS, every BAT file starts with ECHO ON (so most begin with
; @ECHO OFF), including one run by a startup command, so an ECHO OFF in one
; BAT file doesn't affect the next one (but does affect any BAT file it runs).
;
;
; If our environment has variables to set (see envNext, which runs our startup
; command once they're set), or MSDOS is running a DOS batch file (see
; batNext), we run the next command as if it had been typed; neither is part
; of the core, so if only the core was loaded, they aren't.  ctrlc enters at
; m1a with AL = 1, so that MSDOS can ask whether to end the batch file.
;
m1:	mov	al,0			; AL = 0 (no CTRL-C)
m1a:	mov	dx,offset envNext
	cmp	dx,ds:[PSP_CODESIZE]	; is envNext loaded?
	jae	m1b			; no
	call	dx			; is there a command to run?
	jnc	m2			; yes
m1b:	test	[bx].CMD_FLAGS,CMD_SINGLE
	jnz	m9			; COMMAND /C is done
	and	[bx].CMD_FLAGS,NOT CMD_NOECHO
	mov	ds:[PSP_BASIC],0	; no BASIC program (see setName)
;
; If there's a program line to edit (see cmdAuto and cmdEdit), editPrompt
; displays it for editing instead of prompting for a command.  editPrompt is
; outside COMMAND's core, but so are AUTO and EDIT, so if only the core was
; loaded, there's never a line to edit.
;
	mov	ax,[bx].EDIT_STATE	; AX = line # to edit, if any
	test	ax,ax
	jz	m1c
	call	editPrompt
	jc	m1			; input was processed
	jmp	short m2

m1c:	call	printPrompt
;
; readCmd reads the command with history (see UP and DOWN in readCmd), but
; it's outside COMMAND's core, so if only the core was loaded, we read the
; command with DOS_TTY_INPUT instead.
;
	lea	dx,[bx].INPUTBUF
	mov	[bx].INPUT_BUF,dx
	mov	ax,offset readCmd
	cmp	ax,ds:[PSP_CODESIZE]	; is readCmd loaded?
	jae	m1d			; no
	call	ax
	jmp	short m1e
m1d:	mov	ah,DOS_TTY_INPUT
	int	21h
m1e:	call	printCRLF

m2:	mov	si,[bx].INPUT_BUF
	mov	cl,[si].INP_CNT
	ASSERT	<INP_DATA>,EQ,2
	inc	si
	inc	si			; SI -> INP_DATA
	cmp	byte ptr [si],'@'	; skip any leading '@' (which
	jne	m3			; getNextLine also skips in BAT
	inc	si			; files and BASIC commands)
	dec	cx
m3:	call	enterLine		; is it a numbered program line?
	jnc	m1			; yes, and it's been processed
	lea	di,[bx].TOKENBUF	; ES:DI -> TOKENBUF
	mov	[di].TOK_MAX,(size TOK_DATA) / (size TOKLET)
	DOSUTIL	TOKEN1
	jc	m1			; jump if no tokens
	call	splitCmd		; split "CD\" into "CD" and "\" (etc)
	call	parseCmd
	jmp	m1
;
; COMMAND /C has run its command, so return to the caller (eg, MAKE), using
; ERRORLEVEL as the exit code (unlike PC DOS, which always returns zero),
; unless COMMAND is a SHELL (see cmdExit).
;
m9:	mov	al,[bx].EXIT_CODE
	call	cmdExitCode		; returns only for a SHELL,
	and	[bx].CMD_FLAGS,NOT CMD_SINGLE	; which goes on to the prompt
	jmp	m1
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; endInit
;
; Once startup is done (see cmdInit), the copy that owns the shared code
; releases what follows its code, as runTransient would after an EXEC: the
; heap template (see HEAPDEF), which only other copies use, or if the loader
; loaded only the core, the startup portion (see CORE_INIT), which is then
; never needed again.  It then records the checksum of the transient portion
; (see runTransient).  ctrlc calls this too, in case CTRL-C interrupted
; startup (eg, at the date prompt; see bootTime).
;
; Inputs:
;	DS = SS
;
; Outputs:
;	None
;
; Modifies:
;	CX, SI, ES
;
; Called by:
;	ctrlc, main
;
DEFPROC	endInit
	cmp	cs:[TRANS_SUM],0	; done already?
	jne	ei9			; yes
	cmp	word ptr ds:[PSP_HEAP],size PSP
	je	ei9			; we don't own the shared code
	push	ax
	push	bx
	push	ss
	pop	es
	call	resParas		; BX = paras through end of code
	mov	ah,DOS_MEM_REALLOC
	int	21h
	call	resSum
	ASSUME	DS:CODE
	mov	[TRANS_SUM],ax		; record the checksum of the transient
	ASSUME	DS:DATA
	pop	bx
	pop	ax
ei9:	ret
ENDPROC	endInit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; printPrompt
;
; Displays the prompt for the next command: the default prompt, or the one
; that PROMPT$ describes (see showPrompt).
;
; Inputs:
;	BX -> CMDHEAP
;
; Outputs:
;	ES = SS
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	batNext, main
;
DEFPROC	printPrompt
	push	ds
	lea	di,[bx].LINEBUF
	call	getCurDir		; SS:SI -> current drive and directory
;
; The prompt is bracketed by '<' and '>' in real mode, '[' and ']' in
; protected mode, or '(' and ')' in V86 mode (see PSP_MODE).
;
	mov	al,ds:[PSP_MODE]
	cbw
	add	ax,ax
	xchg	di,ax
	mov	ax,word ptr cs:MODE_CHARS[di]	; AL = right, AH = left
;
; If PROMPT$ has a format (and showPrompt is loaded; see genUpper), it does
; the rest; otherwise, we display the default prompt, which is the same as
; PROMPT$ = "%l%s%g" (eg, "<A:\>").
;
	mov	dx,offset showPrompt
	cmp	[bx].PROMPT_BUF,0	; does PROMPT$ have a format?
	je	pp3			; no
	cmp	dx,ds:[PSP_CODESIZE]	; is showPrompt loaded?
	jae	pp3			; no
	call	dx
	pop	ds
	ret
pp3:	inc	si			; SS:SI -> characters
	mov	dl,ah
	PRINTF	<"%c%s%c">,dx,si,ax
	pop	ds
	ret
ENDPROC	printPrompt

MODE_CHARS	db	"><][)("	; for PSPMODE_REAL, PROT, and V86

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cleanUp
;
; Restores the original STD handles, closes every non-STD handle, restores any
; '<' that parseDOS replaced with a null, updates OPEN files (syncFiles), and
; ends any program that was loaded but not started.  Its cleanUpTo entry point,
; which parseDOS uses, restores the STD handles in AX and leaves the handles in
; DX open.
;
; Since writes to STDOUT don't report errors, closing a file does (eg, if the
; disk was full; see write_handle in DOS), so we do, too, once STDOUT has been
; restored.
;
; Inputs:
;	None
;
; Outputs:
;	DS = ES = SS
;	BX -> CMDHEAP
;	Carry set if a file couldn't be written, otherwise unchanged
;
; Modifies:
;	Any
;
; Called by:
;	ctrlc, parseCmd, parseDOS (via cleanUpTo)
;
DEFPROC	cleanUp
	mov	bx,ss:[PSP_HEAP]	; restore the original STD handles
	mov	ax,word ptr ss:[bx].SFH_STDIN
	sub	dx,dx			; and close all non-STD handles
;
; parseDOS uses cleanUpTo instead, with the STD handles and open handles that
; existed before the command, so that a command run by a program doesn't undo
; the program's own redirection (eg, "PROG > FILE", where PROG runs another
; command).
;
; Inputs (for cleanUpTo):
;	AX = STDIN and STDOUT SFHs to restore (see getHandles)
;	DX = mask of non-STD handles to leave open (bit 0 for handle 5)
;
	DEFLBL	cleanUpTo,near
	pushf
	push	ss
	pop	ds
	push	ss
	pop	es
	push	ax
	sub	cx,cx			; CX = error (none yet)
	mov	bx,5
cu1:	shr	dx,1			; leave this handle open?
	jc	cu2			; yes
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jnc	cu2
	cmp	al,ERR_BADHANDLE	; was the handle open?
	je	cu2			; no
	xchg	cx,ax			; yes, so save the error
cu2:	inc	bx
	cmp	bx,size PSP_PFT
	jb	cu1
	pop	ax
	mov	word ptr ds:[PSP_PFT][STDIN],ax
	mov	bx,ds:[PSP_HEAP]
	jcxz	cu2a			; no errors
	xchg	ax,cx
	call	closeError		; report the error
	pop	ax
	pushf				; and return carry set
cu2a:
;
; If parseDOS replaced a '<' with a null (see pd4g), restore it.
;
	sub	si,si
	xchg	si,[bx].INPUT_SYM	; SI -> '<', if any
	test	si,si
	jz	cu3
	mov	byte ptr [si],'<'
cu3:	call	syncFiles		; update OPEN files, too
;
; If we successfully loaded another program but then ran into some error
; before we could start the program, we MUST clean it up, and the best way
; to do that is to let normal termination processing free all the resources.
;
; So we execute it with a "suicide" option, setting its CS:IP to its own
; termination code at PSP:0.
;
	mov	cx,[bx].CMD_PROCESS	; does a loaded program exist?
	jcxz	cu9			; no
	push	bx
	mov	bp,bx
	lea	bx,[bx].EXECDATA
	mov	[bx].EPB_INIT_IP.LW,0	; set the program's CS:IP to PSP:0
	mov	[bx].EPB_INIT_IP.HW,cx
	call	cmdExec			; this should be a very fast "EXEC"
	pop	bx
cu9:	popf
	ret
ENDPROC	cleanUp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ctrlc
;
; CTRLC handler to clean up the last operation, reset the program stack,
; free any active code buffer (or keep it for RUN; see keepCode), and then
; jump to our start address.
;
; It also receives the exception signals that main asked for (see
; DOS_MSC_CTRLC): a division by zero or an overflow (eg, from FPU) becomes a
; runtime error, which ON ERROR can trap.
;
; Inputs:
;	AH = CTRLC_SIGNAL and AL = EXTYPE_DVERR or EXTYPE_OVERR for a signal
;
; Outputs:
;	DS = ES = SS
;	BX -> CMDHEAP
;
; Modifies:
;	Any
;
; Called by:
;	cmdInit, doChain, redirOut, rtError, runTransient
;
DEFPROC	ctrlc,FAR
	cmp	ah,CTRLC_SIGNAL		; an exception signal?
	jne	cta1			; no
	cmp	al,EXTYPE_DVERR		; a division error?
	mov	al,BERR_DIVZERO
	je	cta
	mov	al,BERR_OVERFLOW
cta:	jmp	rtError			; (which doesn't return)
cta1:
;
; Restore every symbol that parseDOS replaced with a null and hasn't restored
; yet (eg, the '|' of "TYPE FILE | MORE"), so that the line can be recalled
; (or run again); each is recorded on the stack (see SYM_CHAIN in parseDOS),
; which is still intact.  A '<' is restored by cleanUp, so a null recorded
; here (see pd9f) is harmless.
;
	cld
	push	ss
	pop	ds
	mov	bx,ds:[PSP_HEAP]
	sub	si,si
	xchg	si,[bx].SYM_CHAIN	; SI -> the last record, if any
ctb:	mov	cx,si
	jcxz	ctb1			; no more records
	lodsw
	xchg	cx,ax			; CX -> the previous record
	lodsw
	xchg	di,ax			; DI -> the symbol (0 if none)
	lodsw				; AL = the symbol
	mov	si,cx
	test	di,di
	jz	ctb
	mov	[di],al
	jmp	ctb
ctb1:
;
; If STDOUT is a device, write zero bytes to it, which tells a pipe that its
; input has ended (see pd9b), so that the commands reading it can finish (and
; waitPipes doesn't wait forever) when a runtime error ends the statements
; writing to it (eg, "FOR I=1 TO 9:ERROR 5:NEXT | MORE"; see runLine).  Other
; devices ignore it.
;
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDATA
	mov	bx,STDOUT
	int	21h			; DL bit 7 is set for a device
	jc	ctc
	test	dl,dl			; device?
	jns	ctc			; no
	sub	cx,cx
	mov	ah,DOS_HDL_WRITE
	int	21h
ctc:	call	cleanUp
;
; Restore the DTA, in case a command was using one on the stack (eg, COPY, for
; a filespec with wildcards; see walkFiles and copyTree).
;
	mov	dx,PSP_DTA
	mov	ah,DOS_DSK_SETDTA
	int	21h
;
; Write any modified disk buffers, in case DEL was deleting files (see cmdDel).
;
	mov	ah,DOS_DSK_RESET
	int	21h
;
; Turn off our sound, if it's playing (eg, a PLAY note, which stays on until
; we turn it off; see speakerOn), and forget the SOUND that the next SOUND
; would wait for (SND_BUSY; see doSound); CLOCK ignores this if another
; session's sound is playing.
;
	sub	dx,dx			; DX = 0 (turn the sound off)
	DOSUTIL	SOUND,0
	mov	byte ptr [bx].PLAY_STATE+6,dl
	mov	bp,bx
	call	freeEnv			; free copyData's or dirSort's block
	call	restoreMode		; restore the video mode, if necessary
;
; If any BAT or BAS files were running other BAT or BAS files, free all the
; chains they saved (ie, the callers' blocks), since the callers are aborted
; too.  We must do this before resetting the stack, which contains the frames.
;
ctc0:	mov	di,[bx].CMD_CHAINS
	test	di,di
	jz	ctc0a
	mov	al,1
	call	restoreChains
	jmp	ctc0
ctc0a:	lea	sp,[bx].STACK + size STACK
	call	keepCode		; free (or keep) the code (carry clear)
	call	compactStrs		; free any leftover temp strings
;
; If a pipeline was running (eg, "DIR | SORT"), wait for its sessions to end
; (they will have received the same CTRLC), so that they can't write anything
; more to the console after we've displayed a new prompt.
;
	call	waitPipes
	call	endInit			; (in case startup was interrupted)
	mov	al,1			; AL = 1 (CTRL-C; see main)
	jmp	m1a
ENDPROC	ctrlc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parseCmd
;
; Runs a tokenized command line: a BASIC keyword, an implicit LET, or a line
; containing more than one command (a colon that ends the command) goes to
; genCode (or cmdPipe, if it's loaded), and anything else goes to parseDOS.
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
;	main
;
DEFPROC	parseCmd
	mov	dl,0
	call	getToken		; DS:SI -> 1st token, CX = length
	jnc	pc0
	ret

pc0:	mov	[bx].CMD_ARGPTR,si	; save original filename ptr and length
	mov	[bx].CMD_ARGLEN,cx

	mov	dx,offset KEYWORD_TOKENS
	DOSUTIL	TOKID			; CS:DX -> TOKTBL; identify the token
	jc	pc1b
;
; We arrive here if the token was recognized.  The token ID in AX determines
; the level of additional parsing required, if any.
;
pc1:	mov	dx,cs:[si].CTD_FUNC
	mov	si,[bx].CMD_ARGPTR	; restore SI (changed by TOKID)
	cmp	ax,KEYWORD_BASIC	; token ID < KEYWORD_BASIC? (40)
	jb	pc2			; yes, no code generation required
;
; The token is for a BASIC keyword (or the line contains another command; see
; pc2), so code generation is required.  If cmdPipe is loaded (see genUpper),
; it runs the line instead, in case the line ends with a pipeline (eg, "FOR
; I=1 TO 9:PRINT I:NEXT | MORE"); otherwise, a pipe is a syntax error.
;
pc1a:	mov	al,GEN_IMM
	mov	si,[bx].INPUT_BUF
	mov	dx,offset cmdPipe
	cmp	dx,ds:[PSP_CODESIZE]	; is cmdPipe loaded?
	jb	pc1h			; yes
	mov	dx,offset genCode
pc1h:	call	dx
	jmp	cleanUp
;
; If the token isn't a keyword, but it's a name followed by "=" (eg, "X=5",
; "A$ = 1", or "B(1)=2"), then it's an implicit LET, which genCode handles,
; since a program name can't contain "=", and so is a name that ends with
; '$' (see pc10).
;
pc1b:	push	ax
	push	si
	lodsb
	or	al,20h
	sub	al,'a'
	cmp	al,'z'-'a'		; does the name begin with a letter?
	ja	pc1g			; no (ZF clear)
pc1c:	lodsb				; skip the rest of the name
	cmp	al,'='
	je	pc1g			; (ZF set)
	cmp	al,'('
	je	pc1e
	cmp	al,'>'			; does a redirection or pipe symbol
	je	pc10			; end the name, too (see pc10)?
	cmp	al,'|'
	je	pc10
	cmp	al,' '
	ja	pc1c
	jmp	short pc10		; end of the name (see pc10)
pc1d:	lodsb				; skip any spaces
	cmp	al,' '
	je	pc1d
	cmp	al,'('			; subscript?
	jne	pc1f			; no
pc1e:	lodsb				; skip the subscript
	cmp	al,' '
	jb	pc1g			; end of line (ZF clear)
	cmp	al,')'
	jne	pc1e
	jmp	pc1d
pc1f:	cmp	al,'='
pc1g:	pop	si
	pop	ax
	je	pc1a			; generate code for the line
;
; For non-BASIC commands, we have either a built-in command or an external
; program/command file.  For built-in commands, we check for switches, record
; any that we find prior to the first non-switch argument, and then invoke the
; command handler.
;
;
; However, if the line contains a colon (outside quotes) that ends the
; command (see chkColon), then it contains more than one command, so we let
; genCode run them (see genDOS).
;
pc2:	push	ax
	push	bx
	push	cx
	push	dx
	mov	bx,[bx].INPUT_BUF
	mov	cl,[bx].INP_CNT		; CL = # chars in the line
	mov	ch,0			; CH = quote flag
	inc	bx
	inc	bx			; BX -> INP_DATA
	mov	dx,bx			; DX -> start of command
pc3:	mov	al,[bx]
	cmp	al,'"'
	jne	pc3a
	not	ch
pc3a:	cmp	al,':'
	jne	pc3b
	test	ch,ch			; inside quotes?
	jnz	pc3b			; yes
	call	chkColon		; does the colon end the command?
	jnc	pc4			; yes
pc3b:	inc	bx
	dec	cl
	jnz	pc3
	stc
pc4:	pop	dx
	pop	cx
	pop	bx
	pop	ax
	jc	pc5
	jmp	pc1a			; generate code for the line
pc5:	jmp	parseDOS		; DS:SI -> 1st token, CX = length
;
; A name that ends with '$' (eg, "PATH$", or "PATH$ > FILE") may be a string
; variable to print, which cmdPipe and genCode decide (see isStrVar); if it
; isn't, genCode runs it as a DOS command, too.
;
pc10:	cmp	byte ptr [si-2],'$'	; does the name end with '$'?
	je	pc1g			; yes (ZF set)
	cmp	al,' '			; no, but did a space end it?
	je	pc1d			; yes
	jmp	short pc1g		; no (ZF clear)
ENDPROC	parseCmd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parseDOS
;
; Parse one or more DOS (ie, built-in or external) commands.  This deals
; with pipe and redirection symbols and feeds discrete commands to cmdDOS.
;
; This is effectively a wrapper around cmdDOS; if redirection support wasn't
; required, you could call cmdDOS instead.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;	SI -> 1st token
;	CX = token length
;	AX = keyword ID, if any
;	CS:DX -> offset of handler, if any
;
; Outputs:
;	EXIT_CODE (ie, ERRORLEVEL) is 1 if a command failed (after reporting
;	the error), the program's return code if an external program ran, and
;	0 otherwise (carry isn't meaningful)
;
; Modifies:
;	Any
;
; Called by:
;	callDOS, cmdPipe, parseCmd
;
DEFPROC	parseDOS
;
; Scan the TOKENBUF for a redirection symbol; if one is found, save it,
; process it, replace it with a null, call cmdDOS, and then restore it and
; continue scanning TOKENBUF.
;
; We start by saving the first command (SI and CX), for cmdUsage, and the STD
; handles and open handles (on the stack, below BP), so that when we're done,
; cleanUpTo can restore them.
;
	push	bp
	push	si
	push	cx
	push	ax
	push	dx
	call	getHandles		; AX = STD handles, DX = open handles
	mov	bp,sp
	xchg	dx,[bp]			; restore DX
	xchg	ax,[bp+2]		; restore AX
	mov	bp,bx			; use BP to access CMDHEAP instead
	ASSERT	STRUCT,[bp],CMD
	mov	al,[di].TOK_CNT
	ASSERT	Z,<test ah,ah>
	add	ax,ax
	add	ax,ax
	ASSERT	<size TOKLET>,EQ,4	; AX = end of TOKLETs
	sub	bx,bx			; BX = 0
	mov	[bp].CMD_ARG,bl		; initialize CMD_ARG
	mov	[bp].EXIT_CODE,bl	; and ERRORLEVEL (until a failure)
	mov	[bp].ERR_CODE,bl	; and ERR_CODE (so memError reports)
	mov	[bp].CMD_DEFER[0],bx	; no deferred command (yet)
	mov	[bp].HDL_INPIPE,bx	; no input pipe (yet)
	mov	[bp].HDL_OUTPIPE,bx	; and no output pipe (yet)
	mov	[bp].HDL_OUTFILE,bx	; or output file
	mov	[bp].PIPE_SCB.LW,bx	; and no pipeline sessions (yet)
	mov	[bp].PIPE_SCB.HW,bx
	dec	bx			; BX = -1
	mov	[bp].HDL_INPUT,bx
	mov	[bp].HDL_OUTPUT,bx
	inc	bx			; BX = 0 again (offset of 1st TOKLET)
;
; Before running anything, verify that every symbol is valid ("<", "|", ">",
; or ">>"), follows a command, and precedes another token; otherwise, it's a
; syntax error.  Since a redirection filename also ends a command, this
; rejects a pipe following redirected output (eg, "DIR > TEST | SORT"), where
; nothing would ever write to the pipe, leaving SORT waiting forever.
;
; Input redirection must follow the command's arguments and precede any other
; symbol, so that it applies only to the first command (eg, "SORT < A > B"
; or "SORT < A | MORE"); CL counts the current command's tokens, and CH is
; 0 before any symbol, 2 after '<', and 1 after other symbols.
;
	sub	cx,cx			; CX = 0 (no command yet)
pd0:	cmp	bx,ax			; reached end of TOKLETs?
	jae	pd0c			; yes
	cmp	[di].TOK_DATA[bx].TOKLET_CLS,CLS_SYM
	je	pd0a
	cmp	ch,2			; argument after the input filename?
	je	pd0x			; yes
	inc	cx			; command (or argument) exists
	jmp	short pd0b
pd0a:	test	cl,cl			; command before the symbol?
	jz	pd0x			; no
	cmp	[di].TOK_DATA[bx].TOKLET_LEN,1
	jne	pd0x			; not a single-character symbol
	lea	dx,[bx + size TOKLET]
	cmp	dx,ax			; is there at least one more token?
	jae	pd0x			; no
	mov	si,[di].TOK_DATA[bx].TOKLET_OFF
	cmp	byte ptr [si],'<'	; input redirection symbol?
	jne	pd0e			; no
	test	ch,ch			; any symbol before this one?
	jnz	pd0x			; yes
	mov	ch,2			; no arguments after the input filename
	mov	bx,dx			; BX -> redirection filename
	jmp	short pd0d
pd0e:	mov	cx,100h			; the next symbol needs a new command
	cmp	byte ptr [si],'|'	; pipe symbol?
	je	pd0b			; yes
	cmp	byte ptr [si],'>'	; output redirection symbol?
	jne	pd0x			; no
	mov	bx,dx			; BX -> redirection filename
;
; The tokenizer returns every symbol character as a separate token, so ">>"
; is a '>' token immediately followed by another '>' token.
;
	inc	si			; SI -> next character
	cmp	[di].TOK_DATA[bx].TOKLET_OFF,si
	jne	pd0d			; next token isn't adjacent
	cmp	byte ptr [si],'>'	; is it another '>' (ie, ">>")?
	jne	pd0d			; no
	add	bx,size TOKLET		; yes, BX -> redirection filename
	cmp	bx,ax			; is there a filename?
	jae	pd0x			; no
pd0d:	cmp	[di].TOK_DATA[bx].TOKLET_CLS,CLS_SYM
	je	pd0x			; filename can't be a symbol
pd0b:	add	bx,size TOKLET
	jmp	pd0
pd0x:	push	ax			; (pd9c expects end of TOKLETs on stack)
	call	syntaxMsg
	jmp	pd9c			; bail on error
;
; Input redirection always applies to the first command (see pd0), so replace
; our STDIN now and continue with the next symbol, if any.  The '<' remains
; null (ending the command's tail) until cleanUpTo restores it.
;
pd4g:	mov	[bp].INPUT_SYM,bx	; record the '<' for cleanUpTo
	pop	bx
	mov	al,0			; AL = 0 (input) for "<"
	call	openHandle		; open handle
	jc	pd3a			; bail on error
	push	bx
	xchg	bx,ax			; put file handle in BX
	mov	al,ds:[PSP_PFT][bx]	; get its SFH
	mov	ds:[PSP_PFT][STDIN],al	; and then replace the STDIN SFH
	pop	bx
	pop	ax			; restore end of TOKLETs
	push	ax
	jmp	short pd3		; skip the filename

pd0c:	sub	bx,bx			; BX = 0 again

pd1:	push	ax			; save end of TOKLETs
	sub	cx,cx
	sub	si,si
	sub	dx,dx			; DX is set if we hit a symbol
pd2:	cmp	bx,ax			; reached end of TOKLETs?
	je	pd5			; yes
	ja	pd3a			; definitely
	cmp	[di].TOK_DATA[bx].TOKLET_CLS,CLS_SYM
	je	pd4			; process symbol
	test	si,si			; do we have an initial token yet?
	jnz	pd3			; yes
	mov	si,[di].TOK_DATA[bx].TOKLET_OFF
	mov	cl,[di].TOK_DATA[bx].TOKLET_LEN
pd3:	add	bx,size TOKLET
	jmp	pd2
pd3a:	jmp	pd9
;
; Symbols have already been validated (see pd0), so we can process it now.
;
pd4:	push	bx
	mov	al,0
	mov	bx,[di].TOK_DATA[bx].TOKLET_OFF
	xchg	[bx],al			; null-terminated (AL = symbol)
	cmp	al,'<'			; input redirection symbol?
	je	pd4g			; yes
	mov	dx,bx			; DX is offset of symbol
	pop	bx
	push	ax
	cmp	al,'|'			; pipe symbol?
	jne	pd4b			; no
	call	openPipe		; open pipe
	jc	pd4d			; bail on error
	mov	[bp].HDL_OUTPIPE,ax
	jmp	short pd4c

pd4b:	ASSERT	Z,<cmp al,CHR_GT>	; must be output redirection
	mov	al,1			; AL = 1 (create/truncate) for ">"
	push	si
	mov	si,dx
	inc	si			; SI -> character after the symbol
	cmp	[di].TOK_DATA[bx + size TOKLET].TOKLET_OFF,si
	jne	pd4f			; next token isn't adjacent
	cmp	byte ptr [si],'>'	; is it another '>' (ie, ">>")?
	jne	pd4f			; no
	inc	ax			; AL = 2 (append) for ">>"
	add	bx,size TOKLET		; and skip the 2nd '>'
pd4f:	pop	si
	call	openHandle		; open handle
	jc	pd4d			; bail on error
;
; Output redirection applies to any command on the line, but if this isn't the
; first command (eg, "DIR | SORT > TEST"), then it's an external program that
; cmdFile must load with this handle as its STDOUT (a deferred command will have
; its own STDOUT, so replacing ours now is harmless).
;
	cmp	[bp].CMD_ARG,0		; first command on line?
	je	pd4e			; yes
	mov	[bp].HDL_OUTFILE,ax	; no, save handle for cmdFile
	jmp	short pd4e

pd4c:	cmp	[bp].CMD_ARG,0		; first command on line?
	jne	pd4d			; no
pd4e:	push	bx
	xchg	bx,ax			; yes, put pipe/file handle in BX
	mov	al,ds:[PSP_PFT][bx]	; get its SFH
	mov	ds:[PSP_PFT][STDOUT],al	; and then replace the STDOUT SFH
	pop	bx

pd4d:	pop	ax
	jnc	pd5
	jmp	pd9			; bail on error

pd5:	jcxz	pd5b			; no valid initial token
	push	ax
	push	dx			; save the symbol and its offset
;
; The symbol and its offset are a record that SYM_CHAIN links to any earlier
; one (eg, of a parseDOS that's running the file that's running us), so that
; ctrlc, which never returns here, can restore the symbol.
;
	push	[bp].SYM_CHAIN
	mov	[bp].SYM_CHAIN,sp

	push	si
;
; If cmdPipe marked the first token as BASIC statements (eg, "FOR I=1 TO 9:
; PRINT I:NEXT | MORE"), they're deferred like an internal command, which
; runLine runs; we clear the mark, so that no other command can match it.
;
	mov	ax,2			; AX = ID for a deferred command
	mov	dx,offset runLine	; (see chkSwitches)
	cmp	[di].TOK_DATA[0].TOKLET_CLS,CLS_KEYWORD
	jne	pd5c
	mov	[di].TOK_DATA[0].TOKLET_CLS,CLS_STR
	jmp	short pd5a		; (carry is clear)
pd5b:	jmp	short pd8		; (pd8 is too far from pd5)
pd5c:	mov	dx,offset KEYWORD_TOKENS
	DOSUTIL	TOKID			; CS:DX -> TOKTBL; identify token
	jc	pd5a
	mov	dx,cs:[si].CTD_FUNC
;
; Any other BASIC keyword here (eg, CIRCLE, when its generator found no
; arguments; see genCommands) must be the name of a file to run instead.
;
	cmp	ax,KEYWORD_BASIC	; BASIC keyword?
	cmc				; (carry set if so)
	jnc	pd5a			; no (and carry is clear)
	sub	ax,ax			; yes, so treat it like a file
	stc
pd5a:	pop	si
	jc	pd6
	cmp	[bp].HDL_INPIPE,0	; is this command a pipe's target?
	jne	pd5x			; yes, so it's an error
	cmp	[bp].HDL_OUTPIPE,0
	je	pd6
;
; We have an internal command, which must be deferred when a pipe exists.
;
	ASSERT	NZ,<test ax,ax>		; AX must be non-zero, too
	mov	[bp].CMD_DEFER[0],ax
	mov	[bp].CMD_DEFER[2],dx
	mov	[bp].CMD_DEFER[4],si
	mov	[bp].CMD_DEFER[6],cx
	mov	ax,[bp].HDL_OUTPIPE
	mov	[bp].CMD_DEFER[8],ax
	jmp	short pd6a

pd6:	push	bx			; cmdDOS can modify most registers
	push	di			; so save anything not already saved
	push	ds
	mov	bx,bp
	call	cmdDOS
	pop	ds
	pop	di
	pop	bx

pd6a:	pop	[bp].SYM_CHAIN		; unlink the record
	pop	si			; restore the symbol and its offset
	pop	ax
	mov	cx,si			; does a symbol offset exist?
	jcxz	pd6b			; no, we must be done (carry unchanged)
	mov	[si],al			; restore symbol (even after a failure)
	jnc	pd8
pd6b:	jmp	short pd9

pd8:	add	bx,size TOKLET
	mov	ax,bx
	shr	ax,1
	shr	ax,1
	mov	[bp].CMD_ARG,al
	sub	ax,ax
	mov	[bp].HDL_OUTFILE,ax
	xchg	[bp].HDL_OUTPIPE,ax
	mov	[bp].HDL_INPIPE,ax
	pop	ax			; restore end of TOKLETs
	jmp	pd1			; loop back for more commands, if any
;
; An internal command doesn't read its input, so it can't be a pipe's target.
; Our STDOUT is a pipe by now, so report the error to the original STDOUT.
;
pd5x:	mov	dx,word ptr [bp].SFH_STDIN
	mov	word ptr ds:[PSP_PFT][STDIN],dx
	call	syntaxMsg
	jmp	pd6a			; (carry is set)


;
; Take the deferred command, if any, leaving none, since CMD_DEFER is shared
; with any parseDOS that runs this one (eg, for the BAT file whose line this
; is), which would otherwise run the command again after the BAT file ends.
;
pd9:	mov	ax,0			; (MOV and XCHG leave carry alone)
	xchg	ax,[bp].CMD_DEFER[0]	; AX = deferred command, if any
	jnc	pd9e
;
; A command failed, so end any commands of the pipeline already running in
; other sessions (eg, SORT in "DIR | SORT | NOFILE"); the deferred command,
; if any, never runs.
;
	mov	al,1
	mov	bx,bp
	call	endPipes
	stc
pd9g:	jmp	short pd9c

pd9e:	test	ax,ax			; is there a deferred command?
	jz	pd9g			; no (and carry is clear)
;
; The deferred command may run commands of its own (eg, the BASIC statements
; that runLine runs), which call parseDOS again, so save the pipe handle and
; the pipeline's sessions, which parseDOS resets.
;
	push	[bp].PIPE_SCB.HW
	push	[bp].PIPE_SCB.LW
	push	[bp].CMD_DEFER[8]
	js	pd9a			; the deferred command is external (-1)

	mov	si,[bp].CMD_DEFER[8]	; SI = pipe handle
	mov	dl,ds:[PSP_PFT][si]	; get its SFH
	mov	ds:[PSP_PFT][STDOUT],dl	; and then replace the STDOUT SFH
;
; pd6a restored the symbol that ends the command, so end the command there
; again while it runs, as it was before it was deferred (eg, so that a BAS
; file's ARG$ doesn't include the rest of the pipeline); the command is the
; first one, so the first symbol in TOKENBUF is its own, and it has no input
; pipe (HDL_INPIPE is the last command's).
;
	sub	bx,bx
	mov	[bp].HDL_INPIPE,bx
	mov	[bp].CMD_ARG,bl
pd9f:	add	bx,size TOKLET
	cmp	[di].TOK_DATA[bx].TOKLET_CLS,CLS_SYM
	jne	pd9f
	mov	bx,[di].TOK_DATA[bx].TOKLET_OFF
	mov	dl,0
	xchg	[bx],dl			; DL = symbol (0 if it's still a '<')
	push	dx
	push	bx
	push	[bp].SYM_CHAIN		; (a record for ctrlc; see pd5)
	mov	[bp].SYM_CHAIN,sp
	mov	dx,[bp].CMD_DEFER[2]
	mov	si,[bp].CMD_DEFER[4]
	mov	cx,[bp].CMD_DEFER[6]
	mov	bx,bp
	call	cmdDOS			; invoke deferred internal command
	pop	[bp].SYM_CHAIN
	pop	bx
	pop	dx
	mov	[bx],dl			; restore the symbol
	jmp	short pd9b

pd9a:	call	cmdExec			; invoke deferred external command
	clc				; (its return code is its result)
;
; Use the deferred command's pipe handle, not HDL_INPIPE, which will have been
; zeroed if another symbol followed the last command (eg, "DIR | SORT > TEST").
; The deferred command's carry is saved, so that a failure sets ERRORLEVEL.
;
pd9b:	pop	bx			; BX = deferred command's pipe handle
	pop	[bp].PIPE_SCB.LW
	pop	[bp].PIPE_SCB.HW
	pushf
	sub	cx,cx			; CX = 0 for "truncating" write
	mov	ah,DOS_HDL_WRITE
	int	21h			; issue final write
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the pipe
	mov	bx,bp
	call	waitPipes
	popf				; carry set if the command failed

pd9c:	pop	cx			; discard end of TOKLETs
	pop	dx			; DX = handles to leave open
	pop	ax			; AX = STD handles to restore
	call	cleanUpTo		; BX -> CMDHEAP (carry set on failure)
	pop	cx
	pop	si			; SI -> first command, CX = length
	jnc	pd9h
;
; A failure sets ERRORLEVEL to 1, unless it set ERR_USAGE (a usage error in
; a command's arguments; see usageError).  ERR_USAGE, or a program that ended
; with that exit code (eg, a BAS file's END 80), displays the command's usage
; instead, now that the redirections are gone.
;
	cmp	[bx].EXIT_CODE,1	; is the exit code 0?
	adc	[bx].EXIT_CODE,0	; if so (carry set), it's 1 now
pd9h:	cmp	[bx].EXIT_CODE,ERR_USAGE
	pop	bp
	je	cmdUsage		; (ERRORLEVEL becomes 1)
	ret
ENDPROC	parseDOS

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdUsage
;
; Displays the usage of a command with a usage error (see parseDOS) with
; showUsage, if it's loaded; otherwise (or with syntaxMsg, for a syntax error
; in the line itself, like a misplaced symbol), just "Syntax error".
;
; Inputs:
;	BX -> CMDHEAP
;	DS:SI -> command (may be preceded by whitespace)
;	CX = length of command
;
; Outputs:
;	Carry set (and EXIT_CODE is 1)
;
; Modifies:
;	Any but BX
;
; Called by:
;	parseDOS (also via syntaxMsg), showUsage (via syntaxMsg),
;	storeLine (via syntaxMsg)
;
DEFPROC	cmdUsage
	mov	[bx].EXIT_CODE,1
	cmp	word ptr ds:[PSP_CODESIZE],offset showUsage
	jbe	syntaxMsg		; showUsage isn't loaded
	jmp	showUsage
	DEFLBL	syntaxMsg,near
	mov	dl,BERR_SYNTAX
	sub	cx,cx			; (no line #)
	jmp	compErrMsg
ENDPROC	cmdUsage

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getHandles
;
; Returns the current STDIN and STDOUT SFHs and a mask of the open non-STD
; handles, which parseDOS passes to cleanUpTo.
;
; Inputs:
;	None
;
; Outputs:
;	AX = STDIN and STDOUT SFHs (from the PSP's PFT)
;	DX = mask of open non-STD handles (bit 0 for handle 5, and so on)
;
; Modifies:
;	AX, DX
;
; Called by:
;	parseDOS
;
DEFPROC	getHandles
	push	bx
	mov	bx,size PSP_PFT - 1
	sub	dx,dx
gh1:	shl	dx,1
	cmp	byte ptr ss:[PSP_PFT][bx],SFH_NONE
	je	gh2			; handle isn't open
	inc	dx			; handle is open
gh2:	dec	bx
	cmp	bx,5
	jae	gh1
	mov	ax,word ptr ss:[PSP_PFT][STDIN]
	pop	bx
	ret
ENDPROC	getHandles

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdDOS
;
; Process any non-BASIC command.  We allow such commands inside both BAS and
; BAT files, with the caveat that the rest of the line is treated as a DOS
; command (eg, you can't use a colon to append another BASIC command).
;
; If AX is non-zero, we have a built-in command; DX should be the handler.
; Otherwise, we call cmdFile to load an external program or command file.
;
; TODO: There are still ambiguities to resolve.  For example, a simple DOS
; command like "B:" will generate a syntax error if present in a BAS/BAT file.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;	SI -> 1st token
;	CX = token length
;	AX = keyword ID, if any
;	CS:DX -> offset of handler, if any
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	parseDOS
;
DEFPROC	cmdDOS
	test	ax,ax			; has command already been ID'ed?
	jnz	cd1			; yes
	jmp	cmdFile			; no, assume it's an external file

cd1:	push	dx
	mov	dx,0FF01h		; DL = 1 (DH = 0FFh for no limit)
	cmp	al,TOK_START		; START?
	jne	cd1a			; no
	mov	dh,1			; yes, so only switches before the
cd1a:	push	ax			; program are START's (see utl_parsesw)
	DOSUTIL	PARSESW			; parse switch tokens
	mov	[bx].CMD_ARG,dl		; update index of 1st non-switch token
	pop	ax
	pop	dx
	call	chkSwitches
	jc	cd9
	push	dx
	mov	dl,[bx].CMD_ARG		; DL = 1st non-switch token again
	cmp	ax,KEYWORD_FILE		; does token require a filespec? (20)
	jb	cd8			; no
;
; The token is for a command that expects a filespec, so fix up the next
; token (index in DL).  If there is no token, use defaults from SI and CX.
;
	mov	si,offset DIR_DEF
	mov	cx,DIR_DEF_LEN - 1
	call	getFileName
;
; If arcSpec is loaded, and the command is DIR or COPY, and the filespec goes
; into an archive (eg, "FOO.ZIP\*.TXT"), arcSpec runs BDARC instead, and then
; returns to our caller.
;
	mov	ax,offset arcSpec
	call	callUpper

cd8:	pop	dx			; DX = handler again
	test	dx,dx
	jz	cd9
	call	genUpper		; call the handler, if it's loaded
cd9:	ret				; (carry set if the command failed)
ENDPROC	cmdDOS

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkSwitches
;
; Makes sure the command accepts the switches that PARSESW found: each letter
; must be in the command's CMD_SWITCHES entry, and a symbol (eg, "/?" or "/..")
; is never valid.  Digits are valid only for commands whose arguments can look
; like them (eg, "DATE 12/25/26", or "LIST -20" if the switch char is '-').
; Deferred commands (ID 2) aren't checked: the "switches" of BASIC statements
; (eg, the "/B" in "PRINT A/B | MORE") aren't switches, and a BAS or BAT file
; checks its own (eg, "HEXDUMP FILE /N 8 | MORE").  Neither is START, which
; checks its own, since its /A has a value (see cmdStartSes).
;
; Inputs:
;	AL = keyword ID
;
; Outputs:
;	Carry clear if successful; otherwise, the error was reported
;
; Modifies:
;	None (AX, if the switches are invalid)
;
; Called by:
;	cmdDOS
;
DEFPROC	chkSwitches
	cmp	al,2			; deferred command?
	je	csw9			; yes (and carry is clear)
	cmp	al,TOK_START		; or START (which checks its own)?
	je	csw9			; yes
	test	byte ptr ds:[PSP_DIGITS+1],0FCh
	jnz	csw8			; a symbol was found
	push	ax
	push	cx
	push	dx
	push	si
	mov	ah,al			; AH = keyword ID
	mov	cx,word ptr ds:[PSP_LETTERS]
	mov	dx,word ptr ds:[PSP_LETTERS+2]
	mov	si,offset CMD_SWITCHES
csw1:	lods	byte ptr cs:[si]	; AL = next ID
	test	al,al			; end of the table?
	jz	csw3			; yes, so the command accepts no letters
	cmp	al,ah			; this command?
	je	csw2			; yes
	add	si,4			; no, so skip its masks
	jmp	csw1
csw2:	and	cx,cs:[si]		; remove the letters it accepts
	and	dx,cs:[si+2]
csw3:	sub	ah,10
	cmp	ah,4			; DATE, LIST, LLIST, or DELETE?
	jb	csw4			; yes, so digits are allowed
	or	cx,ds:[PSP_DIGITS]	; no, so they aren't
csw4:	or	cx,dx			; anything left? (carry is clear)
	pop	si
	pop	dx
	pop	cx
	pop	ax
	jz	csw9			; no
csw8:	jmp	usageError
csw9:	ret
ENDPROC	chkSwitches

;
; The internal commands that accept switches: each keyword ID (see KEYWORDS)
; is followed by masks to AND with PSP_LETTERS, which clear the bits of those
; switches (A-P in the low word, Q-Z in the high word).  COPY accepts /B only
; so that makefiles can run on PC DOS, too; it has no effect here.
;
CMD_SWITCHES	label	byte
	db	10			; DATE /P
	dw	NOT (1 SHL ('P'-'A')),0FFFFh
	db	5			; MEM /D
	dw	NOT (1 SHL ('D'-'A')),0FFFFh
	db	4			; TIME /D /P
	dw	NOT ((1 SHL ('D'-'A')) OR (1 SHL ('P'-'A'))),0FFFFh
	db	20			; COPY /B /S /Y
	dw	NOT (1 SHL ('B'-'A'))
	dw	NOT 0104h		; (S and Y: bits 2 and 8)
	db	21			; DIR /A /F /N /R /S /T /V /W /Z
	dw	NOT 2021h		; (A, F, and N: bits 0, 5, and 13)
	dw	NOT 026Eh		; (R, S, T, V, W, and Z)
	db	0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdExec
;
; Execute a previously loaded program (EXECDATA must already be filled in).
;
; Inputs:
;	BP -> CMDHEAP
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	cleanUp, cmdFile (via cmdDone, via cmdStart), parseDOS
;
DEFPROC	cmdExec
	sub	bx,bx
	xchg	bx,[bp].CMD_PROCESS
	test	bx,bx
	jz	ce9
	mov	ah,DOS_PSP_SET
	int	21h
	lea	bx,[bp].EXECDATA
	DEFLBL	cmdStart,near
	sub	dx,dx			; DX = 0 (not a debugger single-step)
	mov	ax,DOS_PSP_EXEC2
	int	21h			; start program specified by ES:BX
	DEFLBL	cmdDone,near
	mov	ah,DOS_PSP_RETCODE
	int	21h
	ASSERT	STRUCT,[bp],CMD
	mov	word ptr [bp].EXIT_CODE,ax
	call	freeEnv			; the program is done with it
	mov	dx,word ptr [bp].SFH_STDIN
	xchg	dx,word ptr ds:[PSP_PFT][STDIN]	; report to the original STDOUT
;
; If the program didn't end its output with CR/LF, then we do it for them,
; so that whatever comes next (eg, the prompt) starts on a new line, unless
; its STDOUT was redirected: its output didn't go to the console, and if it
; went to a pipe, the pipe's reader (eg, MORE) may still be in the middle of
; a line there.
;
	cmp	dh,[bp].SFH_STDOUT	; was the program's STDOUT redirected?
	jne	ce9			; yes
	call	endLine
	IFDEF	MAXDEBUG
	mov	ax,word ptr [bp].EXIT_CODE
	PRINTF	<"Return code %bd",13,10,13,10>,ax
	ENDIF
ce9:	ret
ENDPROC	cmdExec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getToken
;
; Returns the specified token from TOKENBUF; a symbol token is treated as the
; end of the tokens.
;
; Inputs:
;	DL = token # (0-based)
;	DI -> TOKENBUF
;
; Outputs:
;	If carry clear, DS:SI -> token, CX = length (and ZF set)
;
; Modifies:
;	CX, SI
;
; Called by:
;	cmdDel, cmdKill, cmdList, cmdRen, cmdRun, cmdStartSes, cmdType,
;	getFileName, getInput, getRange, loadDisk, parseCmd
;
DEFPROC	getToken
	cmp	dl,[di].TOK_CNT
	cmc
	jb	gt9
	push	bx
	mov	bl,dl
	mov	bh,0			; BX = 0-based index
	add	bx,bx
	add	bx,bx			; BX = BX * 4 (size TOKLET)
	ASSERT	<size TOKLET>,EQ,4
	cmp	[di].TOK_DATA[bx].TOKLET_CLS,CLS_SYM
	stc				; treat symbol as end-of-tokens
	je	gt8
	mov	si,[di].TOK_DATA[bx].TOKLET_OFF
	mov	cl,[di].TOK_DATA[bx].TOKLET_LEN
	ASSERT	NB,<cmp byte ptr [si],1>
	sub	ch,ch			; set ZF on success, too
gt8:	pop	bx
gt9:	ret
ENDPROC	getToken

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdExit
;
; Ends COMMAND with exit code zero (or AL, at cmdExitCode), unless it's the
; SHELL of a session that sysinit loaded (see PSP_SHELL), whose exit would
; close the session (and with no other session, halt the system), so like
; PC DOS's COMMAND /P, it ignores EXIT.
;
; Inputs:
;	BX -> CMDHEAP
;
; Outputs:
;	None (returns only for a SHELL)
;
; Modifies:
;	Any
;
; Called by:
;	main (via cmdExitCode), KEYWORD_TOKENS (EXIT)
;
DEFPROC	cmdExit
	mov	al,0
	DEFLBL	cmdExitCode,near
	cmp	ds:[PSP_SHELL],0	; a SHELL?
	jne	cx9			; yes, so ignore the exit
	mov	cx,cs:[CODE_DS]
	jcxz	cx8			; no copy owns the code (see main)
	mov	ds,cx
	ASSUME	DS:CODE
	dec	[CMD_REFS]
cx8:	mov	ah,DOS_PSP_RETURN
	int	21h			; (never returns)
	ASSUME	DS:DATA
cx9:	ret
ENDPROC	cmdExit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; endLine
;
; Ends the current line, unless the cursor is already at the start of one
; (or STDOUT doesn't report its cursor position; eg, a file).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	cmdExec, printLine
;
DEFPROC	endLine
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETPOS
	mov	bx,STDOUT
	int	21h			; DL = col (if STDOUT supports it)
	jc	el9
	test	dl,dl			; is the cursor at the start of a line?
	jnz	printCRLF		; no
el9:	ret
ENDPROC	endLine

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; printCRLF
;
; Prints CHR_RETURN and CHR_LINEFEED.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	askSure, compError, dirHeader, dirList, editPrompt, endLine, getInput,
;	inputLine, listVars, main, printArgs, rtError, writeStrCRLF, writeValue
;
DEFPROC	printCRLF
	PRINTF	<13,10>			; print CHR_RETURN, CHR_LINEFEED
	ret
ENDPROC	printCRLF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdNew
;
; Handles NEW: frees all program text and variables, unless a program is
; running.
;
; Inputs:
;	DI -> TOKENBUF
;
; Outputs:
;	Carry set if a program is running (and a message was printed)
;
; Modifies:
;	Any
;
; Called by:
;	cmdFile, KEYWORD_TOKENS (NEW)
;
DEFPROC	cmdNew
;
; A running program's text is the loaded program (even a BAT file's), and
; the lines it hasn't reached yet are read from it, so it can't be freed.
;
	push	bx
	mov	bx,ds:[PSP_HEAP]
	call	chkProgram		; is a program running?
	pop	bx
	jc	cn9			; yes
	call	freeAllText
	call	freeAllVars
	clc
cn9:	ret
ENDPROC	cmdNew

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdRun
;
; For GEN_BATCH files, the PC DOS 2.00 convention would be to replace every
; "%0", "%1", etc, with tokens from TOKENBUF.  That convention is unfeasible
; in BASIC-DOS because 1) that syntax doesn't jibe with BASIC, and 2) the
; values of "%0", "%1", etc can change at run-time, so a line containing any
; of those references would have to be reparsed and regenerated every time it
; was executed.
;
; That's not going to happen, so command-line arguments in BASIC-DOS need to
; be handled differently.  The good news is that BASIC never had a documented
; means of accessing command-line arguments, so we can do whatever makes the
; most sense.  And that seems to be creating a predefined string array
; (eg, _ARG$) filled with the tokens from TOKENBUF, along with a new function
; (eg, SHIFT) that shifts array values the same way the PC DOS 2.00 "SHIFT"
; command shifts arguments.
;
; And it makes sense to create that array at this point, so you can provide
; a fresh set of command-line arguments with every "RUN" invocation.
;
; Environment variables pose a similar challenge, and it's not clear that
; the first release of BASIC-DOS will support them -- but if it did, creating
; a similar predefined string array (eg, _ENV$) from an existing environment
; block would make the most sense.
;
; RUN with a file (eg, RUN "MENU"), or RUN in a program (which restarts it),
; is handled by runFile, which isn't part of COMMAND's core, so it's reached
; through genUpper.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;	AL = GEN_BASIC or GEN_BATCH (if calling cmdRunFlags)
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	cmdFile (via cmdRunFlags), runFile (via cmdRunFlags),
;	KEYWORD_TOKENS (RUN)
;
DEFPROC	cmdRun
	mov	dl,[bx].CMD_ARG
	call	getToken		; was a file specified?
	jnc	ru1			; yes
	cmp	[bx].CBLKDEF.BDEF_NEXT,0; no, but is a program running?
	mov	al,GEN_BASIC		; RUN implies GEN_BASIC behavior
	je	cmdRunFlags		; no
ru1:	mov	dx,offset runFile
	jmp	genUpper		; (see runFile)
	DEFLBL	cmdRunFlags,near
	mov	ds:[PSP_BASIC],al	; AL is nonzero (see setName)
	sub	si,si
	ASSERT	STRUCT,[bx],CMD
	cmp	al,GEN_BASIC
	jne	ru9			; BASIC programs
	call	resetVars		; always gets a fresh set of variables
;
; BASIC programs also get their video mode restored when they end (see
; saveMode); if they're aborted instead, ctrlc takes care of it.
;
	push	ax
	call	saveMode		; AX = 1 if the mode was saved
	xchg	dx,ax
	pop	ax
	push	dx
	sub	si,si
	call	genCode			; (see genInit)
	pop	dx
	pushf
	test	dx,dx			; did we save the mode?
	jz	ru8			; no
	call	restoreMode		; yes, so restore it
ru8:	popf
	ret
ru9:	jmp	genCode
ENDPROC	cmdRun

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdVer
;
; Prints the BASIC-DOS version.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	KEYWORD_TOKENS (VER)
;
DEFPROC	cmdVer
	mov	ah,DOS_MSC_GETVER
	int	21h			; AL = BASIC-DOS major version
	mov	dl,ah			; DL = BASIC-DOS minor version
;
; The revision letter (CH), if any, is pushed as a string; if there's no
; letter, the string is empty.
;
	mov	bl,ch
	mov	bh,0
	push	bx
	mov	bx,sp			; SS:BX -> revision string
	test	cl,1			; CL bit 0 set if BASIC-DOS DEBUG ver
	mov	cx,offset VER_FINAL
	jz	ver1
	mov	cx,offset VER_DEBUG
ver1:	PRINTF	<13,10,"BASIC-DOS %bd.%02bd%ls%ls",13,10,13,10>,ax,dx,bx,ss,cx,cs
	pop	bx
	ret
ENDPROC	cmdVer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findFile
;
; Find the filename at DS:SI.  I originally used DOS_DSK_FFIRST to find it,
; but that returns its results in the DTA, which may be where the command
; we're processing is still located (eg, if it was passed in via PSP_CMDTAIL).
;
; Since this function is always looking for a specific file (no wildcards),
; we may as well use open and close.
;
; Inputs:
;	DS:SI -> filename
;
; Outputs:
;	Carry clear if file found, set otherwise (AX = error #)
;
; Modifies:
;	AX
;
; Called by:
;	tryProgram
;
DEFPROC	findFile
	push	dx
	call	openInput
	jc	ff9
	call	closeInput
ff9:	pop	dx
	ret
ENDPROC	findFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addString
;
; Copy a source string (CS:DX) to the end of a target string (DS:DI).
;
; Inputs:
;	CS:DX -> source
;	DS:DI -> target (with length CX)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	cmdSave, tryProgram
;
DEFPROC	addString
	push	si
	push	di
	add	di,cx
	mov	si,dx
as1:	lods	byte ptr cs:[si]
	stosb
	test	al,al
	jnz	as1
	pop	di
	pop	si
	ret
ENDPROC	addString

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkString
;
; Check the target string (DS:SI) for the source string (CS:DX).
;
; Inputs:
;	CS:DX -> source
;	DS:SI -> target
;
; Outputs:
;	If carry clear, DI points to the first match; otherwise, DI = SI
;
; Modifies:
;	AX, DI
;
; Called by:
;	addPath, cmdFile, cmdStartSes, splitName
;
DEFPROC	chkString
	mov	di,si			; ES:DI -> target
	push	si
	mov	si,dx			; CS:SI -> source
	DOSUTIL	STRSTR			; if carry clear, DI updated
	pop	si
	ret
ENDPROC	chkString

CODE	ENDS

	end
