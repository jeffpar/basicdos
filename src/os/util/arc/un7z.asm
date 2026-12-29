;
; BASIC-DOS Archive Utility 7Z Decoders
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The decoders for a 7Z file's folders (see arc7z.asm): LZMA, LZMA2, and stored
; data, any of which could have been through a filter for x86 code, too.
;
; A folder can have more than one file, so what we decompress doesn't end where
; a file does: szMore decompresses a folder's next 4K, un7z gives decode the
; part of it that the current file needs, and all of our state is kept for the
; next file.  A file that's before the last one means starting over.
;
; LZMA copies earlier data from anywhere in its dictionary, which can be any
; size, so our window is a list of 64K blocks, which DOS allocates separately;
; in protected mode, they can be in extended memory.  The window doesn't need
; to be larger than the folder, though, and a small folder needs very little.
;
	DOSFUNC equ 1
	include	macros.inc
	include	dosapi.inc
	include	arc.inc

	IF	ENABLE_7Z

CODE	segment word public 'CODE'

	EXTNEAR	<decBad,fill,getByte,putBytes,setWin>
	EXTBYTE	<work,sumTab,inEnd,entMethod>
	EXTWORD	<inLeft>
	EXTLONG	<entPos,entCSize,entSize,needK>
	include	arc7z.inc

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find7Z
;
; Get ready to decompress the current entry's file: unless its folder is the
; one that we're in, and we haven't passed the file, start its folder.  Then
; (or for setInput) set entPos and entCSize to the rest of the folder's input,
; for decode.
;
; Inputs:
;	entFold = its folder
;	entOffL and entOffH = its position in that folder
;
; Outputs:
;	Carry clear if successful; otherwise, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	findData, loadHdr (via setInput)
;
DEFPROC	find7Z
	cmp	[entMethod],METH_7Z	; is there any data?
	clc
	jne	fz9			; no
	mov	ax,[entSize].LW
	mov	[wantLeftL],ax
	mov	ax,[entSize].HW
	mov	[wantLeftH],ax
	mov	ax,[entOffL]
	mov	dx,[entOffH]
	mov	[wantPosL],ax
	mov	[wantPosH],dx
	mov	si,[entFold]
	cmp	si,[curFold]		; are we in its folder?
	jne	fz1			; no
	sub	ax,[szPosL]
	sbb	dx,[szPosH]		; have we passed it?
	jnb	setInput		; no
fz1:	push	si
	call	loadFold
	call	startFold
	pop	si
	jc	fz9
	mov	[curFold],si
	DEFLBL	setInput,near
	mov	ax,[packLeftL]
	mov	dx,[packLeftH]
	mov	[entCSize].LW,ax
	mov	[entCSize].HW,dx
	mov	bx,[fldPosL]
	mov	cx,[fldPosH]
	add	bx,[fldCSizeL]
	adc	cx,[fldCSizeH]
	sub	bx,ax
	sbb	cx,dx
	mov	[entPos].LW,bx
	mov	[entPos].HW,cx
	clc
fz9:	ret
ENDPROC	find7Z

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; loadFold
;
; Copy a folder's record to foldBuf.
;
; Inputs:
;	SI -> record in fldSeg
;
; Outputs:
;	SI -> next record, and ES = DS
;
; Modifies:
;	CX, SI, DI, ES
;
; Called by:
;	find7Z, makeRecs, open7Z
;
DEFPROC	loadFold
	push	ds
	pop	es
	mov	di,offset foldBuf
	mov	cx,size FOLD / 2
	mov	ds,[fldSeg]
	rep	movsw
	push	es
	pop	ds
	ret
ENDPROC	loadFold

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getParas
;
; Convert a size to paragraphs, rounding up.
;
; Inputs:
;	BX = size
;
; Outputs:
;	BX = paragraphs
;
; Modifies:
;	BX
;
; Called by:
;	getMem, startFold
;
DEFPROC	getParas
	add	bx,15
	rcr	bx,1
	shr	bx,1
	shr	bx,1
	shr	bx,1
	ret
ENDPROC	getParas

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; startFold
;
; Start a folder: free the last one's window, and allocate another, unless the
; folder is only stored.  If its dictionary is smaller than it is, then we use
; the window's blocks over and over, so all of them have to be 64K; otherwise,
; the window is the size of the folder.
;
; If there isn't enough memory, needK is set to how much there should have been
; when we were loaded: the window, and 64K for us.
;
; Inputs:
;	foldBuf = the folder
;
; Outputs:
;	Carry clear if successful; otherwise, AX = error code (and curFold is
;	always -1)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	find7Z, loadHdr
;
DEFPROC	startFold
	mov	[curFold],-1
	mov	di,offset winSegs
	mov	cx,[winCount]
	jcxz	sf2
	push	es
