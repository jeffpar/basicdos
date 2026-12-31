;
; BASIC-DOS Console I/O Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	BIOSAPI equ 1
	BIOSKEY equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc
	include	parser.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data,scb_active>
	EXTNEAR	<strlen,upper,sfb_get,sfb_read,sfb_write,dev_request>
	EXTNEAR	<flush_stdin,stdin_status,msc_readctrlc>
	EXTWORD	<FUNCTBL>

	ASSUME	CS:DOS, DS:DOS, ES:DOS, SS:NOTHING
;
; An EDIT_KEYS entry (defined before read_line uses it, since MASM 4.00 has a
; phase error with forward references to its size and fields).
;
EDITKEY		struc
EK_KEY		db	?		; control character
EK_FUNC		dw	?		; its handler
EDITKEY		ends

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_echo (REG_AH = 01h)
;
; Reads a character from the console and echoes it; checks for CTRLC.
;
; Inputs:
;	None
;
; Outputs:
;	AL = character from console; if AL = CHR_CTRLC, issues INT_DOSCTRLC
;
; Modifies:
;	AX
;
; Called by:
;	FUNCTBL
;
DEFPROC	tty_echo,DOS
	call	tty_read
	jc	te9
	call	write_char
	mov	[bp].REG_AL,AL
te9:	ret
ENDPROC	tty_echo

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_write (REG_AH = 02h)
;
; Writes the character in REG_DL to the console (STDOUT).
;
; Inputs:
;	REG_DL = character to write
;
; Outputs:
;	Writes character to console; if CTRLC detected, issues INT_DOSCTRLC
;
; Modifies:
;	AX, SI
;
; Called by:
;	FUNCTBL, tty_io
;
DEFPROC	tty_write,DOS
	mov	al,[bp].REG_DL
	jmp	write_char
ENDPROC	tty_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; aux_read (REG_AH = 03h)
;
; Reads a character from STDAUX into REG_AL.
;
; Inputs:
;	None
;
; Outputs:
;	AL = character from STDAUX
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	FUNCTBL
;
DEFPROC	aux_read,DOS
	mov	bx,STDAUX
	call	sfb_get			; BX -> SFB
	jc	pw9
	push	ss
	pop	es
	lea	dx,[bp].REG_AL		; ES:DX -> REG_AL
	mov	cx,1
	mov	al,IO_COOKED
	jmp	sfb_read
