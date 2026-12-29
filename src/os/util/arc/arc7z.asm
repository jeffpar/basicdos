;
; BASIC-DOS Archive Utility 7Z Directories
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Finding the files in a 7Z file.
;
; Everything about them is in its header, near the end of the file, which is
; usually compressed, too.  It has a list of each kind of thing: the size of
; each piece of compressed data, how each "folder" was compressed (a folder is
; one or more files that were compressed as if they were a single file), the
; number of files in each folder, their sizes, their CRCs, their names, and so
; on.  Any number in it has as many bytes as it needs (see getNum).
;
; So open7Z reads the entire header (up to 64K), makes a list of the folders
; (see FOLD), and then a list of the files (see SZREC), which is what next7Z
; goes through; an entry's position (see arcPos) is its position in that list.
;
; If the header's CRC is correct, then so is everything that we need from it,
; so what we check is only enough to keep a file that isn't what it seems to
; be from making us use memory that isn't ours.
;
; This is all disabled, unless ENABLE_7Z is set (see arc.inc).  To test it,
; make ARCS.7Z with 4 copies of STORE.TXT (from ARCS.ZIP, in
; src/tests/regress), 3 of which are compressed together, so sorting them tests
; going back in a folder:
;
;	7z a -m0=LZMA:d=64k -ms=on ARCS.7Z LZMA.TXT LZMAS.TXT SUB/LZMAS2.TXT
;	7z a -m0=BCJ -m1=LZMA2:d=64k ARCS.7Z LZMA2.TXT
;
; Then put it in src/tests/regress, add it to manifest.txt (and to the ARCS
; files that prep.sh leaves out), and add these lines to ARCS.BAS, before it
; tests TYPE:
;
;	V$ = " 98045851"
;	DIR ARCS.7Z\ /S /V /N /R > ARCS.TMP
;	M$ = "DIR 7Z" : W = 4 : GOSUB 100
;	COPY ARCS.7Z\SUB\LZMAS2.TXT ARCT\7Z.TXT
;	F$ = "ARCT\7Z.TXT" : GOSUB 200
;	DEL F$
;
	DOSFUNC equ 1
	include	macros.inc
	include	dosapi.inc
	include	arc.inc

	IF	ENABLE_7Z

CODE	segment word public 'CODE'

	EXTNEAR	<addCRC,decBad,decErr,decInit,getParas,getProps,loadFold>
	EXTNEAR	<noMore,rewind,setInput,setName,startFold,szMore,szTake,zipCRC>
	EXTBYTE	<work,sumTab,entBuf,crcTab,entMethod,entFlags>
	EXTBYTE	<VERB_DECOMP,VERB_DECRYPT>
	EXTWORD	<decSP,arcNext,arcCount,arcLeft,errVerb,entTime,entDate>
	EXTWORD	<swFlags>
	EXTLONG	<arcPos,crc,entPos,entCSize,entSize,entCRC>
	include	arc7z.inc

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; open7Z
;
; Read a 7Z file's header, and make lists of its folders and files.  If the
; header is compressed, what we get first is just a folder that has the header.
;
; Like decode, any error goes to decBad or decErr, which return to our caller.
;
; Inputs:
;	entBuf = SZHDR
;
; Outputs:
;	See openArc
;
; Modifies:
;	Any
;
; Called by:
;	openArc
;
DEFPROC	open7Z
	push	bp
	mov	[decSP],sp
	call	zipCRC
	mov	[arcNext],offset next7Z
	mov	di,offset szVars
	mov	cx,SZ_VARS / 2
	sub	ax,ax
	rep	stosw
	mov	si,offset entBuf
	mov	di,offset foldBuf	; make a folder that has the header
	mov	ax,[si].SH_POS.LW
	mov	dx,[si].SH_POS.HW
	add	ax,size SZHDR
	adc	dx,cx
	stosw				; FR_POS
	xchg	ax,dx
	stosw
	mov	ax,[si].SH_SIZE.LW
	mov	dx,[si].SH_SIZE.HW
	mov	cl,2
oz1:	stosw				; FR_CSIZE and FR_SIZE
	xchg	ax,dx
	stosw
	xchg	ax,dx
	loop	oz1
	or	ax,dx
	jnz	oz1a
	jmp	oz9			; (it has no files)
oz1a:	lea	si,[si].SH_CRC
	movsw				; FR_CRC
	movsw
	mov	[fldMethod],SZM_STORE
	mov	[fldFlags],FRF_CRC