sf1:	mov	es,[di]
	inc	di
	inc	di
	mov	ah,DOS_MEM_FREE
	int	21h
	loop	sf1
	pop	es
sf2:	mov	[winCount],cx
	sub	ax,ax
	mov	di,offset szVars + SZ_CLEAR
	mov	cl,(SZ_KEEP - SZ_CLEAR) / 2
	rep	stosw
	mov	[inSave],offset inEnd	; (nothing has been read yet)
	mov	ax,[fldCSizeL]
	mov	[packLeftL],ax
	mov	ax,[fldCSizeH]
	mov	[packLeftH],ax
	mov	ax,[fldSizeL]
	mov	dx,[fldSizeH]
	mov	[fldLeftL],ax
	mov	[fldLeftH],dx
	mov	[winWrap],cx
	mov	[rngTop],1		; (see nextChunk)
	cmp	[fldMethod],SZM_STORE
	je	sf9			; (carry clear)
	cmp	dx,[fldDictH]
	jne	sf3
	cmp	ax,[fldDictL]		; is it larger than the dictionary?
sf3:	jbe	sf5			; no
	mov	ax,[fldDictL]
	mov	dx,[fldDictH]
	sub	ax,1
	sbb	dx,cx
	inc	dx			; DX = blocks
	mov	[winWrap],dx
	mov	ax,cx
sf5:	push	dx			; save the window's size
	push	ax
	mov	di,offset winSegs
	xchg	cx,ax			; CX = size of the last block, if any
sf6:	mov	bx,1000h
	sub	dx,1			; is there another whole block?
	jnc	sf7			; yes
	cmc
	jcxz	sf8			; no
	mov	bx,cx
	sub	cx,cx
	mov	dx,cx			; (so that DX - 1 has a borrow again)
	call	getParas
sf7:	cmp	[winCount],WIN_SEGS	; is it too large for winSegs?
	je	sf7a			; yes
	mov	ax,DOS_MEM_ALLOC SHL 8
	int	21h
	jc	sf7a
	stosw
	inc	[winCount]
	jmp	sf6
sf7a:	pop	ax
	pop	dx
	mov	cx,10
sf7b:	shr	dx,1
	rcr	ax,1
	loop	sf7b			; DX:AX = K
	add	ax,64
	adc	dx,cx
	mov	[needK].LW,ax
	mov	[needK].HW,dx
	mov	ax,ERR_NOMEMORY
	stc
	ret
sf8:	pop	ax
	pop	dx
sf9:	ret
ENDPROC	startFold

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; un7z
;
; Get the current file from its folder, after skipping whatever is before it.
; If the folder has bad data, curFold is still -1, so the next file will start
; it over.
;
; Inputs:
;	See find7Z
;
; Outputs:
;	None (it runs until decode ends it)
;
; Modifies:
;	Any
;
; Called by:
;	decode
;
DEFPROC	un7z
	mov	ax,SZ_OUT
	call	setWin
uz1:	mov	cx,[rdyCount]
	jcxz	uz5
	mov	ax,[wantPosL]
	mov	dx,[wantPosH]
	sub	ax,[szPosL]
	sbb	dx,[szPosH]		; DX:AX = bytes to skip
	jnz	uz2
	test	ax,ax
	jz	uz3			; none
	cmp	cx,ax
	jbe	uz2
	xchg	cx,ax
uz2:	call	szTake
	jmp	uz1
uz3:	cmp	[wantLeftH],0
	jne	uz4
	cmp	cx,[wantLeftL]
	jbe	uz4
	mov	cx,[wantLeftL]
