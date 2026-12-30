;
; BASIC-DOS Graphics Components Library
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; GFX.DLL is an NE library (see GFX.DEF) of drawing functions for the VGA's
; mode 12h (640x480, 16 colors, four planes) and the EGA's mode 10h (640x350)
; and 0Eh (640x200), which the session manager (SM.EXE) uses, and the start of
; a library of graphical components.  Every program shares its code, and each
; session has its own copy of its data (see ne_inst), so a session's console
; and font are set once (GFXINIT), for all of the session's programs.
;
; A program that needs only a screen to draw on (eg, MBROT.EXE) doesn't have to
; know about consoles, adapters, or fonts: GFXQUERY finds a mode that has what
; the program needs, GFXMODE sets it, and GFXFILL and GFXPLOT draw in it.  The
; VKD driver does the drawing in the modes that don't have four planes and 640
; columns (see set_con), where GFXTEXT and GFXPOINT do nothing.
;
; The functions are far procedures that use the Pascal calling convention,
; as OS/2's do (see DOSCALLS.ASM): the caller pushes the parameters in the
; order they're listed (a far pointer's selector first), the function removes
; them, and it returns its result (if any) in AX, preserving BP, SI, DI, DS,
; and ES, as Microsoft C requires.  Drawing uses the graphics controller's
; ports, which CPU$ lends to the session whose console has the screen in one
; of the EGA or VGA's graphics modes (see SETLDT_VIDEO), and which the
; drawing functions use at ring 2 (see IOPL_TEXT), and the console's video
; memory selector (see IOCTL_GETMODE).  Every drawing function writes with
; set/reset enabled for all four planes, so a write's data doesn't matter: a
; read-modify-write (OR) loads the latches, and the bit mask register picks
; the pixels that get the set/reset color.
;
; Sessions can draw at the same time, each in its own window (see GFXOPEN),
; to which its coordinates are relative and its drawing is clipped.  CPU$
; gives another session the ports without telling the one that had them,
; unless it was in one of the drawing functions, whose registers CPU$ saves
; and restores (see SETLDT_SHARE), so every drawing function must set each
; register that it depends on (see set_regs), and since that doesn't cover
; the latches, only a single instruction can load and use them.
;
; A window can also show the text of a console whose programs know nothing of
; it (see GFXATTACH): the VKD driver calls GFXDRAW, in any session, whenever
; the console's text changes, and for its graphics, too (see WGFX), which
; GFXDRAW draws in memory instead while the console has no window.
;
	BIOSAPI equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dosapi.inc
	include	devapi.inc
	include	sm.inc

	.286p

_DATA	segment word public 'DATA'
vsel	dw	0		; video memory selector (see GFXINIT)
win	dw	0		; the session's window (see WINDATA)
format	db	-1		; the console's mode's (see MODES)
	even
entry	dw	0		; VKD's drawing entry, if that's not -1
scrn	WINDOW	<1,0,0,0,SM_ROWBYTES * 8,480> ; window 0 (see get_win)
FONT_AB	db	30h,78h,0CCh,0CCh,0FCh,0CCh,0CCh,00h	; "A" in the 8x8 font
	db	0FCh,66h,66h,7Ch,66h,66h,0FCh,00h	; and "B"
FNT_PATH db	"?:\BD\FNT\IBM08.FNT",0	; (the system drive's)
	even
;
; The modes that GFXQUERY finds, text first, and the largest of each first.
; Each one has the BIOS's mode number (with the number of rows in the HI byte
; if it's not the mode's usual 25), its columns, rows, and colors, its format,
; and the mode that VKD has to have for it (see IOCTL_GETMODE), or 0 if every
; color adapter has it.  Its format is what goes in WG_WIN if VKD draws in it,
; or -1 if we do (or if it's text).
;
TEXTS	dw	(60 SHL 8) OR 3,80,60, 16,-1,SM_MODE
	dw	(50 SHL 8) OR 3,80,50, 16,-1,SM_MODE
	dw	(43 SHL 8) OR 3,80,43, 16,-1,0Dh
	dw	 03h, 80, 25, 16,-1,0
	dw	 MODE_MONO,80,25,2,-1,MODE_MONO
	dw	(60 SHL 8) OR 1,40,60, 16,-1,SM_MODE
	dw	(50 SHL 8) OR 1,40,50, 16,-1,SM_MODE
	dw	(43 SHL 8) OR 1,40,43, 16,-1,0Dh
	dw	 01h, 40, 25, 16,-1,0
MODES	dw	 SM_MODE,640,480, 16,-1,SM_MODE
	dw	 SM_EGAMODE,640,350, 16,-1,SM_EGAMODE
	dw	 0Eh,640,200, 16,-1,0Eh
	dw	 06h,640,200,  2,WGW_BIT,0
	dw	 13h,320,200,256,WGW_BYTE,13h
	dw	 0Dh,320,200, 16,WGW_BIT OR WGW_PLANES OR WGW_HALF,0Dh
	dw	 04h,320,200,  4,0,0
MODES_END label	word
MODE_LEN equ	12
_DATA	ends

DGROUP	group	_DATA

;
; Unlike DGROUP, every session shares this segment.  GFXDRAW's variables are
; here, too, since the VKD driver never calls it for two consoles at once.
; Window 0 is the entire screen, whose height depends on the session's mode,
; so each session has its own (scrn), and only its number is used here.
;
WINDATA	segment word public 'FAR_DATA'
wins	WINDOW	<1>
	WINDOW	MAX_WINDOWS - 1 dup (<0>)
font_ok	db	0		; nonzero if font has the 8x8 font
	even
dwin	dw	0		; the window that GFXDRAW is drawing in
dold	dw	0		; the cell that the cursor left (or -1)
dtl	dw	0		; the first and last cells to draw
dbr	dw	0
dproc	dw	0		; and the function that draws it
;
; Where GFXDRAW is drawing: a window on the screen, or a console's buffer, for
; which bwin is the window (see WGFX).
;
bwin	WINDOW	<1,0,0,0,GBUF_ROW * 8,200,0,(24 SHL 8) OR 39,-1>
gbuf	dw	0		; the console's buffer, if any
gseg	dw	0		; VGA_SEG, or the buffer
grow	dw	0		; bytes per row
gplane	dw	0		; offset of the buffer's plane 1 (0 if VGA_SEG)
gnext	dw	0		; from a row of the last plane to the next row
;
; Variables for draw_pix.
;
gx1	dw	0		; the clipped rectangle
gy1	dw	0
gx2	dw	0
gy2	dw	0
gextra	dw	0		; WG_SKIP - 2
gop	dw	0		; WGF_PUT's function (see PUT_OPS)
gxor	db	0		; WGFX_ODD or WGFX_EVEN (see gfx_color)
gsrc	db	0		; image bytes per row
gdst	db	0		; screen bytes per row
gfirst	db	0		; masks for the first and last screen bytes
glast	db	0
godd	db	0		; toggled for each image byte
	even
split	db	256 dup(?)	; an image byte's bits for planes 1 and 0
merge	db	256 dup(?)	; and the reverse
font	db	FNT_LEN dup(?)	; the 8x8 font (see GFXINIT)
row_buf	dw	SM_ROWBYTES dup(?) ; a row of cells to draw
WINDATA	ends

CODE	segment word public 'CODE'

	ASSUME	CS:CODE, DS:DGROUP, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXINIT (int GfxInit(void), ordinal 1)
;
; Gets the video memory selector of STDOUT's console (which must be in SM_MODE
; or SM_EGAMODE now, or attached to a window; see SETKEYS_WINDOW), its window,
; if any (see set_con), and, the first time that any session calls it, an 8x8
; font: IBM08.FNT in the system drive's BD\FNT folder (FNT_PATH), where
; BASIC-DOS keeps its fonts, or else the VGA's own, which is in its ROM: ring
; 3 can't ask the BIOS where (INT 10h function 1130h), so we look for the
; glyphs of "A" and "B" (FONT_AB) in a read-only selector for the ROM (see
; DOS_UTL_MAPSEG), and the font is 41h glyphs before them.
;
; Inputs:
;	None
;
; Outputs:
;	AX = 0, or -1 if it can't
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXINIT,FAR
	push	si
	push	di
	push	ds
	push	es
	mov	ax,DGROUP
	mov	ds,ax
	call	set_con
	jnc	gi00
	jmp	gi8
gi00:	mov	ax,WINDATA
	mov	es,ax
	ASSUME	ES:WINDATA
	cmp	es:[font_ok],0		; do we have a font already?
	jne	gi7			; yes
	mov	ax,DOS_MSC_GETSWC OR 4
	int	21h			; DH = system drive letter
	mov	[FNT_PATH],dh
	mov	dx,offset FNT_PATH
	mov	ax,DOS_HDL_OPENRO
	int	21h			; AX = handle
	jc	gi1
	xchg	bx,ax
	mov	cx,FNT_LEN
	mov	dx,offset font
	push	ds
	push	es
	pop	ds			; DS:DX -> font
	mov	ah,DOS_HDL_READ
	int	21h			; AX = bytes read
	pop	ds
	jnc	gi0
	sub	ax,ax			; (none, if the read failed)
gi0:	xchg	si,ax			; SI = bytes read
	mov	ah,DOS_HDL_CLOSE
	int	21h
	cmp	si,FNT_LEN		; is it the whole font?
	je	gi6			; yes
gi1:	mov	ax,(DOS_UTL_MAPSEG SHL 8) OR 0
	mov	bx,0C000h
	int	INT_DOSUTIL		; AX = the ROM's selector
	jc	gi8
	push	es
	mov	es,ax
	ASSUME	ES:NOTHING
	sub	di,di
	mov	dx,8000h - 16		; DX = bytes to look through
	cld
gi2:	push	di
	mov	si,offset FONT_AB
	mov	cx,16
	repe	cmpsb			; the glyphs here?
	pop	di
	je	gi3			; yes
	inc	di
	dec	dx
	jnz	gi2
	pop	es
gi8:	mov	ax,-1
	jmp	short gi9
gi3:	lea	si,[di-41h*8]		; SI -> the font in the ROM
	push	es
	pop	ds
	pop	es
	ASSUME	DS:NOTHING, ES:WINDATA
	mov	di,offset font
	mov	cx,FNT_LEN / 2
	rep	movsw
gi6:	mov	es:[font_ok],1
	call	make_tables
gi7:	sub	ax,ax
gi9:	pop	es
	pop	ds
	ASSUME	DS:DGROUP, ES:NOTHING
	pop	di
	pop	si
	ret
