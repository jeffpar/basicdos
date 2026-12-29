;
; BASIC-DOS Utility Services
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
	include	8086.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc
	include	parser.inc

DOS	segment word public 'CODE'

	EXTNEAR	<sfb_from_sfh,sfb_write>
	EXTNEAR	<atoi,atoi_len,atoi_base,itoa,sprintf,write_string>
	EXTWORD	<sprintf_hook>

	EXTBYTE	<sfh_debug>
	EXTWORD	<scb_active>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_strlen (AH = 00h)
;
; Return the length of the null-terminated REG_DS:REG_SI string in AX.  Its
; strlen entry, for internal calls (no REG_FRAME), takes DS:SI and the
; terminator in AL.
;
; Inputs:
;	REG_DS:SI -> string
;
; Outputs:
;	REG_AX = length (zero, with carry set, if there's no terminator)
;
; Modifies:
;	AX
;
; Called by:
;	err_print (via strlen), sprintf (via strlen), tty_print (via strlen),
;	UTILTBL, utl_dprintf (via strlen), utl_strstr (via strlen)
;
DEFPROC	utl_strlen,DOS
	sti
	mov	al,0			; AL = terminator
	mov	ds,[bp].REG_DS
	ASSUME	DS:NOTHING
	call	strlen
	mov	[bp].REG_AX,ax		; update REG_AX
	ret
	DEFLBL	strlen,near		; for internal calls (no REG_FRAME)
	push	cx
	push	di
	push	es
	push	ds
	pop	es
	mov	di,si
	mov	cx,di
	not	cx			; CX = largest possible count
	repne	scasb
	je	sl8
	sub	ax,ax			; operation failed
	stc				; return carry set and zero length
	jmp	short sl9
sl8:	sub	di,si
	lea	ax,[di-1]		; don't count the terminator character
sl9:	pop	es
	pop	di
	pop	cx
	ret
ENDPROC	utl_strlen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_strstr (AH = 01h)
;
; Find string (CS:SI) in string (ES:DI)
;
; Inputs:
;	REG_CS:REG_SI = source string
;	REG_ES:REG_DI = target string
;
; Outputs:
;	On match, carry clear, and REG_DI is updated with position of match
;	Otherwise, carry set (no registers modified)
;
; Modifies:
;	AX, BX, CX, DS, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_strstr,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	mov	ds,[bp].REG_ES
	ASSUME	DS:NOTHING
	xchg	si,di
	mov	al,0
	call	strlen
	xchg	dx,ax			; DX = length of target string
	xchg	si,di
	mov	es,[bp].REG_ES
	ASSUME	ES:NOTHING
	mov	ds,[bp].REG_CS
	mov	al,0
	call	strlen
	xchg	bx,ax			; BX = length of source string

	lodsb				; AX = first char of source
	test	al,al
	stc
	jz	ss9

	mov	cx,dx
ss1:	repne	scasb			; scan all remaining target chars
	stc
	jne	ss9
	clc				; clear the carry in case CX is zero
	push	cx			; (in that case, cmpsb won't clear it)
	mov	cx,bx
	dec	cx
	push	si
	push	di
	rep	cmpsb			; compare all remaining source chars
	pop	di
	pop	si
	pop	cx
	je	ss8			; match (and carry clear)
	mov	dx,cx
	jmp	ss1

ss8:	dec	di
	mov	[bp].REG_DI,di

ss9:	ret
ENDPROC	utl_strstr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_strupr (AH = 02h)
;
; Make the string at REG_DS:SI with length CX upper-case; use length 0
; if null-terminated.  Its strupr entry, for internal calls (no REG_FRAME),
; takes DS:SI.
;
; Inputs:
;	REG_DS:SI -> string
;	CX = length (0 if null-terminated)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX (but not REG_AX)
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_strupr,DOS
	sti
	mov	ds,[bp].REG_DS
	ASSUME	DS:NOTHING
	DEFLBL	strupr,near		; for internal calls (no REG_FRAME)
	push	si
su1:	mov	al,[si]
	test	al,al
	jz	su9
	cmp	al,'a'
	jb	su2
	cmp	al,'z'
	ja	su2
	sub	al,20h
	mov	[si],al
su2:	inc	si
	loop	su1
su9:	pop	si
	ret
ENDPROC	utl_strupr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; upper
;
; Convert an ASCII lowercase letter to uppercase, leaving other characters
; unchanged.
;
; Inputs:
;	AL = character
;
; Outputs:
;	AL = uppercase character (unchanged if not a lowercase letter)
;
; Modifies:
;	AL, flags
;
; Called by:
;	con_gettype, copy_name, lfn_comp, lfn_copy, lfn_glob, parse_name,
;	tok_classify, utl_tokid
;
DEFPROC	upper
	cmp	al,'a'			; below the lowercase range?
	jb	uc9
	cmp	al,'z'			; above the lowercase range?
	ja	uc9
	sub	al,'a'-'A'
uc9:	ret
ENDPROC	upper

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
; Use the PRINTF macro to simplify calls to this function.
;
; Inputs:
;	format string follows the INT XX
;	all other parameters must be pushed onto the stack, right to left
;
; Outputs:
;	REG_AX = # of characters printed
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; See sprintf.asm for more information on the format string.
;
; utl_hprintf (AH = 04h) is the same, but it prints to the SFH in REG_BL
; (eg, sysinit uses it to print to a specific session's console before any
; PSP exists, when STDOUT is always SFH 1).
;
; utl_tprintf (AH = 07h) prints to STDOUT like utl_printf, but the format
; string is at DS:BX and the parameters are typed (see sprintf.asm), which
; is how COMMAND implements "PRINTF USING".
;
; Called by:
;	r3_ulock (via utl_hprintf),
;	UTILTBL (also via utl_hprintf, via utl_tprintf),
;	utl_dprintf (via hprintf)
;
DEFPROC	utl_printf,DOS
	ASSUME	DS:NOTHING,ES:NOTHING
	mov	al,0			; AL = no flags (inline format)
	jmp	short up1
	DEFLBL	utl_tprintf,near
	mov	al,SPF_TYPED		; AL = typed parameters (DS:BX format)
up1:	mov	bl,0
	jmp	short hprintf
	DEFLBL	utl_hprintf,near
	mov	bl,[bp].REG_BL
	mov	al,0
	DEFLBL	hprintf,near		; BL = SFH (0 for STDOUT), AL = flags
	sti
	push	ss
	pop	es
	mov	cx,BUFLEN		; CX = length
	sub	sp,cx
	mov	di,sp			; ES:DI -> buffer on stack
	push	bx
	mov	bx,[bp].REG_IP
	mov	ds,[bp].REG_CS		; DS:BX -> format string
	test	al,SPF_TYPED		; is the format at DS:BX instead?
	jz	hp1			; no
	mov	bx,[bp].REG_BX		; yes
	mov	ds,[bp].REG_DS
hp1:	push	ax			; save the flags
	call	cs:[sprintf_hook]	; (see r3_sprintf)
	mov	[bp].REG_AX,ax		; update REG_AX with count in AX
	pop	dx
	test	dl,SPF_TYPED		; was the format inline?
	jnz	hp2			; no
	mov	[bp].REG_IP,bx		; yes, update REG_IP with final address
hp2:	pop	bx
	mov	si,sp
	push	ss
	pop	ds			; DS:SI -> buffer on stack
	xchg	cx,ax			; CX = # of characters
	test	bl,bl			; SFH?
	jz	pf7			; no
	jl	pf8			; DEBUG output not enabled
	call	sfb_from_sfh		; BX -> SFB
	jc	pf7
	mov	al,IO_COOKED
	call	sfb_write
	jmp	short pf8
pf7:	call	write_string		; write string to STDOUT
pf8:	add	sp,BUFLEN		; carry should always be clear now
	ret
ENDPROC	utl_printf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_dprintf (AH = 05h)
;
; This is used by DEBUG code (specifically, the DPRINTF macro) to print
; to the DEBUG device (ie, the port of the DEBUG.COM driver), if sysinit
; was able to open it.  However, this code is always left in place, in case
; we end up with a mix of DEBUG and FINAL binaries.  Without this function,
; those calls would crash, due to how the format strings are stored after the
; INT XX.
;
; Use the DPRINTF macro to simplify calls to this function.
;
; Inputs:
;	format string (following the INT XX)
;	all other parameters must be pushed onto the stack, right to left
;
; Outputs:
;	REG_AX = # of characters printed
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; See sprintf.asm for more information on the format string.
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_dprintf,DOS
	IFDEF	DEBUG
	mov	bl,[sfh_debug]
	cmp	bl,-1			; is the DEBUG device open?
	je	dp8			; no
	mov	al,0
	jmp	hprintf
	ENDIF	; DEBUG

dp8:	lds	si,dword ptr [bp].REG_IP
	ASSUME	DS:NOTHING
	mov	al,0			; AL = null terminator
	call	strlen			; get length of string at CS:IP
	inc	ax			; count null terminator
	add	[bp].REG_IP,ax		; update REG_IP with length in AX
	ret
ENDPROC	utl_dprintf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_sprintf (AH = 06h)
;
; A CDECL-style calling convention is assumed, where all parameters EXCEPT
; for the format string are pushed from right to left, so that the first
; (left-most) parameter is the last one pushed.  As with utl_printf, the
; format string follows the INT XX, and we return after it, so DS:BX must
; point to it, too; the next instruction should be an "ADD SP,N*2", assuming
; N word parameters.
;
; Inputs:
;	DS:BX -> format string (following the INT XX)
;	ES:DI -> output buffer
;	CX = length of buffer
;	all other parameters must be pushed onto the stack, right to left
;
; Outputs:
;	REG_AX = # of characters generated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; See sprintf.asm for more information on the format string.
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_sprintf,DOS
	sti
	mov	al,0			; AL = no flags (inline format)
	mov	ds,[bp].REG_DS
	mov	es,[bp].REG_ES
	ASSUME	DS:NOTHING, ES:NOTHING
	mov	bx,[bp].REG_BX		; DS:BX -> format string
	call	cs:[sprintf_hook]	; (see r3_sprintf)
	mov	[bp].REG_AX,ax		; update REG_AX with count in AX
	mov	[bp].REG_IP,bx		; update REG_IP with final address
	ret
ENDPROC	utl_sprintf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_itoa (AH = 08h)
;
; Convert the value DX:SI to a string representation at ES:DI, using base BL,
; flags BH (see itoa for PF definitions), minimum length CX (0 for no minimum).
;
; Inputs:
;	DX:SI = value
;	REG_BL = base, REG_BH = flags
;	CX = minimum length
;	REG_ES:DI -> buffer
;
; Outputs:
;	ES:DI filled in
;	REG_AL = # of digits
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_itoa,DOS
	sti
	xchg	ax,si			; DX:AX is now the value
	mov	bx,[bp].REG_BX		; BL = base, BH = flags
	mov	es,[bp].REG_ES		; ES:DI -> buffer
	ASSUME	ES:NOTHING
	call	itoa
	mov	[bp].REG_AX,ax		; update REG_AX
	ret
ENDPROC	utl_itoa

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_atoi16 (AH = 09h)
;
; Convert string at DS:SI to number in AX using base BL, using validation
; values at ES:DI.  It will also advance SI past the first non-digit character
; to facilitate parsing of a series of delimited, validated numbers.
;
; For validation, ES:DI must point to a triplet of (def,min,max) 16-bit values
; and like SI, DI will be advanced, making it easy to parse a series of values,
; each with their own set of (def,min,max) values.
;
; For no validation (and to leave SI pointing to the first non-digit), set
; DI to -1.
;
; Inputs:
;	REG_DS:SI -> string
;	REG_BL = base
;	REG_ES:DI -> validation values (or DI = -1)
;
; Outputs:
;	AX = value, DS:SI -> next character (ie, AFTER first non-digit)
;	Carry set on a validation error (AX will be set to the default value)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_atoi16,DOS
	sti
	jmp	atoi
ENDPROC	utl_atoi16

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_atoi32 (AH = 0Ah)
;
; Convert string at DS:SI (with length CX) to number in DX:AX using base BL.
;
; Note these differences from utl_atoi16:
;
;	1) Validation data is not supported (DI is preset to -2)
;	2) CX should contain the exact length (use -1 if unknown)
;	2) SI will point to the first unprocessed character, not PAST it
;
; Inputs:
;	REG_DS:SI -> string
;	REG_BL = base
;	CX = length (-1 if unknown)
;
; Outputs:
;	Carry clear if one or more digits, set otherwise
;	DX:AX = value, DS:SI -> first unprocessed character
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_atoi32,DOS
	sti
	mov	di,-2			; no validation, 32-bit result
	jmp	atoi_len
