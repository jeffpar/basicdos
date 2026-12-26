;
; BASIC-DOS Graphics Runtime Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for LINE, PRESET, PSET, and VIEW (see gengfx.asm; DRAW
; is in gfxdraw.asm, PAINT is in gfxpaint.asm, GET and PUT are in gfximg.asm,
; and POINT, PMAP, and WINDOW are in gfxpt.asm), which draw in video modes 4
; and 5 (320x200, 4 colors) and 6 (640x200, 2 colors); in any other mode, they
; report an "Illegal function call" error.  The console does the drawing (see
; gfxwin.asm), so nothing here knows where a pixel is.
; The MOUSE statement and function are here, too (except for mouseReset,
; which is in libc.asm).
;
; Coordinates are clamped to -8192 through 8191 (so that LINE's arithmetic
; can't overflow), and pixels outside the screen (or the viewport that VIEW
; defines; see GFX_VX1) are simply not drawn.  The points that genPoint has
; converted (see gfxPt in gfxpt.asm) are already clamped, and marked as such
; (see GFX_MARK).
;
; The graphics state is kept in GFX_DATA (see GFX_*), whose zero-initialized
; values are the defaults.
;
	GFXDEFS equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<strIllegal,rtError,mouseReset,mapPoint,setScale>
	EXTNEAR	<releaseStr,getFrame>
	EXTNEAR	<winFill,winLine,winPixel,winRow>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfxLastPt
;
; Used by "LINE -(x,y)": pushes the last point referenced (as two longs,
; marked as converted; see gfxPt).
;
; Inputs:
;	None
;
; Outputs:
;	X and Y on the stack
;
; Modifies:
;	AX, BX, CX, DX, SI, ES
;
; Called by:
;	genLineGfx (generated code)
;
DEFPROC	gfxLastPt,FAR
	pop	cx
	pop	si			; SI:CX = return address
	call	chkCenter		; BX -> heap
	mov	ax,GFX_MARK
	push	ax
	push	ss:[bx].GFX_DATA.GFX_LPX
	push	ax
	push	ss:[bx].GFX_DATA.GFX_LPY
	push	si
	push	cx
	ret
ENDPROC	gfxLastPt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkCenter
;
; Centers the last point referenced if CLS or a new mode asked for that (see
; GF_CENTER), for code that uses the last point before its statement calls
; gfxInit (which is what centers it).
;
; Inputs:
;	None
;
; Outputs:
;	BX -> heap
;
; Modifies:
;	BX, DX, ES
;
; Called by:
;	gfxLastPt, mapPt
;
DEFPROC	chkCenter
	mov	bx,ss:[PSP_HEAP]
	test	ss:[bx].GFX_DATA.GFX_FLAGS,GF_CENTER
	jz	chc9
	push	ax
	call	gfxMode
	pop	ax
	mov	bx,ss:[PSP_HEAP]
chc9:	ret
ENDPROC	chkCenter

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfxLine
;
; Used by "LINE [(x1,y1)]-(x2,y2)[,[color][,B[F]]]", where box is 0 for a
; line, 1 for a box (B), or 2 for a filled box (BF).
;
; Inputs:
;	2 pairs of coordinates, color (-1 for the default), and box, on the
;	stack
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genLineGfx (generated code)
;
DEFPROC	gfxLine,FAR
	ARGVAR	lnX1,dword
	ARGVAR	lnY1,dword
	ARGVAR	lnX2,dword
	ARGVAR	lnY2,dword
	ARGVAR	lnColor,dword
	ARGVAR	lnBox,dword
	ENTER
	call	gfxMode
	mov	ax,[lnColor].LW
	mov	dx,[lnColor].HW
	call	getColor		; BL = color
	lea	si,[lnX1]
	call	getPoint
	push	cx
	push	dx			; save the 1st point
	lea	si,[lnX2]
	call	getPoint
	call	setLastPt		; the 2nd point is the last point
	mov	si,cx
	mov	di,dx			; DI:SI = 2nd point
	pop	dx
	pop	cx			; DX:CX = 1st point
	call	mouseArea		; hide the mouse pointer, if necessary
	mov	al,byte ptr [lnBox]
	test	al,al			; a box?
	jnz	ln1			; yes
	call	drawLine		; no, draw a line
	jmp	short ln9
