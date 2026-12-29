;
; BASIC-DOS Graphics Runtime Functions: Modes
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; What the graphics statements (see gfx.asm) need to know about the video
; modes they draw in (see GFX_MODES), along with the part of SCREEN that
; selects an EGA or VGA's modes, which stay out of COMMAND's overlay, since a
; 64K machine can't draw in them (see setScreen), and the functions that put
; the console's mode back if a program can't.
;
	DOSFUNC equ 1
	GFXDEFS equ 1
	include	cmd.inc
	include	sm.inc

CODE    SEGMENT

	EXTNEAR	<strIllegal,ioctlCon,setVideo>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;
; Each mode's number (plus 1, like GFX_MODE), format (see WGW_BIT), default
; color, last x and y, and aspect ratio and its inverse (* 256).
;
GM_MODE		equ	0
GM_COLOR	equ	2
GM_MAXX		equ	4
GM_MAXY		equ	6
GM_ASPECT	equ	8
GM_LEN		equ	12

GFX_MODES label	word
	dw	4 + 1,0003h,319,199,213,307
	dw	5 + 1,0003h,319,199,213,307
	dw	6 + 1,0101h,639,199,107,615
	dw	0Dh + 1,070Fh,319,199,213,307
	dw	0Eh + 1,030Fh,639,199,107,615
	dw	10h + 1,030Fh,639,349,187,351
	dw	12h + 1,030Fh,639,479,256,256
	dw	13h + 1,080Fh,319,199,213,307
GFX_END	label	word

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; egaScreen
;
; Used by "SCREEN mode" for modes above 2, whose numbers are the BIOS's: 4 and
; 5 (320x200, 4 colors), 6 (640x200, 2 colors), and an EGA or VGA's 13
; (320x200), 14 (640x200), 16 (640x350), and 18 (640x480), which have 16
; colors, and 19 (320x200, 256 colors).  Text in those last five is white,
; until the program uses COLOR.
;
; Inputs:
;	CL = mode, BH = current video mode
;
; Outputs:
;	Carry clear (an "Illegal function call" error occurs if there's no
;	such mode, or the adapter doesn't have it)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	setScreen (via callUpper)
;
DEFPROC	egaScreen
	xchg	ax,cx
	inc	ax
	mov	si,offset GFX_MODES
egs1:	cmp	al,cs:[si]
	je	egs2
	add	si,GM_LEN
	cmp	si,offset GFX_END
	jb	egs1
	jmp	strIllegal
egs2:	dec	ax			; AL = video mode
	push	ax
	cmp	al,bh			; do we have that mode already?
	pushf
	mov	cl,bh
	mov	ch,0			; (no rows requested)
	push	cs
	call	near ptr setVideo	; set it
	popf
	pop	ax
	je	egs9
	cmp	al,6			; is it one of the CGA's modes?
	jbe	egs9			; yes, so setVideo did everything
	mov	cx,0Fh			; white on black
	mov	dx,0FFh
	mov	al,IOCTL_SETCOLOR
	call	ioctlCon
	mov	bx,ss:[PSP_HEAP]
	cmp	byte ptr ss:[bx].GFX_DATA.GFX_SAVED,0	; is a mode saved?
	je	egs9			; no
	or	byte ptr ss:[bx].GFX_DATA.GFX_SAVED,80h	; (see setScreen)
egs9:	clc
	ret
ENDPROC	egaScreen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFormat
;
; Gets the current mode's format and default color.
;
; Inputs:
;	GFX_MODE set (see getFrame)
;
; Outputs:
;	Carry clear if BH = format (see WGW_BIT) and BL = default color, set
;	if it isn't a graphics mode
;
; Modifies:
;	BX
;
; Called by:
;	gfxInit, winData
;
DEFPROC	getFormat
	call	findMode
	jc	gfm9
	mov	bx,cs:[bx+GM_COLOR]
gfm9:	ret
ENDPROC	getFormat

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getAspect
;
; Gets the current mode's aspect ratio (the height of a pixel's width).
;
; Inputs:
;	GFX_MODE set (see getFrame)
;
; Outputs:
;	AX = aspect ratio * 256, DX = 1 / aspect ratio * 256
;
; Modifies:
;	AX, DX
;
; Called by:
;	gfxCircle, gfxDraw
;
DEFPROC	getAspect
	push	bx
	call	findMode
	mov	ax,cs:[bx+GM_ASPECT]
	mov	dx,cs:[bx+GM_ASPECT+2]
	pop	bx
	ret
ENDPROC	getAspect

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findMode
;
; Finds the current mode in GFX_MODES.
;
; Inputs:
;	GFX_MODE set (see getFrame)
;
; Outputs:
;	Carry clear if CS:BX -> mode, set if it isn't a graphics mode
;
; Modifies:
;	BX
;
; Called by:
;	getAspect, getFormat, setClip
;
DEFPROC	findMode
	push	ax
	mov	bx,ss:[PSP_HEAP]
	mov	al,byte ptr ss:[bx].GFX_DATA.GFX_MODE
	mov	bx,offset GFX_MODES - GM_LEN
