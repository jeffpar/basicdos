;
; BASIC-DOS Graphics GET and PUT
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for GET and PUT (see gengfx.asm), which copy rectangles
; of CGA video memory to and from integer or double arrays (see arr.inc); the
; rest of the graphics runtime functions are in gfx.asm.
;
	include	cmd.inc
	include	arr.inc

CODE    SEGMENT

	EXTNEAR	<strIllegal,gfxInit,getPoint,pixAddr,rowAddr,freeVarStr>
	EXTNEAR	<chkWin,winGet,winPut>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

PUT_XOR		equ	0		; PUT actions (see genPut)
PUT_PSET	equ	1
PUT_PRESET	equ	2
PUT_OR		equ	3
PUT_AND		equ	4

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfxGet
;
; Used by "GET (x1,y1)-(x2,y2),array", which stores the rectangle's pixels in
; an array, in MSBASIC's format: the width in bits, the height, and then the
; pixels, packed MSB first into rows of bytes.  Every element of an integer
; array holds 16 bits (sign-extended), so that the array contains the same
; values that it would in MSBASIC, while a double array holds the format's
; raw bytes, as MSBASIC's single-precision arrays do (see getArray).
;
; Each row is copied a byte at a time, shifting the screen bytes left to align
; the rectangle's left edge, and masking the unused bits of the last byte.
;
; Inputs:
;	2 pairs of coordinates, and the array variable, on the stack
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genGetGfx
;
DEFPROC	gfxGet,FAR
	ARGVAR	gtX1,dword
	ARGVAR	gtY1,dword
	ARGVAR	gtX2,dword
	ARGVAR	gtY2,dword
	ARGVAR	gtArray,dword
	LOCVAR	gtShift,byte		; bit offset of the left edge
	LOCVAR	gtMask,byte		; mask for the last byte of each row
	LOCVAR	gtOdd,byte		; toggled for every byte stored
	LOCVAR	gtRaw,byte		; non-zero for a double array
	LOCVAR	gtBytes,word		; bytes per row
	LOCVAR	gtRows,word		; rows remaining
	LOCVAR	gtByte0,word		; offset of the left edge within a row
	ENTER
	lea	si,[gtX1]
	call	getRect			; CX,DX = top left, SI,DI = bottom rt
	push	ds
	mov	ax,si
	sub	ax,cx
	inc	ax			; AX = width (in pixels)
	mov	si,di
	sub	si,dx
	inc	si			; SI = height
	mov	[gtRows],si
	push	cx
	lds	di,[gtArray]
	call	getImage		; DS:DI -> 1st byte of pixels
	mov	[gtRaw],ah
	pop	ax			; AX = left
	call	chkWin			; is the screen a window?
	jz	gtw1			; yes
	call	bitPos			; CL = shift, AX = byte offset
	mov	[gtShift],cl
	mov	[gtByte0],ax
	mov	ax,si
	call	rowBytes		; AX = bytes per row, CH = last mask
	mov	[gtBytes],ax
	mov	[gtMask],ch
	mov	[gtOdd],0
gt1:	call	rowAddr			; AX = offset of row DX
	add	ax,[gtByte0]
	mov	si,ax			; ES:SI -> 1st screen byte
	mov	cx,[gtBytes]
gt2:	mov	ah,es:[si]
	mov	al,es:[si+1]
	inc	si
	push	cx
	mov	cl,[gtShift]
	shl	ax,cl
	pop	cx
	mov	al,ah			; AL = next byte of the image
	cmp	cx,1			; last byte of the row?
	jne	gt3			; no
	and	al,[gtMask]
gt3:	call	gtPut
	loop	gt2
	inc	dx
	dec	[gtRows]
	jnz	gt1
gt9:	pop	ds
	LEAVE
	RETURN
