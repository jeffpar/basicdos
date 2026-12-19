;
; BASIC-DOS Archive Utility ARC Decoders
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The decoders for all the types of data in ARC files, and for ZIP's "shrink"
; method, which is LZW, too.  See arcio.asm for the registers that they use.
;
; Most of ARC's types have repeated bytes that were packed first (see putRLE).
;
	DOSFUNC equ 1
	include	macros.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<decBad,getBits,getByte,initBits,putByte,putBytes>
	EXTNEAR	<rawCopy,setWin>
	EXTBYTE	<work,rleFlag,rleLast>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

lzPrefix	equ	word ptr work + LZ_PREFIX
lzNext		equ	word ptr work + LZ_NEXT
lzSuffix	equ	byte ptr work + LZ_SUFFIX
lzStkEnd	equ	byte ptr work + LZ_STKEND
nodes		equ	word ptr work

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unstore, unpack
;
; Copy data that wasn't compressed (ARC types 1 and 2, and ZIP's method 0), or
; (unpack) has only repeated bytes (ARC type 3).
;
; Inputs:
;	SI -> input, DI -> output
;
; Outputs:
;	None (they run until decode ends them)
;
; Modifies:
;	Any
;
; Called by:
;	decode
;
DEFPROC	unstore
	mov	cx,8000h
	call	rawCopy
	jmp	unstore
ENDPROC	unstore

DEFPROC	unpack
	call	getByte
	call	putRLE
	jmp	unpack
