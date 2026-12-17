;
; BASIC-DOS Directory Commands
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFFB equ 1
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<getFileName,getToken,chkStrVar,newStr>
	EXTNEAR	<printCRLF,findFile,addString,releaseStr,rtError,usageError>
	EXTNEAR	<v86Hint,memMsg>
	EXTBYTE	<CMD_PATH>
	EXTSTR	<DIR_DEF,PIPE_NAME,COM_EXT,BAS_EXT>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdChdir
;
; Change the current directory of a drive (eg, "CD SUBDIR"), or if nothing
; (or only a drive) is specified, display the drive's current directory.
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
;	KEYWORD_TOKENS (CD)
;
DEFPROC	cmdChdir
	mov	dl,[bx].CMD_ARG
	sub	cx,cx			; no default
	call	getFileName		; DS:SI -> directory, CX = length
	jc	ch2			; nothing specified
	cmp	cx,2			; only a drive?
	jne	ch1			; no
	cmp	byte ptr [si+1],':'
	je	ch3			; yes
ch1:	mov	dx,si
	mov	ah,DOS_DSK_CHDIR
	int	21h
	jc	ch1a
	ret
ch1a:	mov	dx,offset VERB_CD
	jmp	fileError

ch2:	mov	ah,DOS_DSK_GETDRV
	int	21h			; AL = current drive #
	add	al,'A'			; AL = drive letter
	jmp	short ch4
ch3:	lodsb				; AL = drive letter
ch4:	call	getCwd			; DS:SI -> path
	jc	ch8
	PRINTF	<"%c:%c%s",13,10,13,10>,cx,dx,si
	ret
ch8:	cmp	al,ERR_BADDRIVE		; no such drive?
	je	ch1a			; right (fileError reports that)
	EPRINTF	<"Unable to find %c:">,<13,10>,ax,cx
	stc
	ret
ENDPROC	cmdChdir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdRen
;
; Rename or move one file or directory.  A directory target retains the
; source name; an explicit name can change both its name and its parent.
; Both paths are relative to the current directory, unless qualified.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;	DS:SI -> source filename in LINEBUF, CX = length
;
; Outputs:
;	Carry clear on success; otherwise the error is reported and carry set
;
; Modifies:
;	Any
;
; Called by:
;	cmdDel (via rn8), KEYWORD_TOKENS (REN)
;
DEFPROC	cmdRen
	push	di
	call	scanSpec
	pop	di
	test	ah,ah
	jnz	rn8			; wildcards are not supported
	mov	dl,[bx].CMD_ARG
	push	cx
	call	getToken		; a source is required
	pop	cx
	jc	rn8
	lea	si,[bx].LINEBUF
	push	di
	lea	di,[bx].LINEBUF+128
	inc	cx
	rep	movsb			; retain source while parsing target
	pop	di
	inc	dx
	sub	cx,cx
	call	getFileName		; destination in LINEBUF
	jc	rn8
	push	si
	push	cx
	inc	dx
	call	getToken		; no extra arguments
	pop	cx
	pop	si
	jnc	rn8
	call	scanSpec
	test	ah,ah
	jnz	rn8
	mov	di,si
	add	di,cx
	call	chkDir			; append the source name for a directory
	jc	rn2
	push	di
	lea	si,[bx].LINEBUF+128
	call	scanSpec
	mov	si,di
	pop	di
rn1:	lodsb
	stosb
	test	al,al
	jnz	rn1
rn2:	lea	dx,[bx].LINEBUF+128
	lea	di,[bx].LINEBUF
	mov	ah,DOS_DSK_RENAME
	int	21h
	jc	rn7
	ret
rn7:	mov	si,dx
	mov	dx,offset VERB_REN
	jmp	fileError
rn8:	jmp	usageError
ENDPROC	cmdRen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdDel
;
; Delete the specified file.  A filespec with wildcards
; deletes every matching file (see walkFiles); like PC DOS, a filename of
; "*.*" asks "Are you sure (Y/N)?" first, until Y or N is entered.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;	DS:SI -> filespec (with length CX)
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	cmdMkdir (via noFile), cmdSave (via noFile), cmdType (via noFile),
;	openVar (via noFile), KEYWORD_TOKENS (DEL)
;
DEFPROC	cmdDel
	push	ds
	push	si
	mov	dl,[bx].CMD_ARG
	call	getToken		; was a filename specified?
	jc	de1			; no
	call	chkStrVar		; yes, but is it empty (eg, "" or X$)?
de1:	pop	si			; (if so, cmdDOS replaced it with *.*)
	pop	ds
	jc	de7			; no filename
;
; Like REN, DEL rejects extra arguments, so that an MSBASIC-style expression
; (eg, DEL "TEMP" + N$) is an error, rather than deleting the wrong file.
;
	inc	dx
	call	getToken		; any other argument?
	jnc	rn8			; yes (see cmdRen)
	call	scanSpec		; any wildcards?
	mov	dx,offset delFile
	test	ah,ah
	jz	de6			; no
	cmp	word ptr [di],2E2Ah	; DI -> filename; is it "*.*"?
	jne	de5			; no
	cmp	word ptr [di+2],002Ah
	jne	de5			; no
	call	askSure
	jnz	de9			; no (and carry is clear)
;
; Delete all matching files without writing the disk buffers for each one (see
; delFile), and then write them with a disk reset, even if a file couldn't be
; deleted.  ctrlc does the same if we're interrupted.
;
de5:	mov	cx,SIG_BASICDOS
	call	walkFiles
	sbb	dx,dx			; DX = -1 if error, 0 if not
	push	ax
	mov	ah,DOS_DSK_RESET
	int	21h
	pop	ax
	jc	de6b			; the disk reset failed
	shl	dx,1			; did walkFiles fail (carry set if so)?
	jmp	short de6a
de6:	sub	cx,cx			; (one file is written immediately)
	call	dx
de6a:	jnc	de9
de6b:	mov	dx,offset VERB_DEL
	jmp	fileError
	DEFLBL	noFile,near
