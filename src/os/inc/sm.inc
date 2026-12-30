;
; BASIC-DOS Graphics Library (and Window) Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; GFX.DLL draws in the VGA's mode 12h (640x480, 16 colors, four planes), or
; the EGA's mode 10h (640x350) if there's no VGA, using the graphics
; controller's set/reset and bit mask registers, whose ports CPU$ lends to the
; session whose console has the screen in one of the EGA or VGA's graphics
; modes (see SETLDT_VIDEO).  "The session manager" below is the program that
; opens its windows (as SM.EXE did, until it became a text-mode program).
;
VGA_GCIDX	equ	3CEh	; graphics controller index (data at 3CFh)
GC_SETRES	equ	00h	; set/reset (the color to write)
GC_ENABLE	equ	01h	; enable set/reset (for each plane)
GC_COMPARE	equ	02h	; color to compare (in read mode 1)
GC_FUNC		equ	03h	; data rotate and function select
GC_READMAP	equ	04h	; read map select (the plane to read)
GC_MODE		equ	05h	; read and write modes
GC_READ1	equ	08h	; (its bit for read mode 1)
GC_MASK		equ	08h	; bit mask (the pixels to write)
VGA_SEQIDX	equ	3C4h	; sequencer index (data at 3C5h)
SEQ_MAP		equ	02h	; map mask (the planes to write)
VGA_ATTR	equ	3C0h	; attribute controller index and data
VGA_STATUS	equ	3DAh	; status (reading it makes VGA_ATTR an index)

SM_MODE		equ	12h	; the video mode
SM_EGAMODE	equ	10h	; the EGA's (640x350, with more than 64K)
VGA_SEG		equ	0A000h	; its memory (and its selector, at ring 0)
FNT_LEN		equ	2048	; an 8x8 font's length (256 glyphs of 8 lines)
SM_ROWBYTES	equ	80	; bytes per scan line (640 pixels)

;
; GFX.DLL's windows, which every session shares: a session draws in the one
; that its console is attached to (see SETKEYS_WINDOW), or in window 0, which
; is the whole screen.
;
WINDOW		struc
WIN_USED	db	?	; nonzero if in use (see GFXOPEN)
WIN_RES		db	?
WIN_X		dw	?	; left column of pixels (a multiple of 8)
WIN_Y		dw	?	; top row
WIN_W		dw	?	; width
WIN_H		dw	?	; height
WIN_VIEW	dw	?	; the console's column (LO) and row (HI) at its
				; top left (see GFXDRAW)
WIN_DIM		dw	?	; that console's last column and row
WIN_CUR		dw	?	; and its cursor's position (-1 if hidden)
WINDOW		ends
MAX_WINDOWS	equ	9	; (including window 0)

;
; IOCTL_SETKEYS with CL = SETKEYS_FOCUS gives a VKD$ console the keyboard
; without the screen (eg, "@2", session 2's console, while the session
; manager keeps the screen), or for the console on the screen, takes it
; back; so does the switch hotkey (SHIFT-TAB), before it switches consoles.
;
SETKEYS_FOCUS	equ	04h

;
; IOCTL_SETKEYS with CL = SETKEYS_WINDOW attaches a VKD$ console to window CH
; of GFX.DLL's (see GFXOPEN) on the session manager's screen (or detaches it,
; if CH is 0), for session DX: that session shares the video ports (see
; SETLDT_SHARE), and the console's video memory selector (see IOCTL_GETMODE)
; is the VGA's memory, while the session that makes the request keeps the
; screen in SM_MODE.
;
; If CH includes WINDOW_TEXT, VKD$ draws the console's text in the window
; instead, by calling GFX.DLL's GFXDRAW, at DS:SI, whenever the text changes
; (see draw_window), until the session that made the request detaches it,
; changes modes, or ends (GFXATTACH makes this request).
;
; With CH = GETWINDOW, it returns DL = the window # that the console is
; attached to (with any WINDOW_TEXT, which stays set by itself after such a
; console is detached; see WGFX), or 0, and DH = 1 if the console has the
; keyboard, instead.
;
; VKD$ fails all of these requests unless it's built with ENABLE_WINDOWS (see
; vkddev.inc), since only a graphical session manager needs them.
;
SETKEYS_WINDOW	equ	08h
WINDOW_TEXT	equ	80h
GETWINDOW	equ	0FFh

