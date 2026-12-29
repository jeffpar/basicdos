;
; BASIC-DOS Archive Utility Disk Images
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Reading the files in an IMG file (a FAT12 or FAT16 disk image, with 512-byte
; sectors, like the ones that VDISK can use), as if it were an archive whose
; files are all stored.
;
; Its directories are read once, by openImg, into a list (see IMGREC) that
; nextIMG goes through, so its entries' positions (see arcPos) are their
; positions in the list.  A file's data is in a chain of clusters, which
; takeRun follows, a run of consecutive clusters at a time.
;
	DOSFUNC equ 1
	include	macros.inc
	include	dosapi.inc
	include	disk.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<readAt,readBuf,setName>
	EXTBYTE	<work,entBuf,sumTab>
	EXTWORD	<arcHdl,arcNext,arcCount,arcLeft>
	EXTLONG	<arcStart,arcPos,entPos>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

fatBuf	equ	sumTab			; (only an ARC file needs sumTab)
;
; Our variables follow fatBuf in sumTab, too, since each is set before it's
; used (fatWin by openImg), and an IMG file never needs sumTab's other CRC
; (the 42 bytes that they need fit in the 510 that fatBuf leaves).
;
imgVars		equ	fatBuf + FAT_WIN
fatWin		equ	dword ptr imgVars	; position of fatBuf in the FAT
fatPos		equ	dword ptr imgVars + 4	; position of the FAT,
rootPos		equ	dword ptr imgVars + 8	; the root directory,
dataPos		equ	dword ptr imgVars + 12	; and the data (in this order)
runPos		equ	dword ptr imgVars + 16	; position of the run
runLeft		equ	word ptr imgVars + 20	; and its bytes left
runNext		equ	word ptr imgVars + 22	; the cluster after it
runCount	equ	word ptr imgVars + 24	; and how many can follow
rootLen		equ	word ptr imgVars + 26	; size of the root directory
clusBytes	equ	word ptr imgVars + 28	; size of a cluster
clusters	equ	word ptr imgVars + 30	; number of clusters
imgSeg		equ	word ptr imgVars + 32	; block with the list
imgEnd		equ	word ptr imgVars + 34	; end of the list
imgTop		equ	word ptr imgVars + 36	; entries set aside
imgSP		equ	word ptr imgVars + 38	; SP for imgErr
clusShift	equ	byte ptr imgVars + 40	; log2 of sectors per cluster
isFat12		equ	byte ptr imgVars + 41	; nonzero if it's FAT12

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkBPB
;
; Check the BPB at the start of the file, and get the layout of the disk from
; it.  It must have 512-byte sectors, a media ID, up to 64 sectors per cluster
; (a power of 2), 1 or 2 FATs, a root directory, and few enough clusters for
; FAT16, which also tells FAT12 (fewer than CLN_FAT12) from FAT16.  A file
; without one could still be a DOS 1.x disk image (see chkOld).
;
; Inputs:
;	arcHdl = handle
;
; Outputs:
;	Carry clear if successful; otherwise, carry set and AX = 0 if the BPB
;	isn't one that we can use, or an error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	openImg
;
DEFPROC	chkBPB
	sub	ax,ax
	cwd
	mov	cx,size BPB + 3
	call	readAt			; SI -> entBuf
	jc	cb9
	cmp	bx,cx
	jb	cb8
	add	si,3			; SI -> BPB
	cmp	[si].BPB_SECBYTES,512	; is there a BPB?
	je	cb0			; yes
	call	chkOld			; no, so is it a DOS 1.x image?
	jc	cb8			; no
cb0:	cmp	[si].BPB_MEDIA,0F0h	; is it a media ID?
	jb	cb8			; no
	mov	al,[si].BPB_CLUSSECS
	mov	cl,0
cb1:	shr	al,1
	jc	cb2
	inc	cx
	cmp	cl,6
	jbe	cb1
cb8:	sub	ax,ax
	stc
