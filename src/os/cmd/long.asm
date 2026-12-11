;
; BASIC-DOS Long Support Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<rtError>

;
; Every long operation that overflows (eg, &H7FFFFFFF + 1) is a runtime error
; ("Overflow"), which ON ERROR can trap; we don't use INTO, since detecting
; it directly is simpler than an exception signal (which FPU's errors need;
; see ctrlc).
;

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalAddLong
;
; Adds two longs; a sum that doesn't fit is an "Overflow" error (see ovError).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalAddLong,FAR
	ARGVAR	addA,dword
	ARGVAR	addB,dword
	ENTER
	mov	ax,[addB].LW
	add	[addA].LW,ax
	mov	ax,[addB].HW
	adc	[addA].HW,ax
	jo	ovError
	LEAVE
	ret	4
ENDPROC	evalAddLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalSubLong
;
; Subtracts the second long from the first; a difference that doesn't fit is an
; "Overflow" error (see ovError).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalSubLong,FAR
	ARGVAR	subA,dword
	ARGVAR	subB,dword
	ENTER
	mov	ax,[subB].LW
	sub	[subA].LW,ax
	mov	ax,[subB].HW
	sbb	[subA].HW,ax
	jo	ovError
	LEAVE
	ret	4
ENDPROC	evalSubLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ovError
;
; Raises an "Overflow" runtime error, for the long operations above and below
; (and forNext), which jump here with their frames still on the stack (rtError
; doesn't return).
;
; Inputs:
;	None
;
; Outputs:
;	None (does not return)
;
; Modifies:
;	Any
;
; Called by:
;	evalAddLong, evalDivLong, evalExpLong, evalMulLong, evalNegLong,
;	evalSubLong, forNext
;
DEFPROC	ovError
	mov	al,BERR_OVERFLOW
	jmp	rtError
ENDPROC	ovError

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalMulLong
;
; I now load mulA in SI:BX and mulB into AX:CX, convert them to positive
; values, multiply, and then negate the result if the signs differ; the
; previous approach seemed to work fine, but it's harder to optimize when
; both inputs have a magnitude of 16 bits or less, harder to detect overflow
; conditions, and less obvious that it works for all signed inputs.
;
; A magnitude of 80000000h is the one result that fits only if it's negative
; (eg, -20000h * 4000h, but not 20000h * 4000h); as an input, its magnitude
; is still correct, since abs(80000000h) is 80000000h unsigned.
;
; Example: -123123123 (F8A9 4A4D) * 91283123 (0570 DEB3)
;
;	a) load mulA (F8A9 4A4D) and negate: 0756 B5B3 (SI:BX)
;	b) load mulB: 0570 DEB3 (AX:CX)
;	c) multiply AX * BX (0570 * B5B3): 03DB FD50 (DX:AX)
;	d) multiply SI * CX (0756 * DEB3): 0661 B522 (DX:AX)
;	e) add B522 to FD50, resulting in B272
;	f) multiply BX * CX (B5B3 * DEB3): 9E10 4629 (DX:AX)
;	g) add B272 to 9E10, resulting in 5082 (with carry)
;	h) negate 5082 4629, resulting in AF7D B9D7
;
;			0756B5B3
;			0570DEB3
;		      x --------
;			16042119
;		       50B9CEB1
;		      66BDEFCA
;		     5F673A17
;		    00000000
;		   335EF7E5
;		  24B18C7F
;		 00000000
;		 ---------------
;		0027EDDE50824629
;		FFD81221AF7DB9D7 (negated)
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	EVAL_LONG, evalExpLong
;
DEFPROC	evalMulLong,FAR
	ARGVAR	mulA,dword
	ARGVAR	mulB,dword
	ENTER

	mov	bx,[mulA].LW
	mov	ax,[mulA].HW		; AX:BX = mulA

	cwd				; DX = 0 or -1
	xor	bx,dx
	xor	ax,dx			; flip all the bits in AX:BX (or not)
	sub	bx,dx
	sbb	ax,dx			; AX:BX = abs(mulA)
	xchg	si,ax			; SI:BX = abs(mulA)

	mov	cx,[mulB].LW
	mov	ax,[mulB].HW		; AX:CX = mulB

	cwd				; DX = 0 or -1
	xor	cx,dx
	xor	ax,dx			; flip all the bits in AX:CX (or not)
	sub	cx,dx
	sbb	ax,dx			; AX:CX = abs(mulB)

	sub	di,di			; clear overflow indicator
	mov	dx,si			; save SI
	or	si,ax			; are both SI and AX zero?
	jz	ml1			; yes, just need one multiply
	mov	si,dx			; restore SI

	test	si,si			; if both high words are non-zero
	jz	ml0			; signal overflow
	test	ax,ax			; (no impact if either one is zero)
	jz	ml0
	inc	di

