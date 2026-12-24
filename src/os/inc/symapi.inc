;
; BASIC-DOS Debugger Notification Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; DOS tells a debugger about what it loads with INT_SYM, which is the vector
; of WDEB386's real-mode interface, as are SYMN_FREE and SYMN_SEG's numbers
; (its D386_Unlink_Sym and D386_Load_Segment):
;
;	SYMN_FILE when it opens the file of a program, a library, or a
;	driver (DS:DX -> the path it uses), whose symbol file has the same
;	name; sysinit also names the kernel's file, and BASDEV's, once every
;	DEVICE= driver is loaded, since a debugger is one of those.
;
;	SYMN_SEG when it knows where part of that file is, with DS = what
;	owns it (a program's PSP, which is the current one; a library's
;	record; a driver's own block; the kernel's data), and AL = SYMT_*:
;
;	SYMT_SEG for each segment of an NE program or library, with DX =
;	its number and CX = its selector.
;
;	SYMT_DEV for each driver in BASDEV, whose file has every driver's
;	symbols, so the driver's name says which are its: CX = its segment
;	(or selector), and DX = the segment of what follows it (which is
;	all that limits it in real mode).  DOS follows the last one, so DX
;	is DS then, and the file's other drivers aren't in memory.
;
;	SYMT_IMAGE once for every program, with CX = the segment (or
;	selector) of its entry point, and for the kernel or a driver, with
;	CX = the segment of its image.
;
;	SYMT_FLAT for each object of an LE program, with SS:DI -> SYMPARMS
;	(which is in sym.inc, since few of the modules that issue these
;	need it).
;
;	SYMN_FREE when it frees an owner's memory (BX), as it does when a
;	program ends or can't be loaded, or a library's last program ends.
;
; The handler preserves every register, and it can call DOS (see load_program)
; and allocate memory that the owner owns (a program's is free by then),
; which DOS frees after SYMN_FREE; with no debugger, the vector is DOS's (an
; IRET).
;
INT_SYM		equ	68h
SYMN_FREE	equ	4Eh
SYMN_SEG	equ	50h
SYMN_FILE	equ	70h
SYMT_SEG	equ	00h
SYMT_DEV	equ	10h
SYMT_IMAGE	equ	20h
SYMT_FLAT	equ	80h
