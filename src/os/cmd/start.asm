;
; BASIC-DOS START Command
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; START, which runs a program in a new session, on a new console, or lists
; the sessions.
;
; This module is not part of COMMAND's core (see CMD.LRF and HEAP.ASM): when
; only the core is loaded, cmdDOS refuses START with "Not enough memory" (see
; genUpper).
;
	DOSFUNC equ 1
	include	cmd.inc
	include	cpu.inc

CODE    SEGMENT

	EXTNEAR	<getToken,findProgram,chkString,copyArgsTo,openError>
	EXTNEAR	<usageError,envCopy,transParas>
	EXTBYTE	<CMD_PATH>
	EXTSTR	<COM_EXT,EXE_EXT,BAT_EXT,BAS_EXT>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; restartMsg
;
; Displays what EXIT /R is about to do (it's here, rather than with cmdRestart,
; because the core has no room for it).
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
;	cmdRestart (if this module is loaded)
;
DEFPROC	restartMsg
	PRINTF	<"This command will restart the system",13,10>
	ret
ENDPROC	restartMsg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addPath
;
; If the program is COMMAND or V86 (its name includes COMMAND.COM or V86.COM),
; append our PATH$ to its name, ahead of any arguments, the way a SHELL line
; in BDSYS gives a COMMAND one (eg, BD\BIN\COMMAND.COM PATH$="A:\":X),
; since a new session has no environment.
;
; Inputs:
;	BX -> CMDHEAP
;	DX -> the arguments
;	DS:SI -> the program's name
;	ES:DI -> the null after it
;
; Outputs:
;	DX -> the arguments (after any /C or /W that we moved; see below)
;	DI -> the end of the name and any PATH$
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	cmdStartSes (and via ap3a, for a BAT or BAS file)
;
DEFPROC	addPath
	push	dx
	push	di
	mov	dx,offset CMD_PATH+10	; DX -> "COMMAND.COM"
	call	chkString		; is the program COMMAND?
	sbb	cx,cx			; (CX = 0 if so)
	jnc	ap1			; yes
	mov	dx,offset V86_COM
	call	chkString		; or V86?
ap1:	pop	di
	pop	dx			; DX -> the arguments
	jc	ap9			; neither
	jcxz	ap2			; COMMAND
	jmp	short ap4		; V86
;
; COMMAND checks for /C (or /W) only at the start of its tail (see initEnv),
; so one that starts the arguments goes ahead of PATH$ instead (eg, START
; COMMAND /C FIBO.BAS runs COMMAND.COM /C PATH$="A:\BD\BIN":FIBO.BAS).
;
ap2:	mov	si,dx
ap2a:	lodsb
	cmp	al,CHR_SPACE		; skip leading spaces
	je	ap2a
	cmp	al,'/'			; "/C" or "/W" (as initEnv accepts)?
	je	ap3
	cmp	al,[bx].SWITCH_CHAR	; or the switch char?
	jne	ap4
ap3:	lodsb
	or	al,20h
	cmp	al,'c'
	je	ap3b
	cmp	al,'w'
	jne	ap4
ap3b:	cmp	byte ptr [si],CHR_SPACE
	ja	ap4
	mov	dx,si			; DX -> the arguments after the switch
	jmp	short ap3c
ap3a:	mov	al,'C'
ap3c:	xchg	cx,ax			; CL = the switch
	mov	ax,('/' SHL 8) OR ' '
	stosw
	xchg	ax,cx
	stosb				; ' /C'
ap4:	mov	ax,('P' SHL 8) OR ' '
	stosw
	mov	ax,('T' SHL 8) OR 'A'
	stosw
	mov	ax,('$' SHL 8) OR 'H'
	stosw
	mov	ax,('"' SHL 8) OR '='
	stosw				; ' PATH$="'
	lea	si,[bx].PATH_BUF
	lodsb
	cbw
	xchg	cx,ax
	rep	movsb			; PATH$
	mov	ax,(':' SHL 8) OR '"'
	stosw				; '":'
ap9:	ret
ENDPROC	addPath

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdStartSes
;
; Process "START [/A:adapter[,settings]] [/B] program [arguments]" (or START
; alone, which lists the sessions; see below), which runs the program (a COM
; or EXE file, found the way an external command is; see findProgram, or a
; BAT or BAS file, which a new COMMAND runs, as with COMMAND /C) in a
; new session, whose console is a new one on our own console's device (we
; open CON with a descriptor; see chk_devname): for VKD, a full-screen
; console, and for a COM port, another console on the same terminal.  /A:MDA
; or /A:CGA puts it on that video adapter instead (with settings, its columns,
; rows, and border, as for a CON line), and /A:COMn on the terminal on that
; port, if the terminal has a console (see ddcom_open), or else with its
; settings, if any, as the port's first console.  It takes the focus,
; unless /B (background) is given.  Our switches come before the program (any
; after it are its own; see cmdDOS).  Like a session from BDSYS, it
; has its own LDT (see DOS_UTL_LOAD), but its program can end (eg, COMMAND's
; EXIT), which closes the session and its console, and the focus goes back to
; the console that had it.  On success with /B, we display the new session's
; number (eg, for KILL or "> @n").
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;	DS:SI -> program name (in LINEBUF, with length CX)
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (START), startV86 (via st1)
;
DEFPROC	cmdStartSes
	push	bp
	push	si
	push	cx
	sub	sp,A_LEN
	mov	bp,sp			; BP -> /A's value
	mov	byte ptr [bp],0		; (none yet)