ml0:	mul	bx
	xchg	si,ax			; SI = mulB.HW (AX) * mulA.LW (BX)
	or	di,dx			; any bits in DX triggers an overflow
	mul	cx
	add	si,ax			; SI += mulA.HW (AX) * mulB.LW (CX)
	adc	di,0			; any carry triggers an overflow
	or	di,dx			; any bits in DX triggers an overflow
ml1:	xchg	ax,bx
	mul	cx			; DX:AX = mulA.LW (AX) * mulB.LW (CX)
	add	dx,si			; DX += SI
	adc	di,0			; any carry triggers an overflow

	mov	cl,[mulA].HW.HB
	xor	cl,[mulB].HW.HB		; CL bit 7 set if the signs differ
	cmp	dx,8000h		; is the magnitude 80000000h or more?
	jb	ml5			; no
	jne	ml4			; yes, more
	test	ax,ax
	jnz	ml4			; yes, more
	test	cl,cl			; 80000000h fits only if negative
	js	ml5
ml4:	or	di,1			; flag it as overflow

ml5:	test	di,di			; overflow indicator set?
	jnz	ovError			; yes
	test	cl,cl			; signs differ?
	jns	ml7			; no
	neg 	dx
	neg	ax			; subtract DX:AX from 0 with carry
	sbb	dx,0
;
; Previous code, retained for reference.  Note that it fails to optimize the
; case where both high words are FFFFh (ie, sign-extensions of the low words),
; and makes no attempt to catch any of the many potentials for overflow.
;
; 	mov	cx,[mulA].HW		; a small optimization:
; 	or	cx,[mulB].HW		; if both numbers are >= 0 and < 65536
; 	jcxz	ml1			; then a single multiplication suffices
;
; 	mov	ax,[mulB].LW
; 	mul	[mulA].HW
; 	xchg	cx,ax			; CX = mulB.LW * mulA.HW
;
; 	mov	ax,[mulA].LW
; 	mul	[mulB].HW
; 	add	cx,ax			; CX = sum of cross product
;
; ml1:	mov	ax,[mulA].LW
; 	mul	[mulB].LW		; DX:AX = mulB.LW * mulA.LW
; 	add	dx,cx			; add cross product to upper word

ml7:	mov	[mulA].LW,ax
	mov	[mulA].HW,dx
	LEAVE
	ret	4