ENDPROC	utl_atoi32

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_atoi32d (AH = 0Bh)
;
; Convert decimal string at DS:SI to number in DX:AX.
;
; This is equivalent to calling utl_atoi32 with BL = 10 and CX = -1, with
; the advantage that the caller's BX and CX registers are ignored (ie, they
; can be used for other purposes).
;
; Inputs:
;	REG_DS:SI -> string
;
; Outputs:
;	Carry clear if one or more digits, set otherwise
;	DX:AX = value, DS:SI -> first unprocessed character
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_atoi32d,DOS
	sti
	mov	bl,10			; always base 10
	mov	cx,-1			; no specific length
	mov	di,-2			; no validation
	jmp	atoi_base		; atoi returns a 32-bit value
ENDPROC	utl_atoi32d

;
; utl_tokify's TOKTYPE calculation relies on these (see its Inputs).
;
	ASSERT	<(DOS_UTL_TOKEN2 - DOS_UTL_TOKEN1)>,EQ,TOKTYPE_GENERIC
	ASSERT	TOKTYPE_BASIC,EQ,0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_tokify (AH = 0Ch or 0Dh)
;
; DOS_UTL_TOKEN1 (0Ch) performs generic parsing, which means that only
; tokens separated by whitespace (or the switch char) will be returned, and
; they will all be identified "generically" as CLS_STR.
;
; DOS_UTL_TOKEN2 (0Dh) performs BASIC parsing, which returns all tokens,
; even whitespace sequences (CLS_WHITE).
;
; Inputs:
;	AH = DOS_UTL_TOKEN1 or DOS_UTL_TOKEN2 (which must follow TOKEN1, so
;	that TOKEN2 minus AH is TOKTYPE_GENERIC for TOKEN1 and TOKTYPE_BASIC
;	for TOKEN2)
;	REG_CL = length of string
;	REG_DS:REG_SI -> string to "tokify"
;	REG_ES:REG_DI -> TOKBUF (to be filled with token info)
;
; Outputs:
;	Carry clear if tokens found; AX = # tokens, TOKBUF updated
;	Carry set if no tokens found
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, TMP_AX, TMP_CX
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_tokify,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	mov	al,DOS_UTL_TOKEN2
	sub	al,ah			; AL = TOKTYPE
	mov	bx,[scb_active]
	mov	bl,[bx].SCB_SWCHAR
	mov	[bp].TMP_BL,bl		; TMP_BL = switch char
	mov	[bp].TMP_BH,al		; TMP_BH = TOKTYPE
	mov	ds,[bp].REG_DS		; DS:SI -> string
	ASSUME	DS:NOTHING
	mov	es,[bp].REG_ES		; ES:DI -> TOKBUF
	ASSUME	ES:NOTHING
	mov	ch,0
	mov	[bp].TMP_CX,cx		; TMP_CX = length

	sub	bx,bx			; BX = token index
	cbw				; AH = initial classification (0)
	test	al,TOKTYPE_GENERIC
	mov	al,-1
	jz	tf0			; for generic parsing
	mov	al,NOT CLS_WHITE	; we're not interested in whitespace
