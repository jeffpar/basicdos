;
; BASIC-DOS Debugger Notification Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; DOS tells a debugger about the programs it loads with INT_SYM, which is the
; vector of WDEB386's real-mode interface, as are SYMN_FREE and SYMN_SEG's
; numbers (its D386_Unlink_Sym and D386_Load_Segment): SYMN_FILE when it has
; opened a program's file (DS:DX -> the path it used), SYMN_SEG when it knows
; where the program is (DS = its PSP, which is the current one), and SYMN_FREE
; when it frees a PSP's memory (BX), as it does when a program ends, or can't
; be loaded.  SYMN_SEG's type is SYMT_IMAGE once for every program, with CX =
; the segment (or selector) of its entry point, and before that, SYMT_FLAT for
; each object of an LE program, with SS:DI -> SYMPARMS (which is in sym.inc,
; since few of the modules that issue these need it).  The handler preserves
; every register, and it can call DOS (see load_program), and allocate memory
; that the PSP owns, which is free by then, and which DOS frees after
; SYMN_FREE; with no debugger, the vector is DOS's (an IRET).
;
INT_SYM		equ	68h
SYMN_FREE	equ	4Eh
SYMN_SEG	equ	50h
SYMN_FILE	equ	70h
SYMT_IMAGE	equ	20h
SYMT_FLAT	equ	80h
