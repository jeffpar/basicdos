;
; BASIC-DOS Archive Utility Directories
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Finding the entries (files and directories) in an archive.
;
; An ARC file is just a series of entries, each a header followed by its data,
; and then a header with a type of zero.  A ZIP file has a header before each
; file's data, too, but the list of everything in it (with all the sizes, which
; the first header might not have) is its central directory, near the end, and
; that's followed by a record that says where the directory is.
;
; arcimg.asm and arc7z.asm do the same things for IMG and 7Z files.
;
	DOSFUNC equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<imgData,initCRC,openImg>
	IF	ENABLE_7Z
	EXTNEAR	<find7Z,next7Z,open7Z>
	ENDIF
	EXTBYTE	<work,entBuf,entName,pathChar,isImg>
	EXTWORD	<arcHdl>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

;
; The ENDHDR is found by reading blocks from the end of the file, until the
; longest comment that it could have.
;
SCAN_LEN	equ	4096
SCAN_STEP	equ	SCAN_LEN - size ENDHDR + 1
SCAN_MAX	equ	17	; blocks

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openArc
;
; Determine the type of an archive, and get ready for nextEntry.  A ZIP file's
; positions aren't necessarily from the start of the file (eg, if it's also a
; program that extracts itself), so arcBase corrects them.  An IMG file is
; checked for before a ZIP file, since a ZIP file could be in it.
;
; Inputs:
;	arcHdl = handle
;
; Outputs:
;	Carry clear if successful; otherwise, carry set and AX = 0 if it's not
;	an archive, or an error code
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	openArc
	sub	ax,ax
	cwd
	mov	cx,SIG_LEN
	call	readAt
	jc	oa9
	cmp	entBuf,ARC_MARK		; does it start with an ARC header?
	jne	oa1			; no
	mov	[arcNext],offset nextARC
	jmp	oa8
oa1:
	IF	ENABLE_7Z
	cmp	word ptr entBuf,SIG_7Z	; is it a 7Z file?
	jne	oa1a
	cmp	word ptr entBuf+2,SIG_7Z2
	jne	oa1a
	cmp	bx,cx			; (with a whole header)
	jne	oa1a
	jmp	open7Z			; yes
	ENDIF
oa1a:	call	openImg			; is it an IMG file?
	jnc	oa11			; yes
	test	ax,ax
	stc
	jnz	oa9			; (an error)
	mov	bx,[arcHdl]
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = size of the file
	jc	oa9
	mov	di,SCAN_MAX
	mov	cx,SCAN_LEN
	sub	ax,cx
	jmp	short oa3
oa2:	sub	ax,SCAN_STEP
oa3:	sbb	dx,0
	jnc	oa4
	sub	ax,ax			; (the first block is always whole)
	cwd
	mov	di,1