tf0:	mov	[bp].TMP_AL,al
	jmp	tf8			; dive in
;
; Starting a new token.
;
tf1:	lea	dx,[si-1]		; DX = start of token
tf2:	lodsb
	mov	ch,ah
	dec	word ptr [bp].TMP_CX
	jl	tf2a			; end of input
;
; In BASIC, an apostrophe outside of quotes starts a remark (like REM),
; so the rest of the input is ignored.
;
	cmp	al,CHR_SQUOTE		; apostrophe?
	jne	tf3			; no
	cmp	ah,CLS_DQUOTE		; inside quotes?
	je	tf3			; yes
	test	byte ptr [bp].TMP_BH,TOKTYPE_GENERIC
	jnz	tf3			; generic parsing allows apostrophes
tf2a:	sub	ah,ah			; AH = 0 means we're done
	jmp	short tf6
tf3:	call	tok_classify		; AH = next classification
	test	ch,ch			; still priming the pump?
	jz	tf1			; yes
	cmp	ah,CLS_SYM		; symbol found?
	jne	tf5			; no
;
; Let's merge CLS_SYM with CLS_VAR to make life simpler downstream.
;
	cmp	ch,CLS_VAR
	jne	tf6
	cmp	al,'%'
	jne	tf3b
	mov	ah,CLS_VAR_LONG
	jmp	short tf3e
