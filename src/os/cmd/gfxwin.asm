;
; BASIC-DOS Graphics Runtime Functions: Windows
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The graphics statements' drawing functions (see gfx.asm, gfximg.asm, and
; gfxpaint.asm) don't draw: these functions have the console do it (see WGFX
; in sm.inc), with one call for as much as possible, since only it knows
; where the pixels are.  It may have video memory, in the CGA's format, or
; none at all, in video modes 4 and 5 in a window of the session manager's
; screen (getFrame returns 0), or an EGA's or VGA's, which programs can't
; always use (see gfx_getmode in the VKD driver), but it always has a far entry
; that draws (see winData).  getFrame is here, too, along with peekBios, which
; also asks the driver about the console.
;
	GFXDEFS equ 1
	include	cmd.inc
	include	bios.inc
	include	sm.inc

WINROW_LEN	equ	80		; bytes in a row of the screen

CODE    SEGMENT

	EXTNEAR	<ioctlCon,inClip,getFormat,imgColor>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFrame
;
; Returns the video mode of STDOUT's console and the segment (or, in
; protected mode, the selector) of its own video memory, which are cached in
; GFX_MODE and GFX_FRAME (see gfxInit).  In a graphics mode in a window, it
; has none, and the segment is 0.  GFX_FRAME's high word is the segment (or
; selector) of the console's far entry for drawing, or 0 if it has none (see
; winData).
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
	mov	ax,ss:[bx].GFX_DATA.GFX_FRAME.LW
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
	mov	ss:[bx].GFX_DATA.GFX_FRAME.LW,ax
	inc	dx
	mov	byte ptr ss:[bx].GFX_DATA.GFX_MODE,dl
	push	ax
	push	dx
	mov	cl,4
	mov	al,IOCTL_GETMODE
	call	ioctlCon		; DX = its drawing entry
	jnc	gf7
	sub	dx,dx			; (it has none)