ln1:	call	drawBox
ln9:	LEAVE
	RETURN
ENDPROC	gfxLine

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; drawBox
;
; Draws a box (or a filled box) with the corners x1,y1 and x2,y2.
;
; Inputs:
;	AL = 1 for a box, 2 for a filled box
;	CX = x1, DX = y1, SI = x2, DI = y2
;	BL = color, BH = mode (see gfxInit)
;	ES -> video memory
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	gfxLine, gfxView
;
DEFPROC	drawBox
	push	cx
	push	dx
	push	si
	push	di
	cmp	al,1
	ja	db3
	push	di			; draw a box
	mov	di,dx
	call	drawLine		; top
	pop	di
	push	cx
	mov	cx,si
	call	drawLine		; right
	pop	cx
	push	dx
	mov	dx,di
	call	drawLine		; bottom
	pop	dx
	mov	si,cx
	call	drawLine		; left
	jmp	short db9
db3:	call	winFill			; draw a filled box
db9:	pop	di
	pop	si
	pop	dx
	pop	cx
	ret
ENDPROC	drawBox

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfxView
;
; Used by "VIEW [SCREEN] (x1,y1)-(x2,y2)[,[fill][,border]]", which clips all
; drawing to the viewport, after filling it (unless fill is -1) and drawing a
; border around it (unless border is -1).  Without SCREEN, coordinates are
; relative to the viewport, too (see GF_VREL).  If WINDOW is in effect, its
; world coordinates are mapped to the new viewport.
;
; Inputs:
;	screen (1 if SCREEN, 0 if not), x1, y1, x2, y2, fill, and border, on
;	the stack
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genView (generated code)
;
DEFPROC	gfxView,FAR
	ARGVAR	vwScreen,dword
	ARGVAR	vwX1,dword
	ARGVAR	vwY1,dword
	ARGVAR	vwX2,dword
	ARGVAR	vwY2,dword
	ARGVAR	vwFill,dword
	ARGVAR	vwBorder,dword
	ENTER
	call	gfxInit
	call	setClip			; (the border is clipped to the screen)
	mov	di,ss:[PSP_HEAP]
	lea	si,[vwX1]
	mov	cx,4
	jmp	short vw1
vw8:	jmp	strIllegal
vw1:	mov	dx,ss:[di].GFX_DATA.GFX_VX2
	test	cl,1			; a y coordinate?
	jz	vw2			; no
	mov	dx,ss:[di].GFX_DATA.GFX_VY2
vw2:	cmp	word ptr ss:[si].HW,0	; is the coordinate on the screen?
	jne	vw8			; no
	cmp	ss:[si].LW,dx
	ja	vw8			; no
	sub	si,4
	loop	vw1
	mov	cx,[vwX1].LW
	mov	dx,[vwY1].LW
	mov	si,[vwX2].LW
	mov	di,[vwY2].LW
	cmp	cx,si
	jle	vw3
	xchg	cx,si			; make sure CX <= SI
vw3:	cmp	dx,di
	jle	vw4
	xchg	dx,di			; and DX <= DI
vw4:	lea	ax,[vwBorder]
	call	vwColor			; is there a border color?
	jz	vw5			; no
	dec	cx
	dec	dx
	inc	si
	inc	di
	mov	al,1
	call	drawBox			; draw the border
	inc	cx
	inc	dx
	dec	si
	dec	di
vw5:	push	bx
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].GFX_DATA.GFX_VX1,cx
	mov	ss:[bx].GFX_DATA.GFX_VY1,dx
	mov	ss:[bx].GFX_DATA.GFX_VX2,si
	mov	ss:[bx].GFX_DATA.GFX_VY2,di
	mov	al,GF_VIEW
	cmp	byte ptr [vwScreen],0	; SCREEN?
	jne	vw6			; yes
	or	al,GF_VREL