cb9:	ret
cb2:	jnz	cb8			; (more than one bit is set)
	mov	[clusShift],cl
	mov	ax,512
	shl	ax,cl
	mov	[clusBytes],ax
	mov	ax,[si].BPB_FATSECS
	mov	cl,[si].BPB_FATS
	dec	cx
	cmp	cl,1			; 1 or 2 FATs?
	ja	cb8			; no
	shl	ax,cl
	xchg	bx,ax			; BX = sectors in the FATs
	mov	ax,[si].BPB_RESSECS
	mov	di,offset fatPos
	call	setPos
	add	ax,bx
	call	setPos			; rootPos
	xchg	bx,ax			; BX = first sector of the root
	mov	ax,[si].BPB_DIRENTS
	dec	ax
	cmp	ax,7FFh			; 1 to 2047 entries?
	jae	cb8			; no
	inc	ax
	mov	dx,ax
	mov	cl,5
	shl	dx,cl
	mov	[rootLen],dx
	add	ax,15
	dec	cx
	shr	ax,cl			; AX = sectors in the root
	add	ax,bx			; AX = first data sector
	call	setPos			; dataPos
	mov	cx,[si].BPB_DISKSECS
	cwd				; (AX < 8000h, so DX = 0)
	test	cx,cx
	jnz	cb3
	mov	cx,[si].BPB_LARGESECS.LW
	mov	dx,[si].BPB_LARGESECS.HW
cb3:	sub	cx,ax
	sbb	dx,0			; DX:CX = data sectors
	jb	cb8
	mov	al,[clusShift]
	jmp	short cb5
cb4:	shr	dx,1
	rcr	cx,1
	dec	ax
cb5:	test	al,al
	jnz	cb4			; DX:CX = clusters
	test	dx,dx
	jnz	cb8
	cmp	cx,CLN_FAT16		; too many for FAT16?
	jae	cb8			; yes
	mov	[clusters],cx
	cmp	cx,CLN_FAT12
	sbb	al,al
	mov	[isFat12],al
	clc
	ret
ENDPROC	chkBPB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkOld
;
; A 160K or 320K disk image from DOS 1.x has no BPB, so like VDISK.SYS, we
; use the BPB of the diskette that has its media ID (FEh or FFh, in the first
; byte of its FAT), if the file is the size of that diskette.
;
; Inputs:
;	SI -> BPB (in entBuf)
;
; Outputs:
;	Carry clear if successful (and the BPB is set); otherwise, carry set
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	chkBPB
;
DEFPROC	chkOld
	mov	bx,[arcHdl]
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = size of the file
	jc	co9
	mov	di,offset OLD_160K
	cmp	ax,8000h		; 160K?
	jne	co1			; no
	cmp	dx,2
	je	co2			; yes
co1:	mov	di,offset OLD_320K
	test	ax,ax			; 320K?
	jnz	co8			; no
	cmp	dx,5
	jne	co8			; no
co2:	mov	ax,512
	cwd
	mov	cx,1
	call	readAt			; entBuf = media ID (SI -> entBuf)
	jc	co9
	mov	al,byte ptr [di+BPB_MEDIA-BPB_SECBYTES]
	cmp	[si],al			; is it this diskette's?
	jne	co8			; no
	add	si,BPB_SECBYTES + 3
	xchg	si,di
	mov	cx,BPB_FATSECS + 2 - BPB_SECBYTES
	rep	movsb
	sub	di,BPB_FATSECS + 2
	mov	si,di			; SI -> BPB again (carry clear)
	ret
co8:	stc
co9:	ret
ENDPROC	chkOld
;
; The BPB fields (BPB_SECBYTES through BPB_FATSECS) of DOS 1.x's 160K and 320K
; diskettes (the last byte of OLD_160K is the first byte of OLD_320K)
;
OLD_160K	dw	512
		db	1
		dw	1
		db	2
		dw	64,320
		db	0FEh
		db	1
OLD_320K	dw	512
		db	2
		dw	1
		db	2
		dw	112,640
		db	0FFh
		dw	1

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setPos
;
; Store the position of a sector.
;
; Inputs:
;	AX = sector
;	DI -> where to store it
;
; Outputs:
;	DI -> after it
;
; Modifies:
;	DX, DI
;
; Called by:
;	openImg
;
DEFPROC	setPos
	push	ax
	mov	dx,512
	mul	dx
	stosw
	xchg	ax,dx
	stosw
	pop	ax
	ret
ENDPROC	setPos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openImg
;
; If the file begins with a BPB that we can use (see chkBPB), read its
; directories into a list (see walkDir), in a block of up to 64K, which is
; then reduced to what the list needs.
;
; Inputs:
;	arcHdl = handle
;
; Outputs:
;	Carry clear if successful (and arcNext, arcStart, and arcCount are
;	set); otherwise, carry set and AX = 0 if it's not an IMG file that we
;	can read, or an error code
;
; Modifies:
;	Any
;
; Called by:
;	openArc
;
DEFPROC	openImg
	call	chkBPB
	jc	oi9