ENDPROC	evalMulLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalDivLong
;
; Divides the first long by the second (truncating the quotient); a zero
; divisor is a "Division by zero" error.  Its evalDivModLong entry, with
; AL = 1, returns the remainder instead (see evalModLong).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Adapted from sample code in "The Art of Assembly Language" by Randall Hyde
; and Stack Overflow (https://stackoverflow.com/questions/55429707/).
;
; Called by:
;	EVAL_LONG, evalModLong (via evalDivModLong)
;
DEFPROC	evalDivLong,FAR
	mov	al,0			; AL = 0 for quotient, 1 for remainder
	DEFLBL	evalDivModLong,near
	ARGVAR	divA,dword
	ARGVAR	divB,dword
	LOCVAR	bitCount,byte
	LOCVAR	resultType,byte

	ENTER
	mov	[bitCount],32
	mov	[resultType],al
	mov	bx,[divA].LW
	mov	ax,[divA].HW		; AX:BX = dividend

	cwd				; DX = 0 or -1
	xor	bx,dx
	xor	ax,dx			; flip all the bits in AX:BX (or not)
	sub	bx,dx
	sbb	ax,dx			; AX:BX = abs(dividend)

	xchg	si,ax			; SI:BX = abs(dividend), for now

	mov	cx,[divB].LW
	mov	ax,[divB].HW		; AX:CX = divisor

	cwd				; DX = 0 or -1
	xor	cx,dx
	xor	ax,dx			; flip all the bits in AX:CX (or not)
	sub	cx,dx
	sbb	ax,dx			; AX:CX = abs(divisor)

	xchg	cx,ax			; CX:AX = abs(divisor)
	xchg	bx,ax			; CX:BX = abs(divisor)
	mov	dx,si			; DX:AX = abs(dividend)

	sub	si,si
	sub	di,di			; SI:DI = remainder (initially zero)
	jcxz	dl4

dl1:	shl	ax,1			; shift SI:DI:DX:AX left 1 bit
	rcl	dx,1
	rcl	di,1
	rcl	si,1
	cmp	si,cx			; compare high words of rem, divisor
	ja	dl2
	jb	dl3
	cmp	di,bx			; compare low words
	jb	dl3
dl2:	sub	di,bx			; remainder = remainder - divisor
	sbb	si,cx
	inc	ax			; set low bit of AX
dl3:	dec	[bitCount]		; repeat
	jne	dl1
	jmp	short dl5
;
; We can use the DIV instruction, since the divisor is no more than 16 bits;
; we use two divides, if necessary, to avoid quotient overflow.  And since the
; remainder must be less than the divisor, it can't be more than 16 bits, too.
;
; This is also the only path that has to worry about divide-by-zero, since zero
; is a 16-bit divisor, so we check for it here: it's a runtime error (which ON
; ERROR can handle), not a divide error (which would end the program).
;
dl4:	test	bx,bx			; is the divisor zero?
	jz	dl10			; yes
	sub	cx,cx
	cmp	dx,bx			; can we avoid the first division?
	jb	dl4a			; yes
	xchg	cx,ax			; save low dividend
	xchg	ax,dx			; divide high dividend
	sub	dx,dx			; DX:AX is new dividend
	div	bx			; AX is high quotient
	xchg	ax,cx			; move to CX, restore low dividend
dl4a:	div	bx			; AX is low quotient
	mov	di,dx			; SI:DI = remainder
	mov	dx,cx			; DX:AX = quotient

dl5:	test	[divA].HW.HB,-1		; negate remainder if dividend neg
	jns	dl6
	neg 	si
	neg	di			; subtract SI:DI from 0 with carry
	sbb	si,0

dl6:	mov	cl,[divB].HW.HB		; negate quotient if signs opposite
	xor	cl,[divA].HW.HB
	jns	dl7
	neg 	dx
	neg	ax			; subtract DX:AX from 0 with carry
	sbb	dx,0

dl7:	cmp	[resultType],0
	je	dl8
	mov	[divA].LW,di		; return remainder
	mov	[divA].HW,si
	jmp	short dl9
;
; The only quotient that doesn't fit is a positive 80000000h (ie, &H80000000
; divided by -1), so it's an overflow if the signs agree (CL bit 7 is clear)
; and the quotient's sign bit is set.
;
dl8:	not	cl
	and	cl,dh			; positive 80000000h?
	js	dl11			; yes
	mov	[divA].LW,ax		; return quotient
	mov	[divA].HW,dx
dl9:	LEAVE
	ret	4
dl10:	mov	al,BERR_DIVZERO		; "Division by zero"
	jmp	rtError
dl11:	jmp	ovError
ENDPROC	evalDivLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalModLong
;
; Returns the remainder of dividing the first long by the second (see
; evalDivLong).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalModLong,FAR
	mov	al,1
	jmp	evalDivModLong
