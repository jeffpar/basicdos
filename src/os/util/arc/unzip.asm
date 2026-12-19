;
; BASIC-DOS Archive Utility ZIP Decoders
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The decoders for ZIP's "reduce", "implode", and "deflate" methods ("shrink"
; is in unarc.asm, with the other LZW decoders).  See arcio.asm for the
; registers that they use.
;
	DOSFUNC equ 1
	include	macros.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<copyMatch,decBad,dropBits,flush,getBits,initBits,putByte>
	EXTNEAR	<rawCopy,setWin>
	EXTBYTE	<work,outTop,entMethod,entFlags,bugFix>
	EXTWORD	<outEnd>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

;
; unreduce's tables: for each byte, up to 32 bytes that often follow it (its
; "followers"), how many there are, and how many bits select one of them.
;
followers	equ	byte ptr work
folCount	equ	byte ptr work + 2000h
folBits		equ	byte ptr work + 2100h

tree1_		equ	byte ptr work + TREE1
tree2_		equ	byte ptr work + TREE2
tree3_		equ	byte ptr work + TREE3
lens_		equ	byte ptr work + LENS

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unreduce
;
; ZIP's methods 2 through 5 ("reduce" with a factor of 1 through 4): matches,
; each with a byte that marks it, and then the followers of each byte.  After
; the mark is a byte V (if it's zero, then the mark is just a byte) with the
; high bits of the distance (as many as the factor) and the length (minus 3,
; and if all of its bits are set, there's another byte to add to it), and then
; a byte with the rest of the distance (minus 1).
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
RED_MARK	equ	90h

DEFPROC	unreduce
	mov	ax,WIN_REDUCE
	call	setWin
	call	zeroWin
	call	initBits
	mov	bx,255			; (the last byte's followers are first)
ur1:	mov	cl,6
	call	getBits
	cmp	al,32
	ja	ur9
	mov	folCount[bx],al
	mov	cl,0
	mov	ah,al			; AH = number of followers
	dec	al
ur2:	inc	cx
	shr	al,1
	jnz	ur2
	mov	folBits[bx],cl
	push	bx
	mov	cl,5
	shl	bx,cl
	test	ah,ah
	jmp	short ur4
ur3:	push	ax
	mov	cl,8
	call	getBits
	mov	followers[bx],al
	inc	bx
	pop	ax
	dec	ah
ur4:	jnz	ur3
	pop	bx
	dec	bx
	jns	ur1
	mov	[lastByte],0
ur5:	call	nextReduce
	cmp	al,RED_MARK
	je	ur6
	call	putByte
	jmp	ur5
ur9:	jmp	decBad
ur6:	call	nextReduce
	test	al,al
	jnz	ur7
	mov	al,RED_MARK
	call	putByte
	jmp	ur5
ur7:	mov	cl,[entMethod]
	sub	cl,METH_ZIP + 1		; CL = factor
	mov	bl,0FFh
	shr	bl,cl			; BL = mask for the length bits
	mov	ah,0
	push	ax
	and	al,bl
	cmp	al,bl			; are they all set?
	xchg	bp,ax			; BP = length
	jne	ur8			; no
	call	nextReduce
	add	bp,ax
ur8:	inc	bp
	inc	bp
	inc	bp
	mov	cl,[entMethod]
	sub	cl,METH_ZIP + 1
	pop	bx			; BL = V
	mov	bh,0
	shl	bx,cl			; BH = high bits of the distance
	call	nextReduce
	mov	ah,bh
	inc	ax
	call	match
	jmp	ur5
ENDPROC	unreduce

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextReduce
;
; Get the next byte of reduced data: if the last one has no followers, it's the
; next 8 bits; otherwise, after a bit that's set, it's the next 8, and after
; one that's clear, the next ones select a follower.
;
; Inputs:
;	lastByte = last byte
;	DX = bits, CH = number of bits in DX
;	SI -> next input byte
;
; Outputs:
;	AX = lastByte = next byte
;	CH, DX, and SI updated
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	unreduce
;
DEFPROC	nextReduce
	push	bx
	mov	bl,[lastByte]
	mov	bh,0
	cmp	folCount[bx],bh
	je	nr1
	mov	cl,1
	call	getBits
	dec	ax
	jz	nr1
	mov	cl,folBits[bx]
	call	getBits
	mov	cl,5
	shl	bx,cl
	or	bx,ax
	mov	al,followers[bx]
	jmp	short nr2
nr1:	mov	cl,8
	call	getBits
nr2:	mov	[lastByte],al
	pop	bx
	ret
ENDPROC	nextReduce

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; zeroWin
;
; A match can start before the beginning of the file, as if there were zeros
; there, so clear as much of the window's end as a distance can reach (8K).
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
;	explode, unreduce
;
DEFPROC	zeroWin
	push	di
	mov	di,offset outTop - 2000h
	mov	cx,1000h
	sub	ax,ax
	rep	stosw
	pop	di
	ret
ENDPROC	zeroWin

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; match
;
; Copy a match (see copyMatch).
;
; Inputs:
;	AX = distance
;	BP = length
;	DI -> next output byte
;
; Outputs:
;	DI updated
;
; Modifies:
;	AX, BX, DI
;
; Called by:
;	explode, inflate, unreduce
;
DEFPROC	match
	push	cx
	mov	cx,bp
	call	copyMatch
	pop	cx
	ret
ENDPROC	match

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; explode
;
; ZIP's method 6 ("implode"): after the code lengths of its Huffman trees, each
; item is a bit, and then if it's set, a byte (which has a tree if ENTF_BIT2 is
; set); otherwise, it's a match: the low 6 bits of the distance (or 7, for an
; 8K window, if ENTF_BIT1 is set), and codes for the rest of the distance, and
; for the length (and if that's 63, there's another byte to add to it).
;
; The shortest match is 2 bytes, or 3 if there's a tree for bytes, except that
; in the files that some versions of PKZIP 1.0 created, it depends on the size
; of the window instead.  Those files don't say so, so if bugFix is set (since
; it didn't work the first time), that's what we use.
;
; Inputs:
;	SI -> input, DI -> output
;	entFlags, bugFix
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
DEFPROC	explode
	call	zeroWin
	call	initBits
	mov	[bitXor],0FFh
	mov	al,[entFlags]
	mov	ah,al
	test	al,ENTF_BIT2
	jz	ex1
	push	ax
	mov	ax,256
	mov	bx,offset tree1_
	call	readLens
	pop	ax
ex1:	cmp	[bugFix],0
	jne	ex2
	shr	ah,1			; AH = ENTF_BIT2, as ENTF_BIT1
ex2:	and	ah,ENTF_BIT1
	shr	ah,1
	inc	ah
	inc	ah
	mov	[minLen],ah
	mov	ax,64
	mov	bx,offset tree2_	; tree 2 is for lengths
	call	readLens
	mov	ax,64
	mov	bx,offset tree3_	; and tree 3 is for distances
	call	readLens
ex3:	mov	cl,1
	call	getBits
	dec	ax			; is it a byte?
	jnz	ex5			; no
	test	[entFlags],ENTF_BIT2
	jnz	ex4
	mov	cl,8
	call	getBits
	jmp	short ex4a
ex4:	mov	bx,offset tree1_
	call	huffDecode
ex4a:	call	putByte
	jmp	ex3
ex5:	mov	cl,[entFlags]
	and	cl,ENTF_BIT1
	shr	cl,1
	add	cl,6			; CL = number of low bits (6 or 7)
	push	cx
	call	getBits
	mov	bx,offset tree3_
	push	ax
	call	huffDecode
	pop	bx
	mov	bp,cx
	pop	cx
	shl	ax,cl
	mov	cx,bp
	or	ax,bx
	inc	ax
	push	ax			; save the distance
	mov	bx,offset tree2_
	call	huffDecode
	mov	bp,ax
	cmp	al,63
	jne	ex6
	mov	cl,8
	call	getBits
	add	bp,ax
ex6:	mov	al,[minLen]
	mov	ah,0
	add	bp,ax
	pop	ax
	call	match
	jmp	ex3
ENDPROC	explode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readLens
;
; Read the code lengths of one of implode's trees, and build it: after a byte
; with the number of bytes (minus 1), each one has a length (minus 1) in its
; low 4 bits, and how many symbols have it (minus 1) in its high 4 bits.
;
; Inputs:
;	AX = number of symbols
;	BX -> tree
;	DX = bits, CH = number of bits in DX
;	SI -> next input byte
;
; Outputs:
;	CH, DX, and SI updated
;
; Modifies:
;	AX, BX, CX, DX, SI, BP
;
; Called by:
;	explode
;
DEFPROC	readLens
	push	di
	mov	di,offset lens_
	push	ax
	push	bx
	mov	bp,ax			; BP = symbols left
	mov	cl,8
	call	getBits
	xchg	bx,ax
	inc	bx			; BX = bytes left
rl1:	mov	cl,8
	call	getBits
	push	cx
	mov	cl,4
	mov	ah,0
	ror	ax,cl			; AH = length - 1 (in its high 4 bits)
	mov	cl,al
	mov	ch,0
	inc	cx			; CX = number of symbols
	sub	bp,cx
	jb	rl9			; there aren't that many
	mov	al,ah
	mov	ah,cl
	mov	cl,4
	shr	al,cl
	inc	ax			; AL = length
	mov	cl,ah
	rep	stosb
	pop	cx
	dec	bx
	jnz	rl1
	test	bp,bp			; does every symbol have a length?
	jnz	rl9			; no
	pop	bx
	pop	ax
	pop	di
	mov	bp,offset lens_
	jmp	huffBuild
rl9:	jmp	decBad
ENDPROC	readLens

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; huffBuild
;
; Build a Huffman tree from the lengths of its codes.  Codes of the same length
; are consecutive, in the order of their symbols, and follow the shorter ones.
; The first bit of a code is its high bit, so to look one up by its first 8
; bits of input, where the first bit is the low bit, they have to be reversed.
;
; Inputs:
;	AX = number of symbols
;	BX -> tree (see H_LEN)
;	BP -> length of each symbol's code (0-16; 0 if it has no code)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, BP
;
; Called by:
;	fixedTrees, inflate, readLens
;
DEFPROC	huffBuild
	push	cx
	push	dx
	push	si
	push	di
	push	ax
	mov	di,bx
	mov	cx,H_SYMS SHR 1
	sub	ax,ax
	rep	stosw			; clear everything but H_SYMS
	pop	cx
	push	cx
	mov	si,bp
hb1:	lodsb				; count the codes of each length
	mov	di,ax
	add	di,di
	inc	word ptr [bx+di+H_COUNT]
	loop	hb1
	mov	word ptr [bx+H_COUNT],cx; (there aren't any with no length)
;
; Make a table on the stack of where the symbols of each length start, and
; check that there are enough codes for them all.
;
	mov	cl,16
	lea	si,[bx+H_COUNT]
	lea	dx,[bx+H_SYMS]
	mov	di,offset symPtrs
	mov	ax,1			; AX = number of codes left
hb2:	push	ax
	lodsw
	xchg	ax,dx
	stosw				; store where they start
	add	dx,dx
	add	dx,ax			; DX -> the next ones
	pop	ax
	add	ax,ax
	jc	hb3			; (there are more than enough)
	sub	ax,[si]
	jc	hb9			; there aren't enough
hb3:	loop	hb2
	xchg	ax,dx
	stosw
	mov	si,bp
	pop	cx
	sub	dx,dx			; DX = symbol
hb4:	lodsb
	cbw
	test	al,al
	jz	hb5
	mov	di,ax
	add	di,di
	mov	bp,symPtrs[di]
	mov	[bp],dx
	add	symPtrs[di],2
hb5:	inc	dx
	loop	hb4
;
; Fill in the table for codes of up to 8 bits.  DH is the code, at the high end
; of a byte, so when it's reversed, every value with any higher bits added to
; it starts with the same code.
;
	lea	si,[bx+H_SYMS]		; SI -> symbols in order
	lea	di,[bx+H_COUNT+2]	; DI -> number of 1-bit codes
	mov	dx,0001h		; DL = length
hb6:	mov	cx,[di]
	inc	di
	inc	di
	jcxz	hb8a
hb7:	push	cx
	push	di
	mov	al,dh
	mov	cx,8
hb7a:	shl	al,1
	rcr	ah,1
	loop	hb7a
	mov	cl,ah
	mov	di,cx			; DI = reversed code
	mov	cl,dl
	mov	bp,1
	shl	bp,cl			; BP = distance between values
	lodsw				; AX = symbol
hb8:	mov	[bx+di+H_LEN],dl
	push	di
	add	di,di
	mov	[bx+di+H_SYM],ax
	pop	di
	add	di,bp
	cmp	di,256
	jb	hb8
	mov	al,80h
	dec	cx
	shr	al,cl
	add	dh,al			; DH = next code
	pop	di
	pop	cx
	loop	hb7
hb8a:	inc	dx
	cmp	dl,8
	jbe	hb6
	pop	di
	pop	si
	pop	dx
	pop	cx
	ret
hb9:	jmp	decBad
ENDPROC	huffBuild

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; huffDecode
;
; Get the symbol for the next Huffman code.  (Implode's are the same as
; deflate's, except that every bit is inverted; see bitXor.)
;
; Inputs:
;	BX -> tree
;	DX = bits, CH = number of bits in DX
;	SI -> next input byte
;
; Outputs:
;	AX = symbol
;	CH, DX, and SI updated
;
; Modifies:
;	AX, BX, CX, DX, SI, BP
;
; Called by:
;	explode, inflate
;
DEFPROC	huffDecode
	mov	al,dl
	xor	al,[bitXor]
	mov	ah,0
	mov	bp,bx
	add	bp,ax
	mov	cl,[bp+H_LEN]
	add	bp,ax
	mov	ax,[bp+H_SYM]
	test	cl,cl			; does the code have more than 8 bits?
	jz	hd1			; yes
	jmp	dropBits		; no
;
; Get one bit at a time, until the code is in the range of the codes of that
; length.  BP is the code minus the first one that isn't shorter, and BX -> the
; symbol of that one.
;
hd1:	push	di
	lea	di,[bx+H_COUNT+2]
	add	bx,H_SYMS
	sub	bp,bp
	mov	[codeBits],16
hd2:	mov	cl,1
	call	getBits
	xor	al,[bitXor]
	shr	al,1
	rcl	bp,1
	mov	ax,[di]
	inc	di
	inc	di
	cmp	bp,ax
	jb	hd3
	sub	bp,ax
	add	ax,ax
	add	bx,ax
	dec	[codeBits]
	jnz	hd2
	jmp	decBad			; there's no such code
hd3:	add	bp,bp
	add	bp,bx
	mov	ax,[bp]
	pop	di
	ret
ENDPROC	huffDecode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; inflate
;
; ZIP's method 8 ("deflate"): blocks that are either stored, or have Huffman
; codes, where the first tree has bytes, the end of the block (256), and the
; lengths of matches, and the second has distances.  The trees are either
; fixed, or are at the start of the block, where the code lengths have a tree,
; too.
;
; Inputs:
;	SI -> input, DI -> output
;
; Outputs:
;	None (if it returns, then the data ended too soon)
;
; Modifies:
;	Any
;
; Called by:
;	decode
;
DEFPROC	inflate
	mov	[bitXor],0
	call	initBits
in1:	mov	cl,1
	call	getBits
	mov	[lastBlock],al
	mov	cl,2
	call	getBits
	cmp	al,1
	jb	in2
	je	in3
	cmp	al,2
	je	in4
	jmp	decBad
;
; A stored block starts on a byte boundary, with its length (and the inversion
; of it).  There will be one byte left in DL, so put it back.
;
in2:	mov	cl,ch
	and	cl,7
	call	dropBits
	mov	cl,16
	call	getBits
	push	ax
	mov	cl,16
	call	getBits
	not	ax
	pop	cx
	cmp	ax,cx
	jne	in2a
	dec	si			; (there's room before the buffer)
	mov	[si],dl
	call	rawCopy
	call	initBits
	jmp	in9
in2a:	jmp	decBad

in3:	call	fixedTrees
	jmp	in7
;
; Read the number of codes in each tree, minus 257, 1, and 4, and then the last
; one (the code lengths' own lengths, in the order of CODE_ORDER).
;
in4:	mov	cl,5
	call	getBits
	inc	ah
	inc	ax
	push	ax
	mov	cl,5
	call	getBits
	inc	ax
	push	ax
	push	di
	push	cx
	mov	di,offset lens_
	mov	cx,19
	sub	ax,ax
	rep	stosb
	pop	cx
	mov	cl,4
	call	getBits
	add	al,4
	mov	di,ax
	sub	bx,bx
in5:	mov	cl,3
	call	getBits
	mov	bp,bx
	mov	bl,CODE_ORDER[bx]
	mov	lens_[bx],al
	mov	bx,bp
	inc	bx
	dec	di
	jnz	in5
	mov	ax,19
	mov	bx,offset tree2_
	mov	bp,offset lens_
	call	huffBuild
	mov	di,offset lens_
	pop	bx
	pop	bp
	pop	ax
	push	ax
	push	bp
	push	bx
	add	ax,bp
	add	ax,di			; AX -> end of the lengths
in5a:	push	ax
	mov	bx,offset tree2_
	call	huffDecode
	cmp	al,16			; is it just a length?
	jb	in6			; yes
	mov	cl,2			; 16: the last one, 3-6 times
	mov	bx,(3 SHL 8)
	je	in5b
	inc	cx			; 17: zero, 3-10 times
	cmp	al,17
	je	in5c
	mov	cl,7			; 18: zero, 11-138 times
	mov	bh,11
	jmp	short in5c
in5b:	mov	bl,[di-1]		; (if there is no last one, it's
in5c:	call	getBits			; the end of tree 3)
	add	al,bh
	push	cx
	xchg	cx,ax
	mov	al,bl
	mov	bx,di
	add	bx,cx
	mov	bp,offset lens_ + LENS_MAX
	cmp	bx,bp
	ja	in5d
	rep	stosb
	pop	cx
	jmp	short in6a
in5d:	jmp	decBad
in6:	stosb
in6a:	pop	ax
	cmp	di,ax
	jb	in5a
	ja	in5d
	pop	di
	pop	ax			; AX = number of distances
	pop	bp			; BP = number of bytes and lengths
	push	bp
	lea	bp,lens_[bp]
	mov	bx,offset tree2_
	call	huffBuild
	pop	ax
	mov	bp,offset lens_
	mov	bx,offset tree1_
	call	huffBuild
;
; Here's the main loop.
;
in7:	mov	bx,offset tree1_
	call	huffDecode
	test	ah,ah			; a byte?
	jnz	in8			; no
	stosb				; (this is putByte, for speed)
	cmp	di,[outEnd]
	jne	in7
	call	flush
	jmp	in7
in8:	mov	ah,0
	sub	al,1
	jc	in9			; it's the end of the block
	mov	bp,258
	cmp	al,28
	je	in8a
	mov	bl,2
	call	getVal
	mov	bp,ax
	add	bp,3			; BP = length
in8a:	push	bp
	mov	bx,offset tree2_
	call	huffDecode
	cmp	al,30			; (the last two aren't valid, either)
	jae	in8b
	mov	bl,1
	call	getVal
	inc	ax			; AX = distance
	pop	bp
	call	match
	jmp	in7
in8b:	jmp	decBad
in9:	cmp	[lastBlock],0
	jne	in10
	jmp	in1
in10:	ret
ENDPROC	inflate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getVal
;
; Get the value of a length or distance code.  Values double every 4 codes (for
; lengths) or 2 (for distances), starting with the second 4 (or 2), and each
; time, there's another bit after the code.
;
; Inputs:
;	AX = code (from 0)
;	BL = 2 for lengths, 1 for distances
;	DX = bits, CH = number of bits in DX
;	SI -> next input byte
;
; Outputs:
;	AX = value (from 0)
;	CH, DX, and SI updated
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	inflate
;
DEFPROC	getVal
	mov	cl,bl
	mov	bl,al
	shr	al,cl
	sub	al,1			; AL = number of bits
	jc	gv1			; none, and no doubling yet, either
	mov	ah,al
	shl	al,cl
	sub	bl,al			; BL = the code without doubling
	mov	cl,ah
	mov	bh,0
	shl	bx,cl
	call	getBits
	add	ax,bx
	ret
gv1:	mov	al,bl
	ret
ENDPROC	getVal

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fixedTrees
;
; Build the trees for a block with fixed codes.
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
;	inflate
;
DEFPROC	fixedTrees
	push	cx
	push	di
	mov	di,offset lens_
	mov	al,8
	mov	cx,144
	rep	stosb
	inc	ax
	mov	cl,112
	rep	stosb
	mov	al,7
	mov	cl,24
	rep	stosb
	inc	ax
	mov	cl,8
	rep	stosb
	mov	al,5
	mov	cl,32
	rep	stosb
	pop	di
	pop	cx
	mov	ax,32
	mov	bp,offset lens_ + 288
	mov	bx,offset tree2_
	call	huffBuild
	mov	ax,288
	mov	bp,offset lens_
	mov	bx,offset tree1_
	jmp	huffBuild
ENDPROC	fixedTrees

CODE_ORDER	db	16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15

lastByte	db	0		; see nextReduce
minLen		db	0		; explode's shortest match
bitXor		db	0		; 0FFh if Huffman codes are inverted
codeBits	db	0		; see huffDecode
lastBlock	db	0		; nonzero in inflate's last block
	even
symPtrs		dw	17 dup (0)	; see huffBuild

CODE	ends

	end
