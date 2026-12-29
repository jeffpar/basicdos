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
; one of the CGA's graphics modes (or an EGA's or VGA's, in real mode; see
; gfx_getmode): the same things that GFX.DLL draws for a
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
GL_PLANE	equ	byte ptr [bp-15]	; plane of the current row
GL_Y		equ	word ptr [bp-18]	; y of the current row (PUT)
GL_LEN		equ	18

LN_DX		equ	word ptr [bp-2]		; abs(x2 - x1)
LN_DY		equ	word ptr [bp-4]		; -abs(y2 - y1)
LN_SX		equ	word ptr [bp-6]		; x step
LN_SY		equ	word ptr [bp-8]		; y step
LN_ERR		equ	word ptr [bp-10]	; error

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_far
;
; Draws (or gets) pixels in a graphics mode's video memory, as a WGFX
; describes them, with one difference from what GFX.DLL does with one: the
; caller sets WG_WIN to the mode's format (see WGW_BIT), plus WGW_PAT for a
; WGF_FILL whose WG_COLOR is a byte of pixels to repeat instead (eg, PAINT's
; tiles).
;
; In a mode with planes, every pixel of a line, rectangle, or point is written
; with the set/reset register, which has the color, and the bit mask register,
; and the registers that we use have the BIOS's values again afterward.
;
; A far call to offset WGFX_ROW is another function: it returns the offset
; of row DX in the video memory (in AX), for a program that reads rows of
; pixels where they are (eg, PAINT), with BH = the mode's format.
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
	mov	ah,0Fh			; use set/reset (in every plane)
	cmp	al,WGF_GET
	jb	gfr1
	mov	ah,0			; except for images
gfr1:	call	gfx_regs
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
gfr7:	cmp	al,WGF_SCAN
	jne	gfr8
	call	gfx_scan
	jmp	short gfr9
gfr8:	call	gfx_put
gfr9:	mov	bh,[bp].WG_WIN
	mov	ah,0
	call	gfx_regs
	lea	sp,[bp+size WGFX]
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
; gfx_regs
;
; In a mode with planes, sets the registers that select them: every plane is
; written, with or without the color in the set/reset register.
;
; Inputs:
;	AH = 0Fh to use set/reset, 0 if not
;	BL = color, BH = WG_WIN (see gfx_far)
;
; Outputs:
;	None
;
; Modifies:
;	AH
;
; Called by:
;	gfx_far
;
DEFPROC	gfx_regs
	test	bh,WGW_PLANES
	jz	grg9
	push	ax
	push	dx
	mov	dx,VGA_GCIDX
	mov	al,GC_ENABLE
	out	dx,ax
	mov	ah,bl
	mov	al,GC_SETRES
	out	dx,ax
	mov	dl,VGA_SEQIDX AND 0FFh
	mov	ax,0F00h OR SEQ_MAP
	out	dx,ax
	pop	dx
	pop	ax
grg9:	ret
ENDPROC	gfx_regs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_plane
;
; Selects a plane for an image's row, to read and write.
;
; Inputs:
;	GL_PLANE = plane
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	gfx_next, gfx_size
;
DEFPROC	gfx_plane
	push	ax
	push	cx
	push	dx
	mov	cl,GL_PLANE
	mov	ax,0100h OR SEQ_MAP
	shl	ah,cl
	mov	dx,VGA_SEQIDX
	out	dx,ax
	mov	dl,VGA_GCIDX AND 0FFh
	mov	al,GC_READMAP
	mov	ah,cl
	out	dx,ax
	pop	dx
	pop	cx
	pop	ax
	ret
ENDPROC	gfx_plane

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_next
;
; Moves to an image's next row, which in a mode with planes is the same row
; in the next plane, until all 4 are done (and plane 0 is selected again).
;
; Inputs:
;	DX = y
;	SS:BP -> WGFX
;
; Outputs:
;	DX = y of the next row
;	ZF set if there are no more (see GL_ROWS)
;
; Modifies:
;	DX
;
; Called by:
;	gfx_get, gfx_put
;
DEFPROC	gfx_next
	test	[bp].WG_WIN,WGW_PLANES
	jz	gnx1
	inc	GL_PLANE
	and	GL_PLANE,3
	call	gfx_plane
	cmp	GL_PLANE,0
	jne	gnx2
gnx1:	inc	dx
gnx2:	dec	GL_ROWS
	ret