ENDPROC	evalModLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalExpLong
;
; This version of exponentiation supports only long base (expA) and power
; (expB) args, so we consider these cases:
;
; A power of 0 returns 1 (even for a base of 0), and a power of 1 returns the
; base.
;
; Bases of 0, 1, and -1 have simple results for any other power: 0 returns 0
; for a positive power, and "Division by zero" for a negative one; 1 returns
; 1; and -1 returns 1 for an even power and -1 for an odd one.
;
; Any other base returns 0 for a negative power (since 1/result truncates to
; 0), and "Overflow" for a power of 32 or more (since its magnitude is at least
; 2); otherwise, a base of 2 is shifted left, and any other base is multiplied
; by itself, either of which can overflow, too.
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalExpLong,FAR
	ARGVAR	expA,dword
	ARGVAR	expB,dword
	LOCVAR	loopCount,word
	ENTER
	mov	ax,[expB].LW
	mov	dx,[expB].HW		; DX:AX = power
	mov	cx,[expA].LW
	mov	bx,[expA].HW		; BX:CX = base
	test	dx,dx
	jnz	ex1
	cmp	ax,1			; power = 1?
	je	ex10			; yes, return base as-is
	inc	ax			; power = 0?
	jb	ex9			; yes, set return value to 1
	dec	ax			; undo previous power increment
;
; Check for bases 0, 1, and -1.
;
ex1:	test	bx,bx
	jnz	ex1a
	cmp	cx,1
	ja	ex2			; base is 2 or more
	je	ex10			; base is 1, return base as-is
	test	dx,dx			; base is 0, so is the power negative?
	jns	ex10			; no, return base as-is
	mov	al,BERR_DIVZERO		; "Division by zero"
	jmp	rtError
ex1a:	inc	bx
	jnz	ex2
	inc	cx			; BX was FFFFh, is CX FFFFh too?
	jnz	ex2			; no
	test	al,1			; base is -1, so is the power odd?
	jnz	ex10			; yes, return base (-1)
	inc	cx
	xchg	ax,cx
	cwd				; DX:AX = 1
	jmp	short ex9		; return DX:AX (1) when power is even
;
; Any other base: check the power's range, and then check for 2, which can be
; shifted instead of multiplied.
;
ex2:	test	dx,dx			; is the power negative?
	js	ex4			; yes, return 0
	jnz	ex11			; no, but it's 64K or more
	cmp	ax,32			; power >= 32?
	jae	ex11			; yes
	xchg	cx,ax			; CX = shift count
	dec	cx
	mov	ax,[expA].LW
	mov	dx,[expA].HW		; DX:AX = base
	test	dx,dx
	jnz	ex5
	cmp	ax,2
	jne	ex5
ex3:	shl	ax,1
	rcl	dx,1
	jo	ex11			; the shift changed the sign
	loop	ex3
	jmp	short ex9		; return shifted base

ex4:	sub	ax,ax
	cwd
	jmp	short ex9
;
; Worst case: repetitive multiplication (which reports any overflow).
;
ex5:	mov	[loopCount],cx
	push	dx
	push	ax
ex6:	push	[expA].HW
	push	[expA].LW
	push	cs
	call	near ptr evalMulLong
	dec	[loopCount]
	jnz	ex6
	pop	ax
	pop	dx

ex9:	mov	[expA].LW,ax
	mov	[expA].HW,dx
ex10:	LEAVE
	ret	4
ex11:	jmp	ovError
ENDPROC	evalExpLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalNegLong
;
; Negates a long; only -(&H80000000) is an "Overflow" error.
;
; Inputs:
;	1 32-bit arg on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX
;
; We subtract the arg from zero (rather than negating each word), so that
; the overflow flag is valid: only -(&H80000000) overflows.
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalNegLong,FAR
	ARGVAR	negA,dword
	ENTER
	sub	ax,ax
	neg	[negA].LW
	sbb	ax,[negA].HW
	mov	[negA].HW,ax
	jo	ng9
	LEAVE
	ret
ng9:	jmp	ovError
ENDPROC	evalNegLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalNotLong
;
; Returns the bitwise NOT of a long.
;
; Inputs:
;	1 32-bit arg on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	None
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalNotLong,FAR
	ARGVAR	notA,dword
	ENTER
	not 	[notA].HW
	not	[notA].LW
	LEAVE
	ret
