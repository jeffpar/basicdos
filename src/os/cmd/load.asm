;
; BASIC-DOS Program Loading
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; cmdLoad, which fills the program's text blocks from a file (see edit.asm),
; and two checks that other commands share.  It's separate from edit.asm
; because a running program needs it (see tail.asm).
;
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<allocText,fitText,freeAllText,findProgram,genUpper>
	EXTNEAR	<openInput,readInput,closeInput,openError,setName,loadDisk>
	EXTNEAR	<callUpper,longLine>
	IF DETOK
	EXTNEAR	<loadTokens>
	ENDIF
	EXTSTR	<BAT_EXT,BAS_EXT>
	EXTWORD	<TAIL_END>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdLoad
;
; Opens the specified file and loads it into one or more text blocks.
;
; Inputs:
;	DS:SI -> filespec (with length CX)
;	DX -> one of: BAT_EXT, BAS_EXT, or cmdLoad; or zero if HDL_INPUT is
;	already open (see arcSpec), LINEBUF has the first CX bytes from it,
;	and the filespec is only for setName
;
; Outputs:
;	Carry clear if successful, set if error (the main function doesn't
;	care whether this succeeds, but other callers do); a line that's too
;	long is an error, too, but the rest of the program is still loaded
;
; Modifies:
;	Any except DX
;
; Called by:
;	arcSpec, cmdFile, doChain, mergeFile, runFile, KEYWORD_TOKENS (LOAD)
;
DEFPROC	cmdLoad
	LOCVAR	lineOffset,word		; current line offset
	LOCVAR	lineTerm,byte		; previous line terminator
	LOCVAR	lineErr,byte		; 1 if any line was too long
	LOCVAR	pFileExt,word

	ENTER
	ASSUME	DS:DATA
	mov	[pFileExt],dx
	mov	word ptr [lineErr],0	; (and lineTerm)
	cmp	dx,offset cmdLoad	; called with an ambiguous name?
	jne	lf1a			; no
;
; LOAD with just a drive (eg, "LOAD A: PC DOS") asks PCjs for a disk, which
; loadDisk (not in the core) does, even in a program.
;
	cmp	word ptr [si+1],':'	; is the name just a drive (eg, "A:")?
	jne	lf0			; no
	LEAVE
	mov	dx,offset loadDisk
	jmp	genUpper
;
; TODO: LOAD inside a running BAS or BAT file would replace the running file's
; own text (and code), so for now, it's an error.
;
lf0:	call	chkProgram		; is a program running?
	jc	lf1c			; yes
	mov	dx,offset BAT_EXT	; try .BAT and then .BAS, if necessary,
	call	findProgram		; as running does (see PATH$)
	jc	lf1b

lf1a:	test	dx,dx			; is the file already open?
	jz	lf1d			; yes
	call	openInput		; open the specified file
	sbb	cx,cx			; CX = 0 (carry unchanged)
	jnc	lf1d
lf1b:	call	openError		; report error (AX) opening file (SI)
lf1c:	jmp	lf13

lf1d:	push	cx
	mov	ax,offset setName
	call	callUpper		; record the program's name (if we can)
	call	freeAllText		; free any pre-existing blocks
	call	allocText		; ES:DI -> new text block
	jc	lf4z
;
; For every complete line at DS:SI, determine the line label (if any), and
; then add the label # (2 bytes), line length (1 byte), and line contents
; (not including any leading space or terminating CR/LF) to the text block.
;
; Lines may be terminated by either CR/LF or LF alone.  Either CR or LF ends
; a line, and whenever a line ends with CR, a LINEFEED immediately following
; it is skipped; lineTerm remembers the terminator, in case the LINEFEED isn't
; read until the next readInput.
;
	lea	si,[bx].LINEBUF
	pop	cx			; DS:SI contains CX bytes now

lf3:	jcxz	lf4
	mov	al,[si]
	mov	ah,[lineTerm]
	cmp	ax,(CHR_RETURN SHL 8) OR CHR_LINEFEED
	jne	lf3a			; not a LINEFEED after a CR
	mov	[lineTerm],al
	inc	si			; skip LINEFEED from the previous line
	dec	cx
	jmp	lf3