ENDPROC	gfx_next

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
; video address and pixel mask as we go (see dlFast, or dlEga for an EGA or
; VGA's modes); otherwise, we use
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
	test	bh,WGW_EGA		; one of the EGA or VGA's modes?
	jz	df0			; no
	jmp	dlEga
df0:	mov	al,bl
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
;
; In the EGA and VGA's modes, the same points are drawn with AH as the bit
; mask, which rotates as x moves; in mode 13h, it's always 0FFh, so the carry
; from rotating it moves DI for every pixel.  BH is non-zero if y is the major
; axis (LN_DX), SI is the minor delta, and LN_SY is the bytes per row.
;
dlEga:	mov	ah,ch
	shl	ah,cl			; AH = bit mask
	mov	cx,80
	test	bh,WGW_HALF OR WGW_BYTE
	jz	de1
	mov	cl,40
	test	bh,WGW_HALF
	jnz	de1
	mov	cx,320
de1:	mov	LN_SY,cx
	pop	si			; SI = x2 - x1
	pop	cx			; CX = dy
	mov	LN_SX,si
	test	si,si
	jns	de2
	neg	si			; SI = dx
de2:	mov	bh,1
	cmp	cx,si			; is dy >= dx?
	jae	de3			; yes, so y is the major axis
	xchg	cx,si			; no, so x is
	dec	bh
de3:	mov	LN_DX,cx
	mov	dx,cx
	shr	dx,1
	sub	dx,cx
	mov	LN_ERR,dx		; LN_ERR = sum - major
	inc	cx			; CX = # of points
	mov	dx,VGA_GCIDX
de4:	mov	al,GC_MASK
	out	dx,ax
	mov	al,es:[di]		; (load the latches)
	mov	es:[di],bl		; draw the pixel
	add	LN_ERR,si		; time to move along the minor axis?
	jl	de5			; no
	push	dx
	mov	dx,LN_DX
	sub	LN_ERR,dx
	pop	dx
	add	di,LN_SY		; yes, so move in y and x
	jmp	short de6
de5:	test	bh,bh
	jz	de6
	add	di,LN_SY		; move only in y
	jmp	short de8
de6:	test	LN_SX,8000h
	jnz	de7
	ror	ah,1			; to the right
	adc	di,0
	jmp	short de8
de7:	rol	ah,1			; to the left
	sbb	di,0
de8:	loop	de4
	mov	ax,0FF00h OR GC_MASK
	out	dx,ax
	jmp	df9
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
	test	bh,WGW_EGA
	jz	gpx1
	mov	ah,ch
	shl	ah,cl
	call	gfx_mask
	jmp	short gpx9
gpx1:	mov	al,bl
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
;	CH = pixel mask (before shifting): 3 or 1 (or 0FFh, in mode 13h)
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
	test	bh,WGW_BYTE		; a byte per pixel?
	jz	gad1			; no
	add	di,cx
	mov	cx,0FF00h
	clc
	ret
gad1:	mov	ax,cx
	shr	ax,1
	shr	ax,1
	not	cl
	test	bh,WGW_BIT		; 2 bits per pixel?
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
; B800:2000, each row being 80 bytes.  In the EGA and VGA's modes, the rows
; are in order, with 80, 40, or 320 bytes each.
;
; Inputs:
;	DX = y
;	BH = WG_WIN (see gfx_far)
;
; Outputs:
;	AX = offset of the row
;
; Modifies:
;	AX
;
; Called by:
;	gfx_addr, gfx_far, gfx_get, gfx_put, gfx_row, gfx_scan
;
DEFPROC	gfx_rowaddr
	push	dx
	mov	ax,dx
	test	bh,WGW_EGA
	jnz	gra1
	shr	ax,1			; (half of the CGA's are in each bank)
gra1:	mov	dx,ax
	shl	ax,1
	shl	ax,1
	add	ax,dx			; AX = y * 5
	shl	ax,1
	shl	ax,1
	shl	ax,1
	shl	ax,1			; AX = y * 80
	pop	dx
	test	bh,WGW_EGA
	jnz	gra2
	test	dl,1			; odd row?
	jz	gra9			; no
	add	ah,20h			; yes
	ret
gra2:	test	bh,WGW_HALF OR WGW_BYTE
	jz	gra9
	shr	ax,1			; AX = y * 40
	test	bh,WGW_HALF
	jnz	gra9
	shl	ax,1
	shl	ax,1
	shl	ax,1			; AX = y * 320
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
	test	bh,WGW_BYTE		; a byte per pixel?
	jz	grw4a			; no
	add	di,cx
	sub	si,cx
	mov	cx,si
	inc	cx
	cld
	rep	stosb
	jmp	short grw8
grw4a:	test	bh,WGW_BIT		; 2 bits per pixel?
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
; Replaces the masked bits of a byte of video memory (in an EGA or VGA's
; modes, with the color in the set/reset register, or the byte with BL).
;
; Inputs:
;	AH = mask, BL = new bits (or color, in mode 13h)
;	BH = WG_WIN (see gfx_far)
;	ES:DI -> byte
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	gfx_pixel, gfx_row
;
DEFPROC	gfx_mask
	test	bh,WGW_EGA
	jz	gma1
	push	dx
	mov	dx,VGA_GCIDX
	mov	al,GC_MASK
	out	dx,ax
	mov	al,es:[di]		; (load the latches)
	mov	es:[di],bl
	mov	ax,0FF00h OR GC_MASK
	out	dx,ax
	pop	dx
	ret
gma1:	mov	al,es:[di]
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
; each row starts, and how many bytes each row has, and checks that WG_LEN has
; room for all of them.
;
; Inputs:
;	CX, DX = top left, SI, DI = bottom right
;	BH = WG_WIN (see gfx_far)
;
; Outputs:
;	GL_ROWS, GL_SHIFT, GL_BYTES, and GL_LAST (the mask for the bits of a
;	row's last image byte), GL_SKIP, and GL_PLANE (which is selected)
;	AX = offset of the 1st byte within a row, SI = width in bits
;	Carry set if the data's too small (or there's no image)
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
	mov	GL_PLANE,0
	test	bh,WGW_PLANES
	jz	gsz0
	shl	GL_ROWS,1		; (4 rows of bits for each row)
	shl	GL_ROWS,1
	call	gfx_plane
gsz0:	test	bh,WGW_BIT		; 1 bit per pixel?
	jnz	gsz1			; yes
	shl	si,1			; SI = width in bits
	shl	ax,1			; and AX = the left edge's bit
	test	bh,WGW_BYTE		; or a byte?
	jz	gsz1			; no
	mov	cl,2
	shl	si,cl
	shl	ax,cl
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
	push	dx
	mul	GL_ROWS			; DX:AX = bytes of pixels
	jc	gsz8
	inc	ax
	shr	ax,1			; AX = # of 16-bit values
	mov	cl,[bp].WG_SKIP
	and	cx,6
	mov	GL_SKIP,cx
	mul	cx			; DX:AX = size of them all
	jc	gsz8
	sub	ax,1			; (carry set if there are none)
	jc	gsz8
	cmp	ax,[bp].WG_LEN
	cmc				; (carry set if AX >= WG_LEN)
gsz8:	pop	dx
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
	jc	gge9			; (there's no room for it)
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
	call	gfx_next
	jnz	gge0
	push	ds
	pop	es
	ret
gge1:	mov	bh,[bp].WG_WIN
	call	gfx_rowaddr		; AX = offset of row DX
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
	call	gfx_next
	jnz	gge1
gge9:	ret
ENDPROC	gfx_get

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_scan
;
; Gets a row of bits, each set if its pixel is a certain color, in the EGA and
; VGA's modes (see WGF_SCAN); the adapter compares the planes itself.
;
; Inputs:
;	DX = y, BL = color, BH = WG_WIN (see gfx_far)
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
DEFPROC	gfx_scan
	call	gfx_rowaddr
	xchg	si,ax
	push	es
	les	di,[bp].WG_DATA		; ES:DI -> where the bits go
	pop	ds			; DS:SI -> the row
	mov	cx,[bp].WG_LEN
	test	bh,WGW_PLANES
	jz	gsn1
	mov	dx,VGA_GCIDX
	mov	al,GC_COMPARE
	mov	ah,bl
	out	dx,ax
	mov	ax,(GC_READ1 SHL 8) OR GC_MODE
	out	dx,ax
	rep	movsb
	mov	ah,0
	out	dx,ax
	jmp	short gsn9
gsn1:	mov	bh,8
gsn2:	lodsb
	sub	al,bl
	cmp	al,1			; carry set if it's the color
	adc	ah,ah
	dec	bh
	jnz	gsn2
	mov	al,ah
	stosb
	loop	gsn1
gsn9:	push	ds
	pop	es
	ret
ENDPROC	gfx_scan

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
	jc	gge9			; (the data's too small)
	mov	GL_ROW,ax
	mov	GL_Y,dx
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
	lds	si,[bp].WG_DATA		; DS:SI -> 1st value
	mov	bh,0			; BH = 0 (load the low byte next)
gpu1:	push	bx
	mov	dx,GL_Y
	mov	bh,[bp].WG_WIN
	call	gfx_rowaddr
	test	bh,WGW_BYTE		; a byte per pixel?
	pop	bx
	xchg	di,ax
	jnz	gpu7			; yes
	add	di,GL_ROW		; ES:DI -> 1st screen byte of the row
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
gpu6:	mov	dx,GL_Y			; advance to the next row
	call	gfx_next
	mov	GL_Y,dx
	jnz	gpu1
	ret
;
; A row of mode 13h can have more bytes than our 8-bit counts, but every one
; is a whole byte of the screen.
;
gpu7:	add	di,GL_ROW
	mov	cx,GL_BYTES
gpu8:	mov	al,[si]
	xor	bh,0FFh
	jnz	gpu9
	mov	al,[si+1]
	add	si,GL_SKIP
gpu9:	mov	dl,0FFh
	call	GL_OP
	inc	di
	loop	gpu8
	jmp	gpu6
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