;
; Check our switches, which chkSwitches leaves to us, since /A has a value.
; The value is copied to the stack, since finding the program reuses LINEBUF.
;
	mov	dl,1			; DL = the first switch's token #
ss1:	cmp	dl,[bx].CMD_ARG		; any more switches?
	jae	ss5			; no
	call	getToken		; DS:SI -> the switch, CX = its length
	DOSUTIL	STRUPR			; (so the adapter's name is upper-case)
	inc	si			; (skip the switch char)
	lodsw				; AL = its letter, AH = what follows
	cmp	cx,2			; just one letter?
	jne	ss2			; no
	cmp	al,'B'			; /B?
	je	ss4			; yes
	jmp	short ss9		; no, so it's an error
ss2:	cmp	ax,(':' SHL 8) OR 'A'	; /A:?
	jne	ss9			; no
	sub	cx,3			; CX = the value's length
	call	chkAdapter		; copy the value and check it
	jc	ss9
ss4:	inc	dl
	jmp	ss1
ss5:	call	getToken		; DS:SI -> program name, CX = length
	jc	ss6			; no program name
	add	si,cx
	xchg	ax,si			; AX -> the arguments that follow it
	mov	cx,[bp+A_LEN]
	mov	si,[bp+A_LEN+2]		; DS:SI -> program name, CX = length
	mov	dx,bp			; DX -> /A's value
	cmp	byte ptr [bp],0		; is there one?
	jne	ss5a			; yes
	sub	dx,dx			; no
ss5a:	call	st1
	jmp	short ss8
;
; START alone lists the sessions, but switches without a program are an
; error (DL is still the first switch's token # if there were none).
;
ss6:	cmp	dl,1			; any switches?
	jne	ss7			; yes
	call	listSessions
	jmp	short ss8
ss7:	PRINTF	<"No program specified",13,10>
	stc
ss8:	mov	bp,sp
	lea	sp,[bp+A_LEN+4]		; (the flags are unchanged)
	pop	bp
	ret
ss9:	add	sp,A_LEN+4
	pop	bp
	jmp	usageError
;
; There's no program name, so list every session with a program: its number
; (from 1, as used by KILL), its console (as "@" and the number of the session
; that it belongs to, which is the name that output to it uses; eg, "> @2"),
; how much memory it's using (in K), its program ("UNKNOWN" if DOS can't
; tell), and the BASIC program it's running, if any (eg, "COMMAND DONKEY"),
; with "*" before the current session's number.  The columns line up with the
; headings (CDTESTS.BAS relies on where the session numbers are).  This
; is also LIST SESSIONS (see OPTION_TOKENS), so BP is preserved, and carry is
; clear on return.
;
	DEFLBL	listSessions,near
	push	bp
	sub	sp,16
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> buffer for the names
	DOSUTIL	GETCSN			; CL = current session #
	mov	ch,0
	mov	bp,cx
	inc	bp			; BP = current session # (from 1)
	PRINTF	<"Session  Console  Memory  Program",13,10>
	sub	cx,cx			; CX = session # (from 0)
lss1:	DOSUTIL	QRYSCB,1		; AX = PSP, SI:DX = bytes, and names,
					; and BX = its console's session #
	mov	ch,0			; (it returns the session's state)
	inc	cx			; CX = session # (from 1)
	jnc	lss2			; (MOV and INC preserve CF)
	add	sp,16			; no more sessions
	pop	bp
	ret
lss2:	test	ax,ax			; does the session have a program?
	jz	lss1			; no
	add	dx,1023
	adc	si,0			; (round up to the next K)
	push	cx
	mov	cl,10
	shr	dx,cl
	mov	cl,6
	shl	si,cl
	pop	cx
	or	si,dx			; SI = its memory (in K)
	mov	al,' '
	cmp	cx,bp			; is it the current session?
	jne	lss3			; no
	mov	al,'*'			; AL = marker
lss3:	mov	dx,5
	cmp	cl,10			; one digit?
	adc	dx,0			; DX = marker's width (6 if so)
	PRINTF	<"%*c%d       @%-2d%6dK  ">,dx,ax,cx,bx,si
;
; The BASIC program's name, if any (zeros if none), is as it was given (eg,
; LOAD donkey), so it's converted to upper case, like the program names.
;
	lea	si,[di+8]		; SI -> the BASIC program's name
	push	cx
	mov	cx,8
	DOSUTIL	STRUPR
	pop	cx
;
; The names are in our stack segment; unlike PSP-1, that's valid to address in
; protected mode (see scb_query).  The program's is padded with spaces, or if
; it's unknown, it's zeros (which print as nothing).
;
	cmp	byte ptr es:[di],0	; is there a name?
	jne	lss4			; yes
	PRINTF	<"UNKNOWN">
lss4:	PRINTF	<"%.8ls%.8ls",13,10>,di,es,si,es
	jmp	lss1
st0:	pop	dx			; (discard the adapter's name)
	jmp	openError
st1:	push	dx			; DX -> /A's adapter name (0 if none)
	push	ax
	mov	dx,offset COM_EXT
	call	findProgram		; LINEBUF = the program's name
	pop	dx			; DX -> its arguments
	jc	st0
	push	dx
	mov	dx,offset COM_EXT
	call	chkString		; is it a COM file?
	jnc	st1c			; yes
	mov	dx,offset EXE_EXT
	call	chkString		; or an EXE file?
	jnc	st1c			; yes
	mov	dx,offset BAT_EXT
	call	chkString		; a BAT file?
	jnc	st1a			; yes
	mov	dx,offset BAS_EXT
	call	chkString		; or a BAS file?
st1a:	pop	dx
	mov	ax,ERR_INVALID
	jc	st0			; neither
;
; A BAT or BAS file is run by a new COMMAND, as COMMAND /C would run it (eg,
; "START FIBO.BAS" runs C:\BD\BIN\COMMAND.COM /C PATH$="C:\":C:\FIBO.BAS),
; so its name moves to the end of LINEBUF, and COMMAND's path (CMD_PATH, with
; the system drive and path char; see buildEnv) takes its place.
;
	DOSUTIL	STRLEN			; AX = length of the name
	xchg	cx,ax
	inc	cx			; CX = its length with the null
	add	si,cx
	dec	si			; SI -> the null
	lea	di,[bx+EXECDATA-1]	; DI -> the last byte of LINEBUF
	std
	rep	movsb			; move the name to the end of LINEBUF
	cld
	inc	di
	push	di			; save the name's new address
	inc	si			; SI -> LINEBUF
	mov	di,si
	push	dx
	push	si
	mov	ax,DOS_MSC_GETPCH
	int	21h			; DL = path char, DH = system drive
	mov	si,offset CMD_PATH
	call	envCopy			; copy COMMAND's path
	stosb				; and null-terminate it
	pop	si			; SI -> LINEBUF
	mov	[si],dh			; with the system drive
	pop	dx
	pop	cx			; CX -> the BAT or BAS file's name
	jmp	short st2
st1c:	pop	dx
	sub	cx,cx			; CX = 0 (a COM or EXE file)
st2:	DOSUTIL	STRLEN			; AX = length of the name
	mov	di,si
	add	di,ax			; DI -> the null after the name
	push	di
	push	si
	lea	ax,[di+126]		; AX -> the end of the longest tail
	push	ax
	jcxz	st2b			; a COM or EXE file
	push	cx
	call	ap3a			; add /C and PATH$ for the new COMMAND
	pop	si			; SI -> the BAT or BAS file's name
st2a:	lodsb				; and append it
	stosb
	test	al,al
	jnz	st2a
	dec	di			; DI -> its null
	jmp	short st2c
st2b:	call	addPath			; add PATH$ for a new COMMAND
st2c:	mov	si,dx			; SI -> the arguments
	pop	ax
	call	copyArgsTo		; append the arguments
	mov	al,0
	stosb
	pop	si			; DS:SI -> the command line
;
; Open the new console: on our own console's device ("CON:80,25,0,2,1"), or
; with /A, on that video adapter (eg, "VKD:80,25,0,CGA,1", or with settings,
; "VKD:40,12,1,CGA,1" for /A:CGA,40,12,1) or the terminal on that port
; ("COM2:N,,,,1"; see ddcom_open), whose last value, the focus, is 0 instead
; for /B.  Its handle goes to the new session as STDIN, STDOUT, and STDERR
; (along with our AUX and PRN), and then we close our handle for it.
;
	pop	di			; DI -> the end of the name
	pop	ax			; AX -> /A's value (0 if none)
	push	di
	push	si
	push	bx
	xchg	bx,ax			; BX -> the adapter's name, if any
	sub	sp,CON_LEN
	mov	di,sp			; ES:DI -> the console's name
	mov	si,offset CON_NAME	; SI -> "CON:80,25,0,2,1"
	test	bx,bx			; /A?
	jz	st3			; no
	cmp	byte ptr [bx+1],'O'	; a COM port?
	je	st2g			; yes
	mov	si,offset VKD_NAME	; "VKD:80,25,0"
	call	appendName
	lea	si,[bx+4]		; SI -> the settings, if any
	mov	ah,2			; AH = # of commas (in the defaults)
	cmp	byte ptr [si],0		; any settings?
	je	st2f			; no
	sub	di,VKD_DEFS		; yes, so they replace the defaults
	mov	ah,0
st2d:	lodsb
	stosb
	cmp	al,','
	jne	st2e
	inc	ah
st2e:	test	al,al
	jnz	st2d
	dec	di			; DI -> the null
;
; The adapter's name is the 4th value, so it follows the 3rd comma, and the
; values that the settings omit get their defaults (see ddvkd_open).
;
st2f:	mov	al,','
	stosb
	inc	ah
	cmp	ah,3
	jb	st2f
	mov	si,bx
	movsw
	movsb				; the adapter's name
	mov	si,offset CON_NAME+13	; ",1"
	jmp	short st3
st2g:	mov	si,bx
	movsw
	movsw				; the port's name
	mov	si,offset COM_NEW	; ":N,,,,1"
st3:	call	appendName
	TESTSW	<'B'>			; /B?
	jz	st3a			; no
	mov	byte ptr [di-1],'0'	; yes, so it doesn't take the focus
st3a:	mov	dx,sp			; DS:DX -> the console's name
st3b:	mov	ax,DOS_HDL_OPENRW
	int	21h			; AX = handle
	jnc	st3d
;
; A port that has no console yet (ERR_NOFILE) is opened with the settings
; that follow its name, if any, as a CON line would open it (eg, /A's value
; "COM2,9600,N,8,1" becomes "COM2:9600,N,8,1"); a port that has a console
; ignores them, since its terminal is set up already.
;
	cmp	ax,ERR_NOFILE		; no console on the port?
	jne	st3c			; no
	test	bx,bx			; /A?
	jz	st3c			; no
	cmp	byte ptr [bx+1],'O'	; a COM port?
	jne	st3c			; no
	cmp	byte ptr [bx+4],0	; still the end of its name?
	jne	st3c			; no (we tried its settings already)
	cmp	byte ptr [bx+5],0	; with settings after it?
	je	st3c			; no
	mov	byte ptr [bx+4],':'	; yes, so open the port with them
	mov	dx,bx
	jmp	st3b
st3c:	stc				; (the open failed)
st3d:	mov	dx,bx			; DX -> the adapter's name, if any
	mov	si,sp
	lea	sp,[si+CON_LEN]		; (the flags are unchanged)
	pop	bx
	pop	si
	pop	di			; DI -> the end of the name
	jc	st7a			; (eg, no memory for another console)
	push	bx
	push	di
	xchg	bx,ax			; BX = handle
	mov	al,ds:[PSP_PFT][bx]	; AL = its SFH
	push	bx
	sub	sp,size SPB
	mov	di,sp			; ES:DI -> SPB on the stack
	push	ax
	sub	ax,ax
	stosw				; SPB_ENVSEG <- 0
	mov	ax,si
	stosw				; SPB_CMDLINE._OFF
	mov	ax,ds
	stosw				; SPB_CMDLINE._SEG
	pop	ax
	stosb				; SPB_SFHIN
	stosb				; SPB_SFHOUT
	stosb				; SPB_SFHERR
	mov	ax,word ptr ds:[PSP_PFT][STDAUX]
	stosw				; SPB_SFHAUX and SPB_SFHPRN
	mov	bx,sp			; ES:BX -> SPB
	sub	cx,cx			; CH = 0 (no programs follow)
	DOSUTIL	LOAD,1			; load it (into its own LDT)
	jc	st4
	DOSUTIL	START			; start the session (CL)
st4:	lea	sp,[bx + size SPB]
	pop	bx			; BX = handle
	pushf
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close our handle for the console
	pop	ax
	popf
	pop	di			; DI -> the end of the name
	pop	bx			; BX -> CMDHEAP
	jc	st8
;
; Only a background session's number is displayed: otherwise, the new console
; has the focus, so the number would be seen only after the session ends.
;
	TESTSW	<'B'>			; /B?
	jz	st7			; no
	mov	ch,0
	inc	cx			; CX = session # (from 1)
	PRINTF	<"Started session %d",13,10>,cx
st7:	clc
	ret
;
; A failure to open the console on the adapter that /A gave (eg, because it
; isn't present, or the terminal has no console) is reported for the adapter.
;
st7a:	test	dx,dx			; /A?
	jz	st8			; no
	mov	si,dx			; SI -> the adapter's name
	mov	byte ptr [si+4],0	; (without any COM settings)
	jmp	openError
st8:	mov	byte ptr [di],0		; the name alone, for openError
	jmp	openError		; report error AX for program SI
ENDPROC	cmdStartSes

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkAdapter
;
; Copies the value of START's /A to the stack and checks it.  The value is an
; adapter's name (MDA, CGA, or COMn), and after a comma, any settings for its
; console (see st1), so a null replaces whatever ends the name, and the
; settings follow it (an empty string if there are none).
;
; Inputs:
;	DS:SI -> the value, CX = its length
;	BP -> A_LEN bytes for it
;
; Outputs:
;	Carry clear if it's valid, set if not
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	cmdStartSes
;
DEFPROC	chkAdapter
	cmp	cx,A_LEN-2		; is there room for it and 2 nulls?
	ja	cad8			; no
	push	di
	mov	di,bp
	rep	movsb			; copy the value
	sub	ax,ax
	stosw				; and end it with 2 nulls
	pop	di
	lea	si,[bp+3]		; SI -> what follows a 3-letter name
	mov	cx,2
cad1:	lodsb
	cmp	al,','			; a comma
	je	cad2
	test	al,al			; or the end of the value?
	je	cad2			; yes
	loop	cad1			; no, so try a 4-letter name
	jmp	short cad8
cad2:	mov	byte ptr [si-1],0	; end the name
	mov	ax,[bp]			; AX = its first two letters
	loop	cad3			; 3 letters (CX was 2)
	cmp	ax,('O' SHL 8) OR 'C'	; COMn?
	jne	cad8			; no
	mov	ax,[bp+2]		; AL = 'M', AH = n
	cmp	al,'M'
	jne	cad8
	sub	ah,'1'
	cmp	ah,4			; COM1 to COM4?
	jmp	short cad9		; (carry is set if so)
cad3:	cmp	byte ptr [bp+2],'A'	; MDA or CGA?
	jne	cad8
	cmp	ax,('D' SHL 8) OR 'M'
	je	cad4
	cmp	ax,('G' SHL 8) OR 'C'
	jne	cad8
;
; A video console's settings are its columns, rows, and border, so they can
; have at most 2 commas (the values themselves are checked by ddvkd_open).
;
cad4:	mov	ah,0			; AH = # of commas
cad5:	lodsb
	cmp	al,','
	jne	cad6
	inc	ah
cad6:	test	al,al
	jnz	cad5
	cmp	ah,3			; (carry is set if 2 or fewer)
	jmp	short cad9
cad8:	clc
cad9:	cmc
	ret
ENDPROC	chkAdapter

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; appendName
;
; Appends one of our strings to the console's name that cmdStartSes builds.
;
; Inputs:
;	CS:SI -> null-terminated string
;	ES:DI -> where it goes
;
; Outputs:
;	ES:DI -> the null at its end
;
; Modifies:
;	AL, SI, DI
;
; Called by:
;	cmdStartSes
;
DEFPROC	appendName
cat1:	lods	byte ptr cs:[si]
	stosb
	test	al,al
	jnz	cat1
	dec	di
	ret
ENDPROC	appendName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; startV86
;
; When cmdFile can't load a real-mode program in protected mode (ERR_BADMODE),
; and the processor has V86 mode, we run it as "START V86 MSDOS program
; [arguments]" would: in a new session and console, whose V86 machine runs
; MSDOS (for the DOS services that BASIC-DOS doesn't provide), which runs the
; program, and the machine (and so the session) ends when the program does.
; If its STDIN or STDOUT is redirected (eg, to a pipe), which a new console
; would replace, we report the error instead.
;
; Inputs:
;	BP -> CMDHEAP
;	DS:SI -> the program's name (in LINEBUF)
;	CMD_ARGPTR and CMD_ARGLEN -> the name as given (the arguments follow)
;
; Outputs:
;	Carry clear if successful, set if error (reported)
;
; Modifies:
;	Any
;
; Called by:
;	cmdFile (calls it if it was loaded)
;
DEFPROC	startV86
	mov	bx,bp			; BX -> CMDHEAP
	mov	ax,word ptr [bx].SFH_STDIN
	xchg	ax,word ptr ds:[PSP_PFT][STDIN]	; (for openError; see cf8)
	cmp	ax,word ptr [bx].SFH_STDIN	; STDIN or STDOUT redirected?
	jne	sv8			; yes
	call	chkV86			; V86 mode?
	jc	sv8			; no
;
; Switches are parsed only for internal commands, so clear any /B left over
; from one (eg, COPY /B), which would keep the new console from taking the
; focus (see cmdStartSes).
;
	and	byte ptr ds:[PSP_LETTERS],0FDh
;
; V86's arguments are "MSDOS", the program's name, and its arguments, which we
; copy to the stack, since finding V86 reuses LINEBUF.
;
	mov	di,[bx].CMD_ARGPTR
	add	di,[bx].CMD_ARGLEN	; DI -> the arguments
	mov	dx,di
sv1:	mov	al,[di]
	inc	di
	cmp	al,CHR_RETURN		; the end of the arguments?
	ja	sv1			; no
	sub	di,dx			; DI = their length (with the end)
	DOSUTIL	STRLEN			; AX = the name's length
	xchg	cx,ax			; CX = the name's length
	lea	ax,[di+1+6]		; (+1 to round up, +6 for "MSDOS ")
	add	ax,cx
	and	al,0FEh			; AX = length of all three (even)
	mov	bp,sp			; BP = SP to restore
	sub	sp,ax
	xchg	ax,di			; AX = the arguments' length
	mov	di,sp			; ES:DI -> the copy
	push	ax
	mov	ax,('S' SHL 8) OR 'M'
	stosw
	mov	ax,('O' SHL 8) OR 'D'
	stosw
	mov	ax,(' ' SHL 8) OR 'S'
	stosw				; "MSDOS "
	pop	ax
	rep	movsb			; copy the name
	xchg	cx,ax			; CX = the arguments' length
	mov	si,dx
	rep	movsb			; and the arguments
	lea	si,[bx].LINEBUF
	mov	word ptr [si],('8' SHL 8) OR 'V'
	mov	word ptr [si+2],'6'	; DS:SI -> "V86"
	mov	cl,3			; CX = its length
	mov	ax,sp			; AX -> its arguments
	sub	dx,dx			; DX = 0 (no /A)
	call	st1			; START it
	mov	sp,bp
	ret
sv8:	mov	ax,ERR_BADMODE		; report the error after all
	jmp	openError
ENDPROC	startV86

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; v86Hint
;
; After fileError reports a real-mode program that protected mode can't load
; (ERR_BADMODE), add how to run it, if the processor has V86 mode.
;
; Inputs:
;	The error code is in the AX that fileError saved, before its DX
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	openError (calls it if it was loaded)
;
DEFPROC	v86Hint
	push	bp
	mov	bp,sp
	cmp	byte ptr [bp+6],ERR_BADMODE ; a real-mode program?
	pop	bp
	jne	vh9			; no
	call	chkV86			; V86 mode?
	jc	vh9			; no
	PRINTF	<"Run MSDOS first",13,10>
vh9:	ret
ENDPROC	v86Hint

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkV86
;
; Checks whether the processor has V86 mode (the same test that V86.COM
; makes).
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear if so, set if not
;
; Modifies:
;	AX
;
; Called by:
;	startV86, v86Hint
;
DEFPROC	chkV86
	push	cx
	push	di
	push	es
	push	ss
	pop	es
	sub	sp,size SYSINFO
	mov	di,sp			; ES:DI -> SYSINFO (on the stack)
	mov	cl,-1
	DOSUTIL	QRYSCB			; get the system's SYSINFO
	mov	al,es:[di].SI_CPUTYPE
	add	sp,size SYSINFO
	cmp	al,CPUTYPE_80386	; 80386 features (so V86 mode)?
	pop	es
	pop	di
	pop	cx
	ret
ENDPROC	chkV86

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; needTrans
;
; Decides whether a program needs the memory of COMMAND's transient portion
; (see runTransient), which cmdFile discards only then: when memory is low
; (the largest free block is under 128K), or the program is an EXE file whose
; image, minimum allocation, and PSP need more than the largest free block (a
; COM file fits in 64K).  A program that stays resident (eg, a TSR) is
; usually small, so it's rarely where the transient portion goes back.
;
; While other sessions have programs, they could allocate that memory, too,
; and still have it when our program ends, so low memory isn't enough of a
; reason then: cmdFile discards the transient portion only if the program
; can't be loaded otherwise.
;
; Inputs:
;	DS:DX -> program's name
;
; Outputs:
;	Carry set if the program needs the memory
;
; Modifies:
;	AX, CX
;
; Called by:
;	cmdFile
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE
DEFPROC	needTrans
	push	bx
	push	dx
	push	si
	push	es
	mov	bx,0FFFFh
	mov	ah,DOS_MEM_ALLOC
	int	21h			; BX = largest free block (if it fails)
	jc	nt1
	mov	es,ax
	mov	ah,DOS_MEM_FREE
	int	21h			; (a block that big was free)
nt1:	xchg	si,bx			; SI = largest free block
	cmp	si,2000h		; is memory low (under 128K of paras)?
	jae	nt4			; no
	push	dx
	push	si
	push	di
	push	ss
	pop	es
	sub	sp,8
	mov	di,sp			; ES:DI -> buffer (for a name)
	sub	cx,cx			; CL = session #
	mov	bx,cx			; BX = # of sessions with programs
nt2:	DOSUTIL	QRYSCB,0		; AX = PSP of the session's program
	jc	nt3			; no more sessions
	inc	cx
	cmp	ax,1			; carry set if no program
	cmc
	adc	bx,0
	jmp	nt2
nt3:	add	sp,8
	pop	di
	pop	si
	pop	dx
	cmp	bx,2			; are there any others?
	jb	nt9			; no (carry set)
nt4:	mov	ax,DOS_HDL_OPENRO
	int	21h			; open the program
	cmc
	jnc	nt9			; (EXEC will report the error)
	xchg	bx,ax			; BX = handle
	push	ds
	push	ss
	pop	ds
	sub	sp,size EXEHDR
	mov	dx,sp			; DS:DX -> EXEHDR (on the stack)
	mov	cx,size EXEHDR
	mov	ah,DOS_HDL_READ
	int	21h
	pushf
	mov	ah,DOS_HDL_CLOSE
	int	21h
	popf
	mov	bx,sp
	mov	ch,0			; CH = 0 (it doesn't need the memory)
	jc	nt8			; (we can't tell)
	cmp	ax,size EXEHDR		; long enough for an EXE header?
	jb	nt8			; no
	cmp	[bx].EXE_SIG,SIG_EXE	; an EXE file?
	jne	nt8			; no
	mov	ax,[bx].EXE_NBLOCKS
	mov	cl,5
	shl	ax,cl			; (512-byte blocks to paras)
	sub	ax,[bx].EXE_PARASHDR	; AX = paras in its image (about)
	add	ax,[bx].EXE_PARASMIN
	jc	nt7			; (it needs much more than 640K)
	add	ax,size PSP SHR 4
	jc	nt7
	cmp	si,ax			; is that more than the largest block?
	jae	nt8			; no
nt7:	inc	ch			; yes
nt8:	add	sp,size EXEHDR
	pop	ds
	shr	ch,1			; carry set if it needs the memory
nt9:	pop	es
	pop	si
	pop	dx
	pop	bx
	ret
ENDPROC	needTrans

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; retryTrans
;
; When a program couldn't be loaded, decides whether to try again with the
; transient portion discarded: if there wasn't enough memory, the transient
; portion can be discarded, and the program isn't part of a pipeline.
;
; Inputs:
;	CX = error code
;	BP -> CMDHEAP
;
; Outputs:
;	Carry clear to try again, set if not
;
; Modifies:
;	AX
;
; Called by:
;	cmdFile (via callUpper)
;
DEFPROC	retryTrans
	cmp	cx,ERR_NOMEMORY		; not enough memory?
	jne	rtr8			; no
	mov	ax,[bp].HDL_INPIPE
	or	ax,[bp].HDL_OUTPIPE	; a pipeline?
	jnz	rtr8			; yes
	call	transParas
	cmp	ax,1			; carry set if there's nothing to free
	ret
rtr8:	stc
	ret
ENDPROC	retryTrans

;
; For VKD, an adapter of 2 is the adapter of our own console, and it can also
; be named (see ddvkd_open).  A COM port's ":N" asks for a new console on its
; terminal, whose focus value is the 5th (see ddcom_open).  A_LEN is room for
; /A's value (up to 32 characters, and 2 nulls; see cmdStartSes), and CON_LEN
; for the longest console name: "VKD:", the value's settings (up to 28
; characters), up to 3 commas, the adapter's name, ",1", and a null.
;
	DEFSTR	CON_NAME,<"CON:80,25,0,2,1",0>	; (1 takes the focus)
	DEFSTR	VKD_NAME,<"VKD:80,25,0",0>
VKD_DEFS equ	7				; (the length of "80,25,0")
	DEFSTR	COM_NEW,<":N,,,,1",0>
A_LEN	equ	34
CON_LEN	equ	42
	DEFSTR	V86_COM,<"V86.COM",0>

CODE	ENDS

	end