;
; What VKD$ passes to GFXDRAW, at SS:BP: the console's cells (characters and
; attributes, as in the CGA's memory), and those that changed.  Positions are
; a column (LO) and row (HI), and include any border.
;
WDRAW		struc
WD_WIN		db	?	; window # (with WINDOW_TEXT; see WGFX)
WD_CURHI	db	?	; high byte of the cursor's type
WD_TL		dw	?	; top left of the cells that changed
WD_BR		dw	?	; bottom right (left of WD_TL if none)
WD_CUR		dw	?	; the cursor's position
WD_DIM		dw	?	; last column and row
WD_COLS		dw	?	; # of cells per row of memory
WD_CELLS	dd	?	; -> the console's top left cell
WD_SCROLL	dw	?	; # of lines that it all scrolled up (LO) first
				; (more than it has if the rest are unknown)
WDRAW		ends
WDCUR_OFF	equ	20h	; WD_CURHI bit: the cursor is hidden
WDGFX		equ	40h	; WD_CURHI bit: the console is in mode 4 or 5
WDGFX_NEW	equ	40h	; attributes bit: a cell to draw (see WGFX)

;
; A console attached to a window for its text can also use the CGA's 320x200
; modes there (4 and 5).  WGFX_COLOR through WGFX_COLOR+3 stand for its four
; colors, but on the screen, those are 8-11 in an odd window, or 12-15 in an
; even one (ie, WGFX_COLOR XOR WGFX_ODD or WGFX_EVEN), so that two windows can
; have different palettes (see win_colors in the VKD driver), and text in
; colors 0-7 is never affected; planes 0 and 1 have the CGA's 2 bits per
; pixel, and planes 2 and 3 never change.  The console's text
; is still in its text page, but once GFXDRAW draws a cell, it clears the
; cell's WDGFX_NEW, so that nothing draws the cell over later graphics.
;
; Programs draw with IOCTL_GETCHAR, with CH = DRAW_GFX and DS:SI -> WGFX,
; which VKD$ passes to GFXDRAW (with AH = WINDOW_GFX).  Coordinates are the
; mode's.  For GET and PUT, WG_DATA is an image, as PUT expects it: rows of
; bytes, each having 4 pixels, in 16-bit values that are WG_SKIP (2 or 4)
; bytes apart (always 2 for WGF_GET).
;
; IOCTL_GETMODE with CL = 4 returns a console's far entry for drawing, which
; is faster: it takes DS:SI -> WGFX, too, and it's a call gate to VKD$ for
; such a console (see gfx_gate), or code that draws in the video memory of a
; console that has its own (see gfx_far), which also has a function WGFX_ROW
; bytes in that returns the offset of row DX there.  In real mode, that memory
; is a buffer while the console is hidden, so that function also returns its
; segment in ES, and one WGFX_MEM bytes in returns the segment where the
; console's memory (ie, its page, in a text mode) is now, for a program that
; reads or writes it (eg, PEEK and POKE), which it must do before turning
; interrupts back on, since SHIFT-TAB can move it.
;
; A console in one of the EGA or VGA's graphics modes has an entry, too, for
; colors 0-15 (or 0-255, in mode 13h) and that mode's pixels.  Its images have
; a byte for each pixel in mode 13h; in the other modes, each row is a row of
; bits for plane 0, and then for planes 1-3.  WGF_SCAN gets a row of bits,
; each set if its pixel is WG_COLOR, for WG_LEN * 8 pixels of row WG_Y1.
;
; While such a console isn't attached to a window, or the window is hidden
; (eg, by SHIFT-TAB), GFXDRAW draws its text and graphics in a buffer instead,
; for a window # of 0 (with WINDOW_TEXT): one bit per pixel for plane 0
; (GBUF_PLANE bytes), and then plane 1.  VKD$ has GFXDRAW copy the window to
; the buffer before that (WGF_SAVE), and the reverse when the console has a
; window again (WGF_LOAD).  Programs wait only if the session that asked for
; WINDOW_TEXT has ended (see gfx_request).
;
DRAW_GFX	equ	0FFh
WINDOW_GFX	equ	01h
WGFX_COLOR	equ	04h
WGFX_ODD	equ	0Ch	; (WGFX_COLOR XOR WGFX_ODD is 08h,
WGFX_EVEN	equ	08h	; and WGFX_COLOR XOR WGFX_EVEN is 0Ch)
WGFX_ROW	equ	5	; (room for a 5-byte far jump before each)
WGFX_MEM	equ	10
GBUF_ROW	equ	40	; bytes per row of the buffer (320/8)
GBUF_PLANE	equ	8000	; bytes per plane (GBUF_ROW*200)
GBUF_LEN	equ	16002	; both planes, and a word, since draw_bits can
				; read a byte past the last row

