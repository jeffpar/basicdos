;
; BASIC-DOS Archive Utility
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: BDARC DIR archive[\path] [/S]
;	 BDARC COPY archive[\path] [output] [/S] [/Y]
;
; Lists the files in an ARC or ZIP file, or decompresses and copies them, as
; DIR and COPY do for the files in a directory.
;
; The first argument is always a command, and the second is always an archive.
; DIR and COPY need /X to say that a file is an archive; here, it's implied.
; They run BDARC with the command they were given (see arcFile in COMMAND's
; copyopt.asm), so /X is allowed (as is COPY's /B), but it has no effect.
;
; The modules are main's, for the commands themselves; arcdir.asm, to find the
; entries in an archive; arcio.asm, which reads and writes their data; and
; unarc.asm and unzip.asm, which decompress it.
;
	DOSFUNC equ 1
	DOSPSP	equ 1
	DOSFFB	equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<decode,findData,nextEntry,openArc,rewind>
	EXTWORD	<entTime,entDate>
	EXTLONG	<entSize>
	EXTBYTE	<entMethod,entFlags,work,argBuf,innerDir,patFCB,entBuf>
	EXTBYTE	<entName,entFCB,lastDir,outName>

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
	call	findArc			; open the archive
	mov	[errVerb],offset VERB_READ
	call	openArc
	jnc	m1
	test	ax,ax
	jnz	m2
	PRINTF	<"Invalid file format",13,10>
	jmp	short m3
m1:	call	setInner
	jc	m2
	mov	ax,offset listArc
	cmp	[isCopy],0
	je	m1a
	mov	ax,offset copyArc
m1a:	call	ax
	jnc	m4
m2:	mov	si,[args+2]		; SI -> name of the archive
	call	arcError
m3:	mov	[exitCode],1
m4:	mov	al,[exitCode]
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
	mov	cx,4
	repne	scasb
	pop	di
	jne	ga9
	mov	al,1
	shl	al,cl
	or	byte ptr [swFlags],al
	lodsb
	cmp	al,CHR_SPACE
	jbe	ga2
	cmp	al,dl
	je	ga2
	dec	si
	jmp	ga7
ga9:	cmp	word ptr ds:[PSP_PARENT],0; will our parent display the usage?
	jne	ga9a			; yes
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
	test	byte ptr [swFlags],SW_COPY; and not any of COPY's switches
	jnz	ga9
	ret
ga11:	mov	di,offset CMD_COPY
	mov	cl,5
	repe	cmpsb
	jne	ga9
	cmp	bx,offset args + 4	; COPY needs 1 or 2 arguments
	jb	ga9
	inc	[isCopy]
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
;	ERR_NOPATH (eg, "Unable to find X"), and ERR_BADDRIVE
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
ae2:	mov	dx,[errVerb]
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
; though most archives don't have entries for them, so the ones listed so far
; are in the work area.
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
	test	byte ptr [swFlags],SW_S
	jnz	li0
	cmp	[patAll],0
	je	li0
	mov	si,offset innerDir	; list everything in innerDir, even if
	mov	di,offset entName	; that's nothing
	call	copyStr
	mov	[entLast],di
	call	newDir
	call	listHeader
li0:	call	nextEntry
	jnc	li1
	stc
	jnz	li0a
	cmp	[listed],0		; that was the last one
	je	li0b			; (and none of them matched)
	call	listTotals
	clc
li0a:	ret
li0b:	jmp	noMatch
li1:	call	matchDir
	jc	li0
	mov	dl,0			; DL = 0 for a file
	test	byte ptr [swFlags],SW_S
	jnz	li3
	mov	si,[entRel]
	cmp	byte ptr [si],dl
	je	li0			; (it's the directory that we want)
	mov	[entLast],si
li2:	lodsb
	cmp	al,[pathChar]
	je	li2a
	test	al,al
	jnz	li2
	jmp	short li3
li2a:	mov	byte ptr [si-1],dl	; it's in a subdirectory, so we want
	inc	dx			; only the subdirectory's name
li3:	push	dx
	call	matchName
	pop	dx
	jne	li0
	test	dl,dl			; a subdirectory?
	jz	li5			; no
	mov	di,offset work
	mov	cx,[dirCount]
	jcxz	li4a
li4:	push	cx
	push	di
	mov	si,offset entFCB + FCB_NAME
	mov	cx,11
	repe	cmpsb
	pop	di
	pop	cx
	je	li0			; it's already in the list
	add	di,11
	loop	li4
li4a:	cmp	di,offset work + WORK_LEN - 11
	ja	li5			; (the list is full)
	mov	si,offset entFCB + FCB_NAME
	mov	cl,11
	rep	movsb
	inc	[dirCount]
li5:	push	dx
	call	newDir
	je	li6
	call	listHeader
li6:	pop	dx
	mov	si,[entLast]
	cmp	byte ptr [si],0		; is it just a directory (with /S)?
	je	li8			; yes
	mov	si,offset entFCB + FCB_NAME
	mov	di,offset entFCB + FCB_NAME + 8
	PRINTF	<"%.8s %.3s ">,si,di
	inc	[fileCount]
	test	dl,dl
	jz	li7
	PRINTF	<"   ",3Ch,"DIR",3Eh,13,10>
li8:	jmp	li0
li7:	mov	ax,[entSize].LW
	mov	dx,[entSize].HW
	add	[byteCount].LW,ax
	adc	[byteCount].HW,dx
	PRINTF	<"%8ld">,ax,dx
	mov	dx,[entDate]
	mov	cx,[entTime]
	PRINTF	<" %2M-%02D-%02X %2G:%02N%A",13,10>,dx,dx,dx,cx,cx,cx
	jmp	li0
ENDPROC	listArc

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
	mov	al,ERR_NOFILE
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
;	listArc
;
DEFPROC	listHeader
	cmp	[listed],0
	je	lh0
	call	listTotals
	call	printCRLF
lh0:	mov	[listed],1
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
	ret
ENDPROC	listHeader

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listTotals
;
; Print the totals of the last directory listed.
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
	mov	di,offset byteCount
	mov	ax,[di].LW
	mov	dx,[di].HW
	mov	cx,[fileCount]
	PRINTF	<"%8d files %10ld bytes",13,10>,cx,ax,dx
	sub	ax,ax
	stosw
	stosw
	stosw
	ret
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
	call	getOutput
ca1:	call	nextEntry
	jnc	ca2
	stc
	jnz	ca9
	cmp	[listed],0		; that was the last one
	jne	ca9			; (carry is clear)
	jmp	noMatch			; and none of them matched
ca9:	ret
ca2:	call	matchDir
	jc	ca1
	mov	al,[swFlags]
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
	jnc	ca1
	clc				; (the error was reported)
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
;	getOutput, listArc, setOutput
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
; Inputs:
;	outName = output file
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
ex1:	mov	dx,offset VERB_DECRYPT
	test	[entFlags],ENTF_CRYPT
	jnz	ex2
	mov	dx,offset VERB_DECOMP
	cmp	[entMethod],METH_NONE
	jne	ex3
ex2:	mov	[errVerb],dx
	mov	al,ERR_BADFORMAT
ex2a:	call	arcError
	clc
	ret
ex3:	mov	si,offset outName
	call	askCopy
	jc	ex2c			; (the answer was no)
	mov	[errVerb],offset VERB_READ
	call	findData
	jc	ex7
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
ex3a:	mov	[bugFix],0
ex4:	call	decode
	mov	bx,[outHdl]
	jnc	ex5
;
; If the data is bad, it could be because of the bug that bugFix is for (see
; explode), but only if exactly one of these flags is set.
;
	test	ax,ax
	jnz	ex6
	cmp	[entMethod],METH_IMPLODE
	jne	ex6
	test	[entFlags],ENTF_BIT1 OR ENTF_BIT2
	jpe	ex6
	xor	byte ptr [bugFix],1		; have we already tried it?
	jz	ex6			; yes
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKBEG
	int	21h			; start the output over
	jmp	ex4
ex5:	mov	cx,[entTime]
	mov	dx,[entDate]
	mov	ax,DOS_HDL_SETTIME
	int	21h
	mov	[errVerb],offset VERB_WRITE
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jc	ex7			; (it couldn't be written)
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
; askCopy
;
; If the output file exists, ask whether to overwrite it, until Y, N, or A (for
; all, which sets the /Y switch) is entered; this is the same question that
; COMMAND's askCopy asks.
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
;	extract
;
DEFPROC	askCopy
	test	byte ptr [swFlags],SW_Y		; (carry clear)
	jnz	ac9
	mov	dx,si
	mov	ax,DOS_DSK_GETATTR
	int	21h
	cmc
	jnc	ac9			; no such file (or it's a device)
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
	je	ac9			; (carry clear)
	cmp	al,'A'
	je	ac8
	cmp	al,'N'
	jne	ac1			; none of those, so ask again
	stc
	ret
ac8:	or	byte ptr [swFlags],SW_Y		; (carry clear)
ac9:	ret
ENDPROC	askCopy

ALL_FILES	db	"*.*",0
CMD_DIR		db	"DIR",0
CMD_COPY	db	"COPY",0
SWITCHES	db	"SXYB"		; each one's bit in swFlags is 1 SHL
SW_S		equ	8		; the number of letters after it
SW_Y		equ	2
SW_COPY		equ	3		; (switches for COPY only)
	DEFBYTE	VERB_READ,<"read",0>
	DEFBYTE	VERB_WRITE,<"write",0>
VERB_CREATE	db	"create",0
VERB_DECOMP	db	"decompress",0
VERB_DECRYPT	db	"decrypt",0
VERB_FIND	db	"find",0
VERB_OPEN	db	"open",0

	DEFBYTE	pathChar,0
	DEFBYTE	bugFix,0		; nonzero if it's on (see explode)
swFlags		db	0		; switches (SW_*)
isCopy		db	0		; nonzero for COPY
exitCode	db	0
patWild		db	0		; nonzero if patFCB has any wildcards
patAll		db	0		; SW_S if patFCB matches every name
listed		db	0		; nonzero if anything matched
	DEFWORD	arcHdl,0
	DEFWORD	outHdl,0
	DEFWORD	errVerb,<offset VERB_OPEN>
MAX_ARGS	equ	3
args		dw	MAX_ARGS dup (0) ; -> arguments (0 if none)
inner		dw	0		; -> end of the archive's name
entRel		dw	0		; -> entName, without innerDir
entLast		dw	0		; -> last part of entName
outDir		dw	0		; see getOutput
dirCount	dw	0		; number of subdirectories listed
byteCount	dd	0		; totals for the last header
fileCount	dw	0		; (must follow byteCount)

CODE	ends

	end	main
