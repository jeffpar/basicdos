;
; BASIC-DOS Formatted Printing Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	include	macros.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc
	include	parser.inc
	include	fpu.inc

DOS	segment word public 'CODE'

	EXTWORD	<MONTHS,DAYS>
	EXTNEAR	<strlen,day_of_week,div_32_16>

;
; fpu_table is a far pointer to the FPU driver's FPUTBL, which sysinit
; obtains with IOCTL_GETFPU; it remains zero if there's no FPU driver.
;
	DEFPTR	fpu_table

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; itoa
;
; Converts the value in DX:AX to digits (in base BL) at ES:DI.
;
; Inputs:
;	DX:AX = value
;	BL = base
;	BH = flags (see PF_*)
;	CX = length (minimum; 0 for none)
;	ES:DI -> buffer
;
; Outputs:
;	AL = # of digits written to buffer; DI advanced accordingly
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	sprintf, utl_itoa
;
DEFPROC	itoa,DOS
	push	bp
	push	si
	push	di
	sub	si,si
	test	bh,PF_SIGN		; treat value as signed?
	jz	ia1			; no
	and	bh,NOT PF_SIGN
	test	dx,dx			; negative value?
	jns	ia1			; no
	neg	dx			; yes, negate DX:AX
	neg	ax
	sbb	dx,0
	inc	si			; SI = 1 if we must add a sign
	or	bh,PF_SIGN
ia1:	test	bh,PF_HASH
	jz	ia2
;
; For BASIC PRINT compatibility, I use PF_HASH with signed decimal output
; to indicate that a space should be displayed in lieu of a minus sign if the
; value is not negative.
;
	or	si,1
	cmp	bl,10
	je	ia2
	mov	si,2			; SI = 2 if we must add a prefix

ia2:	push	bx			; save flags and base
	push	cx			; save requested length
	mov	cl,bl
	mov	ch,0
	mov	bp,sp

ia3:	call	div_32_16		; DX:AX = DX:AX / CX
	push	bx			; push remainder onto stack
	mov	bx,dx
	or	bx,ax			; is new quotient zero?
	jz	ia3b			; yes, all done
