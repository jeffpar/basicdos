;
; BASIC-DOS Miscellaneous String Tests
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	DEFWORD	CR,13
	DEFWORD	LF,10
	DEFQUAD	PI,3.14159
	DEFQUAD	ONE,1.0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; PRINTF.COM's entry point: displays some simple PRINTF tests, followed by
; the powers of two (as %lu values) up to 2^31.
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	BASIC-DOS (runs the program)
;
        ASSUME  CS:DOS, DS:DOS, ES:DOS, SS:DOS

DEFPROC	main
;
; Start with some simple printf tests
;
	PRINTF	<"hello world!",13,10>
	PRINTF	<"CR is %d, LF is 0x%x",13,10>,CR,LF
;	mov	ax,offset ONE		; (doubles are passed by reference)
;	mov	bx,offset PI
;	PRINTF	<"ONE is %f, PI is %f",13,10>,ax,cs,bx,cs

	PRINTF	<"Powers of two...",13,10>
	mov	cx,1
	sub	dx,dx
m1:	PRINTF	<"%lu",13,10>,cx,dx
	shl	cx,1
	rcl	dx,1
	mov	ax,cx
	or	ax,dx
	jnz	m1
	ret
ENDPROC	main

;
; COMHEAP 0 means we don't need a heap, but BASIC-DOS will still allocate a
; minimum amount of heap space, because that's where our initial stack lives.
;
	COMHEAP	0		; COMHEAP (heap size) must be the last item

DOS	ends

	end