;
; An error while reading the directories (eg, no memory, or a name that's too
; long) discards the block, and returns to our caller (see imgErr).
;
	mov	[imgSP],sp
	mov	bx,0FFFh
	mov	ax,DOS_MEM_ALLOC SHL 8
	int	21h
	jnc	oi1
	mov	ax,DOS_MEM_ALLOC SHL 8	; BX = largest size available
	int	21h
	jc	oi9
oi1:	mov	[imgSeg],ax
	mov	es,ax
	mov	cl,4
	shl	bx,cl
	mov	[imgTop],bx
	mov	[fatWin].HW,bx		; (any value from 2 to 0FFFEh makes
					; fatNext read the FAT, the first time)
	mov	ax,IR_NAME + 2
	call	chkRoom
	sub	ax,ax
	mov	di,ax
	mov	cx,(IR_NAME + 2) / 2
	rep	stosw			; the root's record
	mov	[imgEnd],di
	mov	[arcStart].LW,di
	mov	bp,ax
	call	walkDir
	mov	bx,[imgEnd]
	add	bx,15
	mov	cl,4
	shr	bx,cl
	mov	ah,DOS_MEM_REALLOC
	int	21h
	push	ds
	pop	es
	mov	[arcNext],offset nextIMG
	inc	[isImg]
	clc
