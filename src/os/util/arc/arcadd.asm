;
; BASIC-DOS Archive Utility Additions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Adding files to an archive, when COPY's output is one (see chkOut).
;
; Everything is written to a temporary file (the archive's name, with a "$$$"
; extension), which then replaces the archive: first the entries that we're
; keeping, then the new ones (see addFile), and for a ZIP file, its central
; directory.  The input files are found twice (see walk): first to see which
; entries they replace (asking first, unless there's a /Y), and then to add
; them, so the new entries follow the old ones.
;
	DOSFUNC equ 1
	DOSFFB	equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<arcError,arcExit,arcFatal,askOver,badFormat,copyStr>
	EXTNEAR	<crcFix,encode,findData,initCRC,nextEntry,openArc,rewind>
	EXTWORD	<arcHdl,args,errVerb,swFlags>
	IF	ENABLE_7Z
	EXTNEAR	<next7Z>
	EXTWORD	<arcNext>
	ENDIF
	EXTLONG	<crcPoly,entPos,entCSize,encCRC>
	EXTBYTE	<entBuf,entName,outName,srcPath,tmpName,work,pathChar,isImg>
	EXTBYTE	<ALL_FILES,VERB_CREATE,VERB_OPEN,VERB_READ,VERB_WRITE>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

;
; Values of an entry's byte in our list (see makeList)
;
LIST_KEEP	equ	0	; nothing replaces it
LIST_NEW	equ	1	; a new file replaces it
LIST_ASKED	equ	2	; a new file would, but the answer was no

FFB_LEN		equ	(size FFB + 1) AND NOT 1

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkOut
;
; For COPY, check whether the output goes into an archive: a path char follows
; the name of a file, or of an ARC or ZIP file that doesn't exist yet (eg,
; "FOO.ZIP\" or "FOO.ARC\").  If so, add the input files to it.
;
; Inputs:
;	args+4 -> output (0 if none)
;
; Outputs:
;	None (it returns only if the output isn't an archive)
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	main
;
DEFPROC	chkOut
	mov	si,[args+4]
	mov	dx,si
	test	si,si
	jz	co9
co1:	lodsb
	test	al,al
	jz	co9
	cmp	al,[pathChar]
	jne	co1
	mov	byte ptr [si-1],0
	mov	ax,DOS_DSK_GETATTR
	int	21h			; CX = attributes, if it exists
	jc	co2
	test	cl,10h			; DIRATTR_SUBDIR?
	jnz	co3			; yes
	inc	[oldArc]		; no, so it's an archive
	jmp	short addArc
co2:	call	chkExt			; would it be a new archive?
	je	addArc			; yes
co3:	mov	al,[pathChar]
	mov	[si-1],al
	jmp	co1
co9:	ret
ENDPROC	chkOut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addArc
;
; Add the input files to the archive (which is created, if it doesn't exist).
;
; Inputs:
;	DX -> archive (args+4, which now ends where the path char was)
;	SI -> path in the archive
;	oldArc is nonzero if the archive exists (and if not, isZip is
;	nonzero if it's a ZIP file)
;
; Outputs:
;	None (it doesn't return)
;
; Modifies:
;	Any
;
; Called by:
;	chkOut
;
DEFPROC	addArc
	mov	[arcInner],si
	cmp	[oldArc],0
	je	aa2
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	aa8
	mov	[arcHdl],ax
	mov	[errVerb],offset VERB_READ
	call	openArc
	jnc	aa1
	test	ax,ax
	jnz	aa8
	jmp	badFormat
aa1:	cmp	[isImg],0		; an IMG file (which is read-only)?
	jne	aa7			; yes
	IF	ENABLE_7Z
	cmp	[arcNext],offset next7Z	; or a 7Z file (the same)?
	je	aa7			; yes
	ENDIF
	call	crcFix
	mov	[isZip],al		; (nonzero for ZIP's CRC)
	call	makeList
	jmp	short aa3
aa7:	mov	ax,ERR_ACCDENIED
	mov	[errVerb],offset VERB_WRITE
aa8:	mov	si,[args+4]
	jmp	arcFatal
aa2:	cmp	[isZip],0
	je	aa2a
	mov	[crcPoly].LW,8320h	; ZIP's polynomial (see openArc)
	mov	[crcPoly].HW,0EDB8h
aa2a:	call	initCRC
aa3:	call	getSource
	call	getInner
	call	getTemp
	mov	bx,ENC_PARAS
	mov	ah,DOS_MEM_ALLOC
	int	21h
	jc	aa8
	mov	[dictSeg],ax
	mov	[walkFn],offset decide
	call	walk
	cmp	[found],0		; were there any input files?
	jne	aa4			; yes
	mov	ax,ERR_NOFILE
	mov	si,[args+2]
	jmp	arcFatal
aa4:	cmp	[addCount],0		; are any of them still wanted?
	je	aa9			; no
	mov	dx,offset tmpName
	sub	cx,cx
	mov	ah,DOS_HDL_CREATE
	int	21h
	mov	[errVerb],offset VERB_CREATE
	jc	aa8
	mov	[tmpHdl],ax
	call	copyOld
	mov	[walkFn],offset addFile
	call	walk
	call	finish
aa9:	jmp	arcExit
ENDPROC	addArc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkExt
;
; Check whether a name has an ARC or ZIP extension.
;
; Inputs:
;	SI-1 -> end of the name
;
; Outputs:
;	ZF set if so (and isZip is nonzero for ZIP)
;
; Modifies:
;	AX, BL
;
; Called by:
;	chkOut
;
DEFPROC	chkExt
	cmp	byte ptr [si-5],'.'
	jne	ce9
	mov	ax,[si-4]
	mov	bl,[si-2]
	cmp	ax,'I' SHL 8 OR 'Z'
	jne	ce1
	cmp	bl,'P'
	jne	ce9
	mov	[isZip],bl
	ret
ce1:	cmp	ax,'R' SHL 8 OR 'A'
	jne	ce9
	cmp	bl,'C'
ce9:	ret
ENDPROC	chkExt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; makeList
;
; Make a list of the archive's entries, in the order that nextEntry returns
; them: for each one, a byte (see LIST_KEEP) and its name.  The block can be up
; to 64K, and the part that isn't needed is freed.
;
; Inputs:
;	None
;
; Outputs:
;	listSeg, listEnd (it doesn't return if there's an error)
;
; Modifies:
;	Any
;
; Called by:
;	addArc
;
DEFPROC	makeList
	mov	bx,0FFFh
	mov	ah,DOS_MEM_ALLOC
	int	21h
	jnc	ml1
	mov	ah,DOS_MEM_ALLOC	; BX = largest size available
	int	21h
	jc	ml8
ml1:	mov	[listSeg],ax
	mov	cl,4
	shl	bx,cl
	sub	bx,NAME_LEN + 2		; BX = most that a name can start at
	mov	ax,ERR_NOMEMORY
	jb	ml8
	sub	di,di
ml2:	push	bx
	push	di
	call	nextEntry
	pop	di
	pop	bx
	jc	ml7
	mov	ax,ERR_NOMEMORY
	cmp	di,bx			; is there room for it?
	ja	ml8			; no
	mov	es,[listSeg]
	mov	al,LIST_KEEP
	stosb
	mov	si,offset entName
ml3:	lodsb
	stosb
	test	al,al
	jnz	ml3
	push	ds
	pop	es
	jmp	ml2
ml7:	jnz	ml8			; (the archive is damaged)
	mov	[listEnd],di
	lea	bx,[di+16]
	mov	cl,4
	shr	bx,cl
	mov	es,[listSeg]
	mov	ah,DOS_MEM_REALLOC
	int	21h
	push	ds
	pop	es
	ret
ml8:	push	ds
	pop	es
	mov	si,[args+4]
	jmp	arcFatal
ENDPROC	makeList

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSource
;
; Separate the input into a directory (srcPath, which ends at srcEnd) and a
; pattern (srcPat).  If it's a directory, or a drive, the pattern is "*.*".
;
; Inputs:
;	args+2 -> input
;
; Outputs:
;	srcPath, srcEnd, and srcPat; srcWild is nonzero if there could be more
;	than one file (with a wildcard or /S)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	addArc
;
DEFPROC	getSource
	mov	si,[args+2]
	mov	di,offset srcPath
	mov	dx,di
	call	copyStr			; DI -> the null
	mov	ax,DOS_DSK_GETATTR
	int	21h
	jc	gs1
	test	cl,10h			; is it a directory?
	jz	gs1			; no
	mov	al,[pathChar]
	stosb
gs1:	mov	bx,di
gs2:	cmp	bx,dx			; BX -> the pattern
	je	gs3
	mov	al,[bx-1]
	cmp	al,[pathChar]
	je	gs3
	cmp	al,':'
	je	gs3
	dec	bx
	jmp	gs2
gs3:	mov	[srcEnd],bx
	mov	cx,di
	sub	cx,bx			; CX = length of the pattern
	mov	si,bx
	mov	di,offset srcPat
	jcxz	gs6
	cmp	cx,12			; could it be a filename?
	ja	gs9			; no
	rep	movsb
	mov	[di],cl
	mov	si,offset srcPat
gs4:	lodsb
	cmp	al,'*'
	je	gs7
	cmp	al,'?'
	je	gs7
	test	al,al
	jnz	gs4
	test	byte ptr [swFlags],SW_S
	jnz	gs7
	ret
gs6:	mov	si,offset ALL_FILES
	call	copyStr
gs7:	mov	[srcWild],1
	ret
gs9:	mov	ax,ERR_NOFILE
	mov	si,[args+2]
	jmp	arcFatal
ENDPROC	getSource

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getInner
;
; Put the output back together in outName, after which each new entry's name
; is put: it's the path in the archive (newStart), and then a file's name, at
; newEnd, unless the path ends with a name, and there's only one input file
; (and no directory in the archive has that name), in which case that's the
; entry's name (and newEnd is 0).  An ARC file can't have directories.
;
; Inputs:
;	arcInner -> path in the archive
;
; Outputs:
;	outName, newStart, and newEnd (it doesn't return if the output is
;	invalid)
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	addArc
;
DEFPROC	getInner
	mov	bx,[arcInner]
	mov	al,[pathChar]
	mov	[bx-1],al
	mov	si,[args+4]
	mov	di,offset outName
	call	copyStr			; DI -> the null
	mov	byte ptr [bx-1],0
	sub	bx,[args+4]
	add	bx,offset outName
	mov	[newStart],bx
	mov	si,bx
gi1:	lodsb
	cmp	al,'*'			; wildcards aren't allowed here
	je	gi9
	cmp	al,'?'
	je	gi9
	test	al,al
	jnz	gi1
	cmp	di,bx			; is the path empty?
	je	gi5			; yes
	mov	al,[pathChar]
	cmp	[di-1],al		; does it end with a path char?
	je	gi5			; yes
	stosb
	mov	byte ptr [di],0
	cmp	[srcWild],0		; could there be more than one file?
	jne	gi5			; yes
	mov	si,bx
	mov	cx,di
	sub	cx,si			; CX = length, with the path char
	sub	bx,bx
	push	di
	call	listFind		; is it a directory in the archive?
	pop	di
	jnc	gi5			; yes
	dec	di
	mov	byte ptr [di],0		; no, so it's the entry's name
	sub	di,di
gi5:	mov	[newEnd],di
	cmp	[isZip],0
	jne	gi8
	test	di,di
	jz	gi6
	cmp	di,[newStart]		; any directory?
	jne	gi9			; yes
	test	byte ptr [swFlags],SW_S
	jnz	gi9
gi6:	mov	si,[newStart]
gi7:	lodsb
	cmp	al,[pathChar]
	je	gi9
	test	al,al
	jnz	gi7
gi8:	ret
gi9:	PRINTF	<"Invalid output",13,10>
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
ENDPROC	getInner

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getTemp
;
; Get the name of the temporary file: the archive's name, with a "$$$"
; extension.  walk skips them both.
;
; Inputs:
;	args+4 -> archive
;
; Outputs:
;	tmpName; arcBase and tmpBase -> the last part of each name
;
; Modifies:
;	AX, BX, DX, SI, DI
;
; Called by:
;	addArc
;
DEFPROC	getTemp
	mov	si,[args+4]
	mov	di,offset tmpName
	mov	bx,di			; BX -> last part of the name
	sub	dx,dx			; DX -> its period (0 if none)
gt1:	lodsb
	stosb
	cmp	al,[pathChar]
	je	gt2
	cmp	al,':'
	jne	gt3
gt2:	mov	bx,di
	sub	dx,dx
gt3:	cmp	al,'.'
	jne	gt4
	lea	dx,[di-1]
gt4:	test	al,al
	jnz	gt1
	test	dx,dx
	jnz	gt5
	lea	dx,[di-1]
gt5:	mov	di,dx
	mov	ax,'$' SHL 8 OR '.'
	stosw
	mov	al,ah
	stosw
	mov	byte ptr [di],0
	mov	[tmpBase],bx
	sub	bx,offset tmpName
	add	bx,[args+4]
	mov	[arcBase],bx
	ret
ENDPROC	getTemp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; walk
;
; Find the input files (and with /S, those in subdirectories, too), except the
; archive and the temporary file, and call walkFn for each one.
;
; Inputs:
;	srcPath ends at srcEnd (where a name goes), and srcPat
;	newEnd -> where a name goes in outName (0 if the name is there)
;	walkFn = decide or addFile
;
; Outputs:
;	For each file, srcPath and outName have its names, and BP -> its FFB
;
; Modifies:
;	Any
;
; Called by:
;	addArc, walk
;
DEFPROC	walk
	push	bp
	sub	sp,FFB_LEN
	mov	bp,sp
	mov	di,[srcEnd]
	mov	si,offset srcPat
	call	copyStr
	sub	cx,cx			; (files only)
	call	findFirst
	jc	wk5
wk1:	lea	si,[bp].FFB_NAME
	mov	di,[arcBase]
	call	sameName
	je	wk4
	lea	si,[bp].FFB_NAME
	mov	di,[tmpBase]
	call	sameName
	je	wk4
	lea	si,[bp].FFB_NAME
	mov	di,[srcEnd]
	call	copyStr
	mov	di,[newEnd]
	test	di,di
	jz	wk3
	lea	si,[bp].FFB_NAME
	call	copyStr
wk3:	inc	[found]
	call	word ptr [walkFn]
wk4:	call	findNext
	jnc	wk1
wk5:	test	byte ptr [swFlags],SW_S
	jz	wk9
	mov	di,[srcEnd]
	mov	si,offset ALL_FILES
	call	copyStr
	mov	cx,10h			; (and directories)
	call	findFirst
	jc	wk9
wk6:	test	[bp].FFB_ATTR,10h	; a directory?
	jz	wk8			; no
	cmp	[bp].FFB_NAME,'.'	; "." or ".."?
	je	wk8			; yes
	push	[srcEnd]
	push	[newEnd]
	lea	si,[bp].FFB_NAME
	mov	di,[srcEnd]
	call	copyStr
	mov	al,[pathChar]
	stosb
	mov	[srcEnd],di
	lea	si,[bp].FFB_NAME
	mov	di,[newEnd]
	call	copyStr
	mov	al,[pathChar]
	stosb
	mov	[newEnd],di
	call	walk
	pop	[newEnd]
	pop	[srcEnd]
wk8:	call	findNext
	jnc	wk6
wk9:	add	sp,FFB_LEN
	pop	bp
	ret
;
; Each level's FFB is the DTA, so it has to be set again after another level.
;
findFirst:
	call	setDTA
	mov	dx,offset srcPath
	mov	ah,DOS_DSK_FFIRST
	int	21h
	ret
findNext:
	call	setDTA
	mov	ah,DOS_DSK_FNEXT
	int	21h
	ret
setDTA:	mov	dx,bp
	mov	ah,DOS_DSK_SETDTA
	int	21h
	ret
ENDPROC	walk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sameName
;
; Inputs:
;	SI and DI -> names
;
; Outputs:
;	ZF set if they're the same
;
; Modifies:
;	AL, SI, DI
;
; Called by:
;	walk
;
DEFPROC	sameName
	lodsb
	scasb
	jne	sm9
	test	al,al
	jnz	sameName
sm9:	ret
ENDPROC	sameName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; decide
;
; Count a new file, and if it would replace any entries, ask first (unless
; there's a /Y), and mark them all with the answer.
;
; Inputs:
;	outName = archive and new entry's name
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	walk (via walkFn)
;
DEFPROC	decide
	inc	[addCount]
	call	findNew			; is it in the archive?
	jc	de9			; no
	mov	al,LIST_NEW
	test	byte ptr [swFlags],SW_Y
	jnz	de2
	push	bx
	mov	si,offset outName
	call	askOver			; carry set if the answer is no
	pop	bx
	mov	al,LIST_NEW
	jnc	de2
	inc	ax			; LIST_ASKED
	dec	[addCount]
de2:	push	ax
de3:	pop	ax
	push	ax
	mov	es,[listSeg]
	mov	es:[bx],al
	push	ds
	pop	es
	call	newLen
	call	listNext
	jnc	de3
	pop	ax
de9:	ret
ENDPROC	decide

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findNew
;
; Look for the new entry's name in our list.
;
; Inputs:
;	newStart -> name
;
; Outputs:
;	See listFind
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	addFile, decide
;
DEFPROC	findNew
	sub	bx,bx
	call	newLen			; (fall into listFind)
ENDPROC	findNew

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listFind
;
; Find an entry in our list whose name starts with a string (which can include
; the null, to find an entire name); listNext continues after the last one.
;
; Inputs:
;	BX -> entry to start with (or for listNext, the last one found)
;	SI -> string, CX = its length
;
; Outputs:
;	Carry clear if found (BX -> the entry), set if not
;
; Modifies:
;	AX, BX, DI
;
; Called by:
;	decide, findNew (falls into it), getInner
;
DEFPROC	listFind
	mov	es,[listSeg]
lf1:	cmp	bx,[listEnd]
	jb	lf2
	stc
	jmp	short lf9
lf2:	push	cx
	push	si
	lea	di,[bx+1]
	repe	cmpsb
	pop	si
	pop	cx
	je	lf9			; (carry is clear)
lf3:	lea	di,[bx+1]
	push	cx
	mov	al,0
	mov	cx,-1
	repne	scasb			; skip the rest of the name
	pop	cx
	mov	bx,di
	jmp	lf1
	DEFLBL	listNext,near
	mov	es,[listSeg]
	jmp	lf3
lf9:	push	ds
	pop	es
	ret
ENDPROC	listFind

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; newLen
;
; Inputs:
;	newStart -> the new entry's name
;
; Outputs:
;	SI = newStart, CX = length (including the null)
;
; Modifies:
;	AL, CX, SI, DI
;
; Called by:
;	decide, findNew
;
DEFPROC	newLen
	mov	si,[newStart]
	mov	di,si
	mov	al,0
	mov	cx,-1
	repne	scasb
	not	cx
	ret
ENDPROC	newLen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copyOld
;
; Copy the entries that we're keeping to the temporary file.  A ZIP entry gets
; a new local header, from its central one, without any "extra" data (or a
; data descriptor; see findData).
;
; Inputs:
;	None
;
; Outputs:
;	None (it doesn't return if there's an error)
;
; Modifies:
;	Any
;
; Called by:
;	addArc
;
DEFPROC	copyOld
	cmp	[oldArc],0
	jne	cp0
cp9:	ret
cp0:	call	rewind
	sub	bx,bx
cp1:	push	bx
	call	nextEntry
	pop	bx
	jnc	cp1a
	jz	cp9			; that was the last one
	jmp	cd8			; (the archive is damaged)
cp1a:
	mov	es,[listSeg]
	mov	ah,es:[bx]		; AH = what happens to this entry
	lea	di,[bx+1]
	mov	al,0
	mov	cx,-1
	repne	scasb
	mov	bx,di			; BX -> the next one
	push	ds
	pop	es
	cmp	ah,LIST_NEW		; is it being replaced?
	je	cp1			; yes
	push	bx
	cmp	[isZip],0
	je	cp5
	mov	si,offset entBuf + CH_VERSION
	mov	di,offset work
	mov	ax,SIG_PK
	stosw
	mov	ax,SIG_LOC
	stosw
	mov	cx,(LH_XLEN - LH_VERSION) / 2
	rep	movsw
	sub	ax,ax
	stosw				; LH_XLEN
	and	byte ptr work[LH_FLAGS],NOT 08h
	mov	si,offset entBuf + size CENHDR
	mov	cx,word ptr work[LH_NAMELEN]
	cmp	cx,NAME_LEN		; (all that nextZIP read)
	jbe	cp2
	mov	cx,NAME_LEN
	mov	word ptr work[LH_NAMELEN],cx
cp2:	rep	movsb
	mov	dx,offset work
	mov	cx,di
	sub	cx,dx
	call	writeTmp
	call	findData
	jc	cp7
	jmp	short cp6
cp5:	mov	cx,size ARCHDR
	cmp	entBuf[AH_TYPE],1	; does it have the last field?
	jne	cp5a			; yes
	sub	cx,4
cp5a:	mov	dx,offset entBuf
	call	writeTmp
cp6:	call	copyData
	pop	bx
	jmp	cp1
cp7:	jmp	short cd8
ENDPROC	copyOld

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copyData
;
; Copy the current entry's data from the archive to the temporary file.
;
; Inputs:
;	entPos and entCSize
;
; Outputs:
;	None (it doesn't return if there's an error)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	copyOld
;
DEFPROC	copyData
	mov	dx,[entPos].LW
	mov	cx,[entPos].HW
	mov	bx,[arcHdl]
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	cd8
	mov	si,[entCSize].LW
	mov	di,[entCSize].HW
cd1:	mov	cx,WORK_LEN
	test	di,di
	jnz	cd2
	cmp	si,cx
	jae	cd2
	mov	cx,si
	jcxz	cd9
cd2:	mov	dx,offset work
	mov	bx,[arcHdl]
	mov	ah,DOS_HDL_READ
	int	21h
	jc	cd8
	cmp	ax,cx			; is the archive too short?
	mov	ax,0
	jne	cd8			; yes
	call	writeTmp
	sub	si,cx
	sbb	di,0
	jmp	cd1
cd8:	mov	si,[args+4]
	jmp	arcFatal
cd9:	ret
ENDPROC	copyData

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addFile
;
; Add a new file to the temporary file (unless the answer was no): a header,
; whose sizes and CRC are filled in after the file is compressed or stored (see
; encode).  Like COPY, print its name if there could be more than one file.
;
; Inputs:
;	srcPath and outName have the file's names, and BP -> its FFB
;
; Outputs:
;	None (it doesn't return if there's an error, other than one opening the
;	file, which is reported)
;
; Modifies:
;	Any but BP
;
; Called by:
;	walk (via walkFn)
;
DEFPROC	addFile
	call	findNew
	jc	af1
	mov	es,[listSeg]
	cmp	byte ptr es:[bx],LIST_ASKED
	push	ds
	pop	es
	jne	af1
	ret				; it's not wanted
af1:	mov	si,offset srcPath
	cmp	[srcWild],0
	je	af2
	PRINTF	<"%s",13,10>,si
af2:	mov	si,offset srcPath
	mov	dx,si
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jnc	af3
	mov	[errVerb],offset VERB_OPEN
	jmp	arcError		; (and go on to the next one)
af3:	mov	[srcHdl],ax
	mov	ax,word ptr [bp].FFB_SIZE
	mov	[srcSize].LW,ax
	mov	ax,word ptr [bp].FFB_SIZE+2
	mov	[srcSize].HW,ax
	call	makeHdr			; CX = its length
	mov	si,offset tmpPos
	mov	di,offset hdrPos
	movsw
	movsw
	mov	dx,offset entBuf
	call	writeTmp
	mov	si,offset tmpPos
	mov	di,offset dataPos
	movsw
	movsw
	push	bp
	call	encode			; AL = 0 if the file was stored
	pop	bp
;
; Now fill in the header, write it again, and go back to the end.
;
	mov	si,offset encCRC
	cmp	[isZip],0
	je	af5
	cbw				; AX = 0 or ZIP_SHRINK
	mov	word ptr entBuf[LH_METHOD],ax
	mov	di,offset entBuf + LH_CRC
	mov	cx,6
	rep	movsw			; LH_CRC, LH_CSIZE, and LH_SIZE
	jmp	short af6
af5:	mov	ah,ARC_STORE
	test	al,al
	jz	af5a
	mov	ah,ARC_CRUNCH
af5a:	mov	entBuf[AH_TYPE],ah
	lodsw
	mov	word ptr entBuf[AH_CRC],ax
	lodsw
	mov	di,offset entBuf + AH_CSIZE
	movsw
	movsw
	mov	di,offset entBuf + AH_SIZE
	movsw
	movsw
af6:	push	[tmpPos].HW
	push	[tmpPos].LW
	mov	si,offset hdrPos
	mov	di,offset tmpPos
	movsw
	movsw
	call	seekTmp
	mov	dx,offset entBuf
	mov	cx,[hdrLen]
	call	writeTmp
	pop	[tmpPos].LW
	pop	[tmpPos].HW
	call	seekTmp
	mov	bx,[srcHdl]
	mov	ah,DOS_HDL_CLOSE
	int	21h
	ret
ENDPROC	addFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; makeHdr
;
; Make the header of a new entry, without its sizes or CRC.  A ZIP file's names
; have slashes between their parts, and an ARC file's are at most 12
; characters.
;
; Inputs:
;	newStart -> name
;	BP -> FFB
;
; Outputs:
;	entBuf = header, CX = hdrLen = its length
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	addFile
;
DEFPROC	makeHdr
	mov	di,offset entBuf
	mov	si,[newStart]
	cmp	[isZip],0
	je	mh5
	mov	ax,SIG_PK
	stosw
	mov	ax,SIG_LOC
	stosw
	mov	ax,10			; LH_VERSION (1.0)
	stosw
	sub	ax,ax
	stosw				; LH_FLAGS
	stosw				; LH_METHOD
	mov	ax,[bp].FFB_TIME
	stosw
	mov	ax,[bp].FFB_DATE
	stosw
	sub	ax,ax
	mov	cx,(size LOCHDR - LH_CRC) / 2
	rep	stosw			; LH_CRC through LH_XLEN
	mov	bx,di
mh1:	lodsb
	cmp	al,[pathChar]
	jne	mh2
	mov	al,'/'
mh2:	stosb
	test	al,al
	jnz	mh1
	dec	di
	mov	ax,di
	sub	ax,bx
	mov	word ptr entBuf[LH_NAMELEN],ax
	jmp	short mh9
mh5:	mov	ax,(ARC_STORE SHL 8) OR ARC_MARK
	stosw
	mov	cx,12
mh6:	lodsb
	test	al,al
	jz	mh7
	stosb
	loop	mh6
mh7:	inc	cx			; CX = nulls to pad the name with
	sub	ax,ax
	rep	stosb
	stosw				; AH_CSIZE
	stosw
	mov	ax,[bp].FFB_DATE
	stosw
	mov	ax,[bp].FFB_TIME
	stosw
	sub	ax,ax
	stosw				; AH_CRC
	stosw				; AH_SIZE
	stosw
mh9:	mov	cx,di
	sub	cx,offset entBuf
	mov	[hdrLen],cx
	ret
ENDPROC	makeHdr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; finish
;
; Finish the temporary file: for an ARC file, the header that ends it; for a
; ZIP file, a central directory header for each local header, and the record
; that ends the directory.  Then it replaces the archive.
;
; Inputs:
;	None
;
; Outputs:
;	None (it doesn't return if there's an error)
;
; Modifies:
;	Any
;
; Called by:
;	addArc
;
DEFPROC	finish
	cmp	[isZip],0
	jne	fn1
	mov	ax,ARC_MARK
	push	ax
	mov	dx,sp
	mov	cx,2
	call	writeTmp
	pop	ax
	jmp	fn8
fn1:	mov	si,offset tmpPos
	mov	di,offset cenPos
	movsw
	movsw
	sub	ax,ax
	mov	[hdrPos].LW,ax		; position of the first local header
	mov	[hdrPos].HW,ax
fn2:	mov	ax,[hdrPos].LW
	mov	dx,[hdrPos].HW
	cmp	dx,[cenPos].HW
	jne	fn3
	cmp	ax,[cenPos].LW
fn3:	jae	fn6			; that was the last one
	xchg	dx,ax
	xchg	cx,ax
	mov	bx,[tmpHdl]
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	fn4
	mov	dx,offset entBuf
	mov	cx,size LOCHDR + NAME_LEN
	mov	ah,DOS_HDL_READ
	int	21h
	jnc	fn5
fn4:	jmp	wt7
fn5:	mov	di,offset work
	mov	ax,SIG_PK
	stosw
	mov	ax,SIG_CEN
	stosw
	mov	ax,10			; CH_MADE (1.0)
	stosw
	mov	si,offset entBuf + LH_VERSION
	mov	cx,(size LOCHDR - LH_VERSION) / 2
	rep	movsw
	sub	ax,ax
	mov	cx,(CH_LOCAL - CH_CLEN) / 2
	rep	stosw
	mov	si,offset hdrPos
	movsw				; CH_LOCAL
	movsw
	mov	cx,word ptr entBuf[LH_NAMELEN]
	mov	si,offset entBuf + size LOCHDR
	rep	movsb
	mov	ax,size LOCHDR
	add	ax,word ptr entBuf[LH_NAMELEN]
	add	ax,word ptr entBuf[LH_CSIZE]
	mov	dx,word ptr entBuf[LH_CSIZE+2]
	adc	dx,cx			; (CX is zero)
	add	[hdrPos].LW,ax		; position of the next one
	adc	[hdrPos].HW,dx
	call	seekTmp
	mov	dx,offset work
	mov	cx,di
	sub	cx,dx
	call	writeTmp
	inc	[cenCount]
	jmp	fn2
fn6:	mov	di,offset work
	mov	ax,SIG_PK
	stosw
	mov	ax,SIG_END
	stosw
	sub	ax,ax
	stosw
	stosw
	mov	ax,[cenCount]
	stosw
	stosw				; EH_COUNT
	mov	ax,[tmpPos].LW
	sub	ax,[cenPos].LW
	stosw				; EH_LEN
	mov	ax,[tmpPos].HW
	sbb	ax,[cenPos].HW
	stosw
	mov	si,offset cenPos
	movsw				; EH_POS
	movsw
	sub	ax,ax
	stosw				; EH_CLEN
	mov	dx,offset work
	mov	cx,size ENDHDR
	call	writeTmp
;
; The file ends here (even if something was written past here, before a file
; was stored instead; see encode).
;
fn8:	sub	cx,cx
	mov	bx,[tmpHdl]
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	fn9
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jc	fn9
	mov	dx,[args+4]
	cmp	[oldArc],0
	je	fn8a
	mov	bx,[arcHdl]
	mov	ah,DOS_HDL_CLOSE
	int	21h
	mov	ax,DOS_DSK_DELETE SHL 8
	int	21h
	jc	fn9
fn8a:	mov	[errVerb],offset VERB_CREATE
	mov	di,dx
	mov	dx,offset tmpName
	mov	ah,DOS_DSK_RENAME
	int	21h
	jc	wt8
	ret
fn9:	jmp	short wt7
ENDPROC	finish

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; writeTmp
;
; Write to the temporary file, or (seekTmp) go to tmpPos in it.
;
; Inputs:
;	DS:DX -> data, CX = number of bytes (for writeTmp)
;
; Outputs:
;	tmpPos updated (it doesn't return if there's an error)
;
; Modifies:
;	AX, BX (and for seekTmp, CX and DX)
;
; Called by:
;	addFile, copyData, copyOld, encode, finish, flushOut
;
DEFPROC	writeTmp
	mov	bx,[tmpHdl]
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	wt7
	cmp	ax,cx
	mov	ax,ERR_DISKFULL
	jne	wt7
	add	[tmpPos].LW,cx
	adc	[tmpPos].HW,0
	ret
	DEFLBL	seekTmp,near
	mov	dx,[tmpPos].LW
	mov	cx,[tmpPos].HW
	mov	bx,[tmpHdl]
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jnc	wt9
wt7:	mov	[errVerb],offset VERB_WRITE
wt8:	mov	si,[args+4]
	jmp	arcFatal
wt9:	ret
ENDPROC	writeTmp

	even
srcSize		dd	0		; size of the input file
tmpPos		dd	0		; position in the temporary file
dataPos		dd	0		; position of the new entry's data
hdrPos		dd	0		; position of its header
cenPos		dd	0		; position of the central directory
tmpHdl		dw	0		; handle of the temporary file
hdrLen		dw	0		; length of the new entry's header
arcInner	dw	0		; -> path in the archive
arcBase		dw	0		; -> last part of the archive's name
tmpBase		dw	0		; -> last part of tmpName
srcEnd		dw	0		; -> end of srcPath's directory
newStart	dw	0		; -> path in the archive, in outName
newEnd		dw	0		; -> where walk puts a name
walkFn		dw	0		; decide or addFile
listSeg		dw	0		; segment of our list (see makeList)
listEnd		dw	0		; and the end of it
found		dw	0		; number of input files
addCount	dw	0		; and how many are still wanted
cenCount	dw	0		; number of entries in the directory
srcHdl		dw	0		; handle of the input file
dictSeg		dw	0		; segment of the encoders' block
isZip		db	0		; nonzero if the archive is ZIP
oldArc		db	0		; nonzero if the archive exists
srcWild		db	0		; nonzero if there can be more files
srcPat		db	13 dup (0)	; pattern for the input files
	public	srcSize,tmpPos,dataPos,srcHdl,dictSeg,isZip

CODE	ends

	end