;
; Get all of the image at once (see gfxwin.asm), and then expand its values,
; starting with the last, for an integer array.
;
gtw1:	push	ax
	push	dx
	mov	ax,si
	call	rowBytes		; AX = bytes per row
	mul	[gtRows]
	inc	ax
	and	al,NOT 1
	mov	[gtBytes],ax		; gtBytes = size of all of its values
	pop	dx			; DX = top
	pop	cx			; CX = left
	shr	si,1
	add	si,cx
	dec	si			; SI = right
	mov	bx,di
	add	bx,ax			; BX -> the end of the values
	cmp	[gtRaw],0		; double array?
	jne	gtw2			; yes
	mov	word ptr [bx-2],0	; (in case the image's size is odd)
gtw2:	push	ax
	push	ds
	push	di
	mov	di,dx
	add	di,[gtRows]
	dec	di			; DI = bottom
	call	winGet
	cmp	[gtRaw],0		; double array?
	jne	gt9			; yes
	mov	cx,[gtBytes]
	mov	di,bx
	add	di,cx
	shr	cx,1
gtw3:	dec	bx
	dec	bx
	sub	di,4
	mov	ax,[bx]
	cwd
	mov	[di],ax
	mov	[di+2],dx
	loop	gtw3
	jmp	gt9
ENDPROC	gfxGet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gtPut (gfxGet internal function, using its frame)
;
; Stores the byte in AL in the next element (low byte first), or for a double
; array, in the next byte.
;
; Inputs:
;	AL = image byte
;	DS:DI -> next element (or byte, for a double array)
;
; Outputs:
;	DI advanced past the element once both of its bytes are stored (or
;	past the byte, for a double array)
;
; Modifies:
;	AX, DI
;
; Called by:
;	gfxGet
;
DEFPROC	gtPut
	cmp	[gtRaw],0		; double array?
	je	gtp0			; no
	mov	[di],al
	inc	di
	ret
gtp0:	not	[gtOdd]
	cmp	[gtOdd],0
	je	gtp1
	mov	ah,0
	mov	[di],ax
	mov	word ptr [di+2],0
	ret
gtp1:	mov	[di+1],al
	cbw
	mov	al,ah
	mov	[di+2],ax		; sign-extend the 16 bits
	add	di,4
	ret
ENDPROC	gtPut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfxPut
;
; Used by "PUT (x,y),array[,action]", which draws an image stored by GET,
; combining it with the screen (see PUT_*).  As in MSBASIC, the entire image
; must be on the screen.
;
; The image is drawn a byte at a time: each screen byte of a row is the
; previous and current image bytes shifted right to align them with the
; screen, which is then combined with the screen (see putOps), masking the
; first and last bytes of the row.  Everything in the inner loop is kept in
; registers:
;
;	AL = next screen byte, BL = previous image byte, BH = toggle for
;	loading image bytes (2 per value), CL = shift, CH = # screen bytes
;	left in the row, DL = mask, DH = # image bytes left in the row,
;	DS:SI -> image, and ES:DI -> screen
;
; Inputs:
;	Coordinates, the array variable, and the action on the stack
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genPutGfx
;
DEFPROC	gfxPut,FAR
	ARGVAR	puX,dword
	ARGVAR	puY,dword
	ARGVAR	puArray,dword
	ARGVAR	puAction,dword
	LOCVAR	puShift,byte		; bit offset of the left edge
	LOCVAR	puFirst,byte		; mask for the 1st screen byte of a row
	LOCVAR	puLast,byte		; mask for the last screen byte
	LOCVAR	puBytes,byte		; image bytes per row
	LOCVAR	puDest,byte		; screen bytes per row
	LOCVAR	puOp,word		; function for the action (see putOps)
	LOCVAR	puRows,word		; rows remaining
	LOCVAR	puRow,word		; offset of the current row
	LOCVAR	puCount,word		; # of 16-bit values in the array
	LOCVAR	puSkip,word		; offset of the next 16-bit value
	ENTER
	call	gfxInit
	lea	si,[puX]
	call	getPoint		; DX:CX = top left
	push	ds
	push	cx
	push	dx
	lds	di,[puArray]
	call	getArray		; DS:DI -> 1st element, AX = # values
	pop	dx
	pop	cx
	mov	[puCount],ax
	mov	ax,4			; (each value is 4 bytes from the next,
	jnc	pu0a			; or 2 in a double array)
	mov	ax,2
pu0a:	mov	[puSkip],ax
	cmp	[puCount],2
	jb	puErr
	mov	si,[di]			; SI = width in bits
	add	di,ax
	mov	ax,[di]			; AX = height
	mov	[puRows],ax
	test	ax,ax
	jz	pu0
	test	si,si
	jz	pu0
;
; Verify that the image is entirely on the screen.
;
	push	dx
	push	cx
	add	dx,ax
	dec	dx			; DX = bottom
	mov	ax,si
	mov	cl,1
	sub	cl,bh
	shr	ax,cl			; AX = width in pixels
	pop	cx
	push	cx			; CX = left
	add	cx,ax
	dec	cx			; CX = right
	call	chkPixel		; is the bottom right on the screen?
	pop	cx
	pop	dx
	jc	puErr
	call	chkPixel		; and the top left?
	jnc	puOK
puErr:	jmp	strIllegal
pu0:	jmp	pu9

puOK:	mov	[puX].LW,cx
	mov	[puY].LW,dx
	mov	ax,cx
	call	bitPos			; CL = shift, AX = byte offset
	mov	[puShift],cl
	push	ax
	call	rowAddr			; AX = offset of the top row
	pop	cx
	add	ax,cx
	mov	[puRow],ax
	mov	ax,si
	call	rowBytes		; AX = image bytes per row
	cmp	ax,81
	jae	puErr
	mov	[puBytes],al
	mul	[puRows]
	inc	ax
	shr	ax,1
	add	ax,2			; AX = # elements required
	cmp	ax,[puCount]
	ja	puErr
	call	chkWin			; is the screen a window?
	jnz	pu0b			; no
;
; Put all of the image at once (see gfxwin.asm).
;
	dec	ax
	dec	ax
	mul	[puSkip]
	push	ax			; size of the values
	push	ds
	add	di,[puSkip]
	push	di
	mov	cx,[puX].LW
	shr	si,1
	add	si,cx
	dec	si			; SI = right
	mov	dx,[puY].LW
	mov	di,dx
	add	di,[puRows]
	dec	di			; DI = bottom
	mov	al,byte ptr [puAction]
	mov	ah,byte ptr [puSkip]
	call	winPut
	jmp	pu9
pu0b:	mov	al,[puShift]
	mov	ah,0
	add	ax,si			; AX = bits spanned on the screen
	call	rowBytes		; AX = screen bytes per row, CH = mask
	mov	[puDest],al
	mov	[puLast],ch
	mov	cl,[puShift]
	mov	al,0FFh
	shr	al,cl
	mov	[puFirst],al
	mov	bl,byte ptr [puAction]
	mov	bh,0
	add	bx,bx
	mov	ax,cs:PUT_OPS[bx]
	mov	[puOp],ax
	mov	si,di
	add	si,[puSkip]		; DS:SI -> 3rd value
	mov	bh,0			; BH = 0 (load the low byte next)
	mov	cl,[puShift]

pu1:	mov	di,[puRow]		; ES:DI -> 1st screen byte of the row
	mov	ch,[puDest]
	mov	dh,[puBytes]
	mov	dl,[puFirst]
	mov	bl,0			; BL = previous image byte
pu2:	mov	al,0
	dec	dh			; any image bytes left?
	js	pu4			; no (use zero)
	xor	bh,0FFh			; yes, so load the next one
	mov	al,[si]
	jnz	pu4
	mov	al,[si+1]
	add	si,[puSkip]
pu4:	mov	ah,bl			; AX = previous:current
	mov	bl,al
	shr	ax,cl			; AL = next screen byte
	cmp	ch,1			; last screen byte of the row?
	jne	pu5			; no
	and	dl,[puLast]
pu5:	call	[puOp]
	inc	di
	mov	dl,0FFh
	dec	ch
	jnz	pu2
	mov	ax,[puRow]		; advance to the next row
	add	ax,2000h
	cmp	ax,4000h		; was it an odd row?
	jb	pu6			; no
	sub	ax,4000h-80		; yes
pu6:	mov	[puRow],ax
	dec	[puRows]
	jnz	pu1
pu9:	pop	ds
	LEAVE
	RETURN
ENDPROC	gfxPut

PUT_OPS		dw	opXor, opPset, opPreset, opOr, opAnd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; opXor
;
; One of the PUT_OPS functions, which combine the masked bits of the screen
; byte with the image byte; opXor is PUT's XOR action.
;
; Inputs:
;	AL = image byte
;	DL = mask
;	ES:DI -> screen byte
;
; Outputs:
;	The masked bits of the screen byte are combined with the image byte
;
; Modifies:
;	AX, DL
;
; Called by:
;	PUT_OPS
;
DEFPROC	opXor
	and	al,dl
	xor	es:[di],al
	ret
ENDPROC	opXor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; opPreset
;
; The PUT_OPS function for PUT's PRESET action, which stores the inverted
; image byte in the masked bits of the screen byte (by inverting AL and
; falling into opPset).
;
; Inputs:
;	AL = image byte
;	DL = mask
;	ES:DI -> screen byte
;
; Outputs:
;	The masked bits of the screen byte are replaced by the inverted image
;	byte
;
; Modifies:
;	AX
;
; Called by:
;	PUT_OPS
;
DEFPROC	opPreset
	not	al			; fall into opPset
ENDPROC	opPreset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; opPset
;
; The PUT_OPS function for PUT's PSET action, which stores the image byte in
; the masked bits of the screen byte.
;
; Inputs:
;	AL = image byte
;	DL = mask
;	ES:DI -> screen byte
;
; Outputs:
;	The masked bits of the screen byte are replaced by the image byte
;
; Modifies:
;	AX
;
; Called by:
;	opPreset (falls into it), PUT_OPS
;
DEFPROC	opPset
	mov	ah,es:[di]
	xor	al,ah
	and	al,dl
	xor	es:[di],al
	ret
ENDPROC	opPset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; opOr
;
; The PUT_OPS function for PUT's OR action, which ORs the masked bits of the
; image byte into the screen byte.
;
; Inputs:
;	AL = image byte
;	DL = mask
;	ES:DI -> screen byte
;
; Outputs:
;	The masked bits of the screen byte are ORed with the image byte
;
; Modifies:
;	AL
;
; Called by:
;	PUT_OPS
;
DEFPROC	opOr
	and	al,dl
	or	es:[di],al
	ret
ENDPROC	opOr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; opAnd
;
; The PUT_OPS function for PUT's AND action, which ANDs the image byte into
; the masked bits of the screen byte.
;
; Inputs:
;	AL = image byte
;	DL = mask
;	ES:DI -> screen byte
;
; Outputs:
;	The masked bits of the screen byte are ANDed with the image byte
;
; Modifies:
;	AL, DL
;
; Called by:
;	PUT_OPS
;
DEFPROC	opAnd
	not	dl
	or	al,dl
	and	es:[di],al
	ret
ENDPROC	opAnd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getArray
;
; Returns the elements of a dimensioned numeric array, for GET and PUT.
;
; Inputs:
;	DS:DI -> array variable
;
; Outputs:
;	DS:DI -> 1st element
;	AX = # of 16-bit values that the array can hold: 1 per element of an
;	integer array, or 4 per element of a double array, which holds them as
;	raw bytes (carry set), as MSBASIC's single-precision arrays do
;	(an "Illegal function call" error occurs if the array isn't a numeric
;	array that has been dimensioned)
;
; Modifies:
;	AX, DI, DS
;
; Called by:
;	getImage (also via ga9), gfxPut
;
DEFPROC	getArray
	mov	ax,[di]._SEG		; AX = array block, if any
	test	ax,ax
	jz	ga9
	mov	ds,ax
	mov	di,ds:[ABLK_DATA]
	mov	ax,ds:[BLK_FREE]
	sub	ax,di
	shr	ax,1			; AX = # of 16-bit values
	cmp	byte ptr ds:[ABLK_TYPE],VAR_DOUBLE
	stc
	je	ga8			; a double array (carry set)
	cmp	byte ptr ds:[ABLK_TYPE],VAR_LONG
	jne	ga9
	shr	ax,1			; AX = # of elements
	clc
ga8:	ret
ga9:	jmp	strIllegal
ENDPROC	getArray

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rawArray
;
; As in MSBASIC, GET's array can also be a string array, whose contents the
; image replaces.  Its strings are freed, and it becomes an array of raw
; bytes (ie, the same as a double array; see getArray), so that nothing
; treats the image as strings later (see freeArray).
;
; Inputs:
;	DS:DI -> array variable
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	getImage
;
DEFPROC	rawArray
	mov	ax,[di]._SEG		; AX = array block, if any
	test	ax,ax
	jz	ra9			; none (see getArray)
	push	si
	push	di
	push	ds
	push	es
	mov	ds,ax
	cmp	byte ptr ds:[ABLK_TYPE],VAR_STR
	jne	ra8
	mov	byte ptr ds:[ABLK_TYPE],VAR_DOUBLE
	mov	si,ds:[ABLK_DATA]
ra1:	cmp	si,ds:[BLK_FREE]	; end of the elements?
	jae	ra8			; yes
	les	di,[si]			; ES:DI = element
	call	freeVarStr		; free the element's string
	add	si,4
	jmp	ra1
ra8:	pop	es
	pop	ds
	pop	di
	pop	si
ra9:	ret
ENDPROC	rawArray

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getImage
;
; Verifies that an array is large enough for an image, and stores the image's
; width and height (see gfxGet).
;
; Inputs:
;	AX = width (in pixels), SI = height
;	DS:DI -> array variable
;	BH = mode (see gfxInit)
;
; Outputs:
;	DS:DI -> where the image's pixels go, and SI = width in bits (an
;	"Illegal function call" error occurs if the array is too small)
;	AH = 0 for an integer array, or -1 for a double array
;
; Modifies:
;	AX, CX, SI, DI, DS
;
; Called by:
;	gfxGet
;
DEFPROC	getImage
	push	dx
	mov	cl,1
	sub	cl,bh
	shl	ax,cl			; AX = width in bits
	push	ax
	add	ax,7
	shr	ax,1
	shr	ax,1
	shr	ax,1			; AX = bytes per row
	mul	si			; AX = total bytes
	inc	ax
	shr	ax,1
	add	ax,2			; AX = total values required
	push	ax
	call	rawArray		; (a string array becomes raw bytes)
	call	getArray		; AX = # values available
	sbb	dx,dx			; DX = -1 for a double array
	pop	cx
	cmp	ax,cx
	jb	ga9
	pop	ax			; AX = width in bits
	mov	[di],ax			; 1st value = width in bits
	test	dx,dx			; double array?
	jz	gim1			; no
	mov	[di+2],si		; 2nd value = height
	add	di,4
	jmp	short gim2