WGFX		struc
WG_WIN		db	?	; window # (VKD$ sets this), or WGW_* bits for
				; a console that has the screen
WG_FUNC		db	?	; WGF_* function
WG_X1		dw	?	; the line's ends, or the rectangle's corners
WG_Y1		dw	?
WG_X2		dw	?
WG_Y2		dw	?
WG_VX1		dw	?	; and the rectangle to clip it to (GET and PUT
WG_VY1		dw	?	; do nothing if they'd be clipped)
WG_VX2		dw	?
WG_VY2		dw	?
WG_COLOR	db	?	; (except GET and PUT)
WG_SKIP		db	?
WG_DATA		dd	?	; (except WGF_LINE and WGF_FILL)
WG_LEN		dw	?	; size of WG_DATA (0 if none)
WGFX		ends

WGF_LINE	equ	0
WGF_FILL	equ	1
WGF_POINTS	equ	2	; WG_DATA = the x and y (words) of each point
WGF_GET		equ	3
WGF_PUT		equ	4	; plus PUT's action (see PUT_OPS): XOR, PSET,
WGF_LAST	equ	8	; PRESET, OR, or AND
WGF_SAVE	equ	9	; copy the window to the buffer (VKD$ only)
WGF_SCAN	equ	9	; or without a window (and only in the EGA and
				; VGA's modes), get a row of bits
WGF_LOAD	equ	10	; or the buffer to the window (VKD$ only)

;
; WG_WIN's bits for a console that has the screen: the mode's format, which is
; 0 in modes 4 and 5, WGW_BIT in mode 6, WGW_BIT + WGW_PLANES in modes 0Eh,
; 10h, and 12h (plus WGW_HALF in mode 0Dh), and WGW_BYTE in mode 13h.
;
WGW_BIT		equ	01h	; 1 bit per pixel (in each plane)
WGW_PLANES	equ	02h	; 4 planes
WGW_HALF	equ	04h	; with 40 bytes per row instead of 80
WGW_BYTE	equ	08h	; 8 bits per pixel, with 320 bytes per row
WGW_EGA		equ	0Eh	; (any of those three)
WGW_PAT		equ	80h	; WG_COLOR is a byte of pixels to repeat
				; (WGF_FILL in modes 4-6 only)

;
; GFXDRAW calls INT 10h with AH = VIDEO_WINDOW, and the rectangle of pixels
; that it's about to draw on (CX, DX = top left x and y, SI, DI = bottom
; right), so that MOUSE hides a pointer that's there; VKD$ then calls GFXDRAW
; again, with the same BP, to draw (see ddvkd_vid).  AX, BX, CX, DX, SI, and
; DI aren't preserved.
;
VIDEO_WINDOW	equ	0DFh
