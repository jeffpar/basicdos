;
; BASIC-DOS Assertion Test
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Run ASSERT (in TESTS\MISC) to fake an assertion failure.  This program is
; always assembled as a DEBUG binary (even in FINAL builds), so its ASSERT
; always executes an INT 3: DEBUG.COM (as a driver, or with ASSERT as its
; program) stops there, displaying "Assertion failure", and G resumes it;
; otherwise, a DEBUG BASIC-DOS prints "Assertion failure at ssss:oooo" and
; ends the program (exit code 255), and a FINAL BASIC-DOS ignores it.  If it
; resumes, it exits with code 0.  Its DPRINTF message goes to the DEBUG.COM
; driver's port (DEBUG$), if installed.
;
	IFNDEF	DEBUG
DEBUG	equ	1
	ENDIF
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	dosapi.inc

CODE	segment
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE
	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; ASSERT's entry point: fakes an assertion failure (an ASSERT whose condition
; always fails), and exits with code 0 if it resumes.
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (runs the program)
;
DEFPROC	main
	DPRINTF	<"Faking an assertion failure",13,10>
;
; CMP AX,AX always sets ZF, so asserting NZ always fails.
;
	ASSERT	NZ,<cmp ax,ax>
	PRINTF	<"ASSERT done",13,10>
	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
ENDPROC	main

	COMHEAP	0		; COMHEAP (heap size) must be the last item

CODE	ends
	end	main