gim1:	sub	cx,cx
	mov	[di+2],cx
	mov	[di+4],si		; 2nd value = height
	mov	[di+6],cx
	add	di,8
gim2:	xchg	si,ax			; SI = width in bits
	mov	ah,dl			; AH = 0 or -1
	pop	dx
	ret
ENDPROC	getImage

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getRect
;
; Returns the corners of the rectangle at SS:SI (in order, with the top left
; first), after checking that the rectangle is on the screen.
;
; Inputs:
;	SS:SI -> x1 (an ARGVAR, followed by y1, x2, and y2)
;
; Outputs:
;	CX,DX = top left, SI,DI = bottom right (an "Illegal function call"
;	error occurs if any part of the rectangle is off the screen)
;	BH = mode, ES -> video memory (see gfxInit)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	gfxGet
;
DEFPROC	getRect
	call	gfxInit
	push	si
	sub	si,8
	call	getPoint
	pop	si
	push	cx
	push	dx
	call	getPoint
	mov	si,cx
	mov	di,dx
	pop	dx
	pop	cx
	cmp	cx,si
	jle	gr1
	xchg	cx,si
gr1:	cmp	dx,di
	jle	gr2
	xchg	dx,di
gr2:	call	chkPixel
	jc	gr9
	push	cx
	push	dx
	mov	cx,si
	mov	dx,di
	call	chkPixel
	pop	dx
	pop	cx
	jc	gr9
	ret