tf3b:	cmp	al,'$'
	jne	tf3c
	mov	ah,CLS_VAR_STR
	jmp	short tf3e
tf3c:	cmp	al,'!'
	jne	tf3d
	mov	ah,CLS_VAR_DOUBLE	; BASIC-DOS has only one float type
	jmp	short tf3e
tf3d:	cmp	al,'#'
	jne	tf6a
;
; A '#' followed by a digit isn't a type suffix, since a variable can't be
; followed by a number; as in MSBASIC, it begins a file number instead (eg,
; "PRINT#1").
;
	cmp	word ptr [bp].TMP_CX,0	; does anything follow the '#'?
	jle	tf3f			; no
	mov	ah,[si]
	sub	ah,'0'
	cmp	ah,10			; is it a digit?
	mov	ah,CLS_SYM
	jb	tf6a			; yes, so the '#' starts a new token
tf3f:	mov	ah,CLS_VAR_DOUBLE
tf3e:	mov	ch,ah			; change previous classification, too

tf5:	cmp	ah,ch			; any change to classification?
	je	tf2			; no

tf6:	test	ch,[bp].TMP_AL		; any previous classification?
	jz	tf7			; no

tf6a:	mov	al,ch			; AL = previous classification
	lea	cx,[si-1]		; SI = end of token
	sub	cx,dx			; CX = length of token

	cmp	al,CLS_FLOAT OR CLS_SYM	; if an incomplete float is detected
	jne	tf6a1			; convert it to CLS_FLOAT
	mov	al,CLS_FLOAT
