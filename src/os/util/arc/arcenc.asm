;
; BASIC-DOS Archive Utility Encoders
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Compressing a file into an archive (see addFile): ZIP's "shrink" method or
; ARC's "crunch" (type 8), which PKZIP 1.02 and ARC 5.12 wrote, and which
; decoders still support; or if that isn't smaller, storing it as is.  Both are
; LZW (see lzwEnc), and they follow the decoders' rules exactly (see emit),
; since the decoders have no other way to know what we did.
;
; While a file is being encoded, these registers are reserved:
;
;	SI -> next input byte (see getSrc)
;	DI -> next output byte (see putOut)
;	ES = dictSeg (the codes' children; see ENC_CHILD)
;
	DOSFUNC equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<addCRC,arcFatal,crcFix,partialClear,seekTmp,writeTmp>
	EXTBYTE	<crcTab,inBuf,inEnd,work,srcPath,isZip,VERB_READ>
	EXTWORD	<dictSeg,errVerb,srcHdl>
	EXTLONG	<dataPos,srcSize,tmpPos>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

lzPrefix	equ	word ptr work + LZ_PREFIX
lzSuffix	equ	byte ptr work + LZ_SUFFIX
outBuf		equ	work + ENC_OUT
outLim		equ	work + WORK_LEN

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; encode
;
; Compress a file to the temporary archive, after its header.  If the output
; becomes larger than the file, or isn't smaller in the end, start over and
; store the file instead.
;
; Inputs:
;	srcHdl = handle of the file, and srcSize = its size
;	dataPos = tmpPos = position of the output
;	isZip is nonzero for ZIP's method, zero for ARC's
;
; Outputs:
;	AL is nonzero if the file was compressed, zero if it was stored;
;	encCRC, encCSize, and encSize are set (it doesn't return if there's
;	an error)
;
; Modifies:
;	Any
;
; Called by:
;	addFile
;
DEFPROC	encode
	mov	[encSP],sp
	call	crcFix			; AX = the CRC's initial value
	mov	di,offset encCRC
	stosw
	stosw
	sub	ax,ax
	mov	cx,7
	rep	stosw			; zero encCSize through codeCount
	mov	[rleCount],al
	mov	ax,[srcSize].LW
	or	ax,[srcSize].HW		; is the file empty?
	jz	encStore		; yes
	mov	si,offset inEnd		; (nothing has been read yet)
	mov	[inLim],si
	mov	di,offset outBuf
	mov	es,[dictSeg]
	mov	al,[isZip]
	mov	[encShrink],al
	mov	bx,offset getSrc
	mov	cx,1 SHL 13		; 13-bit codes
	test	al,al
	jnz	en1
	mov	byte ptr [di],12	; "crunch" starts with the most bits
	inc	di
	mov	bx,offset rleGet	; and packs repeated bytes first
	mov	ch,(1 SHL 12) SHR 8	; 12-bit codes
en1:	mov	[encGet],bx
	mov	[encMax],cx
	call	lzwEnc
	call	flushOut
	push	ds
	pop	es
	mov	ax,[encCSize].LW
	mov	dx,[encCSize].HW
	cmp	dx,[encSize].HW
	jne	en2
	cmp	ax,[encSize].LW
en2:	jae	encStore		; it isn't smaller
	mov	al,1
en8:	push	ax
	call	crcFix
	xor	[encCRC].LW,ax		; finish the CRC
	xor	[encCRC].HW,ax
	pop	ax
	ret
;
; Store the file: start over, at the beginning of the input and the output.
;
	DEFLBL	encStore,near
	mov	sp,[encSP]
	push	ds
	pop	es
	sub	cx,cx
	sub	dx,dx
	mov	bx,[srcHdl]
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	rsErr
	mov	si,offset dataPos
	mov	di,offset tmpPos
	movsw
	movsw
	call	seekTmp
	call	crcFix
	mov	[encCRC].LW,ax
	mov	[encCRC].HW,ax
	sub	ax,ax
	mov	[encSize].LW,ax
	mov	[encSize].HW,ax
es1:	mov	dx,offset work
	mov	cx,WORK_LEN
	call	readSrc
	xchg	cx,ax			; CX = bytes read
	jcxz	es2
	call	writeTmp
	jmp	es1
es2:	mov	si,offset encSize
	mov	di,offset encCSize
	movsw
	movsw
	mov	al,0
	jmp	en8
ENDPROC	encode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readSrc
;
; Read from the file, and add what was read to its size and CRC.
;
; Inputs:
;	DS:DX -> buffer
;	CX = number of bytes
;
; Outputs:
;	AX = number of bytes read (it doesn't return if there's an error)
;
; Modifies:
;	AX, BX
;
; Called by:
;	encode, getSrc
;
DEFPROC	readSrc
	mov	bx,[srcHdl]
	mov	ah,DOS_HDL_READ
	int	21h
	jc	rsErr
	push	cx
	push	dx
	push	si
	push	di
	xchg	cx,ax			; CX = bytes read
	jcxz	rs9
	add	[encSize].LW,cx
	adc	[encSize].HW,0
	mov	si,dx
	mov	bx,offset encCRC
	mov	di,offset crcTab
	call	addCRC
rs9:	xchg	ax,cx
	pop	di
	pop	si
	pop	dx
	pop	cx
	ret
rsErr:	mov	si,offset srcPath
	mov	[errVerb],offset VERB_READ
	jmp	arcFatal
ENDPROC	readSrc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSrc
;
; Get the next byte of the file.  The end of the file is the end every time.
;
; Inputs:
;	SI -> next input byte
;
; Outputs:
;	If carry clear, AL = byte, SI updated; otherwise, the file has ended
;
; Modifies:
;	AL, SI
;
; Called by:
;	lzwEnc (via encGet), rleGet
;
DEFPROC	getSrc
	cmp	[inLim],si		; is the buffer empty?
	je	gs1			; yes
	lodsb				; (carry is clear)
	ret
gs1:	push	ax
	push	bx
	push	cx
	push	dx
	mov	dx,offset inBuf
	mov	cx,INBUF_LEN
	call	readSrc
	mov	si,dx
	add	ax,dx
	mov	[inLim],ax
	cmp	ax,si			; anything?
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	jbe	gs9			; no
	lodsb				; (carry is clear)
	ret
gs9:	stc
	ret
ENDPROC	getSrc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rleGet
;
; Get the next byte of the file, with repeated bytes packed (the reverse of
; putRLE): 3 or more of the same byte become the byte, RLE_MARK, and a count
; of up to 255, and RLE_MARK itself becomes RLE_MARK and zero.  The bytes after
; the first one are kept in rleNext (and rleCount says how many).
;
; Inputs:
;	SI -> next input byte
;
; Outputs:
;	If carry clear, AL = byte, SI updated; otherwise, the file has ended
;
; Modifies:
;	AX, SI
;
; Called by:
;	lzwEnc (via encGet)
;
RLE_MARK	equ	90h

DEFPROC	rleGet
	cmp	[rleCount],0		; are there more bytes from last time?
	je	rg1			; no
	dec	[rleCount]
	mov	ax,[rleNext]
	mov	byte ptr [rleNext],ah	; (carry is clear)
	ret
rg1:	call	getSrc
	jc	rg9
	cmp	al,RLE_MARK
	jne	rg2
	mov	byte ptr [rleCount],1
	mov	byte ptr [rleNext],0	; (carry is clear)
	ret
rg2:	push	cx
	mov	ah,al			; AH = the byte
	mov	cx,1			; CX = how many there are
rg3:	cmp	cl,255
	je	rg5
	call	getSrc
	jc	rg5
	cmp	al,ah
	jne	rg4
	inc	cx
	jmp	rg3
rg4:	dec	si			; (that's for next time)
rg5:	cmp	cl,2
	mov	al,ah			; AL = the byte
	jb	rg8
	je	rg6
	mov	ch,cl
	mov	cl,RLE_MARK
	mov	[rleNext],cx		; RLE_MARK and the count follow it
	mov	cl,2
	jmp	short rg7
rg6:	mov	byte ptr [rleNext],al	; or the byte again
	mov	cl,1
rg7:	mov	[rleCount],cl
rg8:	pop	cx
	clc
rg9:	ret
ENDPROC	rleGet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lzwEnc
;
; Find the longest string that's in the table, output its code (see emit), and
; start over with the byte that followed it.
;
; Inputs:
;	encGet = getSrc or rleGet
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	encode
;
DEFPROC	lzwEnc
	call	encReset
	call	word ptr [encGet]
	jc	lw9
lw0:	mov	[encFirst],al
	mov	bl,al
	mov	bh,0			; BX = code of the string so far
lw1:	call	word ptr [encGet]
	jc	lw8
	inc	[winIn]
	push	bx
	add	bx,bx
	mov	bx,es:[bx+ENC_CHILD]
lw2:	test	bx,bx			; is there a child with this byte?
	jz	lw3			; no
	cmp	lzSuffix[bx],al
	je	lw4			; yes
	add	bx,bx
	mov	bx,es:[bx+ENC_SIB]
	jmp	lw2
lw4:	pop	dx			; that's the new string
	jmp	lw1
lw3:	pop	bx
	push	ax
	xchg	ax,bx			; AX = code
	call	emit
	cmp	[encShrink],0
	jne	lw5
	call	chkClear
lw5:	pop	ax
	jmp	lw0
lw8:	xchg	ax,bx
	call	emit
	cmp	[bitCnt],0
	je	lw9
	mov	al,[bitBuf]
	call	putOut
lw9:	ret
ENDPROC	lzwEnc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; emit
;
; Output a code, after updating the table as the decoder will (see uncrush),
; which adds a string when it reads a code: the previous string and the first
; character of the new one.  That's the string that we just failed to find,
; but we add it only now, so that partialClear removes the same strings.
;
; The decoder puts it in the next free code; if that's the end of the table,
; it doesn't add anything (but "crunch" still counts it).  If partialClear
; removed the previous string, the decoder adds the new one anyway, so we do,
; too, but we can't use it (see LZ_GONE).
;
; "Crunch" gets another bit whenever the decoder could need it (see bump).
; "Shrink" gets one only when a code needs it, and then code 256 and 1 say so;
; and when the table is full, code 256 and 2 clear part of it.
;
; Inputs:
;	AX = code
;	encFirst = first character of its string
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	lzwEnc
;
DEFPROC	emit
	push	ax
	cmp	[encShrink],0
	jne	em1
	call	bump
em1:	mov	dx,[encOld]
	cmp	dx,LZ_ROOT		; is there a previous string?
	je	em5			; no
	mov	cx,[encNext]		; CX = next free code
	mov	[encFree],cx
	cmp	cx,[encMax]		; is it in the table?
	jae	em4			; no
	mov	bx,dx
	add	bx,bx
	cmp	lzPrefix[bx],LZ_FREE	; was the previous string removed?
	jne	em2			; no
	or	dh,LZ_GONE		; yes
em2:	mov	bx,cx
	mov	al,[encFirst]
	mov	lzSuffix[bx],al
	add	bx,bx
	mov	lzPrefix[bx],dx
	test	dh,LZ_GONE
	jnz	em3
	mov	word ptr es:[bx+ENC_CHILD],0 ; it has no children,
	push	bx
	mov	bx,dx
	add	bx,bx
	xchg	cx,es:[bx+ENC_CHILD]	; and it's its prefix's first child
	pop	bx
	mov	es:[bx+ENC_SIB],cx
	shr	bx,1
	mov	cx,bx
em3:	call	findFree
	jmp	short em5
em4:	inc	cx			; (the decoder counts past the end)
	mov	[encNext],cx
em5:	pop	ax
	cmp	[encShrink],0
	je	em6
	cmp	ax,[encLimit]		; does the code need another bit?
	jbe	em6			; no
	push	ax
	mov	ax,256
	call	putCode
	mov	ax,1
	call	putCode
	call	moreBits
	pop	ax
em6:	mov	[encOld],ax
	call	putCode
	cmp	[encShrink],0
	je	em9
	mov	ax,[encNext]
	cmp	ax,[encMax]		; is the table full?
	jb	em9			; no
	mov	ax,256
	call	putCode
	mov	ax,2
	call	putCode
	jmp	short encClear
em9:	ret
ENDPROC	emit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; encClear
;
; Clear part of the table (see partialClear), and then link every string that
; it kept (and that we can use) to its prefix again.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, BP
;
; Called by:
;	emit
;
DEFPROC	encClear
	call	partialClear
	push	di
	sub	di,di			; ES:DI -> ENC_CHILD
	sub	ax,ax
	mov	cx,LZ_CODES
	rep	stosw			; no code has any children
	pop	di
	mov	bx,257 * 2
ec1:	mov	dx,lzPrefix[bx]
	test	dh,80h OR LZ_GONE	; is it free, or unusable?
	jnz	ec2			; yes
	mov	cx,bx
	shr	cx,1			; CX = code
	push	bx
	mov	bx,dx
	add	bx,bx
	xchg	cx,es:[bx+ENC_CHILD]
	pop	bx
	mov	es:[bx+ENC_SIB],cx
ec2:	inc	bx
	inc	bx
	cmp	bx,LZ_CODES * 2
	jb	ec1
	mov	cx,256
	mov	[encFree],cx		; (fall into findFree)
ENDPROC	encClear

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findFree
;
; Find the next free code, as the decoder will.
;
; Inputs:
;	CX = last code used
;
; Outputs:
;	encNext = next free code (encMax if none)
;
; Modifies:
;	BX
;
; Called by:
;	emit, encClear (falls into it)
;
DEFPROC	findFree
	mov	bx,cx
ff1:	inc	bx
	cmp	bx,[encMax]
	jae	ff9
	push	bx
	add	bx,bx
	cmp	lzPrefix[bx],LZ_FREE
	pop	bx
	jne	ff1
ff9:	mov	[encNext],bx
	ret
ENDPROC	findFree

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bump
;
; For "crunch", give the next code another bit if the decoder will (see
; uncrush), after the rest of a group of 8 codes (see lzAlign).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	chkClear, emit
;
DEFPROC	bump
	mov	ax,[encFree]
	cmp	ax,[encLimit]		; could the next code need another bit?
	jb	bp9			; no
	cmp	[encBits],12
	je	bp9			; (it can't have one)
	call	padCodes
	DEFLBL	moreBits,near
	inc	[encBits]
	stc
	rcl	[encLimit],1		; encLimit = encLimit * 2 + 1
bp9:	ret
padCodes:
	test	byte ptr [codeCount],7		; is that the end of a group?
	jz	bp9			; yes
	sub	ax,ax
	call	putCode
	jmp	padCodes
ENDPROC	bump

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkClear
;
; Once the "crunch" table is full, check the output for every CHECK_GAP bytes
; of input, and if there's more than the last time, clear the table (code 256,
; which also ends a group of codes).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	lzwEnc
;
DEFPROC	chkClear
	mov	ax,[encNext]
	cmp	ax,[encMax]		; is the table full?
	jb	cc9			; no
	cmp	[winIn],CHECK_GAP
	jb	cc9
	call	outCount
	mov	dx,ax
	sub	ax,[winMark]		; AX = output since the last check
	cmp	ax,[winLast]		; is there more?
	ja	cc1			; yes
	mov	[winLast],ax
	mov	[winMark],dx
	mov	[winIn],0
cc9:	ret
cc1:	call	bump
	mov	ax,256
	call	putCode
	call	padCodes		; (fall into encReset)
ENDPROC	chkClear

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; encReset
;
; Start with codes for only the 256 characters (see lzReset).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX
;
; Called by:
;	chkClear (falls into it), lzwEnc
;
DEFPROC	encReset
	push	di
	push	es
	push	ds
	pop	es
	mov	di,offset lzPrefix
	mov	ax,LZ_ROOT
	mov	cx,256
	rep	stosw
	mov	ax,LZ_FREE
	mov	cx,LZ_CODES - 256
	rep	stosw
	pop	es
	sub	ax,ax
	sub	di,di			; ES:DI -> ENC_CHILD
	mov	cx,256
	rep	stosw			; the characters have no children
	pop	di
	mov	[winIn],ax
	dec	ax
	mov	[encOld],ax		; (LZ_ROOT)
	mov	[winLast],ax
	mov	[encFree],256
	mov	[encNext],257
	mov	byte ptr [encBits],9
	mov	[encLimit],511
	call	outCount
	mov	[winMark],ax
	ret
ENDPROC	encReset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; outCount
;
; Inputs:
;	DI -> next output byte
;
; Outputs:
;	AX = low word of the number of bytes output so far
;
; Modifies:
;	AX
;
; Called by:
;	chkClear, encReset
;
DEFPROC	outCount
	mov	ax,di
	sub	ax,offset outBuf
	add	ax,[encCSize].LW
	ret
ENDPROC	outCount

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; putCode
;
; Output a code, with the first bit in the low bit of a byte (see getBits).
;
; Inputs:
;	AX = code
;	encBits = number of bits
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	bump, chkClear, emit
;
DEFPROC	putCode
	push	cx
	push	dx
	mov	cl,[bitCnt]
	mov	dx,ax
	shl	ax,cl
	neg	cl
	add	cl,16
	shr	dx,cl			; DX:AX = code SHL bitCnt
	or	al,[bitBuf]
	mov	cl,[bitCnt]
	add	cl,[encBits]		; CL = number of bits in DX:AX
pc1:	cmp	cl,8
	jb	pc2
	call	putOut
	mov	al,ah
	mov	ah,dl
	sub	cl,8
	jmp	pc1
pc2:	mov	[bitBuf],al
	mov	[bitCnt],cl
	inc	[codeCount]
	pop	dx
	pop	cx
	ret
ENDPROC	putCode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; putOut
;
; Output a byte, and (flushOut) write the output buffer.  If the output is
; already larger than the file, then store the file instead.
;
; Inputs:
;	AL = byte (for putOut)
;	DI -> next output byte
;
; Outputs:
;	DI updated
;
; Modifies:
;	DI
;
; Called by:
;	encode, lzwEnc, putCode
;
DEFPROC	putOut
	mov	[di],al
	inc	di
	cmp	di,offset outLim	; is the buffer full?
	je	flushOut		; yes
	ret
	DEFLBL	flushOut,near
	push	ax
	push	bx
	push	cx
	push	dx
	mov	dx,offset outBuf
	mov	cx,di
	sub	cx,dx			; CX = bytes in the buffer
	jcxz	fo9
	add	[encCSize].LW,cx
	adc	[encCSize].HW,0
	mov	ax,[srcSize].LW
	mov	bx,[srcSize].HW
	cmp	bx,[encCSize].HW
	jne	fo1
	cmp	ax,[encCSize].LW
fo1:	jae	fo2
	jmp	encStore		; it's larger than the file
fo2:	call	writeTmp
	mov	di,dx
fo9:	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	putOut

	even
encSP		dw	0		; SP to restore to store the file
encGet		dw	0		; getSrc or rleGet
encMax		dw	0		; number of codes
encOld		dw	0		; previous code (LZ_ROOT if none)
encFree		dw	0		; last free code (see uncrush's lzFree)
encNext		dw	0		; next free code
encLimit	dw	0		; largest code of encBits bits
inLim		dw	0		; -> end of the input in inBuf
rleNext		dw	0		; bytes that rleGet has kept
winIn		dw	0		; input since the last ratio check
winLast		dw	0		; output between the last two checks
winMark		dw	0		; output so far, at the last check
;
; addFile writes the first three to the header, in this order, and encode
; zeroes encCSize through codeCount.
;
encCRC		dd	0		; CRC of the file
encCSize	dd	0		; size of the output
encSize		dd	0		; size of the file
encBits		db	0		; bits in the next code
encShrink	db	0		; nonzero for "shrink"
encFirst	db	0		; first character of the string
bitBuf		db	0		; bits not yet output,
bitCnt		db	0		; and how many there are
codeCount	db	0		; number of codes (modulo 256)
rleCount	db	0		; number of bytes in rleNext
	public	encCRC,encCSize,encSize

CODE	ends

	end