;
; Check for a signature byte before looking for the end of the line, because
; a tokenized file may have no CR or LF in the first LINEBUF bytes.
;
lf3a:	cmp	al,0FEh			; MSBASIC protected (FEh) files aren't
	IF DETOK			; supported, but tokenized (FFh) files
	jb	lf3b			; are (see loadTokens)
	je	lf4x
	mov	ax,offset loadTokens
	call	callUpper
	jc	lf4x			; it failed (or isn't loaded)
	jmp	short lf4z
	ELSE
	jae	lf4x			; (unless DETOK is zero)
	ENDIF

lf3b:	push	cx
	mov	dx,si			; save SI
lf3c:	lodsb
	cmp	al,CHR_RETURN
	je	lf3d
	cmp	al,CHR_LINEFEED
	je	lf3d
	loop	lf3c
lf3d:	xchg	si,dx			; restore SI; DX is how far we got
	pop	cx
	jne	lf4
	jmp	lf5			; we found the end of a line
;
; The end of the current line is not contained in our buffer, so "slide"
; everything at DS:SI down to LINEBUF, fill in the rest of LINEBUF, and try
; again, until there's nothing more to read, or no room for it (a pipe's reads
; can return only part of a line, and a read of zero bytes would close it).
;
lf4:	push	cx
	lea	ax,[bx].LINEBUF
	push	ax
	push	di
	push	es
	push	ds
	pop	es
	xchg	di,ax
	rep	movsb
	mov	si,di			; DS:SI -> end of the partial line
	pop	es
	pop	di
	pop	cx
	push	cx
	inc	ch			; CX -> end of LINEBUF (ie, + 256)
	sub	cx,si			; CX = room left
	jz	lf4e			; none, so the line is too long
	call	readInput
	pop	si			; DS:SI -> LINEBUF
	pop	cx
	jc	lf4x
	add	cx,ax
	test	ax,ax			; did we read anything?
	jnz	lf3			; yes
	test	cx,cx			; no, so is there a last line?
	jnz	lf4a			; yes
;
; The file has been read, so we shrink its last text block (ES:DI) to fit (see
; fitText).  An edit that needs more room splits it (see insLine).
;
lf4y:	call	fitText
	shr	[lineErr],1		; set carry if any line was too long
lf4z:	jmp	short lf12
lf4x:	PRINTF	<"Invalid file format",13,10>

lf11:	call	freeAllText
	stc

lf12:	pushf
	call	closeInput
	popf

lf13:	mov	dx,[pFileExt]		; restore DX for cmdFile calls
	LEAVE
	ret
;
; Everything left, up to any CTRLZ (which marks the end of some text files),
; is the last line, so add the LINEFEED that it's missing.
;
lf4a:	push	si
lf4b:	lodsb
	cmp	al,CHR_CTRLZ
	loopne	lf4b
	jne	lf4c
	dec	si			; SI -> CTRLZ
lf4c:	mov	byte ptr [si],CHR_LINEFEED
	mov	cx,si
	pop	si
	sub	cx,si			; was there only a CTRLZ?
	jz	lf4y			; yes (carry clear)
	inc	cx
lf4d:	jmp	lf3
;
; The line is too long, so longLine (not in the core) reports it, and replaces
; the rest of it with a terminator.
;
lf4e:	pop	si
	pop	cx
	mov	ax,offset longLine
	call	callUpper
	jc	lf4x
	or	[lineErr],al
	jmp	lf4d
;
; We found the end of another line starting at DS:SI and ending at DX.
;
lf5:	mov	[lineOffset],si
	push	dx
	DOSUTIL	ATOI32D			; DS:SI -> decimal string
	ASSERT	Z,<test dx,dx>		; DX:AX is the result but keep only AX
	pop	dx
	jc	lf5b			; no label #
;
; Digits followed by a backslash start a path (eg, 386\HELLO runs HELLO in a
; folder named 386), not a label #.
;
	cmp	byte ptr [si],'\'
	jne	lf6			; we found a label #
;
; There's no label #, so keep any leading whitespace (which ATOI32D skipped),
; so that SAVE and LIST show the line as it was.
;
lf5b:	sub	ax,ax			; AX = label # (none)
	mov	si,[lineOffset]
	jmp	short lf7