vw6:	and	ss:[bx].GFX_DATA.GFX_FLAGS,NOT (GF_VIEW OR GF_VREL)
	or	ss:[bx].GFX_DATA.GFX_FLAGS,al
	pop	bx
	lea	ax,[vwFill]
	call	vwColor			; is there a fill color?
	jz	vw7			; no
	mov	al,2
	call	drawBox			; fill the viewport
vw7:	call	setScale		; map WINDOW to the viewport, if any
	LEAVE
	RETURN
ENDPROC	gfxView

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vwColor
;
; Gets one of gfxView's colors (an internal function of gfxView).
;
; Inputs:
;	SS:AX -> color (-1 if none)
;	BL = default color, BH = mode (see gfxInit)
;
; Outputs:
;	ZF set if the color is -1; otherwise, BL = color (see getColor)
;
; Modifies:
;	AX, BL
;
; Called by:
;	gfxView
;
DEFPROC	vwColor
	push	dx
	push	si
	xchg	si,ax			; SS:SI -> color
	mov	ax,ss:[si].LW
	mov	dx,ss:[si].HW
	pop	si
	push	ax
	and	ax,dx
	inc	ax			; -1?
	pop	ax
	jz	vc9			; yes
	pushf
	call	getColor		; BL = color
	popf				; (ZF is still clear)
vc9:	pop	dx
	ret
ENDPROC	vwColor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfxViewOff
;
; Used by "VIEW", which clips drawing to the screen again.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genView (generated code)
;
DEFPROC	gfxViewOff,FAR
	mov	bx,ss:[PSP_HEAP]
	and	ss:[bx].GFX_DATA.GFX_FLAGS,NOT (GF_VIEW OR GF_VREL)
	call	gfxInit			; (which clips to the screen again)
	call	setScale		; map WINDOW to the screen, if any
	ret
ENDPROC	gfxViewOff

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfxPset
;
; Used by "PSET (x,y)[,color]" and "PRESET (x,y)[,color]" (for which
; genPset pushes a default color of 0 instead of -1).
;
; Inputs:
;	Coordinates and color (-1 for the default) on the stack
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genPset (generated code)
;
DEFPROC	gfxPset,FAR
	ARGVAR	psX,dword
	ARGVAR	psY,dword
	ARGVAR	psColor,dword
	ENTER
	call	gfxMode
	mov	ax,[psColor].LW
	mov	dx,[psColor].HW
	call	getColor
	lea	si,[psX]
	call	getPoint
	call	setLastPt
	mov	si,cx
	mov	di,dx
	call	mouseArea		; hide the mouse pointer, if necessary
	call	winPixel
	LEAVE
	RETURN
ENDPROC	gfxPset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; drawLine
;
; Draws a line from DX:CX to DI:SI; horizontal lines are drawn by winRow
; instead.  The console clips whatever it draws to the clip rectangle.
;
; If both points are in the clip rectangle (the screen, or the viewport that
; VIEW defines), the console draws the same pixels that MSBASIC does (see
; DOGRPH in msbasic/GENGRP.ASM), which means starting from the point with the
; smaller y, so that's the one we give it first.
;
; Inputs:
;	CX = x1, DX = y1, SI = x2, DI = y2
;	BL = color, BH = mode (see gfxInit)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	ciPoint, drawBox, gfxDraw, gfxLine
;
DEFPROC	drawLine
	cmp	dx,di			; horizontal?
	jne	dl0			; no
	jmp	winRow			; yes
dl0:	call	inClip			; is this point in the clip rect?
	jc	dl2			; no
	xchg	cx,si
	xchg	dx,di
	call	inClip			; and the other one?
	jc	dl1			; no
	cmp	dx,di			; yes, but is it above this one?
	jb	dl3			; yes, so it's first
dl1:	xchg	cx,si
	xchg	dx,di
dl2:	jmp	winLine
dl3:	call	winLine
	xchg	cx,si
	xchg	dx,di
	ret