gf7:	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].GFX_DATA.GFX_FRAME.HW,dx
	pop	dx
	pop	ax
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
;	drawBox (via winFill), drawLine, gfxPset (via winPixel), winRow (via
;	winFill)
;
DEFPROC	winLine
	mov	al,WGF_LINE
	jmp	short wl1
	DEFLBL	winFill,near
	mov	al,WGF_FILL
	DEFLBL	wl1,near
	push	bx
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
; Has the console draw (see WGFX), with a far call to its entry for that, if
; it has one (see getFrame), or a request if not, or if the entry sets carry
; (eg, the program has to wait).  winGet gets an image, stored as consecutive
; 16-bit values, and winPut puts one.
;
; The entry's either code that draws in the console's video memory, at ES,
; which also has to know how many bits a pixel has, or a call gate to the
; driver (see VKD's gfx_far and gfx_gate).
;
; Inputs:
;	AL = WGF_* function (plus 80h if the color is a byte of pixels; see
;	winRow), or PUT's action (winPut only)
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
	push	es
	push	[bp+8]			; WG_LEN
	push	[bp+6]			; WG_DATA
	push	[bp+4]
	mov	bh,ah
	mov	bl,ah
	push	bx			; WG_COLOR and WG_SKIP
	call	getFormat
	mov	ah,al
	and	ax,7F80h
	or	al,bh			; AH = WG_FUNC, AL = WG_WIN
	mov	bx,ss:[PSP_HEAP]
	mov	es,ss:[bx].GFX_DATA.GFX_FRAME.LW
	cmp	ah,WGF_GET		; an image?
	jb	wd1			; no
	mov	bx,639
	push	bx			; yes, and it's never clipped
	push	bx			; (more than WG_VY2 needs)
	sub	bx,bx
	push	bx
	push	bx
	jmp	short wd2
wd1:	push	ss:[bx].GFX_DATA.GFX_VY2
	push	ss:[bx].GFX_DATA.GFX_VX2
	push	ss:[bx].GFX_DATA.GFX_VY1
	push	ss:[bx].GFX_DATA.GFX_VX1
wd2:	push	di			; WG_Y2, WG_X2, WG_Y1, and WG_X1
	push	si
	push	dx
	push	cx
	push	ax			; WG_WIN and WG_FUNC
	push	si
	mov	si,sp
	inc	si
	inc	si
	push	ss
	pop	ds			; DS:SI -> WGFX
	mov	bx,ss:[PSP_HEAP]
	mov	bx,ss:[bx].GFX_DATA.GFX_FRAME.HW
	test	bx,bx			; is there an entry?
	jz	wd3			; no
	sub	ax,ax
	push	bx
	push	ax
	mov	bx,sp			; (a call gate has to be called)
	call	dword ptr ss:[bx]
	pop	bx
	pop	bx
	jnc	wd4
wd3:	mov	ch,DRAW_GFX
	mov	al,IOCTL_GETCHAR
	call	ioctlCon
wd4:	pop	si
	add	sp,size WGFX
	pop	es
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
; Draws a horizontal line from CX to SI on row DX, which the console clips.
; A line with a pattern is a byte of the console's pixels, to repeat, if it
; has video memory; if not, it's an image, whose first pixel is CX's in the
; pattern, so CX and SI must be in order and in the clip rectangle already
; (as gfxPaint's are).
;
; Inputs:
;	CX = x1, SI = x2, DX = y
;	BL = color, or a byte pattern if BH's bit 7 is set
;	ES -> video memory (see gfxInit)
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI
;
; Called by:
;	drawLine, gfxPaint
;
DEFPROC	winRow
	mov	di,dx
	test	bh,bh			; a pattern?
	js	wr0			; yes
	jmp	winFill
wr0:	mov	ax,es
	test	ax,ax			; does the console have video memory?
	jz	wr0a			; no
	mov	al,WGF_FILL OR 80h
	jmp	wl1
wr0a:	push	bp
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
; Gets a pixel's color.
;
; Inputs:
;	CX = x, DX = y
;	BH = mode (see gfxInit)
;
; Outputs:
;	Carry clear if AL = color, set if the pixel is off the screen
;
; Modifies:
;	AX
;
; Called by:
;	gfxPoint
;
DEFPROC	winPoint
	call	inClip
	jc	wp9
	push	si
	push	di
	push	cx
	push	dx
	push	ax			; (where its bits go)
	push	ax
	mov	si,sp
	mov	ax,4
	push	ax
	push	ss
	push	si
	mov	si,cx
	mov	di,dx
	call	winGet
	pop	ax
	pop	dx			; DX:AX = the image
	call	imgColor		; AL = color
	pop	dx
	pop	cx
	pop	di
	pop	si
	clc
wp9:	ret
ENDPROC	winPoint

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; winScan
;
; Returns the address of a row of the screen's pixels, for pixRef: in the
; console's video memory, if it has any (its far entry has a function that
; returns a row's offset there; see WGFX_ROW), or else a copy of the row.  In
; an EGA or VGA's modes, it's a row of bits, one for each pixel, which are set
; for the pixels that are a certain color (see WGF_SCAN).
;
; Inputs:
;	DX = y
;	AH = color (only for an EGA or VGA's modes)
;	ES:DI -> where a copy of the row's bytes can go (ES = DS)
;
; Outputs:
;	ES:DI -> the row's bytes
;
; Modifies:
;	AX
;
; Called by:
;	pixRef
;
DEFPROC	winScan
	push	si
	mov	si,ss:[PSP_HEAP]
	mov	al,WGF_SCAN
	cmp	byte ptr ss:[si].GFX_DATA.GFX_MODE,0Dh + 1
	jae	ws1			; an EGA or VGA's mode
	mov	ax,ss:[si].GFX_DATA.GFX_FRAME.LW
	test	ax,ax			; does the console have video memory?
	jz	ws0			; no
	mov	es,ax
	push	bx
	push	ss:[si].GFX_DATA.GFX_FRAME.HW
	mov	ax,WGFX_ROW
	push	ax
	mov	si,sp
	mov	bh,0
	call	dword ptr ss:[si]	; AX = the row's offset
	pop	di
	pop	di
	pop	bx
	xchg	di,ax
	pop	si
	ret
ws0:	mov	ax,(2 SHL 8) OR WGF_GET
	mov	si,319			; (only modes 4 and 5 have no memory)
ws1:	push	cx
	push	di
	mov	cx,WINROW_LEN
	push	cx
	push	ds
	push	di
	sub	cx,cx
	mov	di,dx
	call	winData
	pop	di
	pop	cx
	pop	si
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
