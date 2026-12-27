;
; BASIC-DOS COPY Command Options
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The parts of COPY that aren't in COMMAND's core: asking before a typed COPY
; overwrites a file (unless /Y was specified), /S (subdirectories), and copying
; from and to archives (which ARCHIVE.COM reads and writes; see arcSpec, which
; DIR, TYPE, and LOAD use, too).
; This module is linked after INIT.OBJ (see CMD.LRF), so if only the core was
; loaded, copyOpen overwrites files without asking, cmdType reaches copySubs
; through genUpper, which reports "Not enough memory", and a path that goes
; into an archive is just one that doesn't exist.
;
	DOSFFB equ 1
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<chkDir,chkProgram,chkStrVar,closeInput,cmdCopy,cmdDir,cmdFile>
	EXTNEAR	<cmdLoad,cmdType,copySelf,copyWild,fileError,getToken>
	EXTNEAR	<openError,openOutput,openPipe,printCRLF,readInput,scanSpec>
	EXTNEAR	<waitPipes,walkFiles>
	EXTBYTE	<VERB_MD>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

;
; The input filespec is in the second half of LINEBUF (see cmdType).
;
COPY_INPUT	equ	LINEBUF + 128
COPY_MAXIN	equ	80 - size FFB_NAME ; longest directory walkFiles allows
;
; copyTree's stack frame: the ends of the input and output directories (in
; LINEBUF), and the FFB of its search for subdirectories.
;
CT_INPUT	equ	0
CT_OUTPUT	equ	2
CT_FFB		equ	4
CT_SIZE		equ	(size FFB + 1) AND NOT 1
;
; arcSpec's command line: "ARCHIVE ", "/Y ", the command's name (at most 4
; characters) and a space, its arguments (copyArgs allows no more than 126
; characters after a program's name), and a null.
;
ARC_MAX		equ	126
ARC_SIZE	equ	(8 + 3 + 5 + ARC_MAX + 1 + 1) AND NOT 1

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; askCopy
;
; If the output file exists, ask whether to overwrite it, until Y, N, or A
; (all) is entered, and then open it (see openOutput).  N skips the file: it
; closes the input and returns to our caller's caller, as if the file had been
; copied.  A sets the /Y switch, so the command doesn't ask again.
;
; Like DOS, only a command that was typed asks, not one in a program (see
; PSP_BASIC), a DOS batch file (see batNext), or COMMAND /C (eg, from MAKE).
; We don't ask about a file that can't be opened for writing, either, such as
; the input file, since openOutput will report that.
;
; Inputs:
;	BX -> CMDHEAP
;	SS:SI -> output filename
;	The stack contains copyOpen's return address, and then its caller's
;
; Outputs:
;	See openOutput
;
; Modifies:
;	AX, DX
;
; Called by:
;	copyOpen
;
DEFPROC	askCopy
	TESTSW	<'Y'>			; /Y?
	jnz	ac9			; yes
	cmp	ds:[PSP_BASIC],0	; is a program running?
	jne	ac9			; yes
	test	[bx].CMD_FLAGS,CMD_SINGLE
	jnz	ac9			; COMMAND /C
	mov	dx,si
	push	cx
	mov	ax,DOS_DSK_GETATTR
	int	21h
	pop	cx
	jc	ac9			; no such file (or it's a device)
	mov	ax,DOS_HDL_OPENWO
	int	21h
	jc	ac9			; it can't be overwritten
	push	bx
	xchg	bx,ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	bx
ac1:	PRINTF	<"Overwrite %s (Y/N/A)? ">,si
	mov	ax,2			; INP_MAX is 1 char (plus CR)
	push	ax
	push	ax
	mov	dx,sp			; DS:DX -> input buffer
	mov	ah,DOS_TTY_INPUT
	int	21h
	call	printCRLF
	pop	ax
	pop	ax			; AL = INP_DATA
	and	al,0DFh			; upper-case the response
	cmp	al,'Y'
	je	ac9
	cmp	al,'A'
	je	ac8
	cmp	al,'N'
	jne	ac1			; none of those, so ask again
	pop	ax			; discard copyOpen's return address
	jmp	closeInput		; (if we opened it)
ac8:	or	byte ptr ds:[PSP_LETTERS+3],1 SHL ('Y'-'Q'-8)
ac9:	jmp	openOutput
ENDPROC	askCopy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; arcSpec
;
; Check whether the filespec of DIR, TYPE, or LOAD, or COPY's input, goes into
; an archive (or in other words, through a file: eg, "FOO.ZIP\",
; "FOO.ZIP\*.TXT", or "FOO.ZIP\SRC\*.ASM"), or whether COPY's output does (and
; there, a ZIP or ARC file that doesn't exist yet counts, too: eg, "NEW.ZIP\").
; If so, run ARCHIVE.COM with the command we were given (eg, "DIR FOO.ZIP\ /S"
; runs "ARCHIVE DIR FOO.ZIP\ /S"), which does the rest; if it's a COPY that
; isn't supposed to ask before overwriting a file (see askCopy), then add /Y to
; it.
;
; For LOAD (eg, "LOAD FOO.ZIP\BAR.BAS"), ARCHIVE runs in another session, as it
; would in a pipeline, and cmdLoad loads the program from its pipe.  If ARCHIVE
; reports an error instead, there's nothing in the pipe, and then the program
; that's already loaded isn't affected.
;
; We know only that it's a file; ARCHIVE checks that it's an archive.  It also
; checks the arguments, and if they're invalid, its exit code is ERR_USAGE, so
; parseDOS displays the usage of that command, not ARCHIVE.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF (the command, which ends with a CR or a null)
;	DS:SI -> filespec in LINEBUF, with length CX
;	The address of the command's handler is on the stack
;
; Outputs:
;	If it's not an archive, nothing; otherwise, we return to cmdDOS's
;	caller instead (see cmdFile)
;
; Modifies:
;	AX, DX (or any, if it's an archive)
;
; Called by:
;	cmdDOS (calls it if it was loaded)
;
DEFPROC	arcSpec
	pop	ax
	pop	dx			; DX = the command's handler
	push	dx
	push	ax
	cmp	dx,offset cmdDir
	je	as0
	cmp	dx,offset cmdType
	je	as0
	cmp	dx,offset cmdLoad
	je	as0
	cmp	dx,offset cmdCopy
	jne	as9
as0:	push	cx
	push	si
	push	di
	push	dx
	mov	di,si			; DI -> filespec
	mov	al,'+'			; is it a list of files to concatenate?
	repne	scasb
	je	as8			; yes
	mov	di,si
	sub	ax,ax			; (no new archives)
	call	chkPath
	jc	as0c			; it doesn't go into an archive
as0x:	jmp	as1a
as0c:	pop	dx
	push	dx
	cmp	dx,offset cmdCopy
	jne	as8
;
; Find COPY's output, the next argument that isn't a switch (as cmdCopy does),
; and check a copy of it, in the half of LINEBUF that cmdCopy uses next.
;
	lea	di,[bx].TOKENBUF
	mov	dl,[bx].CMD_ARG
as0a:	inc	dx
	call	getToken
	jc	as8			; there's no output
	mov	al,[si]
	cmp	al,[bx].SWITCH_CHAR
	je	as0a
	call	chkStrVar		; DS:SI -> its value, CX = length
	jc	as8			; it's empty
	mov	ax,127			; (so that the copy and its null fit)
	cmp	cx,ax
	jbe	as0b
	xchg	cx,ax
as0b:	lea	di,[bx].COPY_INPUT
	push	cx
	push	di
	rep	movsb
	push	ss
	pop	ds
	mov	[di],cl
	pop	si
	pop	cx
	DOSUTIL	STRUPR
	mov	di,si
	mov	al,1			; (new archives too)
	call	chkPath
	jnc	as0x			; it goes into an archive
as8:	pop	dx
	pop	di
	pop	si
	pop	cx
as9:	ret
;
; chkPath: carry is clear if a path char in the filespec at DI follows a file,
; or if AL is nonzero, a ZIP or ARC file that doesn't exist (modifies AX, CX,
; DX, and SI).
;
chkPath:
	push	bp
	xchg	bp,ax			; BP = nonzero for new archives
	mov	si,di
cp1:	lodsb
	test	al,al			; the end?
	stc
	jz	cp9			; yes
	cmp	al,[bx].PATH_CHAR
	jne	cp1
	mov	byte ptr [si-1],0
	mov	dx,di			; DS:DX -> everything before it
	mov	ax,DOS_DSK_GETATTR
	int	21h			; CX = attributes, if it exists
	mov	al,[bx].PATH_CHAR	; (MOVs don't change the carry)
	mov	[si-1],al
	jnc	cp3
	test	bp,bp			; are new archives allowed?
	jz	cp1			; no (eg, it's a drive, or nothing)
	lea	ax,[si-5]
	cmp	ax,di			; is there room for an extension?
	jb	cp1			; no
	xchg	si,ax
	cmp	byte ptr [si],'.'	; does it end with ".ZIP" or ".ARC"?
	mov	cx,[si+1]
	mov	dl,[si+3]
	xchg	si,ax
	jne	cp1			; no
	cmp	cx,'Z' OR ('I' SHL 8)
	jne	cp2
	cmp	dl,'P'
	je	cp8			; yes
cp2:	cmp	cx,'A' OR ('R' SHL 8)
	jne	cp1
	cmp	dl,'C'
	jne	cp1
	jmp	short cp8		; yes
cp3:	test	cl,10h			; DIRATTR_SUBDIR?
	jnz	cp1			; yes
cp8:	clc
cp9:	pop	bp
	ret
as1a:	add	sp,10			; discard everything we pushed,
	pop	ax			; our return address, and the handler
	cmp	ax,offset cmdLoad
	jne	as1b
	call	chkProgram		; is a program running?
	jc	as9			; yes, so it's an error
	mov	ax,offset cmdLoad
as1b:	mov	dl,0			; DL = 0 (no /Y)
	TESTSW	<'Y'>			; /Y?
	jnz	as2			; yes
	cmp	ax,offset cmdCopy
	jne	as3			; (the others don't have one)
	cmp	ds:[PSP_BASIC],0	; is a program running?
	jne	as2			; yes
	test	[bx].CMD_FLAGS,CMD_SINGLE ; COMMAND /C?
	jz	as3			; no
as2:	inc	dx			; DL = 1 (/Y)
as3:	push	bp
	xchg	bp,ax			; BP = the command's handler
	sub	sp,ARC_SIZE
	mov	di,sp
	mov	ax,'A' OR ('R' SHL 8)
	stosw
	mov	ax,'C' OR ('H' SHL 8)
	stosw
	mov	ax,'I' OR ('V' SHL 8)
	stosw
	mov	ax,'E' OR (' ' SHL 8)
	stosw
	test	dl,dl			; /Y?
	jz	as4			; no
	mov	al,[bx].SWITCH_CHAR
	mov	ah,'Y'
	stosw
	mov	al,' '
	stosb
as4:	mov	si,[bx].TOKENBUF.TOK_DATA[0].TOKLET_OFF
	mov	ch,0
	mov	cl,[bx].TOKENBUF.TOK_DATA[0].TOKLET_LEN
	rep	movsb			; copy the command's name, separately,
	mov	al,' '			; since a path char can follow it
	stosb
	mov	cl,ARC_MAX
	cmp	bp,offset cmdLoad
	jne	as5
	lea	si,[bx].LINEBUF		; (LOAD's argument is the filespec)
as5:	lodsb
	cmp	al,CHR_RETURN		; the end?
	jbe	as7			; yes
	cmp	al,'/'			; a switch right after a name?
	jne	as6			; (no other switch char can be)
	cmp	al,[bx].SWITCH_CHAR
	jne	as6			; no
	mov	byte ptr [di],' '	; separate them, in case the name is a
	inc	di			; string variable (see copyArgs)
	dec	cx
	jz	as7
as6:	stosb
	loop	as5
as7:	mov	al,0
	stosb
	mov	si,sp			; SI -> "ARCHIVE"
	mov	cx,7
	lea	di,[bx].TOKENBUF
	mov	[bx].CMD_ARG,ch		; it's the first command, so cmdFile
	cmp	bp,offset cmdLoad	; waits for it (unless it's LOAD)
	je	as11
	call	cmdFile
as10:	mov	si,sp
	lea	sp,[si+ARC_SIZE]	; (carry unchanged)
	pop	bp
	ret
;
; Since it's not the first command, cmdFile starts ARCHIVE in another session,
; with HDL_OUTFILE as its STDOUT.  If LOAD is in a pipeline itself (eg, "LOAD
; FOO.ZIP\BAR.BAS | MORE"), PIPE_SCB has its sessions, which are waiting for us
; (and parseDOS saved it), so we have to forget them.
;
as11:	call	openPipe		; AX = handle
	jc	as10			; (the error was reported)
	xchg	bp,ax			; BP = handle
	mov	[bx].HDL_OUTFILE,bp
	mov	[bx].PIPE_SCB.LW,0
	mov	[bx].PIPE_SCB.HW,0
	inc	[bx].CMD_ARG
	call	cmdFile
	jc	as10			; (the error was reported)
	mov	bx,ds:[PSP_HEAP]
	mov	[bx].HDL_INPUT,bp
	call	as15			; wait for something to load
	jc	as12
	push	bx
	push	ax
	mov	bx,bp
	mov	ah,DOS_HDL_DUP
	int	21h			; AX = a handle for cmdLoad to close
	pop	cx			; CX = number of bytes read
	pop	bx
	jc	as12
	mov	[bx].HDL_INPUT,ax
	mov	si,sp			; SI -> "ARCHIVE LOAD filespec"
	sub	dx,dx			; DX = 0 (it's already open)
	call	cmdLoad
;
; ARCHIVE can't end until everything it writes has been read, and cmdLoad reads
; only as much as it needs (eg, not what follows a tokenized program).
; cleanUpTo closes our own handle.
;
as12:	pushf
	mov	bx,ds:[PSP_HEAP]
	mov	[bx].HDL_INPUT,bp
as13:	call	as15
	jnc	as13
	call	waitPipes
	popf
	jmp	as10
;
; Read as much as we can into LINEBUF: AX = number of bytes, or carry is set if
; there's nothing left (modifies CX, DX, and SI).
;
as15:	lea	si,[bx].LINEBUF
	mov	cx,size LINEBUF
	call	readInput
	jc	as16
	cmp	ax,1			; (carry set if AX is 0)
as16:	ret
ENDPROC	arcSpec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copySubs
;
; For /S, copy the files matching the input filespec (or all the files, if it's
; a directory), and those in every subdirectory, to the same directories of the
; output directory, which is created if it doesn't exist.
;
; A directory's first cluster is FFB_DIRCLN, and the first word of
; FFB_RESERVED, which only BASDOS32 (whose cluster numbers are 32 bits) sets,
; so we zero that word in each FFB first.
;
; Inputs:
;	BX -> CMDHEAP
;	SS:SI -> input filespec (COPY_INPUT)
;	LINEBUF contains the output filespec
;	CX -> end of LINEBUF's directory, or 0 if it isn't a directory (yet)
;
; Outputs:
;	Carry clear if successful; otherwise, carry set (the error was
;	reported)
;
; Modifies:
;	Any
;
; Called by:
;	cmdType (through genUpper)
;
DEFPROC	copySubs
	LOCVAR	cpClus,dword		; output directory (1st cluster)
	LOCVAR	cpIn,word		; end of the input directory
	LOCVAR	cpOut,word		; end of the output directory
	LOCVAR	cpPat,byte,14		; last component of the input filespec
	LOCVAR	cpDrive,byte		; output directory's drive #
	LOCVAR	cpFound,byte		; non-zero if any file matched
	ENTER
	mov	[cpOut],cx
	mov	[cpFound],0
	mov	word ptr ds:[PSP_DTA].FFB_RESERVED,0
	call	endName			; DI -> end of the input filespec
	lea	ax,[bx].COPY_INPUT + 80
	cmp	ax,di			; is there room for chkDir to use?
	mov	ax,ERR_NOPATH
	jae	cs1a			; yes
	jmp	cs8			; no
cs1a:	call	chkDir			; is the input a directory?
	jc	cs1			; no
	call	putAll			; yes, so copy "*.*"
cs1:	call	scanSpec		; DI -> last component
	mov	[cpIn],di
	push	di
	mov	si,di
	lea	di,[cpPat]
	mov	cx,13			; (8 + 3 characters, a period, and 0)
	rep	movsb
	mov	[cpPat+13],cl		; (in case the component was longer)
	pop	di
	lea	dx,[bx].COPY_INPUT
	call	findAll			; does the input directory exist?
	jnc	cs2			; yes
	push	ax
	call	putPat			; no, so restore the filespec
	pop	ax
	jmp	cs8
cs2:	mov	cx,ds:[PSP_DTA].FFB_DIRCLN
	mov	[cpClus].LW,cx
	mov	cx,word ptr ds:[PSP_DTA].FFB_RESERVED
	mov	[cpClus].HW,cx
	mov	cl,ds:[PSP_DTA].FFB_DRIVE
	mov	[cpDrive],cl
	lea	si,[bx].LINEBUF		; SI -> output filespec
	mov	di,[cpOut]		; DI -> end of the output directory
	test	di,di			; does it exist?
	jnz	cs3			; yes
	mov	dx,si
	mov	ah,DOS_DSK_MKDIR
	int	21h			; no, so create it
	jc	cs7
	call	endName
	mov	al,[bx].PATH_CHAR
	stosb				; and append the path char
cs3:	mov	[cpOut],di
	mov	dx,si
	call	findAll			; find the output directory's cluster
	mov	byte ptr [di],0		; (and restore its filespec)
	mov	cx,ds:[PSP_DTA].FFB_DIRCLN
	mov	dl,ds:[PSP_DTA].FFB_DRIVE
	jnc	cs4
	cmp	ax,ERR_NOFILE		; is it an empty root directory?
	jne	cs9			; no
	mov	dl,0FFh			; yes (and it can't be a subdirectory)
cs4:	mov	si,word ptr ds:[PSP_DTA].FFB_RESERVED
	cmp	dl,[cpDrive]
	jne	cs5
	cmp	cx,[cpClus].LW		; is it the input directory?
	jne	cs5			; no
	cmp	si,[cpClus].HW
	je	cs10			; yes
cs5:	mov	[cpDrive],dl
	mov	[cpClus].LW,cx
	mov	[cpClus].HW,si
	mov	cx,di			; CX -> end of the output directory
	mov	di,[cpIn]		; DI -> end of the input directory
	call	copyTree
	jc	cs6
	cmp	[cpFound],1		; did anything match?
	jae	cs12			; yes (and carry is clear)
	mov	di,[cpIn]
	call	putPat			; no, so restore the filespec
	mov	ax,ERR_NOFILE
cs6:	test	ax,ax			; was the error already reported?
	stc
	jz	cs12			; yes
cs8:	lea	si,[bx].COPY_INPUT	; no, so report it now
cs9:	call	openError
	jmp	short cs12
cs7:	mov	dx,offset VERB_MD
	call	fileError
	jmp	short cs12
cs10:	call	copySelf
cs12:	LEAVE
	ret
ENDPROC	copySubs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copyTree
;
; Copy the files in a directory that match cpPat, and then do the same for
; each of its subdirectories (recursively), except for the output directory,
; if that's one of them.  An output subdirectory is created if there's a file
; to copy to it (or to a subdirectory of it), or if every file is being copied
; ("*.*").  Like COPY without /S, only normal files are copied (not hidden or
; system files), and the same goes for directories.
;
; Every level saves its FFB on the stack, which must also have room left for
; copying a file.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> end of the input directory (in COPY_INPUT)
;	CX -> end of the output directory (in LINEBUF, null-terminated)
;	BP -> copySubs' frame
;
; Outputs:
;	Carry set on error (AX = error code, or 0 if it was reported)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	copySubs, copyTree
;
DEFPROC	copyTree
	lea	ax,[bx].STACK + GOSUB_MIN
	cmp	ax,sp			; is there enough stack left?
	mov	ax,ERR_NOMEMORY
	jae	ct1			; no
	lea	ax,[bx].COPY_INPUT + COPY_MAXIN
	cmp	ax,di			; is the input path too long for
	jb	ct0			; walkFiles?  yes
	lea	ax,[bx].COPY_INPUT - 14
	cmp	ax,cx			; is there room for an output name?
	jae	ct2			; yes
ct0:	mov	ax,ERR_NOPATH
ct1:	stc
	ret
ct2:	sub	sp,CT_SIZE
	push	cx
	push	di
	mov	dx,sp
	add	dx,CT_FFB
	call	setDTA
	mov	si,dx
	mov	word ptr [si].FFB_RESERVED,0
	lea	dx,[bx].COPY_INPUT
	call	findAll
	mov	si,sp
	jnc	ct3
	cmp	ax,ERR_NOFILE		; is it empty? (carry clear if so)
	je	ct4a
	stc
ct4a:	jmp	ct9
ct3:	mov	al,[si+CT_FFB].FFB_DRIVE
	cmp	al,[cpDrive]
	jne	ct4
	mov	ax,[si+CT_FFB].FFB_DIRCLN
	cmp	ax,[cpClus].LW		; is it the output directory?
	jne	ct4			; no
	mov	ax,word ptr [si+CT_FFB].FFB_RESERVED
	cmp	ax,[cpClus].HW
	je	ct4a			; yes (and carry is clear)
;
; See if any files match before creating the output directory.
;
ct4:	mov	dx,PSP_DTA
	call	setDTA
	call	putPat			; (CX = 0, for normal files)
	lea	dx,[bx].COPY_INPUT
	mov	ah,DOS_DSK_FFIRST
	int	21h
	jnc	ct5
	cmp	ax,ERR_NOFILE
	stc
	jne	ct9
	cmp	word ptr [cpPat],'*' OR ('.' SHL 8)
	jne	ct6
	cmp	word ptr [cpPat+2],'*'
	jne	ct6
ct5:	mov	[cpFound],1
	call	makeDirs
	jc	ct9
	mov	si,sp
	mov	di,[si+CT_INPUT]
	mov	cx,[si+CT_OUTPUT]
	lea	si,[bx].COPY_INPUT
	mov	dx,offset copyWild
	call	walkFiles		; copy all the matching files
	jnc	ct6
	cmp	ax,ERR_NOFILE		; (none, if every file is being copied)
	stc
	jne	ct9
;
; Check the next entry (the first one has already been found).
;
ct6:	mov	si,sp
	test	[si+CT_FFB].FFB_ATTR,10h; DIRATTR_SUBDIR?
	jz	ct8			; no
	lea	dx,[si+CT_FFB].FFB_NAME	; DX -> its name
	cmp	[si+CT_FFB].FFB_NAME,'.'
	je	ct8			; it's "." or ".."
	mov	di,[si+CT_OUTPUT]
	call	addDir			; append it to the output directory
	mov	cx,di
	mov	si,sp
	mov	di,[si+CT_INPUT]
	call	addDir			; and to the input directory
	call	copyTree
	jc	ct9
	mov	si,sp
	mov	di,[si+CT_OUTPUT]
	mov	byte ptr [di],0		; restore the output directory
ct8:	mov	dx,sp
	add	dx,CT_FFB
	call	setDTA
	mov	ah,DOS_DSK_FNEXT
	int	21h
	jnc	ct6
	clc
ct9:	pushf
	push	ax
	mov	dx,PSP_DTA
	call	setDTA			; restore the DTA
	pop	ax
	popf
	mov	si,sp
	lea	sp,[si+CT_FFB+CT_SIZE]	; (carry unchanged)
	ret
ENDPROC	copyTree

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; makeDirs
;
; Create each directory in LINEBUF after cpOut that doesn't exist.
;
; Inputs:
;	BX -> CMDHEAP
;	BP -> copySubs' frame
;
; Outputs:
;	Carry clear if successful; otherwise, carry set and AX = 0 (the error
;	was reported)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	copyTree
;
DEFPROC	makeDirs
	mov	si,[cpOut]
mk1:	lodsb
	test	al,al			; the end? (carry clear)
	jz	mk9			; yes
	cmp	al,[bx].PATH_CHAR
	jne	mk1
	mov	byte ptr [si-1],0
	lea	dx,[bx].LINEBUF
	mov	ah,DOS_DSK_MKDIR
	int	21h
	jnc	mk2
	push	ax
	mov	ax,DOS_DSK_GETATTR
	int	21h			; does it already exist?
	pop	ax
	jc	mk8			; no
mk2:	mov	al,[bx].PATH_CHAR
	mov	[si-1],al
	jmp	mk1
mk8:	mov	si,dx
	mov	dx,offset VERB_MD
	call	fileError
	sub	ax,ax			; AX = 0 (the error was reported)
	stc
mk9:	ret
ENDPROC	makeDirs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findAll
;
; Append "*.*" to a directory (putAll), and find the first match, including
; subdirectories (only an empty root directory has none).
;
; Inputs:
;	DX -> directory
;	DI -> end of the directory
;
; Outputs:
;	Carry clear if the DTA has the first match; otherwise, carry set (AX =
;	error code)
;
; Modifies:
;	AX, CX
;
; Called by:
;	copySubs (also putAll), copyTree
;
DEFPROC	findAll
	call	putAll
	mov	cx,10h			; DIRATTR_SUBDIR
	mov	ah,DOS_DSK_FFIRST
	int	21h
	ret
	DEFLBL	putAll,near
	mov	word ptr [di],'*' OR ('.' SHL 8)
	mov	word ptr [di+2],'*'
	ret
ENDPROC	findAll

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; putPat
;
; Append cpPat to a directory.
;
; Inputs:
;	DI -> end of the directory
;	BP -> copySubs' frame
;
; Outputs:
;	CX = 0
;
; Modifies:
;	CX, SI
;
; Called by:
;	copySubs, copyTree
;
DEFPROC	putPat
	push	di
	lea	si,[cpPat]
	mov	cx,14
	rep	movsb
	pop	di
	ret
ENDPROC	putPat

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addDir
;
; Append a subdirectory's name and the path char to a directory, or
; (endName) just find the end of a name.
;
; Inputs:
;	BX -> CMDHEAP
;	DX -> subdirectory's name (or for endName, SI -> name)
;	DI -> end of the directory
;
; Outputs:
;	DI -> its new end (null-terminated), or the end of the name
;
; Modifies:
;	AX, SI (addDir only), DI
;
; Called by:
;	copySubs (via endName), copyTree
;
DEFPROC	addDir
	mov	si,dx
ad1:	lodsb
	stosb
	test	al,al
	jnz	ad1
	mov	ah,al
	mov	al,[bx].PATH_CHAR
	dec	di
	stosw
	dec	di
	ret
	DEFLBL	endName,near
	lea	di,[si-1]
ad2:	inc	di
	cmp	byte ptr [di],0
	jne	ad2
	ret
ENDPROC	addDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setDTA
;
; Set the DTA.
;
; Inputs:
;	DS:DX -> DTA
;
; Outputs:
;	None
;
; Modifies:
;	AH
;
; Called by:
;	copyTree
;
DEFPROC	setDTA
	mov	ah,DOS_DSK_SETDTA
	int	21h
	ret
ENDPROC	setDTA

CODE	ENDS

	end