ENDPROC	drawLine

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getColor
;
; Gets a color argument, masked to fit the mode.  Its maskColor entry masks
; the color in BL.
;
; Inputs:
;	DX:AX = color, or -1 for the default
;	BL = default color, BH = mode (see gfxInit)
;
; Outputs:
;	BL = color (masked to fit the mode)
;
; Modifies:
;	AX, BL
;
; Called by:
;	gfxCircle, gfxDraw (via maskColor), gfxLine, gfxPaint, gfxPset, vwColor
;
DEFPROC	getColor
	push	ax
	and	ax,dx
	inc	ax			; -1?
	pop	ax
	jz	gc9			; yes, keep the default
	mov	bl,al			; (only the low bits matter)
	DEFLBL	maskColor,near
	mov	al,3
	test	bh,bh
	jz	gc8
	mov	al,1
gc8:	and	bl,al
gc9:	ret
ENDPROC	getColor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getPoint
;
; Gets the x and y of a point argument.
;
; Inputs:
;	SS:SI -> x, followed by y (as ARGVARs, so y is at SI-4)
;
; Outputs:
;	CX = x, DX = y (clamped to -8192 through 8191, unless converted
;	already; see gfxPt), mapped to the screen if VIEW or WINDOW applies
;	(see mapPoint)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	getRect, gfxCircle, gfxLine, gfxPaint, gfxPset, gfxPut
;
DEFPROC	getPoint
	cmp	word ptr ss:[si].HW,GFX_MARK
	jne	gp1			; it hasn't been converted (see gfxPt)
	mov	cx,ss:[si].LW
	mov	dx,ss:[si-4].LW
	ret
gp1:	push	bx
	mov	bx,ss:[PSP_HEAP]
	test	ss:[bx].GFX_DATA.GFX_FLAGS,GF_VREL OR GF_WINDOW
	pop	bx
	jz	gp2			; no mapping is required
	mov	al,4			; (and it becomes the last point)
	jmp	mapPoint
gp2:	mov	ax,ss:[si-4].LW
	mov	dx,ss:[si-4].HW
	call	clampCoord
	push	ax
	mov	ax,ss:[si].LW
	mov	dx,ss:[si].HW
	call	clampCoord
	xchg	cx,ax
	pop	dx
	ret
ENDPROC	getPoint

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; clampCoord
;
; Clamps a 32-bit coordinate to 16 bits.
;
; Inputs:
;	DX:AX = coordinate
;
; Outputs:
;	AX = coordinate, clamped to -8192 through 8191
;
; Modifies:
;	AX, DX
;
; Called by:
;	getPoint, getRadius, gfxPmap, mpCoord, mwCoord, rdScale
;
DEFPROC	clampCoord
	test	dx,dx
	js	cc2
	jnz	cc1
	cmp	ax,8191
	jbe	cc9
cc1:	mov	ax,8191
	ret
cc2:	inc	dx
	jnz	cc3
	cmp	ax,-8192
	jae	cc9
cc3:	mov	ax,-8192
cc9:	ret
ENDPROC	clampCoord

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfxInit
;
; Gets the graphics mode, its default color, and its video memory, for the
; graphics statements.
;
; The mode is cached in GFX_MODE, and the segment (or, in protected mode,
; the selector) of its video memory in GFX_FRAME, so that we ask the CON
; driver for them only once per program (or after a SCREEN or WIDTH; see
; setScreen).
;
; gfxInit also hides the mouse pointer (see mouseGfx), whereas gfxMode (used
; by statements that call mouseArea themselves) doesn't.  Unless VIEW defined
; a viewport, drawing is clipped to the screen (see setClip).  It also
; centers the last point referenced if CLS or a new mode asked for that
; (see GF_CENTER, which clearScreen and setScreen set).
;
; Inputs:
;	None
;
; Outputs:
;	BH = 0 for 2 bits per pixel (modes 4 and 5), 1 for 1 (mode 6)
;	BL = default (foreground) color: 3 or 1
;	ES -> video memory
;	(an "Illegal function call" error occurs in any other mode)
;
; Modifies:
;	AX, BX, DX, ES
;
; Called by:
;	getRect, gfxCircle, gfxDraw (also via gfxMode), gfxLine (via gfxMode),
;	gfxPaint, gfxPmap, gfxPoint, gfxPset (via gfxMode), gfxPut, gfxView,
;	gfxViewOff, gfxWindow
;
DEFPROC	gfxInit
	call	mouseGfx		; hide the mouse pointer, if necessary
	DEFLBL	gfxMode,near		; (LINE and PSET use mouseArea instead)
	call	getFrame		; DL = video mode, AX = video memory
	jc	gi9
	mov	bx,0003h
	cmp	dl,6
	je	gi1
	sub	dl,4
	cmp	dl,1
	jbe	gi2