oz2:	call	loadHdr
	mov	es,[hdrSeg]
	sub	si,si			; ES:SI -> header
	call	getB
	cmp	al,ID_PACKED		; is it compressed?
	jne	oz4			; no
	call	getStreams		; (its blocks are too small to bother
	sub	si,si			; freeing them)
	cmp	[fldEnd],si
	je	ozBad
	call	loadFold
	cmp	[fldMethod],SZM_NONE
	jne	oz2
	mov	dx,offset VERB_DECRYPT
	test	[fldFlags],FRF_CRYPT
	jnz	oz3
	mov	dx,offset VERB_DECOMP
oz3:	mov	[errVerb],dx
	mov	ax,ERR_BADFORMAT
	jmp	decErr
oz4:	cmp	al,ID_HEADER
	jne	ozBad
oz5:	call	getB
	cmp	al,ID_STREAMS
	jne	oz6
	call	getStreams
	jmp	oz5
oz6:	cmp	al,ID_FILES
	jne	oz7
	call	getFiles
	call	makeRecs
	jmp	short oz9
oz7:	test	al,al			; (ID_END)
	jnz	ozBad
oz9:	push	ds
	pop	es
	pop	bp
;
; 7-Zip puts directories first, and files in an order that compresses well, so
; DIR /S sorts them by name, to list each directory once.  With /V, that would
; be slow, since we'd have to decompress a folder again to go back in it.
;
	mov	ax,[swFlags]
	and	ax,SW_S OR SW_V OR SW_SORT
	cmp	ax,SW_S
	jne	oz10
	or	[swFlags],SW_N
oz10:	jmp	rewind
ozBad:	jmp	decBad
ENDPROC	open7Z

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; loadHdr
;
; Decompress a folder that has the header (or part of it) into memory, and
; check its CRC.
;
; Inputs:
;	foldBuf = the folder
;
; Outputs:
;	hdrSeg = segment, and hdrLen = size
;
; Modifies:
;	Any
;
; Called by:
;	open7Z
;
DEFPROC	loadHdr
	call	startFold
	jc	lh8
	call	setInput
	call	decInit
	mov	ax,[fldSizeL]
	mov	dx,[fldSizeH]
	mov	[hdrLen],ax
	call	getMem
	mov	[hdrSeg],ax
	sub	di,di
lh1:	cmp	di,[hdrLen]
	je	lh2
	push	di
	call	szMore
	mov	cx,[rdyCount]
	call	szTake
	mov	bx,offset crc
	mov	di,offset crcTab
	call	addCRC
	pop	di
	mov	es,[hdrSeg]
	rep	movsb
	push	ds
	pop	es
	jmp	lh1
lh2:	test	[fldFlags],FRF_CRC
	jz	lh9
	mov	ax,[crc].LW
	mov	dx,[crc].HW
	not	ax
	not	dx
	cmp	ax,[fldCRCL]
	jne	ozBad
	cmp	dx,[fldCRCH]
	jne	ozBad
lh9:	ret
lh8:	jmp	decErr
ENDPROC	loadHdr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getMem
;
; Allocate a block.
;
; Inputs:
;	DX:AX = size
;
; Outputs:
;	AX = segment (if it's too large, or there isn't enough memory, it goes
;	to decErr)
;
; Modifies:
;	AX, BX
;
; Called by:
;	getFolds, loadHdr, makeRecs
;
DEFPROC	getMem
	test	dx,dx
	jnz	gm8
	xchg	bx,ax
	call	getParas
	mov	ax,DOS_MEM_ALLOC SHL 8
	int	21h
	jc	lh8
	ret
gm8:	mov	ax,ERR_NOMEMORY
	jmp	decErr
