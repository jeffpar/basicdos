;
; BASIC-DOS Directory Commands
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; CD, DEL, MD, RD, and REN, and the functions that they share with DIR and
; COPY (eg, chkDir); dir.asm has the file functions that programs need, too.
;
	DOSFFB equ 1
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<getFileName,getToken,chkStrVar,printCRLF,usageError>
	EXTNEAR	<callUpper,fileCase,fileError,noFile>
	EXTSTR	<DIR_DEF>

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
	call	getFileCase		; destination in LINEBUF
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
;	KEYWORD_TOKENS (DEL)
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
de7:	jmp	noFile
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
	sub	dl,'A'-1-80h		; DL = 1-based drive # (80h for LFNs)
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
; getFileCase
;
; getFileName for a name that may be created (eg, by MD), whose LFN, if any,
; keeps the case it's given; if the upper modules were loaded, fileCase copies
; the name to LINEBUF again, without converting it to upper case.
;
; Inputs:
;	DL = token # (0-based)
;	DI -> TOKENBUF
;
; Outputs:
;	If carry clear, DS:SI -> filename, CX = length
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	cmdCopy, cmdMkdir, cmdRen, cmdSave
;
DEFPROC	getFileCase
	sub	cx,cx			; (no default)
	call	getFileName		; DS:SI -> filename in upper case
	jc	gc9
	mov	ax,offset fileCase
	call	callUpper		; copy it again, if fileCase was loaded
	clc
gc9:	ret
ENDPROC	getFileCase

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
	call	getFileCase		; DS:SI -> directory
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
md7:	jmp	fileError
md8:	jmp	noFile			; report a missing name
md9:	ret
ENDPROC	cmdMkdir

VERB_CD		db	"change to",0
VERB_DEL	db	"delete",0
	public	VERB_MD
VERB_MD		db	"create",0
VERB_RD		db	"remove",0
VERB_REN	db	"rename",0

CODE	ENDS

	end