gi9:	jmp	strIllegal
gi1:	mov	bx,0101h
gi2:	mov	es,ax
	push	di
	mov	di,ss:[PSP_HEAP]
	test	ss:[di].GFX_DATA.GFX_FLAGS,GF_VIEW
	jnz	gi3
	call	setClip			; no viewport, so clip to the screen
;
; After CLS or a new mode (see GF_CENTER), the last point referenced is the
; center of the screen (or viewport), as in MSBASIC.
;
gi3:	test	ss:[di].GFX_DATA.GFX_FLAGS,GF_CENTER
	jz	gi8
	and	ss:[di].GFX_DATA.GFX_FLAGS,NOT GF_CENTER
	call	gi4			; center x, and then y (which follows)
	inc	di
	inc	di
	call	gi4
gi8:	pop	di
	ret
gi4:	mov	ax,ss:[di].GFX_DATA.GFX_VX1
	add	ax,ss:[di].GFX_DATA.GFX_VX2
	inc	ax
	shr	ax,1
	mov	ss:[di].GFX_DATA.GFX_LPX,ax
	ret
ENDPROC	gfxInit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setClip
;
; Clips drawing to the screen (GFX_VX1 through GFX_VY2).
;
; Inputs:
;	BH = mode (see gfxInit)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	gfxInit, gfxView
;
DEFPROC	setClip
	push	di
	mov	di,ss:[PSP_HEAP]
	sub	ax,ax
	mov	ss:[di].GFX_DATA.GFX_VX1,ax
	mov	ss:[di].GFX_DATA.GFX_VY1,ax
	mov	ss:[di].GFX_DATA.GFX_VY2,199
	mov	ax,319
	test	bh,bh			; 320x200?
	jz	sc1			; yes
	mov	ax,639
sc1:	mov	ss:[di].GFX_DATA.GFX_VX2,ax
	pop	di
	ret
ENDPROC	setClip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; inClip
;
; Checks whether a point is in the clipping rectangle.
;
; Inputs:
;	CX = x, DX = y
;
; Outputs:
;	Carry clear if the point is in the clipping rectangle (see setClip)
;
; Modifies:
;	None
;
; Called by:
;	drawLine, gfxGet, gfxPaint, gfxPut, winPoint
;
DEFPROC	inClip
	push	bx
	mov	bx,ss:[PSP_HEAP]
	cmp	cx,ss:[bx].GFX_DATA.GFX_VX1
	jl	ic8
	cmp	cx,ss:[bx].GFX_DATA.GFX_VX2
	jg	ic8
	cmp	dx,ss:[bx].GFX_DATA.GFX_VY1
	jl	ic8
	cmp	dx,ss:[bx].GFX_DATA.GFX_VY2
	jg	ic8
	pop	bx
	clc
	ret
ic8:	pop	bx
	stc
	ret
ENDPROC	inClip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; clampPt
;
; Moves a point that's outside the clipping rectangle to its nearest edge,
; as MSBASIC's SCALXY does.
;
; Inputs:
;	CX = x, DX = y
;
; Outputs:
;	CX = x, DX = y, in the clipping rectangle (see setClip)
;
; Modifies:
;	CX, DX
;
; Called by:
;	gfxDraw
;
DEFPROC	clampPt
	push	bx
	mov	bx,ss:[PSP_HEAP]
	cmp	cx,ss:[bx].GFX_DATA.GFX_VX1
	jge	cp1
	mov	cx,ss:[bx].GFX_DATA.GFX_VX1