ENDPROC	evalNotLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalImpLong
;
; Returns the bitwise IMP of two longs (NOT A OR B).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalImpLong,FAR
	ARGVAR	impA,dword
	ARGVAR	impB,dword
	ENTER
	mov	ax,[impB].LW
	not	[impA].LW
	or	[impA].LW,ax
	mov	ax,[impB].HW
	not	[impA].HW
	or	[impA].HW,ax
	LEAVE
	ret	4
ENDPROC	evalImpLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalEqvLong
;
; Returns the bitwise EQV of two longs (NOT (A XOR B)).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalEqvLong,FAR
	ARGVAR	eqvA,dword
	ARGVAR	eqvB,dword
	ENTER
	mov	ax,[eqvB].LW
	xor	[eqvA].LW,ax
	not	[eqvA].LW
	mov	ax,[eqvB].HW
	xor	[eqvA].HW,ax
	not	[eqvA].HW
	LEAVE
	ret	4
ENDPROC	evalEqvLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalXorLong
;
; Returns the bitwise XOR of two longs.
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalXorLong,FAR
	ARGVAR	xorA,dword
	ARGVAR	xorB,dword
	ENTER
	mov	ax,[xorB].LW
	xor	[xorA].LW,ax
	mov	ax,[xorB].HW
	xor	[xorA].HW,ax
	LEAVE
	ret	4
ENDPROC	evalXorLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalOrLong
;
; Returns the bitwise OR of two longs.
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalOrLong,FAR
	ARGVAR	orA,dword
	ARGVAR	orB,dword
	ENTER
	mov	ax,[orB].LW
	or	[orA].LW,ax
	mov	ax,[orB].HW
	or	[orA].HW,ax
	LEAVE
	ret	4
ENDPROC	evalOrLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalAndLong
;
; Returns the bitwise AND of two longs.
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalAndLong,FAR
	ARGVAR	andA,dword
	ARGVAR	andB,dword
	ENTER
	mov	ax,[andB].LW
	and	[andA].LW,ax
	mov	ax,[andB].HW
	and	[andA].HW,ax
	LEAVE
	ret	4
ENDPROC	evalAndLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalEQLong
;
; Compares two longs, returning -1 if they're equal, otherwise 0.  The other
; comparisons (eg, evalNELong) enter at evalRelLong with BX -> the code that
; tests their condition (eg, evalNE).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	EVAL_LONG, evalGELong (via evalGE, via evalRelLong),
;	evalGTLong (via evalGT, via evalRelLong),
;	evalLELong (via evalLE, via evalRelLong),
;	evalLTLong (via evalLT, via evalRelLong),
;	evalNELong (via evalNE, via evalRelLong)
;
DEFPROC	evalEQLong,FAR
	mov	bx,offset evalEQ
	DEFLBL	evalRelLong,near
	ARGVAR	eqA,dword
	ARGVAR	eqB,dword
	ENTER
	mov	cx,[eqA].LW
	mov	dx,[eqB].LW
	mov	ax,[eqA].HW
	cmp	ax,[eqB].HW
	jmp	bx

evalEQ:	jne	evalF
	cmp	cx,dx
	je	evalT
	jmp	short evalF
evalNE:	jne	evalT
	cmp	cx,dx
	jne	evalT
	jmp	short evalF
;
; When the high words are equal, the low words must be compared as unsigned.
;
evalLT:	jl	evalT
	jg	evalF
	cmp	cx,dx
	jb	evalT
	jmp	short evalF
evalGT:	jg	evalT
	jl	evalF
	cmp	cx,dx
	ja	evalT
	jmp	short evalF
evalLE:	jl	evalT
	jg	evalF
	cmp	cx,dx
	jbe	evalT
	jmp	short evalF
evalGE:	jg	evalT
	jl	evalF
	cmp	cx,dx
	jb	evalF

evalT:	mov	ax,-1
	jmp	short evalX

evalF:	sub	ax,ax
evalX:	cwd
	mov	[eqA].LW,ax
	mov	[eqA].HW,dx
	LEAVE
	ret	4
ENDPROC	evalEQLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalNELong
;
; Compares two longs, returning -1 if they're not equal, otherwise 0 (see
; evalEQLong).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalNELong,FAR
	mov	bx,offset evalNE
	jmp	evalRelLong