;
; Like MSBASIC, a string with no closing quote (which can only happen at the
; end of the input) is a string constant, so we add an implied closing quote
; to its length; code that uses its contents ignores that last character.
;
tf6a1:	cmp	al,CLS_DQUOTE		; unterminated string?
	jne	tf6b			; no
	mov	al,CLS_STR		; yes
	inc	cx

tf6b:	IFDEF	MAXDEBUG
	cmp	byte ptr [bp].TMP_AL,-1
	jne	tf6c
	push	ax
	mov	ah,0
	DPRINTF	<"token: '%.*ls' (%#04x)\r\n">,cx,dx,ds,ax
	pop	ax
tf6c:
	ENDIF	; MAXDEBUG
;
; Update the TOKLET in the TOK_DATA at ES:DI, token index BX.
;
	push	bx
	add	bx,bx
	add	bx,bx			; BX = BX * 4 (size TOKLET)
	mov	es:[di+bx].TOK_DATA.TOKLET_CLS,al
	mov	es:[di+bx].TOK_DATA.TOKLET_LEN,cl
	mov	es:[di+bx].TOK_DATA.TOKLET_OFF,dx
	pop	bx
	inc	bx			; and increment token index

tf7:	test	ah,ah			; all done?
	jz	tf9			; yes

tf8:	cmp	bl,es:[di].TOK_MAX	; room for more tokens?
	jae	tf9			; no
	jmp	tf1			; yes

tf9:	mov	es:[di].TOK_CNT,bl	; update # tokens
	mov	[bp].REG_AX,bx		; return # tokens in AX, too
	cmp	bx,1			; set carry if no tokens
	ret
ENDPROC	utl_tokify

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tok_classify
;
; Classifies a character, given the classification of the characters before it
; (see utl_tokify).
;
; Inputs:
;	AL = character
;	AH = classification of previous character(s)
;
; Outputs:
;	AH = new classification, 0 if none (end of input)
;
; Modifies:
;	AX
;
; Called by:
;	utl_tokify
;
DEFPROC	tok_classify
;
; Check for quotations first.
;
tc1:	cmp	al,CHR_DQUOTE		; double quotes?
	jne	tc1b			; no
	cmp	ah,CLS_DQUOTE		; already inside double quotes?
	mov	ah,CLS_DQUOTE
	jne	tc1a			; no (but we are now)
	mov	ah,CLS_STR		; convert classification to CLS_STR
	mov	ch,ah			; and change previous class to match
tc1a:	ret

tc1b:	cmp	ah,CLS_DQUOTE		; are we inside double quotes?
	jne	tc2			; no
	ret				; yes, so leave classification alone
;
; Take care of whitespace next.
;
tc2:	cmp	al,CHR_SPACE
	je	tc2a
	cmp	al,CHR_TAB
	jne	tc3
tc2a:	mov	ah,CLS_WHITE
	ret
;
; For generic parsing, everything is either whitespace or a string.
;
tc3:	test	byte ptr [bp].TMP_BH,TOKTYPE_GENERIC
	jz	tc4
	cmp	al,'|'			; pipe char?
	je	tc3b			; yes
	cmp	al,'<'			; input redirection char?
	je	tc3b			; yes
	cmp	al,'>'			; output redirection char?
	je	tc3b			; yes
;
; A ':' that begins a token and precedes a '>' (eg, "DIR :> FILE") is just
; an alternative form of '>' (see genRedir), so treat it as whitespace.
;
	cmp	al,':'
	jne	tc3f
	cmp	ah,CLS_WHITE		; does it begin a token?
	jne	tc3f			; no (eg, "DIR A:>FILE")
	cmp	byte ptr [si],'>'	; does '>' follow?
	jne	tc3f			; no
	ret				; yes (AH = CLS_WHITE)
tc3f:	cmp	al,[bp].TMP_BL		; switch char?
	jne	tc3c			; no
	cmp	ah,CLS_WHITE		; any intervening whitespace?
	je	tc3c			; yes