cp1:	cmp	cx,ss:[bx].GFX_DATA.GFX_VX2
	jle	cp2
	mov	cx,ss:[bx].GFX_DATA.GFX_VX2
cp2:	cmp	dx,ss:[bx].GFX_DATA.GFX_VY1
	jge	cp3
	mov	dx,ss:[bx].GFX_DATA.GFX_VY1
cp3:	cmp	dx,ss:[bx].GFX_DATA.GFX_VY2
	jle	cp4
	mov	dx,ss:[bx].GFX_DATA.GFX_VY2
cp4:	pop	bx
	ret
ENDPROC	clampPt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setLastPt
;
; Sets the last point referenced (GFX_LPX and GFX_LPY).
;
; Inputs:
;	CX = x, DX = y
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	gfxCircle, gfxLine, gfxPaint, gfxPset
;
DEFPROC	setLastPt
	push	bx
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].GFX_DATA.GFX_LPX,cx
	mov	ss:[bx].GFX_DATA.GFX_LPY,dx
	pop	bx
	ret
ENDPROC	setLastPt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mouseOn
;
; Used by "MOUSE ON", which resets the mouse (emptying its event queue) and
; shows the pointer.  Like MSBASIC's PEN ON, nothing happens if there's no
; mouse (and the MOUSE function then returns only zeros).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	genMouse (generated code)
;
DEFPROC	mouseOn,FAR
	call	mouseReset		; AX = -1 if there's a mouse
	inc	ax
	jnz	mn9
	or	byte ptr ss:[bx].GFX_DATA.MOUSE_STATE,MS_ON
	inc	ax			; AX = 1 (show the pointer)
	call	mouseCall