ENDPROC	GFXINIT

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXQUERY (int GfxQuery(int type, int width, int height, int colors),
; ordinal 8)
;
; Finds a mode that STDOUT's console has, without setting it, from what the
; program needs, so that it doesn't have to know about modes or adapters.  The
; width and height are in characters for a text mode, or pixels for a graphics
; mode, and any of them (or the colors) can be 0 if it doesn't matter; then
; it's the first one in MODES (or TEXTS), which has the most pixels.
;
; A console in one of the session manager's windows has only mode 4, and text
; with 25 rows (see gfx_setmode in the VKD driver): any other mode takes the
; entire screen.
;
; Inputs:
;	[BP+12] = type (0 for text, 1 for graphics), [BP+10] = width, [BP+8] =
;	height, [BP+6] = colors
;
; Outputs:
;	AX = mode, for GFXMODE, or -1 if there's none (eg, the adapter doesn't
;	have it, or the console is a terminal)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXQUERY,FAR
	push	bp
	mov	bp,sp
	push	si
	push	di
	push	ds
	mov	ax,DGROUP
	mov	ds,ax
	mov	cl,0
	call	get_mode		; DL = the console's mode
	jc	gq8			; (it has none)
	mov	di,dx
	call	get_window
	jns	gq0
	or	di,8000h		; DI = mode (and < 0 if so)
gq0:	mov	si,offset DGROUP:TEXTS
	mov	cx,offset DGROUP:MODES	; CX = end of the modes to look at
	cmp	word ptr [bp+12],0	; text?
	je	gq1			; yes
	mov	si,cx
	mov	cx,offset DGROUP:MODES_END
gq1:	mov	ax,[bp+10]
	test	ax,ax			; does the width matter?
	jz	gq2			; no
	cmp	ax,[si+2]
	jne	gq7
gq2:	mov	ax,[bp+8]
	test	ax,ax			; does the height matter?
	jz	gq3			; no
	cmp	ax,[si+4]
	jne	gq7
gq3:	mov	ax,[bp+6]
	test	ax,ax			; do the colors matter?
	jz	gq4			; no
	cmp	ax,[si+6]
	jne	gq7
gq4:	mov	dx,[si+10]		; DX = the mode that VKD has to have
	mov	ax,di
	cmp	al,MODE_MONO		; is the console monochrome?
	jne	gq5			; no
	cmp	dl,al			; yes, and it has only that mode
	je	gq6
	jmp	short gq7
gq5:	cmp	dl,MODE_MONO
	je	gq7
	test	di,di			; is it in a window?
	jns	gq5a			; no
	test	dx,dx			; yes, so does the mode fit?
	jnz	gq7			; no
	cmp	byte ptr [si],6
	je	gq7			; no
gq5a:	test	dx,dx			; does every adapter have it?
	jz	gq6			; yes
	push	cx
	mov	cl,5
	call	get_mode		; DX = -1 if this one doesn't
	pop	cx
	jc	gq7
	cmp	dx,[si+10]
	je	gq6
gq7:	add	si,MODE_LEN
	cmp	si,cx
	jb	gq1
gq8:	mov	ax,-1
	jmp	short gq9
gq6:	mov	ax,[si]
gq9:	pop	ds
	pop	di
	pop	si
	pop	bp
	ret	8
ENDPROC	GFXQUERY

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_mode
;
; Makes an IOCTL_GETMODE request of STDOUT's console.
;
; Inputs:
;	CL = what to get, DX = its input, if any
;
; Outputs:
;	Carry clear if successful, DX = result (eg, DL = mode if CL = 0)
;
; Modifies:
;	BX, DX
;
; Called by:
;	GFXQUERY, set_con
;
DEFPROC	get_mode
	push	ax
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETMODE
	mov	bx,STDOUT
	int	21h
	pop	ax
	ret
