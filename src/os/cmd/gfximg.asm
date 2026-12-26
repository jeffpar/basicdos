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
; of the screen to and from integer or double arrays (see arr.inc), in the
; format of CGA video memory (the console does that; see gfxwin.asm); the
; rest of the graphics runtime functions are in gfx.asm.
;
	include	cmd.inc
	include	arr.inc

CODE    SEGMENT

	EXTNEAR	<strIllegal,gfxInit,getPoint,inClip,freeVarStr>
	EXTNEAR	<winGet,winPut>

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
	LOCVAR	gtRaw,byte		; non-zero for a double array
	LOCVAR	gtBytes,word		; bytes per row
	LOCVAR	gtRows,word		; rows remaining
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
	pop	cx			; CX = left
;
; Get all of the image at once (see gfxwin.asm), and then expand its values,
; starting with the last, for an integer array.
;
	push	cx
	push	dx
	mov	ax,si
	call	rowBytes		; AX = bytes per row
	mul	[gtRows]
	inc	ax
	and	al,NOT 1
	mov	[gtBytes],ax		; gtBytes = size of all of its values
	pop	dx			; DX = top
	pop	cx			; CX = left
	test	bh,bh			; 2 bits per pixel?
	jnz	gt1			; no
	shr	si,1			; SI = width in pixels
gt1:	add	si,cx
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
gt9:	pop	ds
	LEAVE
	RETURN
ENDPROC	gfxGet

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
	LOCVAR	puRows,word		; rows remaining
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
	call	inClip		; is the bottom right on the screen?
	pop	cx
	pop	dx
	jc	puErr
	call	inClip		; and the top left?
	jnc	puOK
puErr:	jmp	strIllegal
pu0:	jmp	pu9

puOK:	mov	[puX].LW,cx
	mov	[puY].LW,dx
	mov	ax,si
	call	rowBytes		; AX = image bytes per row
	cmp	ax,81
	jae	puErr
	mul	[puRows]
	inc	ax
	shr	ax,1
	add	ax,2			; AX = # elements required
	cmp	ax,[puCount]
	ja	puErr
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
	test	bh,bh			; 2 bits per pixel?
	jnz	pu1			; no
	shr	si,1			; SI = width in pixels
pu1:	add	si,cx
	dec	si			; SI = right
	mov	dx,[puY].LW
	mov	di,dx
	add	di,[puRows]
	dec	di			; DI = bottom
	mov	al,byte ptr [puAction]
	mov	ah,byte ptr [puSkip]
	call	winPut
pu9:	pop	ds
	LEAVE
	RETURN
ENDPROC	gfxPut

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
gr2:	call	inClip
	jc	gr9
	push	cx
	push	dx
	mov	cx,si
	mov	dx,di
	call	inClip
	pop	dx
	pop	cx
	jc	gr9
	ret
gr9:	jmp	strIllegal
ENDPROC	getRect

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