;
; With PF_COMMA, a comma (less the '0' that's added to every digit below)
; follows every 3 digits on the stack, as long as there are more digits, so
; each group takes 8 bytes, and the size of the stack tells us when it's time
; for the next one.
;
	test	byte ptr [bp+3],PF_COMMA
	jz	ia3			; no commas, use as next dividend
	mov	bx,bp
	sub	bx,sp
	and	bl,7
	cmp	bl,6			; 3 digits since the last comma?
	jne	ia3			; no
	mov	bl,(',' - '0') AND 0FFh
	push	bx			; yes
	jmp	ia3

ia3b:	mov	cx,[bp]			; recover requested length
	mov	bx,[bp+2]		; recover flags
	sub	bp,sp
	shr	bp,1			; BP = # of digits (and commas)
	sub	dx,dx			; DX = post-padding (default is none)
	sub	cx,bp			; is space left over?
	jle	ia4			; no
	sub	cx,si			; subtract room for sign, if any
	jle	ia4			; again, jump if no space left over
;
; Padding is required, but unfortunately, spaces must appear BEFORE any sign
; or prefix, and zeros must appear AFTER any sign or prefix.
;
	test	bh,PF_ZERO		; pad with zeros?
	jnz	ia5			; yes
	test	bh,PF_LEFT		; left alignment?
	jz	ia3a			; no
	mov	dx,cx			; yes, switch to post-padding
	jmp	short ia4
ia3a:	mov	al,' '			; no, pad with spaces
	rep	stosb			; no sign, we just need to pad
;
; This takes care of any sign or prefix, and will optionally pad with as
; many zeros as CX specifies.
;
ia4:	sub	cx,cx
ia5:	test	si,1			; sign or space required?
	jz	ia6			; no
	mov	al,'-'
	test	bh,PF_SIGN
	jnz	ia5a
	mov	al,' '
ia5a:	stosb
ia6:	test	si,2			; prefix required?
	jz	ia7			; no
	mov	ax,'x0'			; assume a hex prefix
	cmp	bl,8			; was base 8 used?
	jne	ia6a			; no
	mov	ax,'o0'			; yes, use an octal prefix
ia6a:	stosw
ia7:	mov	al,'0'
	rep	stosb

ia8:	pop	ax			; pop a digit
	add	al,'0'			; convert digit to ASCII
	cmp	al,'9'			; alpha hex digit instead?
	jbe	ia9			; no
	add	al,'A'-'0'-10		; yes, adjust it to 'A' to 'F'
ia9:	stosb				; store the digit
	dec	bp
	jnz	ia8

	mov	cx,dx			; perform post-padding, if any
	mov	al,' '
	rep	stosb
	add	sp,4			; discard requested length and flags
	pop	ax
	sub	ax,di			; AX = negative buffer delta
	neg	ax			; make it positive
	pop	si
	pop	bp
	ret
ENDPROC	itoa

;
; sprintf's REG_FRAME temporaries.
;
SPF_PARAM	equ	TMP_AX		; typed param offset (0 if untyped)
SPF_LIMIT	equ	TMP_BX		; buffer limit address
SPF_WIDTH	equ	TMP_CX		; formatter width, if any
SPF_PRECIS	equ	TMP_DX		; formatter precision, if any
SPF_FPOS	equ	TMP_ES		; current formatter position

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sprintf
;
; Formats the parameters into the output buffer, as the format string
; specifies.
;
; A semi-CDECL-style calling convention is assumed, where all parameters
; (except the format string) are pushed from right to left, so that the
; first (left-most) parameter is the last one pushed.  The format string
; is stored in the code segment following the INT XX, which we automatically
; skip, and the next instruction must be an "ADD SP,N*2", assuming N word
; parameters.
;
; This is all taken care of automatically if you use the CCALL macro and
; set the other registers as specified below.  When passing 32-bit or 64-bit
; values with CCALL, they must be passed as 16-bit words, starting with the
; lowest word; see CCALL for more details.
;
; Inputs:
;	AL = SPF_TYPED if the parameters are typed (see below), else 0
;	DS:BX -> format string
;	ES:DI -> output buffer
;	CX = length of buffer
;	format string follows the INT XX
;	all other parameters must be pushed onto the stack, right to left
;
; Outputs:
;	AX = # of characters generated
;	BX -> end of format string (used to update the caller's IP)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Standard formatters:
;	%c:	8-bit character
;	%d:	signed 16-bit decimal integer (%bd for 8-bit, %ld for 32-bit)
;	%u:	unsigned 16-bit decimal integer (%bu for 8-bit, %lu for 32-bit)
;	%s:	string (near DS-relative pointer); use %ls for far pointer
;	%f:	64-bit double, formatted by the FPU driver (see FPU_DTOA);
;		BASIC-style unless a precision is given, and nothing is output
;		if the FPU driver isn't loaded; the parameter is a FAR POINTER
;		to the double, since doubles are always passed by reference
;
; NOTE: Although both 32-bit floats and 64-bit doubles are legitimate FPU
; data types, and "%f" and "%lf" format specifiers have traditionally been
; used for each type, BASIC-DOS supports only 64-bit doubles, so we decided
; to eliminate the "l" format prefix.  It also avoids the confusion of "l"
; implying 32-bit values for some data types and 64-bit values for others.
;
; Formatters also support flags '#' and '-' as well as width and precision
; (eg, "-10.4s" prints 10 characters, left-justified, with max of 4 characters
; from the given string).  The ',' flag, which can also follow the width,
; inserts commas between the thousands of %d, %u, and %f (eg, "%,ld", "%9,ld",
; "%*,ld", or "%,.2f"); the width includes them, but zero padding has none.
;
;	%x:	unsigned 16-bit hex integer (%bx for 8-bit, %lx for 32-bit);
;		use precision of ".n" to display n digits
;
; Non-standard formatters:
;	%W:	day of week from a 16-bit DATE value, as string
;	%F:	month portion of a 16-bit DATE value, as string
;	%M:	month portion of a 16-bit DATE value, as number (1-12)
;	%D:	day portion of a 16-bit DATE value, as number (1-31)
;	%X:	year portion of a 16-bit DATE value, as 2-digit number (80-)
;	%Y:	year portion of a 16-bit DATE value, as 4-digit number (1980-)
;	%G:	hour portion of a 16-bit TIME value, as number (1-12)
;	%H:	hour portion of a 16-bit TIME value, as number (0-23)
;	%N:	minute portion of a 16-bit TIME value, as number (0-59)
;	%S:	second portion of a 16-bit TIME value, as number (0-59)
;	%A:	'a' if AM, 'p' if PM (from 16-bit TIME value)
;	%n:	newline (CR and LF), which takes no parameter
;
; "%%" outputs a single '%'.
;
; If AL is SPF_TYPED on entry, the parameters are "typed": each is a type
; word (VAR_LONG, VAR_STR, or VAR_DOUBLE; see parser.inc) followed by a
; 4-byte value, so that BASIC values can be passed without regard to a
; specifier's size modifiers (eg, %d prints the entire 32-bit VAR_LONG).
; Numeric and date/time specifiers take a VAR_LONG, %s takes a VAR_STR (a far
; pointer to a length-prefixed string, or null if empty), %f takes a
; VAR_DOUBLE (a far pointer), and %c takes a VAR_LONG or the first character
; of a VAR_STR.  Any other type prints the specifier as-is (see pferr).
;
; NOTE: V86.COM's uprintf reads these formats, too (to find a V86 program's
; parameters), so a new flag or type must also be added to its PF_FLAGS or
; PF_TYPES.
;
; Called by:
;	r3_sprintf, sprintf_hook (its default)
;
DEFPROC	sprintf,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	push	di			; save the buffer start
	add	cx,di
	mov	[bp].SPF_LIMIT,cx	; CX+DI is the buffer limit
	mov	si,size REG_FRAME	; BP+SI -> parameters
	sub	cx,cx
	test	al,SPF_TYPED		; typed parameters?
	jz	$+4			; no
	mov	cx,si			; yes, start with the first one
	mov	[bp].SPF_PARAM,cx

pf1:	mov	al,[bx]			; AL = next format character
	inc	bx
;
; Support for so-called "escape sequences" (ie, backslash-prefixed control
; characters) is limited to DEBUG-only builds, only because it's just as easy
; to mix control characters directly and use 1 byte instead of 2.  But they're
; convenient for DPRINTF macros, where space isn't a concern.
;
; Anything other than \b, \e, \r, \n, and \t will simply output the character
; following the backslash -- which is exactly what you want in the case of \\.
;
	IFDEF DEBUG
	cmp	al,'\'
	jne	pf1e
	mov	al,[bx]
	inc	bx
	cmp	al,'b'
	jne	pf1a
	mov	al,CHR_BACKSPACE	; \b becomes 8
pf1a:	cmp	al,'e'
	jne	pf1b
	mov	al,CHR_ESCAPE		; \e becomes 27 (non-standard)
pf1b:	cmp	al,'r'
	jne	pf1c
	mov	al,CHR_RETURN		; \r becomes 13
pf1c:	cmp	al,'n'
	jne	pf1d
	mov	al,CHR_LINEFEED		; \n becomes 10
pf1d:	cmp	al,'t'
	jne	pf1e
	mov	al,CHR_TAB		; \t becomes 9
	ENDIF	; DEBUG

pf1e:	test	al,al
	jz	pf2			; end of format string
	cmp	al,'%'			; formatter prefix?
	je	pf3			; yes
pf1f:	cmp	di,[bp].SPF_LIMIT	; buffer full?
	jae	pf1			; yes, but keep consuming format chars
	stosb				; buffer the character
pf1g:	jmp	pf1
pf2:	jmp	pfx

pf3:	mov	cx,10			; CH = print flags, CL = base
	mov	[bp].SPF_FPOS,bx	; save this formatter's position
	mov	word ptr [bp].SPF_WIDTH,0
	mov	word ptr [bp].SPF_PRECIS,0FF00h

pf4:	mov	al,[bx]
	inc	bx
	cmp	al,'%'			; "%%"?
	je	pf1f			; yes, output a single '%'

	cmp	al,'-'			; left-alignment indicator?
	jne	pf5
	or	ch,PF_LEFT		; yes
	jmp	pf4

pf5:	cmp	al,'#'			; prefix indicator?
	jne	pf6
	or	ch,PF_HASH		; yes
	jmp	pf4

pf6:	cmp	al,','			; comma indicator?
	jne	pf7
	or	ch,PF_COMMA		; yes
	jmp	pf4

pf7:	cmp	al,'b'			; byte value?
	jne	pf8
	or	ch,PF_BYTE		; yes
	jmp	pf4

pf8:	cmp	al,'l'			; long value?
	jne	pf8a
	or	ch,PF_LONG		; yes
	jmp	pf4

pf8a:	cmp	al,'0'			; zero-padding indicator
	jne	pf9
	test	ch,PF_PRECIS		; maybe, leading zero?
	jnz	pf18			; no
	cmp	word ptr [bp].SPF_WIDTH,0
	jne	pf18			; no
	or	ch,PF_ZERO		; yes
	jmp	pf4

pf9:	cmp	al,'d'			; %d: decimal value?
	jne	pf9a
	or	ch,PF_SIGN		; yes, so mark as explicitly signed
pf10:	call	pfd
	jnc	pf1g
	jmp	pferr

pf9a:	cmp	al,'n'			; %n newline?
	jne	pf11
	mov	al,CHR_RETURN
	cmp	di,[bp].SPF_LIMIT	; room for the CR?
	jae	pf1g			; no
	stosb
	mov	al,CHR_LINEFEED
	jmp	pf1f			; and the LF, if there's room

pf11:	cmp	al,'c'			; %c character value?
	jne	pf12
	jmp	pfc

pf12:	cmp	al,'s'			; %s string value?
	jne	pf13
	jmp	pfs			; yes
pf13:	cmp	al,'u'			; %u unsigned value?
	je	pf10			; yes, unsigned values are the default

	cmp	al,'x'			; %x hex value?
	jne	pf14
	mov	cl,16			; use base 16 instead
	jmp	pf10			; hex values are always unsigned

pf14:	cmp	al,'f'			; %f floating-point value?
	jne	pf15
	jmp	pff			; yes, jump to floating-point handler

pf15:	cmp	al,'.'			; precision indicator?
	jne	pf16
	or	ch,PF_PRECIS		; yes
	jmp	pf4

pf16:	cmp	al,'*'			; asterisk?
	jne	pf17
	mov	al,VAR_LONG
	call	pfarg			; SI -> parameter
	jnc	$+5			; wrong type?
	jmp	pferr			; yes
	mov	ax,[bp+si]		; grab a stack parameter
	add	si,2			; and use that as the PRECIS or WIDTH
	jmp	short pf19

pf17:	cmp	al,'1'			; possible number?
	jb	pf21			; no
	cmp	al,'9'
	ja	pf21			; no
pf18:	sub	al,'0'

pf19:	push	si
	mov	si,offset SPF_PRECIS
	test	ch,PF_PRECIS		; is this a precision number?
	jnz	pf20			; yes
	mov	si,offset SPF_WIDTH	; no, so it must be a width number
pf20:	cbw
	xchg	dx,ax			; DX = value of next digit
	mov	al,[bp+si]		; load SPF value as an 8-bit value
	mov	ah,10			; (we assume it never goes over 255)
	mul	ah			; multiply SPF value * 10
	add	ax,dx			; add digit
	mov	[bp+si],ax		; update SPF value as a 16-bit value
	pop	si
	jmp	pf4

pf21:	cmp	al,'F'			; %F (month as a string)?
	je	pf22			; yes
	cmp	al,'W'			; %W (day-of-week as a string)?
	jne	pf23			; no
pf22:	jmp	pfm

pf23:	cmp	al,'M'			; %M (month portion of DATE)?
	jne	pf24			; no
	mov	dx,0F05h		; shift DATE right 5, mask with 0Fh
	jmp	short pfa

pf24:	cmp	al,'D'			; %D (day portion of DATE)?
	jne	pf25			; no
	mov	dx,1F00h		; shift DATE right 0, mask with 1Fh
	jmp	short pfa

pf25:	cmp	al,'X'			; %X (year portion of DATE)?
	jne	pf26			; no
	mov	dx,7F09h		; shift DATE right 9, mask with 7Fh
	jmp	short pfa

pf26:	cmp	al,'Y'			; %Y (year portion of DATE)?
	jne	pf27			; no
	mov	dx,0FF09h		; shift DATE right 9, mask with FFh
	jmp	short pfa

pf27:	cmp	al,'G'			; %G (12-hour portion of TIME)?
	jne	pf28			; no
	mov	dx,0FF0Bh		; shift TIME right 11, mask with FFh
	jmp	short pfa

pf28:	cmp	al,'H'			; %H (24-hour portion of TIME)?
	jne	pf29			; no
	mov	dx,1F0Bh		; shift TIME right 11, mask with 1Fh
	jmp	short pfa

pf29:	cmp	al,'N'			; %N (minute portion of TIME)?
	jne	pf30			; no
	mov	dx,3F05h		; shift TIME right 5, mask with 3Fh
	jmp	short pfa

pf30:	cmp	al,'S'			; %S (second portion of TIME)?
	jne	pf31			; no
	mov	dx,3FFFh		; shift TIME left 1, mask with 3Fh
	jmp	short pfa

pf31:	cmp	al,'A'			; %A (AM or PM portion of TIME)?
	jne	pferr			; no
	mov	al,VAR_LONG
	call	pfarg			; SI -> TIME parameter
	jc	pferr			; wrong type
	mov	ax,[bp+si]		; get the TIME
	push	cx
	mov	cl,11
	shr	ax,cl			; AX = hour
	pop	cx
	cmp	al,12			; is hour < 12?
	mov	al,'a'
	jb	pf32			; yes, use 'a'
	mov	al,'p'			; no, use 'p'
pf32:	mov	[bp+si],ax
	jmp	pfc1
pferr:	mov	bx,[bp].SPF_FPOS	; error, didn't end with known letter
	mov	al,'%'			; restore '%'
	jmp	pf1f
;
; Helper code for DATE/TIME formatters:
;
; Take the next value from the stack (which must be either a 16-bit DATE or
; TIME), shift it right by the number in DL (or left if DL is negative), mask
; it with value in DH, and then put it back on the stack and continue as if
; the formatter was %d.
;
; Some masks are "special": 7F09h and FF09h are used to mask a year, so we
; also add 1980 to the result, and FF0Bh is used to mask an hour that needs to
; be converted to 12-hour format (FFh is an overbroad mask, but since there
; are no bits to the left of the hour, it's OK).
;
pfa:	mov	al,VAR_LONG
	call	pfarg			; SI -> DATE or TIME parameter
	jc	pferr			; wrong type
	mov	ax,[bp+si]		; grab the next stack parameter
	push	cx
	mov	cl,dl
	test	dl,dl
	jge	pfa1
	neg	cl
	shl	ax,cl
	jmp	short pfa2

pfa1:	shr	ax,cl
pfa2:	pop	cx
	and	al,dh
	mov	ah,0
	cmp	dl,09h			; mask used specifically for year?
	jne	pfa3			; no
	add	ax,1980			; yes, so add 1980
	cmp	dh,7Fh			; mask also used for 2-digit year?
	jne	pfa9			; no
	mov	dl,100			; yes, so divide AX by 100
	div	dl
	mov	al,ah			; and move the remainder into AL
	cbw
	jmp	short pfa9

pfa3:	cmp	dx,0FF0Bh		; mask used specifically for 12-hour?
	jne	pfa9			; no
	test	ax,ax
	jnz	pfa4
	mov	ax,12			; transform 0 to 12
pfa4:	cmp	ax,12			; and subtract 12 from anything > 12
	jbe	pfa9
	sub	ax,12
pfa9:	mov	[bp+si],ax		; update the shifted/masked parameter
	call	pfd0
	jc	pferr
	jmp	pf1
;
; Process %d, %u, and %x formatters.
;
; In order to support partial bit values, we'd like to use precision to mod
; the value as follows: for %x, mod with (1 << (SPF_PRECIS << 2)), and
; for %d, mod with (10 ^ SPF_PRECIS).  For now, this is only supported for %x.
;
; TODO: Add precision support for %d and %u.
;
; TODO: Any specified width is a minimum, not a maximum, and if the value
; is larger, itoa will not truncate it.  So unless we want to make worst-case
; length estimates for all numeric possibilities, we really need to pass our
; buffer limit to itoa, so that it can guarantee the buffer never overflows.
;
; Another option would be to pass the minimum in CL and the maximum (LIMIT-DI)
; in CH; that would make it possible for itoa to perform bounds checking, too,
; but actually implementing that checking would be rather messy.
;
pfd:	mov	al,VAR_LONG
	call	pfarg			; SI -> parameter
	jc	pfd9			; wrong type
	cmp	word ptr [bp].SPF_PARAM,0; typed parameter?
	je	pfd0			; no
	and	ch,NOT PF_BYTE		; yes, so it's always a 32-bit value
	or	ch,PF_LONG
pfd0:	mov	ax,[bp].SPF_WIDTH
	add	ax,di
	cmp	ax,[bp].SPF_LIMIT
	cmc
	jb	pfd9			; not enough room for specified length
	mov	ax,[bp+si]		; grab a stack parameter
	sub	dx,dx			; DX:AX = 16-bit value
	add	si,2
	test	ch,ch			; PF_BYTE set?
	ASSERT	PF_BYTE,EQ,80h
	jns	pfd2			; no
	mov	ah,0			; DX:AX = 8-bit value
	test	ch,PF_SIGN		; signed value?
	jz	pfd2			; no
	cbw				; DX:AX = signed 8-bit value
pfd2:	test	ch,PF_SIGN		; signed value?
	jz	pfd3			; no
	cwd				; DX:AX = signed 16-bit value
pfd3:	test	ch,PF_LONG
	jz	pfd4
	mov	dx,[bp+si]		; grab another stack parameter
	add	si,2			; DX:AX = 32-bit value
pfd4:	push	bx
;
; Limited support for precision is next.  The goal for now is to support
; masking of hex values; eg, %0.2x will display only 2 hex digits (8 bits),
; %0.3x will display only 3 hex digits (12 bits), etc.
;
	cmp	cl,16			; base 16?
	jne	pfd6+1			; no, precision not supported
	push	cx
	mov	cx,[bp].SPF_PRECIS	; CX = precision
	test	cx,cx			; precision set?
	jl	pfd6			; no
	shl	cl,1
	shl	cl,1			; CL = CL * 4 (# of bits precision)
	cmp	cl,16			; more than 16 bits?
	jae	pfd5			; yes, leave AX alone
	mov	bx,1
	shl	bx,cl
	dec	bx			; BX = 16-bit mask
	and	ax,bx			; mask AX
	sub	dx,dx			; and zero DX
	jmp	short pfd6		; all done
pfd5:	sub	cl,16			; more than 32 bits?
	jae	pfd6			; yes, leave DX alone
	mov	bx,1
	shl	bx,cl
	dec	bx			; BX = 16-bit mask
	and	dx,bx			; mask DX
pfd6:	pop	cx

	mov	bx,cx			; set flags (BH) and base (BL)
	mov	cx,[bp].SPF_WIDTH	; CX = length (0 if unspecified)
	call	itoa
	pop	bx
	clc
pfd9:	ret
;
; Process %f formatter, by passing the 64-bit double (whose far pointer is the
; parameter, since doubles are always passed by reference), along with the
; width, precision, flags, and remaining buffer length, to the FPU driver's
; FPU_DTOA function (see fpu_table).
;
pff:	mov	al,VAR_DOUBLE
	call	pfarg			; SI -> parameter
	jc	pferr2			; wrong type
	push	bx
	push	si
	push	ds
	lds	bx,cs:[fpu_table]	; DS:BX -> FPUTBL
	mov	ax,ds
	test	ax,ax			; is there an FPU driver?
	jz	pff9			; no
	push	ax
	push	[bx].FPU_DTOA		; push far pointer to FPU_DTOA
	mov	ah,ch			; AH = flags
	mov	al,0FFh			; AL = no precision
	mov	dx,[bp].SPF_PRECIS
	test	dx,dx			; was a precision specified?
	js	pff1			; no
	mov	al,dl			; AL = precision
pff1:	mov	dx,[bp].SPF_WIDTH	; DX = width
	mov	cx,[bp].SPF_LIMIT
	sub	cx,di			; CX = remaining buffer length
	lds	si,[bp+si]		; DS:SI -> double
	mov	bx,sp
	call	dword ptr ss:[bx]
	add	sp,4
pff9:	pop	ds
	pop	si
	pop	bx
	add	si,4			; skip the pointer to the double
	jmp	pf1
pferr2:	jmp	pferr
;
; Process %F and %W formatters (AL = 'F' or 'W'), which we convert to "fake"
; string parameters.
;
pfm:	xchg	dx,ax			; DL = formatter
	mov	al,VAR_LONG
	call	pfarg			; SI -> DATE parameter
	jc	pferr2			; wrong type
	push	ds
	mov	ax,[bp+si]		; get the DATE parameter
	add	si,2
	push	si
	push	cs
	pop	ds
	cmp	dl,'W'			; %W?
	je	pfw			; yes
	push	cx
	mov	cl,5
	shr	ax,cl
	and	ax,0Fh			; AX = month
	pop	cx
	dec	ax			; AX = month index
	add	ax,ax			; AX = month offset
	add	ax,offset MONTHS	; AX = month address
	xchg	si,ax			; DS:SI -> month address
	mov	si,[si]			; DS:SI -> month string
	jmp	short pfw1
pfw:	call	day_of_week		; convert AX from DATE to string ptr
pfw1:	mov	al,0
	call	strlen			; AX = length
	jmp	short pfs2a		; jump into the string code now
;
; Process %c formatter, which we treat as a 1-character string.
;
pfc:	mov	al,VAR_LONG
	call	pfarg			; SI -> parameter
	jnc	pfc1			; it's a number
	cmp	ah,VAR_STR		; is it a string?
	jne	pferr2			; no
	push	ds
	mov	word ptr [bp].SPF_PRECIS,1; yes, so print its first character
	jmp	short pfs1
pfc1:	push	ds
	lea	ax,[bp+si]
	add	si,2
	push	si
	push	ss
	pop	ds
	xchg	si,ax			; DS:SI -> character
	mov	ax,1			; AX = length
	jmp	short pfs2a		; jump into the string code now
;
; Process %s formatter.
;
pfs:	mov	al,VAR_STR
	call	pfarg			; SI -> parameter
	jc	pferr2			; wrong type
	push	ds
	cmp	word ptr [bp].SPF_PARAM,0; typed parameter?
	jne	pfs1			; yes
	mov	ax,[bp+si]		; %s implies DS-relative near pointer
	add	si,2
	mov	ds,[bp].REG_DS
	test	ch,PF_LONG		; %ls implies far pointer
	jz	pfs2
	mov	ds,[bp+si]
	add	si,2
pfs2:	push	si
	xchg	si,ax			; DS:SI -> string
	mov	ax,ds
	test	ax,ax			; null pointer (eg, an empty string)?
	jz	pfs2a			; yes (AX = 0 = length)
	jmp	pfw1			; no, so get its length
;
; A typed string is a far pointer to a length-prefixed string (null if empty).
;
pfs1:	push	si
	lds	si,[bp+si]		; DS:SI -> length-prefixed string
	mov	ax,ds
	test	ax,ax			; null pointer?
	jz	pfs2a			; yes (AX = 0 = length)
	lodsb
	mov	ah,0			; AX = length
pfs2a:	mov	dx,[bp].SPF_PRECIS
	test	dx,dx			; was a precision specified?
	js	pfs3			; no (still set to negative FF00h)
	cmp	ax,dx			; is length < PRECIS?
	jl	pfs3			; no
	mov	ax,dx			; yes, so limit it
pfs3:	mov	dx,[bp].SPF_WIDTH
	test	dx,dx
	jz	pfs3a
	sub	dx,ax			; DX = padding count
	jae	pfs3a
	sub	dx,dx
pfs3a:	push	di			; make sure that DI+AX+DX < LIMIT
	add	di,ax
	add	di,dx
	cmp	di,[bp].SPF_LIMIT	; too long?
	pop	di
	jb	pfs4			; no
	mov	ax,[bp].SPF_LIMIT	; yes, so instead of bailing, we'll
	sub	ax,di			; set the length to the amount of
	sub	dx,dx			; remaining space and zero the padding

pfs4:	test	ch,PF_LEFT		; left-aligned?
	jnz	pfs5			; yes
	mov	cx,dx
	sub	dx,dx
	push	ax
	mov	al,' '
	rep	stosb			; pad it
	pop	ax
pfs5:	xchg	cx,ax
	rep	movsb			; move it
	mov	cx,dx
	mov	al,' '
	rep	stosb			; pad it
	pop	si
	pop	ds
	jmp	pf1			; all done with %s

pfx:	pop	ax			; AX = buffer start
	sub	di,ax
	xchg	ax,di			; AX = # of characters
	ret
;
; pfarg: fetch the next parameter.  Untyped parameters are read directly from
; the stack (at BP+SI), so this does nothing unless the parameters are typed
; (see SPF_TYPED), in which case SI is set to the value of the parameter at
; SPF_PARAM (after its type word), and SPF_PARAM advances to the next one.
;
; Inputs:
;	AL = expected type (VAR_LONG, VAR_STR, or VAR_DOUBLE)
;
; Outputs:
;	SI = offset of the parameter value (relative to BP)
;	AH = actual type (same as AL if untyped)
;	Carry set if the type doesn't match (the parameter is still consumed)
;
; Modifies:
;	AX, SI
;
pfarg:	mov	ah,al
	cmp	word ptr [bp].SPF_PARAM,0; typed parameters?
	je	pfarg9			; no (carry clear)
	mov	si,[bp].SPF_PARAM
	mov	ah,[bp+si]		; AH = actual type
	add	si,6
	mov	[bp].SPF_PARAM,si	; SPF_PARAM -> next parameter
	sub	si,4			; SI -> value
	cmp	ah,al			; does the type match?
	je	pfarg9			; yes (carry clear)
	stc				; no
pfarg9:	ret
ENDPROC	sprintf

DOS	ends

	end