ENDPROC	evalNELong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalLTLong
;
; Compares two longs, returning -1 if the first is less than the second,
; otherwise 0 (see evalEQLong).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalLTLong,FAR
	mov	bx,offset evalLT
	jmp	evalRelLong
ENDPROC	evalLTLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalGTLong
;
; Compares two longs, returning -1 if the first is greater than the second,
; otherwise 0 (see evalEQLong).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalGTLong,FAR
	mov	bx,offset evalGT
	jmp	evalRelLong
ENDPROC	evalGTLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalLELong
;
; Compares two longs, returning -1 if the first is less than or equal to the
; second, otherwise 0 (see evalEQLong).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalLELong,FAR
	mov	bx,offset evalLE
	jmp	evalRelLong
ENDPROC	evalLELong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalGELong
;
; Compares two longs, returning -1 if the first is greater than or equal to the
; second, otherwise 0 (see evalEQLong).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalGELong,FAR
	mov	bx,offset evalGE
	jmp	evalRelLong
ENDPROC	evalGELong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalShlLong
;
; Shifts the first long left by the second (a count that's negative or 32 or
; more gives 0).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	EVAL_LONG, evalShrLong (via shl8, via shl9)
;
DEFPROC	evalShlLong,FAR
	ARGVAR	shlA,dword
	ARGVAR	shlB,dword
	ENTER
	mov	dx,[shlB].HW
	test	dx,dx
	jnz	shl8
	mov	cx,[shlB].LW
	cmp	cx,32
	jae	shl8
	mov	dx,[shlA].HW
	mov	ax,[shlA].LW
	jcxz	shl9			; a zero shift leaves the operand unchanged
shl1:	shl	ax,1
	rcl	dx,1
	loop	shl1
	jmp	short shl9
shl8:	sub	ax,ax
	cwd
shl9:	mov	[shlA].LW,ax
	mov	[shlA].HW,dx
	LEAVE
	ret	4
ENDPROC	evalShlLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evalShrLong
;
; Shifts the first long right (arithmetically) by the second (a count that's
; negative or 32 or more gives 0; see evalShlLong).
;
; Inputs:
;	2 32-bit args on stack (popped)
;
; Outputs:
;	1 32-bit result on stack (pushed)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	EVAL_LONG
;
DEFPROC	evalShrLong,FAR
	ARGVAR	shrA,dword
	ARGVAR	shrB,dword
	ENTER
	mov	dx,[shrB].HW
	test	dx,dx
	jnz	shl8
	mov	cx,[shrB].LW
	cmp	cx,32
	jae	shl8
	mov	dx,[shrA].HW
	mov	ax,[shrA].LW
	jcxz	shl9			; a zero shift leaves the operand unchanged
shr1:	sar	dx,1
	rcr	ax,1
	loop	shr1
	jmp	short shl9
ENDPROC	evalShrLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getErrorLevel
;
; To support the ERRORLEVEL "condition parameter" introduced in PC DOS 2.00,
; we have a predefined function named ERRORLEVEL that takes no parameters;
; parameter-less functions do not require (or even allow) parentheses.  This
; differs from the RND function, which does not require parentheses but DOES
; allow them, since it supports one optional parameter.
;
; While we would prefer to define ERRORLEVEL as a LONG, predefined variables
; exist in our shared code segment, which works well for constants but not for
; values that are unique to each instance of the command processor.
;
; Also, despite our nod to PC DOS 2.00 by using the same lengthy name, we will
; not be adopting the same unusual syntax.  In PC DOS, "ERRORLEVEL n" is a
; boolean expression that's true if "ERRORLEVEL >= n"; in BASIC-DOS, just use
; the latter.  PC DOS also permitted "NOT ERRORLEVEL n"; in BASIC-DOS, use
; "ERRORLEVEL < n", or "NOT (ERRORLEVEL >= n)" if you really want to use NOT.
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	pv7 (ERRORLEVEL)
;
DEFPROC	getErrorLevel,FAR
	RETVAR	retErrorLevel,dword
	ENTER
	mov	bx,ss:[PSP_HEAP]
	mov	al,ss:[bx].EXIT_CODE
	mov	ah,0
	cwd
	mov	[retErrorLevel].HW,dx
	mov	[retErrorLevel].LW,ax
	LEAVE
	RETURN