fm1:	add	bx,GM_LEN
	cmp	bx,offset GFX_END
	cmc
	jc	fm9
	cmp	al,cs:[bx]		; (carry is clear if they're equal)
	jne	fm1
fm9:	pop	ax
	ret
ENDPROC	findMode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setClip
;
; Clips drawing to the screen (GFX_VX1 through GFX_VY2).
;
; Inputs:
;	GFX_MODE set (see getFrame)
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
	push	bx
	push	di
	call	findMode
	mov	di,ss:[PSP_HEAP]
	sub	ax,ax
	mov	ss:[di].GFX_DATA.GFX_VX1,ax
	mov	ss:[di].GFX_DATA.GFX_VY1,ax
	mov	ax,cs:[bx+GM_MAXX]
	mov	ss:[di].GFX_DATA.GFX_VX2,ax
	mov	ax,cs:[bx+GM_MAXY]
	mov	ss:[di].GFX_DATA.GFX_VY2,ax
	pop	di
	pop	bx
	ret
ENDPROC	setClip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; maskColor
;
; Masks a color to fit the mode.
;
; Inputs:
;	BL = color, BH = format (see gfxInit)
;
; Outputs:
;	BL = color (0-3, 0-1, 0-15, or 0-255)
;
; Modifies:
;	AL, BL
;
; Called by:
;	getColor, gfxDraw
;
DEFPROC	maskColor
	mov	al,3
	test	bh,bh
	jz	mc9
	mov	al,1
	cmp	bh,al
	je	mc9
	mov	al,0Fh
	test	bh,WGW_BYTE
	jz	mc9
	mov	al,0FFh
mc9:	and	bl,al
	ret
ENDPROC	maskColor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pixBits
;
; Converts pixels to the bits that GET and PUT count (in one plane, if the
; mode has planes); the bitShift entry returns only the shift count, which
; converts them back, too.
;
; Inputs:
;	AX = # of pixels (pixBits only)
;	BH = format (see gfxInit)
;
; Outputs:
;	AX = # of bits (pixBits only)
;	CL = shift count
;
; Modifies:
;	AX, CL (bitShift: CL)
;
; Called by:
;	getImage, gfxGet (bitShift), gfxPut (bitShift)
;
DEFPROC	pixBits
	call	bitShift
	shl	ax,cl
	ret
	DEFLBL	bitShift,near
	mov	cl,0
	test	bh,WGW_BIT
	jnz	pbt9
	inc	cx
	test	bh,WGW_BYTE
	jz	pbt9
	mov	cl,3
pbt9:	ret
ENDPROC	pixBits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rowBytes
;
; Returns the number of bytes in an image's row (in all 4 planes, if the mode
; has planes).
;
; Inputs:
;	AX = # of bits (see pixBits)
;	BH = format (see gfxInit)
;
; Outputs:
;	AX = # of bytes
;
; Modifies:
;	AX
;
; Called by:
;	getImage, gfxGet, gfxPut
;
DEFPROC	rowBytes
	add	ax,7
	shr	ax,1
	shr	ax,1
	shr	ax,1
	test	bh,WGW_PLANES
	jz	rb9
	shl	ax,1
	shl	ax,1
rb9:	ret
ENDPROC	rowBytes

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; imgColor
;
; Gets the color of an image's first pixel, for winPoint.
;
; Inputs:
;	DX:AX = the image's first 4 bytes
;	BH = format (see gfxInit)
;
; Outputs:
;	AL = color
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	winPoint
;
DEFPROC	imgColor
	test	bh,WGW_BYTE		; is the byte the color?
	jnz	icl9			; yes
	test	bh,WGW_PLANES
	jnz	icl1
	mov	cl,6			; its top 1 or 2 bits are
	add	cl,bh
	shr	al,cl
	ret
icl1:	mov	cl,0			; the top bit of each byte is a bit
	shl	dh,1
	rcl	cl,1
	shl	dl,1
	rcl	cl,1
	shl	ah,1
	rcl	cl,1
	shl	al,1
	rcl	cl,1
	xchg	ax,cx
icl9:	ret
ENDPROC	imgColor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; noteMode
;
; Records the console's video mode before an external program runs, for
; endMode.  They use STDERR, since STDOUT could be redirected, and CMD_DEFER[2]
; to hold the mode, since a deferred external command doesn't use it.
;
; Inputs:
;	BP -> CMDHEAP
;
; Outputs:
;	CMD_DEFER[2] = mode (LO) and rows (HI, or 0 for the usual 25)
;
; Modifies:
;	AX, CX
;
; Called by:
;	cmdFile (via callUpper)
;
DEFPROC	noteMode
	push	bx
	push	dx
	call	conMode			; DL = mode
	mov	cl,dl
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDIM
	int	21h			; DH = rows
	cmp	dh,25			; more than the usual number?
	ja	nm1			; yes
	mov	dh,0
nm1:	mov	dl,cl
	mov	[bp].CMD_DEFER[2],dx
	pop	dx
	pop	bx
	ret
ENDPROC	noteMode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; endMode
;
; Restores the console's video mode if an external program was stopped (by
; CTRL-BREAK, CTRL-C, or an ABORT response to a critical error) before it could
; do that itself.  A mode that a program leaves on purpose stays, as on PC DOS,
; and so does the mode of one that a fault or a divide or overflow error ended,
; since a new mode would clear the error's message.
;
; Inputs:
;	BP -> CMDHEAP
;	CMD_DEFER[2] = mode and rows (see noteMode)
;	PSP_EXTYPE = how the program ended
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	cmdDone (via callUpper)
;
DEFPROC	endMode
	mov	al,ss:[PSP_EXTYPE]
	cmp	al,EXTYPE_ABORT		; CTRL-BREAK (or CTRL-ALT-DEL)?
	je	em1			; yes
	dec	ax
	cmp	al,EXTYPE_ERROR		; EXTYPE_CTRLC or EXTYPE_ERROR?
	jae	em9			; no
em1:	call	conMode			; DL = mode
	jc	em9			; (STDERR has no modes)
	mov	cx,[bp].CMD_DEFER[2]
	cmp	dl,cl			; did the mode change?
	je	em9			; no
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETMODE
	int	21h
em9:	ret
conMode:
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETMODE
	mov	bx,STDERR
	mov	cl,0			; CL = 0 for the video mode
	int	21h
	ret
ENDPROC	endMode

CODE	ENDS

	end