mn9:	ret
ENDPROC	mouseOn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mouseOff
;
; Used by "MOUSE OFF", which resets the mouse (hiding the pointer and emptying
; its event queue) and disables it (powering it off until it's used again).
; Nothing happens if there's no mouse.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	genMouse (generated code)
;
DEFPROC	mouseOff,FAR
	call	mouseReset
	mov	ax,MOUSE_DISABLE
	int	INT_MOUSE
	ret
ENDPROC	mouseOff

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getMouse (MOUSE)
;
; Like MSBASIC's PEN function, MOUSE(n) returns:
;
;	0: the next button event (0 if none, 1 = left button pressed,
;	   2 = left released, 3 = right pressed, 4 = right released)
;	1: x of the event last returned by MOUSE(0)
;	2: y of the event last returned by MOUSE(0)
;	3: current x
;	4: current y
;	5: current buttons (1 = left, 2 = right, 3 = both)
;
; where positions are pixels in graphics modes, or a column and row (starting
; at 1) in text modes.  Every value is zero if there's no mouse.  If gfxInit
; hid the pointer, it's shown again.
;
; Inputs:
;	32-bit return value
;	32-bit n (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	FALSE_DATA (MOUSE)
;
DEFPROC	getMouse,FAR
	RETVAR	retMouse,dword
	ARGVAR	mouseNum,dword
	ENTER
	mov	si,ss:[PSP_HEAP]
	test	byte ptr ss:[si].GFX_DATA.MOUSE_STATE,MS_GFX
	jz	gm1
	and	byte ptr ss:[si].GFX_DATA.MOUSE_STATE,NOT MS_GFX
	mov	ax,1			; show the pointer again
	call	mouseCall
gm1:	mov	di,[mouseNum].LW
	cmp	[mouseNum].HW,0
	jne	gmX
	cmp	di,5
	ja	gmX
	mov	ax,ss:[si].GFX_DATA.MOUSE_X
	cmp	di,1
	je	gm8
	mov	ax,ss:[si].GFX_DATA.MOUSE_Y
	cmp	di,2
	je	gm8
	mov	bx,di			; BX = 0 for an event, else the state
	mov	ax,MOUSE_EVENT
	call	mouseCall		; AX = event, BX = buttons, CX,DX = pos
	test	di,di
	jnz	gm3
	mov	ss:[si].GFX_DATA.MOUSE_X,cx
	mov	ss:[si].GFX_DATA.MOUSE_Y,dx
	jmp	short gm8
gm3:	xchg	ax,cx			; AX = x
	cmp	di,3
	je	gm8
	xchg	ax,dx			; AX = y
	cmp	di,4
	je	gm8
	xchg	ax,bx			; AX = buttons
gm8:	mov	[retMouse].LW,ax
	mov	[retMouse].HW,0
	LEAVE
	RETURN
gmX:	jmp	strIllegal
ENDPROC	getMouse

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mouseGfx
;
; Hides the mouse pointer for the entire screen (see mouseArea), for gfxInit.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	gfxInit
;
DEFPROC	mouseGfx
	push	cx
	push	dx
	push	si
	push	di
	sub	cx,cx
	sub	dx,dx
	mov	si,7FFFh
	mov	di,si
	jmp	short ma3
ENDPROC	mouseGfx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mouseArea
;
; Hides the mouse pointer if it's in an area.  It's called by gfxInit (for
; the entire screen, through mouseGfx), and by LINE and PSET (for just the
; area they draw), so that if MOUSE ON is in effect, graphics statements (eg,
; GET and PAINT) never see the pointer.  The pointer is hidden with INT 33h
; function 10h (conditional off), which leaves it on the screen if it's not
; in the area, and either way, it's not shown again until the next MOUSE
; function (see getMouse).
;
; Inputs:
;	CX, DX = one corner (pixels)
;	SI, DI = the opposite corner (pixels)
;	BH = mode (see gfxInit)
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	gfxLine, gfxPset, mouseGfx (via ma3)
;
DEFPROC	mouseArea
	push	cx
	push	dx
	push	si
	push	di
	cmp	cx,si
	jle	ma1
	xchg	cx,si
ma1:	cmp	dx,di
	jle	ma2
	xchg	dx,di
ma2:	test	bh,bh			; 320x200?
	jnz	ma3			; no
	shl	cx,1			; yes, so convert x to virtual units
	shl	si,1
ma3:	push	ax
	push	bx
	mov	bx,ss:[PSP_HEAP]
	test	byte ptr ss:[bx].GFX_DATA.MOUSE_STATE,MS_ON
	jz	ma9
	or	byte ptr ss:[bx].GFX_DATA.MOUSE_STATE,MS_GFX
	or	cx,cx			; clip negative coordinates to zero
	jns	ma4
	sub	cx,cx
ma4:	or	dx,dx
	jns	ma5
	sub	dx,dx
ma5:	or	si,si
	jns	ma6
	sub	si,si
ma6:	or	di,di
	jns	ma7
	sub	di,di
ma7:	mov	ax,10h			; hide the pointer if it's in the area
	call	mouseCall
ma9:	pop	bx
	pop	ax
	pop	di
	pop	si
	pop	dx
	pop	cx
	ret
ENDPROC	mouseArea

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mouseCall
;
; Issues an INT 33h function, if MOUSE ON found a mouse (see mouseOn).
;
; Inputs:
;	AX = function (and BX, CX, DX as required)
;
; Outputs:
;	Same as the function; if the mouse isn't on, carry is set and AX, BX,
;	CX, and DX are zero
;
; Modifies:
;	AX, BX, CX, DX (and whatever the function modifies)
;
; Called by:
;	getMouse, mouseArea, mouseOn, setScreen
;
DEFPROC	mouseCall
	push	bx
	mov	bx,ss:[PSP_HEAP]
	test	byte ptr ss:[bx].GFX_DATA.MOUSE_STATE,MS_ON
	pop	bx
	jz	mc8
	int	INT_MOUSE
	clc
	ret
mc8:	sub	ax,ax
	cwd
	mov	bx,ax
	mov	cx,ax
	stc
	ret
ENDPROC	mouseCall

CODE	ENDS

	end
