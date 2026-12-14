;
; BASIC-DOS Session Manager Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The session manager (SM.EXE) draws in the VGA's mode 12h (640x480, 16
; colors, four planes), using the graphics controller's set/reset and bit
; mask registers, whose ports CPU$ lends to the session whose console has
; the screen in one of the EGA or VGA's graphics modes (see SETLDT_VIDEO).
; Its C definitions are in ..\SM\INC\SM.H.
;
VGA_GCIDX	equ	3CEh	; graphics controller index (data at 3CFh)
GC_SETRES	equ	00h	; set/reset (the color to write)
GC_ENABLE	equ	01h	; enable set/reset (for each plane)
GC_FUNC		equ	03h	; data rotate and function select
GC_MASK		equ	08h	; bit mask (the pixels to write)

SM_MODE		equ	12h	; the video mode
FNT_LEN		equ	2048	; an 8x8 font's length (256 glyphs of 8 lines)
SM_ROWBYTES	equ	80	; bytes per scan line (640 pixels)

;
; IOCTL_GETCHAR with CH = GETCELLS (a row that no context has) reads a VKD$
; console's cells in bulk (see get_cells), with CL = 0 for the cells that
; changed since the last read, or 1 for every cell, DX = the length of the
; buffer at DS:SI, and returns the cursor's position in DX.  The buffer gets
; a CELLS header, followed by a row of the console's columns at a time (two
; bytes per cell: the character, then its attributes), of which only the
; rectangle that changed is copied.  Positions include any border.
;
GETCELLS	equ	0FFh

CELLS		struc
CELLS_DIM	dw	?	; last column (LO) and row (HI) of the console
CELLS_TL	dw	?	; top left column and row of the changed cells
CELLS_BR	dw	?	; bottom right (left of CELLS_TL if none)
CELLS_KBD	dw	?	; 1 if the console has the keyboard, 0 if not
CELLS		ends

;
; IOCTL_SETKEYS with CL = SETKEYS_FOCUS gives a VKD$ console the keyboard
; without the screen (eg, "@2", session 2's console, while the session
; manager keeps the screen), or for the console on the screen, takes it
; back; so does the switch hotkey (SHIFT-TAB), before it switches consoles.
;
SETKEYS_FOCUS	equ	04h