;
; A switch char that follows other characters (eg, "TIME/P") starts a new
; token only if it's '/', since the other switch char ('-'; see SWITCHAR
; and PATHCHAR) may appear in arguments (eg, "MY-FILE.TXT" or "DATE 10-07-26").
;
	cmp	al,'/'
	jne	tc3c
	mov	ah,CLS_VAR		; force a transition
	ret
tc3b:	mov	ah,CLS_SYM
	ret
tc3c:	cmp	ch,CLS_VAR		; did we force a transition?
	jne	tc3d			; no
	mov	ch,CLS_STR		; yes, revert to string
tc3d:	mov	ah,CLS_STR		; and call anything else a string
	ret
;
; Check for digits next.
;
tc4:	cmp	al,'0'
	jb	tc5
	cmp	al,'9'
	ja	tc5
;
; Digits can start CLS_DEC, or continue CLS_OCT, CLS_HEX, CLS_DEC, or CLS_VAR.
; Technically, they can only continue CLS_OCT if < '8', but we'll worry about
; that later, during evaluation.
;
	test	ah,CLS_OCT OR CLS_HEX OR CLS_DEC OR CLS_VAR
	jnz	tc4a
	mov	ah,CLS_DEC		; must be decimal
;
; A '0' that starts a number and precedes an 'x' is the "0x" hex prefix,
; so it's treated like an ampersand (and the 'x' like the 'H' of "&H").
;
	cmp	al,'0'
	jne	tc6a
	cmp	word ptr [bp].TMP_CX,0	; does anything follow the '0'?
	jle	tc6a			; no
	mov	al,[si]
	or	al,20h			; lower-case the next character
	cmp	al,'x'
	jne	tc6a
	mov	ah,CLS_OCT OR CLS_HEX
	ret
tc4a:	cmp	ah,CLS_OCT OR CLS_HEX
	jne	tc4b
	and	ah,CLS_OCT
	jmp	short tc7a		; change previous class and exit
tc4b:	cmp	ah,CLS_FLOAT OR CLS_SYM
	jne	tc6a
	mov	ah,CLS_FLOAT
	jmp	short tc7a		; change previous class and exit
;
; Check for letters next.
;
tc5:	call	upper
	cmp	al,'A'
	jb	tc7			; not a letter
	cmp	al,'Z'
	ja	tc7			; not a letter
;
; If we're on the heels of a decimal number (either integer or float),
; then an 'E' is allowed to indicate an exponent (which makes it definitively
; float).  'D' is also allowed to indicate the exponent of a double-precision
; value, but it makes no difference to us, since ALL our floats are doubles.
;
	cmp	al,'D'			; the letter 'D'?
	je	tc5b			; yes
	cmp	al,'E'			; the letter 'E'?
	jne	tc5c			; no
tc5b:	test	ah,CLS_DEC		; preceded by some decimal value?
	jz	tc5c			; no
	mov	ah,CLS_FLOAT OR CLS_SYM	; definitively float now
	jmp	short tc7a		; change previous class and exit
;
; If we're on the heels of an ampersand, check for letters that determine
; the base of the number ('H' for hex, 'O' for octal); the '0' of a "0x"
; prefix is treated like an ampersand, so 'X' means hex, too.
;
tc5c:	cmp	ah,CLS_OCT OR CLS_HEX	; did we see an ampersand previously?
	jne	tc6			; no
	cmp	al,'H'
	je	tc5c1
	cmp	al,'X'
	jne	tc5d
tc5c1:	and	ah,CLS_HEX
	jmp	short tc7a		; change previous class and exit

tc5d:	cmp	al,'O'
	jne	tc6
	and	ah,CLS_OCT
	jmp	short tc7a		; change previous class and exit
;
; Letters can start or continue CLS_VAR, or continue CLS_HEX if <= 'F';
; however, as with octal numbers, we'll worry about the validity of a hex
; number later, during evaluation.
;
tc6:	test	ah,CLS_HEX OR CLS_VAR
	jnz	tc6a
	mov	ah,CLS_VAR		; must be a variable
tc6a:	ret
;
; Periods can be a decimal point, so it can start or continue CLS_DEC,
; or continue CLS_VAR.
;
tc7:	cmp	al,'.'
	jne	tc7c
	test	ah,CLS_VAR
	jnz	tc7b
	test	ah,CLS_DEC		; continuing a decimal number?
	mov	ah,CLS_FLOAT		; update current class
	jz	tc7b			; no (eg, ".5" starts a new number)