ENDPROC	getMem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getB
;
; Get the next byte of the header.
;
; Inputs:
;	ES:SI -> byte
;
; Outputs:
;	AL = byte, and SI updated (if there isn't one, it goes to decBad)
;
; Modifies:
;	AL, SI
;
; Called by:
;	getBits7, getFiles, getFold, getFolds, getNum, getStreams, makeRecs,
;	open7Z
;
DEFPROC	getB
	cmp	si,[hdrLen]
	jae	gb8
	mov	al,es:[si]
	inc	si
	ret
gb8:	jmp	decBad
ENDPROC	getB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getNum, getCnt
;
; Get the next number: the 1 bits at the start of its first byte tell how many
; bytes follow it, which are the low bytes of the number, and the bits after
; the next 0 are its high byte.  So a number can have up to 64 bits, but we
; can't use anything that needs more than 32 (or for getCnt, 16).
;
; Inputs:
;	ES:SI -> number
;
; Outputs:
;	DX:AX = number, or for getCnt, AX (if it's too large, it goes to
;	decBad)
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	getFiles, getFold, getFolds, getStreams, makeRecs
;
DEFPROC	getNum
	push	bx
	push	cx
	push	di
	mov	di,offset numBuf
	mov	cx,5
gn1:	mov	word ptr [di],0
	inc	di
	inc	di
	loop	gn1
	mov	di,offset numBuf
	call	getB
	mov	bl,al			; BL = first byte
	mov	ah,al
	mov	cl,7Fh			; CL = mask for the high byte
gn2:	shl	ah,1
	jnc	gn3
	call	getB
	mov	[di],al
	inc	di
	shr	cl,1
	jmp	gn2
gn3:	and	bl,cl
	mov	[di],bl
	mov	ax,[numBuf+4]
	or	ax,[numBuf+6]
	or	ax,[numBuf+8]
	jnz	gb8
	mov	ax,[numBuf]
	mov	dx,[numBuf+2]
	pop	di
	pop	cx
	pop	bx
	ret
	DEFLBL	getCnt,near
	call	getNum
	test	dx,dx
	jnz	gb8
	ret
ENDPROC	getNum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getBits7
;
; Get a list of bits, which starts with a byte that's nonzero if all of them
; are set, and then there's no list (see BITS).
;
; Inputs:
;	ES:SI -> list
;	BX -> BITS
;	CX = number of bits
;
; Outputs:
;	SI updated, and BC_PTR, BC_MASK, and BC_VAL (which is SI) are set
;
; Modifies:
;	AX, SI
;
; Called by:
;	getCRCs, getFiles
;
DEFPROC	getBits7
	call	getB
	mov	[bx].BC_PTR,1
	mov	[bx].BC_MASK,0
	test	al,al
	jnz	gl1
	mov	[bx].BC_PTR,si
	mov	byte ptr [bx].BC_MASK,80h
	mov	ax,cx
	add	ax,7
	rcr	ax,1
	shr	ax,1
	shr	ax,1
	add	si,ax
	jc	gb8
gl1:	mov	[bx].BC_VAL,si
	ret
ENDPROC	getBits7

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextBit
;
; Get the next bit in a list.
;
; Inputs:
;	BX -> BITS
;	ES = header
;
; Outputs:
;	Carry = bit
;
; Modifies:
;	AL, DI
;
; Called by:
;	getCRCs, getFolds, makeRecs
;
DEFPROC	nextBit
	mov	di,[bx].BC_PTR
	mov	al,byte ptr [bx].BC_MASK
	test	al,al
	jz	nb8
	cmp	di,[hdrLen]
	jae	gc8
	ror	byte ptr [bx].BC_MASK,1
	jnc	nb1
	inc	[bx].BC_PTR
nb1:	and	al,es:[di]
	neg	al			; carry set if it's not zero
	ret
nb8:	shr	di,1
	ret
ENDPROC	nextBit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getCRCs, nextCRC
;
; Get a list of CRCs, some of which may be missing, or (nextCRC) the next CRC
; in one, after nextBit says that it's there.
;
; Inputs:
;	ES:SI -> list
;	BX -> BITS
;	CX = number of CRCs
;
; Outputs:
;	For getCRCs, SI updated, and the BITS are set
;	For nextCRC, DX:AX = CRC
;
; Modifies:
;	AX, CX, SI, DI (or for nextCRC, AX, DX, DI)
;
; Called by:
;	getFolds, getStreams, makeRecs
;
DEFPROC	getCRCs
	call	getBits7
	jcxz	gc9
	push	[bx].BC_PTR
	push	[bx].BC_MASK
gc1:	call	nextBit
	jnc	gc2
	add	si,4
	jc	gc8
	cmp	si,[hdrLen]
	ja	gc8
gc2:	loop	gc1
	pop	[bx].BC_MASK
	pop	[bx].BC_PTR
gc9:	ret
gc8:	jmp	decBad
	DEFLBL	nextCRC,near
	mov	di,[bx].BC_VAL
	cmp	di,[hdrLen]
	jae	gc8
	add	[bx].BC_VAL,4
	mov	ax,es:[di]
	mov	dx,es:[di+2]
	ret
ENDPROC	getCRCs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getStreams
;
; Get everything in the header about the compressed data: where it is, and the
; sizes of its pieces; the folders (see getFolds); and how many files there are
; in each folder (1 by default), the sizes of all but the last one in each, and
; their CRCs, except for a file that's by itself in a folder with a CRC.
;
; Inputs:
;	ES:SI -> header
;
; Outputs:
;	SI updated, fldSeg = the folders (if fldEnd isn't zero), sizePtr -> the
;	sizes, and crcBits = the CRCs
;
; Modifies:
;	Any but BP and ES
;
; Called by:
;	open7Z
;
DEFPROC	getStreams
	call	getB
	cmp	al,ID_PACKS
	jne	gt4
	call	getNum
	add	ax,size SZHDR
	adc	dx,0
	mov	[packPosL],ax
	mov	[packPosH],dx
	call	getCnt
	mov	[packCount],ax
gt1:	call	getB
	mov	cx,[packCount]
	cmp	al,ID_SIZES
	jne	gt3
	mov	[packPtr],si
	jcxz	gt1
gt2:	call	getNum
	loop	gt2
	jmp	gt1
gt3:	cmp	al,ID_CRCS
	jne	gt3a
	mov	bx,offset numBuf	; (we don't need these)
	call	getCRCs
	jmp	gt1
gt3a:	test	al,al
	jz	getStreams
gt8:	jmp	decBad
gt4:	cmp	al,ID_FOLDERS
	jne	gt5
	call	getFolds
	jmp	getStreams
gt5:	cmp	al,ID_FILESIZES
	je	gt6
	test	al,al
	jnz	gt8
	ret
gt6:	call	getB
	mov	bp,offset setCount
	cmp	al,ID_COUNTS
	je	gt7
	mov	bp,offset skipSizes
	cmp	al,ID_SIZES
	jne	gt6a
	mov	[sizePtr],si
	jmp	short gt7
gt6a:	cmp	al,ID_CRCS
	jne	gt3a
	sub	cx,cx
	mov	bp,offset addCount
gt7:	sub	bx,bx
	mov	dx,[fldEnd]
	jmp	short gt7b
gt7a:	push	dx
	push	cx
	mov	ds,[fldSeg]
	mov	cx,[bx].FR_COUNT
	mov	ah,[bx].FR_FLAGS
	push	ss
	pop	ds
	mov	di,sp
	call	bp
	pop	cx
	pop	dx
	add	bx,size FOLD
gt7b:	cmp	bx,dx
	jb	gt7a
	cmp	bp,offset addCount
	jne	gt6
	mov	bx,offset crcBits
	call	getCRCs
	jmp	gt6
;
; What to do for each folder: BX -> FOLD, CX = FR_COUNT, AH = FR_FLAGS, and DI
; -> the caller's CX.
;
setCount:
	call	getCnt
	push	ds
	mov	ds,[fldSeg]
	mov	[bx].FR_COUNT,ax
	pop	ds
	ret
skipSizes:
	jcxz	gt9
	dec	cx
	jcxz	gt9
ss1:	call	getNum
	loop	ss1
gt9:	ret
addCount:
	cmp	cx,1
	jne	ac1
	test	ah,FRF_CRC
	jnz	gt9
ac1:	add	[di],cx
	ret
ENDPROC	getStreams

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFolds
;
; Make the list of folders.  First is how each one was compressed (see
; getFold), then their sizes, and then their CRCs.
;
; Inputs:
;	ES:SI -> header
;
; Outputs:
;	SI updated, fldSeg = the folders, and fldEnd -> the end of them
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	getStreams
;
DEFPROC	getFolds
	call	getB
	cmp	al,ID_FOLDER
	jne	gf8
	call	getCnt
	mov	cx,size FOLD
	mul	cx
	mov	[fldEnd],ax
	push	ax
	call	getMem
	mov	[fldSeg],ax
	pop	ax
	call	getB			; (nonzero if they're somewhere else)
	test	al,al
	jnz	gf8
	sub	di,di
gf1:	cmp	di,[fldEnd]
	je	gf2
	push	di
	call	getFold
	pop	di
	push	es
	push	si
	mov	es,[fldSeg]
	mov	si,offset foldBuf
	mov	cx,size FOLD / 2
	rep	movsw
	pop	si
	pop	es
	jmp	gf1
gf8:	jmp	decBad
gf2:	call	getB
	cmp	al,ID_OUTSIZES
	jne	gf8
	sub	bx,bx
gf3:	cmp	bx,[fldEnd]
	je	gf5
	push	ds
	mov	ds,[fldSeg]
	mov	cx,word ptr [bx].FR_OUTS ; CL = FR_OUTS, CH = FR_MAIN
	pop	ds
gf4:	call	getNum
	dec	ch			; is this the one that we need?
	jns	gf4a			; no
	mov	ch,7Fh
	push	ds
	mov	ds,[fldSeg]
	mov	[bx].FR_SIZE.LW,ax
	mov	[bx].FR_SIZE.HW,dx
	pop	ds
gf4a:	dec	cl
	jnz	gf4
	add	bx,size FOLD
	jmp	gf3
gf5:	call	getB
	test	al,al
	jz	gf9
	cmp	al,ID_CRCS
	jne	gf8
	mov	ax,[fldEnd]
	sub	dx,dx
	mov	cx,size FOLD
	div	cx
	xchg	cx,ax			; CX = number of folders
	jcxz	gf5
	push	cx
	mov	bx,offset crcBits
	call	getCRCs
	pop	cx
	sub	bp,bp
gf6:	call	nextBit
	jnc	gf7
	call	nextCRC
	push	ds
	mov	ds,[fldSeg]
	mov	ds:[bp].FR_CRC.LW,ax
	mov	ds:[bp].FR_CRC.HW,dx
	or	ds:[bp].FR_FLAGS,FRF_CRC
	pop	ds
gf7:	add	bp,size FOLD
	loop	gf6
	mov	[bx].BC_PTR,cx		; (there are no more CRCs)
	mov	[bx].BC_MASK,cx
	jmp	gf5
gf9:	ret
gf8b:	jmp	decBad			; (for getFold)
ENDPROC	getFolds

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFold
;
; Get how a folder was compressed: a list of "coders" (in general, methods and
; filters), each with an ID and maybe some properties, and how their inputs and
; outputs are connected.  All that we can use is one of our methods, with or
; without the filter for x86 code, and then the connections don't matter, but
; we still need the folder's size, which is that of the only output that isn't
; connected to an input, and of its compressed data.
;
; Inputs:
;	ES:SI -> folder
;	packPosL, packPosH, and packPtr are the next compressed data's
;
; Outputs:
;	SI updated, and foldBuf is set, except for its size and CRC
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	getFolds
;
DEFPROC	getFold
	mov	di,offset foldBuf
	mov	cx,size FOLD
gd1:	mov	byte ptr [di],0
	inc	di
	loop	gd1
	inc	[fldCount]
	mov	word ptr [ins],cx	; (and outs)
	call	getCnt
	cmp	ax,32			; (7-Zip's own limit)
	ja	gf8b
	xchg	cx,ax
	jcxz	gf8b
gd2:	push	cx
	call	getB
	mov	bh,al			; BH = flags (10h if it has the number
	and	al,0Fh			; of inputs and outputs, and 20h if it
	mov	cl,al			; has properties) and the ID's length
	mov	ch,0
	sub	dx,dx
	sub	di,di
	jcxz	gd4
gd3:	xchg	ax,di			; DI:DX = ID
	mov	ah,al
	mov	al,dh
	xchg	di,ax
	mov	dh,dl
	call	getB
	mov	dl,al
	loop	gd3
gd4:	mov	al,1
	mov	ah,al
	test	bh,10h
	jz	gd5
	push	dx
	call	getCnt
	push	ax
	call	getCnt
	pop	dx
	mov	ah,al
	mov	al,dl
	pop	dx
gd5:	add	[ins],al
	add	[outs],ah
	sub	ax,ax
	test	bh,20h
	jz	gd6
	push	dx
	call	getCnt
	pop	dx
gd6:	mov	bx,si			; ES:BX -> properties (AX bytes)
	add	si,ax
	jc	gf8b
	cmp	si,[hdrLen]
	ja	gf8b
	call	setCoder
	pop	cx
	loop	gd2
;
; Of N outputs, all but one are connected to an input, so the one that isn't
; is the sum of all their numbers, less the ones that are.
;
	mov	al,[outs]
	mov	[fldOuts],al
	mov	cl,al			; CX = number of outputs
	dec	cx			; and of connections
	js	gf8a
	mul	cl
	shr	ax,1
	xchg	bx,ax			; BX = sum
	mov	al,[ins]
	sub	al,cl
	jbe	gf8a
	mov	[fldPacks],al
	jcxz	gd8
gd7:	call	getCnt			; the input
	call	getCnt			; and the output
	sub	bx,ax
	loop	gd7
gd8:	mov	[fldMain],bl
	cmp	bl,[fldOuts]
	jae	gf8a
	mov	cl,[fldPacks]
	cmp	cl,1
	je	gd10
	mov	[fldMethod],ch
gd9:	call	getCnt			; which input each piece is for
	loop	gd9
	mov	cl,[fldPacks]
gd10:	mov	ax,[packPosL]
	mov	dx,[packPosH]
	mov	[fldPosL],ax
	mov	[fldPosH],dx
	xchg	si,[packPtr]
gd11:	call	getNum
	add	[fldCSizeL],ax
	adc	[fldCSizeH],dx
	add	[packPosL],ax
	adc	[packPosH],dx
	loop	gd11
	xchg	si,[packPtr]
	test	[fldFlags],FRF_BAD OR FRF_CRYPT
	jz	gd12
	mov	[fldMethod],ch
gd12:	ret
gf8a:	jmp	decBad
ENDPROC	getFold

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setCoder
;
; Add a coder to the current folder.
;
; Inputs:
;	DI:DX = ID
;	ES:BX -> properties, and AX = their length
;
; Outputs:
;	fldMethod, fldProp, fldDict, or fldFlags is set
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	getFold
;
DEFPROC	setCoder
	xchg	cx,ax			; CX = length
	mov	ax,di
	mov	ah,SZM_STORE
	or	di,dx			; 0?
	jz	sc7			; yes
	mov	ah,FRF_BCJ
	cmp	al,3
	je	sc2
	cmp	al,0F1h
	je	sc4
	test	al,al
	jnz	sc8
	cmp	dx,4			; the filter's newer ID?
	je	sc6			; yes
	cmp	dx,21h			; LZMA2?
	jne	sc8			; no
	jcxz	sc8
;
; LZMA2's only property is its dictionary's size: 0 is 4K, 1 is 6K, 2 is 8K,
; 3 is 12K, and so on, up to 40, which is 4Gb.
;
	mov	cl,es:[bx]
	mov	ax,-1
	cwd
	cmp	cl,40
	jae	sc1
	mov	al,cl
	and	ax,1
	or	al,2
	sub	dx,dx
	shr	cl,1
	add	cl,11
sc0:	shl	ax,1
	rcl	dx,1
	dec	cl
	jnz	sc0
sc1:	mov	bh,SZM_LZMA2
	jmp	short sc3
sc4:	mov	ah,FRF_CRYPT
	cmp	dx,0701h		; encryption (its ID is 06F10701h)?
	je	sc6a			; yes
	jmp	short sc8
sc6:	test	[fldFlags],ah		; (only one filter)
	jnz	sc8
sc6a:	or	[fldFlags],ah
	ret
sc7:	cmp	[fldMethod],SZM_NONE	; (and only one method)
	mov	[fldMethod],ah
	je	sc9
sc8:	or	[fldFlags],FRF_BAD
sc9:	ret
sc2:	cmp	dx,0103h		; the filter?
	je	sc6			; yes
	cmp	dx,0101h		; LZMA?
	jne	sc8			; no
	cmp	cx,5
	jb	sc8
	mov	al,es:[bx]
	mov	[fldProp],al
	call	getProps		; do we have room for it?
	jc	sc8			; no
	mov	ax,es:[bx+1]
	mov	dx,es:[bx+3]
	mov	bx,ax
	or	bx,dx
	jnz	sc2a
	inc	ax			; (make sure that it's not zero)
sc2a:	mov	bh,SZM_LZMA
sc3:	mov	[fldDictL],ax
	mov	[fldDictH],dx
	mov	ah,bh
	jmp	sc7
ENDPROC	setCoder

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFiles
;
; Get everything in the header about the files themselves: the number of them,
; and then a list of each thing that we need.
;
; Inputs:
;	ES:SI -> header
;
; Outputs:
;	arcCount, namePtr, noDataBits, emptyBits, and timeBits are set
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	open7Z
;
DEFPROC	getFiles
	call	getCnt
	mov	[arcCount],ax
gi1:	call	getB
	test	al,al
	jz	gi9
	xchg	cx,ax			; CL = ID
	call	getCnt
	add	ax,si
	jc	gi8
	push	ax			; save where the next one is
	mov	bx,offset noDataBits
	cmp	cl,ID_NODATA
	je	gi2
	mov	bx,offset emptyBits
	cmp	cl,ID_EMPTY
	jne	gi3
gi2:	mov	[bx].BC_PTR,si
	mov	byte ptr [bx].BC_MASK,80h
	jmp	short gi7
gi3:	cmp	cl,ID_NAMES
	jne	gi4
	call	getB			; (nonzero if they're somewhere else)
	test	al,al
	jnz	gi8
	mov	[namePtr],si
	jmp	short gi7
gi4:	cmp	cl,ID_MTIMES
	jne	gi7
	mov	bx,offset timeBits
	mov	cx,[arcCount]
	call	getBits7
	call	getB			; (the same thing)
	test	al,al
	jnz	gi8
	mov	[bx].BC_VAL,si
gi7:	pop	si
	jmp	gi1
gi8:	jmp	decBad
gi9:	ret
ENDPROC	getFiles

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; makeRecs
;
; Make the list of files.  We build each file's record in ENTRY.  A file with
; no data is either empty or a directory (or something that was deleted, which
; 7-Zip can record when it updates another archive, but we don't check that).
;
; Inputs:
;	See getStreams and getFiles
;
; Outputs:
;	recSeg = the list
;
; Modifies:
;	Any
;
; Called by:
;	open7Z
;
DEFPROC	makeRecs
	mov	ax,[arcCount]
	mov	cx,size SZREC
	mul	cx
	mov	[recEnd],ax
	call	getMem
	mov	[recSeg],ax
	sub	di,di
mr1:	cmp	di,[recEnd]
	jne	mr2
	ret
mr2:	push	di
	mov	si,[namePtr]
	push	si
mr3:	call	getB			; skip the name
	mov	ah,al
	call	getB
	or	al,ah
	jnz	mr3
	mov	[namePtr],si
	mov	bx,offset timeBits
	call	nextBit
	call	getTime
	push	ds
	pop	es
	mov	di,offset entPos
	mov	cx,8
	sub	ax,ax
	rep	stosw			; clear everything before entTime
	mov	es,[hdrSeg]
	mov	bx,offset noDataBits
	call	nextBit			; does it have any data?
	jnc	mr4			; yes
	mov	bx,offset emptyBits
	call	nextBit			; is it a file?
	mov	ax,METH_ZIP
	jc	mr3a			; yes
	mov	ah,ENTF_DIR
mr3a:	jmp	mr10
mr4:	cmp	[filesLeft],0		; are there more in this folder?
	jne	mr6			; yes
	mov	si,[fldNext]
	cmp	si,[fldEnd]
	jae	mr8
	call	loadFold
	mov	es,[hdrSeg]
	mov	[fldNext],si
	mov	ax,[fldCount]
	mov	[filesLeft],ax
	mov	ax,[fldSizeL]
	mov	[sizeLeftL],ax
	mov	ax,[fldSizeH]
	mov	[sizeLeftH],ax
	jmp	mr4
mr8:	jmp	decBad
mr6:	mov	ax,[fldSizeL]
	mov	dx,[fldSizeH]
	sub	ax,[sizeLeftL]
	sbb	dx,[sizeLeftH]
	mov	[entPos].LW,ax
	mov	[entPos].HW,dx
	mov	ax,[sizeLeftL]
	mov	dx,[sizeLeftH]
	dec	[filesLeft]		; is it the last one?
	jz	mr7			; yes
	mov	si,[sizePtr]
	call	getNum
	mov	[sizePtr],si
mr7:	mov	[entSize].LW,ax
	mov	[entSize].HW,dx
	sub	[sizeLeftL],ax
	sbb	[sizeLeftH],dx
	jb	mr8
	mov	cl,METH_NONE
	cmp	[fldMethod],SZM_NONE
	je	mr7a
	mov	cl,METH_7Z
mr7a:	mov	ch,[fldFlags]
	cmp	[fldCount],1		; is it by itself?
	mov	ax,[fldCRCL]
	mov	dx,[fldCRCH]
	jne	mr7b			; no
	push	[fldCSizeL]
	pop	[entCSize].LW
	push	[fldCSizeH]
	pop	[entCSize].HW
	test	ch,FRF_CRC
	jnz	mr9			; (it has the folder's CRC)
	jmp	short mr7c
mr7b:	or	ch,ENTF_SOLID
mr7c:	mov	bx,offset crcBits
	call	nextBit
	jnc	mr7d
	call	nextCRC
	jmp	short mr9
mr7d:	or	ch,ENTF_NOCRC
mr9:	mov	[entCRC].LW,ax
	mov	[entCRC].HW,dx
	and	ch,ENTF_CRYPT OR ENTF_SOLID OR ENTF_NOCRC
	xchg	ax,cx
mr10:	mov	word ptr [entMethod],ax	; (and entFlags)
	pop	ax			; AX -> name
	pop	di
	push	es
	mov	es,[recSeg]
	mov	si,offset entPos
	mov	cx,SR_NAME / 2
	rep	movsw
	stosw
	mov	ax,[fldNext]
	sub	ax,size FOLD		; (not used if there's no data)
	stosw
	pop	es
	jmp	mr1
ENDPROC	makeRecs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getTime
;
; Set entTime and entDate to a file's time, which is the number of 100ns units
; since 1601 (UTC, since that's all we know).  If it doesn't have one, or it's
; not one that DOS can use, it's midnight on 1-01-80.
;
; Inputs:
;	Carry set if the file has a time, and timeBits' BC_VAL -> time
;	ES = header
;
; Outputs:
;	entTime and entDate are set
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	makeRecs
;
DAYS_L		equ	1CBAh		; 138,426 days from 1-01-1601 to
DAYS_H		equ	2		; 1-01-1980

DEFPROC	getTime
	mov	[entTime],0
	mov	[entDate],1 SHL 5 OR 1
	jc	gx0
	ret
gx0:	mov	si,[timeBits].BC_VAL
	mov	di,offset numBuf
	mov	cx,8
gx1:	call	getB
	mov	[di],al
	inc	di
	loop	gx1
	mov	[timeBits].BC_VAL,si
	mov	bx,10000
	call	divNum
	mov	bx,2000
	call	divNum			; numBuf = number of 2-second units
	mov	bx,30
	call	divNum
	push	dx			; seconds / 2
	mov	bx,60
	call	divNum
	push	dx			; minutes
	mov	bx,24
	call	divNum			; DX = hours, and numBuf = days
	mov	cl,6
	shl	dx,cl
	pop	ax
	or	dx,ax
	dec	cx
	shl	dx,cl
	pop	ax
	or	dx,ax			; DX = time
	mov	ax,[numBuf]
	mov	cx,[numBuf+2]
	sub	ax,DAYS_L
	sbb	cx,DAYS_H
	jnz	gx9			; (it's before 1980, or much later)
	mov	[entTime],dx
	sub	dx,dx
	mov	bx,365 * 4 + 1
	div	bx
	shl	ax,1
	shl	ax,1
	xchg	cx,ax			; CX = first of 4 years (since 1980)
	mov	si,offset MONTH_DAYS
	mov	bx,366			; the first one is a leap year
gx2:	cmp	dx,bx
	jb	gx3
	sub	dx,bx
	dec	bx
	cmp	bx,364
	jne	gx2a
	inc	bx
gx2a:	inc	cx
	jmp	gx2
gx3:	sub	bx,365			; BX = 1 if this is a leap year
	mov	di,1			; DI = month
	mov	ah,0
gx4:	lodsb				; AX = its number of days
	cmp	di,2
	jne	gx5
	add	ax,bx
gx5:	sub	dx,ax
	jb	gx6
	inc	di
	jmp	gx4
gx6:	add	dx,ax
	inc	dx			; DX = day
	xchg	ax,cx
	mov	cl,4
	shl	ax,cl
	or	ax,di
	inc	cx
	shl	ax,cl
	or	ax,dx
	mov	[entDate],ax
gx9:	ret
;
; Divide numBuf by BX: DX = the remainder (modifies AX, CX, and DI).
;
divNum:	mov	di,offset numBuf + 6
	mov	cx,4
	sub	dx,dx
dn1:	mov	ax,[di]
	div	bx
	mov	[di],ax
	dec	di
	dec	di
	loop	dn1
	ret
ENDPROC	getTime

MONTH_DAYS	db	31,28,31,30,31,30,31,31,30,31,30,31

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; next7Z
;
; Get the next entry in a 7Z file, from our list.  Its name is in Unicode, and
; any character that isn't in ASCII becomes an underscore (see setName).
;
; Inputs:
;	arcPos = position of its record
;	arcLeft = number of entries left
;
; Outputs:
;	See nextEntry.  entCSize is zero if the file isn't by itself in its
;	folder (and then ENTF_SOLID is set).
;
; Modifies:
;	Any
;
; Called by:
;	nextEntry
;
DEFPROC	next7Z
	sub	[arcLeft],1
	jc	nx8
	mov	si,[arcPos].LW
	mov	di,offset entPos	; (the start of ENTRY)
	mov	cx,SR_NAME / 2
	push	ds
	mov	ds,[recSeg]
	rep	movsw
	lodsw
	xchg	bx,ax			; BX -> name
	lodsw				; AX -> folder
	pop	ds
	mov	[arcPos].LW,si
	mov	[entFold],ax
	mov	ax,[entPos].LW
	mov	[entOffL],ax
	mov	ax,[entPos].HW
	mov	[entOffH],ax
	mov	si,bx
	mov	di,offset entBuf
	mov	cx,NAME_LEN - 1
	push	ds
	mov	ds,[hdrSeg]
nx1:	lodsw
	test	ax,ax
	jz	nx3
	test	ah,ah
	jz	nx2
	mov	al,'_'
nx2:	stosb
	loop	nx1
nx3:	pop	ds
	test	[entFlags],ENTF_DIR
	jz	nx4
	mov	al,'/'
	stosb
nx4:	mov	si,offset entBuf
	mov	cx,di
	sub	cx,si
	jmp	setName
nx8:	jmp	noMore
ENDPROC	next7Z

CODE	ends

	ENDIF

	end
