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
; batNext
;
; Gets the next command of the BAT file that MSDOS is running, if any
; (MSBAT_NEXT), displaying it with the prompt if MSDOS says to (eg, if ECHO
; is on), and asking again if MSDOS ran it itself (eg, SET), so that main
; runs it, as if it had been typed, in INPUTBUF.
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
	ret
bn8:	stc
bn9:	ret
ENDPROC	batNext

CODE	ENDS

	end
