;
; BASIC-DOS Protected-Mode Stub
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The MZ stub for an NE program that runs only in protected mode (eg, SM.EXE,
; which imports GFX.DLL, so the NE loader stub can't load it): LINK builds
; it as OBJ\PMSTUB.EXE, which a module definition file names in its STUB
; statement.  In protected mode, BASIC-DOS loads the NE image and ignores the
; stub, and in real mode (or on any other DOS), the stub only says so.
; Without one, LINK4's MZ header asks for FFFFh paragraphs, which no DOS can
; give, so the program would fail with "Not enough memory".
;
	include	macros.inc
	DOSFUNC equ 1
	include	dosapi.inc

CODE	segment word public 'CODE'

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; Says that the program requires protected mode, and ends with exit code 1.
;
; Inputs:
;	None
;
; Outputs:
;	None (it ends the program)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (program entry)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	main
	push	cs
	pop	ds
	mov	dx,offset nopm
	mov	ah,DOS_TTY_PRINT
	int	21h			; print the message
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h			; and end with exit code 1
ENDPROC	main

nopm	db	"This program requires BASIC-DOS running in protected mode"
	db	13,10,'$'

CODE	ends

STACK	segment	stack
	dw	64 dup (?)
STACK	ends

	end	main
