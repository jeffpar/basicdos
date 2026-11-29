;
; BASIC-DOS Library Functions (for testing outside of BASIC-DOS)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	8086.inc	; needed for FL_CARRY, etc
	include	macros.inc
	include	dos.inc
	include	dosapi.inc
	include	parser.inc	; needed for BUFLEN, etc

DOS	segment word public 'CODE'

	EXTWORD	<HEAP>
	EXTNEAR	<main,sprintf>

        ASSUME  CS:DOS, DS:DOS, ES:DOS, SS:DOS

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bd_init
;
; The program's entry point: resizes our memory to MINHEAP bytes of heap
; (lowering the stack to its top), and on a DOS other than BASIC-DOS, hooks
; INT_DOSUTIL (see bd_util) to provide DOS_UTL_PRINTF; then it calls main
; (eg, printf's main, in regress/printf.asm), restores INT_DOSUTIL if it
; hooked it, and exits.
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
;	PC DOS or BASIC-DOS (runs the program)
;
DEFPROC	bd_init
;
; The following REALLOC is not necessary in BASIC-DOS, because it detects
; our COMHEAP signature and resizes us automatically, but if we want to run
; with the same footprint in PC DOS, then we must still resize ourselves.
;
	mov	bx,offset HEAP + MINHEAP
	and	bl,0F0h
	or	bl,0Eh		; BX adjusted to top word of top paragraph
	mov	sp,bx		; lower the stack
	mov	word ptr [bx],0	; store a zero there so we can simply return
	mov	cl,4
	add	bx,15
	shr	bx,cl
	mov	ah,DOS_MEM_REALLOC
	int	21h
;
; BASIC-DOS returns SIG_BASICDOS in BX from DOS_MSC_GETVER; on any other DOS,
; we must provide our own DOS_UTL_PRINTF (see bd_util), which uses the BIOS
; for output.
;
	mov	ah,DOS_MSC_GETVER
	int	21h
	cmp	bx,SIG_BASICDOS	; BASIC-DOS?
	je	bd1		; yes, so its DOS_UTL_PRINTF is available
	inc	[bd_hook]	; no, so remember to restore INT_DOSUTIL
	mov	ax,(DOS_MSC_GETVEC SHL 8) + INT_DOSUTIL
	int	21h
	mov	[bd_vec].LW,bx
	mov	[bd_vec].HW,es
	mov	ax,(DOS_MSC_SETVEC SHL 8) + INT_DOSUTIL
	mov	dx,offset bd_util
	int	21h
bd1:	call	main
	cmp	[bd_hook],0	; did we hook INT_DOSUTIL?
	je	bd9		; no
	lds	dx,[bd_vec]
	mov	ax,(DOS_MSC_SETVEC SHL 8) + INT_DOSUTIL
	int	21h
;
; In BASIC-DOS, we could also use INT 20h here, but PC DOS requires that CS
; contain the PSP being terminated when calling INT 20h (BASIC-DOS does not).
;
bd9:	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
	ret			; a return is not necessary, but just in case
ENDPROC	bd_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bd_util
;
; The INT_DOSUTIL handler that bd_init installs on a DOS other than BASIC-DOS:
; passes DOS_UTL_PRINTF to bd_func, and every other function to the original
; handler (bd_vec).
;
; Inputs:
;	AH = DOSUTIL function
;
; Outputs:
;	Depends on the function (see bd_func for DOS_UTL_PRINTF)
;
; Modifies:
;	Depends on the function (AX for DOS_UTL_PRINTF)
;
; Called by:
;	bd_init (installs it), INT_DOSUTIL (eg, PRINTF in printf's main)
;
DEFPROC	bd_util
	cmp	ah,DOS_UTL_PRINTF
	je	bd_func
	jmp	dword ptr cs:[bd_vec]
ENDPROC	bd_util

DEFBYTE bd_hook,0		; non-zero if we hooked INT_DOSUTIL
DEFLONG bd_vec,0		; original DOSUTIL vector

;
; Begin excerpt from OS/DOS/DOSINTS.ASM
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bd_func
;
; Handles DOS_UTL_PRINTF for bd_util: builds a REG_FRAME (as the kernel's
; dispatcher does), calls utl_printf, and returns from the interrupt with the
; frame's (updated) registers.
;
; Inputs:
;	Format string after the INT, parameters on the stack (see utl_printf)
;
; Outputs:
;	AX = # of characters printed, and the return address is past the
;	format string
;
; Modifies:
;	AX
;
; Called by:
;	bd_util
;
DEFPROC	bd_func
	cld				; we assume CLD everywhere
	sub	sp,size WS_TEMP
	push	ax			; order of pushes must match REG_FRAME
	push	bx
	push	cx
	push	dx
	push	ds
	push	si
	push	es
	push	di
	push	bp
	mov	bp,sp

	mov	bx,cs
	mov	ds,bx
	mov	es,bx
	call	utl_printf

	pop	bp
	pop	di
	pop	es
	pop	si
	pop	ds
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	add	sp,size WS_TEMP
	iret
ENDPROC	bd_func
;
; Begin excerpt from OS/DOS/CONIO.ASM
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_string
;
; Writes CX characters at DS:SI with the BIOS (INT 10h, AH = 0Eh).
;
; Inputs:
;	CX = length
;	DS:SI -> string
;
; Outputs:
;	Carry clear if successful, set otherwise
;
; Modifies:
;	AX
;
; Called by:
;	utl_printf
;
DEFPROC	write_string
	jcxz	ws8
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	es
ws6:	lodsb
	mov	ah,0Eh
	mov	bh,0
	int	10h
	loop	ws6
	pop	es
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
ws8:	clc
	ret
ENDPROC	write_string
;
; Begin excerpt from OS/DOS/MATH.ASM
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; div_32_16
;
; Divide DX:AX by CX, returning quotient in DX:AX and remainder in BX.
;
; Inputs:
;	DX:AX = dividend
;	CX = divisor
;
; Outputs:
;	DX:AX = quotient
;	BX = remainder
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	itoa (in SPRINTF.OBJ)
;
DEFPROC	div_32_16
	mov	bx,ax			; save low dividend in BX
	mov	ax,dx			; divide high dividend
	sub	dx,dx			; DX:AX = new dividend
	div	cx			; AX = high quotient
	xchg	ax,bx			; move to BX, restore low dividend
	div	cx			; AX = low quotient
	xchg	dx,bx			; DX:AX = new quotient, BX = remainder
	ret
ENDPROC	div_32_16
;
; Begin excerpt from OS/DOS/MISC.ASM
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; day_of_week
;
; For the given DATE, calculate the day of the week.  Given that Jan 1 1980
; (DATE "one") was a TUESDAY (day-of-week 2, since SUNDAY is day-of-week 0),
; we calculate how many days have elapsed, add 1, and compute days mod 7.
;
; Since 2000 was an every-400-years leap year, the number of elapsed leap
; days is a simple calculation as well.
;
; Note that since a DATE's year cannot be larger than 127, the number of days
; for all elapsed years cannot exceed 128 * 365 + (128 / 4) or 46752, which is
; happily a 16-bit quantity.
;
; TODO: This will need to special-case the year 2100 (which will NOT be a leap
; year -- unless, of course, someone changes the rules before then), but only
; if years > 2099 are actually allowed.  Years through 2107 can be encoded, but
; PC DOS constrained user input such that only years <= 2099 were allowed.
;
; Inputs:
;	AX = DATE in "packed" format:
;
;	 Y  Y  Y  Y  Y  Y  Y  m  m  m  m  D  D  D  D  D
;	15 14 13 12 11 10 09 08 07 06 05 04 03 02 01 00
;
; 	where Y = year-1980 (0-127), m = month (1-12), and D = day (1-31)
;
; Outputs:
;	CS:SI -> DAY string
;	AX = day of week (0-6)
;
; Modifies:
;	AX, SI
;
; Called by:
;	sprintf (in SPRINTF.OBJ)
;
DEFPROC	day_of_week
	ASSUME	ES:NOTHING
	push	bx
	push	cx
	push	dx
	push	di
	sub	di,di			; DI = day accumulator
	mov	bx,ax			; save the original date in BX
	mov	cl,9
	shr	ax,cl			; AX = # of full years elapsed
	push	ax
	shr	ax,1			; divide full years by 4
	shr	ax,1			; to get number of leap days
	add	di,ax			; add to DI
	pop	ax
	mov	si,ax			; save full years in SI

	mov	dx,365
	mul	dx			; AX = total days for full years
	add	di,ax			; add to DI
	mov	ax,bx			; AX = original date again
	mov	cl,5
	shr	ax,cl
	and	ax,0Fh
	dec	ax			; AX = # of full months elapsed
	xchg	si,ax			; SI = # of full months
;
; The leap days calculation above did not account for the leap day in the
; first year, which must be added ONLY if the number of months spans February.
;
	test	ax,ax			; year zero?
	jnz	dow0			; no
	cmp	si,2			; yes, does the date span Feb?
	jb	dow1			; no
dow0:	inc	di			; yes, so add one more leap day

dow1:	dec	si
	jl	dow2
	mov	dl,[MONTH_DAYS][si]
	mov	dh,0
	add	di,dx			; add # of days in month to DI
	jmp	dow1
dow2:	mov	ax,bx			; AX = original date again
	and	ax,1Fh			; AX = day of the current month
	add	di,ax
	xchg	ax,di
	inc	ax			; add 1 day (1st date was a Tues)
	sub	dx,dx			; DX:AX = total days
	mov	cx,7			; divide by length of week
	div	cx
	mov	si,dx			; SI = remainder from DX (0-6)
	add	si,si			; convert day-of-week index to offset
	mov	ax,[DAYS][si]		; AX -> day-of-week string
	xchg	ax,si			; SI -> string
	shr	ax,1			; AX = day of week (0-6)
	pop	di
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	day_of_week
;
; Begin excerpt from OS/DOS/UTILITY.ASM
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strlen
;
; Returns the length of the null-terminated string at DS:SI.
;
; Inputs:
;	DS:SI -> string
;
; Outputs:
;	AX = length (zero, with carry set, if there's no terminator)
;
; Modifies:
;	AX
;
; Called by:
;	sprintf (in SPRINTF.OBJ)
;
DEFPROC	strlen			; for internal calls (no REG_FRAME)
	push	cx
	push	di
	push	es
	push	ds
	pop	es
	mov	di,si
	mov	cx,di
	not	cx		; CX = largest possible count
	repne	scasb
	je	sl8
	sub	ax,ax		; operation failed
	stc			; return carry set and zero length
	jmp	short sl9
sl8:	sub	di,si
	lea	ax,[di-1]	; don't count the terminator character
sl9:	pop	es
	pop	di
	pop	cx
	ret
ENDPROC	strlen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_printf (AH = 03h)
;
; A CDECL-style calling convention is assumed, where all parameters EXCEPT
; for the format string are pushed from right to left, so that the first
; (left-most) parameter is the last one pushed.  The format string is stored
; in the CODE segment following the INT XX, which we automatically skip, and
; the next instruction should be an "ADD SP,N*2", assuming N word parameters.
;
; Use the PRINTF macro to simplify calls to this function, and see sprintf.asm
; for more information on the format string.  Its hprintf entry takes BL = SFH
; (or 0 for STDOUT), but this excerpt always writes to STDOUT.
;
; Inputs:
;	BP -> REG_FRAME
;	format string follows the INT XX
;	all other parameters must be pushed onto the stack, right to left
;
; Outputs:
;	REG_AX = # of characters printed
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	bd_func
;
DEFPROC	utl_printf,DOS
	ASSUME	DS:NOTHING,ES:NOTHING
;	mov	bl,0
	DEFLBL	hprintf,near		; BL = SFH (or 0 for STDOUT)
	sti
	push	ss
	pop	es
	mov	cx,BUFLEN		; CX = length
	sub	sp,cx
	mov	di,sp			; ES:DI -> buffer on stack
	push	bx
	mov	bx,[bp].REG_IP
	mov	ds,[bp].REG_CS		; DS:BX -> format string
	mov	al,0			; AL = no flags (untyped parameters)
	call	sprintf
	mov	[bp].REG_AX,ax		; update REG_AX with count in AX
	mov	[bp].REG_IP,bx		; update REG_IP with final address
	pop	bx
	mov	si,sp
	push	ss
	pop	ds			; DS:SI -> buffer on stack
	xchg	cx,ax			; CX = # of characters
;	test	bl,bl			; SFH?
;	jz	pf7			; no
;	jl	pf8			; DEBUG output not enabled
;	call	sfb_from_sfh		; BX -> SFB
;	jc	pf7
;	mov	al,IO_COOKED
;	call	sfb_write
;	jmp	short pf8
pf7:	call	write_string		; write string to STDOUT
pf8:	add	sp,BUFLEN		; carry should always be clear now
	ret
ENDPROC	utl_printf
;
; Begin excerpt from OS/DOS/DOSDATA.ASM
;
	DEFBYTE	JAN,<"January",0>
	DEFBYTE	FEB,<"February",0>
	DEFBYTE	MAR,<"March",0>
	DEFBYTE	APR,<"April",0>
	DEFBYTE	MAY,<"May",0>
	DEFBYTE	JUN,<"June",0>
	DEFBYTE	JUL,<"July",0>
	DEFBYTE	AUG,<"August",0>
	DEFBYTE	SEP,<"September",0>
	DEFBYTE	OCT,<"October",0>
	DEFBYTE	NOV,<"November",0>
	DEFBYTE	DEC_,<"December",0>
	DEFWORD	MONTHS,<JAN,FEB,MAR,APR,MAY,JUN,JUL,AUG,SEP,OCT,NOV,DEC_>
	DEFBYTE	SUN,<"Sunday",0>
	DEFBYTE	MON,<"Monday",0>
	DEFBYTE	TUE,<"Tuesday",0>
	DEFBYTE	WED,<"Wednesday",0>
	DEFBYTE	THU,<"Thursday",0>
	DEFBYTE	FRI,<"Friday",0>
	DEFBYTE	SAT,<"Saturday",0>
	DEFWORD	DAYS,<SUN,MON,TUE,WED,THU,FRI,SAT>
	DEFBYTE	MONTH_DAYS,<31,28,31,30,31,30,31,31,30,31,30,31>

DOS	ends

	end	bd_init