oa4:	mov	si,offset work
	call	readBuf			; BX = number of bytes
	jc	oa9
	sub	bx,size ENDHDR
	jb	oa7			; (it's too small)
oa5:	cmp	[bx+si].EH_SIG.LW,SIG_PK
	jne	oa6
	cmp	[bx+si].EH_SIG.HW,SIG_END
	je	oa10
oa6:	dec	bx
	jns	oa5
	dec	di
	jnz	oa2
oa7:	sub	ax,ax			; it's not an archive
	stc
oa9:	ret
;
; The directory should end where the ENDHDR starts, so arcBase is the
; difference between where it starts and where it's supposed to.
;
oa10:	add	ax,bx
	adc	dx,0
	add	si,bx
	sub	ax,[si].EH_LEN.LW
	sbb	dx,[si].EH_LEN.HW
	jb	oa7
	mov	[arcStart].LW,ax
	mov	[arcStart].HW,dx
	sub	ax,[si].EH_POS.LW
	sbb	dx,[si].EH_POS.HW
	mov	[arcBase].LW,ax
	mov	[arcBase].HW,dx
	mov	ax,[si].EH_COUNT
	mov	[arcCount],ax
	mov	[arcNext],offset nextZIP
	DEFLBL	zipCRC,near		; (the same for IMG and 7Z files)
oa11:	mov	[crcPoly].LW,8320h
	mov	[crcPoly].HW,0EDB8h
oa8:	call	initCRC
	DEFLBL	rewind,near		; start with the first entry (again)
	mov	si,offset arcStart
	mov	di,offset arcPos
	movsw
	movsw
	movsw
	clc
	ret
ENDPROC	openArc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readAt
;
; Read part of the archive into entBuf, or (readBuf) another buffer.
;
; Inputs:
;	DX:AX = position
;	CX = number of bytes
;	For readBuf, SI -> buffer
;
; Outputs:
;	If carry clear, BX = number of bytes read; otherwise, AX = error code
;	SI -> buffer
;
; Modifies:
;	BX, SI (and AX, if there's an error)
;
; Called by:
;	findData, nextARC, nextZIP, openArc (also via readBuf)
;
DEFPROC	readAt
	mov	si,offset entBuf
	DEFLBL	readBuf,near
	push	ax
	push	cx
	push	dx
	push	cx
	mov	cx,dx
	xchg	dx,ax
	mov	bx,[arcHdl]
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	pop	cx
	jc	ra1
	mov	dx,si
	mov	ah,DOS_HDL_READ
	int	21h
ra1:	xchg	bx,ax
	pop	dx
	pop	cx
	pop	ax
	jnc	ra2
	xchg	ax,bx
ra2:	ret
ENDPROC	readAt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextEntry
;
; Get the next entry in the archive.
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear, entName (see setName) and everything else in ENTRY are
;	set; otherwise, AX = 0 and ZF is set if there aren't any more, AX = 0
;	and ZF is clear if the archive is damaged, or AX = error code
;
; Modifies:
;	Any
;
; Called by:
;	copyArc, listArc, setInner
;
DEFPROC	nextEntry
	jmp	word ptr [arcNext]
ENDPROC	nextEntry

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextARC
;
; Get the next entry in an ARC file.  If the file ends where there should be a
; header, that's the end of the archive, too.
;
; Inputs:
;	arcPos = position of its header
;
; Outputs:
;	See nextEntry
;
; Modifies:
;	Any
;
; Called by:
;	nextEntry (and next7Z, via noMore)
;
DEFPROC	nextARC
	mov	ax,[arcPos].LW
	mov	dx,[arcPos].HW
	mov	cx,size ARCHDR
	call	readAt
	jnc	na0
	ret
na0:	sub	cx,cx
	test	bx,bx			; the end of the file?
	jz	na7			; yes
	cmp	[si].AH_MARK,ARC_MARK
	jne	na8
	cmp	[si].AH_TYPE,cl		; the end of the archive?
	je	na7			; yes
	mov	cl,size ARCHDR
	mov	bp,AH_SIZE
	cmp	[si].AH_TYPE,1
	jne	na1
	mov	cl,size ARCHDR - 4
	mov	bp,AH_CSIZE		; (it wasn't compressed)
na1:	cmp	bx,cx			; is there an entire header?
	jb	na8			; no
	add	ax,cx
	adc	dx,0
	mov	di,offset ENTRY
	stosw				; set entPos
	xchg	ax,dx
	stosw
	xchg	ax,dx
	add	ax,[si].AH_CSIZE.LW
	adc	dx,[si].AH_CSIZE.HW
	jc	na8
	mov	[arcPos].LW,ax
	mov	[arcPos].HW,dx
	mov	ax,[si].AH_CSIZE.LW
	stosw				; entCSize
	mov	ax,[si].AH_CSIZE.HW
	stosw
	mov	ax,ds:[bp+si]
	stosw				; entSize
	mov	ax,ds:[bp+si+2]
	stosw
	mov	ax,[si].AH_CRC
	stosw				; entCRC
	sub	ax,ax
	stosw
	mov	ax,[si].AH_TIME
	stosw				; entTime
	mov	ax,[si].AH_DATE
	stosw				; entDate
	mov	al,[si].AH_TYPE
	cmp	al,ARC_TYPES
	jbe	na2
	sub	al,ARC_INFO
	cmp	al,ARC_INFOS		; is it a file?
	jb	nextARC			; no
	mov	al,METH_NONE
na2:	cbw				; AH = 0
	stosw				; entMethod and entFlags
	add	si,AH_NAME
	mov	cx,AH_CSIZE - AH_NAME
	jmp	setName
	DEFLBL	noMore,near
na7:	sub	ax,ax			; (ZF is set)
	stc
	ret
na8:	or	ax,1			; (ZF is clear)
	mov	ax,0
	stc
na9:	ret
ENDPROC	nextARC

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextZIP
;
; Get the next entry in a ZIP file, from its central directory.
;
; Inputs:
;	arcPos = position of its header
;	arcLeft = number of entries left
;
; Outputs:
;	See nextEntry.  entPos is the position of the local header (see
;	findData).
;
; Modifies:
;	Any
;
; Called by:
;	nextEntry
;
DEFPROC	nextZIP
	sub	[arcLeft],1
	jc	na7
	mov	ax,[arcPos].LW
	mov	dx,[arcPos].HW
	mov	cx,size CENHDR + NAME_LEN
	call	readAt
	jc	na9
	cmp	bx,size CENHDR
	jb	na8
	cmp	[si].CH_SIG.LW,SIG_PK
	jne	na8
	cmp	[si].CH_SIG.HW,SIG_CEN
	jne	na8
	mov	bx,[si].CH_NAMELEN
	mov	cx,[si].CH_XLEN
	add	ax,size CENHDR
	adc	dx,0
	add	ax,bx
	adc	dx,0
	add	ax,cx
	adc	dx,0
	add	ax,[si].CH_CLEN
	adc	dx,0
	mov	[arcPos].LW,ax
	mov	[arcPos].HW,dx
	push	si
	mov	di,offset ENTRY
	mov	ax,[si].CH_LOCAL.LW
	mov	dx,[si].CH_LOCAL.HW
	add	ax,[arcBase].LW
	adc	dx,[arcBase].HW
	stosw				; set entPos
	xchg	ax,dx
	stosw
	mov	ax,[si].CH_METHOD
	mov	dx,[si].CH_FLAGS
	push	[si].CH_DATE
	push	[si].CH_TIME
	push	[si].CH_CRC.HW
	push	[si].CH_CRC.LW
	add	si,CH_CSIZE
	mov	cx,4
	rep	movsw			; entCSize and entSize
	mov	cl,4
nz1:	pop	word ptr [di]		; entCRC, entTime, and entDate
	inc	di
	inc	di
	loop	nz1
	cmp	ax,8
	ja	nz2
	cmp	al,7
	je	nz2
	add	al,METH_ZIP
	jmp	short nz3
nz2:	mov	al,METH_NONE
nz3:	mov	ah,dl
	and	ah,ENTF_CRYPT OR ENTF_BIT1 OR ENTF_BIT2
	stosw				; entMethod and entFlags
	pop	si
	add	si,size CENHDR
	mov	cx,NAME_LEN
	cmp	bx,cx
	jae	setName
	mov	cx,bx			; (fall into setName)
ENDPROC	nextZIP

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setName
;
; Make an entry's name one that DOS can use, and store it in entName, with the
; path char after each directory (including the last one, if the entry is a
; directory).  Each directory or file in it is limited to 8 characters and an
; extension of 3, in upper case, and any other character that DOS doesn't allow
; becomes an underscore.
;
; This also makes the name safe to use: periods at the start are dropped (so
; there's never a ".."), and so is an empty name (eg, before a path char at the
; start).
;
; Inputs:
;	SI -> name (which may be null-terminated)
;	CX = length
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	next7Z, nextARC, nextIMG, nextZIP (falls into it)
;
DEFPROC	setName
	mov	di,offset entName
sn1:	mov	bx,di			; BX -> start of this part of the path
	mov	dx,8			; DL = characters left (DH = extension)
sn2:	jcxz	sn8
	dec	cx
	lodsb
	test	al,al
	jz	sn8
	cmp	al,'/'
	je	sn7
	cmp	al,'\'
	je	sn7
	cmp	al,'.'
	jne	sn3
	cmp	di,bx			; a period at the start?
	je	sn2			; yes
	mov	dl,0
	test	dh,dh			; already in the extension?
	jnz	sn2			; yes
	mov	dx,(1 SHL 8) OR 3
	jmp	short sn6
sn3:	dec	dl
	js	sn4a
	cmp	al,'a'
	jb	sn4
	cmp	al,'z'
	ja	sn5
	sub	al,20h
sn4:	push	cx
	push	di
	mov	di,offset BAD_CHARS
	mov	cx,BAD_LEN
	repne	scasb
	pop	di
	pop	cx
	je	sn5
	cmp	al,20h
	ja	sn6
sn5:	cmp	al,7Eh			; ("{", "}", and "~" are allowed)
	je	sn6
	cmp	al,'{'
	je	sn6
	cmp	al,'}'
	je	sn6
	mov	al,'_'
sn6:	stosb
	jmp	sn2
sn4a:	inc	dl
	jmp	sn2
sn7:	call	sn9
	je	sn1			; (there's nothing here)
	mov	al,[pathChar]
	stosb
	jmp	sn1
sn8:	call	sn9
	mov	byte ptr [di],0
	ret				; (carry is clear)
;
; If this part of the path ends with a period, remove it.
;
sn9:	cmp	di,bx			; is there anything here?
	je	sn10			; no
	cmp	byte ptr [di-1],'.'
	clc
	jne	sn10
	dec	di
	test	di,di			; (it's not zero)
sn10:	ret
ENDPROC	setName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findData
;
; For a file in a ZIP archive, change entPos to the position of its data, which
; is after its local header (whose "extra" data can be different).  For a file
; in an IMG file, see imgData, and in a 7Z file, find7Z.
;
; Inputs:
;	entPos = position of the local header (or for ARC, of the data)
;
; Outputs:
;	Carry clear if successful; otherwise, carry set and AX = 0 if there's
;	no local header, or an error code
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	extract
;
DEFPROC	findData
	cmp	[isImg],0
	jne	fd7
	cmp	[arcNext],offset nextARC
	je	fd9			; (carry is clear)
	IF	ENABLE_7Z
	cmp	[arcNext],offset next7Z
	je	fd6
	ENDIF
	mov	ax,[entPos].LW
	mov	dx,[entPos].HW
	mov	cx,size LOCHDR
	call	readAt
	jc	fd9
	cmp	bx,cx
	jb	fd8
	cmp	[si].LH_SIG.LW,SIG_PK
	jne	fd8
	cmp	[si].LH_SIG.HW,SIG_LOC
	jne	fd8
	add	ax,cx
	adc	dx,0
	add	ax,[si].LH_NAMELEN
	adc	dx,0
	add	ax,[si].LH_XLEN
	adc	dx,0
	mov	[entPos].LW,ax
	mov	[entPos].HW,dx
	ret				; (carry is clear)
	IF	ENABLE_7Z
fd6:	jmp	find7Z
	ENDIF
fd7:	jmp	imgData
fd8:	sub	ax,ax
	stc
fd9:	ret
ENDPROC	findData

BAD_CHARS	db	'"*+,/:;<=>?[\]'
BAD_LEN		equ	$ - BAD_CHARS

	even
crcPoly		dd	0000A001h	; polynomial for the CRC (see initCRC)
arcNext		dw	0		; nextARC, nextZIP, nextIMG, or next7Z
arcStart	dd	0		; position of the first entry's header
arcCount	dw	0		; number of entries (ZIP; must follow
arcPos		dd	0		; arcStart), and the same two things
arcLeft		dw	0		; for the next entry
arcBase		dd	0		; see openArc
;
; What we know about an entry.  nextARC and nextZIP fill this in, in order, and
; decode relies on the order of the sizes.
;
	DEFLBL	ENTRY,word
entPos		dd	0		; position of its data (see findData)
entCSize	dd	0		; size of the data
entSize		dd	0		; size of the file
entCRC		dd	0		; CRC of the file
entTime		dw	0		; its time
entDate		dw	0		; and date
entMethod	db	0		; method (METH_*)
entFlags	db	0		; flags (ENTF_*)
	public	arcNext,arcStart,arcCount,arcPos,arcLeft,crcPoly
	public	entPos,entCSize,entSize,entCRC
	public	entTime,entDate,entMethod,entFlags

CODE	ends

	end
