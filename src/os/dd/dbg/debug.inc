;
; BASIC-DOS Loadable Serial Debugger Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; What dbginit.asm and dbgr3.asm, the modules of DEBUG.COM that a driver
; doesn't keep, both need to know: the sizes of program mode's buffers,
; which are in the heap that dbgr3.asm's COMDATA asks for (see COMHEAP).
;
SEC_BYTES	equ	512	; bytes per sector (see com_rd)
INP_BYTES	equ	128	; bytes per line buffer (see com_line)
