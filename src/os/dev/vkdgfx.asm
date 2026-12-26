;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Graphics
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; What programs draw with when their console has video memory of its own, in
; one of the CGA's graphics modes: the same things that GFX.DLL draws for a
; console in one of the session manager's windows (see WGFX), so that a
; program just calls whichever entry IOCTL_GETMODE returns for its console
; (see gfx_getmode), and needs to know nothing about the pixels.
;
; A program calls gfx_far directly, with a far call to offset 0 of a segment
; that ddvkd_init maps for this code alone: in protected mode, it's conforming
; code, which runs at the caller's ring with the caller's access to the video
; memory (so a program whose console doesn't have the screen waits there, as
; it would if it wrote the pixels itself).  So nothing here can use the
; driver's data, or an address that isn't relative to gfx_far, and it's all
; after con_opt (see vkdvid.asm), since a machine with only 64K has no room
; for the programs that draw.
;
	include	macros.inc
	include	sm.inc

DEV	group	CODE

CODE	segment para public 'CODE'

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
;
; gfx_far's locals are below its copy of the caller's WGFX (at SS:BP): those
; that images use, and those that a clipped line uses (see gfx_line).
;
GL_ROWS		equ	word ptr [bp-2]		; rows left
GL_ROW		equ	word ptr [bp-4]		; offset of the next row (PUT),
						; or of a row's 1st byte (GET)
GL_BYTES	equ	word ptr [bp-6]		; image bytes per row
GL_OP		equ	word ptr [bp-8]		; PUT's function (see PUT_OPS)
GL_SKIP		equ	word ptr [bp-10]	; WG_SKIP
GL_SHIFT	equ	byte ptr [bp-11]	; bit offset of the left edge
GL_LAST		equ	byte ptr [bp-12]	; mask for a row's last byte
GL_FIRST	equ	byte ptr [bp-13]	; and for its 1st screen byte
GL_DEST		equ	byte ptr [bp-14]	; screen bytes per row
GL_LEN		equ	14

