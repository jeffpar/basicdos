;
; BASIC-DOS Primes Demo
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

;
; LINK4 builds PRIMES.EXE as an NE program (see PRIMES.DEF), whose segments
; are code only if their class is 'CODE', and which needs an automatic data
; segment (DGROUP), so DGROUP holds the stack.  Neither changes the MS-DOS
; program that LINK builds, which is PRIMES.EXE's stub.
;
CODE    SEGMENT PUBLIC 'CODE'

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; PRIMES' entry point: installs a CTRL-C handler (ctrlc), then displays the
; primes below 10000, five per line, followed by their total.
;
; Inputs:
;	DS = ES = PSP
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
        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:STACK
DEFPROC	main

	LOCVAR	nPrimes,word
	LOCVAR	maxDivisor,word
	LOCVAR	maxSquared,word
	LOCVAR	advSquared,word
	ENTER

	mov	ax,CODE
	mov	ds,ax
	mov	es,ax
	ASSUME	DS:CODE, ES:CODE

	mov	ax,(DOS_MSC_SETVEC SHL 8) + INT_DOSCTRLC
	mov	dx,offset ctrlc
	int	21h
;
; For each number, we test all the (odd) divisors up to the square root of
; the number, and if none divide it perfectly, then the number must be prime.
;
; Since we're working through the dividends incrementally, we can simply
; increment maxDivisor whenever the next dividend reaches the square of
; maxDivisor (maxSquared) and then advance maxSquared to next square by adding
; the next odd number (since square numbers are separated by sequential odd
; numbers).
;
	mov	bx,2		; BX = first dividend
	mov	[maxDivisor],bx
	mov	[maxSquared],4	; current square of maxDivisor
	mov	[advSquared],5	; next odd amount to advance maxSquared by

	sub	si,si		; SI = # of primes this line
	mov	[nPrimes],0

m1:	mov	cx,3		; CX = first (odd) divisor
m2:	cmp	cx,[maxDivisor]	; is divisor too large now?
	jae	m3		; yes, must be prime
	mov	ax,bx
	sub	dx,dx
	div	cx		; AX = quotient, DX = remainder
	test	dx,dx
	jz	m4		; no remainder, so AX is not a prime
	add	cx,2
	jmp	m2		; try next (odd) divisor

m3:	PRINTF	<"%7u">,bx
	inc	[nPrimes]
	inc	si
	cmp	si,5
	jb	m4
	PRINTF	<13,10>
	sub	si,si

m4:	inc	bx		; BX = next dividend
	or	bx,1		; bump it to odd if it isn't odd already
	cmp	bx,10000
	jae	m9

m5:	cmp	bx,[maxSquared]	; dividend below square of max divisor?
	jb	m1		; yes
	inc	[maxDivisor]
	mov	ax,[advSquared]
	add	[maxSquared],ax	; this wraps around, but so does the dividend
	add	ax,2
	mov	[advSquared],ax
	jmp	m1

m9:	PRINTF	<13,10,"total primes < 10000: %d",13,10>,nPrimes
	LEAVE
	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ctrlc
;
; PRIMES' CTRL-C handler: returns with carry set, so DOS ends the program
; (in MAXDEBUG builds, it first displays a message).
;
; Inputs:
;	None
;
; Outputs:
;	Carry set (to end the program)
;
; Modifies:
;	AX (in MAXDEBUG builds only)
;
; Called by:
;	main (installs it as the INT 23h handler)
;
DEFPROC	ctrlc,FAR
	IFDEF MAXDEBUG
	PRINTF	<"CTRL-C detected, aborting...",13,10>
	ENDIF
	stc
	ret
ENDPROC	ctrlc

CODE	ENDS

STACK	SEGMENT	STACK
	dw	512 dup (?)
STACK	ENDS

DGROUP	GROUP	STACK

	end	main
