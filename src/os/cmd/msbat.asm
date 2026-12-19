;
; BASIC-DOS Command Processor: DOS Batch Files
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; When MSDOS.COM is running (in real mode, or in a V86 machine), it runs BAT
; files the way DOS's COMMAND does: batStart gives MSDOS a BAT file to run
; (instead of running it as a BASIC-DOS program), and batNext gets each of
; its commands for main to run, as if it had been typed, while MSDOS runs its
; own batch commands (eg, SET, IF, GOTO, and FOR; see MSBAT_START and
; MSBAT_NEXT in devapi.inc).
;
; Before that, at startup, envNext gives main a command for each variable in
; our environment (eg, from CONFIG.BD; see initEnv).
;
; This module is linked after INIT.OBJ, so it's outside COMMAND's core (see
; CMD.LRF): if only the core was loaded, BAT files are always BASIC-DOS
; programs.
;
	DOSFUNC equ 1
	DISKIOCTL equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<printPrompt,writeStrCRLF>
	EXTSTR	<BAT_EXT>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; batStart
;
; Gives MSDOS a BAT file to run (MSBAT_START), unless a program is running
; the file (eg, a BAS program, which runs a BAT file as a BASIC-DOS program),
; or we're in protected mode (where MSDOS never runs).  MSDOS then gives main
; the file's commands (see batNext).
;
; Inputs:
;	BP -> CMDHEAP
;	DX -> the file's extension (eg, BAT_EXT)
;	DS:SI -> the file's full name
;
; Outputs:
;	Carry clear if MSDOS is running the file, set if not
;
; Modifies:
;	AX
;
; Called by:
;	cmdFile
;
DEFPROC	batStart
	cmp	dx,offset BAT_EXT	; a BAT file?
	jne	bs8			; no
	cmp	[bp].CBLKDEF.BDEF_NEXT,0; is a program running?
	jne	bs8			; yes
	cmp	byte ptr ds:[PSP_MODE],PSPMODE_PROT
	je	bs8			; (no MSDOS in protected mode)
	push	dx
	mov	dx,[bp].CMD_ARGPTR	; DS:DX -> the command line
	mov	ax,MSBAT_START
	stc				; (carry stays set without MSDOS)
	int	INT_DOSMULTI
	pop	dx
	ret
bs8:	stc
	ret
ENDPROC	batStart

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; envNext
;
; Gets a command that sets the next variable in our environment as a string
; variable (eg, LIB$="C:\LIB" for LIB=C:\LIB), in LINEBUF, for main to run as
; if it had been typed, and marks the variable as set (its first character
; becomes "="; see initEnv).  Once every variable is set, it frees the
; environment (programs get one of their own; see buildEnv), and gives main
; the startup command (see cmdInit), if any; after that, it goes on to
; batNext.
;
; Inputs:
;	AL = 1 if CTRL-C ended the last command (see ctrlc), or 0
;	BX -> CMDHEAP
;
; Outputs:
;	Carry clear if INPUT_BUF -> a command to run, set if there's none
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	main
;
DEFPROC	envNext
	mov	cx,ds:[PSP_ENVSEG]
	jcxz	batNext			; no variables to set
	push	ax
	push	ss
	pop	es
	lea	si,[bx].LINEBUF
	mov	[bx].INPUT_BUF,si
	lea	di,[si].INP_DATA	; ES:DI -> the command
	push	ds
	mov	ds,cx
	ASSUME	DS:NOTHING
	sub	si,si			; DS:SI -> environment
en1:	lodsb
	cmp	al,'='			; a variable that's set?
	jne	en3			; no
en2:	lodsb				; yes, so skip it
	test	al,al
	jnz	en2
	jmp	en1
en3:	test	al,al			; the end of the environment?
	jz	en6			; yes
	mov	byte ptr [si-1],'='	; mark it as set
;
; The command is the name, "$=" and a quote in place of the "=", the value,
; and a quote and CHR_RETURN, so to fit in LINEBUF (and leave its length
; below 256), at most 249 characters are copied.
;
	mov	cx,249
	mov	dl,'='			; DL = the end of the name