ENDPROC	get_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXMODE (int GfxMode(int mode), ordinal 9)
;
; Sets the video mode of STDOUT's console, which can be any that we draw in
; (see MODES; 5 is mode 4 without color) or a text mode (eg, the one that the
; console had), or leaves the mode alone if it's -1; then GFXFILL, GFXPLOT,
; etc draw in that mode, with or without a call to GFXINIT, which only GFXTEXT
; needs.
;
; Inputs:
;	[BP+6] = mode (LO) and rows (HI, for a text mode; 0 for 25), or -1
;
; Outputs:
;	AX = the console's mode, in the same form, or -1 if it can't be set
;	(or there's none)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXMODE,FAR
	push	bp
	mov	bp,sp
	push	ds
	mov	ax,DGROUP
	mov	ds,ax
	mov	cx,[bp+6]
	test	cx,cx			; is there a mode to set?
	js	gm2			; no
	cmp	cl,MODE_MONO		; one of the CGA's or MDA's?
	jbe	gm1			; yes
	xchg	ax,cx
	call	find_mode		; or another one that we draw in?
	jc	gm8			; no
	xchg	cx,ax
gm1:	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETMODE
	mov	bx,STDOUT
	int	21h			; (CH = 0 for the mode's usual rows)
	jc	gm8
gm2:	call	set_con			; AX = mode
	jnc	gm9
gm8:	mov	ax,-1
gm9:	pop	ds
	pop	bp
	ret	2
ENDPROC	GFXMODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_window
;
; Gets the window that STDOUT's console is attached to (see SETKEYS_WINDOW).
;
; Inputs:
;	None
;
; Outputs:
;	DL = window #, and flags for JG if the session draws in it, or JS if
;	VKD draws the console's text there (WINDOW_TEXT)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	GFXQUERY, set_con
;
DEFPROC	get_window
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETKEYS
	mov	bx,STDOUT
	mov	cx,(GETWINDOW SHL 8) OR SETKEYS_WINDOW
	int	21h
	jnc	gv9
	mov	dl,0			; (it's not a VKD console)
gv9:	test	dl,dl
	ret
ENDPROC	get_window

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_con
;
; Gets what the drawing functions need to know about STDOUT's console: its
; video memory selector, its window, if any, the screen's size, and in a mode
; that VKD draws in, the entry that does that (see gfx_getmode in the VKD
; driver), which works whether the console has the entire screen or is in one
; of the session manager's windows (where it has no video memory).
;
; Inputs:
;	DS = DGROUP
;
; Outputs:
;	Carry clear if successful, AX = mode; set if the console has no modes
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	GFXINIT, GFXMODE
;
DEFPROC	set_con
	mov	cl,1
	call	get_mode		; DX = its video memory
	jc	sc9
	mov	[vsel],dx
	mov	cl,0
	call	get_mode
	mov	al,dl
	mov	ah,0			; AX = its mode
	push	ax
	cmp	al,5			; mode 5 is mode 4 without color
	jne	sc1
	dec	ax
sc1:	call	find_mode		; BX -> the mode
	pop	ax
	push	ax
	jnc	sc1a
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDIM
	mov	bx,STDOUT
	int	21h			; it's a text mode, so DH = its rows
	pop	ax
	cmp	dh,25			; the usual number (or a session's)?
	jbe	sc3			; yes
	mov	ah,dh
	jmp	short sc3
sc1a:
	mov	ax,[bx+2]
	mov	[scrn].WIN_W,ax
	mov	ax,[bx+4]
	mov	[scrn].WIN_H,ax
	mov	al,[bx+8]
	mov	[format],al
	test	al,al			; does VKD draw in it?
	js	sc2			; no
	mov	cl,4
	call	get_mode		; DX = the console's drawing entry
	mov	[entry],dx		; (0 if it needs requests instead)
sc2:	pop	ax
sc3:
	push	ax
	call	get_window		; DL = window #
	mov	dh,0
	jg	sc4			; (we draw in it)
	sub	dx,dx			; none, or VKD does
sc4:	imul	ax,dx,size WINDOW
	mov	[win],ax
	pop	ax
	clc
sc9:	ret
ENDPROC	set_con

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_mode
;
; Finds one of the modes that we draw in.
;
; Inputs:
;	AX = mode
;	DS = DGROUP
;
; Outputs:
;	Carry clear if DS:BX -> the mode (see MODES), set if it isn't there
;
; Modifies:
;	BX
;
; Called by:
;	GFXMODE, set_con
;
DEFPROC	find_mode
	mov	bx,offset DGROUP:MODES
fm1:	cmp	ax,[bx]			; (carry is clear if they're equal)
	je	fm9
	add	bx,MODE_LEN
	cmp	bx,offset DGROUP:MODES_END
	jb	fm1
	stc
fm9:	ret
ENDPROC	find_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; make_tables
;
; Creates the tables that split a CGA image's byte (4 pixels) into 4 bits for
; each of planes 1 (HI) and 0 (LO), and merge them again.
;
; Inputs:
;	ES = WINDATA
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	GFXINIT
;
DEFPROC	make_tables
	sub	bx,bx			; BX = CGA byte
mt1:	mov	ah,bl
	mov	cx,4
mt2:	add	ah,ah
	rcl	dh,1			; (plane 1)
	add	ah,ah
	rcl	dl,1			; (plane 0)
	loop	mt2
	shl	dh,4
	and	dl,0Fh
	or	dl,dh
	mov	dh,ch			; DX = the split byte
	mov	es:split[bx],dl
	mov	si,dx
	mov	es:merge[si],bl
	inc	bl
	jnz	mt1
	ret
ENDPROC	make_tables

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXOPEN (int GfxOpen(int x, int y, int w, int h), ordinal 5)
;
; Opens a window on the screen (whose x is rounded down to a multiple of 8).
; Nothing is drawn, and the caller still draws on the whole screen: the
; window is for a session whose console is attached to it (SETKEYS_WINDOW), or
; for a console's text (see GFXATTACH).
;
; Inputs:
;	[BP+12] = x, [BP+10] = y, [BP+8] = w, [BP+6] = h
;
; Outputs:
;	AX = window #, or 0 if there are no more, or it isn't on the screen
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXOPEN,FAR
	push	bp
	mov	bp,sp
	push	ds
	mov	ax,DGROUP
	mov	ds,ax
	mov	bx,[scrn].WIN_H		; BX = the screen's height
	mov	ax,WINDATA
	mov	ds,ax
	ASSUME	DS:WINDATA
;
; GFXDRAW draws at ring 0, so all of the window has to be on the screen, with
; room for a character.
;
	mov	ax,[bp+12]
	mov	cx,[bp+8]
	mov	dx,SM_ROWBYTES * 8 - 8
	call	chk_span		; are its columns there?
	jc	gw8			; no
	mov	ax,[bp+10]
	mov	cx,[bp+6]
	lea	dx,[bx-8]
	call	chk_span		; and its rows?
	jc	gw8			; no
	mov	bx,offset wins
	sub	ax,ax
gw1:	inc	ax			; AX = next window #
	add	bx,size WINDOW
	mov	cl,1
	xchg	cl,[bx].WIN_USED	; (another session could be here, too)
	test	cl,cl			; was it free?
	jz	gw2			; yes
	cmp	al,MAX_WINDOWS - 1
	jb	gw1
gw8:	sub	ax,ax
	jmp	short gw9
gw2:	mov	cx,[bp+12]
	and	cl,NOT 7
	mov	[bx].WIN_X,cx
	mov	cx,[bp+10]
	mov	[bx].WIN_Y,cx
	mov	cx,[bp+8]
	mov	[bx].WIN_W,cx
	mov	cx,[bp+6]
	mov	[bx].WIN_H,cx
gw9:	pop	ds
	ASSUME	DS:DGROUP
	pop	bp
	ret	8
ENDPROC	GFXOPEN

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_span
;
; Checks that a span of columns or rows is on the screen.
;
; Inputs:
;	AX = first one, CX = # of them, DX = # on the screen, less 8
;
; Outputs:
;	Carry clear if so (and there are at least 8), set if not
;
; Modifies:
;	CX, DX
;
; Called by:
;	GFXOPEN
;
DEFPROC	chk_span
	sub	dx,ax			; (carry set if it starts past the end)
	jb	cs9
	sub	cx,8			; (less than 8 becomes a large number)
	cmp	dx,cx
cs9:	ret
ENDPROC	chk_span

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXCLOSE (void GfxClose(int n), ordinal 6)
;
; Closes a window, which no console may still be attached to.
;
; Inputs:
;	[BP+6] = window # (1 or more)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXCLOSE,FAR
	push	bp
	mov	bp,sp
	push	ds
	mov	ax,WINDATA
	mov	ds,ax
	ASSUME	DS:WINDATA
	imul	bx,word ptr [bp+6],size WINDOW
	mov	byte ptr wins[bx].WIN_USED,0
	pop	ds
	ASSUME	DS:DGROUP
	pop	bp
	ret	2
ENDPROC	GFXCLOSE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXATTACH (int GfxAttach(int h, int n), ordinal 4)
;
; Attaches a console to a window for its text, which the VKD driver draws
; there (see GFXDRAW) until it's attached to window 0, or the caller changes
; modes or ends.  All of the window is drawn first, so attaching the console
; again draws it again.
;
; Inputs:
;	[BP+8] = a handle for the console, [BP+6] = window # (0 for none)
;
; Outputs:
;	AX = 0, or -1 if it can't (eg, the console is in a graphics mode)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXATTACH,FAR
	push	bp
	mov	bp,sp
	push	si
	push	ds
	mov	ax,WINDATA
	mov	ds,ax
	ASSUME	DS:WINDATA
	mov	ch,[bp+6]
	test	ch,ch			; detaching it?
	jz	ga1			; yes
	imul	bx,word ptr [bp+6],size WINDOW
	mov	word ptr wins[bx].WIN_VIEW,0
	mov	word ptr wins[bx].WIN_DIM,-1 ; (GFXDRAW draws it all)
	or	ch,WINDOW_TEXT
ga1:	push	cs
	pop	ds
	ASSUME	DS:NOTHING
	mov	si,offset GFXDRAW	; DS:SI -> GFXDRAW
	mov	bx,[bp+8]
	mov	cl,SETKEYS_WINDOW
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETKEYS
	int	21h
	sbb	ax,ax
	pop	ds
	ASSUME	DS:DGROUP
	pop	si
	pop	bp
	ret	4
ENDPROC	GFXATTACH

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXDRAW
;
; Draws the cells of a console that changed, and its cursor, in the console's
; window.  A window that's smaller than the console follows its cursor, and
; all of the window is drawn when it moves, or the console's dimensions
; change; any part of it that's outside the console is black.  If the console
; scrolled, the window's pixels are moved instead of drawing them again.
;
; The VKD driver calls this at ring 0, in whichever session changed the
; console, and no other session (or console) can have the screen meanwhile.
; That session may not have DGROUP or the caller of GFXATTACH's selectors, so
; this uses only WINDATA and VGA_SEG.  It decides what to draw, and then
; its INT 10h call has MOUSE hide a pointer that's there, and VKD call this
; again to draw it (see VIDEO_WINDOW).
;
; It also draws graphics (see WGFX), the same way.  If a console in a graphics
; mode has no window, it draws in the console's buffer instead, right away.
;
; Inputs:
;	SS:BP -> WDRAW, or WGFX
;	AL = window # (with WINDOW_TEXT; 0 for the buffer)
;	AH = VIDEO_WINDOW for the second call, or 0 (WINDOW_GFX for WGFX)
;	DX = the console's buffer, if it's in a graphics mode (not for the
;	second call)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	draw_window and ddvkd_vid in the VKD driver (see vkdwin.asm)
;
	ASSUME	DS:NOTHING
DEFPROC	GFXDRAW,FAR
	push	ds
	push	es
	mov	cx,WINDATA
	mov	ds,cx
	ASSUME	DS:WINDATA
	cmp	ah,VIDEO_WINDOW		; the second call?
	jne	gd1			; no
gd0:	call	[dproc]
	jmp	gd9
gd1:	mov	[gbuf],dx
	mov	[gseg],VGA_SEG
	mov	[grow],SM_ROWBYTES
	mov	[gplane],0
	mov	cx,offset draw_cells
	cmp	ah,WINDOW_GFX		; carry set if text
	jb	gd1a
	mov	cx,offset draw_pix
gd1a:	mov	[dproc],cx
	mov	ah,0			; (which doesn't affect carry)
	pushf
	and	al,NOT WINDOW_TEXT
	mov	[gxor],WGFX_EVEN
	test	al,1			; an odd window?
	jz	gd1e			; no
	mov	[gxor],WGFX_ODD
gd1e:	imul	si,ax,size WINDOW
	add	si,offset wins		; SI -> the window
	test	ax,ax			; is there one?
	jnz	gd1b			; yes
	mov	si,offset bwin		; no
	mov	[gseg],dx
	mov	[grow],GBUF_ROW
	mov	[gplane],GBUF_PLANE
gd1b:	mov	[dwin],si
	popf
	jnb	gd1g
	test	[bp].WD_CURHI,WDGFX	; text in a graphics mode?
	jnz	gd1f			; yes
	mov	[gxor],ah		; no, so its colors are just colors
gd1f:	mov	ax,[si].WIN_H
	shr	ax,3
	mov	cx,[si].WIN_W
	shr	cx,3
	mov	ch,al			; CL, CH = its columns and rows
	jmp	short gd1c
gd1g:	call	clip_gfx		; graphics; is there anything to draw?
	jc	gd1x			; no
	jmp	gd8a
gd1x:	jmp	gd9
gd1c:
;
; The columns are the LO bytes and the rows are the HI bytes, so the same code
; does both.
;
	mov	ax,[si].WIN_VIEW
	mov	dl,[bp].WD_CUR.LB
	mov	dh,[bp].WD_DIM.LB
	call	pan
	xchg	al,ah
	xchg	cl,ch
	mov	dl,[bp].WD_CUR.HB
	mov	dh,[bp].WD_DIM.HB
	call	pan
	xchg	al,ah
	xchg	cl,ch			; AX = the new WIN_VIEW
	mov	di,-1
	test	[bp].WD_CURHI,WDCUR_OFF
	jnz	gd2			; (no cursor)
	mov	di,[bp].WD_CUR
gd2:	xchg	di,[si].WIN_CUR		; DI = the old cursor
	mov	dx,[bp].WD_TL
	mov	bx,[bp].WD_BR		; DX, BX = the cells that changed
	push	ax
	xchg	ax,[si].WIN_VIEW
	cmp	ax,[si].WIN_VIEW	; did the window move?
	mov	ax,[bp].WD_DIM
	xchg	ax,[si].WIN_DIM
	jne	gd4			; yes
	cmp	ax,[si].WIN_DIM		; new dimensions?
	jne	gd4			; yes
	mov	ax,[bp].WD_SCROLL
	xchg	al,ah			; AH = # of lines it scrolled, AL = 0
	cmp	ah,ch			; will any line remain?
	jae	gd4			; no
	cmp	di,-1			; was there a cursor?
	je	gd3			; no
	cmp	di,[si].WIN_CUR		; did it move?
	jne	gd2a			; yes
	test	ax,ax			; did it scroll?
	jnz	gd2a			; yes
	mov	di,-1			; no, so leave it alone
	jmp	short gd5
gd2a:	sub	di,ax			; it scrolled, too
	jb	gd2b
	cmp	di,[si].WIN_VIEW	; out of the window?
	jae	gd5			; no
gd2b:	mov	di,-1			; yes
	jmp	short gd5
gd3:	mov	di,[si].WIN_CUR		; (now there may be: it's drawn, too)
	jmp	short gd5
gd4:	sub	dx,dx			; draw everything
	mov	[bp].WD_SCROLL,dx
	mov	bx,-1
	mov	di,bx			; (including the old cursor's cell)
gd5:	pop	ax
	mov	[dold],di
	add	cx,ax
	sub	cx,0101h		; CX = the last cell in the window
	cmp	[bp].WD_SCROLL.LB,0	; did it scroll?
	je	gd5s			; no
	mov	bx,cx			; yes, so draw the lines that it adds
	mov	dl,al
	sub	bh,[bp].WD_SCROLL.LB
	inc	bh
	cmp	dh,bh
	jbe	gd5r
	mov	dh,bh
gd5r:	mov	bh,ch
gd5s:
	cmp	dl,al			; clip DX and BX to the window
	jae	gd5a
	mov	dl,al
gd5a:	cmp	dh,ah
	jae	gd5b
	mov	dh,ah
gd5b:	cmp	bl,cl
	jbe	gd5c
	mov	bl,cl
gd5c:	cmp	bh,ch
	jbe	gd5d
	mov	bh,ch
gd5d:	cmp	dl,bl			; are there any?
	ja	gd6			; no
	cmp	dh,bh
	jbe	gd7			; yes
gd6:	mov	dx,-1			; (none: draw_cells stops there)
	sub	bx,bx
	cmp	di,dx			; did the cursor move?
	je	gd9			; no, so there's nothing to draw
gd7:	mov	[dtl],dx
	mov	[dbr],bx
;
; Add both cursors to the rectangle, for MOUSE.
;
	mov	ax,di
	call	add_cell
	mov	ax,[si].WIN_CUR
	call	add_cell
	cmp	[bp].WD_SCROLL.LB,0	; did it scroll?
	je	gd8			; no
	mov	dx,[si].WIN_VIEW	; yes, so all of it changes
	mov	bx,cx
gd8:	sub	dx,[si].WIN_VIEW
	sub	bx,[si].WIN_VIEW
	mov	al,8
	mul	bl
	add	ax,7
	add	ax,[si].WIN_X
	push	ax			; the last column of pixels
	mov	al,8
	mul	bh
	add	ax,7
	add	ax,[si].WIN_Y
	xchg	di,ax			; DI = the last row
	mov	al,8
	mul	dl
	add	ax,[si].WIN_X
	xchg	cx,ax			; CX = the first column
	mov	al,8
	mul	dh
	add	ax,[si].WIN_Y
	xchg	dx,ax			; DX = the first row
	pop	si			; SI = the last column
gd8a:	cmp	[gplane],0		; in a buffer?
	je	gd8b			; no
	jmp	gd0			; yes, so MOUSE doesn't matter
gd8b:	mov	ah,VIDEO_WINDOW
	int	10h
gd9:	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	ret
ENDPROC	GFXDRAW

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pan
;
; Moves a window's first column or row so that it shows the cursor's, but not
; past the console's last one, unless the window is larger.
;
; Inputs:
;	AL = the window's first column or row, CL = # of them it shows
;	DL = the cursor's, DH = the console's last one
;
; Outputs:
;	AL = the window's new first column or row
;
; Modifies:
;	AL, BL
;
; Called by:
;	GFXDRAW
;
DEFPROC	pan
	cmp	dl,al			; is the cursor before the window?
	jae	pn1			; no
	mov	al,dl
pn1:	mov	bl,dl
	sub	bl,al
	cmp	bl,cl			; is it after the window?
	jb	pn2			; no
	mov	al,dl
	sub	al,cl
	inc	ax			; (AL can't be 0FFh)
pn2:	mov	bl,dh
	inc	bx
	sub	bl,cl			; BL = the last place for the window
	jae	pn3
	mov	bl,0
pn3:	cmp	al,bl			; is it past that?
	jbe	pn4			; no
	mov	al,bl
pn4:	ret
ENDPROC	pan

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; add_cell
;
; Adds a cell to a rectangle of cells.
;
; Inputs:
;	AX = the cell (or -1 for none), DX = top left, BX = bottom right
;
; Outputs:
;	DX and BX updated
;
; Modifies:
;	BX, DX
;
; Called by:
;	GFXDRAW
;
DEFPROC	add_cell
	cmp	ax,-1
	je	ac9
	cmp	al,dl
	jae	ac1
	mov	dl,al
ac1:	cmp	ah,dh
	jae	ac2
	mov	dh,ah
ac2:	cmp	al,bl
	jbe	ac3
	mov	bl,al
ac3:	cmp	ah,bh
	jbe	ac9
	mov	bh,ah
ac9:	ret
ENDPROC	add_cell

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_cells
;
; Moves the window's pixels if the console scrolled, and then draws the cells
; that GFXDRAW chose, and the cursor: the bottom two lines of its cell, in the
; cell's foreground color.
;
; Inputs:
;	SS:BP -> WDRAW
;	DS = WINDATA
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	GFXDRAW
;
	ASSUME	DS:WINDATA
DEFPROC	draw_cells
	cld
	cmp	[gplane],0		; in a buffer?
	je	dc			; no
	jmp	draw_new
dc:
	call	far ptr set_regs	; (and DX = VGA_GCIDX)
	mov	bx,[dwin]
	cmp	[bp].WD_SCROLL.LB,0	; did the console scroll?
	je	dc0			; no
	mov	ax,(1 SHL 8) OR GC_MODE
	out	dx,ax			; (write mode 1 copies all four planes)
	mov	ax,[bx].WIN_VIEW
	call	get_cell		; DI -> the window's top line
	mov	ax,[bx].WIN_H
	shr	ax,3
	sub	al,[bp].WD_SCROLL.LB
	shl	ax,3			; AX = # of lines to move
	imul	si,[bp].WD_SCROLL,SM_ROWBYTES * 8
	add	si,di			; SI -> the first one
	mov	dx,[bx].WIN_W
	shr	dx,3			; DX = bytes per line
	push	ds
	push	VGA_SEG
	pop	ds
	push	ds
	pop	es
dcs1:	mov	cx,dx
	rep	movsb
	sub	si,dx
	sub	di,dx
	add	si,SM_ROWBYTES
	add	di,SM_ROWBYTES
	dec	ax
	jnz	dcs1
	pop	ds
	call	far ptr set_regs
dc0:	mov	ax,[dold]
	mov	cx,1
	cmp	ax,-1			; did the cursor leave a cell?
	je	dc1			; no
	call	draw_row		; yes, so draw it without the cursor
dc1:	mov	ax,[dtl]
	mov	cl,[dbr].LB
	sub	cl,al
	jb	dc3			; (no cells changed)
	inc	cx			; CX = # of columns
dc2:	cmp	ah,[dbr].HB
	ja	dc3
	call	draw_row
	inc	ah
	jmp	dc2
dc3:	mov	ax,[bx].WIN_CUR
	cmp	ax,-1			; is there a cursor?
	je	dc9			; no
	call	get_cell		; SI -> its cell, DI -> the top line
	mov	es,[bp].WD_CELLS._SEG
	mov	ah,es:[si+1]
	and	ah,0Fh			; AH = its foreground color
	mov	al,GC_SETRES
	out	dx,ax
	mov	ax,(0FFh SHL 8) OR GC_MASK
	out	dx,ax
	mov	ax,VGA_SEG
	mov	es,ax
	add	di,SM_ROWBYTES * 6
	stosb				; (AL doesn't matter)
	mov	es:[di+SM_ROWBYTES-1],al
dc9:	ret
ENDPROC	draw_cells

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_row
;
; Draws cells of a row, each run of cells with the same attributes at a time
; (the blink bit is ignored): the lines of the run's background, with every
; bit in the mask and without the latches, and then each line of a glyph that
; has any pixels.  Cells outside the console are black.
;
; If the console is in a graphics mode, only new cells are drawn, and then
; they're not new anymore (see WDGFX_NEW).
;
; Inputs:
;	AL, AH = first column and row, CX = # of cells (all in the window)
;	DX = VGA_GCIDX (after set_regs)
;	DS:BX -> WINDOW, SS:BP -> WDRAW
;
; Outputs:
;	None
;
; Modifies:
;	SI, DI, ES
;
; Called by:
;	draw_cells
;
DEFPROC	draw_row
	push	ax
	push	bx
	push	cx
	call	get_cell		; SI -> cells, DI -> screen
	push	di
	push	cx
	mov	bx,[bp].WD_DIM
	cmp	ah,bh			; is the row past the console's last?
	mov	bh,0
	ja	dr0			; yes
	inc	bx
	sub	bl,al			; BX = # of cells it has from there
	jae	dr1
dr0:	mov	bl,0
dr1:	sub	cx,bx			; CX = # of cells it doesn't have
	jae	dr2
	add	bx,cx			; (it has more than we need)
	sub	cx,cx
dr2:	push	ds
	pop	es
	mov	di,offset row_buf
	xchg	cx,bx
	push	ds
	mov	ds,[bp].WD_CELLS._SEG
	mov	ax,' '
	test	[bp].WD_CURHI,WDGFX	; a graphics mode?
	jz	dr2b			; no
	mov	ah,80h			; (black, but not to be skipped)
	jcxz	dr2b
dr2a:	movsw				; yes
	and	byte ptr [si-1],NOT WDGFX_NEW
	loop	dr2a
dr2b:	rep	movsw
	pop	ds
	xchg	cx,bx
	rep	stosw
	pop	cx
	pop	di
	mov	ax,VGA_SEG
	mov	es,ax			; ES:DI -> the first cell's top line
	mov	si,offset row_buf
dr3:	mov	ah,[si+1]		; AH = the run's attributes
	sub	bx,bx
dr4:	inc	bx			; BX = # of cells in the run
	dec	cx			; CX = # of cells after it
	jz	dr5
	push	bx
	add	bx,bx
	cmp	[bx+si+1],ah		; the same attributes?
	pop	bx
	je	dr4			; yes
dr5:	test	[bp].WD_CURHI,WDGFX	; a graphics mode?
	jz	dr5a			; no
	test	ah,80h OR WDGFX_NEW	; yes, so are these cells new?
	jnz	dr5a			; yes
	add	di,bx			; no, so skip them
	add	si,bx
	add	si,bx
	jmp	short dr9a
dr5a:	push	cx
	push	ax
	shr	ah,4
	and	ah,07h			; AH = background
	call	gfx_color
	mov	al,GC_SETRES
	out	dx,ax
	mov	ax,(0FFh SHL 8) OR GC_MASK
	out	dx,ax
	push	di			; (AL = 8 lines, too)
dr6:	mov	cx,bx
	rep	stosb
	sub	di,bx
	add	di,SM_ROWBYTES
	dec	ax
	test	al,al
	jnz	dr6
	pop	di
	pop	ax
	and	ah,0Fh			; AH = foreground
	call	gfx_color
	mov	al,GC_SETRES
	out	dx,ax
dr7:	lodsw				; AL = character
	cmp	al,' '
	je	dr9			; (no pixels)
	push	si
	push	di
	mov	ah,0
	xchg	si,ax
	shl	si,3
	add	si,offset font		; SI -> its glyph
	mov	cx,8
dr8:	lodsb
	test	al,al			; any pixels in this line?
	jz	dr8a			; no
	mov	ah,al
	mov	al,GC_MASK
	out	dx,ax
	or	es:[di],al		; (the latches load, then the color)
dr8a:	add	di,SM_ROWBYTES
	loop	dr8
	pop	di
	pop	si
dr9:	inc	di
	dec	bx
	jnz	dr7
	pop	cx
dr9a:	jcxz	dr9b			; no more cells
	jmp	dr3
dr9b:	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	draw_row
	ASSERT	GC_MASK,EQ,8

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_color
;
; Changes one of a graphics mode's colors to the window's color for it (see
; WGFX_COLOR).  Black doesn't change (eg, outside the mode's pixels), and nor
; does any color if gxor is 0, for a text mode.
;
; Inputs:
;	AH = color
;	DS = WINDATA
;
; Outputs:
;	AH = the window's color
;
; Modifies:
;	AH
;
; Called by:
;	draw_pix, draw_row
;
DEFPROC	gfx_color
	test	ah,WGFX_COLOR
	jz	gx9
	xor	ah,[gxor]
gx9:	ret
ENDPROC	gfx_color

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_cell
;
; Finds a cell in the console's memory and on the screen.
;
; Inputs:
;	AL, AH = column and row (in the window)
;	DS:BX -> WINDOW, SS:BP -> WDRAW
;
; Outputs:
;	SI = offset of the cell, DI = offset of its top line on the screen
;
; Modifies:
;	SI, DI
;
; Called by:
;	draw_cells, draw_row
;
DEFPROC	get_cell
	push	ax
	mov	si,ax
	and	si,0FFh
	mov	al,ah
	mul	[bp].WD_COLS.LB
	add	si,ax
	add	si,si
	add	si,[bp].WD_CELLS._OFF
	pop	ax
	push	ax
	sub	ax,[bx].WIN_VIEW	; (each part is at least WIN_VIEW's)
	mov	di,[bx].WIN_X
	shr	di,3
	push	ax
	mov	ah,0
	add	di,ax
	pop	ax
	mov	al,ah
	mov	ah,0
	shl	ax,3
	add	ax,[bx].WIN_Y
	call	row_offset
	add	di,ax
	pop	ax
	ret
ENDPROC	get_cell

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; row_offset
;
; Finds a row of pixels, on the screen or in a buffer.
;
; Inputs:
;	AX = y
;
; Outputs:
;	AX = the row's offset
;
; Modifies:
;	AX
;
; Called by:
;	draw_bits, get_cell
;
DEFPROC	row_offset
	push	dx
	mul	[grow]
	pop	dx
	ret
ENDPROC	row_offset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_new
;
; Like draw_cells, for the buffer of a console in a graphics mode: only new
; cells are drawn (see draw_row), in color 3 on color 0, which are the only
; colors that such a console's text has, and there's no cursor.
;
; Inputs:
;	SS:BP -> WDRAW
;	DS = WINDATA
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	draw_cells (jumps here)
;
DEFPROC	draw_new
	mov	es,[gbuf]
	imul	bx,[bp].WD_SCROLL,GBUF_ROW * 8
	test	bx,bx			; did the console scroll?
	jz	dn1			; no
	push	ds
	push	es
	pop	ds
	sub	di,di
dn0:	lea	si,[bx+di]
	mov	cx,GBUF_PLANE
	sub	cx,bx
	rep	movsb
	add	di,bx			; DI -> the next plane
	cmp	di,GBUF_PLANE
	je	dn0
	pop	ds
dn1:	mov	ax,[dtl]
	mov	bx,offset bwin
dn2:	cmp	ah,[dbr].HB
	ja	dn9
	mov	cx,[dbr]
	sub	cl,al
	jb	dn9			; (no cells changed)
	mov	ch,0
	inc	cx			; CX = # of columns
	call	get_cell		; SI -> first cell, DI -> its pixels
	push	ax
dn3:	push	ds
	mov	ds,[bp].WD_CELLS._SEG
	lodsw
	test	ah,WDGFX_NEW		; is it new?
	jz	dn5			; no
	and	byte ptr [si-1],NOT WDGFX_NEW
	pop	ds
	push	ds
	push	cx
	push	si
	push	di
	mov	ah,0
	shl	ax,3
	add	ax,offset font
	xchg	si,ax			; SI -> its glyph
	mov	cx,8
dn4:	lodsb
	mov	es:[di+GBUF_PLANE],al
	stosb
	add	di,GBUF_ROW - 1
	loop	dn4
	pop	di
	pop	si
	pop	cx
dn5:	pop	ds
	inc	di
	loop	dn3
	pop	ax
	inc	ah
	jmp	dn2
dn9:	ret
ENDPROC	draw_new

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_regs
;
; Sets every register that the drawing functions depend on, except the color
; and the bit mask, which they always set: all four planes are written, with
; set/reset, no rotation or logical function, and write mode 0.  It's
; conforming code, so it runs at the caller's ring.
;
; Ring 2 code can lose the ports to another session at any time, and gets
; its registers back with them only if it recorded them (SETLDT_SHARE), so it
; sets every register with the vout entry (AL = index, AH = value, DX = index
; port), which does that first; nothing else can run during GFXDRAW, at ring
; 0, which needs neither.
;
; Inputs:
;	None
;
; Outputs:
;	DX = VGA_GCIDX
;
; Modifies:
;	AX, DX
;
; Called by:
;	draw_bits, draw_cells, GFXPOINT, set_color (and vout: fill_col,
;	set_color, set_reg)
;
DEFPROC	set_regs,FAR
	mov	dx,VGA_SEQIDX
	mov	ax,(0Fh SHL 8) OR SEQ_MAP
	call	far ptr vout
	mov	dl,VGA_GCIDX AND 0FFh
	mov	ax,(0Fh SHL 8) OR GC_ENABLE
	call	far ptr vout
	mov	ax,GC_FUNC
	call	far ptr vout
	mov	al,GC_MODE
	DEFLBL	vout,far
	push	bx
	push	cs
	pop	bx
	test	bl,3			; at ring 0 (see GFXDRAW)?
	jz	vo1			; yes, so there's nothing to record
	mov	bx,sp
	mov	bl,al			; SS:BX -> the register's byte, at the
	mov	ss:[bx],ah		; bottom of this stack
vo1:	pop	bx
	out	dx,ax
	ret
ENDPROC	set_regs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_color
;
; Makes AH the set/reset color, after set_regs sets the other registers.  It's
; conforming code, too.
;
; Inputs:
;	AH = color
;
; Outputs:
;	DX = VGA_GCIDX
;
; Modifies:
;	AX, DX
;
; Called by:
;	fill_rect, GFXTEXT, pix_color
;
DEFPROC	set_color,FAR
	push	ax
	call	far ptr set_regs
	pop	ax
	mov	al,GC_SETRES
	jmp	vout
ENDPROC	set_color

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fill_rect
;
; Fills a rectangle with a color.  The bit mask is set once for each column of
; bytes: the left one, the whole bytes between, and the right one.  It's
; conforming code, like set_regs.
;
; Inputs:
;	AH = color, BX = first column of pixels, SI = last one, CX = # of rows
;	ES:DI -> the first row (at the left edge of the screen)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	draw_pix, GFXFILL
;
	ASSUME	DS:NOTHING
DEFPROC	fill_rect,FAR
	call	far ptr set_color	; (and DX = VGA_GCIDX)
	push	cx
	mov	cl,bl
	and	cl,7
	mov	al,0FFh
	shr	al,cl			; AL = the left byte's mask
	mov	cx,si
	and	cl,7
	mov	ah,80h
	sar	ah,cl			; AH = the right byte's mask
	shr	bx,3
	shr	si,3
	add	di,bx			; DI -> the left byte
	sub	si,bx			; SI = # of bytes after it
	jnz	fr1
	and	al,ah			; (there's one byte)
fr1:	pop	cx			; CX = height
	xchg	bx,ax			; BL = left mask, BH = right mask
	mov	al,bl
	call	fill_col
	dec	si			; was that the only byte?
	js	fr9			; yes
	jz	fr3			; no, but there's none between
fr2:	inc	di
	mov	al,0FFh
	call	fill_col
	dec	si
	jnz	fr2
fr3:	inc	di
	mov	al,bh
	call	fill_col
fr9:	ret
ENDPROC	fill_rect

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fill_col
;
; Writes the set/reset color to the pixels in mask AL of CX rows, from the
; byte at ES:DI down.
;
; Inputs:
;	AL = mask, CX = # of rows, DX = VGA_GCIDX, ES:DI -> top byte
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	fill_rect
;
DEFPROC	fill_col
	push	cx
	push	di
	mov	ah,al
	mov	al,GC_MASK
	call	far ptr vout
fc1:	or	es:[di],al		; (the latches load, then the color)
	add	di,SM_ROWBYTES
	loop	fc1
	pop	di
	pop	cx
	ret
ENDPROC	fill_col

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; clip_gfx
;
; Finds the pixels that a program's graphics can change (see WGFX), for MOUSE
; and draw_pix.  The window's text has the graphics mode's dimensions, and it
; doesn't move.
;
; Inputs:
;	DS:SI -> WINDOW, SS:BP -> WGFX
;
; Outputs:
;	Carry clear if there are any: CX, DX = top left x and y, and SI, DI =
;	bottom right, on the screen (and gx1 through gy2 are the same, in the
;	window); carry set if there are none, the window's smaller than the
;	mode, an image would be clipped, or its size is wrong
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	GFXDRAW
;
	ASSUME	DS:WINDATA
DEFPROC	clip_gfx
	cmp	[si].WIN_W,320
	jb	cg9
	cmp	[si].WIN_H,200
	jb	cg9
	mov	[si].WIN_VIEW,0
	mov	[si].WIN_DIM,(24 SHL 8) OR 39
	mov	[si].WIN_CUR,-1
	sub	di,di			; (the x coordinates)
	mov	cx,[si].WIN_W
	call	clip_axis
	jc	cg9
	mov	di,WG_Y1 - WG_X1	; (and the y coordinates)
	mov	cx,[si].WIN_H
	call	clip_axis
	jc	cg9
	cmp	[bp].WG_FUNC,WGF_GET	; an image?
	jae	cg0			; yes
	jmp	short cg2		; no
cg8:	stc
cg9:	ret
cg0:
;
; An image must be entirely inside, and WG_DATA large enough for it, which is
; all that DOS verified (see r3_ioctl).
;
	mov	ax,[gx2]
	sub	ax,[gx1]
	cmp	ax,[bp].WG_X2		; (WG_X2 - WG_X1; see clip_axis)
	jne	cg8
	add	ax,4
	shr	ax,2			; AX = image bytes per row
	mov	[gsrc],al
	mov	cx,[gy2]
	sub	cx,[gy1]
	cmp	cx,[bp].WG_Y2
	jne	cg8
	inc	cx
	mul	cx			; AX = image bytes
	inc	ax
	and	al,NOT 1
	mov	cl,[bp].WG_SKIP
	and	cx,2			; CX = 0 (WG_SKIP is 4) or 2
	xor	cl,2
	mov	[gextra],cx
	jcxz	cg1
	add	ax,ax
cg1:	cmp	[bp].WG_LEN,ax		; is it large enough?
	jb	cg9			; no
cg2:	mov	cx,[gx1]
	add	cx,[si].WIN_X
	mov	dx,[gy1]
	add	dx,[si].WIN_Y
	mov	di,[gy2]
	add	di,[si].WIN_Y
	mov	ax,[gx2]
	add	ax,[si].WIN_X
	xchg	si,ax			; (and carry is clear)
	ret
ENDPROC	clip_gfx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; clip_axis
;
; Clips the x or y coordinates of a line or rectangle.
;
; Inputs:
;	DI = 0 for x, or 2 for y
;	CX = window's width or height
;	SS:BP -> WGFX
;
; Outputs:
;	Carry clear if any are left: gx1 and gx2 (or gy1 and gy2) are the
;	first and last, and WG_X2 (or WG_Y2) is WG_X2 - WG_X1 (or WG_Y2 -
;	WG_Y1), as clip_gfx and draw_line need; carry set if none
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	clip_gfx
;
DEFPROC	clip_axis
	mov	ax,[bp+di].WG_X1
	mov	dx,[bp+di].WG_X2
	sub	[bp+di].WG_X2,ax
	cmp	ax,dx
	jle	ca1
	xchg	ax,dx			; AX = first, DX = last
ca1:	dec	cx
	cmp	cx,[bp+di].WG_VX2
	jle	ca2
	mov	cx,[bp+di].WG_VX2	; CX = the last inside
ca2:	cmp	dx,cx
	jle	ca3
	mov	dx,cx
ca3:	mov	cx,[bp+di].WG_VX1
	test	cx,cx
	jns	ca4
	sub	cx,cx			; CX = the first inside
ca4:	cmp	ax,cx
	jge	ca5
	xchg	ax,cx
ca5:	mov	gx1[di],ax
	mov	gx2[di],dx
	cmp	dx,ax			; are there any?
	clc
	jge	ca9			; yes
	stc
ca9:	ret
ENDPROC	clip_axis

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_pix
;
; Draws a program's graphics (see WGFX), after clip_gfx.
;
; Inputs:
;	SS:BP -> WGFX
;	DS = WINDATA
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	GFXDRAW
;
DEFPROC	draw_pix
	cld
	mov	es,[gseg]
	mov	si,[dwin]		; SI -> the window
	mov	ah,[bp].WG_COLOR
	call	gfx_color
	mov	al,[bp].WG_FUNC
	cmp	al,WGF_FILL
	je	dx1
	jb	draw_line
	cmp	al,WGF_GET
	jae	dx0
	jmp	draw_points
dx1:	cmp	[gplane],0		; in a buffer?
	je	dx2			; no
dx0:	jmp	draw_bits
dx2:	mov	bx,[gx1]
	add	bx,[si].WIN_X
	mov	cx,[gy2]
	mov	di,[gy1]
	sub	cx,di
	inc	cx			; CX = # of rows
	add	di,[si].WIN_Y
	imul	di,di,SM_ROWBYTES
	mov	si,[si].WIN_X
	add	si,[gx2]
	call	far ptr fill_rect
	ret
ENDPROC	draw_pix

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_line
;
; Draws a line, as COMMAND's drawLine does: along the major axis (the one with
; the larger delta, or y if they're equal), the minor delta is added to a sum
; that starts at half the major delta, and the line advances along the minor
; axis whenever the sum reaches the major delta.  The sum is biased by -major.
;
; Inputs:
;	AH = color
;	DS:SI -> WINDOW, SS:BP -> WGFX, ES = [gseg]
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	draw_pix (jumps here)
;
DEFPROC	draw_line
	call	pix_color		; (and DX = VGA_GCIDX)
	mov	di,WG_Y1 - WG_X1
	call	line_delta
	xchg	si,ax			; SI = the y delta
	sub	di,di
	call	line_delta		; AX = the x delta
	cmp	si,ax			; is y the major axis?
	jb	ln1			; no
	xchg	si,ax			; (now AX is the major delta)
	mov	di,WG_Y1 - WG_X1	; yes
ln1:	mov	cx,ax			; CX = major delta, SI = minor
	mov	bx,ax
	shr	bx,1
	sub	bx,ax			; BX = sum - major
	inc	cx			; (# of pixels)
	push	ax
ln2:	call	draw_pixel
	mov	ax,[bp+di].WG_X2
	add	[bp+di].WG_X1,ax
	add	bx,si			; time to move in the minor axis?
	jl	ln3			; no
	pop	ax
	push	ax
	sub	bx,ax
	xor	di,WG_Y1 - WG_X1
	mov	ax,[bp+di].WG_X2
	add	[bp+di].WG_X1,ax
	xor	di,WG_Y1 - WG_X1
ln3:	loop	ln2
	pop	ax
	ret
ENDPROC	draw_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; line_delta
;
; Changes WG_X2 (or WG_Y2) from a line's delta (see clip_axis) to its
; direction, 1 or -1, for draw_line.
;
; Inputs:
;	DI = 0 for x, or 2 for y
;	SS:BP -> WGFX
;
; Outputs:
;	AX = the delta's absolute value
;
; Modifies:
;	AX
;
; Called by:
;	draw_line
;
DEFPROC	line_delta
	mov	ax,1
	xchg	ax,[bp+di].WG_X2
	test	ax,ax
	jns	ld9
	neg	ax
	neg	[bp+di].WG_X2
ld9:	ret
ENDPROC	line_delta

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pix_color
;
; Calls set_color for draw_pixel, unless it's drawing in a buffer (when the
; ports may not be ours, and it uses WG_COLOR instead).
;
; Inputs:
;	AH = color
;
; Outputs:
;	DX = VGA_GCIDX (unless it's a buffer)
;
; Modifies:
;	AX, DX
;
; Called by:
;	draw_line, draw_points
;
DEFPROC	pix_color
	cmp	[gplane],0		; in a buffer?
	jne	pc9			; yes
	call	far ptr set_color
pc9:	ret
ENDPROC	pix_color

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_pixel
;
; Draws the pixel at WG_X1 and WG_Y1, if it's not clipped.
;
; Inputs:
;	DX = VGA_GCIDX (after pix_color)
;	SS:BP -> WGFX, ES = [gseg]
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	draw_line, draw_points
;
DEFPROC	draw_pixel
	push	bx
	push	cx
	mov	ax,[bp].WG_X1
	cmp	ax,[gx1]
	jl	dp9
	cmp	ax,[gx2]
	jg	dp9
	mov	bx,[bp].WG_Y1
	cmp	bx,[gy1]
	jl	dp9
	cmp	bx,[gy2]
	jg	dp9
	push	si
	mov	si,[dwin]
	add	ax,[si].WIN_X
	add	bx,[si].WIN_Y
	pop	si
	imul	bx,bx,SM_ROWBYTES
	mov	cl,al
	shr	ax,3
	and	cl,7
	cmp	[gplane],0		; in a buffer?
	jne	dp5			; yes
	add	bx,ax
	mov	ah,80h
	shr	ah,cl
	mov	al,GC_MASK
	out	dx,ax
	or	es:[bx],al		; (the latches load, then the color)
dp9:	pop	cx
	pop	bx
	ret
dp5:	shr	bx,1			; (its rows are half as long)
	add	bx,ax
	mov	ah,80h
	shr	ah,cl
	mov	al,[bp].WG_COLOR
	call	dp6			; plane 0
	add	bx,GBUF_PLANE
	push	offset dp9		; and plane 1
dp6:	or	es:[bx],ah
	shr	al,1			; is the color's bit set?
	jc	dp7			; yes
	xor	es:[bx],ah
dp7:	ret
ENDPROC	draw_pixel
	ASSERT	GBUF_ROW * 2,EQ,SM_ROWBYTES

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_points
;
; Draws points (see WGF_POINTS).
;
; Inputs:
;	AH = color
;	SS:BP -> WGFX, ES = [gseg]
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	draw_pix (jumps here)
;
DEFPROC	draw_points
	call	pix_color		; (and DX = VGA_GCIDX)
	mov	cx,[bp].WG_LEN
	shr	cx,2			; CX = # of points
	jz	dq9
	mov	si,[bp].WG_DATA._OFF
dq1:	push	es
	mov	es,[bp].WG_DATA._SEG
	mov	ax,es:[si]
	mov	[bp].WG_X1,ax
	mov	ax,es:[si+2]
	mov	[bp].WG_Y1,ax
	pop	es
	call	draw_pixel
	add	si,4
	loop	dq1
dq9:	ret
ENDPROC	draw_points

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_bits
;
; Gets or puts an image (see WGFX): each row goes through row_buf, whose first
; half has the pixels' bits for plane 0, and the second half has plane 1's.
; The other planes never change (see WGFX_COLOR).  Set/reset is off, and each
; plane is both read and written, so the CPU can do PUT's operations, and all
; of this works in a buffer, too (as does WGF_FILL; see fill_bits), where
; set_plane advances to plane 1 instead.  Two more functions copy all of the
; pixels between the window and the buffer (see copy_bits).
;
; Inputs:
;	AL = WG_FUNC (WGF_FILL is for a buffer only)
;	DS:SI -> WINDOW, SS:BP -> WGFX, ES = [gseg]
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	draw_pix (jumps here)
;
DEFPROC	draw_bits
	mov	bx,[grow]
	sub	bx,[gplane]
	mov	[gnext],bx
	cmp	[gplane],0		; in a buffer?
	jne	db0			; yes
	push	ax
	call	far ptr set_regs	; (and DX = VGA_GCIDX)
	mov	ax,GC_ENABLE
	out	dx,ax
	mov	ax,(0FFh SHL 8) OR GC_MASK
	out	dx,ax
	pop	ax
db0:	push	ax
	mov	[godd],0
	mov	ax,[gy1]
	add	ax,[si].WIN_Y
	call	row_offset
	xchg	di,ax			; DI = the first row's offset
	mov	ax,[gx1]
	add	ax,[si].WIN_X
	mov	cl,al
	shr	ax,3
	add	di,ax			; DI = offset of the first byte
	and	cl,7			; CL = the image's shift
	mov	al,0FFh
	shr	al,cl
	mov	[gfirst],al
	mov	ax,[gx2]
	sub	ax,[gx1]
	add	al,cl
	adc	ah,0			; AX = the last pixel's bit
	mov	ch,cl
	mov	cl,al
	and	cl,7
	mov	bl,80h
	sar	bl,cl
	mov	[glast],bl
	mov	cl,ch
	shr	ax,3
	inc	ax
	mov	[gdst],al
	pop	bx
	cmp	bl,WGF_FILL
	je	fill_bits
	cmp	bl,WGF_LAST
	jbe	db0a
	jmp	copy_bits
db0a:	cmp	bl,WGF_PUT
	jb	db4
	mov	bh,0
	add	bx,bx
	mov	ax,cs:PUT_OPS[bx - WGF_PUT * 2]
	mov	[gop],ax
db1:	call	split_row
	mov	ax,1			; AL = plane 0's bit, AH = plane 0
	mov	si,offset row_buf
db2:	call	set_plane
	push	ax
	call	put_row
	pop	ax
	mov	ax,(1 SHL 8) OR 2	; (plane 1)
	add	si,SM_ROWBYTES
	cmp	si,offset row_buf + SM_ROWBYTES
	je	db2
	call	next_row
	jnz	db1
	ret

db4:	mov	ax,1
	mov	bx,offset row_buf
db5:	call	set_plane
	mov	ch,[gdst]
	push	bx
	push	di
db6:	mov	ah,es:[di]
	mov	al,es:[di+1]
	shl	ax,cl
	mov	[bx],ah
	inc	bx
	inc	di
	dec	ch
	jnz	db6
	pop	di
	pop	bx
	mov	ax,(1 SHL 8) OR 2
	add	bx,SM_ROWBYTES
	cmp	bx,offset row_buf + SM_ROWBYTES
	je	db5
	call	merge_row
	call	next_row
	jnz	db4
	ret
ENDPROC	draw_bits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fill_bits
;
; Fills a rectangle of a buffer with a color.
;
; Inputs:
;	ES:DI -> the first byte (and see draw_bits)
;	SS:BP -> WGFX
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	draw_bits (jumps here)
;
DEFPROC	fill_bits
	mov	bh,[bp].WG_COLOR
	mov	ah,0			; AH = plane
fb1:	call	set_plane
	push	ax
	push	di
	shr	bh,1
	sbb	bl,bl			; BL = the color's bits in the plane
	mov	al,bl
	mov	dl,[gfirst]
	mov	cl,[gdst]
	mov	ch,0
	dec	cx			; is there only one byte?
	jnz	fb2			; no
	and	dl,[glast]
	jmp	short fb3
fb2:	call	op_pset
	inc	di
	mov	al,bl
	dec	cx
	rep	stosb
	mov	dl,[glast]
fb3:	call	op_pset
	pop	di
	pop	ax
	xor	ah,1			; plane 1 next?
	jnz	fb1			; yes
	call	next_row
	jnz	fill_bits
	ret
ENDPROC	fill_bits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copy_bits
;
; Copies all of a console's pixels from its window to its buffer (WGF_SAVE), or
; the reverse (WGF_LOAD).  A window starts at a multiple of 8 pixels.
;
; Inputs:
;	BL = WGF_SAVE or WGF_LOAD
;	DI = offset of the window's first byte (and see draw_bits)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	draw_bits (jumps here)
;
DEFPROC	copy_bits
	sub	si,si			; SI = offset in the buffer
	mov	ax,1			; AL = plane 0's bit, AH = plane 0
cb1:	call	set_plane
	push	di
	mov	dx,200			; DX = # of rows
	push	ds
	mov	ds,[gbuf]
	ASSUME	DS:NOTHING
cb2:	mov	cx,GBUF_ROW / 2
	cmp	bl,WGF_LOAD		; to the window?
	je	cb3			; yes
	push	ds
	push	es
	pop	ds
	pop	es			; no, so exchange everything
	xchg	si,di
	rep	movsw
	xchg	si,di
	push	ds
	push	es
	pop	ds
	pop	es
cb3:	rep	movsw			; (or nothing)
	add	di,SM_ROWBYTES - GBUF_ROW
	dec	dx
	jnz	cb2
	pop	ds
	ASSUME	DS:WINDATA
	pop	di
	mov	ax,(1 SHL 8) OR 2	; (plane 1)
	cmp	si,GBUF_PLANE		; is it next?
	je	cb1			; yes
	ret
ENDPROC	copy_bits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; next_row
;
; Advances to an image's next row.
;
; Inputs:
;	DI = offset of a row (in plane 1, if it's a buffer; see set_plane)
;
; Outputs:
;	DI updated, and ZF set if there are no more
;
; Modifies:
;	AX, DI
;
; Called by:
;	draw_bits, fill_bits
;
DEFPROC	next_row
	add	di,[gnext]
	mov	ax,[gy1]
	inc	[gy1]
	cmp	ax,[gy2]
	ret
ENDPROC	next_row

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_plane
;
; Selects the plane to read and write, which in a buffer, just means advancing
; from plane 0 to plane 1.
;
; Inputs:
;	AL = the plane's bit, AH = its number
;	DI = offset of a row in plane 0
;
; Outputs:
;	DI = offset of the row in the plane
;
; Modifies:
;	AX, DX, DI (only DI for a buffer)
;
; Called by:
;	copy_bits, draw_bits, fill_bits
;
DEFPROC	set_plane
	cmp	[gplane],0		; in a buffer?
	je	sp1			; no
	test	ah,ah			; plane 1?
	jz	sp9			; no
	add	di,[gplane]
sp9:	ret
sp1:	push	ax
	mov	ah,al
	mov	al,SEQ_MAP
	mov	dx,VGA_SEQIDX
	out	dx,ax
	pop	ax
	mov	al,GC_READMAP
	mov	dl,VGA_GCIDX AND 0FFh
	out	dx,ax
	ret
ENDPROC	set_plane

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; split_row
;
; Splits a row of WG_DATA into its bits for each plane, in row_buf, followed
; by a byte of zeros (see put_row).
;
; Inputs:
;	SS:BP -> WGFX
;
; Outputs:
;	WG_DATA updated
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	draw_bits
;
DEFPROC	split_row
	push	cx
	push	di
	push	es
	les	si,[bp].WG_DATA
	mov	di,offset row_buf
	mov	bx,offset split
	mov	cl,[gsrc]
	mov	ch,0
sw1:	call	get_byte
	mov	ah,al
	and	ah,0F0h
	shl	al,4
	mov	[di],al
	mov	[di+SM_ROWBYTES],ah
	dec	cx
	jz	sw2
	call	get_byte
	mov	ah,al
	shr	ah,4
	and	al,0Fh
	or	[di],al
	or	[di+SM_ROWBYTES],ah
	inc	di
	loop	sw1
	dec	di
sw2:	mov	[di+1],cl
	mov	[di+SM_ROWBYTES+1],cl
	mov	[bp].WG_DATA._OFF,si
	pop	es
	pop	di
	pop	cx
	ret
ENDPROC	split_row

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_byte
;
; Gets the next byte of an image, split (see split_row).
;
; Inputs:
;	ES:SI -> the byte, BX = offset split
;
; Outputs:
;	AL = the byte, split, and SI -> the next one
;
; Modifies:
;	AL, SI
;
; Called by:
;	split_row
;
DEFPROC	get_byte
	lods	byte ptr es:[si]
	xlat
	not	[godd]
	cmp	[godd],0		; was it the 2nd of its value's bytes?
	jne	gb9			; no
	add	si,[gextra]
gb9:	ret
ENDPROC	get_byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_row
;
; Puts a row of an image's bits in the selected plane: each screen byte gets
; the previous and current bytes, shifted right.
;
; Inputs:
;	DS:SI -> the bits, ES:DI -> the first screen byte, CL = shift
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CH, DL
;
; Called by:
;	draw_bits
;
DEFPROC	put_row
	push	si
	push	di
	mov	ch,[gdst]
	mov	dl,[gfirst]		; DL = mask
	mov	bl,0			; BL = previous byte
pw1:	lodsb
	mov	ah,bl
	mov	bl,al
	shr	ax,cl			; AL = next screen byte
	cmp	ch,1			; the last one?
	jne	pw2			; no
	and	dl,[glast]
pw2:	call	[gop]
	inc	di
	mov	dl,0FFh
	dec	ch
	jnz	pw1
	pop	di
	pop	si
	ret
ENDPROC	put_row

PUT_OPS	dw	op_xor,op_pset,op_preset,op_or,op_and

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; op_xor, op_preset, op_pset, op_or, op_and
;
; The PUT_OPS functions, which combine the masked bits of a screen byte with
; an image byte, as PUT's actions do (see COMMAND's gfximg.asm).
;
; Inputs:
;	AL = image byte, DL = mask
;	ES:DI -> screen byte
;
; Outputs:
;	None
;
; Modifies:
;	AX, DL
;
; Called by:
;	fill_bits (op_pset), put_row (via gop)
;
DEFPROC	op_xor
	and	al,dl
	xor	es:[di],al
	ret
ENDPROC	op_xor

DEFPROC	op_preset
	not	al			; fall into op_pset
ENDPROC	op_preset

DEFPROC	op_pset
	mov	ah,es:[di]
	xor	al,ah
	and	al,dl
	xor	al,ah
	stosb
	dec	di
	ret
ENDPROC	op_pset

DEFPROC	op_or
	and	al,dl
	or	es:[di],al
	ret
ENDPROC	op_or

DEFPROC	op_and
	not	dl
	or	al,dl
	and	es:[di],al
	ret
ENDPROC	op_and

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; merge_row
;
; Merges row_buf's bits for each plane into a row of WG_DATA, the reverse of
; split_row, clearing any bits after its last pixel.
;
; Inputs:
;	SS:BP -> WGFX
;
; Outputs:
;	WG_DATA updated
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	draw_bits
;
DEFPROC	merge_row
	push	cx
	push	di
	push	es
	les	di,[bp].WG_DATA
	mov	si,offset row_buf
	mov	bx,offset merge
	mov	cl,[gsrc]
	mov	ch,0
mr1:	mov	ah,[si+SM_ROWBYTES]
	mov	al,[si]
	shr	al,4
	and	ah,0F0h
	or	al,ah
	xlat
	stosb
	dec	cx
	jz	mr2
	mov	ah,[si+SM_ROWBYTES]
	lodsb
	and	al,0Fh
	shl	ah,4
	or	al,ah
	xlat
	stosb
	loop	mr1
mr2:	mov	[bp].WG_DATA._OFF,di
	mov	cl,[bp].WG_X2.LB	; (the # of pixels, less 1)
	and	cl,3
	add	cl,cl
	mov	al,0C0h
	sar	al,cl
	and	es:[di-1],al
	pop	es
	pop	di
	pop	cx
	ret
ENDPROC	merge_row
	ASSUME	DS:DGROUP

CODE	ends

;
; The drawing functions are in a segment of their own, which GFX.DEF marks
; IOPL: with ring 3 programs, it runs at ring 2, where it can use the video
; ports while they're lent to its session, and programs call it through call
; gates (see ne_imp), each of which copies the parameter words that GFX.DEF
; gives its function onto the session's ring 2 stack.  Nothing here may call
; DOS, which ring 2 can't, and any pointer a program passes is used only to
; read, with the caller's RPL (ARPL), so that a program can't read ring 2's
; memory through it.
;
IOPL_TEXT segment word public 'CODE'

	ASSUME	CS:IOPL_TEXT, DS:DGROUP, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXFILL (void GfxFill(int x, int y, int w, int h, int color), ordinal 2)
;
; Fills a rectangle with a color, or whatever part of it is in the window.
; In a mode that VKD draws in, that's a WGF_FILL for the console's drawing
; entry (see WGFX), or for a request, if the console has no entry, or the entry
; sets carry (eg, we have to wait until the console has the screen).
;
; Inputs:
;	[BP+14] = x, [BP+12] = y, [BP+10] = w, [BP+8] = h, [BP+6] = color
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	GFXPLOT, GFXTEXT, programs (GFX import)
;
DEFPROC	GFXFILL,FAR
	push	bp
	mov	bp,sp
	push	si
	push	di
	push	ds
	push	es
	mov	ax,DGROUP
	mov	ds,ax
	call	get_win			; ES:SI -> the window
	mov	ax,[bp+12]
	mov	cx,[bp+8]
	mov	dx,es:[si].WIN_H
	call	clip			; AX = y, CX = height
	jle	gf9			; (none of it is in the window)
	push	cx
	xchg	di,ax			; DI = y
	mov	ax,[bp+14]
	mov	cx,[bp+10]
	mov	dx,es:[si].WIN_W
	call	clip			; AX = x, CX = width
	pop	dx			; DX = height
	jle	gf9
	push	dx
	add	ax,es:[si].WIN_X
	xchg	bx,ax			; BX = x on the screen
	add	cx,bx
	dec	cx			; CX = the last pixel's x
	cmp	[format],0		; does VKD draw in this mode?
	jge	gf5			; yes
	call	get_row			; DI = the first row's offset
	mov	si,cx			; SI = the last pixel's x
	mov	ah,[bp+6]
	pop	cx			; CX = height
	call	far ptr fill_rect
gf9:	lea	sp,[bp-8]
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	bp
	ret	10
;
; Push a WGFX, from its last field to its first.
;
gf5:	pop	dx
	add	dx,di
	dec	dx			; DX = the last row
	mov	ax,[bp+6]		; AX = color (which VKD masks)
	push	0			; WG_LEN (there's no data)
	push	ax			; WG_DATA
	push	ax
	push	ax			; WG_COLOR and WG_SKIP
	push	199			; WG_VY2
	push	639			; WG_VX2 (see scrn: it's clipped)
	push	0			; WG_VY1
	push	0			; WG_VX1
	push	dx			; WG_Y2
	push	cx			; WG_X2
	push	di			; WG_Y1
	push	bx			; WG_X1
	mov	al,[format]
	mov	ah,WGF_FILL
	push	ax			; WG_WIN and WG_FUNC
	mov	es,[vsel]
	mov	si,sp
	mov	cx,[entry]
	push	cx
	push	0
	mov	di,sp
	push	ss
	pop	ds			; DS:SI -> WGFX
	ASSUME	DS:NOTHING
	jcxz	gf6			; (there's no entry)
	call	dword ptr ss:[di]
	jnc	gf7
gf6:	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETCHAR
	mov	bx,STDOUT
	mov	cx,DRAW_GFX SHL 8
	int	21h
gf7:
	jmp	gf9
	ASSUME	DS:DGROUP
ENDPROC	GFXFILL

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXPLOT (void GfxPlot(int x, int y, int color), ordinal 10)
;
; Draws a pixel, if it's in the window.
;
; Inputs:
;	[BP+10] = x, [BP+8] = y, [BP+6] = color
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXPLOT,FAR
	push	bp
	mov	bp,sp
	push	word ptr [bp+10]	; x
	push	word ptr [bp+8]		; y
	push	1			; w
	push	1			; h
	push	word ptr [bp+6]		; color
	call	GFXFILL
	pop	bp
	ret	6
ENDPROC	GFXPLOT

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXCOLOR (void GfxColor(int color, int value), ordinal 11)
;
; Sets what one of the 16 colors looks like, in the modes with four planes, to
; one of an EGA's 64 values (bits 0-2 are blue, green, and red, and 3-5 are
; their lower intensities), until the mode is set again.  It affects the
; entire screen, whatever the session's window.
;
; Inputs:
;	[BP+8] = color, [BP+6] = value
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXCOLOR,FAR
	push	bp
	mov	bp,sp
	push	ds
	mov	ax,DGROUP
	mov	ds,ax
	test	[format],WGW_PLANES	; does the mode have four planes?
	jz	gc9			; no
	mov	dx,VGA_STATUS
	in	al,dx			; (the next output is an index)
	mov	dl,VGA_ATTR AND 0FFh
	mov	al,[bp+8]
	and	al,0Fh
	out	dx,al
	mov	al,[bp+6]
	out	dx,al
	mov	al,20h			; (display the screen again)
	out	dx,al
gc9:	pop	ds
	pop	bp
	ret	4
ENDPROC	GFXCOLOR

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_win
;
; Finds the session's window, or its screen if it has none.
;
; Inputs:
;	DS = DGROUP
;
; Outputs:
;	ES:SI -> WINDOW
;
; Modifies:
;	AX, SI, ES
;
; Called by:
;	GFXFILL, GFXPOINT, GFXTEXT
;
DEFPROC	get_win
	mov	si,[win]
	mov	ax,WINDATA
	test	si,si			; is there a window?
	jnz	gn9			; yes
	mov	si,offset DGROUP:scrn
	mov	ax,ds
gn9:	mov	es,ax
	ret
ENDPROC	get_win

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; clip
;
; Clips a span of columns or rows to the window's.
;
; Inputs:
;	AX = first one, CX = # of them, DX = # in the window
;
; Outputs:
;	AX = first one in the window, CX = # of them
;	Flags for JLE if there are none
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	GFXFILL
;
DEFPROC	clip
	test	ax,ax			; does it start before the window?
	jns	cp1			; no
	add	cx,ax			; yes, so skip that part
	sub	ax,ax
cp1:	sub	dx,ax			; DX = # from there to the edge
	cmp	cx,dx			; does it end past the edge?
	jle	cp2			; no
	mov	cx,dx
cp2:	test	cx,cx
	ret
ENDPROC	clip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_row
;
; Gets the offset of one of the window's rows in the console's video memory.
;
; Inputs:
;	DI = y, ES:SI -> WINDOW
;	DS = DGROUP
;
; Outputs:
;	DI = the row's offset (from the left edge of the screen), and ES = the
;	video memory selector
;
; Modifies:
;	DI, ES
;
; Called by:
;	GFXFILL, GFXPOINT, GFXTEXT
;
DEFPROC	get_row
	add	di,es:[si].WIN_Y
	imul	di,di,SM_ROWBYTES
	mov	es,[vsel]
	ret
ENDPROC	get_row

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXTEXT (void GfxText(int x, int y, char far *s, int fg, int bg),
; ordinal 3)
;
; Draws a string in the 8x8 font at x and y, in color fg on color bg (or on
; what's there, if bg is -1): the background is filled first, so that each
; glyph's rows need only the foreground's writes (two bytes per row, unless
; x is a multiple of 8, when the second byte's mask is empty).  Only glyphs
; that are entirely in the window are drawn, and none are in VKD's modes
; (where a program can write text to its console instead).
;
; Inputs:
;	[BP+16] = x, [BP+14] = y, [BP+10] = s, [BP+8] = fg, [BP+6] = bg
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXTEXT,FAR
	push	bp
	mov	bp,sp
	mov	ax,[bp+4]		; AX = the caller's CS
	arpl	word ptr [bp+12],ax	; (s gets the caller's RPL)
	push	si
	push	di
	push	ds
	push	es
	mov	ax,DGROUP
	mov	ds,ax
	cmp	[format],0		; does VKD draw in this mode?
	jge	gt0			; yes
	mov	ax,[bp+6]
	test	ax,ax			; any background?
	js	gt1			; no
	les	di,[bp+10]
	mov	cx,-1
	mov	al,0
	repne	scasb
	not	cx
	dec	cx
	shl	cx,3			; CX = width
	push	word ptr [bp+16]	; x
	push	word ptr [bp+14]	; y
	push	cx			; w
	mov	ax,8
	push	ax			; h
	push	word ptr [bp+6]		; color
	call	GFXFILL
	jmp	short gt1
gt0:	jmp	gt9
gt1:	call	get_win			; ES:SI -> the window
	mov	di,[bp+14]		; DI = y
	mov	ax,es:[si].WIN_H
	sub	ax,8			; AX = the last y with room for a glyph
	cmp	di,ax
	jg	gt9			; it's below that
	test	di,di			; or above the window?
	js	gt9			; yes
	mov	ax,es:[si].WIN_W
	sub	ax,8
	push	ax			; [BP-10] = the last x with room
	mov	ax,es:[si].WIN_X
	call	get_row			; DI = the row's offset
	add	ax,[bp+16]
	mov	cx,ax
	sar	ax,3
	add	di,ax			; DI -> the first glyph's top byte
	and	cl,7			; CL = the glyphs' shift
	mov	ah,[bp+8]
	call	far ptr set_color	; (and DX = VGA_GCIDX)
	lds	si,[bp+10]		; DS:SI -> the string
	ASSUME	DS:NOTHING
gt2:	lodsb
	test	al,al			; the end of the string?
	jz	gt9			; yes
	mov	bx,[bp+16]
	add	word ptr [bp+16],8	; (the next glyph's x)
	cmp	bx,[bp-10]		; past the right edge?
	jg	gt9			; yes
	test	bx,bx			; before the left edge?
	js	gt5			; yes
	push	ds
	push	si
	mov	ah,0
	mov	si,ax
	shl	si,3
	add	si,offset WINDATA:font
	mov	ax,WINDATA
	mov	ds,ax			; DS:SI -> the glyph
	mov	ch,8
	push	di
gt4:	lodsb
	mov	ah,al
	mov	al,0
	shr	ax,cl			; AH = first byte's bits, AL = next's
	mov	bl,al
	mov	al,GC_MASK
	call	set_reg
	or	es:[di],al
	mov	ah,bl
	call	set_reg
	or	es:[di+1],al		; (with no bits if the shift is zero)
	add	di,SM_ROWBYTES
	dec	ch
	jnz	gt4
	pop	di
	pop	si
	pop	ds
gt5:	inc	di
	jmp	gt2
gt9:	lea	sp,[bp-8]
	pop	es
	pop	ds
	ASSUME	DS:DGROUP
	pop	di
	pop	si
	pop	bp
	ret	12
ENDPROC	GFXTEXT

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_reg
;
; Sets a register, with a record of it (see vout).
;
; Inputs:
;	AL = index, AH = value, DX = index port
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	GFXPOINT, GFXTEXT
;
DEFPROC	set_reg
	call	far ptr vout
	ret
ENDPROC	set_reg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXPOINT (int GfxPoint(int x, int y), ordinal 7)
;
; Gets a pixel's color, from each of the four planes.
;
; Inputs:
;	[BP+8] = x, [BP+6] = y
;
; Outputs:
;	AX = color, or -1 if it's not in the window (or VKD draws in the mode)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXPOINT,FAR
	push	bp
	mov	bp,sp
	push	si
	push	di
	push	ds
	push	es
	mov	ax,DGROUP
	mov	ds,ax
	call	get_win			; ES:SI -> the window
	mov	bx,-1			; BX = color (if it's not there)
	mov	cx,[bp+8]		; CX = x
	mov	di,[bp+6]		; DI = y
	cmp	[format],0		; does VKD draw in this mode?
	jge	gp9			; yes
	cmp	cx,es:[si].WIN_W
	jae	gp9
	cmp	di,es:[si].WIN_H
	jae	gp9
	add	cx,es:[si].WIN_X
	call	get_row			; DI = the row's offset
	mov	ax,cx
	shr	ax,3
	add	di,ax			; ES:DI -> its byte in each plane
	call	far ptr set_regs	; (and DX = VGA_GCIDX)
	inc	bx
	and	cl,7
	mov	ch,80h
	shr	ch,cl			; CH = its bit
	mov	ax,(3 SHL 8) OR GC_READMAP
gp1:	call	set_reg
	add	bx,bx
	test	es:[di],ch		; is it set in this plane?
	jz	gp2			; no
	inc	bx
gp2:	dec	ah
	jns	gp1
gp9:	xchg	ax,bx
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	bp
	ret	4
ENDPROC	GFXPOINT

IOPL_TEXT ends

	end