tc7a:	mov	ch,ah			; change previous class, too
tc7b:	ret
;
; Similarly, '+' and '-' can be embedded in the exponent of a float, but ONLY
; if they immediately follow an exponent symbol ('E' or 'D').
;
tc7c:	cmp	al,'+'
	je	tc7d
	cmp	al,'-'
	jne	tc8
tc7d:	cmp	ah,CLS_FLOAT OR CLS_SYM
	jne	tc8
	mov	ah,CLS_FLOAT
	jmp	tc7a
;
; Ampersands are leading characters for hex and octal values.
;
tc8:	cmp	al,'&'			; leading char for hex or octal?
	jne	tc9			; no
	mov	ah,CLS_OCT OR CLS_HEX
	ret
;
; A type suffix on a numeric constant ('#' or '!' for floating-point, '%'
; for integer) ends the constant and is otherwise ignored (like whitespace).
;
tc9:	cmp	ah,CLS_DEC		; on the heels of a decimal or float?
	jb	tc9c			; no
	cmp	ah,CLS_FLOAT
	ja	tc9c			; no
	cmp	al,'%'
	jne	tc9a
	cmp	ah,CLS_DEC		; integer suffix on an integer?
	je	tc9b			; yes
tc9a:	cmp	al,'#'
	je	tc9a1
	cmp	al,'!'
	jne	tc9c
tc9a1:	mov	ch,CLS_FLOAT		; the constant is floating-point
tc9b:	mov	ah,CLS_WHITE
	ret
;
; Everything else is just a symbol at this point.
;
tc9c:	mov	ah,CLS_SYM
	ret
ENDPROC	tok_classify

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_tokid (AH = 0Eh)
;
; The main advantage of this function is that, by requiring the TOKTBL
; to be sorted, it can use a binary search to find the token faster.  For
; small token tables, that's probably insignificant, but for larger tables
; (eg, BASIC keywords), the difference will presumably add up.
;
; Inputs:
;	REG_CX = token length
;	REG_DS:REG_SI -> token
;	REG_CS:REG_DX -> TOKTBL followed by sorted array of TOKDEFs
;
; Outputs:
;	If carry clear, REG_AX = ID (TOKDEF_ID), REG_SI = offset of TOKDEF
;	If carry set, token not found, REG_AX = 0
;
; Modifies:
;	AX, BX, CX, DX, DI, DS, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_tokid,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	mov	ds,[bp].REG_DS		; DS:SI -> token (length CX)
	mov	di,dx
	mov	es,[bp].REG_CS		; ES:DI -> TOKTBL (from CS:DX)
	ASSUME	DS:NOTHING, ES:NOTHING

	mov	byte ptr [bp].TMP_BL,0	; TMP_BL = top index
	mov	dx,es:[di]		; DL = # TOKDEFs
					; DH = size of TOKDEF
	add	di,2			; ES:DI -> 1st TOKDEF

td0:	mov	ax,-1
	cmp	[bp].TMP_BL,dl		; top index = bottom index?
	stc
	je	td9			; yes, no match
	mov	bl,dl
	mov	bh,0
	add	bl,[bp].TMP_BL
	shr	bx,1			; BL = index of midpoint

	push	bx
	mov	al,dh			; AL = size TOKDEF
	mul	bl			; BL = index of TOKDEF
	xchg	bx,ax			; BX = offset of TOKDEF
	mov	ch,es:[di+bx].TOKDEF_LEN; CH = length of current token
	mov	ah,cl			; CL is saved in AH
	push	si
	push	di
	mov	di,es:[di+bx].TOKDEF_OFF; ES:DI -> current token
td1:	lodsb
	call	upper
	scasb				; compare input to current
	jne	td3
	sub	cx,0101h
	jz	td3			; match!
	test	cl,cl
	stc
	jz	td3			; if CL exhausted, input < current
	test	ch,ch
	jz	td3			; if CH exhausted, input > current
	jmp	td1

td3:	pop	di
	pop	si
	jcxz	td8
;
; If carry is set, set the bottom range to BX, otherwise set the top range
;
	pop	bx			; BL = index of token we just tested
	mov	cl,ah			; restore CL from AH
	jnc	td4
	mov	dl,bl			; new bottom is middle
	jmp	td0
td4:	inc	bx
	mov	[bp].TMP_BL,bl		; new top is middle + 1
	jmp	td0

td8:	sub	ax,ax			; zero AX (and carry, too)
	mov	al,es:[di+bx].TOKDEF_ID	; AX = token ID
	lea	dx,[di+bx]		; DX -> TOKDEF
	pop	bx			; toss BX from stack

td9:	jnc	td9a
	mov	ax,0
	jmp	short td9b