de7:	PRINTF	<"Missing filename",13,10>
de8:	stc
de9:	ret
ENDPROC	cmdDel

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; askSure
;
; Asks "Are you sure (Y/N)?", until Y or N is entered.
;
; Inputs:
;	BX -> CMDHEAP
;
; Outputs:
;	ZF set if Y, clear if N; carry clear
;
; Modifies:
;	AX
;
; Called by:
;	cmdDel, cmdRestart
;
DEFPROC	askSure
as1:	PRINTF	<"Are you sure (Y/N)? ">
	push	dx
	push	si
	lea	si,[bx].LINEBUF+128	; (past any filespec in LINEBUF)
	mov	word ptr [si].INP_MAX,2	; 1 char (plus CR)
	mov	dx,si
	mov	ah,DOS_TTY_INPUT
	int	21h
	call	printCRLF
	mov	al,[si].INP_DATA
	pop	si
	pop	dx
	and	al,0DFh			; upper-case the response
	cmp	al,'Y'
	je	as9			; yes (ZF set, and carry is clear)
	cmp	al,'N'
	jne	as1			; neither, so ask again
	test	al,al			; no (ZF clear, and carry is clear)
as9:	ret
ENDPROC	askSure

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; delFile
;
; Delete one file (for cmdDel and walkFiles).
;
; Inputs:
;	DS:SI -> filename
;	CX = SIG_BASICDOS if a disk reset will follow, 0 if not
;
; Outputs:
;	Carry clear if successful, set if error (AX = error #)
;
; Modifies:
;	AX, DX
;
; Called by:
;	cmdDel
;
DEFPROC	delFile
	mov	dx,si			; DS:DX -> filename
	mov	ax,DOS_DSK_DELNF
	int	21h
	ret
ENDPROC	delFile

;
; walkFiles and scanSpec are shared with the FIND and WC utilities.
;
UTIL_PCH equ byte ptr ss:[bx].PATH_CHAR
	include	util.inc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkDir
;
; Determine whether a filespec refers to a directory: it's either a drive
; (eg, "B:"; any other name that ends with ":" is a device, eg, "NUL:"), or it
; ends with the path char, or "filespec/*.*" either succeeds or fails with
; ERR_NOFILE (any other error, like ERR_NOPATH or a drive that isn't ready,
; means it's not a directory).  For DIR and COPY.
;
; Inputs:
;	SS:BX -> CMDHEAP
;	SS:SI -> filespec
;	SS:DI -> end of filespec (its null terminator)
;
; Outputs:
;	If carry clear, the filespec is a directory, it now ends with ":" or
;	the path char, and DI -> its (new) null terminator; otherwise, carry is
;	set and the filespec is unchanged
;
; Modifies:
;	AX, CX, DX, DI
;
; Called by:
;	cmdDir, cmdRen, cmdType
;
DEFPROC	chkDir
	mov	al,[di-1]
	cmp	al,':'			; does filespec end with ":"?
	jne	cd1			; no
	lea	ax,[si+2]
	cmp	ax,di			; is it a drive (eg, "B:")?
	je	cd9			; yes (and carry is clear)
	stc				; no (it's a device)
	ret
cd1:	mov	ah,ss:[bx].PATH_CHAR
	cmp	al,ah
	je	cd9			; yes (and carry is clear)
	push	di
	mov	al,ah
	stosb				; append the path char
	push	si
	mov	cx,DIR_DEF_LEN
	mov	si,offset DIR_DEF
	REPS	MOVS,ES,CS,BYTE		; and DIR_DEF
	pop	si
	mov	dx,si			; DS:DX -> filespec (CX is zero)
	mov	ah,DOS_DSK_FFIRST
	int	21h
	pop	di
	jnc	cd8			; it's a directory
	cmp	al,ERR_NOFILE		; is it an empty directory?
	je	cd8			; yes
	mov	byte ptr [di],0		; no, so remove the path char, etc
	stc
	ret
cd8:	inc	di			; keep the path char
	mov	byte ptr [di],0
	clc
cd9:	ret
ENDPROC	chkDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getCwd
;
; Get the current directory of a drive (eg, for CD and the prompt).
;
; Inputs:
;	AL = drive letter (upper-case)
;	BX -> CMDHEAP
;
; Outputs:
;	CL = drive letter, DL = path char, DS:SI -> LINEBUF
;	If carry clear, LINEBUF contains the path (without the drive or
;	leading path char); otherwise, AX = error code
;
; Modifies:
;	AX, CX, DX, SI, DS
;
; Called by:
;	cmdChdir
;
DEFPROC	getCwd
	xchg	cx,ax			; CL = drive letter
	mov	dl,cl
	sub	dl,'A'-1		; DL = 1-based drive #
	lea	si,[bx].LINEBUF
	push	ss
	pop	ds			; DS:SI -> buffer
	mov	ah,DOS_DSK_GETCWD
	int	21h
	mov	dl,[bx].PATH_CHAR	; DL = path char
	ret
ENDPROC	getCwd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strCurDir (CURDIR$)
;
; Returns the current drive and directory (eg, "C:/BD/SAMPLES"), as CD
; displays.
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	pv6 (CURDIR$)
;
DEFPROC	strCurDir,FAR
	RETVAR	retDir,dword
	LOCVAR	dirBuf,byte,68
	ENTER
	push	ds
	lea	di,[dirBuf]
	call	getCurDir		; SS:SI -> length-prefixed string
	pop	ds
	inc	si			; SS:SI -> characters, CX = length
	call	newStr
	mov	[retDir]._OFF,ax
	mov	[retDir]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strCurDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getCurDir
;
; Gets the current drive and directory (eg, "C:\BD\SAMPLES"), as CD displays
; them, as a length-prefixed string followed by a null (eg, for CURDIR$ and
; the prompt).  If the directory is unavailable, only the drive is returned.
;
; Inputs:
;	SS:DI -> buffer (68 bytes)
;
; Outputs:
;	SS:SI -> buffer, CX = length; DS = ES = SS
;
; Modifies:
;	AX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	printPrompt, strCurDir
;
DEFPROC	getCurDir
	push	ss
	pop	ds
	push	ss
	pop	es
	push	di
	inc	di			; (skip the length byte)
	mov	ah,DOS_DSK_GETDRV
	int	21h			; AL = current drive #
	add	al,'A'
	mov	ah,':'
	stosw				; "d:"
	mov	si,ds:[PSP_HEAP]
	mov	al,[si].PATH_CHAR
	stosb				; path char
	mov	dl,0			; DL = 0 (current drive)
	mov	[di],dl			; (no path if it's unavailable)
	mov	si,di			; DS:SI -> rest of buffer
	mov	ah,DOS_DSK_GETCWD
	int	21h
	mov	cx,64
	mov	al,0
	repne	scasb			; find the null
	pop	si
	lea	cx,[di-2]
	sub	cx,si			; CX = length
	mov	[si],cl
	ret
ENDPROC	getCurDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getExists (EXISTS)
;
; Returns -1 (true) if a file or directory matching the filespec (which may
; contain wildcards) exists, or 0 (false) if not; eg:
;
;	IF NOT EXISTS("OBJ") THEN MD OBJ
;
; EXISTS uses a temporary DTA, so that it doesn't disturb a DIR$ search.
;
; Inputs:
;	32-bit return value
;	string value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	pv6 (EXISTS)
;
DEFPROC	getExists,FAR
	RETVAR	retExists,dword
	ARGVAR	pSpec,dword
	LOCVAR	findBuf,byte,<size FFB + 1>
	ENTER
	push	ds
	push	ss
	pop	ds
	lea	dx,[findBuf]		; DS:DX -> temporary DTA
	mov	ah,DOS_DSK_SETDTA
	int	21h
	les	di,[pSpec]
	mov	cx,16h			; hidden, system, and directory attrs
	call	findSpec
	cmc
	sbb	ax,ax			; AX = -1 if found, 0 if not
	mov	[retExists].LW,ax
	mov	[retExists].HW,ax
	mov	dx,PSP_DTA
	mov	ah,DOS_DSK_SETDTA
	int	21h			; restore the DTA
	pop	ds
	LEAVE
	RETURN
ENDPROC	getExists

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strDir (DIR$)
;
; Returns the first file or directory matching the filespec (which may contain
; wildcards), or if the filespec is omitted (or empty), the next match.  The
; result contains the match's attributes (1 byte), time (2), date (2), and
; size (4), followed by its name; it's empty if there are no (more) matches,
; and an invalid drive is a runtime error ("Invalid drive").  The default
; attributes (16h) include hidden, system, and directory entries; 8 finds the
; volume label.  eg:
;
;	F$ = DIR$("*.BAS")
;	WHILE F$ <> "" : PRINT MID$(F$, 10) : F$ = DIR$ : WEND
;
; Inputs:
;	32-bit return value
;	string value (popped)
;	32-bit attributes (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	PREDEF_VARS (DIR$)
;
DEFPROC	strDir,FAR
	RETVAR	retFind,dword
	ARGVAR	pFindSpec,dword
	ARGVAR	findAttr,dword
	ENTER
	push	ds
	les	di,[pFindSpec]
	mov	cx,[findAttr].LW	; CX = attributes
	test	di,di			; filespec omitted (or empty)?
	jz	sd1			; yes
	call	findSpec
	jmp	short sd2
sd1:	push	ss
	pop	ds
	mov	ah,DOS_DSK_FNEXT
	int	21h
sd2:	mov	cx,0			; CX = 0 (empty result) if no match
	jnc	sd2a
	cmp	al,ERR_BADDRIVE		; or was there no such drive to search?
	jne	sd3			; no
	mov	al,BERR_BADDRIVE	; "Invalid drive"
	jmp	rtError
sd2a:	mov	si,PSP_DTA + FFB_NAME
	DOSUTIL	STRLEN			; AX = name length
	add	ax,FFB_NAME - FFB_ATTR	; plus attributes, time, date, and size
	xchg	cx,ax
	mov	si,PSP_DTA + FFB_ATTR	; SS:SI -> result
sd3:	call	newStr
	mov	[retFind]._OFF,ax
	mov	[retFind]._SEG,dx
	pop	ds
	LEAVE
	RETURN
ENDPROC	strDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findSpec
;
; Copy a filespec string to LINEBUF (null-terminated), release the string,
; and find the first match (for EXISTS and DIR$).
;
; Inputs:
;	ES:DI = string value
;	CX = attributes
;
; Outputs:
;	DS = SS; if carry clear, the DTA contains the first match;
;	otherwise, AX = error code
;
; Modifies:
;	AX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	getExists, strDir
;
DEFPROC	findSpec
	push	cx
	push	es
	push	di
	push	es
	pop	ds
	mov	si,di			; DS:SI -> filespec
	push	ss
	pop	es
	mov	di,ss:[PSP_HEAP]
	lea	di,[di].LINEBUF
	mov	dx,di			; ES:DX -> LINEBUF
	sub	cx,cx
	test	si,si			; empty string?
	jz	fs1			; yes
	lodsb
	mov	cl,al
	rep	movsb			; copy the filespec to LINEBUF
fs1:	xchg	ax,cx
	stosb				; and null-terminate it
	pop	di
	pop	es
	call	releaseStr
	push	ss
	pop	ds			; DS:DX -> filespec
	pop	cx			; CX = attributes
	mov	ah,DOS_DSK_FFIRST
	int	21h
	ret
ENDPROC	findSpec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strPath (PATH$)
;
; Returns the directories that COMMAND searches for programs (see setPath
; and findProgram).  PATH$ is kept in CMDHEAP (PATH_BUF), so unlike other
; variables, it survives NEW, CLEAR, RUN, etc.  PROMPT$ (see strPrompt) is
; kept the same way, so it uses strKeep with its own buffer.
;
; Inputs:
;	32-bit return value
;	SI = buffer in CMDHEAP (strKeep only)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genLet, pv4 (PATH$), strPrompt (via strKeep)
;
DEFPROC	strPath,FAR
	mov	si,PATH_BUF
	DEFLBL	strKeep,near
	RETVAR	retPath,dword
	ENTER
	add	si,ss:[PSP_HEAP]	; SS:SI -> length-prefixed string
	mov	cl,ss:[si]
	mov	ch,0
	inc	si			; SS:SI -> characters, CX = length
	call	newStr
	mov	[retPath]._OFF,ax
	mov	[retPath]._SEG,dx
	LEAVE
	RETURN
ENDPROC	strPath

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setPath (PATH$ = string)
;
; Copies up to 120 characters of the string to PATH_BUF (as a length byte,
; the characters, and a null).  setPrompt uses setKeep with its own buffer
; and maximum.
;
; Input stack:
;	string value
;
; Inputs:
;	DI = buffer in CMDHEAP, DL = maximum length (setKeep only)
;
; Outputs:
;	None (the string value is removed from the stack)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genLet, setPrompt (via setKeep)
;
DEFPROC	setPath,FAR
	mov	di,PATH_BUF
	mov	dl,120
	DEFLBL	setKeep,near
	ARGVAR	pPath,dword
	ENTER
	push	ds
	push	ss
	pop	es
	add	di,es:[PSP_HEAP]	; ES:DI -> buffer
	lds	si,[pPath]
	sub	cx,cx
	test	si,si			; empty string?
	jz	sp1			; yes
	lodsb
	mov	cl,al			; CX = length
	cmp	cl,dl			; longer than the maximum?
	jbe	sp1			; no
	mov	cl,dl
sp1:	mov	al,cl
	stosb
	rep	movsb
	mov	al,0
	stosb
	pop	ds
	les	di,[pPath]
	call	releaseStr
	LEAVE
	RETURN
ENDPROC	setPath

ENV_LEN	equ	176			; environment size

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; buildEnv
;
; Builds the environment that programs receive (EPB_ENVSEG), with COMSPEC
; (for programs like MAKE that run commands with "COMMAND /C") and PATH (from
; PATH$), so that it's up-to-date for the next program.
;
; The environment is a block of its own, allocated for each program that runs
; (and freed when it ends; see freeEnv), from the top of memory, so that it's
; never left after our memory block, where it would keep our transient portion
; from being reused while it's set aside (see runTransient).  If there's no
; room for it, the program gets no environment.
;
; Inputs:
;	BP -> CMDHEAP
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	cmdFile
;
DEFPROC	buildEnv
	push	ax
	push	si
	push	di
	push	es
	mov	ax,[bp].EXECDATA.EPB_ENVSEG
	test	ax,ax			; is there an environment yet?
	jnz	be0			; yes
	push	bx
	mov	bx,ENV_LEN SHR 4
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_EBLK OR MCBTYPE_HIGH
	int	21h			; AX = environment segment
	pop	bx
	jc	be9			; no room, so no environment
	mov	[bp].EXECDATA.EPB_ENVSEG,ax
be0:	mov	es,ax
	sub	di,di			; ES:DI -> environment
;
; A copy that shares a code block can't update CMD_PATH (see main), so every
; copy gives COMSPEC (which precedes CMD_PATH) the system drive and path char.
;
	push	dx
	mov	ax,DOS_MSC_GETPCH
	int	21h			; DL = path char, DH = system drive
	mov	si,offset CMD_PATH - 8	; SI -> "COMSPEC="
	call	be2			; copy it and COMMAND's path
	stosb				; and null-terminate them
	mov	es:[8],dh		; (after "COMSPEC=")
	mov	si,offset ENV_PATH
	call	be2			; copy "PATH="
	pop	dx
	lea	si,[bp].PATH_BUF+1
be1:	lods	byte ptr ss:[si]	; copy PATH$ (and its null)
	stosb
	test	al,al
	jnz	be1
	stosb				; end the environment
be9:	pop	es
	pop	di
	pop	si
	pop	ax
	ret
;
; envCopy copies the string at CS:SI to ES:DI (without its null), with DL
; replacing each backslash (eg, the path char in COMMAND's path).
;
	DEFLBL	envCopy,near
be2:	lods	byte ptr cs:[si]
	test	al,al
	jz	be3
	cmp	al,'\'			; a path separator?
	jne	be2a			; no
	mov	al,dl			; yes, so use DL
be2a:	stosb
	jmp	be2
be3:	ret
ENDPROC	buildEnv

ENV_PATH	db	"PATH=",0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; freeEnv
;
; Frees the environment that buildEnv allocated, once the program that got it
; has ended (or couldn't be loaded); no program can stay resident and keep it.
;
; Inputs:
;	BP -> CMDHEAP
;
; Outputs:
;	EPB_ENVSEG zeroed
;
; Modifies:
;	None
;
; Called by:
;	cmdExec, cmdFile, copyData, ctrlc, dirPull
;
DEFPROC	freeEnv
	push	ax
	push	es
	sub	ax,ax
	xchg	ax,[bp].EXECDATA.EPB_ENVSEG
	test	ax,ax			; is there an environment?
	jz	fe9			; no
	mov	es,ax
	mov	ah,DOS_MEM_FREE
	int	21h
fe9:	pop	es
	pop	ax
	ret
ENDPROC	freeEnv

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findProgram
;
; Find the program named at DS:SI, first as specified, and then (if the name
; contains no drive or path) in each directory listed in PATH$, separated by
; semicolons (eg, "A:\BD\BIN;A:\BD\DEMOS").  If the name has no extension,
; .COM, .EXE, .BAT, and .BAS are tried, in that order, starting with DX (eg,
; LOAD starts with .BAT).  A name longer than 64 characters isn't searched.
;
; Inputs:
;	SS:BX -> CMDHEAP
;	DS:SI -> null-terminated name in LINEBUF
;	CX = length of name
;	DX -> first extension to try (COM_EXT or BAT_EXT)
;
; Outputs:
;	If carry clear, LINEBUF contains the name of the program found (with
;	any directory from PATH$ in front), and CX = its length (not including
;	any extension that was added)
;	If carry set, AX = error #, and LINEBUF contains the original name
;
; Modifies:
;	AX, CX, DX, DI
;
; Called by:
;	cmdFile, cmdLoad, cmdMerge, cmdStartSes, doChain, isProgram, runFile
;
DEFPROC	findProgram
	push	bp
	mov	bp,dx			; BP -> first extension
	call	tryProgram		; try the name as specified
	jc	fp0
fp9:	pop	bp
	ret
fp0:	push	ax			; save the error
	cmp	cx,64			; is the name too long to search
	ja	fp8			; for (see the copy at LINEBUF+190)?
	mov	dl,[bx].PATH_CHAR
	mov	di,si
fp1:	mov	al,[di]
	inc	di
	cmp	al,':'			; drive specified?
	je	fp8			; yes, so don't search
	cmp	al,dl			; path specified?
	je	fp8			; yes, so don't search
	test	al,al
	jnz	fp1
	push	cx			; save the original length
	inc	cx
	lea	di,[si+190]
	push	si
	rep	movsb			; and the name, at the end of LINEBUF
	pop	si
	lea	dx,[bx].PATH_BUF+1	; DX -> PATH$ characters
fp2:	mov	di,si			; DI -> LINEBUF
	xchg	dx,si
fp3:	lodsb				; copy the next directory
	cmp	al,';'
	je	fp4
	stosb
	test	al,al
	jnz	fp3
	dec	di			; (the null isn't part of it)
fp4:	xchg	dx,si			; DX -> following directory, if any
	push	ax			; AL = 0 if there isn't one
	mov	cx,di
	sub	cx,si			; CX = length of directory
	jcxz	fp7			; skip an empty directory
	cmp	cx,63
	ja	fp7			; and one that's too long
	mov	al,[bx].PATH_CHAR
	cmp	[di-1],al		; does it end with the path char?
	je	fp5			; yes
	stosb				; no, so add one
fp5:	push	si
	add	si,190
fp5a:	lodsb				; append the name
	stosb
	test	al,al
	jnz	fp5a
	pop	si
	lea	cx,[di-1]
	sub	cx,si			; CX = length of the new name
	DOSUTIL	STRUPR
	push	dx
	mov	dx,bp
	call	tryProgram
	pop	dx
	jnc	fp10			; found it
fp7:	pop	ax
	test	al,al			; was that the last directory?
	jnz	fp2			; no
	pop	cx			; restore the original length
	push	cx
	inc	cx
	mov	di,si
	push	si
	add	si,190
	rep	movsb			; and the original name
	pop	si
	pop	cx
fp8:	pop	ax			; restore the original error
	stc
	jmp	fp9
fp10:	add	sp,6			; discard AL, length, and error
	jmp	fp9			; (carry is clear)
ENDPROC	findProgram

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tryProgram
;
; Looks for the named program: if the name has an extension, it simply
; checks that the file exists; otherwise, it appends each extension in turn
; (from DX through BAS_EXT) until a file with that name is found.
;
; Inputs:
;	SS:BX -> CMDHEAP
;	DS:SI -> null-terminated name
;	CX = length of name
;	DX -> first extension to try (if the name has none)
;
; Outputs:
;	If carry clear, the program exists (and any extension that was needed
;	has been appended to the name); otherwise, AX = error # and the name is
;	unchanged
;
; Modifies:
;	AX, DX, DI
;
; Called by:
;	findProgram, isProgram
;
DEFPROC	tryProgram
	call	chkExt			; any extension?
	jnc	tp8			; yes
tp1:	mov	di,si
	call	addString		; append the next extension
	call	findFile
	jnc	tp9
	add	dx,COM_EXT_LEN
	cmp	dx,offset BAS_EXT
	jbe	tp1
	mov	di,si
	add	di,cx
	mov	byte ptr [di],0		; every extension failed, so remove it
	stc				; (AX = the last extension's error)
tp9:	ret
tp8:	jmp	findFile
ENDPROC	tryProgram

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdMkdir
;
; Create a directory (MD), or with cmdRmdir, remove a directory (RD).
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
;	KEYWORD_TOKENS (MD)
;
DEFPROC	cmdMkdir
	mov	al,DOS_DSK_MKDIR
	jmp	short md1
	DEFLBL	cmdRmdir,near
	mov	al,DOS_DSK_RMDIR
md1:	push	ax
	mov	dl,[bx].CMD_ARG
	sub	cx,cx			; no default
	call	getFileName		; DS:SI -> directory
	pop	ax
	jc	md8
	mov	ah,al
	mov	dx,si
	push	ax
	int	21h
	pop	dx			; DH = function
	jnc	md9
	cmp	dh,DOS_DSK_MKDIR
	mov	dx,offset VERB_MD
	je	md7
	mov	dx,offset VERB_RD
md7:	jmp	short fileError
md8:	jmp	noFile			; report a missing name
md9:	ret
ENDPROC	cmdMkdir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkExt
;
; Check the last component of a path (DS:SI) for a period, so that periods
; in directory names (eg, "..") aren't mistaken for an extension.
;
; Inputs:
;	SS:BX -> CMDHEAP
;	DS:SI -> null-terminated path
;
; Outputs:
;	If carry clear, DI points to the period; otherwise, DI = SI
;
; Modifies:
;	DI
;
; Called by:
;	cmdSave, tryProgram
;
DEFPROC	chkExt
	push	ax
	push	bx
	push	dx
	push	si
	mov	dl,ss:[bx].PATH_CHAR	; DL = path char
	mov	bx,si			; BX = DI if there's no period
	mov	di,bx
ce1:	lodsb
	cmp	al,'.'
	jne	ce2
	lea	di,[si-1]		; DI -> period
ce2:	cmp	al,dl			; path char?
	jne	ce3			; no
	mov	di,bx			; yes, so forget any earlier period
ce3:	test	al,al
	jnz	ce1
	cmp	bx,di
	cmc				; carry set if DI = BX (no period)
	pop	si
	pop	dx
	pop	bx
	pop	ax
	ret
ENDPROC	chkExt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openInput
;
; Open the specified input file; used by "COPY", "LOAD", etc.
;
; Inputs:
;	SS:BX -> CMDHEAP
;	DS:SI -> filename
;
; Outputs:
;	If carry clear, HDL_INPUT is updated
;
; Modifies:
;	AX, DX
;
; Called by:
;	cmdLoad, copyCat, copyWild, findFile
;
DEFPROC	openInput
	mov	dx,si			; DX -> filename
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	oi9
	ASSERT	STRUCT,ss:[bx],CMD
	mov	ss:[bx].HDL_INPUT,ax	; save file handle
oi9:	ret
ENDPROC	openInput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openError
;
; Report an error opening a file, or with fileError, any other file or
; directory operation (eg, "Unable to delete X.TXT"; DEBUG builds also
; display the error #, as in "Unable to delete X.TXT (5)").
;
; Inputs:
;	AX = error # (ERR_NOTREADY is reported as "Drive not ready",
;	ERR_BADDRIVE as "Invalid drive", ERR_NOSESSION as "No sessions
;	available to run X", ERR_NOMEMORY as "Not enough memory",
;	ERR_BADFORMAT as "Unable to load X", as is ERR_BADMODE, with a hint
;	from v86Hint, and ERR_NOFILE or ERR_NOPATH as "Unable to find X")
;	DS:SI -> filename
;	CS:DX -> verb (fileError only; eg, "delete")
;
; Outputs:
;	Carry set
;
; Modifies:
;	None
;
; Called by:
;	cmdChdir (via fileError), cmdDel (via fileError), cmdDir (via
;	fileError), cmdFile, cmdLoad, cmdMerge, cmdMkdir (via fileError),
;	cmdRen (via fileError), cmdSave, cmdStartSes, cmdType, copyCat,
;	copyWild, loadDisk, openName, openPipe, runFile, startV86
;
DEFPROC	openError
	push	dx
	mov	dx,offset VERB_OPEN
	call	fileError
	pop	dx
	ret
	DEFLBL	fileError,near
	push	ax
	push	dx
	cmp	al,ERR_NOTREADY		; drive not ready?
	jne	fer0			; no
	PRINTF	<"Drive not ready",13,10>
	jmp	short fer0a
fer0:	cmp	al,ERR_BADDRIVE		; no such drive?
	jne	fer1			; no
	PRINTF	<"Invalid drive",13,10>
fer0a:	jmp	fer2
fer1:	cmp	al,ERR_NOSESSION	; no session for a pipeline command?
	jne	fer3			; no
	push	bx
	push	di
	mov	bx,si
	sub	di,di			; DI -> last period (none yet)
fer1a:	mov	al,[bx]
	inc	bx
	cmp	al,'.'
	jne	fer1b
	lea	di,[bx-1]
fer1b:	test	al,al
	jnz	fer1a
	test	di,di			; any period?
	jnz	fer1c			; yes
	lea	di,[bx-1]		; no, so use the whole name
fer1c:	sub	di,si			; DI = length of name without extension
	PRINTF	<"No sessions available to run %.*s",13,10>,di,si
	pop	di
	pop	bx
	jmp	short fer2
fer3:	cmp	al,ERR_NOMEMORY		; not enough memory?
	jne	fer3a			; no
	call	memMsg			; yes, so report "Not enough memory"
	jmp	short fer2
fer3a:	cmp	al,ERR_BADFORMAT	; a program that can't be loaded?
	je	fer3b			; yes
	cmp	al,ERR_BADMODE		; a real-mode program (see fer2)?
	jne	fer4			; no
fer3b:	mov	dx,offset VERB_LOAD	; yes, so report "Unable to load X"
fer4:	cmp	al,ERR_NOFILE		; file not found?
	je	fer5			; yes
	cmp	al,ERR_NOPATH		; path not found?
	jne	fer6			; no
fer5:	mov	dx,offset VERB_FIND	; yes, so report "Unable to find X"
fer6:	EPRINTF	<"Unable to %ls %s">,<13,10>,ax,dx,cs,si
fer2:	pop	dx
	pop	ax
;
; Protected mode can't run a real-mode program, but a V86 machine can, so
; v86Hint (which isn't part of the core; see genUpper) says how, if it's
; loaded and there can be one.
;
	cmp	al,ERR_BADMODE		; a real-mode program?
	jne	fer9			; no
	push	dx
	mov	dx,offset v86Hint
	cmp	dx,ds:[PSP_CODESIZE]	; is v86Hint loaded?
	jae	fer8			; no
	call	dx
fer8:	pop	dx
fer9:	stc
	ret
ENDPROC	openError

VERB_OPEN	db	"open",0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openPipe
;
; Open a pipe.  If successful, the caller will use the handle (AX)
; to extract the corresponding SFH from PSP_PFT and store it in both the
; current session's PSP_PFT STDOUT slot and the next session's SPB_SFHIN.
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear, AX is new pipe handle; otherwise, AX is error
;
; Modifies:
;	AX
;
; Called by:
;	parseDOS
;
DEFPROC	openPipe
	push	dx
	push	ds
	push	cs
	pop	ds
	mov	dx,offset PIPE_NAME	; DS:DX -> PIPE_NAME
	mov	ax,DOS_HDL_OPENRW
	int	21h
	jnc	op1
	push	si
	mov	si,dx
	call	openError		; report error (AX) opening file (SI)
	pop	si
op1:	pop	ds
	pop	dx
	ret
ENDPROC	openPipe

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pipeStages
;
; Count the commands of the pipeline that follow the current command (ie,
; the command fed by its output pipe, plus one for every '|' after that), so
; that DOS can set aside memory for the sessions they will need (see
; load_program).  The symbol following the current command has been
; null-terminated (see parseDOS), which is why HDL_OUTPIPE accounts for it.
;
; Inputs:
;	BP -> CMDHEAP
;
; Outputs:
;	CH = number of commands that follow, CL = 0
;
; Modifies:
;	CX
;
; Called by:
;	cmdFile
;
DEFPROC	pipeStages
	push	ax
	push	bx
	push	si
	push	di
	sub	cx,cx
	cmp	[bp].HDL_OUTPIPE,cx	; is our output a pipe?
	je	pst1			; no
	inc	ch			; yes, count the command it feeds
pst1:	lea	di,[bp].TOKENBUF	; DI -> TOKENBUF
	mov	al,[bp].CMD_ARG
	mov	ah,0
	add	ax,ax
	add	ax,ax
	ASSERT	<size TOKLET>,EQ,4	; AX = offset of our 1st TOKLET
	xchg	bx,ax
	mov	al,[di].TOK_CNT
	mov	ah,0
	add	ax,ax
	add	ax,ax			; AX = end of TOKLETs
pst2:	cmp	bx,ax
	jae	pst9
	cmp	[di].TOK_DATA[bx].TOKLET_CLS,CLS_SYM
	jne	pst3
	mov	si,[di].TOK_DATA[bx].TOKLET_OFF
	cmp	byte ptr [si],'|'	; another pipe symbol?
	jne	pst3			; no
	inc	ch
pst3:	add	bx,size TOKLET
	jmp	pst2
pst9:	pop	di
	pop	si
	pop	bx
	pop	ax
	ret
ENDPROC	pipeStages

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; endPipes
;
; Wait for every session running a command of the current pipeline (see
; PIPE_SCB) to end, after ending them if AL is non-zero (eg, when another
; command of the pipeline failed).  Its waitPipes entry only waits.
;
; Inputs:
;	AL = non-zero to end the sessions first
;	BX -> CMDHEAP
;
; Outputs:
;	PIPE_SCB is zero, carry clear
;
; Modifies:
;	CX
;
; Called by:
;	ctrlc, parseDOS
;
DEFPROC	waitPipes
	mov	al,0
	DEFLBL	endPipes,near
	mov	cx,32			; CL = SCB # (counting down from 32)
ep1:	dec	cx
	shl	[bx].PIPE_SCB.LW,1
	rcl	[bx].PIPE_SCB.HW,1
	jnc	ep3
	push	ax
	test	al,al
	jz	ep2
	DOSUTIL	END,0			; end the program in session CL
ep2:	DOSUTIL	WAITEND			; and wait for the session to end
	pop	ax
ep3:	jcxz	ep9
	jmp	ep1
ep9:	clc
	ret
ENDPROC	waitPipes

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addPipe
;
; Record a session running a command of the current pipeline (see endPipes).
;
; Inputs:
;	BP -> CMDHEAP
;	CL = SCB #
;
; Outputs:
;	The SCB's bit set in PIPE_SCB
;
; Modifies:
;	AX, DX
;
; Called by:
;	cmdFile
;
DEFPROC	addPipe
	push	cx
	mov	ch,0
	mov	ax,1
	cwd				; DX:AX = 1
	jcxz	ap2
ap1:	shl	ax,1
	rcl	dx,1
	loop	ap1
ap2:	or	[bp].PIPE_SCB.LW,ax
	or	[bp].PIPE_SCB.HW,dx
	pop	cx
	ret
ENDPROC	addPipe

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; closeInput
;
; Close the input file handle (HDL_INPUT), or with closeOutput, the output
; file handle (HDL_OUTPUT), and mark it unused (-1).  A handle that we didn't
; open (eg, STDOUT for TYPE) is left alone.
;
; Inputs:
;	BX -> CMDHEAP
;
; Outputs:
;	If carry set, the file couldn't be closed (AX = error #)
;
; Modifies:
;	AX
;
; Called by:
;	cmdLoad, cmdSave (via closeOutput), copyCat (via closeOutput), copyData,
;	copyWild (via closeOutput), findFile
;
DEFPROC	closeInput
	mov	ax,HDL_INPUT
	jmp	short ci1
	DEFLBL	closeOutput,near
	mov	ax,HDL_OUTPUT
ci1:	push	bx
	ASSERT	STRUCT,[bx],CMD
	add	bx,ax			; BX -> handle
	mov	ax,-1
	xchg	ax,[bx]			; AX = handle
	cmp	ax,STDPRN		; did we open it?
	jle	ci8			; no
	xchg	bx,ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jmp	short ci9
ci8:	mov	[bx],ax			; restore the handle
	clc
ci9:	pop	bx
	ret
ENDPROC	closeInput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readInput
;
; Read CX bytes from the default file into the buffer at DS:SI.
;
; Inputs:
;	BX -> CMDHEAP
;	CX = number of bytes
;	DS:SI -> buffer
;
; Outputs:
;	If carry clear, AX = number of bytes read
;	If carry set, an error message was printed
;
; Modifies:
;	AX, DX
;
; Called by:
;	cmdLoad, copyData, dtByte
;
DEFPROC	readInput
	push	bx
	mov	dx,si
	ASSERT	STRUCT,ss:[bx],CMD
	mov	bx,ss:[bx].HDL_INPUT
	mov	ah,DOS_HDL_READ
	int	21h
	pop	bx
	jc	readError		; (see writeOutput)
	ret
ENDPROC	readInput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; writeOutput
;
; Write CX bytes to the default file from the buffer at DS:SI.
;
; Inputs:
;	SS:BX -> CMDHEAP
;	CX = number of bytes
;	DS:SI -> buffer
;
; Outputs:
;	If carry clear, AX = number of bytes written
;	If carry set, an error message was printed
;
; Like PC DOS, BASIC-DOS doesn't treat running out of disk space as an error;
; it simply writes fewer bytes than requested, so we must check for that, too
; (but only for files, since it doesn't mean anything for devices).
;
; Modifies:
;	AX, DX
;
; Called by:
;	cmdSave (via writeError), copyCat (via writeError), copyData,
;	copyWild (via writeError), saveLine; via closeError (with the error in
;	AL): cleanUp, redirEnd; via readError: readInput
;
DEFPROC	writeOutput
	push	bx
	mov	dx,si
	ASSERT	STRUCT,ss:[bx],CMD
	mov	bx,ss:[bx].HDL_OUTPUT
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	wo8
	cmp	ax,cx			; were all the bytes written?
	jae	wo8			; yes (carry clear)
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDATA
	int	21h			; DX bit 7 set if output is a device
	jc	wo7
	test	dl,dl			; device?
	js	wo8			; yes (carry clear)
wo7:	mov	al,ERR_DISKFULL
	stc
wo8:	pop	bx
	jnc	wo9
	DEFLBL	closeError,near
	cmp	al,ERR_DISKFULL
	jne	writeError
	PRINTF	<"Insufficient disk space",13,10>
	stc
	ret
	DEFLBL	readError,near
	mov	dx,offset VERB_READ
	jmp	short wo8a
	DEFLBL	writeError,near
	mov	dx,offset VERB_WRITE
wo8a:	PRINTF	<"Unable to %ls file",13,10>,dx,cs
	stc
wo9:	ret
ENDPROC	writeOutput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openHandle
;
; Open a handle for redirection.  An input handle requires an existing file
; (or device), whereas an output handle creates the file if it doesn't exist
; (or truncates it if it does).  An append handle opens an existing file and
; seeks to the end, or creates the file if it can't be opened.  As with any
; other filename, the name can be quoted or a string variable (see openVar).
;
; Inputs:
;	AL = 0 for input (read-only), 1 for output (create/truncate),
;	or 2 for append
;	DI -> TOKENBUF
;	BX = token offset
;	BP -> CMDHEAP
;
; Outputs:
;	BX = next token offset
;	If carry clear, AX is new handle; otherwise, the error was reported
;
; Modifies:
;	AX, BX
;
; Called by:
;	parseDOS
;
DEFPROC	openHandle
	push	cx
	push	dx
	push	si
	push	di
	sub	cx,cx
	add	bx,size TOKLET
	mov	si,[di].TOK_DATA[bx].TOKLET_OFF
	mov	cl,[di].TOK_DATA[bx].TOKLET_LEN
	lea	dx,[bp].LINEBUF		; DX -> buffer for the name
	call	openVar			; AX = handle (or error)
	pop	di
	pop	si
	pop	dx
	pop	cx
	ret
ENDPROC	openHandle

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openVar
;
; Open a file (or device) for redirection (see openName), using a name that
; can be quoted or a string variable (see chkStrVar), such as the name after
; ">" (see openHandle) or ":>" (see redirOut).
;
; Inputs:
;	AL = 0 for input, 1 for output, or 2 for append (see openHandle)
;	SS:SI -> name, CX = length
;	SS:DX -> buffer for the null-terminated name (eg, LINEBUF)
;	DS = SS
;
; Outputs:
;	If carry clear, AX is new handle; otherwise, the error was reported
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	openHandle, redirOut
;
DEFPROC	openVar
	push	ax
	call	chkStrVar		; DS:SI -> name (eg, F$'s value)
	pop	ax
	jnc	ov1
	jmp	noFile			; report a missing name
ov1:	push	ss
	pop	es
	mov	di,dx
	rep	movsb
	mov	es:[di],cl		; null-terminate the name (CX is zero)
	push	ss
	pop	ds			; DS:DX -> name (fall into openName)
ENDPROC	openVar

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openName
;
; Open a file (or device) for redirection, as described for openHandle;
; openVar uses this, too.  It uses openMode, and reports any error.
;
; Inputs:
;	AL = 0 for input, 1 for output, or 2 for append (see openHandle)
;	DS:DX -> null-terminated name
;
; Outputs:
;	If carry clear, AX is new handle; otherwise, AX is error (which has
;	been reported)
;
; Modifies:
;	AX
;
; Called by:
;	openVar (falls into it)
;
DEFPROC	openName
	call	openMode
	jnc	on9
	push	si
	mov	si,dx
	call	openError		; report error (AX) opening file (SI)
	pop	si
on9:	ret
ENDPROC	openName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openMode
;
; Opens a file (or device) as openName does (and for OPEN; see openFile),
; without reporting an error.  Output creates the file, and append opens an
; existing file (creating it if necessary) and seeks to its end.  Like
; MSBASIC (whose FCB opens are read-only for a read-only file), random access
; opens a read-only file for reading.
;
; Inputs:
;	AL = 0 for input, 1 for output, 2 for append, or 3 for random access
;	(like append, without the seek)
;	DS:DX -> null-terminated name
;
; Outputs:
;	If carry clear, AX is new handle; otherwise, AX is error
;
; Modifies:
;	AX
;
; Called by:
;	openFile, openName, openOutput
;
DEFPROC	openMode
	push	bx
	push	cx
	mov	ah,DOS_HDL_OPEN
	cmp	al,1			; input handle?
	jb	oh0b			; yes (AL = 0 for read-only access)
	je	oh0a			; no, output handle
	mov	cl,al			; CL = 2 (append) or 3 (random)
	mov	al,MODE_ACC_RW
	int	21h			; so try opening an existing file
	jnc	oh0d
	cmp	al,ERR_ACCDENIED	; is the file read-only?
	jne	oh0a			; no, so create it
	cmp	cl,3			; random access?
	jne	oh0c			; no (and carry is set)
	mov	ax,DOS_HDL_OPENRO	; yes, so open it for reading
	jmp	short oh0b
oh0d:	cmp	cl,3			; random access?
	je	oh0c			; yes (carry is clear)
	xchg	bx,ax			; BX = handle
	push	dx
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; seek to the end of the file
	pop	dx
	xchg	ax,bx			; AX = handle
	clc
	jmp	short oh0c
oh0a:	sub	cx,cx			; CX = attributes (none)
	mov	ah,DOS_HDL_CREATE
oh0b:	int	21h
oh0c:	pop	cx
	pop	bx
	ret
ENDPROC	openMode

VERB_CD		db	"change to",0
VERB_DEL	db	"delete",0
	public	VERB_FIND
VERB_FIND	db	"find",0
VERB_LOAD	db	"load",0
VERB_READ	db	"read",0
VERB_WRITE	db	"write",0
	public	VERB_MD
VERB_MD		db	"create",0
VERB_RD		db	"remove",0
VERB_REN	db	"rename",0

CODE	ENDS

	end