ENDPROC	getErrorLevel

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setErrorLevel
;
; Sets ERRORLEVEL to the low byte of the value of "END n" (see genEnd), and
; ends the program, by returning to genCode with the SP that the program's
; code started with (ERR_SP), rather than BP, which isn't the program's in
; a function block (or in a GOSUB's line, when a function block called it).
;
; Inputs:
;	32-bit value
;
; Outputs:
;	None (we return to genCode)
;
; Modifies:
;	AX, BX
;
; Called by:
;	genEnd (generated code)
;
DEFPROC	setErrorLevel,FAR
	mov	bx,sp
	mov	al,ss:[bx+4]		; AL = low byte of the value
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].EXIT_CODE,al
	mov	sp,ss:[bx].ERR_SP
	ret
ENDPROC	setErrorLevel

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setVarLong
;
; Sets a long variable, popping its arguments.  Its setVarRet entry returns to
; the far address in DX:CX (for setVarDouble).
;
; Inputs:
;	pointer to var data and then 32-bit value on the stack (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	genFor (generated code), genLet (generated code), genReadVars
;	(generated code), setVarDouble (via setVarRet)
;
DEFPROC	setVarLong,FAR
	pop	cx
	pop	dx			; DX:CX = return address
	pop	ax
	pop	bx			; BX:AX = 32-bit value
	pop	di
	pop	es			; ES:DI -> var data
	stosw
	xchg	ax,bx
	stosw
	DEFLBL	setVarRet,near
	push	dx			; ie, "JMP DX:CX"
	push	cx
	ret
ENDPROC	setVarLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setVarDouble
;
; Doubles are always passed by reference, so the value is a pointer to the
; double, which we copy to the var data.
;
; Inputs:
;	pointer to var data and then pointer to double on the stack (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genDefFn (generated code), genFor (generated code), genLet (generated
;	code), genReadVars (generated code)
;
DEFPROC	setVarDouble,FAR
	pop	cx
	pop	dx			; DX:CX = return address
	pop	si
	pop	ax			; AX:SI -> double
	pop	di
	pop	es			; ES:DI -> var data
	push	ds
	mov	ds,ax
	movsw
	movsw
	movsw
	movsw
	pop	ds
	jmp	setVarRet
ENDPROC	setVarDouble

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cvtLong (CINT)
;
; Returns its parameter, which genExpr has already converted to a long (by
; rounding, if it was a double), so CINT(x) is the same as assigning x to an
; integer variable.  Unlike MSBASIC, the result is 32-bit, not 16-bit.
;
; Inputs:
;	32-bit return value
;	32-bit value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, DX
;
; Called by:
;	pv4 (CINT)
;
DEFPROC	cvtLong,FAR
	RETVAR	retCvtL,dword
	ARGVAR	lCvtL,dword
	ENTER
	mov	ax,[lCvtL].LW
	mov	dx,[lCvtL].HW
	mov	[retCvtL].LW,ax
	mov	[retCvtL].HW,dx
	LEAVE
	RETURN
ENDPROC	cvtLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cvtDbl (CDBL and CSNG)
;
; Returns its parameter, which genExpr has already converted to a double
; (since all floating-point values are double-precision, CSNG is the same).
;
; Inputs:
;	far pointer to double result
;	far pointer to double (popped)
;
; Outputs:
;	double result updated
;
; Modifies:
;	CX, SI, DI, ES
;
; Called by:
;	pv4 (CDBL, CSNG)
;
DEFPROC	cvtDbl,FAR
	RETVAR	pCvtDRet,dword
	ARGVAR	pCvtD,dword
	ENTER
	push	ds
	lds	si,[pCvtD]
	les	di,[pCvtDRet]
	mov	cx,4
	rep	movsw
	pop	ds
	LEAVE
	RETURN
ENDPROC	cvtDbl

CODE	ENDS

	end
