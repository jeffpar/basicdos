;
; BASIC-DOS Graphics Runtime Functions: Windows
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; When a console is in a window of the session manager's screen, it has no
; video memory in video modes 4 and 5: getFrame returns 0, and the graphics
; statements' drawing functions (see gfx.asm, gfximg.asm, and gfxpaint.asm)
; have these functions ask the CON driver to draw instead (see WGFX in
; sm.inc), with one request for as much as possible.  getFrame is here, too,
; along with peekBios, which also asks the driver about the console.
;
	GFXDEFS equ 1
	include	cmd.inc
	include	bios.inc
	include	sm.inc

WINROW_LEN	equ	80		; bytes in a row of the screen

CODE    SEGMENT

	EXTNEAR	<ioctlCon,inClip>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFrame
;
; Returns the video mode of STDOUT's console and the segment (or, in
; protected mode, the selector) of its own video memory, which are cached in
; GFX_MODE and GFX_FRAME (see gfxInit).  In a graphics mode in a window, it
; has none, and the segment is 0 (see gfxwin.asm).
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear if the console has video memory: DL = video mode, AX =
;	segment (or selector) of its video memory
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	defSeg, gfxInit
;
DEFPROC	getFrame
	mov	bx,ss:[PSP_HEAP]
	mov	ax,ss:[bx].GFX_DATA.GFX_FRAME
	mov	dl,byte ptr ss:[bx].GFX_DATA.GFX_MODE
	sub	dl,1			; is the mode cached?
	jnc	gf9			; yes (and carry is clear, unlike DEC)
	push	cx
	mov	cl,1
	mov	al,IOCTL_GETMODE
	call	ioctlCon		; DX = video memory
	jc	gf8
	push	dx
	mov	cl,0
	mov	al,IOCTL_GETMODE
	call	ioctlCon		; DL = video mode
	pop	ax
	jc	gf8
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].GFX_DATA.GFX_FRAME,ax
	inc	dx
	mov	byte ptr ss:[bx].GFX_DATA.GFX_MODE,dl
	dec	dx			; (and carry is clear)
gf8:	pop	cx
gf9:	ret
ENDPROC	getFrame

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; peekBios
;
; The BIOS data's video fields (eg, the mode at 449h) describe whichever
; console used the BIOS last, so for a byte of the BIOS data from EQUIP_FLAG
; up to CRT_MODE_SET (which includes them all), PEEK asks the console for
; its own (see IOCTL_GETMODE); a console that can't say (eg, a terminal)
; leaves the byte as it is.  A POKE there is still ignored in protected
; mode, since the BIOS data is read-only (see pokeByte).
;
; Inputs:
;	AX = byte at DEF SEG:offset
;	BX = offset
;
; Outputs:
;	AX = that byte, or the console's, if it's one of those
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	peekByte
;
DEFPROC	peekBios
	mov	dx,bx			; DX = offset
	mov	bx,ss:[PSP_HEAP]
	mov	bx,ss:[bx].PEEK_SEG.HW
	not	bx			; BX = DEF SEG segment (see defSeg)