lf5c:	jmp	short lf11		; (for a jump that's out of range)
;
; We've extracted the label #; skip over one intervening space.
;
lf6:	cmp	byte ptr [si],CHR_SPACE
	jne	lf7
	inc	si

lf7:	push	ax			; save the label #
	dec	dx			; back up to the line terminator
	sub	dx,si			; DX = # of chars on line (may be zero)
	cmp	[pFileExt],offset BAS_EXT
	jne	lf7a			; not a BAS file being run
	call	leanLine
;
; Is there room for DX more bytes at ES:DI?
;
lf7a:	mov	ax,di
	add	ax,dx
	add	ax,3
	cmp	ax,es:[BLK_SIZE]	; overflows the current text block?
	jbe	lf8			; no
;
; No, there's not enough room, so allocate another text block.
;
	push	cx
	push	si
	call	allocText		; ES:DI -> new text block
	pop	si
	pop	cx
	jc	lf5c			; unable to allocate enough memory

lf8:	pop	ax			; AX = label #
	stosw
	xchg	ax,dx			; AX = length
	stosb
	push	cx
	xchg	cx,ax
	rep	movsb
	mov	es:[BLK_FREE],di
	pop	cx
;
; Consume the line and its terminator, and go back for more.
;
	lodsb
	mov	[lineTerm],al		; remember terminator (CR or LF)
	sub	cx,si
	add	cx,[lineOffset]
	jmp	lf3
ENDPROC	cmdLoad

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; leanLine
;
; On a 64K machine (see TAIL_END), skips a line's indentation and, if that's
; all the line has, its comment, so that a BAS file that's being run leaves
; more memory for its code and data.  A skipped comment is still a line, but
; an empty one, so that LINE_NUM is still correct.
;
; If we skip anything, we mark the first text block, so that SAVE won't
; replace the file with what's loaded (see cmdSave).
;
; Inputs:
;	BX -> CMDHEAP
;	DS:SI -> line (followed by its terminator)
;	DX = length of line
;
; Outputs:
;	DS:SI and DX updated
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	cmdLoad
;
DEFPROC	leanLine
	cmp	cs:[TAIL_END],0
	je	ll9
	push	si
ll1:	test	dx,dx			; is there anything left?
	jz	ll8			; no
	mov	ax,[si]
	cmp	al,CHR_SPACE
	ja	ll2
	inc	si			; skip whitespace
	dec	dx
	jmp	ll1
ll2:	cmp	al,CHR_SQUOTE
	je	ll3			; it's a comment
	and	ax,not 2020h
	cmp	ax,'ER'
	jne	ll8
	mov	ax,[si+2]		; (at worst, AH is the terminator)
	and	al,not 20h
	cmp	al,'M'
	jne	ll8
	cmp	ah,CHR_SPACE		; is the keyword REM?
	ja	ll8			; no (eg, REMARK$)
ll3:	add	si,dx
	sub	dx,dx
ll8:	pop	ax
	cmp	ax,si			; did we skip anything?
	je	ll9			; no
	push	es
	mov	es,[bx].TBLKDEF.BDEF_NEXT
	mov	es:[BLK_PAD],1
	pop	es
ll9:	ret
ENDPROC	leanLine

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; usageError
;
; Reports a usage error in a command's arguments, by setting EXIT_CODE to
; ERR_USAGE, so that parseDOS displays the command's usage once the command
; line's redirections are undone (see cmdUsage).
;
; Inputs:
;	None
;
; Outputs:
;	Carry set
;
; Modifies:
;	None
;
; Called by:
;	chkSwitches, cmdDelete, cmdKill, cmdList, cmdRen, cmdRestart,
;	cmdStartSes, cmdType, dirOpts, getRange
;
DEFPROC	usageError
	push	bx
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].EXIT_CODE,ERR_USAGE
	pop	bx
	stc
	ret
ENDPROC	usageError

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkProgram
;
; Used by commands that can't be used while a program is running.
;
; Inputs:
;	BX -> CMDHEAP
;
; Outputs:
;	Carry set if a program is running (and a message was printed)
;
; Modifies:
;	AX
;
; Called by:
;	cmdAuto, cmdDelete, cmdEdit, cmdLoad, cmdMerge, cmdNew
;
DEFPROC	chkProgram
	cmp	[bx].CBLKDEF.BDEF_NEXT,0; is a program running?
	je	cp9			; no (carry clear)
	PRINTF	<"Not allowed in a program",13,10>
	stc
cp9:	ret
ENDPROC	chkProgram

CODE	ENDS

	end