ENDPROC	aux_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; aux_write (REG_AH = 04h)
;
; Writes the character in REG_DL to STDAUX (using prn_write's pw1 entry).
;
; Inputs:
;	REG_DL = character to write
;
; Outputs:
;	Writes character to STDAUX
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	aux_write,DOS
	mov	bx,STDAUX
	jmp	short pw1
ENDPROC	aux_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; prn_write (REG_AH = 05h)
;
; Writes the character in REG_DL to STDPRN.  Its pw1 entry (used by aux_write)
; writes to the handle in BX instead.
;
; Inputs:
;	REG_DL = character to write
;
; Outputs:
;	Writes character to STDPRN
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	aux_read (via pw9), aux_write (via pw1), FUNCTBL
;
DEFPROC	prn_write,DOS
	mov	bx,STDPRN
pw1:	call	sfb_get			; BX -> SFB
	jc	pw9
	push	ss
	pop	ds
	ASSUME	DS:NOTHING
	lea	si,[bp].REG_DL		; DS:SI -> REG_DL
	mov	cx,1
	mov	al,IO_COOKED
	jmp	sfb_write
pw9:	ret
ENDPROC	prn_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_io (REG_AH = 06h)
;
; Performs direct console I/O: if DL is 0FFh, it reads a character without
; waiting (ZF is set in REG_FL if none is available); otherwise, it writes the
; character in DL.
;
; Inputs:
;	DL = 0FFh for input check
;	DL = character to output otherwise
;
; Outputs:
;	AL = input character if ZF clear; no CTRLC checking is performed
;
; Modifies:
;	AX
;
; Called by:
;	FUNCTBL
;
DEFPROC	tty_io,DOS
	cmp	dl,0FFh			; input request?
	jne	tty_write		; no, so write the character
	mov	al,IO_DIRECT
	or	[bp].REG_FL,FL_ZERO
	call	read_char
	jc	tio0
	mov	[bp].REG_AL,al
	and	[bp].REG_FL,NOT FL_ZERO
tio0:	clc
	ret
ENDPROC	tty_io

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_in (REG_AH = 07h)
;
; Reads a character from the console without echo or CTRLC checking.
;
; Inputs:
;	None
;
; Outputs:
;	AL = character from console; no CTRLC checking is performed
;
; Modifies:
;	AX
;
; Called by:
;	FUNCTBL
;
DEFPROC	tty_in,DOS
	mov	al,IO_RAW
	jmp	short ttr1
ENDPROC	tty_in

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_read (REG_AH = 08h)
;
; Reads a character from the console without echo.  Its ttr1 entry (used by
; tty_in) reads with the I/O mode in AL.
;
; Inputs:
;	None
;
; Outputs:
;	AL = character from console; if AL = CHR_CTRLC, issues INT_DOSCTRLC
;
; Modifies:
;	AX
;
; Called by:
;	FUNCTBL, read_line, tty_echo, tty_in (via ttr1)
;
DEFPROC	tty_read,DOS
	mov	al,IO_COOKED
ttr1:	call	read_char		; TODO: deal with carry set on ABORT?
	mov	[bp].REG_AL,al
	ret
ENDPROC	tty_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_print (REG_AH = 09h)
;
; Writes a $-terminated string to the console (STDOUT).
;
; Inputs:
;	REG_DS:DX -> $-terminated string to print
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI, DS
;
; Called by:
;	FUNCTBL
;
DEFPROC	tty_print,DOS
	mov	ds,[bp].REG_DS		; DS:SI -> string
	mov	si,dx
	mov	al,'$'
	call	strlen
	xchg	cx,ax			; CX = length
	jmp	write_string
ENDPROC	tty_print

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_input (REG_AH = 0Ah)
;
; Reads a CHR_RETURN-terminated line of console input into INPBUF.
;
; If INPBUF.INP_MAX is zero, INP_CNT will be set to zero, no data will be
; returned, and the call will return immediately.  If INPBUF.INP_MAX is one,
; no data except CHR_RETURN will be returned, and INP_CNT will be zero.
;
; Note that INP_MAX is limited to 255 and therefore INP_CNT is limited to 254.
;
; Inputs:
;	REG_DS:REG_DX -> INPBUF with INP_MAX preset to max chars
;
; Outputs:
;	Characters are stored in INPBUF.INP_DATA (including the CHR_RETURN);
;	INP_CNT is set to the number of characters (excluding the CHR_RETURN)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	tty_input,DOS
	mov	byte ptr [bp].TMP_AH,0	; TMP_AH = 0 for normal input
	jmp	read_line		; TODO: deal with carry set on ABORT?
ENDPROC	tty_input

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_add
;
; This either replaces or inserts a character at BX, depending on the
; insert flag (0 or 1) in TMP_BX.  Replacing is allowed only if BL + 1 < MAX,
; inserting is allowed only if DH + 1 < MAX, and neither is allowed if the
; display length could exceed 255.
;
; Inputs:
;	AL = character
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX, DH, and input buffer updated as needed
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	read_line
;
DEFPROC	con_add,near
	push	ax
	mov	cl,dh
	call	con_getlen		; CH = current display length
	pop	ax
	mov	ah,[bp].TMP_BL		; AH = 0 or 1
	cmp	bl,dh			; cursor at the end?
	jb	ca0			; no
	mov	ah,1			; AH = 1
ca0:	cmp	al,CHR_SPACE
	jae	ca1
	inc	ah			; worst case for a control char
ca1:	cmp	al,CHR_TAB
	jne	ca2
	mov	ah,8			; AH = 8 (worst case for a tab)
ca2:	add	ch,ah			; could this overflow display length?
	jc	ca9			; yes
	mov	cx,[bp].TMP_BX		; CX = 0 (replace) or 1 (insert)
	mov	ah,bl
	jcxz	ca3
	mov	ah,dh
ca3:	inc	ah
	cmp	ah,es:[di]
	cmc
	jb	ca9
	mov	[bp].TMP_AL,cl		; TMP_AL = 0 (replace) or 1 (insert)
	call	con_modify		; replace/insert character (AL) at BX
ca9:	ret
ENDPROC	con_add

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_back (con_fwd)
;
; Moves the cursor back (or forward) the specified number of columns.
;
; Inputs:
;	CL = # of columns to move back (or forward)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX
;
; Called by:
;	con_beg, con_end (via con_fwd), con_left, con_modify
;
DEFPROC	con_back
	mov	ch,0
	neg	cx
	DEFLBL	con_fwd,near
	jcxz	cbk9
	mov	al,IOCTL_MOVCUR
	call	con_ioctl
cbk9:	ret
ENDPROC	con_back

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_beg
;
; Rewinds the cursor to the beginning.  Used to implement HOME (CTRLA).
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX updated as needed
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	read_line
;
DEFPROC	con_beg
	call	con_getclen		; CH = total length, CL = length delta
	sub	bx,bx			; update buffer position
	mov	cl,ch
	jmp	con_back		; move cursor back CL characters
ENDPROC	con_beg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_clear
;
; Clears all the characters from cursor to end.  Used to implement CTRL_END.
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX and DH updated as needed (no characters in the buffer are modified)
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	read_line
;
DEFPROC	con_clear
	push	bx
	call	con_getelen		; CH = display length to end
	push	cx
	call	con_end
	pop	cx
	call	con_bs			; erase CH display positions
	pop	bx			; position prior to con_end
	mov	dh,bl			; set displayed characters to BL
	ret
ENDPROC	con_clear

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_bksp
;
; Deletes the character, if any, preceding the cursor.  Used to implement
; BACKSPACE (and CHR_DEL, which many terminals send for BACKSPACE).
;
; Inputs, Outputs, Modifies:
;	Same as con_del
;
; Called by:
;	read_line (via EDIT_KEYS)
;
DEFPROC	con_bksp
	call	con_left
	jnc	con_del			; carry clear if character to delete
	ret
ENDPROC	con_bksp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_del
;
; Deletes the character, if any, underneath the cursor.  Used to implement
; DEL (CTRLG) and BACKSPACE.
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX, DH, and input buffer updated as needed
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	read_line
;
DEFPROC	con_del
	cmp	bl,dh			; anything displayed at position?
	jae	cd9			; no
	mov	byte ptr [bp].TMP_AL,-1	; TMP_AL = -1 (delete)
	call	con_modify		; delete character at BX
	dec	dh			; reduce # displayed characters
cd9:	ret
ENDPROC	con_del

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_end
;
; Advances the cursor to the end of displayed characters.  Used to implement
; END (CTRLF), ESC (which must advance to the end before calling con_erase),
; and RETURN.
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX updated as needed
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	con_clear, con_recall, read_line
;
DEFPROC	con_end
	call	con_getelen
	mov	cl,ch
	mov	ch,0
	call	con_fwd
	mov	bl,dh
	ret
ENDPROC	con_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_esc
;
; Erases all the characters.  Used to implement ESC (and DOWN without
; editing notifications).
;
; Inputs, Outputs, Modifies:
;	Same as con_erase
;
; Called by:
;	read_line (via EDIT_KEYS)
;
DEFPROC	con_esc
	call	con_end
ENDPROC	con_esc				; (falls into con_erase)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_erase, con_erase1, con_bs
;
; Erases all the characters preceding the cursor.  Used to implement ESC
; (and DOWN and CTRLX) by first calling con_end.  read_line calls con_erase1
; with CH = their display length (from con_getclen), and con_clear calls
; con_bs to erase CH display positions.
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX and DH updated as needed (no characters in the buffer are modified)
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	con_clear (con_bs), con_esc (falls into it), read_line
;
DEFPROC	con_erase
	call	con_getclen		; CH = display length to cursor
	DEFLBL	con_erase1,near
	sub	dh,bl			; reduce displayed characters by BL
	sub	bx,bx			; and reset BX
	DEFLBL	con_bs,near		; (con_clear erases CH positions here)
	mov	cl,ch
	mov	ch,0
	jcxz	cer9
	mov	al,CHR_BACKSPACE
cer1:	call	write_char
	loop	cer1
cer9:	ret
ENDPROC	con_erase

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_gettype
;
; Returns the type of the character at BX in the input buffer, so that word
; movement (see con_cword) can find word boundaries.
;
; Inputs:
;	BX = # characters preceding cursor
;	ES:DI -> input buffer
;
; Outputs:
;	AH = 1 if character at BX is letter or number, 0 if not.
;
; Modifies:
;	AX
;
; Called by:
;	con_cword
;
DEFPROC	con_gettype
	mov	al,es:[di].INP_DATA[bx]
	mov	ah,0
	cmp	al,'0'
	jb	cgt9
	cmp	al,'9'
	jbe	cgt2
	call	upper
	cmp	al,'A'
	jb	cgt9
	cmp	al,'Z'
	ja	cgt9
cgt2:	inc	ah
cgt9:	ret
ENDPROC	con_gettype

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_getclen, con_getlen
;
; Gets the display length of all characters preceding the cursor (or of the
; first CL characters, for con_getlen).
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	CH = total length, CL = length delta of final character
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	con_add (con_getlen), con_beg, con_erase, con_left, read_line
;
DEFPROC	con_getclen
	mov	cl,bl			; CL = # of characters
	DEFLBL	con_getlen,near
	lea	si,[di].INP_DATA	; ES:SI -> all characters
	mov	al,IOCTL_GETLEN		; DL = starting column
	call	con_ioctl		; get display length values in AX
	xchg	cx,ax			; CH = total length, CL = length delta
	ret
ENDPROC	con_getclen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_getelen
;
; Gets the display length of all characters from cursor to end.
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	CH = total length, CL = length delta of final character
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	con_clear, con_end, con_modify
;
DEFPROC	con_getelen
	push	dx
	push	ax
	mov	al,IOCTL_GETPOS
	call	con_ioctl
	mov	cl,dh
	sub	cl,bl			; CX = # displayed chars at position
	mov	dl,al			; DL = current position
	lea	si,[di].INP_DATA[bx]	; ES:SI -> characters at position
	mov	al,IOCTL_GETLEN
	call	con_ioctl		; get display length values in AX
	mov	ch,ah			; CH = display length from position
	pop	ax
	mov	ah,dl
	pop	dx
	ret
ENDPROC	con_getelen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_left
;
; Moves the cursor back one character.  Used to implement LEFT (CTRLS)
; and BACKSPACE (CTRLH).
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	Carry set if no change; otherwise, BX updated
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	con_lword, read_line
;
DEFPROC	con_left
	cmp	bx,1			; any data to the left?
	jb	cl9			; no
	call	con_getclen		; CH = total length, CL = length delta
	dec	bx			; update buffer position
	call	con_back		; move cursor back CL display positions
	ASSERT	NC
cl9:	ret
ENDPROC	con_left

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_next
;
; Used by con_right and con_end to advance the cursor, using the character
; in AL, and ensuring we stay within the limits of the input buffer.
;
; Inputs:
;	AL = character
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX, DH, and input buffer updated as needed
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	con_right
;
DEFPROC	con_next,near
	mov	ah,es:[di].INP_MAX	; AH = max count
	sub	ah,bl			; AH = space remaining
	cmp	ah,1			; room for at least one more?
	jb	cn9			; no
	mov	byte ptr [bp].TMP_AL,0	; TMP_AL = 0 (replace)
	call	con_modify		; replace (AL) at BX
cn9:	ret
ENDPROC	con_next

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_out
;
; Displays a character of the input buffer, using write_char.  As in PC DOS,
; CONTROL characters other than TAB are displayed as "^" + char (eg, LINEFEED
; as "^J"), since the console displays them as glyphs otherwise, and the
; buffer's display length (see IOCTL_GETLEN) counts them as two characters.
;
; Inputs:
;	AL = character
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	con_modify
;
DEFPROC	con_out
	cmp	al,CHR_SPACE		; CONTROL character?
	jae	co9			; no
	cmp	al,CHR_TAB		; TAB?
	je	co9			; yes (the console expands it)
	push	ax
	mov	al,'^'
	call	write_char
	pop	ax
	add	al,'@'
co9:	jmp	write_char
ENDPROC	con_out

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_recall
;
; Moves the cursor to the end of available characters.  Used to implement
; RECALL (F3 and CTRLE).
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX and DH updated as needed
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	read_line
;
DEFPROC	con_recall
;
; Calling con_end is optional, and in fact, we didn't before con_end existed,
; but now that it does, it's more efficient to jump to the end of displayed
; characters before moving rightward to the end of available characters.
;
	call	con_end
cr1:	call	con_right
	jnc	cr1
	ret
ENDPROC	con_recall

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_right
;
; Moves the cursor right by (re)displaying the character, if any, underneath
; the cursor.  Used to implement RIGHT (CTRLD) and RECALL (F3 and CTRLE).
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX and DH updated as needed
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	con_recall, con_rword, read_line
;
DEFPROC	con_right
	cmp	bl,es:[di].INP_CNT	; more existing chars?
	cmc
	jb	cr9			; no, ignore movement
	mov	al,es:[di].INP_DATA[bx]	; yes, fetch next character
	call	con_next		; and (re)display it
cr9:	ret
ENDPROC	con_right

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_cword
;
; Compares current char to previous, looking for word transition.
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	Carry clear if no transition yet
;
; Modifies:
;	AX, CX
;
; Called by:
;	con_lword, con_rword
;
DEFPROC	con_cword
	call	con_gettype		; AH = 1 if digit or letter
	xchg	cx,ax			; save in CH
	dec	bx			; examine previous char
	call	con_gettype		; AH = 1 if digit or letter
	inc	bx			; restore BX
	sub	ah,ch			; AH -= CH
	ret
ENDPROC	con_cword

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_lword
;
; Moves the cursor backward one word.  Used to implement CTRL_LEFT (CTRLW).
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX updated as needed
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	read_line
;
DEFPROC	con_lword
	call	con_left
	jc	clw9
	test	bx,bx			; any (more) data to the left?
	jz	clw9			; no
	call	con_cword
	jae	con_lword
clw9:	ret
ENDPROC	con_lword

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_rword
;
; Moves the cursor forward one word.  Used to implement CTRL_RIGHT (CTRLR).
;
; Inputs:
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX updated as needed
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	read_line
;
DEFPROC	con_rword
	call	con_right
	jc	crw9
	cmp	bl,es:[di].INP_CNT	; any (more) data to the right?
	jnc	crw9			; no
	call	con_cword
	jae	con_rword
crw9:	ret
ENDPROC	con_rword

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_ins
;
; Toggles insert mode.  Used to implement INS.
;
; Inputs:
;	TMP_BL = 0 (replace) or 1 (insert)
;
; Outputs:
;	TMP_BL toggled
;
; Modifies:
;	AX, CX
;
; Called by:
;	read_line (via EDIT_KEYS)
;
DEFPROC	con_ins
	xor	byte ptr [bp].TMP_BL,1	; toggle insert mode
	mov	cl,[bp].TMP_BL
	DEFLBL	con_setins,near		; (read_line sets insert mode CL here)
	mov	al,IOCTL_SETINS
ENDPROC	con_ins				; (falls into con_ioctl)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_ioctl
;
; Issues a console IOCTL (DOS_HDL_IOCTL on STDIN) for the line editor; if the
; IOCTL fails (eg, STDIN is redirected), the result is zero.
;
; Inputs:
;	AL = IOCTL function (eg, IOCTL_GETPOS, IOCTL_GETLEN, etc)
;	CX = length (for IOCTL_GETLEN or IOCTL_MOVCUR)
;	DL = starting position (from IOCTL_GETPOS)
;	ES:SI -> data (for IOCTL_GETLEN only)
;
; Outputs:
;	AX = position (for IOCTL_GETPOS) or length (for IOCTL_GETLEN)
;
; Modifies:
;	AX
;
; Called by:
;	con_back, con_getclen, con_getelen, con_ins (falls into it),
;	con_modify, read_line
;
DEFPROC	con_ioctl,DOS
	push	bx
	push	dx
	push	ds
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	mov	bx,STDIN
	DOSUTIL	HDLCTL			; issue DOS_HDL_IOCTL as a DOSUTIL call
	xchg	ax,dx			; move result from DX to AX
	jnc	ioc9
	sub	ax,ax			; default value (STDIN redirected?)
ioc9:	pop	ds
	pop	dx
	pop	bx
	ret
ENDPROC	con_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_modify
;
; Inserts, replaces, or deletes a character at the cursor (according to
; TMP_AL), and then redisplays the rest of the line and moves the cursor back.
;
; Inputs:
;	AL = character
;	TMP_AL = 1 to insert, 0 to replace, -1 to delete
;	BX = # characters preceding cursor
;	DH = # characters displayed
;	DL = starting column (required for display length calculations)
;	ES:DI -> input buffer
;
; Outputs:
;	BX, DH, and input buffer updated as needed
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	con_add, con_del, con_next
;
DEFPROC	con_modify
	push	dx
	call	con_getelen		; CH = display length to end
	mov	dl,ah			; DL = position of cursor

	cmp	byte ptr [bp].TMP_AL,0
	jl	cm3
	jz	cm2
;
; Insert character at BX with AL and increment BX.
;
	push	ax
	push	bx
	inc	byte ptr es:[di].INP_CNT
cm1:	xchg	al,es:[di].INP_DATA[bx]
	inc	bx
	cmp	bl,es:[di].INP_CNT
	jb	cm1
	cmp	bl,dh			; have we added to displayed chars?
	jbe	cm11			; no
	inc	dh			; yes
cm11:	pop	bx
	pop	ax
	inc	bx
	inc	cx			; adjust length of displayed chars
	jmp	short cm7
;
; Replace character at BX with AL and increment BX.
;
cm2:	mov	es:[di].INP_DATA[bx],al
	call	con_out			; AL = char to display
	inc	bx
	cmp	bl,es:[di].INP_CNT	; have we extended existing chars?
	jbe	cm2a			; no
	mov	es:[di].INP_CNT,bl	; yes
cm2a:	cmp	bl,dh			; have we added to displayed chars?
	jbe	cm7			; no
	inc	dh			; yes
	jmp	short cm9
;
; Delete character at BX, shifting all higher characters down.
;
cm3:	push	bx
	dec	byte ptr es:[di].INP_CNT
	jmp	short cm3b
cm3a:	inc	bx			; start shifting characters down
	mov	al,es:[di].INP_DATA[bx]
	mov	es:[di].INP_DATA[bx-1],al
cm3b:	cmp	bl,es:[di].INP_CNT
	jb	cm3a
	pop	bx
	dec	cx			; adjust length of displayed chars
;
; Redisplay CL characters at SI (and position DL) if display length changed.
;
cm7:	mov	al,IOCTL_GETLEN
	call	con_ioctl		; get display lengths in AX
	cmp	ah,ch			; any change in total display length?
	jne	cm7a			; yes
	cmp	byte ptr [bp].TMP_AL,0	; no, was this a simple replacement?
	je	cm9			; yes, we're done
cm7a:	test	cl,cl
	jz	cm7d
	push	si
	cmp	byte ptr [bp].TMP_AL,0
	je	cm7c
cm7b:	mov	al,es:[si]
	call	con_out			; AL = char to display
cm7c:	inc	si
	dec	cl
	jnz	cm7b
	pop	si
cm7d:	sub	ch,ah			; is the old display length longer?
	jbe	cm8			; no
	mov	al,CHR_SPACE
cm7e:	call	con_out			; AL = char to display
	inc	ah
	dec	ch
	jnz	cm7e
;
; AH contains the length of all the displayed characters from SI, and that's
; normally how many cols we want to rewind the cursor -- unless TMP_AL >= 0,
; in which case we need to reduce AH by the display length of the single char
; at SI.
;
cm8:	mov	ch,ah			; save original length in CH
	cmp	byte ptr [bp].TMP_AL,0
	jl	cm8a
	mov	cl,1
	mov	al,IOCTL_GETLEN
	call	con_ioctl		; get display lengths in AX
	sub	ch,ah
cm8a:	mov	cl,ch
	call	con_back		; move cursor back CL characters

cm9:	pop	ax			; this would be pop dx
	mov	dl,al			; but we only want to pop DL, not DH
	clc
	ret
ENDPROC	con_modify

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_status (REG_AH = 0Bh)
;
; Returns whether a character is waiting to be read from STDIN (see
; stdin_status); checks for CTRLC, so that a program that only polls for keys
; (eg, MBROT) can be stopped.
;
; Inputs:
;	None
;
; Outputs:
;	REG_AL = 0FFh if a character is waiting, 0 if not; if a CTRLC is
;	pending, issues INT_DOSCTRLC
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	tty_status,DOS
	call	stdin_status		; AL = 0FFh if one is waiting
	mov	[bp].REG_AL,al
;
; Check for a CTRLC last, since one that arrives during the request above can
; be the character that's waiting.
;
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	cmp	[bx].SCB_CTRLC_ACT,0	; CTRLC pending?
	jne	ts9			; yes
	ret
ts9:	jmp	msc_readctrlc		; signal CTRLC (does not return)
ENDPROC	tty_status

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tty_flush (REG_AH = 0Ch)
;
; Discards any type-ahead (see flush_stdin), and then performs input function
; REG_AL (01h, 06h, 07h, 08h, or 0Ah), if any.
;
; Inputs:
;	REG_AL = input function to perform, if any
;	(plus any inputs required by that function)
;
; Outputs:
;	Same as the input function, if any
;
; Modifies:
;	Any
;
; Called by:
;	FUNCTBL
;
DEFPROC	tty_flush,DOS
	call	flush_stdin
	cmp	al,1			; perform one of the allowed functions?
	je	tf2			; yes
	cmp	al,6
	jb	tf9			; no
	cmp	al,8
	jbe	tf2			; yes
	cmp	al,0Ah
	jne	tf9			; no
tf2:	mov	bl,al
	mov	bh,0
	add	bx,bx
	jmp	FUNCTBL[bx]
tf9:	ret
ENDPROC	tty_flush

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_char
;
; Reads a character from STDIN using the I/O mode in AL.
;
; Inputs:
;	AL = IO_RAW, IO_COOKED, or IO_DIRECT
;
; Outputs:
;	If carry clear, AL = character; otherwise, carry set
;
; Modifies:
;	AX
;
; Called by:
;	tty_io, tty_read
;
DEFPROC	read_char,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	es
	push	ax
	mov	bx,STDIN
	call	sfb_get			; BX -> SFB
	jc	rc9
	pop	ax
	push	ax
	mov	dx,sp
	push	ss
	pop	es			; ES:DX -> AX on stack
	mov	cx,1			; request one character from STDIN
	call	sfb_read
rc9:	pop	ax			; AX = character
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	read_char

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_read
;
; Read a line from the console for a handle read (see hdl_read).  As with
; tty_input, characters are echoed and can be edited until ENTER is pressed,
; and then the line is returned with CR/LF.  CTRLZ is not special here (it's
; displayed as "^Z" and returned like any other character); it's up to the
; caller (eg, COPY) to treat it as end-of-file.
;
; Inputs:
;	CX = byte count (must be at least 4)
;	REG_DS:DX -> data buffer
;
; Outputs:
;	Carry clear, AX = bytes read
;
; Modifies:
;	Any
;
; Called by:
;	hdl_read
;
DEFPROC	con_read,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	es,[bp].REG_DS
	mov	di,dx			; ES:DI -> data buffer
	sub	cx,2			; leave room for INP_MAX and INP_CNT
	cmp	cx,255			; since read_line expects an INPBUF
	jbe	crd1
	mov	cx,255
;
; Set INP_CNT to zero as well (CH is zero), since the caller's buffer isn't
; an INPBUF, so it has no previous line for RECALL to display.
;
crd1:	mov	word ptr es:[di].INP_MAX,cx
	push	dx
	mov	byte ptr [bp].TMP_AH,0	; TMP_AH = 0 for normal input
	call	read_line
	pop	dx
	mov	es,[bp].REG_DS
	mov	di,dx			; ES:DI -> data buffer again
	mov	cl,es:[di].INP_CNT
	mov	ch,0
	inc	cx			; CX = # chars, including CR
	lea	si,[di].INP_DATA
	push	ds
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	rep	movsb			; slide the line (and CR) down 2 bytes
	pop	ds
	ASSUME	DS:DOS
	mov	al,CHR_LINEFEED
	stosb				; append LF
	call	write_char		; and display it, too
	xchg	ax,di
	sub	ax,dx			; AX = bytes read (and carry is clear)
	ret
ENDPROC	con_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_line
;
; Internal function for console input (tty_input, REG_AH = 0Ah)
; and line editing (utl_editln, REG_AH = 25h).
;
; Inputs:
;	TMP_AH = 0 for normal input; otherwise, bit 0 is set for editing
;	notifications, bit 1 is set to display the buffer's existing
;	characters (INP_CNT) first, as if they had been recalled, bit 2
;	is set to move the cursor back to position REG_CL after that, bit 3
;	is set to ignore UP (eg, if there's no older command), and bit 4 is
;	set if the characters are still displayed (see TAB below), with the
;	cursor after them and REG_CH = their starting column
;
; Outputs:
;	INP_CNT = # characters entered; for an editing notification, REG_AL
;	is the key (eg, CHR_CTRLE for UP), REG_AH is the cursor position,
;	REG_DL is its starting column, REG_DH is its display length, and the
;	line has been erased, except for TAB, which leaves the line displayed,
;	with the cursor after it
;
; Modifies:
;	Any
;
; Called by:
;	con_read, tty_input, utl_editln
;
DEFPROC	read_line,DOS
	mov	es,[bp].REG_DS
	ASSUME	ES:NOTHING
	mov	di,dx			; ES:DI -> buffer
	sub	bx,bx			; ES:DI+BX+2 -> next buffer position

	cmp	bl,es:[di].INP_MAX	; if no room at all
	je	rlx			; then immediately bail

	sub	cx,cx			; set insert mode OFF
	mov	[bp].TMP_BX,cx		; TMP_BX tracks insert mode
	call	con_setins
	mov	[bp].TMP_DX,ax		; save original insert mode

	mov	al,IOCTL_GETPOS
	call	con_ioctl		; AL = starting column
	xchg	dx,ax			; DL = starting column
	mov	dh,0			; DH = # display characters
	mov	al,[bp].TMP_AH
	test	al,10h			; are the characters still displayed?
	jz	rl0a			; no
	mov	dl,[bp].REG_CH		; DL = their starting column
	mov	dh,es:[di].INP_CNT
	mov	bl,dh			; with the cursor after them
rl0a:	test	al,2			; display existing characters?
	jz	rl1			; no
	call	con_recall		; yes
	test	byte ptr [bp].TMP_AH,4	; restore a cursor position?
	jz	rl1			; no
rl0:	cmp	bl,[bp].REG_CL		; is the cursor past it?
	jbe	rl1			; no
	call	con_left
	jmp	rl0

rl1:	call	tty_read
	jnc	rl2
rlx:	jmp	short rl9
;
; A non-ASCII key (eg, a cursor key) is a null followed by its scan code (see
; pull_kbd in the VKD driver), which we map to the control character that
; edits the line the same way (see SCAN_MAP), ignoring any other such key.
;
rl2:	test	al,al			; non-ASCII key?
	jnz	rl2b			; no
	call	tty_read		; AL = its scan code
	jc	rlx
	xchg	ah,al			; AH = scan code
	push	si
	mov	si,offset SCAN_MAP
rl2c:	lods	byte ptr cs:[si]
	test	al,al			; end of SCAN_MAP?
	jz	rl2d			; yes (AL = 0)
	cmp	ah,al			; scan code match?
	lods	byte ptr cs:[si]	; AL = its control character
	jne	rl2c			; no
rl2d:	pop	si
	test	al,al			; was there a match?
	jz	rl1			; no, so ignore the key

rl2b:	test	byte ptr [bp].TMP_AH,1	; editing notifications?
	jz	rl3			; no
	cmp	al,CHR_CTRLE		; UP?
	jne	rl2e			; no
	test	byte ptr [bp].TMP_AH,8	; is UP ignored?
	jz	rl10			; no, so return key in AX
	jmp	rl1
rl2e:	cmp	al,CHR_CTRLX		; DOWN?
	je	rl10			; yes, return key in AX
	cmp	al,CHR_TAB		; TAB (for completion)?
	je	rl10			; yes, return key in AX
;
; Look for the key in EDIT_KEYS, and call its handler.
;
rl3:	mov	si,offset EDIT_KEYS
	mov	cx,EDIT_NKEYS
rl3a:	cmp	al,cs:[si]		; key match?
	je	rl3b			; yes
	add	si,size EDITKEY
	loop	rl3a
	cmp	al,CHR_RETURN		; no match, so RETURN?
	je	rl8			; yes
;
; When input is redirected, the LF after a line's RETURN is still unread when
; the next line is read, so ignore an LF at the beginning of a line.
;
	cmp	al,CHR_LINEFEED		; LF?
	jne	rl3c			; no
	test	dh,dh			; yes, at the beginning of a line?
	jz	rl1			; yes, so ignore it
rl3c:	call	con_add			; add the character
	jmp	rl1
rl3b:	call	word ptr cs:[si].EK_FUNC
	jmp	rl1
;
; BL indicates the current position within the buffer, and historically
; that's where we'd put the final character (RETURN); however, we now allow
; the cursor to move within the displayed data, so we need to use the end
; of the displayed data (according to DH) as the actual end.
;
rl8:	push	ax
	call	con_end			; BL = # characters displayed
	pop	ax
	mov	es:[di].INP_DATA[bx],al	; store the final character (RETURN)
	call	write_char		; and display it

rl8a:	mov	cx,[bp].TMP_DX		; restore original insert mode
	call	con_setins

rl9:	mov	es:[di].INP_CNT,bl	; return character count in 2nd byte
	ret
;
; For an editing notification, we erase the line (as ESC does), so that the
; caller can display another, and return the characters that were displayed
; (eg, so that COMMAND can use them as a history search prefix), along with
; the cursor position (eg, so that COMMAND can complete a filename there).
; TAB leaves the line displayed, since the completion may not change it, so
; we return what the caller needs to erase it or to edit it again (bit 4).
;
rl10:	mov	ah,bl			; AH = cursor position
	mov	[bp].REG_AX,ax		; return it and the key in AX
	call	con_end			; BL = # characters displayed
	call	con_getclen		; CH = display length
	mov	dh,ch
	mov	[bp].REG_DX,dx		; return it and the starting column
	cmp	byte ptr [bp].REG_AL,CHR_TAB
	je	rl8a			; TAB
	push	bx
	call	con_erase1
	pop	bx
	jmp	rl8a
ENDPROC	read_line

	DEFLBL	EDIT_KEYS,byte		; control keys that edit (see rl3)
	EDITKEY	<CHR_DEL,con_bksp>	; BACKSPACE on many terminals
	EDITKEY	<CHR_CTRLG,con_del>	; alias for DEL
	EDITKEY	<CHR_BACKSPACE,con_bksp>	; aka CTRLH
	EDITKEY	<CHR_ESCAPE,con_esc>
	EDITKEY	<CHR_CTRLX,con_esc>	; alias for DOWN
	EDITKEY	<CHR_CTRLS,con_left>	; alias for LEFT
	EDITKEY	<CHR_CTRLW,con_beg>	; alias for HOME
	EDITKEY	<CHR_CTRLR,con_end>	; alias for END
	EDITKEY	<CHR_CTRLD,con_right>	; alias for RIGHT and F1
	EDITKEY	<CHR_CTRLK,con_clear>	; alias for CTRL_END
	EDITKEY	<CHR_CTRLL,con_recall>	; alias for F3
	EDITKEY	<CHR_CTRLE,con_recall>	; alias for UP
	EDITKEY	<CHR_CTRLV,con_ins>	; alias for INS
	EDITKEY	<CHR_CTRLA,con_lword>	; alias for CTRL_LEFT
	EDITKEY	<CHR_CTRLF,con_rword>	; alias for CTRL_RIGHT
EDIT_NKEYS	equ	($ - EDIT_KEYS) / size EDITKEY

	DEFLBL	SCAN_MAP,byte		; non-ASCII keys that edit (see rl2)
	db	SCAN_F1,         CHR_CTRLD
	db	SCAN_F3,         CHR_CTRLL
	db	SCAN_HOME,       CHR_CTRLW
	db	SCAN_UP,         CHR_CTRLE
	db	SCAN_LEFT,       CHR_CTRLS
	db	SCAN_RIGHT,      CHR_CTRLD
	db	SCAN_END,        CHR_CTRLR
	db	SCAN_DOWN,       CHR_CTRLX
	db	SCAN_INS,        CHR_CTRLV
	db	SCAN_DEL,        CHR_CTRLG
	db	SCAN_CTRL_LEFT,  CHR_CTRLA
	db	SCAN_CTRL_RIGHT, CHR_CTRLF
	db	SCAN_CTRL_END,   CHR_CTRLK
	db	0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_char
;
; Writes a character to STDOUT.
;
; Inputs:
;	AL = character
;
; Outputs:
;	Carry clear (see write_handle)
;
; Modifies:
;	None
;
; Called by:
;	con_erase, con_out, con_read, read_line, tty_echo, tty_write
;
DEFPROC	write_char,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	cx
	push	si
	push	ds
	push	ax
	mov	cx,1			; CX = length
	mov	si,sp
	push	ss
	pop	ds			; DS:SI -> character
	ASSUME	DS:NOTHING
	call	write_string
	pop	ax
	pop	ds
	ASSUME	DS:DOS
	pop	si
	pop	cx
	ret
ENDPROC	write_char

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_string
;
; Writes a string to STDOUT.
;
; Inputs:
;	CX = length
;	DS:SI -> string
;
; Outputs:
;	Carry clear (see write_handle)
;
; Modifies:
;	AX
;
; Called by:
;	tty_print, utl_printf, write_char
;
DEFPROC	write_string,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	mov	bx,STDOUT
	call	write_handle
	pop	bx
	ret
ENDPROC	write_string

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_handle
;
; Writes a string to a handle; if the handle has no SFB, the string is written
; with INT_FASTCON instead.
;
; Our callers have no way to report an error (or a disk that's full, which is
; just a short write), so we record it in the SFB, for sfb_close (or for a
; file, an IOCTL_OUTSTATUS request; see hdl_ioctl) to return.
;
; Inputs:
;	BX = handle (PFH)
;	CX = length
;	DS:SI -> string
;
; Outputs:
;	Carry clear (write errors aren't reported)
;
; Modifies:
;	AX
;
; Called by:
;	msc_sigctrlc, write_string
;
DEFPROC	write_handle,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	jcxz	ws8
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	es
	call	sfb_get			; BX -> SFB
	jc	ws6			; no valid SFB
	push	ds
	mov	al,IO_COOKED
	call	sfb_write
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	jc	ws4
	cmp	ax,cx			; was everything written?
	je	ws5			; yes
	mov	al,ERR_DISKFULL
ws4:	mov	[bx].SFB_WRERR,al	; (see sfb_close)
ws5:	pop	ds
	ASSUME	DS:NOTHING
	jmp	short ws7
ws6:	lodsb
	int	INT_FASTCON		; fallback to INT 29h
	loop	ws6
ws7:	pop	es
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
ws8:	clc
	ret
ENDPROC	write_handle

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_fastcon (INT 29h)
;
; sysinit installs this default handler unless a driver (eg, VKD) has
; installed one, so that write_handle's fallback never calls a null vector.
; It writes with the BIOS, so its output appears only on a video display.
;
; Inputs:
;	AL = character
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	sysinit (installs it), INT 29h (eg, from write_handle)
;
DEFPROC	dos_fastcon,DOSFAR
	push	ax
	push	bx
	mov	ah,VIDEO_TTYOUT
	mov	bh,0			; BH = display page
	int	INT_VIDEO
	pop	bx
	pop	ax
	iret
ENDPROC	dos_fastcon

DOS	ends

	end