LN_DX		equ	word ptr [bp-2]		; abs(x2 - x1)
LN_DY		equ	word ptr [bp-4]		; -abs(y2 - y1)
LN_SX		equ	word ptr [bp-6]		; x step
LN_SY		equ	word ptr [bp-8]		; y step
LN_ERR		equ	word ptr [bp-10]	; error

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_far
;
; Draws (or gets) pixels in a CGA graphics mode's video memory, as a WGFX
; describes them, with two differences from what GFX.DLL does with one: the
; caller sets WG_WIN, to 1 if the mode has 1 bit per pixel (640x200) or 0 if
; it has 2 (320x200), plus 80h for a WGF_FILL whose WG_COLOR is a byte of
; pixels to repeat instead (eg, PAINT's tiles); and nothing checks WG_LEN,
; since the caller's the only one who could be hurt.
;
; A far call to offset WGFX_ROW is another function: it returns the offset
; of row DX in the video memory (in AX), for a program that reads rows of
; pixels where they are (eg, PAINT).
;
; Inputs:
;	DS:SI -> WGFX
;	ES -> video memory
;
; Outputs:
;	Carry clear
;
; Modifies:
;	None
;
; Called by:
;	Programs (see gfx_getmode)
;
DEFPROC	gfx_far,far
	jmp	short gfr0
	ASSERT	<offset $ - offset gfx_far>,EQ,<WGFX_ROW>
	call	gfx_rowaddr		; AX = offset of row DX
	ret
gfr0:	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	push	ds
	sub	sp,size WGFX + GL_LEN
	mov	bp,sp
	add	bp,GL_LEN
	push	es
	push	ss
	pop	es
	mov	di,bp
	mov	cx,size WGFX / 2
	cld
	rep	movsw			; SS:BP -> our WGFX
	pop	es
	mov	bl,[bp].WG_COLOR
	mov	bh,[bp].WG_WIN
	mov	cx,[bp].WG_X1
	mov	dx,[bp].WG_Y1
	mov	si,[bp].WG_X2
	mov	di,[bp].WG_Y2
	mov	al,[bp].WG_FUNC
	cmp	al,WGF_POINTS
	je	gfr4
	ja	gfr6
	test	al,al			; a line?
	jnz	gfr2			; no
	ASSERT	<WGF_LINE>,EQ,<0>
	call	gfx_line
	jmp	short gfr9
gfr2:	cmp	dx,di
	jle	gfr3
	xchg	dx,di			; DX = top, DI = bottom
gfr3:	call	gfx_row			; fill each row
	inc	dx
	cmp	dx,di
	jle	gfr3
	jmp	short gfr9
gfr4:	lds	si,[bp].WG_DATA		; DS:SI -> the x and y of each point
	mov	di,[bp].WG_LEN
	shr	di,1
	shr	di,1			; DI = # of points
	jz	gfr9
gfr5:	lodsw
	xchg	cx,ax
	lodsw
	xchg	dx,ax
	call	gfx_pixel
	dec	di
	jnz	gfr5
	jmp	short gfr9
gfr6:	cmp	al,WGF_GET
	jne	gfr7
	call	gfx_get
	jmp	short gfr9
gfr7:	call	gfx_put
gfr9:	lea	sp,[bp+size WGFX]
	pop	ds
	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	clc
	ret
ENDPROC	gfx_far

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_line
;
; Draws a line from DX:CX to DI:SI; horizontal lines (eg, the rows of a filled
; box) are drawn by gfx_row instead.
;
; If both points are in the clip rectangle (the screen, or the viewport that
; VIEW defines), we use the same algorithm as MSBASIC (see DOGRPH in
; msbasic/GENGRP.ASM), so that the same pixels are drawn, but we update the
; video address and pixel mask as we go (see dlFast); otherwise, we use
; Bresenham's algorithm with gfx_pixel, which clips each pixel.
;
; Inputs:
;	CX = x1, DX = y1, SI = x2, DI = y2
;	BL = color, BH = WG_WIN (see gfx_far)
;	SS:BP -> WGFX
;	ES -> video memory
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	gfx_far
;
DEFPROC	gfx_line
	cmp	dx,di			; horizontal?
	jne	dl0			; no
	jmp	gfx_row			; yes
dl0:	call	gfx_clip		; are both points in the clip rect?
	jc	dl0c			; no
	xchg	cx,si
	xchg	dx,di
	call	gfx_clip
	xchg	cx,si
	xchg	dx,di
	jc	dl0c			; no
	jmp	short dlFast		; yes
dl0c:	push	cx
	push	dx
	mov	ax,si
	sub	ax,cx
	mov	LN_SX,1
	jge	dl1
	neg	ax
	neg	LN_SX
dl1:	mov	LN_DX,ax		; dx = abs(x2 - x1)
	mov	ax,di
	sub	ax,dx
	mov	LN_SY,1
	jge	dl2
	neg	ax
	neg	LN_SY
dl2:	neg	ax
	mov	LN_DY,ax		; dy = -abs(y2 - y1)
	add	ax,LN_DX
	mov	LN_ERR,ax		; err = dx + dy
dl3:	call	gfx_pixel
	cmp	cx,si
	jne	dl4
	cmp	dx,di
	je	dl9
dl4:	mov	ax,LN_ERR
	add	ax,ax			; AX = e2
	cmp	ax,LN_DY		; e2 >= dy?
	jl	dl5			; no
	push	ax
	mov	ax,LN_DY
	add	LN_ERR,ax		; err += dy
	pop	ax
	add	cx,LN_SX		; x += sx
dl5:	cmp	ax,LN_DX		; e2 <= dx?
	jg	dl3			; no
	mov	ax,LN_DX
	add	LN_ERR,ax		; err += dx
	add	dx,LN_SY		; y += sy
	jmp	dl3
dl9:	pop	dx
	pop	cx
	ret
;
; Like MSBASIC, we draw from the point with the smaller y, along the major
; axis (the axis with the larger delta, or y if they're equal), adding the
; minor delta to a sum (which starts at half the major delta) at every point,
; and advancing along the minor axis whenever the sum reaches the major delta.
; We keep the sum biased by -major in BX, so that only its sign is checked.
;
; AH is the inverted mask of the current pixel and AL is the color bits at that
; position, so drawing a pixel is just an AND and an OR.  Moving in x rotates
; both by the # of bits per pixel (CL), and the carry from rotating AH updates
; DI when we move to another byte.  Moving down in y toggles between the even
; and odd row banks, and advances DI to the next row of the even bank.
;
dlFast:	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	cmp	di,dx			; is y2 < y1?
	jae	df1			; no
	xchg	cx,si			; yes, so swap the points
	xchg	dx,di
df1:	sub	di,dx
	sub	si,cx
	push	di			; push dy
	push	si			; push x2 - x1
	call	gfx_addr		; DI -> byte, CL = shift, CH = mask
	mov	al,bl
	and	al,ch
	shl	al,cl			; AL = color bits
	mov	ah,ch
	shl	ah,cl
	not	ah			; AH = inverted mask
	mov	cl,2
	sub	cl,bh			; CL = bits per pixel
	pop	si			; SI = x2 - x1
	pop	bp			; BP = dy
	mov	ch,0			; CH = 0 if x increases
	test	si,si
	jns	df2
	neg	si			; SI = dx
	dec	ch			; CH = -1 if x decreases
df2:	cmp	bp,si			; is dy >= dx?
	jae	df5			; yes, so y is the major axis
	xchg	si,bp			; no, so x is: BP = dx, SI = dy
	mov	dx,bp
	mov	bx,bp
	shr	bx,1
	sub	bx,bp			; BX = sum - major
	inc	dx			; DX = # of points
df3:	and	es:[di],ah		; draw the pixel
	or	es:[di],al
	add	bx,si			; time to move in y?
	jl	df4			; no
	sub	bx,bp
	xor	di,2000h		; move down a row
	test	di,2000h
	jnz	df4
	add	di,80
df4:	test	ch,ch			; move in x
	jnz	df4b
	ror	al,cl			; to the right
	ror	ah,cl
	sbb	di,-1
df4a:	dec	dx
	jnz	df3
	jmp	short df9
df4b:	rol	al,cl			; to the left
	rol	ah,cl
	adc	di,-1
	jmp	df4a

df5:	mov	dx,bp			; BP = dy, SI = dx
	mov	bx,bp
	shr	bx,1
	sub	bx,bp			; BX = sum - major
	inc	dx			; DX = # of points
df6:	and	es:[di],ah		; draw the pixel
	or	es:[di],al
	add	bx,si			; time to move in x?
	jl	df7			; no
	sub	bx,bp
	test	ch,ch
	jnz	df6a
	ror	al,cl			; to the right
	ror	ah,cl
	sbb	di,-1
	jmp	short df7
df6a:	rol	al,cl			; to the left
	rol	ah,cl
	adc	di,-1
df7:	xor	di,2000h		; move down a row
	test	di,2000h
	jnz	df8
	add	di,80
df8:	dec	dx
	jnz	df6

df9:	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	gfx_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_clip
;
; Checks whether a point is in the clipping rectangle.
;
; Inputs:
;	CX = x, DX = y
;	SS:BP -> WGFX
;
; Outputs:
;	Carry clear if so, set if not
;
; Modifies:
;	None
;
; Called by:
;	gfx_addr, gfx_line
;
DEFPROC	gfx_clip
	cmp	cx,[bp].WG_VX1
	jl	gcl8
	cmp	cx,[bp].WG_VX2
	jg	gcl8
	cmp	dx,[bp].WG_VY1
	jl	gcl8
	cmp	dx,[bp].WG_VY2
	jg	gcl8
	clc
	ret
gcl8:	stc
	ret
ENDPROC	gfx_clip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_pixel
;
; Sets a pixel to a color, if it's in the clipping rectangle.
;
; Inputs:
;	CX = x, DX = y
;	BL = color, BH = WG_WIN (see gfx_far)
;	SS:BP -> WGFX
;	ES -> video memory
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	gfx_far, gfx_line
;
DEFPROC	gfx_pixel
	push	ax
	push	cx
	push	di
	call	gfx_addr		; DI, CL = shift, CH = mask
	jc	gpx9
	mov	al,bl
	and	al,ch
	shl	al,cl
	shl	ch,cl
	not	ch
	and	ch,es:[di]
	or	al,ch
	mov	es:[di],al
gpx9:	pop	di
	pop	cx
	pop	ax
	ret
ENDPROC	gfx_pixel

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_addr
;
; Returns the address of a pixel, if it's in the clipping rectangle.
;
; Inputs:
;	CX = x, DX = y
;	BH = WG_WIN (see gfx_far)
;	SS:BP -> WGFX
;
; Outputs:
;	Carry clear if so, with:
;	DI = offset of the pixel's byte
;	CL = bit shift of the pixel within the byte
;	CH = pixel mask (before shifting): 3 or 1
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	gfx_line, gfx_pixel
;
DEFPROC	gfx_addr
	call	gfx_clip
	jc	gad9
	call	gfx_rowaddr
	mov	di,ax
	mov	ax,cx
	shr	ax,1
	shr	ax,1
	not	cl
	test	bh,1			; 2 bits per pixel?
	jnz	gad2			; no
	add	di,ax			; DI = offset of the byte
	and	cl,3
	shl	cl,1			; CL = (3 - (x AND 3)) * 2
	mov	ch,3
	ret				; (carry is clear)
gad2:	shr	ax,1
	add	di,ax			; DI = offset of the byte
	and	cl,7			; CL = 7 - (x AND 7)
	mov	ch,1			; (and carry is clear)
gad9:	ret
ENDPROC	gfx_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_rowaddr
;
; CGA video memory has the even rows at B800:0000 and the odd rows at
; B800:2000, each row being 80 bytes.
;
; Inputs:
;	DX = y (0-199)
;
; Outputs:
;	AX = offset of the row
;
; Modifies:
;	AX
;
; Called by:
;	gfx_addr, gfx_get, gfx_put, gfx_row
;
DEFPROC	gfx_rowaddr
	push	dx
	mov	ax,dx
	shr	ax,1
	mov	dx,ax
	shl	ax,1
	shl	ax,1
	add	ax,dx			; AX = (y / 2) * 5
	shl	ax,1
	shl	ax,1
	shl	ax,1
	shl	ax,1			; AX = (y / 2) * 80
	pop	dx
	test	dl,1			; odd row?
	jz	gra9			; no
	add	ah,20h			; yes
gra9:	ret
ENDPROC	gfx_rowaddr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_row
;
; Draws a horizontal line from CX to SI on row DX, clipped, a byte at a time
; (with masks for the partial bytes at either end).
;
; Inputs:
;	CX = x1, SI = x2, DX = y
;	BL = color (or byte of pixels), BH = WG_WIN (see gfx_far)
;	SS:BP -> WGFX
;	ES -> video memory
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	gfx_far, gfx_line
;
DEFPROC	gfx_row
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	cmp	dx,[bp].WG_VY1
	jl	grw8x			; the row is outside the clip rectangle
	cmp	dx,[bp].WG_VY2
	jg	grw8x
	cmp	cx,si
	jle	grw1
	xchg	cx,si			; CX = left, SI = right
grw1:	mov	ax,[bp].WG_VX1
	cmp	si,ax
	jl	grw8x			; the line is entirely outside it
	cmp	cx,ax
	jge	grw2
	xchg	cx,ax			; (CX = leftmost x)
grw2:	mov	ax,[bp].WG_VX2		; AX = rightmost x
	cmp	cx,ax
	jle	grw3
grw8x:	jmp	short grw8
grw3:	cmp	si,ax
	jle	grw4
	mov	si,ax
grw4:	call	gfx_rowaddr
	mov	di,ax			; DI = offset of the row
	mov	al,bl			; AL = color (or pixels)
	test	bh,1			; 2 bits per pixel?
	jnz	grw5			; no
	shl	cx,1
	shl	si,1
	inc	si			; CX, SI = bit positions
	mov	ah,55h			; (to repeat the color 4 times)
	jmp	short grw5a
grw5:	mov	ah,0FFh			; (or 8 times)
grw5a:	test	bh,bh			; is AL a byte of pixels?
	js	grw6			; yes
	mul	ah			; no, so repeat the color
grw6:	mov	bl,al			; BL = the row's bytes
	mov	ax,cx
	shr	ax,1
	shr	ax,1
	shr	ax,1			; AX = first byte
	mov	dx,si
	shr	dx,1
	shr	dx,1
	shr	dx,1			; DX = last byte
	sub	dx,ax			; DX = # bytes after the first
	add	di,ax			; ES:DI -> first byte
	and	cl,7
	mov	ah,0FFh
	shr	ah,cl			; AH = mask for the first byte
	mov	cx,si
	and	cl,7
	neg	cl
	add	cl,7
	mov	ch,0FFh
	shl	ch,cl			; CH = mask for the last byte
	test	dx,dx			; just one byte?
	jnz	grw7			; no
	and	ah,ch
	call	gfx_mask
	jmp	short grw8
grw7:	call	gfx_mask		; the first byte
	inc	di
	mov	ah,ch			; AH = mask for the last byte
	mov	cx,dx
	dec	cx			; CX = # whole bytes
	mov	al,bl
	cld
	rep	stosb
	call	gfx_mask		; the last byte
grw8:	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	gfx_row

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_mask
;
; Replaces the masked bits of a byte of video memory.
;
; Inputs:
;	AH = mask, BL = new bits
;	ES:DI -> byte
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	gfx_row
;
DEFPROC	gfx_mask
	mov	al,es:[di]
	xor	al,bl
	and	al,ah
	xor	es:[di],al
	ret
ENDPROC	gfx_mask

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_size
;
; For gfx_get and gfx_put: finds an image's rows, the bit and byte where
; each row starts, and how many bytes each row has.
;
; Inputs:
;	CX, DX = top left, SI, DI = bottom right
;	BH = WG_WIN (see gfx_far)
;
; Outputs:
;	GL_ROWS, GL_SHIFT, GL_BYTES, and GL_LAST (the mask for the bits of a
;	row's last image byte)
;	AX = offset of the 1st byte within a row, SI = width in bits
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	gfx_get, gfx_put
;
DEFPROC	gfx_size
	sub	di,dx
	inc	di
	mov	GL_ROWS,di
	sub	si,cx
	inc	si			; SI = width in pixels
	xchg	ax,cx			; AX = left
	test	bh,1			; 2 bits per pixel?
	jnz	gsz1			; no
	shl	si,1			; SI = width in bits
	shl	ax,1			; and AX = the left edge's bit
gsz1:	mov	cl,al
	and	cl,7
	mov	GL_SHIFT,cl
	mov	cl,3
	shr	ax,cl			; AX = offset of its byte
	push	ax
	mov	ax,si
	call	gfx_bytes		; AX = bytes per row, CH = last mask
	mov	GL_BYTES,ax
	mov	GL_LAST,ch
	pop	ax
	ret
ENDPROC	gfx_size

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_bytes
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
;	gfx_put, gfx_size
;
DEFPROC	gfx_bytes
	mov	cl,al
	and	cl,7			; CL = # bits in the last byte
	mov	ch,0FFh
	jz	gby1			; (0 means all 8)
	neg	cl
	add	cl,8
	shl	ch,cl
gby1:	add	ax,7
	shr	ax,1
	shr	ax,1
	shr	ax,1
	ret
ENDPROC	gfx_bytes

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_get
;
; Gets an image: the rectangle's pixels, in MSBASIC's format, which is also
; video memory's (rows of bytes, with the leftmost pixel in each one's high
; bits).  Each row is copied a byte at a time, shifting the screen bytes left
; to align the rectangle's left edge, and masking the unused bits of the last
; byte.
;
; Inputs:
;	CX, DX = top left, SI, DI = bottom right (all on the screen)
;	BH = WG_WIN (see gfx_far)
;	SS:BP -> WGFX
;	ES -> video memory
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS
;
; Called by:
;	gfx_far
;
DEFPROC	gfx_get
	call	gfx_size
	mov	GL_ROW,ax
	lds	di,[bp].WG_DATA		; DS:DI -> where the bytes go
	cmp	GL_SHIFT,0		; does it start with a whole byte?
	jne	gge1			; no
;
; Rows that do (eg, the whole rows that PAINT gets) are just copied.
;
	push	ds
	push	es
	pop	ds
	pop	es			; DS -> video memory, ES:DI -> image
gge0:	call	gfx_rowaddr		; AX = offset of row DX
	add	ax,GL_ROW
	xchg	si,ax
	mov	cx,GL_BYTES
	rep	movsb
	mov	al,GL_LAST
	and	es:[di-1],al
	inc	dx
	dec	GL_ROWS
	jnz	gge0
	push	ds
	pop	es
	ret
gge1:	call	gfx_rowaddr		; AX = offset of row DX
	add	ax,GL_ROW
	xchg	si,ax			; ES:SI -> 1st screen byte
	mov	bx,GL_BYTES
	mov	cl,GL_SHIFT
gge2:	mov	ah,es:[si]
	mov	al,es:[si+1]
	inc	si
	shl	ax,cl			; AH = next byte of the image
	dec	bx			; the last byte of the row?
	jnz	gge3			; no
	and	ah,GL_LAST
gge3:	mov	[di],ah
	inc	di
	test	bx,bx
	jnz	gge2
	inc	dx
	dec	GL_ROWS
	jnz	gge1
	ret
ENDPROC	gfx_get

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_put
;
; Puts an image, combining it with the screen (see PUT_OPS).
;
; The image is drawn a byte at a time: each screen byte of a row is the
; previous and current image bytes shifted right to align them with the
; screen, which is then combined with the screen, masking the first and last
; bytes of the row.  Everything in the inner loop is kept in registers:
;
;	AL = next screen byte, BL = previous image byte, BH = toggle for
;	loading image bytes (2 per value), CL = shift, CH = # screen bytes
;	left in the row, DL = mask, DH = # image bytes left in the row,
;	DS:SI -> image, and ES:DI -> screen
;
; Inputs:
;	AL = WG_FUNC
;	CX, DX = top left, SI, DI = bottom right (all on the screen)
;	BH = WG_WIN (see gfx_far)
;	SS:BP -> WGFX
;	ES -> video memory
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS
;
; Called by:
;	gfx_far
;
DEFPROC	gfx_put
	sub	al,WGF_PUT
	cbw
	add	ax,ax
	xchg	di,ax
	mov	di,cs:[di+(offset PUT_OPS-offset gfx_far)]
	xchg	di,ax
	mov	GL_OP,ax
	call	gfx_size		; AX = byte offset, SI = width in bits
	xchg	di,ax
	call	gfx_rowaddr		; AX = offset of the top row
	add	ax,di
	mov	GL_ROW,ax
	mov	al,GL_SHIFT
	mov	ah,0
	add	ax,si			; AX = bits spanned on the screen
	call	gfx_bytes		; AX = screen bytes per row, CH = mask
	mov	GL_DEST,al
	mov	GL_LAST,ch
	mov	cl,GL_SHIFT
	mov	al,0FFh
	shr	al,cl
	mov	GL_FIRST,al
	mov	al,[bp].WG_SKIP
	mov	ah,0
	mov	GL_SKIP,ax
	lds	si,[bp].WG_DATA		; DS:SI -> 1st value
	mov	bh,0			; BH = 0 (load the low byte next)
gpu1:	mov	di,GL_ROW		; ES:DI -> 1st screen byte of the row
	mov	ch,GL_DEST
	mov	dx,GL_BYTES
	mov	dh,dl
	mov	dl,GL_FIRST
	mov	bl,0			; BL = previous image byte
gpu2:	mov	al,0
	dec	dh			; any image bytes left?
	js	gpu4			; no (use zero)
	xor	bh,0FFh			; yes, so load the next one
	mov	al,[si]
	jnz	gpu4
	mov	al,[si+1]
	add	si,GL_SKIP
gpu4:	mov	ah,bl			; AX = previous:current
	mov	bl,al
	shr	ax,cl			; AL = next screen byte
	cmp	ch,1			; last screen byte of the row?
	jne	gpu5			; no
	and	dl,GL_LAST
gpu5:	call	GL_OP
	inc	di
	mov	dl,0FFh
	dec	ch
	jnz	gpu2
	mov	ax,GL_ROW		; advance to the next row
	add	ax,2000h
	cmp	ax,4000h		; was it an odd row?
	jb	gpu6			; no
	sub	ax,4000h-80		; yes
gpu6:	mov	GL_ROW,ax
	dec	GL_ROWS
	jnz	gpu1
	ret
ENDPROC	gfx_put

;
; PUT's actions, in WGF_PUT's order (ie, XOR, PSET, PRESET, OR, and AND), as
; offsets from gfx_far, which is where our segment starts.
;
	even
PUT_OPS	dw	gop_xor-gfx_far,gop_pset-gfx_far,gop_preset-gfx_far
	dw	gop_or-gfx_far,gop_and-gfx_far

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gop_xor
;
; The PUT_OPS functions combine the masked bits of the screen byte with the
; image byte: gop_xor is PUT's XOR action, gop_preset stores the inverted
; image byte, gop_pset stores the image byte, and gop_or and gop_and are OR
; and AND.
;
; Inputs:
;	AL = image byte
;	DL = mask
;	ES:DI -> screen byte
;
; Outputs:
;	None
;
; Modifies:
;	AX, DL
;
; Called by:
;	gfx_put
;
DEFPROC	gop_xor
	and	al,dl
	xor	es:[di],al
	ret
	DEFLBL	gop_preset,near
	not	al
	DEFLBL	gop_pset,near
	mov	ah,es:[di]
	xor	al,ah
	and	al,dl
	xor	es:[di],al
	ret
	DEFLBL	gop_or,near
	and	al,dl
	or	es:[di],al
	ret
	DEFLBL	gop_and,near
	not	dl
	or	al,dl
	and	es:[di],al
	ret
ENDPROC	gop_xor

	DEFLBL	gfx_farend,near

CODE	ENDS

	end