oi9:	ret
ENDPROC	openImg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkRoom
;
; Make sure that the block has room for something more, between the end of the
; list and the subdirectories' entries that walkDir has set aside.
;
; Inputs:
;	AX = bytes needed
;
; Outputs:
;	None (if there isn't room, it goes to imgErr)
;
; Modifies:
;	AX
;
; Called by:
;	addImg, openImg, walkDir
;
DEFPROC	chkRoom
	add	ax,[imgEnd]
	jc	cr8
	cmp	ax,[imgTop]
	jbe	cr9
cr8:	mov	ax,ERR_NOMEMORY
	jmp	short imgErr
;
; We discard the block, and return to openImg's caller, with carry set and
; AX = an error code (or for imgBad, 0).
;
imgBad:	sub	ax,ax
imgErr:	mov	sp,[imgSP]
	push	ax
	mov	es,[imgSeg]
	mov	ah,DOS_MEM_FREE
	int	21h
	push	ds
	pop	es
	pop	ax
	stc
cr9:	ret
ENDPROC	chkRoom

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; walkDir
;
; Add a record for each file in a directory (except for deleted entries, volume
; labels, and hidden and system files), and then for each subdirectory (except
; "." and ".."), followed by the records of everything in it, so the records
; are in the same order as COMMAND's DIR /S lists them.  Until then, each
; subdirectory's entry is set aside at the top of the block (see imgTop).
;
; Inputs:
;	ES:BP -> directory's record
;
; Outputs:
;	None (an error goes to imgErr)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	openImg, walkDir
;
DEFPROC	walkDir
	lea	di,[bp+IR_NAME]
	mov	cx,IMG_PATH - 13
	mov	al,0
	repne	scasb			; is there room for another name?
	jne	imgBad			; no
	mov	ax,es:[bp].IR_CLN
	call	setRun
	push	[imgTop]		; the end of the entries set aside
wd1:	mov	cx,IMG_CHUNK
	call	takeRun			; DX:AX = position, CX = bytes
	jc	wd5			; (the end of the directory)
	mov	si,offset work
	call	readBuf			; BX = bytes read
	jc	imgErr
	and	bx,NOT (size DIRENT - 1)
wd2:	test	bx,bx
	jz	wd1
	mov	al,[si]
	test	al,al			; the end of the directory?
	jz	wd5			; yes
	cmp	al,0E5h			; a deleted entry?
	je	wd4			; yes
	cmp	al,'.'			; "." or ".."?
	je	wd4			; yes
	mov	al,[si].DIR_ATTR
	test	al,DIRATTR_VOLUME+DIRATTR_HIDDEN+DIRATTR_SYSTEM
	jnz	wd4
	test	al,DIRATTR_SUBDIR
	jnz	wd3
	call	addImg
	jmp	short wd4
wd3:	mov	ax,size DIRENT
	call	chkRoom
	sub	[imgTop],size DIRENT
	mov	di,[imgTop]
	mov	cx,size DIRENT / 2
	push	si
	rep	movsw			; set the subdirectory's entry aside
	pop	si
wd4:	add	si,size DIRENT
	sub	bx,size DIRENT
	jmp	wd2
wd5:	pop	bx			; BX -> after the first one set aside
	push	bx
wd6:	cmp	bx,[imgTop]		; any more?
	jbe	wd9			; no
	sub	bx,size DIRENT
	push	bx
	push	bp
	push	es
	pop	ds			; DS = imgSeg
	mov	si,bx
	push	ss			; (CS isn't writable in protected mode)
	pop	es
	mov	di,offset entBuf
	mov	cx,size DIRENT / 2
	rep	movsw			; copy the entry to entBuf
	push	ds
	pop	es			; ES = imgSeg
	push	ss
	pop	ds
	mov	si,offset entBuf
	push	[imgEnd]
	call	addImg
	pop	bp			; BP -> the subdirectory's record
	call	walkDir
	pop	bp
	pop	bx
	jmp	wd6
wd9:	pop	[imgTop]		; (they're done)
	ret
ENDPROC	walkDir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addImg
;
; Add a record for a directory entry.
;
; Inputs:
;	DS:SI -> DIRENT
;	ES:BP -> its directory's record
;
; Outputs:
;	None (an error goes to imgErr)
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	walkDir
;
DEFPROC	addImg
	mov	ax,IR_NAME + IMG_PATH
	call	chkRoom
	mov	di,[imgEnd]
	push	si
	add	si,DIR_TIME
	mov	cx,5
	rep	movsw			; IR_TIME, IR_DATE, IR_CLN, and IR_SIZE
	push	ds
	push	es
	pop	ds
	lea	si,[bp+IR_NAME]
ai1:	lodsb				; the directory's name
	stosb
	test	al,al
	jnz	ai1
	dec	di
	pop	ds
	pop	si
	push	si
	mov	cl,11
ai2:	lodsb				; then the entry's name
	cmp	cl,3			; (and its extension, if any)
	jne	ai3
	cmp	al,' '
	je	ai5
	mov	byte ptr es:[di],'.'
	inc	di
ai3:	cmp	al,' '
	je	ai4
	stosb
ai4:	loop	ai2
ai5:	pop	si
	test	[si].DIR_ATTR,DIRATTR_SUBDIR
	jz	ai6
	mov	al,'\'			; and after a directory, a backslash
	stosb
ai6:	mov	al,0
	stosb
	mov	[imgEnd],di
	inc	[arcCount]
	ret
ENDPROC	addImg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextIMG
;
; Get the next entry in an IMG file, from its list.
;
; Inputs:
;	arcPos = position of its record
;	arcLeft = number of entries left
;
; Outputs:
;	See nextEntry.  entPos is its first cluster (see imgData), and its
;	method is "stored" (see decode, which has no CRC to check).
;
; Modifies:
;	Any
;
; Called by:
;	nextEntry
;
DEFPROC	nextIMG
	sub	[arcLeft],1
	jc	ni8
	mov	si,[arcPos].LW
	mov	di,offset entBuf
	mov	cx,IR_NAME
	push	ds
	mov	ds,[imgSeg]
	rep	movsb
ni1:	lodsb
	stosb
	test	al,al
	jnz	ni1
	pop	ds
	mov	[arcPos].LW,si
	mov	cx,di
	sub	cx,offset entBuf + IR_NAME + 1	; CX = length of the name
	mov	si,offset entBuf
	mov	di,offset entPos	; (the start of ENTRY)
	mov	ax,[si].IR_CLN
	stosw				; entPos
	sub	ax,ax
	stosw
	mov	ax,[si].IR_SIZE.LW
	mov	dx,[si].IR_SIZE.HW
	stosw				; entCSize
	xchg	ax,dx
	stosw
	xchg	ax,dx
	stosw				; entSize
	xchg	ax,dx
	stosw
	add	di,4			; (entCRC isn't used)
	movsw				; entTime
	movsw				; entDate
	mov	ax,(ENTF_NOCRC SHL 8) OR METH_ZIP
	stosw				; entMethod and entFlags
	add	si,IR_NAME - IR_CLN
	jmp	setName
ni8:	sub	ax,ax			; there aren't any more (ZF is set)
	stc
	ret
ENDPROC	nextIMG

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; imgData
;
; Get ready to read the current entry's data, with takeRun.  The position that
; decode starts reading from is never used (but it's 0, so that the reads are
; aligned the same way as the image's sectors).
;
; Inputs:
;	entPos = first cluster
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	findData
;
DEFPROC	imgData
	sub	ax,ax
	xchg	ax,[entPos].LW		; (fall into setRun)
ENDPROC	imgData

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setRun
;
; Start a chain of clusters (or for the root directory, its sectors).
;
; Inputs:
;	AX = first cluster (0 for the root directory)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX
;
; Called by:
;	imgData, walkDir
;
DEFPROC	setRun
	mov	[runNext],ax
	mov	cx,[clusters]
	mov	[runCount],cx
	sub	cx,cx
	test	ax,ax
	jnz	sr9
	mov	cx,[rootLen]
	mov	ax,[rootPos].LW
	mov	[runPos].LW,ax
	mov	ax,[rootPos].HW
	mov	[runPos].HW,ax
sr9:	mov	[runLeft],cx
	ret
ENDPROC	setRun

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; takeRun
;
; Get the position of the next bytes in the chain, which are in the current
; run, or if that's done, in the next one.
;
; Inputs:
;	CX = most bytes wanted
;
; Outputs:
;	If carry clear, DX:AX = position, and CX = number of bytes; otherwise,
;	the chain has ended
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	fill, walkDir
;
DEFPROC	takeRun
	cmp	[runLeft],0		; anything left in the run?
	jne	tr1			; yes
	call	nextRun
	jc	tr9
tr1:	cmp	cx,[runLeft]
	jbe	tr2
	mov	cx,[runLeft]
tr2:	sub	[runLeft],cx
	mov	ax,[runPos].LW
	mov	dx,[runPos].HW
	add	[runPos].LW,cx
	adc	[runPos].HW,0
tr9:	ret
ENDPROC	takeRun

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextRun
;
; Start the next run of the chain: the next cluster, and each cluster that
; follows it on the disk, too.  No chain can have more clusters than the disk
; does (see runCount), so a chain that loops ends, too.
;
; Inputs:
;	runNext = next cluster
;
; Outputs:
;	If carry clear, runPos and runLeft are set; otherwise, the chain has
;	ended
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	takeRun
;
DEFPROC	nextRun
	mov	ax,[runNext]
	mov	bx,ax
	dec	bx
	dec	bx
	cmp	bx,[clusters]		; is it a cluster?
	cmc
	jc	nr9			; no
	xchg	ax,bx
	mul	[clusBytes]
	add	ax,[dataPos].LW
	adc	dx,[dataPos].HW
	mov	[runPos].LW,ax
	mov	[runPos].HW,dx
	xchg	ax,bx			; AX = cluster
nr1:	mov	bx,[clusBytes]
	add	[runLeft],bx
	push	ax
	call	fatNext			; AX = next cluster
	pop	bx
	dec	[runCount]
	jnz	nr2
	sub	ax,ax			; (no more can follow)
nr2:	inc	bx
	cmp	ax,bx			; is it the next one on the disk, too?
	jne	nr3			; no
	mov	dx,[runLeft]
	add	dx,[clusBytes]		; is there room for it in the run?
	jnc	nr1			; yes
nr3:	mov	[runNext],ax
	clc
nr9:	ret
ENDPROC	nextRun

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fatNext
;
; Get a cluster's FAT entry, from the part of the FAT in fatBuf, after reading
; the part with that entry, if necessary.
;
; Inputs:
;	AX = cluster
;
; Outputs:
;	AX = FAT entry (0 if the FAT couldn't be read)
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	nextRun
;
DEFPROC	fatNext
	push	cx
	push	si
	push	ax
	sub	dx,dx
	cmp	[isFat12],dl
	jne	fn1
	add	ax,ax			; DX:AX = cluster * 2 (FAT16)
	adc	dx,dx
	jmp	short fn2
fn1:	mov	si,ax
	shr	si,1
	add	ax,si			; or cluster * 1.5 (FAT12)
fn2:	mov	si,ax
	mov	cx,dx			; CX:SI = offset of the entry
	sub	ax,[fatWin].LW
	sbb	dx,[fatWin].HW
	jnz	fn3
	cmp	ax,FAT_WIN - 1		; are both of its bytes in fatBuf?
	jb	fn4			; yes
fn3:	mov	ax,si
	and	ax,NOT 511
	mov	dx,cx
	mov	[fatWin].LW,ax
	mov	[fatWin].HW,dx
	add	ax,[fatPos].LW
	adc	dx,[fatPos].HW
	mov	cx,FAT_WIN
	push	si
	mov	si,offset fatBuf
	call	readBuf
	pop	ax
	jc	fn8
	and	ax,511
fn4:	xchg	bx,ax
	mov	ax,word ptr fatBuf[bx]
	pop	bx			; BX = cluster
	cmp	[isFat12],0
	je	fn9
	shr	bx,1			; an odd cluster?
	jnc	fn5			; no
	mov	cl,4
	shr	ax,cl
fn5:	and	ah,0Fh
fn9:	pop	si
	pop	cx
	ret
fn8:	pop	bx
	sub	ax,ax
	jmp	fn9
ENDPROC	fatNext

	DEFBYTE	isImg,0			; nonzero if it's an IMG file

CODE	ends

	end
