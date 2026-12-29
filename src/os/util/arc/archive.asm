;
; BASIC-DOS Archive Utility
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: ARCHIVE DIR archive[\path] [/F] [/N] [/R] [/S] [/T] [/V] [/W] [/Z]
;	 ARCHIVE COPY archive[\path] [output] [/S] [/Y]
;	 ARCHIVE COPY input archive\[path] [/S] [/Y]
;	 ARCHIVE TYPE archive[\path]
;	 ARCHIVE LOAD archive\path
;
; Lists the files in an ARC or ZIP file, or decompresses and copies them (or
; prints them), as DIR, COPY, and TYPE do for the files in a directory; or
; compresses files into one, when it's COPY's output (see chkOut).  It also
; reads the files in an IMG file (a disk image; see arcimg.asm), and if
; ENABLE_7Z is set (see arc.inc), a 7Z file (see arc7z.asm).
;
; The first argument is always a command, and the next is an archive, except
; for COPY's output.  COMMAND's DIR, COPY, and TYPE run ARCHIVE, with the
; command they were given, for a path that goes into a file (eg, "DIR
; FOO.ZIP\*.TXT"; see arcSpec in copyopt.asm), so COPY's /B is allowed, but it
; has no effect.  COMMAND's LOAD runs it, too, and reads the file from a pipe.
;
; The modules are main's, for the commands themselves; arcdir.asm, to find the
; entries in an archive; arcsort.asm, which sorts them for DIR; arcio.asm,
; which reads and writes their data; unarc.asm and unzip.asm, which decompress
; it; arcadd.asm and arcenc.asm, which add files to an archive; arcimg.asm,
; which reads an IMG file; and arc7z.asm and un7z.asm, for 7Z files.
;
	DOSFUNC equ 1
	DOSPSP	equ 1
	DOSFFB	equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<addRec,chkOut,decode,findData,nextEntry,openArc,rewind>
	EXTNEAR	<setSum>
	EXTNEAR	<sortInit,sortRecs>
	EXTWORD	<arcLeft,entTime,entDate,outMax,sortSeg>
	EXTLONG	<arcPos,entCSize,entPos,entSize,recPos>
	EXTBYTE	<entMethod,entFlags,dirTab,argBuf,innerDir,patFCB,entBuf>
	EXTBYTE	<entName,entFCB,lastDir,outName,isImg>

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; Gets the arguments (see getArgs), opens the archive, and then lists it or
; copies from it.
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None (the exit code is 1 if there was an error, or ERR_USAGE)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (runs the program)
;
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	include	chkdos.inc
	cld
	mov	ax,DOS_MSC_GETPCH
	int	21h
	mov	[pathChar],dl
	call	getArgs
	mov	dx,offset entBuf	; (PSP_DTA has the command line)
	mov	ah,DOS_DSK_SETDTA
	int	21h
	call	chkOut			; (if the output is an archive, that's
	call	findArc			; the end; otherwise, open the archive)
	mov	[errVerb],offset VERB_READ
	call	openArc
	jnc	m1
	test	ax,ax
	jnz	m2
	DEFLBL	badFormat,near
	PRINTF	<"Invalid file format",13,10>
	jmp	short m3
m1:	mov	[lastDir],0		; (see newDir)
	call	setInner
	jc	m2
	mov	ax,offset listArc
	cmp	[isCopy],0
	je	m1a
	mov	ax,offset copyArc
m1a:	call	ax
	jnc	arcExit
m2:	mov	si,[args+2]		; SI -> name of the archive
	call	arcError
m3:	mov	[exitCode],1
	DEFLBL	arcExit,near
	mov	al,[exitCode]
	mov	ah,DOS_PSP_RETURN
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getArgs
;
; Get the arguments from the command line: the command, the archive, and for
; COPY, the output, all in upper case, with any switches anywhere.  Quotes are
; ignored, since DOS names never need them.
;
; Inputs:
;	PSP_CMDTAIL
;
; Outputs:
;	args -> each argument (null-terminated), and isCopy and swFlags are
;	set (it doesn't return if an argument is invalid)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	getArgs
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	si,PSP_CMDTAIL + 1
	mov	di,offset argBuf
	mov	bx,offset args
ga1:	lodsb
ga2:	cmp	al,CHR_RETURN		; the end?
	je	ga10			; yes
	cmp	al,CHR_SPACE
	jbe	ga1
	cmp	al,dl			; a switch?
	je	ga7			; yes
	cmp	bx,offset args + MAX_ARGS * 2
	je	ga9			; too many arguments
	mov	[bx],di
	inc	bx
	inc	bx
ga3:	cmp	al,CHR_DQUOTE
	je	ga5
	cmp	al,'a'
	jb	ga4
	cmp	al,'z'
	ja	ga4
	sub	al,20h
ga4:	stosb
ga5:	lodsb
	cmp	al,CHR_SPACE
	jbe	ga6
	cmp	al,CHR_SLASH		; (like COMMAND, only a slash can be
	jne	ga3			; a switch char right after a name)
	cmp	al,dl
	jne	ga3
ga6:	mov	byte ptr [di],0
	inc	di
	jmp	ga2
;
; Each letter in a switch must be in SWITCHES.
;
ga7:	lodsb
	and	al,0DFh			; upper-case the letter
	push	di
	mov	di,offset SWITCHES
	mov	cx,SWITCHES_LEN
	repne	scasb
	pop	di
	jne	ga9
	mov	ax,1
	shl	ax,cl
	or	[swFlags],ax
	lodsb
	cmp	al,CHR_SPACE
	jbe	ga2
	cmp	al,dl
	je	ga2
	dec	si
	jmp	ga7
;
; COMMAND's LOAD (which has no other way to see our exit code) reads STDOUT,
; so this goes to STDERR.
;
ga9:	cmp	word ptr ds:[PSP_PARENT],0; will our parent display the usage?
	jne	ga9a			; yes
	call	swapStd
	PRINTF	<"Usage error",13,10>
ga9a:	mov	ax,(DOS_PSP_RETURN SHL 8) OR ERR_USAGE
	int	21h
;
; Now check the command, and what goes with it.
;
ga10:	mov	si,[args]
	test	si,si
	jz	ga9
	mov	di,offset CMD_DIR
	mov	cx,4			; (including the null)
	push	si
	repe	cmpsb
	pop	si
	jne	ga11
	cmp	bx,offset args + 4	; DIR needs exactly 1 argument,
	jne	ga9
	mov	ax,[swFlags]		; not any of COPY's switches,
	test	al,SW_COPY
	jnz	ga9
	mov	dx,SW_SORT		; and no more than one of these
	call	ga12
	mov	dx,SW_SHOW		; (or these)
ga12:	and	dx,ax
	mov	cx,dx
	dec	cx
	and	cx,dx			; is more than one bit set?
	jnz	ga9			; yes
	ret
ga11:	mov	di,offset CMD_COPY
	mov	cl,5
	push	si
	repe	cmpsb
	pop	si
	jne	ga13
	cmp	bx,offset args + 4	; COPY needs 1 or 2 arguments
	jb	ga9
	test	[swFlags],SW_DIR	; and not any of DIR's switches
	jnz	ga9
ga12a:	inc	[isCopy]
	ret
ga13:	mov	di,offset CMD_TYPE
	mov	cl,5
	push	si
	repe	cmpsb
	pop	si
	je	ga13a
	mov	di,offset CMD_LOAD
	mov	cl,5
	repe	cmpsb
	jne	ga14
	inc	[typeHdl]		; (STDERR)
ga13a:	cmp	bx,offset args + 4	; TYPE and LOAD need exactly 1
	jne	ga14			; argument,
	cmp	[swFlags],cx		; and no switches
	jne	ga14
;
; LOAD's STDOUT is for nothing but the file, so exchange it with STDERR, and
; then all of our messages go there instead.
;
	cmp	[typeHdl],STDOUT	; TYPE?
	je	ga13b			; yes
	call	swapStd
ga13b:	or	[swFlags],SW_TYPE
	mov	[outMax],TYPE_LEN
	mov	si,offset NAME_FILE	; (for "Unable to write file")
	mov	di,offset outName
	call	copyStr
	jmp	ga12a
ga14:	jmp	ga9
swapStd:
	mov	ax,word ptr ds:[PSP_PFT][STDOUT]
	xchg	al,ah
	mov	word ptr ds:[PSP_PFT][STDOUT],ax
	ret
ENDPROC	getArgs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findArc
;
; Open the archive.  If there's no such file, try the name without its last
; part, and so on (eg, for "FOO.ZIP\SRC\*.ASM", the file is FOO.ZIP, and the
; rest of it is what we want from the archive).
;
; Inputs:
;	args+2 -> archive
;
; Outputs:
;	arcHdl = handle, and inner -> the rest of the name
;	(it doesn't return if it can't open any file)
;
; Modifies:
;	AX, BX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	findArc
	mov	dx,[args+2]
	mov	di,dx
	mov	al,0
	mov	cx,-1
	repne	scasb
	dec	di			; DI -> end of the name
	mov	bx,di
	mov	[inner],di
	sub	cx,cx			; CX = first error
fa1:	mov	ax,DOS_HDL_OPENRO
	int	21h
	jnc	fa9
	test	cx,cx
	jnz	fa2
	xchg	cx,ax
fa2:	cmp	di,bx			; did we shorten the name?
	je	fa3			; not yet
	mov	al,[pathChar]
	mov	[di],al			; yes, so restore it
fa3:	dec	di
	cmp	di,dx			; is there any more of it?
	jbe	fa8			; no
	mov	al,[pathChar]
	cmp	[di],al
	jne	fa3
	mov	byte ptr [di],0
	lea	ax,[di+1]
	mov	[inner],ax
	jmp	fa1
fa8:	mov	si,dx
	xchg	ax,cx			; AX = error
	jmp	short arcFatal
fa9:	mov	[arcHdl],ax
	ret
ENDPROC	findArc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; arcFatal, arcError
;
; Report an error, and (arcFatal) exit.
;
; Inputs:
;	AX = error code, or 0 if it's bad data
;	SI -> name of the file
;	errVerb -> verb, for an error that isn't one of these: ERR_NOFILE and
;	ERR_NOPATH (eg, "Unable to find X"), ERR_BADDRIVE, and ERR_NOMEMORY
;	needK = memory needed, for ERR_NOMEMORY (0 if we don't know)
;
; Outputs:
;	exitCode = 1
;
; Modifies:
;	AX, DX
;
; Called by:
;	copyArc, extract, findArc, getOutput, main, makeDirs
;
DEFPROC	arcFatal
	call	arcError
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
	DEFLBL	arcError,near
	mov	[exitCode],1
	test	ax,ax
	jnz	ae1
	PRINTF	<"Data error in %s",13,10>,si
	ret
ae1:	cmp	al,ERR_BADDRIVE
	jne	ae2
	PRINTF	<"Invalid drive",13,10>
	ret
ae2:	cmp	al,ERR_NOMEMORY
	jne	ae2a
	IF	ENABLE_7Z
	PRINTF	<"Not enough memory">
	mov	ax,[needK].LW
	mov	dx,[needK].HW
	push	ax
	or	ax,dx
	pop	ax
	jz	ae2b
	PRINTF	<" (%luK needed)">,ax,dx
ae2b:	jmp	printCRLF
	ELSE
	PRINTF	<"Not enough memory",13,10>
	ret
	ENDIF
ae2a:	mov	dx,[errVerb]
	cmp	al,ERR_NOFILE
	je	ae3
	cmp	al,ERR_NOPATH
	jne	ae4
ae3:	mov	dx,offset VERB_FIND
ae4:	EPRINTF	<"Unable to %s %s">,<13,10>,ax,dx,si
	ret
ENDPROC	arcFatal

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setInner
;
; Separate what we want from the archive into a directory (with a path char at
; the end, unless it's empty) and a pattern, which is "*.*" if there's only a
; directory.  If there's no path char or wildcard at the end, we have to look
; for a directory with that name.
;
; Inputs:
;	inner -> the part of the name that isn't the archive's
;
; Outputs:
;	If carry clear, innerDir and patFCB are set, patWild is nonzero if the
;	pattern has any wildcards, and patAll is nonzero if it's "*.*";
;	otherwise, AX = error code (or 0)
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	setInner
	mov	si,[inner]
	mov	di,offset innerDir
	mov	bx,di			; BX -> last part
	mov	dx,di			; DX = BX, if there are no wildcards
si1:	lodsb
	stosb
	cmp	al,[pathChar]
	jne	si2
	mov	bx,di
	mov	dx,di
si2:	cmp	al,'*'
	je	si3
	cmp	al,'?'
	jne	si4
si3:	sub	dx,dx
si4:	test	al,al
	jnz	si1
	dec	di			; DI -> the null
	mov	si,bx			; SI -> pattern
	cmp	di,bx			; is there one?
	je	si7			; no
	cmp	dx,bx			; are there any wildcards?
	jne	si8			; yes
	mov	al,[pathChar]
	mov	ah,0
	mov	[di],ax			; no
	push	bx
	push	di
si5:	call	nextEntry
	jc	si6
	call	matchDir		; is it in that directory?
	jc	si5			; no
	pop	di
	inc	di
	pop	bx
	mov	si,di
	jmp	short si6a
si6:	pop	di
	pop	bx
	mov	byte ptr [di],0		; there's no such directory
	mov	si,bx
	jz	si6a			; (the rest of the archive is OK)
	ret
si6a:	push	si
	push	di
	push	bx
	call	rewind
	pop	bx
	pop	di
	pop	si
	cmp	si,di
	jne	si8
si7:	mov	si,offset ALL_FILES
	mov	bx,di
si8:	push	bx
	mov	di,offset patFCB
	mov	ax,DOS_FCB_PARSE SHL 8
	int	21h			; AL = 1 if there are any wildcards
	pop	bx
	mov	byte ptr [bx],0		; (the rest is the directory)
	mov	[patWild],al
	mov	di,offset patFCB + FCB_NAME
	mov	al,'?'
	mov	cx,11
	repe	scasb
	jne	si9
	mov	[patAll],SW_S
si9:	clc
	ret
ENDPROC	setInner

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; matchDir
;
; Check whether the current entry is in the directory that we want (or in a
; subdirectory of it, or is the directory itself).
;
; Inputs:
;	entName and innerDir
;
; Outputs:
;	If carry clear, entRel -> the rest of its name, entLast -> the last
;	part of it (empty if the entry is a directory), and ZF is set if those
;	are the same; otherwise, it's not in the directory
;
; Modifies:
;	AX, BX, SI, DI
;
; Called by:
;	copyArc, listArc, setInner
;
DEFPROC	matchDir
	mov	si,offset innerDir
	mov	di,offset entName
md1:	lodsb
	test	al,al
	jz	md2
	scasb
	je	md1
	stc
	ret
md2:	mov	[entRel],di
	mov	si,di
md3:	mov	bx,si
md4:	lodsb
	cmp	al,[pathChar]
	je	md3
	test	al,al
	jnz	md4
	mov	[entLast],bx
	cmp	di,bx
	clc
	ret
ENDPROC	matchDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; matchName
;
; Check whether the last part of the current entry's name matches the pattern.
;
; Inputs:
;	entLast and patFCB
;
; Outputs:
;	entFCB has the name, and ZF is set if it matches
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	copyArc, listArc
;
DEFPROC	matchName
	mov	si,[entLast]
	mov	di,offset entFCB
	mov	ax,DOS_FCB_PARSE SHL 8
	int	21h
	mov	si,offset patFCB + FCB_NAME
	mov	di,offset entFCB + FCB_NAME
	mov	cx,11
mn1:	lodsb
	scasb
	je	mn2
	cmp	al,'?'
	jne	mn9
mn2:	loop	mn1			; (ZF is set)
mn9:	ret
ENDPROC	matchName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; newDir
;
; Check whether the current entry is in the same directory as the last one.
;
; Inputs:
;	entName, entLast, and lastDir
;
; Outputs:
;	ZF is set if it is; otherwise, lastDir is updated
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	copyArc, listArc
;
DEFPROC	newDir
	mov	si,offset entName
	mov	di,offset lastDir + 1
	mov	cx,[entLast]
	sub	cx,si			; CX = length (including the path char)
	mov	ax,cx
	inc	ax			; AX = length + 1 (so it's never zero)
	cmp	al,[di-1]
	jne	nd1
	push	cx
	push	si
	push	di
	repe	cmpsb			; (ZF is already set if CX is 0)
	pop	di
	pop	si
	pop	cx
	je	nd9
nd1:	mov	[di-1],al
	rep	movsb
	test	ax,ax
nd9:	ret
ENDPROC	newDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listArc
;
; List the files, in the order that they're in the archive, and in the format
; that COMMAND's DIR uses (see dirList in dircmd.asm).  With /S, whenever a
; file is in a different directory than the last one, there are totals and
; another header; without it, there's one line for each subdirectory, even
; though most archives don't have entries for them, so dirTab has the ones
; listed so far.  If it fills up, we keep replacing the last one, so then a
; subdirectory could be listed again, but only if its files aren't together.
;
; Each file's compressed size follows its size, in parentheses that are
; right-justified in a field of the same width (which is blank if it doesn't
; have one, because it's compressed along with others).  With /V, each file is
; verified, and its CRC is printed after the time, too.  /W and /F print only
; names, in columns, or with their entire path.  With /S or /F, there are grand
; totals at the end, too.
; With /N, /T, or /Z, we have to go through all the entries first (see addRec).
;
; Our lines take 52 columns (or 39, like DIR's, without the compressed sizes,
; which a console with fewer than 53 columns doesn't get, since the lines would
; wrap there), unless the console has fewer than 40, where sizes get 8 columns
; instead of 10.
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear if successful, set if error (AX = error code, or 0)
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	listArc
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDIM
	mov	bx,STDOUT
	int	21h			; DL = # columns
	jnc	li1
	mov	dl,80			; (STDOUT isn't a console)
li1:	cmp	dl,40			; is there room for DIR's 39 columns?
	jae	li1a			; yes
	mov	byte ptr [sizeCols],8
li1a:	cmp	dl,53			; is there room for compressed sizes?
	sbb	al,al
	or	al,[isImg]		; (an IMG file has no compressed sizes)
	mov	[narrow],al		; (nonzero if not)
	mov	cl,4
	shr	dl,cl
	mov	[rowCols],dl		; # of 16-character columns, for /W
	mov	[rowLeft],dl
	mov	ax,[swFlags]
	test	al,SW_V
	jz	li2
	call	setSum
li2:	test	[swFlags],SW_F
	jz	li3
	call	setFull
	jc	li9
li3:	test	[swFlags],SW_SORT
	jz	li4
	call	sortInit
	jc	li9
li4:	test	byte ptr [swFlags],SW_S
	jnz	li5
	cmp	[patAll],0
	je	li5
	mov	si,offset innerDir
	cmp	byte ptr [si],0
	jne	li5
	mov	di,offset entName	; list the root, even if it's empty
	call	copyStr
	mov	[entLast],di
	call	newDir
	call	listHeader
li5:	mov	si,offset arcPos
	mov	di,offset recPos	; (see addRec)
	movsw
	movsw
	call	nextEntry
	jnc	li10
	stc
	jnz	li9
	test	[swFlags],SW_SORT	; that was the last one
	jnz	li20			; now we can list them
li6:	cmp	[listed],0
	je	li7			; (none of them matched)
	jmp	lastTotals
li7:	jmp	noMatch
li9:	ret
li10:	call	pickEntry
	jne	li5
	test	dl,dl			; a subdirectory?
	jz	li15			; no
	mov	di,offset dirTab
	mov	cx,[dirCount]
	jcxz	li12
li11:	push	cx
	push	di
	mov	si,offset entFCB + FCB_NAME
	mov	cx,11
	repe	cmpsb
	pop	di
	pop	cx
	je	li5			; it's already in the list
	add	di,11
	loop	li11
li12:	cmp	di,offset dirTab + DIR_MAX * 11
	jb	li13
	sub	di,11			; (it's full)
	dec	[dirCount]
li13:	mov	si,offset entFCB + FCB_NAME
	mov	cl,11
	rep	movsb
	inc	[dirCount]
li15:	mov	ax,offset listEntry
	test	[swFlags],SW_SORT
	jz	li16
	mov	ax,offset addRec
li16:	call	ax
	jnc	li5
	ret
;
; Now that we have a record for everything that we want, sort them, and then
; get each one's entry again.
;
li20:	test	byte ptr [swFlags],SW_S
	jz	li21
	mov	[lastDir],0		; (addRec used this, too)
li21:	call	sortRecs		; SI -> first record (0 if none)
li22:	test	si,si
	jz	li6
	mov	es,[sortSeg]
	push	es:[si].REC_NEXT
	mov	ax,es:[si].REC_POS.LW
	mov	[arcPos].LW,ax
	mov	ax,es:[si].REC_POS.HW
	mov	[arcPos].HW,ax
	push	ds
	pop	es
	mov	[arcLeft],1
	call	nextEntry
	jc	li23
	call	pickEntry
	call	listEntry
li23:	pop	si
	jnc	li22
	ret
ENDPROC	listArc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pickEntry
;
; Check whether the current entry is one that DIR should list.  Without /S, an
; entry in a subdirectory of the one that we want stands for the subdirectory,
; so the rest of its name is removed.
;
; Inputs:
;	See matchDir
;
; Outputs:
;	ZF set if so, with the name in entFCB, entLast -> the name (empty if
;	the entry is just a directory), and DL nonzero if it's a subdirectory
;
; Modifies:
;	AX, BX, CX, DL, SI, DI
;
; Called by:
;	listArc
;
DEFPROC	pickEntry
	call	matchDir
	jc	pk9			; (ZF is clear)
	mov	dl,0			; DL = 0 for a file
	test	byte ptr [swFlags],SW_S
	jnz	pk3
	mov	si,[entRel]
	cmp	byte ptr [si],dl
	je	pk3			; (it's the directory that we want)
	mov	[entLast],si
pk1:	lodsb
	cmp	al,[pathChar]
	je	pk2
	test	al,al
	jnz	pk1
	jmp	short pk3
pk2:	mov	byte ptr [si-1],dl	; it's in a subdirectory, so we want
	inc	dx			; only the subdirectory's name
pk3:	push	dx
	call	matchName
	pop	dx
pk9:	ret
ENDPROC	pickEntry

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listEntry
;
; List the current entry, after a header, if its directory is a new one.
;
; Inputs:
;	See pickEntry's outputs
;
; Outputs:
;	See verify (carry is clear without /V)
;
; Modifies:
;	Any
;
; Called by:
;	listArc
;
DEFPROC	listEntry
	push	dx
	call	newDir
	je	le1
	call	listHeader
le1:	pop	dx
	mov	si,[entLast]
	cmp	byte ptr [si],0		; is it just a directory (with /S)?
	je	le9			; yes (carry clear)
	test	dl,dl
	jnz	le2			; (directories aren't in the totals)
	inc	[fileCount]
	mov	ax,[entSize].LW
	add	[byteCount].LW,ax
	mov	ax,[entSize].HW
	adc	[byteCount].HW,ax
le2:	mov	ax,[swFlags]
	test	ah,SW_F SHR 8
	jz	le3
	mov	ax,offset outName
	mov	cl,[pathChar]
	mov	si,offset entName
	PRINTF	<"%s%c%s",13,10>,ax,cx,si
	jmp	short le8
le3:	test	al,SW_W
	jz	le6
;
; Like DIR /W, a name (with a path char after it, if it's a subdirectory) has
; 16 columns, except that the last one in a row has 13.
;
	mov	bx,si
	mov	ax,17
le4:	dec	ax			; AX = width of what follows the name
	inc	bx
	cmp	byte ptr [bx-1],0
	jne	le4
	dec	[rowLeft]
	jnz	le5
	sub	ax,3
le5:	mov	cl,' '
	test	dl,dl
	jz	le5a
	mov	cl,[pathChar]
le5a:	PRINTF	<"%s%-*c">,si,ax,cx
	cmp	[rowLeft],0
	jne	le8
	call	endRow
le8:	clc
le9:	ret
le6:	mov	si,offset entFCB + FCB_NAME
	mov	di,offset entFCB + FCB_NAME + 8
	PRINTF	<"%.8s %.3s ">,si,di
	mov	bx,[sizeCols]
	test	dl,dl
	jz	le7
	sub	bx,4
	mov	cl,3Ch
	PRINTF	<"%*cDIR",3Eh,13,10>,bx,cx
	jmp	le8
le7:	mov	ax,[entSize].LW
	mov	dx,[entSize].HW
	PRINTF	<"%*lu">,bx,ax,dx
	cmp	[narrow],0		; any room for the compressed size?
	jne	le7c			; no
	IF	ENABLE_7Z
	test	[entFlags],ENTF_SOLID	; does it have one?
	jz	le7e			; yes
	add	bx,3
	mov	cl,' '
	PRINTF	<"%*c">,bx,cx
	jmp	short le7c
	ENDIF
;
; The compressed size has room for as many digits as the size, after a space
; and inside parentheses, so count its digits to find how many spaces go
; before it.
;
le7e:	mov	cx,bx
	inc	cx			; CX = spaces + digits
	mov	ax,[entCSize].LW
	mov	dx,[entCSize].HW
	mov	bx,10
le7b:	dec	cx			; one less space for each digit
	push	ax
	xchg	ax,dx
	sub	dx,dx
	div	bx			; divide the high word by 10,
	pop	di
	xchg	ax,di			; and then the low word (with the
	div	bx			; remainder), so DI:AX = DX:AX / 10
	mov	dx,di
	or	di,ax			; any more digits?
	jnz	le7b			; yes
	mov	ax,[entCSize].LW
	mov	dx,[entCSize].HW
	mov	bl,' '
	PRINTF	<"%*c(%lu)">,cx,bx,ax,dx
le7c:	test	byte ptr [swFlags],SW_V
	jz	le7a
	call	verify			; (returns to our caller if an error)
le7a:	mov	dx,[entDate]
	mov	cx,[entTime]
	PRINTF	<" %2M-%02D-%02X %2G:%02N%A",13,10>,dx,dx,dx,cx,cx,cx
	jmp	le8
ENDPROC	listEntry

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setFull
;
; For /F, get the archive's full name (eg, "C:\FILES\FOO.ZIP"), in the same way
; that DIR does (see dirFull in diropt.asm).
;
; Inputs:
;	args+2 -> archive
;
; Outputs:
;	If carry clear, outName is set; otherwise, AX = error code
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	listArc
;
DEFPROC	setFull
	mov	dx,[args+2]
	mov	cx,06h			; DIRATTR_HIDDEN and DIRATTR_SYSTEM
	mov	ah,DOS_DSK_FFIRST
	int	21h
	jc	sf9
	mov	di,offset outName
	mov	al,entBuf.FFB_DRIVE	; (entBuf is the DTA)
	add	al,'A'
	stosb
	mov	al,':'
	mov	ah,[pathChar]
	stosw
	mov	si,di			; DS:SI -> path buffer
	mov	dl,0FFh			; DL = 0FFh (the FFB's directory)
	mov	ah,DOS_DSK_GETCWD
	int	21h
	jc	sf9
	cmp	byte ptr [di],0		; is it the root?
	je	sf2			; yes
sf1:	inc	di
	cmp	byte ptr [di],0
	jne	sf1
	mov	al,[pathChar]
	stosb
sf2:	mov	si,offset entBuf + FFB_NAME
	call	copyStr
	clc
sf9:	ret
ENDPROC	setFull

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; noMatch
;
; Report that there's nothing in the archive that we want.
;
; Inputs:
;	args+2 and inner -> the two parts of the name that we were given
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	copyArc, listArc
;
DEFPROC	noMatch
	mov	si,[inner]
	cmp	byte ptr [si],0
	je	nm1
	mov	al,[pathChar]
	mov	[si-1],al		; put the name back together
nm1:	mov	si,[args+2]
	mov	ax,ERR_NOFILE
	call	arcError
	clc
	ret
ENDPROC	noMatch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listHeader
;
; Print the header of a directory, after the totals of the last one, if any.
;
; Inputs:
;	entName and entLast
;
; Outputs:
;	listed is nonzero
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	listArc (and askCopy, endRow, and verify, via printCRLF)
;
DEFPROC	listHeader
	cmp	[listed],0
	mov	[listed],1
	je	lh0
	call	listTotals
	test	[swFlags],SW_F
	jnz	lh2
	call	printCRLF
lh0:	test	[swFlags],SW_F		; /F?
	jnz	lh2			; yes, so there aren't any headers
	mov	si,[args+2]
	PRINTF	<"Directory of %s">,si
	mov	si,offset entName
	mov	bx,[entLast]
	cmp	bx,si			; is it the archive's root?
	je	lh1			; yes
	dec	bx
	mov	ah,0
	xchg	ah,[bx]			; terminate the directory
	push	ax
	mov	cl,[pathChar]
	PRINTF	<"%c%s">,cx,si
	pop	ax
	mov	[bx],ah
lh1:	call	printCRLF
	DEFLBL	printCRLF,near
	PRINTF	<13,10>
lh2:	ret
ENDPROC	listHeader

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listTotals
;
; Print the totals of the last directory listed (but not with /F), and add them
; to the grand totals (allFiles and allBytes).
;
; Inputs:
;	fileCount and byteCount
;
; Outputs:
;	fileCount and byteCount are zero
;
; Modifies:
;	AX, CX, DX, DI
;
; Called by:
;	listArc, listHeader
;
DEFPROC	listTotals
	mov	al,[rowLeft]
	cmp	al,[rowCols]		; is a /W row unfinished?
	je	lt1			; no
	call	endRow
lt1:	mov	di,offset byteCount
	mov	ax,[di].LW
	mov	dx,[di].HW
	mov	cx,[fileCount]
	add	[allBytes].LW,ax
	adc	[allBytes].HW,dx
	add	[allFiles],cx
	test	[swFlags],SW_F
	jnz	lt2
	PRINTF	<"%8,d files %11,lu bytes",13,10>,cx,ax,dx
lt2:	sub	ax,ax
	stosw
	stosw
	stosw
	ret
	DEFLBL	endRow,near		; end a /W row
	mov	al,[rowCols]
	mov	[rowLeft],al
	jmp	printCRLF
	DEFLBL	lastTotals,near		; print the last totals, and for /S and
	call	listTotals		; /F, the grand totals (carry clear)
	test	[swFlags],SW_S OR SW_F
	jz	lt9
	PRINTF	<"%8,u total %11,lu bytes total%n">,allFiles,allBytes,:2
lt9:	ret
ENDPROC	listTotals

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copyArc
;
; Copy the files that match to the output (see getOutput).  With /S, the ones
; in subdirectories are copied, too, to the same subdirectories of the output.
; A file that has bad data, or that we can't decompress, is reported, and then
; we continue with the next one; an error reading or writing is the end.
;
; TYPE is a COPY to STDOUT (and never has /S), and so is LOAD, but of only one
; file, so wildcards aren't allowed; and as in COMMAND, if the name has no
; extension, it's a BAT file, or else a BAS file (see LOAD_EXTS).
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear if successful (or if the error was reported), set if error
;	(AX = error code, or 0)
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	copyArc
	test	byte ptr [swFlags+1],SW_TYPE SHR 8
	jnz	ca0			; (outDir is 0)
	call	getOutput
ca0:	cmp	[typeHdl],STDERR	; LOAD?
	jne	ca1			; no
	cmp	[patWild],0
	jne	ca0b
	mov	si,offset LOAD_EXTS
	cmp	patFCB.FCB_NAME+8,' '	; is there an extension?
	jne	ca1			; yes
ca0a:	mov	di,offset patFCB + FCB_NAME + 8
	movsw				; no, so try the next one
	movsb
	mov	[nextExt],si
	call	rewind
ca1:	call	nextEntry
	jnc	ca2
	stc
	jnz	ca9
	cmp	[listed],0		; that was the last one
	jne	ca9			; (carry is clear)
	mov	si,[nextExt]		; and none of them matched
	cmp	byte ptr [si],0		; is there another extension to try?
	jne	ca0a			; yes
ca0b:	jmp	noMatch
ca9:	ret
ca2:	call	matchDir
	jc	ca1
	mov	al,byte ptr [swFlags]
	je	ca3			; (it's not in a subdirectory)
	test	al,SW_S
	jz	ca1
ca3:	mov	si,[entLast]
	cmp	byte ptr [si],0		; is it just a directory?
	jne	ca4			; no
	and	al,[patAll]		; with /S and "*.*" (patAll is SW_S),
	jz	ca1			; we create those, too
	mov	[listed],al
	call	setOutput
	jmp	ca1
ca4:	call	matchName
	jne	ca1
	mov	[listed],1
	call	setOutput
	jc	ca1
	call	extract
	jc	ca4a
	cmp	[typeHdl],STDERR	; LOAD?
	jne	ca1			; no
ca4a:	clc				; (any error was reported)
	ret
ENDPROC	copyArc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getOutput
;
; Determine whether COPY's output is a directory (or drive) or a file, which is
; possible only if we're looking for one file.  Like COMMAND's COPY, it's the
; current directory if there isn't an output, and with /S, if the directory
; doesn't exist, we create it.
;
; Inputs:
;	args+4 -> output (0 if none)
;
; Outputs:
;	outName is set, and outDir -> where to append a name, or 0 if outName
;	is the output file (it doesn't return if the output is invalid)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	copyArc
;
DEFPROC	getOutput
	mov	di,offset outName
	mov	dx,di			; DX -> output
	mov	si,[args+4]
	test	si,si
	jz	go9
	call	copyStr			; DI -> the null
	mov	al,[di-1]
	cmp	al,':'
	jne	go1
	cmp	di,offset outName + 2	; is it a drive?
	je	go9			; yes
	jmp	short go3		; no, it's a device
go1:	cmp	al,[pathChar]
	je	go9
	mov	al,[pathChar]
	stosb
	push	di
	mov	si,offset ALL_FILES
	call	copyStr
	pop	di
	sub	cx,cx
	mov	ah,DOS_DSK_FFIRST
	int	21h			; is there a directory with that name?
	jnc	go9			; yes
	cmp	al,ERR_NOFILE
	je	go9			; yes, but it has no files
	mov	byte ptr [di-1],0
	test	byte ptr [swFlags],SW_S
	jz	go3
	mov	ah,DOS_DSK_MKDIR
	int	21h
	jc	go8
	mov	al,[pathChar]
	mov	[di-1],al
go9:	mov	[outDir],di
	ret
go3:	sub	di,di
	cmp	[patWild],0		; are we looking for one file?
	je	go9			; yes
	PRINTF	<"Invalid output",13,10>
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
go8:	mov	[errVerb],offset VERB_CREATE
	mov	si,dx
	jmp	arcFatal
ENDPROC	getOutput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copyStr
;
; Copy a string.
;
; Inputs:
;	SI -> string (null-terminated)
;	DI -> buffer
;
; Outputs:
;	DI -> the null in the buffer
;
; Modifies:
;	AL, SI, DI
;
; Called by:
;	getArgs, getOutput, listArc, setFull, setOutput
;
DEFPROC	copyStr
	lodsb
	stosb
	test	al,al
	jnz	copyStr
	dec	di
	ret
ENDPROC	copyStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setOutput
;
; Append the current entry's name to the output directory, and for /S, if the
; entry isn't in the same directory as the last one, create the directories in
; its name that don't exist.
;
; Inputs:
;	entRel -> name
;	outDir -> end of the output directory, or 0 if outName is a file
;
; Outputs:
;	outName is set
;	Carry clear if successful, set if error (which was reported)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	copyArc
;
DEFPROC	setOutput
	mov	di,[outDir]
	test	di,di
	jz	so9
	mov	si,[entRel]
	push	di
	call	copyStr
	call	newDir
	pop	si
	clc
	je	so9
	mov	dx,offset outName
so1:	lodsb
	test	al,al			; (carry clear)
	jz	so9
	cmp	al,[pathChar]
	jne	so1
	mov	byte ptr [si-1],0
	mov	ah,DOS_DSK_MKDIR
	int	21h
	jnc	so2
	push	ax
	mov	ax,DOS_DSK_GETATTR
	int	21h			; does it already exist?
	pop	ax
	jc	so8			; no
so2:	mov	al,[pathChar]
	mov	[si-1],al
	jmp	so1
so8:	mov	si,dx
	mov	[errVerb],offset VERB_CREATE
	call	arcError
	stc
so9:	ret
ENDPROC	setOutput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; extract
;
; Decompress the current entry's file.  Like COPY, if there could be more than
; one file, print each one's name, and unless there's a /Y, ask before
; replacing a file.
;
; For TYPE, the output is STDOUT, and we make sure that each file ends with a
; complete line if it's on the console, so that what follows (eg, an error, or
; the name of the next file) starts on a new one.
;
; For LOAD, the output is a pipe that COMMAND is loading a program from, and by
; the time it reads any of it, the program that was loaded is gone, so first
; decompress the file without any output, to make sure that we can.  An empty
; file isn't a program, and COMMAND would think that we had reported an error.
;
; Inputs:
;	outName = output file (or for TYPE, what an error should call it)
;
; Outputs:
;	Carry clear to continue with the next file (even if there was an error
;	in this one), set to stop (the error was reported)
;
; Modifies:
;	Any
;
; Called by:
;	copyArc
;
DEFPROC	extract
	mov	si,offset entName
	cmp	[patWild],0
	je	ex1
	PRINTF	<"%s",13,10>,si
ex1:	call	chkEntry
	jc	ex2a
	test	byte ptr [swFlags+1],SW_TYPE SHR 8
	jnz	ex4
	mov	si,offset outName
	call	askCopy
	jc	ex2c			; (the answer was no)
	call	findData
	jc	ex2b
	mov	si,offset outName
	mov	dx,si
	sub	cx,cx
	mov	ah,DOS_HDL_CREATE
	int	21h
	mov	[outHdl],ax
	mov	[errVerb],offset VERB_CREATE
	jnc	ex3a
	call	arcError		; (the next one may be different)
ex2c:	clc
	ret
ex2a:	call	arcError
	clc
	ret
ex2b:	jmp	ex7
ex3a:	call	decodeFix
	mov	bx,[outHdl]
	jc	ex6
	mov	cx,[entTime]
	mov	dx,[entDate]
	mov	ax,DOS_HDL_SETTIME
	int	21h
	mov	[errVerb],offset VERB_WRITE
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jc	ex7			; (it couldn't be written)
	ret
ex4:	mov	ax,[typeHdl]
	cmp	al,STDERR		; LOAD?
	jne	ex4d			; no
	mov	cx,[entSize].LW
	or	cx,[entSize].HW		; is the file empty?
	jnz	ex4b			; no
	jmp	badFormat		; (which doesn't return)
ex4b:	push	ax
	push	[entPos].LW		; (findData changes entPos)
	push	[entPos].HW
	call	findData
	jc	ex4c
	call	decodeFix		; (outHdl is still 0)
ex4c:	pop	[entPos].HW
	pop	[entPos].LW
	pop	cx
	jc	ex7
	xchg	ax,cx
ex4d:	push	ax
	call	findData
	pop	cx
	jc	ex7
	mov	[outHdl],cx		; (flush may have changed it)
	call	decodeFix
	pushf
	push	ax
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETPOS
	mov	bx,STDOUT
	int	21h			; DL = column
	jc	ex4a			; (STDOUT isn't a console)
	test	dl,dl
	jz	ex4a
	call	printCRLF
ex4a:	pop	ax
	popf
	jc	ex7
	ret
ex6:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
ex7:	mov	si,offset entName	; SI -> name of the entry, if its data
	test	ax,ax			; is bad
	jnz	ex7a
	jmp	ex2a
ex7a:	mov	si,offset outName	; or the output, if it's a write error
	cmp	[errVerb],offset VERB_WRITE
	je	ex8
	mov	si,[args+2]		; or the archive
ex8:	call	arcError
	stc
	ret
ENDPROC	extract

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; verify
;
; For DIR /V, decompress the current entry's file without writing it anywhere,
; and print its CRC, after its sizes, or if there's an error, report it in
; place of the rest of the line, and return to listEntry's caller.
;
; Inputs:
;	outHdl = 0
;
; Outputs:
;	Carry clear to continue with the next file (even if there was an error
;	in this one), set to stop (AX = error code, which wasn't reported)
;
; Modifies:
;	Any
;
; Called by:
;	listEntry
;
DEFPROC	verify
	call	chkEntry
	jc	vf1
	call	findData
	jc	vf1
	call	decodeFix
	jc	vf1
	PRINTF	<" %08lx">,ax,dx
	clc
	ret
vf1:	pop	si			; discard our return address
	push	ax
	call	printCRLF
	pop	ax
	mov	si,offset entName	; SI -> name of the entry, if its data
	test	ax,ax			; is bad
	jz	vf2
	cmp	al,ERR_BADFORMAT	; or if chkEntry rejected it
	je	vf2
	stc				; (main reports the rest)
	ret
vf2:	call	arcError
	clc
	ret
ENDPROC	verify

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkEntry
;
; Make sure that the current entry is one that we can decompress.
;
; Inputs:
;	entFlags and entMethod
;
; Outputs:
;	Carry clear if so (and errVerb -> VERB_READ); otherwise, AX = error
;	code, and errVerb -> the verb for its message
;
; Modifies:
;	AX, DX
;
; Called by:
;	extract, verify
;
DEFPROC	chkEntry
	mov	ax,ERR_BADFORMAT
	mov	dx,offset VERB_DECRYPT
	test	[entFlags],ENTF_CRYPT
	jnz	ce8
	mov	dx,offset VERB_DECOMP
	cmp	[entMethod],METH_NONE
	je	ce8
	mov	dx,offset VERB_READ
	stc
ce8:	mov	[errVerb],dx
	cmc
	ret
ENDPROC	chkEntry

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; decodeFix
;
; Decompress the current entry's data.  If it's bad, it could be because of the
; bug that bugFix is for (see explode), but only if exactly one of the implode
; flags is set, and then we try again.
;
; We can't take back what TYPE prints, so if it could be affected by that bug,
; first decompress it without any output, which sets bugFix if necessary.  LOAD
; has already done that (see extract).
;
; Inputs:
;	See decode
;
; Outputs:
;	See decode
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	decodeFix, extract, verify
;
DEFPROC	decodeFix
	cmp	[outHdl],STDERR		; is this LOAD?
	je	df1			; yes
	mov	[bugFix],0
	cmp	[outHdl],STDOUT		; is this TYPE?
	jne	df1			; no
	cmp	[entMethod],METH_IMPLODE
	jne	df1
	dec	[outHdl]		; outHdl = 0 (no output)
	call	decodeFix
	inc	[outHdl]		; (carry unchanged)
	jc	df9
df1:	call	decode
	jnc	df9
	test	ax,ax
	jnz	df8
	cmp	[entMethod],METH_IMPLODE
	jne	df8
	test	[entFlags],ENTF_BIT1 OR ENTF_BIT2
	jpe	df8
	xor	byte ptr [bugFix],1	; have we already tried it?
	jz	df8			; yes
	mov	bx,[outHdl]
	test	bx,bx			; is there an output file?
	jz	df1			; no
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKBEG
	int	21h			; start it over
	jmp	df1
df8:	stc
df9:	ret
ENDPROC	decodeFix

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; askCopy
;
; If the output file exists, ask whether to overwrite it, until Y, N, or A (for
; all, which sets the /Y switch) is entered; this is the same question that
; COMMAND's askCopy asks.  askOver asks without checking (or checking /Y).
;
; Inputs:
;	SI -> output filename
;
; Outputs:
;	Carry set if the answer is no
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	decide (via askOver), extract
;
DEFPROC	askCopy
	test	byte ptr [swFlags],SW_Y		; (carry clear)
	jnz	ac9
	mov	dx,si
	mov	ax,DOS_DSK_GETATTR
	int	21h
	cmc
	jnc	ac9			; no such file (or it's a device)
	DEFLBL	askOver,near
	PRINTF	<"Overwrite %s (Y/N/A)? ">,si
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
	je	ac9			; (carry clear)
	cmp	al,'A'
	je	ac8
	cmp	al,'N'
	jne	askOver			; none of those, so ask again
	stc
	ret
ac8:	or	byte ptr [swFlags],SW_Y		; (carry clear)
ac9:	ret
ENDPROC	askCopy

	DEFBYTE	ALL_FILES,<"*.*",0>
CMD_DIR		db	"DIR",0
CMD_COPY	db	"COPY",0
CMD_TYPE	db	"TYPE",0
CMD_LOAD	db	"LOAD",0
LOAD_EXTS	db	"BATBAS",0	; what LOAD tries, in order
NAME_FILE	db	"file",0
SWITCHES	db	"FNRTZVWSYB"	; (see arc.inc's SW_* values)
SWITCHES_LEN	equ	$ - SWITCHES
	DEFBYTE	VERB_READ,<"read",0>
	DEFBYTE	VERB_WRITE,<"write",0>
	DEFBYTE	VERB_CREATE,<"create",0>
	DEFBYTE	VERB_DECOMP,<"decompress",0>
	DEFBYTE	VERB_DECRYPT,<"decrypt",0>
VERB_FIND	db	"find",0
	DEFBYTE	VERB_OPEN,<"open",0>

	DEFBYTE	pathChar,0
	DEFBYTE	bugFix,0		; nonzero if it's on (see explode)
rowCols		db	0		; number of names in a /W row,
rowLeft		db	0		; and how many more this one can have
isCopy		db	0		; nonzero for COPY and TYPE
exitCode	db	0
patWild		db	0		; nonzero if patFCB has any wildcards
patAll		db	0		; SW_S if patFCB matches every name
listed		db	0		; nonzero if anything matched
narrow		db	0		; nonzero if a console is too narrow
	DEFWORD	arcHdl,0
	DEFWORD	swFlags,0		; switches (SW_*)
	DEFWORD	outHdl,0
typeHdl		dw	STDOUT		; TYPE's outHdl (STDERR for LOAD)
nextExt		dw	LOAD_EXTS + 6	; -> next of LOAD_EXTS (if any)
	DEFWORD	entLast,0		; -> last part of entName
	DEFWORD	errVerb,<offset VERB_OPEN>
MAX_ARGS	equ	3
	IF	ENABLE_7Z
	DEFLONG	needK,0			; K that a 7Z file needs (startFold)
	ENDIF
	DEFWORD	args,0,MAX_ARGS		; -> arguments (0 if none)
inner		dw	0		; -> end of the archive's name
entRel		dw	0		; -> entName, without innerDir
outDir		dw	0		; see getOutput
dirCount	dw	0		; number of subdirectories listed
sizeCols	dw	10		; width of a file's size
byteCount	dd	0		; totals for the last header
fileCount	dw	0		; (must follow byteCount)
allBytes	dd	0		; grand totals, for /S and /F
allFiles	dw	0

CODE	ends

	end	main
