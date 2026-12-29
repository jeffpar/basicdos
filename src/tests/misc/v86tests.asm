;
; BASIC-DOS V86 Machine Tests
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: V86 V86TESTS
;
; A real-mode program that checks, from inside a V86 machine (see V86.COM),
; that the machine works as real mode would: CLI, STI, PUSHF, and POPF (with
; the machine's own IF), INTs to its vectors (reflected, with IF clear in the
; handler) and their IRETs, INT3, a divide error, the upper half of a 32-bit
; register across a DOS call, PUSHF with the direction flag set, and a hook of
; INT 21h that passes calls on to the default handler, writes to a ROM,
; QRYMEM's first block, and SPRINTF's parameters.  It prints "V86TESTS
; passed", or "V86TESTS failed (n)" for test n (and exits with 1).
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	8086.inc
	include	dosapi.inc

INT_TEST	equ	60h	; (the first user vector)

CODE    SEGMENT

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; V86TESTS' entry point: runs each test in turn, incrementing testnum, and
; exits with code 0 after printing "V86TESTS passed", or with code 1 after
; printing "V86TESTS failed (n)".  Its div_op label marks the DIV that test
; 5 faults on, which div_err checks.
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
;	div_err (checks its div_op label), DOS (runs the program)
;
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	mov	dx,offset STARTING
	call	print
;
; 1: In V86 mode, the MSW says protected mode.  An 8086 or 80186 has no SMSW
; (to an 8086, 0Fh is POP CS), and it decrements SP before PUSH SP stores it.
;
	push	sp
	pop	ax
	cmp	ax,sp			; an 80286 or later?
	jne	fail			; no
	db	0Fh,01h,0E0h		; SMSW AX
	test	al,1			; PE?
	jz	fail
;
; 2: CLI, STI, PUSHF, and POPF use the machine's IF.
;
	inc	[testnum]
	pushf
	pop	ax
	test	ah,FL_INTS SHR 8	; on to begin with?
	jz	fail
	cli
	pushf
	pop	ax
	test	ah,FL_INTS SHR 8	; off after CLI?
	jnz	fail
	push	ax
	sti
	popf				; POPF turns it off again
	pushf
	pop	ax
	test	ah,FL_INTS SHR 8
	jnz	fail
	sti
	pushf
	pop	ax
	test	ah,FL_INTS SHR 8	; on after STI?
	jz	fail
;
; 3: An INT goes to the machine's vector, with IF clear, and IRET returns.
;
	inc	[testnum]
	mov	dx,offset count_int
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_TEST
	int	21h
	int	INT_TEST
	int	INT_TEST
	int	INT_TEST
	cmp	[count],3
	jne	fail
	cmp	[ints],0		; was IF clear in the handler?
	jne	fail
	pushf
	pop	ax
	test	ah,FL_INTS SHR 8	; and on again after the IRET?
	jz	fail
	jmp	short t4
;
; The failures are here, in the middle, so that every test can reach them.
;
fail:	mov	al,[testnum]
	add	al,'0'
	mov	[FAILNUM],al
	mov	dx,offset FAILED
	call	print
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
;
; 4: INT3 goes to vector 03h.
;
t4:
	inc	[testnum]
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_BP
	int	21h			; (DX -> count_int still)
	int	3
	cmp	[count],4
	jne	fail
;
; 5: A divide error goes to vector 00h, which returns past the DIV.
;
	inc	[testnum]
	mov	dx,offset div_err
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DV
	int	21h
	mov	bl,0
	mov	ax,1
	DEFLBL	div_op,near
	div	bl
	cmp	[count],5
	jne	fail
;
; 6: The upper half of a 32-bit register survives a DOS call.
;
	inc	[testnum]
	db	66h,0BBh		; MOV EBX,12345678h
	dd	12345678h
	mov	ah,DOS_MSC_GETVER
	int	21h
	db	66h,0C1h,0EBh,10h	; SHR EBX,16
	cmp	bx,1234h
	jne	fail
;
; 7: An instruction that CPU does for the machine (eg, PUSHF) works with the
; direction flag set (which would otherwise loop here, or worse).
;
	inc	[testnum]
	std
	pushf
	cld
	pop	ax
	test	ah,FL_DOWN SHR 8	; was DF in the FLAGS?
	jz	f7			; no