td9a:	mov	[bp].REG_SI,dx
td9b:	mov	[bp].REG_AX,ax

	ret
ENDPROC	utl_tokid

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_parsesw (AH = 0Fh)
;
; Switch tokens start with the system's switch char and may contain 1 or more
; alphanumeric characters, each of which is converted to a bit in either
; PSP_DIGITS or PSP_LETTERS.
;
; Actually, alphanumeric is not entirely true anymore: in PSP_DIGITS, we now
; capture anything from '0' to '?'.  Any other character in a switch token (eg,
; the dots in "CD ../..") is recorded as a '?', and so is a switch char with
; nothing after it, so that the caller can reject them.
;
; A symbol (eg, the pipe in "DIR /W | SORT /R") ends the tokens to parse.
;
; Inputs:
;	REG_DL = 1st token to parse
;	REG_DH = # non-switch tokens to parse (0 for no limit); eg, 1 ends
;	the parse at the first one, leaving any switches after it unparsed
;	REG_ES:REG_DI -> TOKBUF (filled with token info)
;
; Outputs:
;	PSP_DIGITS, PSP_LETTERS updated
;	REG_DL set to first non-switch token
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_parsesw,DOS
	sti
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	mov	ch,[bx].SCB_SWCHAR	; CH = switch char
	mov	es,[bx].SCB_PSP
	ASSUME	ES:NOTHING
	sub	ax,ax
	push	di
	mov	di,PSP_DIGITS
	stosw				; zero PSP_DIGITS
	stosw				; zero PSP_LETTERS.LW
	stosw				; zero PSP_LETTERS.HW
	xchg	bx,ax			; BX = 0
	mov	dx,[bp].REG_DX		; DL = token index
	mov	bl,dl			; BX = token index
	mov	ds,[bp].REG_ES
	pop	di			; DS:DI -> TOKBUF
	ASSUME	DS:NOTHING
pw1:	cmp	bl,[di].TOK_CNT
	jae	pw9
	push	bx
	add	bx,bx
	add	bx,bx			; BX = BX * 4 (size TOKLET)
	ASSERT	<size TOKLET>,EQ,4
	mov	si,[di].TOK_DATA[bx].TOKLET_OFF
	mov	al,[di].TOK_DATA[bx].TOKLET_LEN
	mov	ah,0
	add	ax,si
	mov	[bp].TMP_AX,ax		; TMP_AX -> end of token
	cmp	[di].TOK_DATA[bx].TOKLET_CLS,CLS_SYM
	pop	bx
	je	pw9			; a symbol (eg, a pipe) ends the command
	lodsb
	cmp	al,ch			; starts with switch char?
	jne	pw7			; no
	push	di
;
; The loop always examines a character, so a switch char with nothing after it
; examines whatever ended the token, which is never alphanumeric.
;
pw2:	lodsb				; consume option chars
	cmp	al,'a'
	jb	pw3
	sub	al,20h
pw3:	mov	di,PSP_DIGITS
	sub	al,'0'
	jb	pw6			; not alphanumeric
	cmp	al,16			; in the range of PSP_DIGITS?
	jb	pw4			; yes
	sub	al,'A'-'0'
	jb	pw6			; not alphanumeric
	scasw				; DI = PSP_LETTERS
	cmp	al,16			; in the range of the first 16?
	jb	pw4			; yes
	sub	al,16
	scasw				; DI = PSP_LETTERS+2
	cmp	al,10			; in the range of the next 10?
	jb	pw4			; yes
pw6:	mov	al,'?'-'0'		; not a valid switch character
	mov	di,PSP_DIGITS
pw4:	mov	cl,al
	mov	ax,1
	shl	ax,cl
	or	es:[di],ax		; set bit in word at ES:DI
	cmp	si,[bp].TMP_AX		; end of token?
	jb	pw2			; no, go back for more option chars
	pop	di
	jmp	short pw8a		; (switches aren't counted)
pw7:	test	dl,dl			; already find a non-switch token?
	js	pw8			; yes
	mov	dl,bl			; no, so remember this one
	or	dl,80h			; mark it
pw8:	dec	dh			; have we reached the limit?
	jz	pw9			; yes
pw8a:	inc	bx			; advance token index
	jmp	pw1			; keep looping
pw9:	test	dl,dl			; already find a non-switch token?
	js	pw10			; yes
	mov	dl,bl			; no, so remember this one
pw10:	and	dl,7Fh			; unmark it (and clear carry)
	mov	[bp].REG_DL,dl		; return first non-switch token
	ret
ENDPROC	utl_parsesw

DOS	ends

	end