;
; Only segments up to 46h reach those fields (the last one ends at 465h),
; so a segment above that can be skipped, and shifting one that isn't gives
; its address without losing any bits.
;
	cmp	bx,(BIOS_DATA + offset CRT_MODE_SET - offset RS232_BASE) SHR 4
	ja	pbs9			; not those fields
	push	cx
	mov	cl,4
	shl	bx,cl
	add	dx,bx			; DX = address
	jc	pbs8			; past 64K
	sub	dx,BIOS_DATA + offset EQUIP_FLAG - offset RS232_BASE
	cmp	dx,offset CRT_MODE_SET - offset EQUIP_FLAG
	jae	pbs8			; not those fields
	add	dx,offset EQUIP_FLAG - offset RS232_BASE
	push	ax
	mov	cl,3			; DX = offset in the BIOS data
	mov	al,IOCTL_GETMODE
	call	ioctlCon		; DX = the console's byte
	pop	ax
	jc	pbs8			; (the console can't say)
	xchg	ax,dx
pbs8:	pop	cx
pbs9:	ret
ENDPROC	peekBios

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkWin
;
; Checks whether the console is in a window.
;
; Inputs:
;	ES -> video memory (see gfxInit)
;
; Outputs:
;	ZF set if so (ES is 0), clear if not
;
; Modifies:
;	None
;
; Called by:
;	ciPoint, drawBox, drawLine, getPixel, gfxGet, gfxPut, hline, setPixel
;
DEFPROC	chkWin
	push	ax
	mov	ax,es
	test	ax,ax
	pop	ax
	ret
ENDPROC	chkWin

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; winLine
;
; Draws a line, or a pixel (winPixel), or a filled rectangle (winFill), in
; the viewport.
;
; Inputs:
;	CX, DX = one end (or corner), and SI, DI = the other (except winPixel)
;	BL = color
;
; Outputs:
;	None
;
; Modifies:
;	AX (none for winPixel)
;
; Called by:
;	drawBox (via winFill), drawLine, setPixel (via winPixel), winRow (via
;	winFill)
;
DEFPROC	winLine
	mov	al,WGF_LINE
	jmp	short wl1
	DEFLBL	winFill,near
	mov	al,WGF_FILL
wl1:	push	bx
	mov	ah,bl
	sub	bx,bx
	push	bx			; (it has no data)
	push	bx
	push	bx
	call	winData
	pop	bx
	ret
	DEFLBL	winPixel,near
	push	ax
	push	si
	push	di
	mov	si,cx
	mov	di,dx
	call	winLine
	pop	di
	pop	si
	pop	ax
	ret
ENDPROC	winLine

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; winGet
;
; Makes a request (see WGFX).  winGet gets an image, stored as consecutive
; 16-bit values, and winPut puts one.
;
; Inputs:
;	AL = WGF_* function, or PUT's action (winPut only)
;	AH = color, or WG_SKIP for an image (none for winGet)
;	CX, DX = one end (or corner), and SI, DI = the other
;	The data's length (0 if none), segment, and offset on the stack
;	(popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX (winGet and winPut only)
;
; Called by:
;	gfxGet (via winGet), gfxPut (via winPut), winLine, winPoint (via
;	winGet), winPoints, winRow, winScan (via winGet)
;
DEFPROC	winGet
	mov	ax,(2 SHL 8) OR WGF_GET
	jmp	short winData
	DEFLBL	winPut,near
	add	al,WGF_PUT
	DEFLBL	winData,near
	push	bp
	mov	bp,sp
	push	ax
	push	bx
	push	cx
	push	dx
	push	ds
	push	[bp+8]			; WG_LEN
	push	[bp+6]			; WG_DATA
	push	[bp+4]
	mov	bh,ah
	mov	bl,ah
	push	bx			; WG_COLOR and WG_SKIP
	mov	bx,319
	cmp	al,WGF_GET		; an image?
	jb	wd1			; no
	push	bx			; yes, and it's never clipped
	push	bx			; (more than WG_VY2 needs)
	sub	bx,bx
	push	bx
	push	bx
	jmp	short wd2
wd1:	mov	bx,ss:[PSP_HEAP]
	push	ss:[bx].GFX_DATA.GFX_VY2
	push	ss:[bx].GFX_DATA.GFX_VX2
	push	ss:[bx].GFX_DATA.GFX_VY1
	push	ss:[bx].GFX_DATA.GFX_VX1
wd2:	push	di			; WG_Y2, WG_X2, WG_Y1, and WG_X1
	push	si
	push	dx
	push	cx
	mov	ah,al
	push	ax			; WG_WIN and WG_FUNC
	push	si
	mov	si,sp
	inc	si
	inc	si
	push	ss
	pop	ds			; DS:SI -> WGFX
	mov	ch,DRAW_GFX
	mov	al,IOCTL_GETCHAR
	call	ioctlCon
	pop	si
	add	sp,size WGFX
	pop	ds
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	pop	bp
	ret	6
ENDPROC	winGet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; winRow
;
; Draws a horizontal line, for hline.  A line with a pattern is an image,
; whose first pixel is CX's in the pattern.
;
; Inputs:
;	CX = left, SI = right (both already clipped), DX = y
;	BL = color, or a byte pattern if BH's bit 7 is set
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI
;
; Called by:
;	hline
;
DEFPROC	winRow
	mov	di,dx
	test	bh,bh			; a pattern?
	js	wr0			; yes
	jmp	winFill
wr0:	push	bp
	push	cx
	and	cl,3
	add	cl,cl
	mov	al,bl
	rol	al,cl
	mov	ah,al
	mov	cx,WINROW_LEN / 2
wr1:	push	ax
	loop	wr1
	mov	bp,sp
	mov	cx,[bp+WINROW_LEN]
	mov	ax,WINROW_LEN
	push	ax
	push	ss
	push	bp
	mov	ax,(2 SHL 8) OR (WGF_PUT + 1)	; (PSET)
	call	winData
	lea	sp,[bp+WINROW_LEN]
	pop	cx
	pop	bp
	ret
ENDPROC	winRow

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; winPoint
;
; Gets a pixel's color, for getPixel.
;
; Inputs:
;	CX = x, DX = y
;
; Outputs:
;	Carry clear if AL = color, set if the pixel is off the screen
;
; Modifies:
;	AL
;
; Called by:
;	getPixel
;
DEFPROC	winPoint
	call	inClip
	jc	wp9
	push	si
	push	di
	push	ax
	push	ax			; (where its 2 bits go)
	mov	si,sp
	mov	ax,2
	push	ax
	push	ss
	push	si
	mov	si,cx
	mov	di,dx
	call	winGet
	pop	di			; DI = the image (its LO byte's top 2
	pop	ax			; bits are the pixel)
	push	cx
	mov	cx,di
	mov	al,cl
	mov	cl,6
	shr	al,cl			; AL = color (and carry is clear)
	pop	cx
	pop	di
	pop	si
wp9:	ret
ENDPROC	winPoint

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; winScan
;
; Gets a row of the screen, for pixRef.
;
; Inputs:
;	DX = y
;	DS:DI -> where the row's bytes go
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	pixRef
;
DEFPROC	winScan
	push	cx
	push	si
	push	di
	mov	ax,WINROW_LEN
	push	ax
	push	ds
	push	di
	sub	cx,cx
	mov	si,319
	mov	di,dx
	call	winGet
	pop	di
	pop	si
	pop	cx
	ret
ENDPROC	winScan

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; winPoints
;
; Draws points in the viewport, for ciFlush.
;
; Inputs:
;	SS:DI -> the x and y (words) of each point, AX = size of all of them
;	BL = color
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	ciFlush
;
DEFPROC	winPoints
	push	ax
	push	ss
	push	di
	sub	cx,cx			; (they could be anywhere)
	mov	dx,cx
	mov	si,319
	mov	di,si
	mov	ah,bl
	mov	al,WGF_POINTS
	call	winData
	ret
ENDPROC	winPoints

CODE	ENDS

	end