;
; 8: A hook of INT 21h can pass calls on to the previous handler (which
; exits the machine at its HLT), and gets their results.
;
	inc	[testnum]
	mov	ah,DOS_MSC_GETVER
	int	21h
	push	ax			; the version
	mov	ax,(DOS_MSC_GETVEC SHL 8) OR INT_DOSFUNC
	int	21h
	mov	[prev21]._OFF,bx
	mov	[prev21]._SEG,es
	mov	dx,offset hook21
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSFUNC
	int	21h
	mov	ah,DOS_MSC_GETVER
	int	21h			; (through the hook)
	pop	cx
	cmp	ax,cx			; the same version?
	jne	f7
	cmp	[count],6		; and the hook saw it?
	jne	f7
	push	ds
	lds	dx,[prev21]
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSFUNC
	int	21h			; (through the hook, too)
	pop	ds
	cmp	[count],7
	je	t9
f7:	jmp	fail
;
; 9: A write to a ROM does nothing (even one that crosses into the next page),
; an XCHG with one reads it, and neither changes IF or TF; QRYMEM finds the
; machine's first block, when any type will do (DL = 0); and SPRINTF gets all
; of a long's parameters when its format has a comma (as MEM's and DIR's do).
;
t9:	inc	[testnum]
	mov	ax,0F000h
	mov	es,ax
	mov	bx,0FFFh		; ES:BX -> last byte of a page
	mov	ax,es:[bx]
	mov	dx,ax
	not	dx
	mov	es:[bx],dx
	cmp	ax,es:[bx]		; unchanged?
	jne	f7			; no
	inc	bx
	mov	ax,es:[bx]
	mov	dx,ax
	not	dx
	xchg	dx,es:[bx]
	cmp	dx,ax			; did it read the ROM?
	jne	f7			; no
	cmp	ax,es:[bx]		; unchanged?
	jne	f7			; no
	pushf
	pop	ax
	and	ah,(FL_INTS OR FL_TRAP) SHR 8
	cmp	ah,FL_INTS SHR 8
	jne	f7
	sub	cx,cx
	mov	dl,cl
	DOSUTIL	QRYMEM
	jc	f7
	push	ds
	pop	es
	mov	ax,16
	push	ax			; 1,048,577 (high word first)
	mov	ax,1
	push	ax
	mov	bx,offset t9f		; DS:BX -> the format, after the INT
	mov	di,PSP_DTA		; ES:DI -> the buffer
	mov	cx,32
	DOSUTIL	SPRINTF			; (AL = 1, which it must ignore)
t9f:	db	"%10,ld",0
	add	sp,4
	cmp	word ptr ds:[PSP_DTA+8],'77'	; did it get both words?
	jne	f7				; no
	mov	dx,offset PASSED
	call	print
	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; print
;
; Prints a string with DOS_TTY_PRINT.
;
; Inputs:
;	DX -> "$"-terminated string
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	print
	mov	ah,DOS_TTY_PRINT
	int	21h
	ret
ENDPROC	print
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; count_int
;
; Counts an interrupt, and records whether IF was on.
;
; Inputs:
;	None
;
; Outputs:
;	count incremented, FL_INTS (shifted) ORed into ints
;
; Modifies:
;	None
;
; Called by:
;	main (installs it for INT_TEST and INT_BP)
;
DEFPROC	count_int
	push	ax
	pushf
	pop	ax
	and	ah,FL_INTS SHR 8
	or	cs:[ints],ah
	inc	cs:[count]
	pop	ax
	iret
ENDPROC	count_int
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; div_err
;
; Counts the divide error, and returns past the DIV (2 bytes); if the error
; isn't at div_op, it just returns (so test 5 fails).
;
; Inputs:
;	None
;
; Outputs:
;	count incremented (if the error is at div_op)
;
; Modifies:
;	None
;
; Called by:
;	main (installs it for INT_DV)
;
DEFPROC	div_err
	push	bp
	mov	bp,sp
	cmp	word ptr [bp+2],offset div_op	; at the DIV?
	jne	de9				; no (so test 5 fails)
	add	word ptr [bp+2],2
	inc	cs:[count]
de9:	pop	bp
	iret
ENDPROC	div_err
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hook21
;
; Counts a DOS call, and passes it on to prev21.
;
; Inputs:
;	Any DOS call's registers
;
; Outputs:
;	The DOS call's results
;
; Modifies:
;	What the DOS call modifies
;
; Called by:
;	main (installs it for INT_DOSFUNC)
;
DEFPROC	hook21
	inc	cs:[count]
	jmp	dword ptr cs:[prev21]
ENDPROC	hook21

	DEFBYTE	testnum,1
	DEFBYTE	count,0
	DEFBYTE	ints,0
	DEFLONG	prev21,0
	DEFSTR	STARTING,<"V86TESTS starting",13,10,"$">
	DEFSTR	PASSED,<"V86TESTS passed",13,10,"$">
	DEFSTR	FAILED,<"V86TESTS failed (">
	DEFSTR	FAILNUM,<"0)",13,10,"$">

	COMHEAP	0		; COMHEAP (heap size) must be the last item

CODE	ENDS

	end	main