en4:	cmp	al,dl			; the end of the name?
	jne	en5			; no
	mov	ax,('=' SHL 8) OR '$'
	stosw				; yes, so add "$="
	mov	al,'"'			; and a quote
	mov	dl,0			; (the value can have "=")
en5:	stosb
	lodsb
	test	al,al			; the end of the variable?
	loopnz	en4			; no
	pop	ds
	ASSUME	DS:DATA
	mov	ax,(CHR_RETURN SHL 8) OR '"'
	stosw				; end the string and the command
	mov	si,[bx].INPUT_BUF
	xchg	ax,di
	sub	ax,si
	sub	al,3			; AL = length (less INP_MAX, INP_CNT,
	mov	[si].INP_CNT,al		; and CHR_RETURN), and carry clear
	jmp	short en9
en6:	pop	ds
	mov	es,cx
	mov	ah,DOS_MEM_FREE
	int	21h			; free the environment
	push	ss
	pop	es
	sub	ax,ax
	mov	ds:[PSP_ENVSEG],ax
	lea	si,[bx].INPUTBUF
	mov	[bx].INPUT_BUF,si
	cmp	[si].INP_CNT,1		; a startup command? (carry set if not)
en9:	pop	ax
	ret
ENDPROC	envNext

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; batNext
;
; Gets the next command of the BAT file that MSDOS is running, if any
; (MSBAT_NEXT), displaying it with the prompt if MSDOS says to (eg, if ECHO
; is on), and asking again if MSDOS ran it itself (eg, SET), so that main
; runs it, as if it had been typed, in INPUTBUF.
;
; When there's none, and this is COMMAND /W, its command is done, so if our
; exit will close the session (ie, we're its first program, but not a SHELL),
; and with it the console, we wait for a key, so that the last screen can be
; read (as V86 does; see do_exit).
;
; Inputs:
;	AL = 1 if CTRL-C ended the last command (see ctrlc), or 0
;	BX -> CMDHEAP
;
; Outputs:
;	Carry clear if INPUT_BUF -> a command to run, set if there's none
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	envNext
;
DEFPROC	batNext
	cmp	byte ptr ds:[PSP_MODE],PSPMODE_PROT
	je	bn8			; (no MSDOS in protected mode)
	mov	ch,al			; CH = 1 if CTRL-C
bn1:	mov	cl,[bx].EXIT_CODE	; CL = ERRORLEVEL
	push	ss
	pop	es
	lea	di,[bx].INPUTBUF	; ES:DI -> INPBUF
	mov	[di].INP_MAX,size INP_DATA - 1
	mov	ax,MSBAT_NEXT
	stc				; (carry stays set without MSDOS)
	int	INT_DOSMULTI
	jc	bn9			; no command
	test	al,MSBAT_ECHO		; display it?
	jz	bn2			; no
	push	ax
	call	printPrompt
	lea	si,[bx].INPUTBUF.INP_CNT; DS:SI -> its length and characters
	call	writeStrCRLF
	pop	ax
bn2:	mov	ch,0
	test	al,MSBAT_RUN		; a command to run?
	jz	bn1			; no (MSDOS ran it)
	lea	ax,[bx].INPUTBUF
	mov	[bx].INPUT_BUF,ax	; (carry clear)
;
; Like a BASIC program's commands, a batch file's aren't typed (eg, COPY
; doesn't ask before overwriting a file; see askCopy), so set PSP_BASIC, with
; no program name (see setName); main clears it before the next prompt.
;
	mov	al,1
	mov	ds:[PSP_BASIC],al
	mov	byte ptr ds:[PSP_FCB1+1],ch; (CH is zero)
	ret
bn8:
bn9:	test	[bx].CMD_FLAGS,CMD_WAIT
	jz	bn10			; not COMMAND /W
	and	[bx].CMD_FLAGS,NOT CMD_WAIT; (just once, even after a CTRL-C)
	cmp	word ptr ds:[PSP_PARENT],0; are we the first program?
	jne	bn10			; no
	cmp	ds:[PSP_SHELL],0	; a SHELL (see cmdExit)?
	jne	bn10			; yes
	PRINTF	<"Press any key to close this session">
	mov	ah,DOS_TTY_IN
	int	21h			; wait for a key
bn10:	stc
	ret
ENDPROC	batNext

CODE	ENDS

	end