gr9:	jmp	strIllegal
ENDPROC	getRect

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkPixel
;
; Checks whether a pixel is on the screen (see pixAddr).
;
; Inputs:
;	CX = x, DX = y
;	BH = mode (see gfxInit)
;
; Outputs:
;	Carry set if the pixel is off the screen
;
; Modifies:
;	None
;
; Called by:
;	getRect, gfxPut
;
DEFPROC	chkPixel
	push	ax
	push	cx
	push	di
	call	pixAddr
	pop	di
	pop	cx
	pop	ax
	ret
ENDPROC	chkPixel

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bitPos
;
; Returns the position of x's pixel within a row, as a byte offset and a bit
; offset.
;
; Inputs:
;	AX = x
;	BH = mode (see gfxInit)
;
; Outputs:
;	AX = offset of x's byte within a row
;	CL = bit offset of x within the byte (from the high bit)
;
; Modifies:
;	AX, CL
;
; Called by:
;	gfxGet, gfxPut
;
DEFPROC	bitPos
	test	bh,bh			; 2 bits per pixel?
	jnz	bp1			; no
	shl	ax,1			; yes
bp1:	mov	cl,al
	and	cl,7
	shr	ax,1
	shr	ax,1
	shr	ax,1
	ret
ENDPROC	bitPos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rowBytes
;
; Returns the number of bytes that a row of bits occupies, and a mask for its
; last byte.
;
; Inputs:
;	AX = # of bits
;
; Outputs:
;	AX = # of bytes
;	CH = mask for the bits in the last byte
;
; Modifies:
;	AX, CX
;
; Called by:
;	gfxGet, gfxPut
;
DEFPROC	rowBytes
	mov	cl,al
	and	cl,7			; CL = # bits in the last byte
	mov	ch,0FFh
	jz	rb1			; (0 means all 8)
	neg	cl
	add	cl,8
	shl	ch,cl
rb1:	add	ax,7
	shr	ax,1
	shr	ax,1
	shr	ax,1
	ret
ENDPROC	rowBytes

CODE	ENDS

	end