uz4:	sub	[wantLeftL],cx
	sbb	[wantLeftH],0
	add	[wantPosL],cx
	adc	[wantPosH],0
	call	szTake
	call	putBytes		; (it doesn't return after the last)
	jmp	uz1
uz5:	push	di
	push	[curFold]
	mov	[curFold],-1
	call	szMore
	pop	[curFold]
	pop	di
	jmp	uz1
ENDPROC	un7z

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; szTake
;
; Take some of what szMore has decompressed.
;
; Inputs:
;	CX = number of bytes (up to rdyCount)
;
; Outputs:
;	SI -> bytes
;
; Modifies:
;	SI
;
; Called by:
;	loadHdr, un7z
;
DEFPROC	szTake
	mov	si,[rdyPtr]
	add	[rdyPtr],cx
	sub	[rdyCount],cx
	add	[szPosL],cx
	adc	[szPosH],0
	ret
ENDPROC	szTake

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; szMore
;
; Decompress the next 4K of the folder (or what's left of it) into szBuf.  All
; of the pieces but the last are the same size, so none of them ever crosses
; into another block of the window.
;
; Inputs:
;	rdyCount = 0
;
; Outputs:
;	rdyPtr and rdyCount are set (bad data goes to decBad)
;
; Modifies:
;	Any
;
; Called by:
;	loadHdr, un7z
;
DEFPROC	szMore
	mov	si,[rdyPtr]
	mov	di,offset szBuf
	mov	cx,[tailCount]
	rep	movsb			; keep what unBCJ left
	mov	cx,SZ_BLOCK
	cmp	[fldLeftH],0
	jne	sm1
	cmp	cx,[fldLeftL]
	jbe	sm1
	mov	cx,[fldLeftL]
	jcxz	sm8			; (there isn't any more)
sm1:	sub	[fldLeftL],cx
	sbb	[fldLeftH],0
	mov	si,[inSave]
	cmp	[fldMethod],SZM_STORE
	jne	sm2
	call	rawFar
	mov	[inSave],si
	jmp	short sm3
sm2:	push	di
	push	cx
	push	[winOff]
	call	lzRun
	mov	[inSave],si
	pop	si
	pop	cx
	pop	di
	mov	ds,[winSeg]
	rep	movsb
	push	ss
	pop	ds
sm3:	mov	ax,[inLeft].LW
	mov	[packLeftL],ax
	mov	ax,[inLeft].HW
	mov	[packLeftH],ax
	mov	ax,di
	mov	di,offset szBuf
	mov	[rdyPtr],di
	sub	ax,di			; AX = number of bytes
	sub	cx,cx			; CX = 0 (number left)
	test	[fldFlags],FRF_BCJ
	jz	sm4
	xchg	cx,ax
	push	cx
	call	unBCJ			; AX = number done, CX = number left
	pop	dx
	mov	bx,[fldLeftL]
	or	bx,[fldLeftH]		; is this the end of the folder?
	jnz	sm4			; no
	xchg	ax,dx			; yes, so they're all done
	mov	cx,bx
sm4:	mov	[rdyCount],ax
	mov	[tailCount],cx
	add	[bcjPosL],ax
	adc	[bcjPosH],0
	ret
sm8:	jmp	decBad
ENDPROC	szMore

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rawFar
;
; Copy bytes from the input.
;
; Inputs:
;	CX = number of bytes
;	SI -> next input byte
;	ES:DI -> where to put them
;
; Outputs:
;	SI and DI updated
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	lzRun, szMore
;
DEFPROC	rawFar
	jcxz	rf9
	cmp	si,offset inEnd		; is the buffer empty?
	jne	rf1			; no
	call	fill
rf1:	mov	ax,offset inEnd
	sub	ax,si			; AX = bytes in the buffer
	cmp	ax,cx
	jbe	rf2
	mov	ax,cx
rf2:	sub	cx,ax
	xchg	cx,ax
	rep	movsb
	xchg	cx,ax
	jmp	rawFar
rf9:	ret
ENDPROC	rawFar

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unBCJ
;
; Undo the filter that x86 code goes through before it's compressed, which
; turned the relative address in each CALL or JMP (E8h or E9h) into an absolute
; one, if its high byte is 0 or 0FFh.  It avoids the ones that seem to be part
; of another instruction, so bcjMask has a bit for each of the last 3 bytes
; that could have been an opcode, but wasn't converted (the low bit is for the
; last one): if there's more than one, or if the address's byte with the same
; position as the high byte of that one's is also 0 or 0FFh, then this one
; isn't converted, either.
;
; Inputs:
;	CX = number of bytes in szBuf
;	bcjPosL and bcjPosH = position of the first one
;
; Outputs:
;	AX = number of bytes done, CX = number left at the end (up to 4)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	szMore
;
DEFPROC	unBCJ
	mov	si,offset szBuf
bj1:	cmp	cx,5
	jb	bj9
	mov	al,[si]
	and	al,0FEh
	cmp	al,0E8h
	je	bj3
	clc
bj2:	rcl	[bcjMask],1
	and	[bcjMask],7
	inc	si
	dec	cx
	jmp	bj1
bj3:	lea	di,[si+4]		; DI -> high byte of the address
	mov	bx,di
	mov	al,[bcjMask]
	cmp	al,3
	jb	bj4
	je	bj8			; (more than one)
	cmp	al,4
	jne	bj8
	dec	ax
bj4:	cbw				; AX = 1-3 if there was an opcode that
	sub	bx,ax			; many bytes ago, or 0
	cmp	bx,di
	je	bj5
	call	isSign
	jb	bj8
bj5:	mov	al,[di]
	inc	ax
	cmp	al,2			; is the high byte 0 or 0FFh?
	jae	bj8			; no
bj6:	mov	ax,si
	sub	ax,offset szBuf - 5
	cwd				; (it's positive)
	add	ax,[bcjPosL]
	adc	dx,[bcjPosH]		; DX:AX = position after the address
	sub	[si+1],ax
	sbb	[si+3],dx
	cmp	bx,di
	je	bj7
	call	isSign
	jae	bj7
	push	bx
bj6a:	not	byte ptr [bx]
	dec	bx
	cmp	bx,si
	ja	bj6a
	pop	bx
	jmp	bj6
bj7:	mov	al,[di]
	and	al,1
	neg	al
	mov	[di],al			; extend the sign
	mov	[bcjMask],0
	add	si,5
	sub	cx,5
	jmp	bj1
bj8:	stc
	jmp	bj2
bj9:	xchg	ax,si
	sub	ax,offset szBuf
	ret
isSign:	mov	al,[bx]
	inc	ax
	cmp	al,2			; carry set if it's 0 or 0FFh
	ret
ENDPROC	unBCJ

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lzRun
;
; Decompress the next part of an LZMA or LZMA2 folder into the window.  It can
; end in the middle of a match, and then matchLeft has the rest of its length.
;
; Inputs:
;	CX = number of bytes (which must all be in the same block)
;	SI -> next input byte
;
; Outputs:
;	SI updated, and winSeg = the block
;
; Modifies:
;	Any
;
; Called by:
;	szMore
;
DEFPROC	lzRun
	add	cx,[winOff]
	mov	[runEnd],cx
	mov	bx,[winBlock]
	shl	bx,1
	mov	ax,winSegs[bx]
	mov	[winSeg],ax
lr1:	mov	di,[winOff]
	mov	cx,[runEnd]
	sub	cx,di			; CX = bytes left in the run
	jz	lr8
	mov	ax,[chunkL]
	or	ax,[chunkH]		; is there more of this chunk?
	jnz	lr2			; yes
	call	nextChunk
	jmp	lr1
;
; Copy stored data.
;
lr2:	cmp	[isRaw],0
	je	lr3
	cmp	[chunkH],0
	jne	lr2a
	cmp	cx,[chunkL]
	jbe	lr2a
	mov	cx,[chunkL]
lr2a:	call	useChunk
	mov	es,[winSeg]
	call	rawFar
	jmp	short lr6
lr3:	mov	ax,[matchLeft]
	test	ax,ax			; is there more of a match?
	jnz	lr4			; yes
	call	lzNext
	jmp	lr1
;
; Copy (more of) a match, up to the end of the run, or of the block that it's
; copied from.
;
lr4:	cmp	cx,ax
	jbe	lr4a
	xchg	cx,ax
lr4a:	call	getSource7		; winSegs[BX]:AX -> bytes
	mov	dx,ax
	neg	dx			; DX = bytes to the end of its block
	jz	lr5			; (64K)
	cmp	cx,dx
	jbe	lr5
	mov	cx,dx
lr5:	sub	[matchLeft],cx
	call	useChunk
	push	si
	xchg	si,ax
	les	di,[winPtr]
	mov	ds,winSegs[bx]
	rep	movsb
	push	ss
	pop	ds
	pop	si
lr6:	mov	al,es:[di-1]
	push	ds
	pop	es
	mov	[winOff],di
	mov	[prevByte],al
	jmp	lr1
;
; If that was the end of the block, move to the next one.
;
lr8:	test	di,di
	jnz	lr9
	mov	ax,[winBlock]
	inc	ax
	cmp	ax,[winWrap]
	jne	lr8a
	mov	[winFull],1		; (it's the first one again)
	sub	ax,ax
lr8a:	mov	[winBlock],ax
lr9:	ret
ENDPROC	lzRun

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; useChunk
;
; Count bytes that are part of the current chunk (or for LZMA, the folder).
;
; Inputs:
;	CX = number of bytes
;
; Outputs:
;	None (if the chunk doesn't have that many, it goes to decBad)
;
; Modifies:
;	None
;
; Called by:
;	lzNext, lzRun
;
DEFPROC	useChunk
	sub	[chunkL],cx
	sbb	[chunkH],0
	jb	uc9
	ret
uc9:	jmp	decBad
ENDPROC	useChunk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSource7
;
; Find the byte in the window that's at the distance in rep0 from the next one
; (which is one more than that value).
;
; Inputs:
;	rep0L and rep0H
;
; Outputs:
;	winSegs[BX]:AX -> byte (if there's no such byte, it goes to decBad)
;
; Modifies:
;	AX, BX
;
; Called by:
;	lzNext, lzRun
;
DEFPROC	getSource7
	mov	ax,[winOff]
	mov	bx,[winBlock]
	stc
	sbb	ax,[rep0L]
	sbb	bx,[rep0H]
	jnb	gs1
	cmp	[winFull],0		; has the window been filled?
	je	uc9			; no
	add	bx,[winWrap]
	jnc	uc9			; (it's too far)
gs1:	shl	bx,1
	ret
ENDPROC	getSource7

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextChunk
;
; Start the next chunk of an LZMA2 folder.  Its first byte is 1 or 2 for stored
; data, or 80h or more for LZMA, where bits 0-4 are part of the size, and bits
; 5 and 6 tell what's reset: nothing, the state, or that and the properties (a
; byte after the sizes); and finally, for 1 or both of those bits, everything
; (ie, LZMA's position starts over).  An LZMA folder is just one large chunk.
;
; Inputs:
;	SI -> next input byte
;
; Outputs:
;	SI updated, and chunkL and chunkH are set
;
; Modifies:
;	Any but SI
;
; Called by:
;	lzRun
;
DEFPROC	nextChunk
	cmp	[fldMethod],SZM_LZMA
	jne	nc1
	mov	ax,[fldSizeL]
	mov	[chunkL],ax
	mov	ax,[fldSizeH]
	mov	[chunkH],ax
	mov	al,[fldProp]
	call	setProps
	jmp	short nc6
;
; If the last chunk left the range too small (see rcBit), then it still has a
; byte that hasn't been read.
;
nc1:	cmp	[rngTop],0
	jne	nc1a
	dec	[rngTop]
	call	getByte
nc1a:	call	getByte
	mov	dl,al			; DL = first byte
	cmp	al,1
	jb	uc9			; (the end, but the folder has more)
	je	nc2
	cmp	al,0E0h
	jb	nc3
nc2:	mov	al,byte ptr [winOff]
	mov	[posStart],al
	mov	[prevByte],0
nc3:	call	getByte
	mov	ah,al
	call	getByte			; AX = size - 1
	mov	bl,dl
	and	bx,1Fh			; BX = its high bits
	test	dl,dl
	js	nc4
	cmp	dl,2
	ja	uc9
	mov	bl,bh			; (stored data doesn't have them)
nc4:	add	ax,1
	adc	bx,0
	mov	[chunkL],ax
	mov	[chunkH],bx
	mov	al,dl
	not	al
	and	al,80h
	mov	[isRaw],al
	jnz	nc9
	call	getByte			; (we don't need the compressed size)
	call	getByte
	test	dl,40h
	jz	nc5
	call	getByte
	call	setProps
	jmp	short nc6
nc5:	test	dl,20h
	jz	nc6
	call	setState
;
; Start decoding: the first byte of the input is always zero, and the next 4
; are the code (see rcBit).
;
nc6:	call	getByte
	call	getByte
	mov	ah,al
	call	getByte
	mov	[codeH],ax
	call	getByte
	mov	ah,al
	call	getByte
	mov	[codeL],ax
	mov	ax,-1
	mov	[rngL],ax
	mov	[rngH],ax
nc9:	ret
ENDPROC	nextChunk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getProps
;
; Get the three numbers in LZMA's properties: LC and LP, how many of the last
; byte's high bits and the position's low bits select the probabilities of a
; literal, and PB, how many of the position's low bits select the others.
;
; Inputs:
;	AL = properties ((PB * 5 + LP) * 9 + LC)
;
; Outputs:
;	If carry clear, CL = LC, AH = LP, AL = PB, and CH = LC + LP; otherwise,
;	they're invalid, or there isn't room for that many probabilities
;
; Modifies:
;	AX, CX
;
; Called by:
;	getFold, setProps
;
DEFPROC	getProps
	cmp	al,9 * 5 * 5
	jae	gp9
	mov	ah,0
	mov	cl,9
	div	cl
	mov	cl,ah
	mov	ah,0
	mov	ch,5
	div	ch
	mov	ch,cl
	add	ch,ah
	cmp	ch,4 + 1
gp9:	cmc
	ret
ENDPROC	getProps

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setProps, setState
;
; Set LZMA's properties, and then (or for setState, only) reset its state.
;
; Inputs:
;	For setProps, AL = properties (see getProps)
;
; Outputs:
;	None (if they're invalid, it goes to decBad)
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	nextChunk
;
DEFPROC	setProps
	call	getProps
	jc	sp9
	mov	[numLC],cl
	xchg	cx,ax			; AH = LC + LP, CH = LP, CL = PB
	mov	al,1
	shl	al,cl
	dec	ax
	mov	[maskPB],al
	mov	cl,ch
	mov	al,1
	shl	al,cl
	dec	ax
	mov	[maskLP],al
	mov	cl,ah
	mov	ax,P_LITLEN
	shl	ax,cl
	add	ax,P_LIT
	mov	[probCount],ax
	DEFLBL	setState,near
	mov	di,offset lzState
	mov	cx,1 + 4 * 2
	sub	ax,ax
	rep	stosw			; lzState and reps
	mov	di,offset probs
	mov	cx,[probCount]
	mov	ax,8000h		; (half)
	rep	stosw
	ret
sp9:	jmp	decBad
ENDPROC	setProps

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lzNext
;
; Decode the next literal, and put it in the window, or the next match, which
; sets matchLeft and rep0.
;
; Inputs:
;	SI -> next input byte
;	matchLeft = 0
;
; Outputs:
;	SI updated
;
; Modifies:
;	Any but SI
;
; Called by:
;	lzRun
;
DEFPROC	lzNext
	mov	di,[codeL]
	mov	bp,[codeH]		; BP:DI = code (see rcBit)
	mov	al,byte ptr [winOff]
	sub	al,[posStart]
	mov	[curPos],al
	and	al,[maskPB]
	mov	ah,0
	shl	ax,1
	mov	[posState],ax
	mov	bx,offset probs + P_MATCH * 2
	call	rcBit2			; is it a literal?
	jnc	ln1			; yes
	jmp	ln10
;
; The probabilities for a literal depend on the last byte's high bits, and the
; position's low bits.
;
ln1:	mov	ah,[curPos]
	and	ah,[maskLP]
	mov	al,[prevByte]
	mov	cl,[numLC]
	shl	ax,cl
	mov	al,0
	mov	bx,ax
	shl	ax,1
	add	bx,ax
	shl	bx,1			; BX = AH * P_LITLEN * 2
	add	bx,offset probs + P_LIT * 2
	mov	[treeBase],bx
	mov	[treeLimit],100h
	mov	ax,1
	cmp	byte ptr [lzState],7	; was the last thing a match?
	jb	ln4			; no
;
; It also depends on the byte that's at the match's distance, until there's a
; bit that's different.
;
	call	getSource7
	push	ds
	mov	ds,winSegs[bx]
	xchg	bx,ax
	mov	al,[bx]
	pop	ds
	mov	[matchByte],al
	mov	ax,1
ln2:	rol	[matchByte],1		; carry = its next bit
	push	ax
	mov	bx,ax
	mov	bh,1
	adc	bh,0
	shl	bx,1
	add	bx,[treeBase]
	call	rcBit
	pop	ax
	rcl	ax,1
	test	ah,ah			; was that the last bit?
	jnz	ln5			; yes
	mov	cl,[matchByte]
	xor	cl,al
	shr	cl,1			; are the bits the same?
	jnc	ln2			; yes
ln4:	call	rcTree1
ln5:	push	di
	les	di,[winPtr]
	stosb
	mov	[winOff],di
	pop	di
	push	ds
	pop	es
	mov	[prevByte],al
	mov	cx,1
	call	useChunk
	mov	al,byte ptr [lzState]
	sub	al,3
	jae	ln6
	mov	al,0
ln6:	cmp	al,10 - 3
	jb	ln7
	sub	al,3
ln7:	mov	byte ptr [lzState],al
	jmp	ln29
;
; A match is a length and then a distance, or one of the last 4 distances and
; then a length.
;
ln10:	mov	bx,offset probs + P_REP * 2
	call	rcBit1
	jnc	ln10a
	jmp	ln20
ln10a:	mov	cx,3
	call	useRep			; (forget the oldest one)
	mov	bx,offset probs + P_LEN * 2
	call	rcLen
	push	ax			; save the length
	cmp	ax,3
	jbe	ln11
	mov	ax,3
ln11:	mov	cl,7
	shl	ax,cl
	add	ax,offset probs + P_SLOT * 2
	xchg	bx,ax
	mov	ax,64
	call	rcTree			; AX = the distance's "slot"
	sub	dx,dx
	cmp	al,4
	jb	ln15			; (which is all there is)
	mov	bx,ax
	shr	ax,1
	dec	ax
	xchg	cx,ax			; CX = number of low bits
	mov	ax,bx
	and	al,1
	or	al,2			; AX = the 2 high bits
	cmp	bl,14
	jae	ln12
	shl	ax,cl
	mov	[rep0L],ax
	sub	ax,bx
	shl	ax,1
	add	ax,offset probs + (P_DIST - 1) * 2
	xchg	bx,ax
	call	rcBack
	jmp	short ln14
;
; For a large distance, all but the low 4 bits are just bits.
;
ln12:	sub	cl,4
	mov	[rep0L],ax
	mov	[rep0H],dx
ln13:	call	rcHalf
	rcl	[rep0L],1
	rcl	[rep0H],1
	loop	ln13
	mov	cl,4
ln13a:	shl	[rep0L],1
	rcl	[rep0H],1
	loop	ln13a
	mov	cl,4
	mov	bx,offset probs + P_ALIGN * 2
	call	rcBack
	mov	dx,[rep0H]
ln14:	add	ax,[rep0L]
ln15:	mov	[rep0L],ax
	mov	[rep0H],dx
	pop	ax
	mov	cx,10 SHL 8 OR 7
	jmp	short ln28
ln20:	mov	bx,offset probs + P_REP0 * 2
	call	rcBit1			; is it the last distance?
	jc	ln21			; no
	mov	bx,offset probs + P_LONG * 2
	call	rcBit2			; is it just 1 byte?
	jc	ln24			; no
	mov	ax,1 - 2
	mov	cx,11 SHL 8 OR 9
	jmp	short ln28
ln21:	mov	bx,offset probs + P_REP1 * 2
	call	rcBit1
	mov	cx,1
	jnc	ln23
	mov	bx,offset probs + P_REP2 * 2
	call	rcBit1
	mov	cx,2
	adc	cl,ch
ln23:	call	useRep
ln24:	mov	bx,offset probs + P_REPLEN * 2
	call	rcLen
	mov	cx,11 SHL 8 OR 8
ln28:	inc	ax
	inc	ax
	mov	[matchLeft],ax
	cmp	byte ptr [lzState],7	; CL and CH are the next state, after a
	jb	ln28a			; literal and after a match
	mov	cl,ch
ln28a:	mov	byte ptr [lzState],cl
ln29:	mov	[codeL],di
	mov	[codeH],bp
	ret
ENDPROC	lzNext

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; useRep
;
; Make one of the last 4 distances the last one (rep0).
;
; Inputs:
;	CX = which one (1-3)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	lzNext
;
DEFPROC	useRep
	mov	bx,cx
	shl	bx,1
	shl	bx,1
	push	oldReps[bx]
	push	oldReps[bx+2]
ur1:	mov	ax,oldReps[bx-4]
	mov	dx,oldReps[bx-2]
	mov	oldReps[bx],ax
	mov	oldReps[bx+2],dx
	sub	bx,4
	jnz	ur1
	pop	[rep0H]
	pop	[rep0L]
	ret
ENDPROC	useRep

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rcLen
;
; Decode a length: a bit that's 0 if it's 0-7 (a tree of 8, for each posState),
; or else one that's 0 if it's 8-15 (another one), or else it's 16-271 (a tree
; of 256).
;
; Inputs:
;	BX -> probabilities
;
; Outputs:
;	AX = length - 2
;
; Modifies:
;	AX, BX, CX, DX (and see rcBit)
;
; Called by:
;	lzNext
;
DEFPROC	rcLen
	push	bx
	call	rcBit
	pop	bx
	lea	bx,[bx+2]
	jc	rl1
	inc	bx
	inc	bx			; BX -> first trees
	jmp	short rl3
rl1:	push	bx
	call	rcBit
	pop	bx
	lea	bx,[bx+2+16*8*2]	; BX -> second trees
	jc	rl2
	call	rl3
	add	ax,8
	ret
rl2:	add	bx,16*8*2
	mov	ax,256
	call	rcTree
	add	ax,16
	ret
rl3:	mov	ax,[posState]
	mov	cl,3
	shl	ax,cl
	add	bx,ax
	mov	ax,8			; (fall into rcTree)
ENDPROC	rcLen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rcTree, rcTree1
;
; Decode a number, starting with its high bit, where the bits so far (after a
; 1) select the probability of the next one.  rcTree1 decodes the rest of one.
;
; Inputs:
;	For rcTree, BX -> probabilities, and AX = the number's limit (a power
;	of 2)
;	For rcTree1, treeBase and treeLimit are those, and AX = the bits so far
;
; Outputs:
;	AX = number
;
; Modifies:
;	AX, BX, CX, DX (and see rcBit)
;
; Called by:
;	lzNext, rcLen (falls into it)
;
DEFPROC	rcTree
	mov	[treeBase],bx
	mov	[treeLimit],ax
	mov	ax,1
	DEFLBL	rcTree1,near
	push	ax
	xchg	bx,ax
	shl	bx,1
	add	bx,[treeBase]
	call	rcBit
	pop	ax
	rcl	ax,1
	cmp	ax,[treeLimit]
	jb	rcTree1
	sub	ax,[treeLimit]
	ret
ENDPROC	rcTree

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rcBack
;
; Like rcTree, but it starts with the number's low bit.
;
; Inputs:
;	BX -> probabilities
;	CX = number of bits
;
; Outputs:
;	AX = number, and DX = 0
;
; Modifies:
;	AX, BX, CX, DX (and see rcBit)
;
; Called by:
;	lzNext
;
DEFPROC	rcBack
	mov	[treeBase],bx
	push	cx
	mov	ax,1
rk1:	push	cx
	push	ax
	xchg	bx,ax
	shl	bx,1
	add	bx,[treeBase]
	call	rcBit
	pop	ax
	pop	cx
	rcl	ax,1
	loop	rk1
	pop	cx
	sub	bx,bx
rk2:	shr	ax,1			; reverse the bits
	rcl	bx,1
	loop	rk2
	xchg	ax,bx
	cwd
	ret
ENDPROC	rcBack

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rcBit1, rcBit2, rcBit
;
; Decode a bit.  The range is split in two, in proportion to the probability
; that the bit is 0: it's 0 if the code is in the first part.  Either way, that
; part becomes the range, and the probability moves 1/32 of the way to what the
; bit was.
;
; LZMA defines the first part's size as (range SHR 11) * probability, where a
; probability is a fraction of 2048.  Ours are fractions of 65536 (32 times as
; large), so the same thing is ((range AND NOT 7FFh) * probability) SHR 16,
; which takes just two MULs, and no shifts.
;
; Inputs:
;	BX -> probability (for rcBit1, the first state's, and for rcBit2, the
;	first state's first position's)
;	BP:DI = code
;	SI -> next input byte
;
; Outputs:
;	Carry = bit; BP, DI, and SI updated
;
; Modifies:
;	AX, BX (rcBit1 and rcBit2 only), CX, DX, BP, SI, DI
;
; Called by:
;	lzNext, rcBack, rcLen, rcTree
;
DEFPROC	rcBit1
	add	bx,[lzState]
	add	bx,[lzState]
	jmp	short rcBit
	DEFLBL	rcBit2,near
	mov	ax,[lzState]
	mov	cl,5
	shl	ax,cl
	add	bx,ax
	add	bx,[posState]
	DEFLBL	rcBit,near
	cmp	[rngTop],0		; is the range less than 24 bits?
	jne	rb1			; no
	call	rcShift
rb1:	mov	ax,[rngL]
	and	ax,0F800h
	mul	word ptr [bx]
	mov	cx,dx
	mov	ax,[rngH]
	mul	word ptr [bx]
	add	ax,cx
	adc	dx,0			; DX:AX = size of the first part
	mov	cl,5
	cmp	bp,dx
	jne	rb2
	cmp	di,ax
rb2:	jae	rb3
	mov	[rngL],ax
	mov	[rngH],dx
	mov	ax,[bx]
	neg	ax
	shr	ax,cl
	and	al,0E0h
	add	[bx],ax			; (which can't overflow)
	ret				; carry is clear
rb3:	sub	di,ax
	sbb	bp,dx
	sub	[rngL],ax
	sbb	[rngH],dx
	mov	ax,[bx]
	shr	ax,cl
	and	al,0E0h
	sub	[bx],ax
	stc
	ret
ENDPROC	rcBit1

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rcHalf
;
; Decode a bit that's as likely to be 0 as 1, so it has no probability.
;
; Inputs:
;	See rcBit
;
; Outputs:
;	Carry = bit; BP, DI, and SI updated
;
; Modifies:
;	AX, DX, BP, SI, DI
;
; Called by:
;	lzNext
;
DEFPROC	rcHalf
	cmp	[rngTop],0
	jne	rh1
	call	rcShift
rh1:	shr	[rngH],1
	rcr	[rngL],1
	mov	ax,[rngL]
	mov	dx,[rngH]
	cmp	bp,dx
	jne	rh2
	cmp	di,ax
rh2:	cmc
	jnc	rh9
	sub	di,ax
	sbb	bp,dx
	stc
rh9:	ret
ENDPROC	rcHalf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rcShift
;
; Multiply the range by 256, and the code, too, which gets another byte of the
; input.
;
; Inputs:
;	See rcBit
;
; Outputs:
;	BP, DI, and SI updated
;
; Modifies:
;	AX, DX, BP, SI, DI
;
; Called by:
;	rcBit, rcHalf
;
DEFPROC	rcShift
	mov	ax,[rngM]
	mov	dh,byte ptr [rngL]
	mov	dl,0
	mov	[rngL],dx
	mov	[rngH],ax
	mov	ax,di
	mov	dx,bp
	mov	dh,dl
	mov	dl,ah
	mov	bp,dx
	mov	ah,al
	call	getByte
	xchg	di,ax
	ret
ENDPROC	rcShift

CODE	ends

	ENDIF

	end