ENDPROC	unpack

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; putRLE
;
; Output a byte of data with repeated bytes: RLE_MARK and a count repeat the
; last byte (which the count includes), and RLE_MARK and zero are RLE_MARK
; itself (which can't be repeated).  rleBytes outputs a string of them.
;
; Inputs:
;	AL = byte (or for rleBytes, SI -> bytes and CX = number of bytes)
;	DI -> next output byte
;
; Outputs:
;	DI updated
;
; Modifies:
;	AL, DI (and for rleBytes, CX and SI)
;
; Called by:
;	lzOut (via rleBytes), unpack, unsqueeze
;
RLE_MARK	equ	90h

DEFPROC	putRLE
	cmp	[rleFlag],0		; is this a count?
	jne	pr2			; yes
	cmp	al,RLE_MARK
	je	pr1
	mov	[rleLast],al
	jmp	putByte
pr1:	inc	[rleFlag]
	ret
pr2:	dec	[rleFlag]
	test	al,al
	jz	pr5
	push	cx
	mov	cl,al
	mov	ch,0
	mov	al,[rleLast]
	jmp	short pr4
pr3:	call	putByte
pr4:	loop	pr3
	pop	cx
	ret
pr5:	mov	al,RLE_MARK
	jmp	putByte
	DEFLBL	rleBytes,near
	lodsb
	call	putRLE
	loop	rleBytes
	ret
ENDPROC	putRLE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unsqueeze
;
; ARC type 4: packed, and then Huffman codes.  The data begins with the tree:
; the number of nodes (a word, up to 256), and the two children of each node,
; for the next input bit of 0 or 1; each one is a node, or the inversion of a
; byte (or of 256, which marks the end of the data).
;
; Inputs:
;	SI -> input, DI -> output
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
DEFPROC	unsqueeze
	call	getWord
	cmp	ax,256
	ja	uq9
	xchg	dx,ax			; DX = number of nodes
	mov	cx,dx
	jcxz	uq9
	add	cx,cx			; CX = number of children
	mov	bx,offset nodes
uq1:	call	getWord
	cmp	ax,dx			; is it a node that exists?
	jl	uq2			; yes (or a byte)
	mov	ax,-1 - 256		; no, so make it invalid
uq2:	mov	[bx],ax
	inc	bx
	inc	bx
	loop	uq1			; (so CH = 0, for no input bits)
uq3:	sub	bx,bx			; BX = first node
uq4:	dec	ch
	jns	uq5
	call	getByte
	mov	dl,al			; DL = the next 8 bits
	mov	ch,7
uq5:	shr	dl,1
	rcl	bx,1			; BX = node * 2 + the next bit
	add	bx,bx
	mov	bx,nodes[bx]
	test	bx,bx			; is the child a node, too?
	jns	uq4			; yes
	not	bx
	test	bh,bh			; is it a byte?
	jnz	uq9			; no
	xchg	ax,bx
	call	putRLE
	jmp	uq3
uq9:	jmp	decBad
ENDPROC	unsqueeze

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getWord
;
; Get the next word of input.
;
; Inputs:
;	SI -> next input byte
;
; Outputs:
;	AX = word, SI updated
;
; Modifies:
;	AX, SI
;
; Called by:
;	unsqueeze
;
DEFPROC	getWord
	call	getByte
	mov	ah,al
	call	getByte
	xchg	al,ah
	ret
ENDPROC	getWord

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; uncrunch5, uncrunch6, uncrunch7
;
; ARC types 5 through 7: 12-bit LZW codes, where a string's code is its slot
; in a hash table (see hashAdd).  Type 5 wasn't packed first, and type 7 has a
; different hash function.  Strings are added until the table is full.
;
; Inputs:
;	SI -> input, DI -> output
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
DEFPROC	uncrunch5
	mov	ax,offset putBytes
	mov	bx,offset oldHash
	jmp	short un1
	DEFLBL	uncrunch6,near
	mov	bx,offset oldHash
	jmp	short un0
	DEFLBL	uncrunch7,near
	mov	bx,offset newHash
un0:	mov	ax,offset rleBytes
un1:	mov	[lzPut],ax
	mov	[lzHash],bx
	mov	ax,WIN_LZW
	call	setWin
	push	di
	mov	di,offset lzPrefix
	mov	ax,LZ_FREE
	mov	cx,LZ_CODES / 2
	rep	stosw
	pop	di
	mov	[codeHalf],cl		; (CX = 0)
	mov	dx,LZ_ROOT		; DX = prefix of the first 256 strings
	mov	[lzOld],dx		; (and there's no previous code)
	sub	ax,ax
un2:	push	ax
	call	hashAdd
	pop	ax
	inc	al
	jnz	un2
	mov	[lzFree],LZ_CODES / 2 - 256
un3:	call	getCode12
	push	ax
	xchg	bx,ax			; BX = code
	call	lzOut			; AL = first character
	mov	dx,[lzOld]
	cmp	dx,LZ_ROOT
	je	un4			; (that was the first code)
	cmp	[lzFree],0		; is there any room left?
	je	un4			; no
	dec	[lzFree]
	call	hashAdd			; add the previous string and AL
un4:	pop	[lzOld]
	jmp	un3
ENDPROC	uncrunch5

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getCode12
;
; Get a 12-bit code, which starts with the high bits of a byte: every two codes
; are in three bytes.
;
; Inputs:
;	SI -> next input byte
;
; Outputs:
;	AX = code, SI updated
;
; Modifies:
;	AX, CL, SI
;
; Called by:
;	uncrunch5
;
DEFPROC	getCode12
	xor	byte ptr [codeHalf],1		; does it start a byte?
	jz	gc1			; no
	call	getByte
	mov	ah,al
	call	getByte
	mov	[codeByte],al
	mov	cl,4
	shr	ax,cl
	ret
gc1:	call	getByte
	mov	ah,[codeByte]
	and	ah,0Fh
	ret
ENDPROC	getCode12

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hashAdd
;
; Add a string to the hash table of ARC types 5 through 7.  If its slot is in
; use, follow the list of strings that had the same problem to the last one,
; start 101 slots after it, and use (and add to the list) the next free slot.
; Slots are doubled here, to be offsets in lzPrefix and lzNext.
;
; Inputs:
;	DX = prefix code, AL = last character
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CL, BP
;
; Called by:
;	uncrunch5
;
DEFPROC	hashAdd
	push	ax
	mov	ah,0
	add	ax,dx
	push	dx
	call	word ptr [lzHash]
	pop	dx
	and	ah,0Fh			; AX = slot
	xchg	bx,ax
	add	bx,bx
	cmp	lzPrefix[bx],LZ_FREE
	je	ha5
ha1:	mov	bp,bx
	mov	bx,lzNext[bx]
	test	bx,bx			; is there another one in the list?
	jnz	ha1			; yes
	lea	bx,[bp+101*2]
ha3:	and	bh,1Fh			; (after the last slot is the first)
	cmp	lzPrefix[bx],LZ_FREE
	je	ha4
	inc	bx
	inc	bx
	jmp	ha3
ha4:	mov	lzNext[bp],bx
ha5:	mov	lzNext[bx],0
	mov	lzPrefix[bx],dx
	shr	bx,1
	pop	ax
	mov	lzSuffix[bx],al
	ret
;
; The hash functions: AX = prefix code + last character, and they return the
; slot in the low 12 bits of AX (and modify CL and DX).  The first is bits 6
; through 17 of the square of AX (with bit 11 set).
;
oldHash:or	ah,08h
	mul	ax
	mov	cl,6
	shr	ax,cl
	shl	dl,1
	shl	dl,1
	or	ah,dl
	ret
newHash:mov	dx,15073
	mul	dx
	ret
ENDPROC	hashAdd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lzOut
;
; Output a code's string.  If the code isn't in use, then it's the one that is
; about to be added: the previous string and its own first character.
;
; Inputs:
;	BX = code (0 to LZ_CODES - 1)
;	lzOld = previous code, lzChar = first character of its string
;	DI -> next output byte
;
; Outputs:
;	AL = lzChar = first character of the string
;	DI updated
;
; Modifies:
;	AX, BX, BP, DI
;
; Called by:
;	lzw, uncrunch5
;
DEFPROC	lzOut
	push	cx
	push	dx
	push	si
	push	di
	mov	di,offset lzStkEnd
	mov	bp,bx
	add	bp,bp
	cmp	lzPrefix[bp],LZ_FREE
	jne	lo1
	mov	al,[lzChar]
	dec	di
	mov	[di],al
	mov	bx,[lzOld]
	and	bx,LZ_CODES - 1		; (in case it's LZ_ROOT)
lo1:	mov	cx,LZ_CODES - 1		; (bad data could have a loop)
lo2:	mov	al,lzSuffix[bx]
	dec	di
	mov	[di],al
	add	bx,bx
	mov	bx,lzPrefix[bx]
	cmp	bx,LZ_CODES
	jae	lo3
	loop	lo2
lo3:	inc	bx			; did we reach an LZ_ROOT?
	jnz	lo9			; no
	mov	[lzChar],al
	mov	si,di
	mov	cx,offset lzStkEnd
	sub	cx,si			; CX = length of the string at SI
	pop	di
	call	word ptr [lzPut]
	pop	si
	pop	dx
	pop	cx
	mov	al,[lzChar]
	ret
lo9:	jmp	decBad
ENDPROC	lzOut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; uncrush, unsquash, unshrink
;
; ARC types 8 and 9, and ZIP's method 1: LZW codes that start with 9 bits and
; can have 12 ("crush", which was packed first) or 13.  Code 256 is special: in
; ARC files, it starts over with no strings, and in ZIP files, the next code is
; either 1, for codes with another bit (ARC's get one whenever they need it),
; or 2, to remove every string that isn't part of another one.
;
; Each new string is the previous one, and the first character of the next one;
; we add it before that's known, with the previous string's first character
; instead, since if the next code is (or if part of it is) the new string, the
; two characters are the same.
;
; Inputs:
;	SI -> input, DI -> output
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
DEFPROC	uncrush
	call	getByte
	cmp	al,12			; the most bits that a code can have
	jne	lo9
	mov	bx,offset rleBytes
	mov	ah,0
	jmp	short lz0
	DEFLBL	unsquash,near
	mov	ax,13
	jmp	short un5
	DEFLBL	unshrink,near
	mov	ax,(1 SHL 8) OR 13	; (AH is lzShrink)
un5:	mov	bx,offset putBytes
lz0:	mov	word ptr [lzMaxBits],ax
	mov	[lzPut],bx
	xchg	cx,ax
	mov	ax,1
	shl	ax,cl
	mov	[lzMax],ax
	mov	ax,WIN_LZW
	call	setWin
	call	initBits
	mov	[lzCount],0
	call	lzReset
lz1:	cmp	[lzShrink],0
	jne	lz2
	mov	ax,[lzLimit]
	cmp	[lzFree],ax		; could the next code need another bit?
	jb	lz2			; no
	mov	al,[lzBits]
	cmp	al,[lzMaxBits]
	je	lz2			; (it can't have one)
	call	lzAlign
	inc	[lzBits]
	shl	[lzLimit],1
	inc	[lzLimit]
lz2:	call	lzGet			; AX = code
	cmp	ax,256
	je	lz6
	push	ax
	sub	bx,bx
	mov	[lzNew],bx
	mov	ax,[lzOld]
	cmp	ax,LZ_ROOT		; is there a previous string?
	je	lz5			; no
	mov	bx,[lzFree]
lz3:	inc	bx			; find the next free code
	mov	[lzFree],bx
	cmp	bx,[lzMax]
	jae	lz5			; there aren't any more
	mov	bp,bx
	add	bp,bp
	cmp	lzPrefix[bp],LZ_FREE
	jne	lz3
	mov	[lzNew],bx
	mov	lzPrefix[bp],ax
	mov	al,[lzChar]
	mov	lzSuffix[bx],al
lz5:	pop	bx
	push	bx
	call	lzOut			; AL = first character
	pop	[lzOld]
	mov	bx,[lzNew]
	test	bx,bx
	jz	lz1
	mov	lzSuffix[bx],al
	jmp	lz1
lz6:	cmp	[lzShrink],0
	jne	lz7
	call	lzAlign
	call	lzReset
	jmp	lz1
lz7:	call	lzGet
	dec	ax
	jnz	lz8
	inc	[lzBits]
	cmp	[lzBits],13
	ja	lz8a
lz7a:	jmp	lz1
lz8:	dec	ax
	jnz	lz8a
	call	partialClear
	jmp	lz7a
lz8a:	jmp	decBad
ENDPROC	uncrush

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lzGet
;
; Get the next code.  ARC's codes were written 8 at a time, so before a change
; in their size, lzAlign discards the rest of the 8.
;
; Inputs:
;	DX = bits, CH = number of bits in DX
;	SI -> next input byte
;
; Outputs:
;	For lzGet, AX = code
;	CH, DX, and SI updated
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	uncrush (also via lzAlign)
;
DEFPROC	lzGet
	inc	[lzCount]
	mov	cl,[lzBits]
	jmp	getBits
la1:	call	lzGet
	DEFLBL	lzAlign,near
	test	byte ptr [lzCount],7
	jnz	la1
	ret
ENDPROC	lzGet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lzReset
;
; Start with codes for only the 256 characters, and no previous string.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX
;
; Called by:
;	uncrush
;
DEFPROC	lzReset
	push	cx
	push	di
	mov	di,offset lzPrefix
	mov	ax,LZ_ROOT
	mov	[lzOld],ax
	mov	cx,256
	mov	[lzFree],cx		; (code 256 is never used)
	rep	stosw
	mov	ax,LZ_FREE
	mov	cx,LZ_CODES - 256
	rep	stosw
	sub	bx,bx
lr1:	mov	lzSuffix[bx],bl
	inc	bl
	jnz	lr1
	mov	[lzBits],9
	mov	[lzLimit],511
	pop	di
	pop	cx
	ret
ENDPROC	lzReset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; partialClear
;
; Remove every string that isn't the prefix of another one, by marking all the
; prefixes first.  The previous string can be one of them; then the next new
; string's prefix isn't valid until that code is used again.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, BP
;
; Called by:
;	uncrush
;
DEFPROC	partialClear
	mov	bx,257 * 2
	mov	[lzFree],256
pc1:	mov	bp,lzPrefix[bx]
	test	bp,bp			; is the code in use?
	js	pc2			; no
	and	bp,LZ_CODES - 1		; (this one may be marked already)
	add	bp,bp
	or	byte ptr lzPrefix[bp+1],LZ_USED
pc2:	inc	bx
	inc	bx
	cmp	bx,LZ_CODES * 2
	jb	pc1
	mov	bx,257 * 2
pc3:	mov	ax,lzPrefix[bx]
	test	ah,LZ_USED
	jnz	pc4
	mov	ax,LZ_FREE
pc4:	and	ah,NOT LZ_USED
	mov	lzPrefix[bx],ax
	inc	bx
	inc	bx
	cmp	bx,LZ_CODES * 2
	jb	pc3
	ret
ENDPROC	partialClear

	even
lzPut		dw	0		; putBytes or rleBytes
lzHash		dw	0		; oldHash or newHash
lzOld		dw	0		; previous code (LZ_ROOT if none)
lzFree		dw	0		; last code used (crunch: codes left)
lzNew		dw	0		; code just added (0 if none)
lzMax		dw	0		; number of codes
lzLimit		dw	0		; largest code of lzBits bits
lzMaxBits	db	0		; most bits in a code
lzShrink	db	0		; nonzero for ZIP (follows lzMaxBits)
lzBits		db	0		; bits in the next code
lzCount		db	0		; number of codes so far (modulo 256)
lzChar		db	0		; previous string's first character
codeHalf	db	0		; see getCode12
codeByte	db	0

CODE	ends

	end
