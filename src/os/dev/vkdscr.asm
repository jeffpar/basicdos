;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Screen Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The driver's screen functions (drawing borders, characters, and the cursor,
; writing to a context, and the IOCTLs that scroll it or set its colors), which
; are linked after vkddev.asm.
;
	BIOSAPI equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	vkddev.inc

DEV	group	CODE

CODE	segment byte public 'CODE'

	EXTWORD	<ct_focus,kbd_focus,mode_ctx>
	EXTNEAR	<chk_blocked,chk_output,chk_snow,get_bpage,scroll,video_ctx>
	EXTNEAR	<chk_graphics,ddvkd_none>
	IF	ENABLE_WINDOWS
	EXTNEAR	<mark_cell>
	ENDIF

	DEFLBL	DBL_BORDER,word
	dw	0C9BBh,0BABAh,0C8BCh,0CDCDh

	DEFLBL	SGL_BORDER,word
	dw	0DABFh,0B3B3h,0C0D9h,0C4C4h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_scroll
;
; Scrolls or clears the context's scrolling rows, which are all the rows of
; its interior, unless CX = 0 and DX is non-zero, which sets them instead:
; a LINEFEED on the last scrolling row then scrolls only those rows.  The
; cursor can still be moved to any row (eg, to update a status row); changing
; the video mode makes every row a scrolling row again (see set_geometry).
;
; Inputs:
;	ES:DI -> DDPRW
;	CX = +/- lines to scroll, 0 to clear
;	DX = 0, or if CX = 0, the scrolling rows to set: DL = first row
;	(zero-based) and DH = last row + 1
;	DS = CONSOLE context
;
; Outputs:
;	Carry set if the rows are outside the context; in all other cases,
;	the cursor is moved to the first scrolling row
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_scroll
	test	cx,cx			; clearing the scrolling rows?
	jnz	dcs1			; no
	test	dx,dx			; setting them?
	jnz	dcs3			; yes
	call	draw_border		; good idea to redraw border, too
	mov	cl,100
dcs1:	call	scroll
	cmp	cl,100
	jne	dcs9
dcs2:	mov	dx,ds:[CT_SCRMIN]
	call	update_cursor
dcs9:	ret
dcs3:	cmp	dl,dh			; is there at least one row?
	jae	dcs7			; no
	cmp	dh,ds:[CT_CURDIM].HB	; do they end below the interior?
	ja	dcs7			; yes
	mov	al,ds:[CT_CURMIN].HB
	add	dl,al			; DL = first row in the context
	add	dh,al
	dec	dh			; DH = last row in the context
	mov	ds:[CT_SCRMIN].HB,dl
	mov	ds:[CT_SCRMAX].HB,dh
	jmp	dcs2
dcs7:	jmp	ddvkd_none
ENDPROC	ddvkd_scroll

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_getclr
;
; Returns the context's attributes (IOCTL_GETCOLOR).
;
; Inputs:
;	ES:DI -> DDPRW
;	DS = CONSOLE context
;
; Outputs:
;	DL = fill attributes
;	DH = border attributes
;
; In graphics modes, DL contains the background color (low nibble) and
; palette (high nibble) instead; see ddvkd_setclr.
;
; Modifies:
;	AH, DX
;
; Called by:
;	ddvkd_setclr, gfx_getclr, IOCTBL (one console)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_getclr
	mov	dx,ds:[CT_COLOR]
	call	chk_graphics		; graphics mode?
	jnc	dgc9			; no
	mov	dl,dh			; yes, return background and palette
dgc9:	ret
ENDPROC	ddvkd_getclr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_setclr
;
; Sets the context's attributes (IOCTL_SETCOLOR), or in a graphics mode, its
; background and palette.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = fill attributes
;	CH = border attributes
;	DL, DH = the bits of CL, CH to set (the other bits keep their current
;	values, so a caller needn't get them first; see IOCTL_GETCOLOR)
;	DS = CONSOLE context
;
; In graphics modes, the low nibble of CL is the background color and the
; high nibble is the palette (only bit 0 matters), and CH is ignored; text
; is always drawn in color 3, so we save these values in CT_COLOR.HB, which
; is otherwise unused, since graphics mode contexts have no border.  In the EGA
; and VGA's modes, CL is the same as in text modes, but its background color is
; the entire screen's.
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	gfx_setclr, IOCTBL (one console), show_mode (via set_gfxclr)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_setclr
	mov	bx,dx			; BX = bits to set
	call	ddvkd_getclr		; DX = current attributes
	xor	cx,dx
	and	cx,bx
	xor	cx,dx			; CX = attributes with those bits set
	call	chk_graphics		; graphics mode?
	jc	sc5			; yes
	mov	ax,cx
	xchg	ds:[CT_COLOR],ax
	mov	bl,cl
	cmp	ds:[CT_MODE],0Dh	; an EGA or VGA's graphics mode?
	jae	sc6			; yes
	cmp	ah,ch			; border color changed?
	je	sc9			; no
	call	draw_border
sc9:	ret
sc6:	mov	cl,4
	shr	bl,cl
	and	bl,7
	mov	bh,0			; BL = background color, BH = 0
	jmp	short set_palette

sc5:	mov	ds:[CT_COLOR].HB,cl
	DEFLBL	set_gfxclr,near		; (see show_mode)
	mov	bl,cl
	and	bl,0Fh			; BL = background color
	mov	bh,0			; BH = 0 (set background)
	call	set_palette
	mov	bx,0100h		; BH = 1 (set palette), BL = 0
	test	cl,10h			; palette 1?
	jz	set_palette		; no
	inc	bx			; yes
	DEFLBL	set_palette,near
	mov	ah,VIDEO_SETPAL
	jmp	video_ctx		; (with the context's BIOS data)
ENDPROC	ddvkd_setclr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_border
;
; Draws the context's border, if it has one: a double one if it has focus,
; otherwise a single one.
;
; Inputs:
;	DS = CONSOLE context
;	If DS matches ct_focus, then a double-wide border will be drawn
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ddvkd_open, ddvkd_scroll, ddvkd_setclr, ddvkd_setmode, release_now,
;	switch_focus, update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	draw_border
	test	ds:[CT_STATUS],CTSTAT_BORDER
	jz	db9
	mov	ax,ds
	call	chk_output		; must our output wait?
	jc	db9			; yes, so leave the screen alone
	mov	si,offset DBL_BORDER
	cmp	ax,[ct_focus]
	je	db1
	mov	si,offset SGL_BORDER
db1:	sub	dx,dx			; get top left X,Y (DL,DH)
	mov	bx,ds:[CT_CONDIM]	; get bottom right X,Y (BL,BH)
	lods	word ptr cs:[si]
	xchg	cx,ax
	call	draw_vertpair
	ASSUME	ES:NOTHING
	lods	word ptr cs:[si]
	xchg	cx,ax
db2:	inc	dh			; advance Y, holding X constant
	cmp	dh,bh
	jae	db3
	call	draw_vertpair
	jmp	db2
db3:	lods	word ptr cs:[si]
	xchg	cx,ax
	call	draw_vertpair
	lods	word ptr cs:[si]
	xchg	cx,ax
db4:	mov	dh,0
	inc	dx			; advance X, holding Y constant
	cmp	dl,bl
	jae	db9
	call	draw_horzpair
	jmp	db4
db9:	ret
ENDPROC	draw_border

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_char
;
; Draws a character at a cursor position, and advances it (wrapping or
; scrolling as needed); a BACKSPACE erases the character before it.
;
; A character in the last column of the last row doesn't scroll the context
; until something follows it: the row of the position that's returned is then
; one beyond the last row, which means that a scroll is pending (chk_pending
; does it, before the next character or LINEFEED; see get_cursor).  So a
; program can fill the last row and then move the cursor (eg, BASIC's LOCATE
; 25,1 followed by PRINT with 80 characters and a semicolon) without a scroll.
;
; Inputs:
;	CL = character
;	DX = CURPOS (DL,DH)
;	DS = CONSOLE context
;
; Outputs:
;	Updates cursor position in (DL,DH)
;
; Modifies:
;	AX, DX, DI, ES
;
; Called by:
;	write_context (also via draw_linefeed)
;
DEFPROC	draw_char
	push	cx
	mov	ch,1			; CH = amount to advance DL
	cmp	cl,CHR_BACKSPACE
	jne	dc1
;
; This code treats CHR_BACKSPACE as a "destructive" backspace (ie, erasing
; the character underneath the cursor first), which means changing CL to
; CHR_SPACE and not advancing DL afterward.  That is done primarily as an
; optimization for the DOS CONIO functions, which would otherwise have to
; output 3 characters (backspace, space, backspace again) to do the same thing.
;
	mov	cl,CHR_SPACE		; make this "destructive"
	dec	ch			; no advance for backspace
	dec	dl
	cmp	dl,ds:[CT_CURMIN].LB
	jge	dc1
	mov	dl,ds:[CT_CURMAX].LB
	dec	dh
	cmp	dh,ds:[CT_CURMIN].HB
	jge	dc1
	mov	dx,ds:[CT_CURMIN]

dc1:	call	chk_pending		; (a pending scroll comes first)
	mov	ah,ds:[CT_COLOR].LB	; AH = attributes
	call	write_curpos		; write CL at (DL,DH)
;
; Advance DL, advance DH as needed, and scroll the context as needed.
;
	add	dl,ch			; advance DL
	pop	cx

	cmp	dl,ds:[CT_CURMAX].LB
	jle	dc9
	mov	dl,ds:[CT_CURMIN].LB
;
; A wrap on the last row leaves the cursor there if it's below the scrolling
; rows; otherwise, its scroll is now pending.
;
	cmp	dh,ds:[CT_CURMAX].HB	; on the last row?
	jne	draw_linefeed		; no
	cmp	dh,ds:[CT_SCRMAX].HB	; is it a scrolling row?
	jne	dc9			; no
	inc	dh			; yes (see chk_pending)
	ret
;
; On the last scrolling row, the scrolling rows scroll; on any other row, the
; cursor moves down (unless it's on the last row of the context, below the
; scrolling rows).
;
	DEFLBL	draw_linefeed,near
	call	chk_pending
	cmp	dh,ds:[CT_SCRMAX].HB
	je	dc2
	cmp	dh,ds:[CT_CURMAX].HB
	jge	dc9
	inc	dh
	ret
;
; If a scroll is pending for the cursor position in DX (see draw_char), do
; it now: the cursor is then on the last row.
;
	DEFLBL	chk_pending,near
	cmp	dh,ds:[CT_CURMAX].HB	; is a scroll pending?
	jle	dc9			; no
	dec	dh
dc2:	push	cx
	mov	cl,1
	call	scroll			; scroll the rows up 1 line
	pop	cx
dc9:	ret
ENDPROC	draw_char

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_cursor
;
; Moves the hardware cursor to the context's cursor position, unless another
; context is blocking it.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	ddvkd_getchar, hide_cursor (via set_cursor), move_cursor, open_nofocus,
;	show_cursor
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	draw_cursor
;
; A context that another context is blocking isn't on the screen, so the
; cursor there isn't ours to move (see chk_blocked).
;
	mov	ax,ds
	call	chk_blocked
	jc	dcu9
	call	get_cursor
	xchg	dx,ax			; DX = cursor position
	test	ds:[CT_STATUS],CTSTAT_INT10
	jnz	dcs8
	call	get_curpos		; BX = screen offset for CURPOS
	add	bx,ds:[CT_SCREEN]._OFF	; add the context's buffer offset

	DEFLBL	set_cursor,near
	shr	bx,1			; screen offset to cell offset
	mov	ah,CRTC_CURHI		; AH = 6845 CURSOR ADDR (HI) register
	call	write_crtc16		; update cursor position using BX
dcu9:	ret
;
; The context is using INT 10h passthrough, so position the cursor using
; INT 10h as well; otherwise, an emulator like pc.js wouldn't see the cursor
; move back after a destructive backspace (see draw_char).
;
dcs8:	add	dx,ds:[CT_CONPOS]	; DL = screen col, DH = screen row
	call	get_bpage		; BH = display page
	mov	ah,VIDEO_SETCPOS
	jmp	video_ctx
ENDPROC	draw_cursor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_cursor
;
; Returns the context's cursor position, which is CT_CURPOS unless a scroll
; is pending (see draw_char): the cursor is then still on the last row, as
; far as anyone else (eg, the BIOS, or IOCTL_GETPOS) is concerned.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	AX = cursor position (AL = col, AH = row)
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_getpos, ddvkd_setpos, draw_cursor, draw_window,
;	update_biosdata, update_context
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_cursor
	mov	ax,ds:[CT_CURPOS]
	cmp	ah,ds:[CT_CURMAX].HB	; is a scroll pending?
	jle	gcu9			; no
	dec	ah			; yes
gcu9:	ret
ENDPROC	get_cursor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_horzpair
;
; Draws a pair of border characters at the top and bottom of a column.
;
; Inputs:
;	CH = top char
;	CL = bottom char
;	DL,DH = top X,Y
;	BL,BH = bottom X,Y
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI
;
; Called by:
;	draw_border
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	draw_horzpair
	mov	ah,ds:[CT_COLOR].HB
	xchg	cl,ch
	call	write_curpos
	xchg	cl,ch
	xchg	dh,bh
	call	write_curpos
	xchg	dh,bh
	ret
ENDPROC	draw_horzpair

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_vertpair
;
; Draws a pair of border characters at the left and right of a row.
;
; Inputs:
;	CH = left char
;	CL = right char
;	DL,DH = left X,Y
;	BL,BH = right X,Y
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI
;
; Called by:
;	draw_border
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	draw_vertpair
	mov	ah,ds:[CT_COLOR].HB
	xchg	cl,ch
	call	write_curpos
	xchg	dl,bl
	xchg	cl,ch
	call	write_curpos
	xchg	dl,bl
	ret
ENDPROC	draw_vertpair

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_curpos
;
; Returns the offset of a cursor position in the context's video memory.
;
; Inputs:
;	DX = CURPOS (DL,DH)
;	DS = CONSOLE context
;
; Outputs:
;	BX -> screen buffer offset
;
; Modifies:
;	BX
;
; Called by:
;	ddvkd_getchar, draw_cursor, scroll_buf, write_curpos
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_curpos
	push	ax
	mov	al,dh
	mul	ds:[CT_COLS].LB		; (the columns of the context's mode)
	add	ax,ax			; AX = offset to row
	sub	bx,bx
	mov	bl,dl
	add	bx,bx
	add	bx,ax			; BX = offset to row and col
	pop	ax
	ret
ENDPROC	get_curpos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hide_cursor
;
; Hides the hardware cursor (by moving it past the visible screen), unless
; another context is blocking the one with focus.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	open_nofocus, switch_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	hide_cursor
;
; If the context with focus is blocked, then the cursor on the screen belongs
; to the context that's blocking it, and stays there.
;
	mov	ax,[ct_focus]
	call	chk_blocked
	jc	hc9
	mov	bx,4000			; (an offset past the visible screen)
	jmp	set_cursor
hc9:	ret
ENDPROC	hide_cursor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; move_cursor
;
; Moves the cursor forward or backward by a number of positions, wrapping at
; the edges of the context.
;
; Inputs:
;	DS = CONSOLE context
;	CX = +/- position delta
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	ddvkd_movcur, ddvkd_scroll (via update_cursor),
;	ddvkd_setmode (via update_cursor), ddvkd_setpos (via update_cursor),
;	gfx_setmode (via update_cursor), write_context (via update_cursor)
;
DEFPROC	move_cursor
	mov	dx,ds:[CT_CURPOS]	; DX = current cursor position
	call	chk_pending		; (a pending scroll comes first)
	xchg	ax,cx
	idiv	ds:[CT_CURDIM].LB	; AL = # lines, AH = # columns (signed)

mc1:	add	dh,al
	cmp	dh,ds:[CT_CURMIN].HB
	jge	mc1a
	mov	dh,ds:[CT_CURMIN].HB
mc1a:	cmp	dh,ds:[CT_CURMAX].HB
	jle	mc2
	mov	dh,ds:[CT_CURMAX].HB

mc2:	add	dl,ah
	cmp	dl,ds:[CT_CURMIN].LB
	jge	mc2a
	add	dl,ds:[CT_CURMAX].LB
	inc	dl
	sub	dl,ds:[CT_CURMIN].LB
	cmp	dh,ds:[CT_CURMIN].HB
	jle	mc2a
	dec	dh

mc2a:	cmp	dl,ds:[CT_CURMAX].LB
	jle	mc8
	sub	dl,ds:[CT_CURMAX].LB
	dec	dl
	add	dl,ds:[CT_CURMIN].LB
	cmp	dh,ds:[CT_CURMAX].HB
	jge	mc8
	inc	dh

	DEFLBL	update_cursor,near
mc8:	mov	ds:[CT_CURPOS],dx
	mov	ax,ds
;
; Interrupts stay off from the focus check until the cursor is drawn (see
; write_crtc16); otherwise, a focus switch at interrupt time could come
; between them, and we'd then move the new focus context's cursor to our
; position.
;
	cli
	cmp	ax,[ct_focus]		; does this context have focus?
	jne	mc9			; no, leave cursor alone
	call	draw_cursor
mc9:	sti
	clc
	ret
ENDPROC	move_cursor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_char
;
; Writes a character with INT 10h (VIDEO_TTYOUT, on page 0).
;
; Inputs:
;	AL = character to display
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddvkd_int29, ddvkd_write
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	write_char
	push	ax
	push	bx
	mov	bh,0
	mov	ah,VIDEO_TTYOUT
	int	INT_VIDEO
	pop	bx
	pop	ax
	ret
ENDPROC	write_char

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_context
;
; Writes a character to a context, at its cursor position (which it then
; advances), with RETURN, LINEFEED, TAB, and BELL done as the BIOS does them.
;
; Inputs:
;	AL = character
;	ES = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddvkd_int29, write_run
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	write_context
	push	ax
	push	bx
	push	cx
	push	dx
	push	di
	push	ds
	push	es
	push	es
	pop	ds			; DS is now the context
;
; Check for special characters first.
;
	mov	cx,ax			; CL = character
	mov	dx,ds:[CT_CURPOS]

	cmp	al,CHR_RETURN		; RETURN?
	jne	wc1			; no
	mov	dl,ds:[CT_CURMIN].LB	; yes
	jmp	short wc8

wc1:	cmp	al,CHR_LINEFEED		; LINEFEED?
	je	wc6			; yes

	cmp	al,CHR_TAB		; TAB?
	je	wc4			; yes
;
; Like the PC BIOS, we draw any other CONTROL character (eg, CHR$(14)) as a
; glyph, except BELL, which the BIOS beeps instead (and BACKSPACE, which
; draw_char handles).  CONTROL characters typed at a DOS buffered input
; prompt are still displayed as "^" + char, since DOS does that (see con_out).
;
	cmp	al,CHR_CTRLG		; BELL?
	jne	wc7			; no
	mov	ah,VIDEO_TTYOUT		; yes, so let the BIOS beep
	call	video_ctx
	jmp	short wc9

wc4:	mov	bl,dl			; emulate a (horizontal) TAB
	sub	bl,ds:[CT_CURMIN].LB
	and	bl,07h
	neg	bl
	add	bl,8
	mov	cl,CHR_SPACE
wc5:	call	draw_char
	cmp	dl,ds:[CT_CURMIN].LB	; did the column wrap back around?
	jle	wc8			; yes, stop
	dec	bl
	jnz	wc5
	jmp	short wc8

wc6:	call	draw_linefeed		; emulate a LINEFEED
	jmp	short wc8

wc7:	call	draw_char		; draw character (CL) at CURPOS (DL,DH)
;
; A graphics mode has no cursor to move, and the BIOS draws each character
; at CT_CURPOS (see write_curpos), so when the cursor has only advanced by a
; column, we skip the INT 10h that update_cursor would issue.  Any other
; change (eg, a wrap, or a BACKSPACE) still issues it, for the benefit of
; anyone watching INT 10h (see draw_cursor).
;
	test	ds:[CT_STATUS],CTSTAT_INT10
	jz	wc8			; no passthrough, so not graphics
	cmp	ds:[CT_MODE],MODE_MONO	; a text mode with passthrough?
	je	wc8			; yes
	mov	ax,dx
	dec	ax
	cmp	ax,ds:[CT_CURPOS]	; has the cursor only advanced?
	jne	wc8			; no
	mov	ds:[CT_CURPOS],dx
	jmp	short wc9

wc8:	call	update_cursor		; set CURPOS to (DL,DH)

wc9:	pop	es
	pop	ds
	pop	di
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	write_context

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_run
;
; Writes one or more characters to a context.  As long as they're ordinary
; characters that don't reach the last column, they go straight to the
; context's video memory, and the cursor (and the rectangle that changed; see
; mark_cell) is updated only once, after the last one, which takes a fraction
; of the time that write_context does.  If the first character isn't one of
; those, write_context writes it.
;
; Inputs:
;	DS:SI -> characters
;	CX = # of characters (at least 1)
;	ES = CONSOLE context
;
; Outputs:
;	CX and SI updated
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	ddvkd_write
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	write_run
	push	di
	push	bp
	push	ds
	push	es
	pop	ds			; DS is now the context
	mov	dx,ds:[CT_CURPOS]
	mov	di,dx			; DI = the first position
	call	get_curpos		; BX = its screen offset
	sub	dx,dx
	call	chk_snow		; is the page in CGA memory?
	jnc	wr1			; no (DX = 0)
	mov	dx,ds:[CT_PORT]
	ASSERT	Z,<cmp dh,03h>
	add	dl,6			; DX = status port
wr1:	pop	ds			; DS:SI -> characters again
	push	di
	mov	ax,di
	cmp	ah,es:[CT_CURMAX].HB	; is a scroll pending (see draw_char)?
	ja	wr8			; yes

wr2:	cmp	byte ptr [si],CHR_SPACE	; a CONTROL character?
	jb	wr8			; yes
	mov	al,es:[CT_CURPOS].LB
	cmp	al,es:[CT_CURMAX].LB	; the last column?
	jae	wr8			; yes
;
; Interrupts stay off from these checks until the character is written, since
; a focus switch at interrupt time can pause or block the context (see
; ddvkd_write), change its mode, or move it to another page (see write_curpos).
;
	cli
	test	es:[CT_STATUS],CTSTAT_PAUSED OR CTSTAT_INT10
	jnz	wr8
	cmp	[mode_ctx],0		; can any context block it?
	je	wr3			; no
	mov	ax,es
	call	chk_blocked		; does one?
	jc	wr8			; yes
wr3:	mov	ah,es:[CT_COLOR].LB	; AH = attributes
	lodsb				; AL = character
	xchg	bp,ax
	push	es
	les	di,es:[CT_SCREEN]	; ES:DI -> screen
	test	dx,dx
	jz	wr6
wr4:	in	al,dx
	test	al,01h
	jnz	wr4			; loop until we're OUTSIDE horz retrace
wr5:	in	al,dx
	test	al,01h
	jz	wr5			; loop until we're INSIDE horz retrace
wr6:	xchg	ax,bp
	mov	es:[di+bx],ax
	pop	es
	inc	es:[CT_CURPOS].LB
	sti
	inc	bx
	inc	bx
	loop	wr2

wr8:	sti
	pop	dx			; DX = the first position
	push	ds
	push	es
	pop	ds			; DS is the context again
	cmp	dx,ds:[CT_CURPOS]	; did we write any?
	je	wr9			; no
	IF	ENABLE_WINDOWS
	call	mark_run		; mark the first and last cells, which
	ENDIF				; marks those between them, too
	mov	dx,ds:[CT_CURPOS]
	IF	ENABLE_WINDOWS
	dec	dx
	call	mark_run
	inc	dx
	ENDIF
	call	update_cursor
	pop	ds
	jmp	short wr10
wr9:	pop	ds
	lodsb
	call	write_context
	dec	cx
wr10:	pop	bp
	pop	di
	ret
ENDPROC	write_run

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_curpos
;
; Writes a character and its attributes at a cursor position, in the
; context's video memory (between a CGA's horizontal retraces), or with INT
; 10h if the context uses passthrough (CTSTAT_INT10).
;
; Inputs:
;	AH = attributes
;	CL = character
;	DX = CURPOS (DL,DH)
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AL, DI
;
; Called by:
;	ddvkd_setpos, draw_char, draw_horzpair, draw_vertpair, write_run (via
;	mark_run)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	write_curpos
	test	ds:[CT_STATUS],CTSTAT_INT10
	jnz	wcp8
	push	bx
	push	dx
	call	get_curpos		; BX = screen offset for CURPOS
	call	chk_snow		; is the page in CGA memory?
	jnc	wcp3			; no, don't worry about horz retrace
	mov	dx,ds:[CT_PORT]
	ASSERT	Z,<cmp dh,03h>
	add	dl,6			; DX = status port
wcp1:	in	al,dx
	test	al,01h
	jnz	wcp1			; loop until we're OUTSIDE horz retrace
	cli
wcp2:	in	al,dx
	test	al,01h
	jz	wcp2			; loop until we're INSIDE horz retrace
;
; A focus switch at interrupt time can move the context to another page (see
; swap_page), so CT_SCREEN is loaded with interrupts off, and ES is restored
; before they're on again, since a buffer that it holds can be freed while
; this session waits for another (see restore_screen).
;
wcp3:	cli
	push	es
	les	di,ds:[CT_SCREEN]	; ES:DI -> screen location
	mov	al,cl
	mov	es:[di+bx],ax		; "write" the character and attributes
	pop	es
	pop	dx
	IF	ENABLE_WINDOWS
	DEFLBL	write_mark,near
	call	mark_cell		; the cell changed (see ddvkd_init)
	ENDIF
	sti
	pop	bx
	ret
	IF	ENABLE_WINDOWS
	DEFLBL	mark_run,near
	push	bx			; (for write_run)
	jmp	write_mark
	ENDIF
;
; The context is using INT 10h passthrough (it's in a mode other than its
; original mode that isn't a text mode; see update_mode), so position the BIOS
; cursor and write the character and attributes using INT 10h instead of
; writing to the screen directly.  Every INT 10h on behalf of a context
; starts with the BIOS cursor at CT_CURPOS (see update_biosdata), so the
; cursor needs positioning only for some other position.
;
wcp8:	push	ax
	push	bx
	push	cx
	push	dx
	mov	bl,ah			; BL = attributes
	cmp	ds:[CT_MODE],0Dh	; an EGA or VGA's graphics mode?
	jb	wcp8b			; no
	and	bl,0Fh			; yes, so BL = only the color
wcp8b:	call	get_bpage		; BH = display page
	cmp	dx,ds:[CT_CURPOS]	; is the BIOS cursor there already?
	je	wcp8a			; yes
	add	dx,ds:[CT_CONPOS]	; DL = screen col, DH = screen row
	mov	ah,VIDEO_SETCPOS
	call	video_ctx
wcp8a:	mov	al,cl			; AL = character
	mov	cx,1			; CX = count
	mov	ah,VIDEO_WRITECA
	call	video_ctx
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	write_curpos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_crtc16
;
; Writes a 16-bit value to a pair of 6845 registers (the high byte to the
; first), with interrupts off.
;
; Inputs:
;	AH = 6845 register #
;	BX = 16-bit value to write
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	draw_cursor, show_now
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	write_crtc16
	cli
	mov	al,bh
	call	write_crtc8
	inc	ah
	mov	al,bl
	call	write_crtc8
	sti
	ret
ENDPROC	write_crtc16

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_crtc8
;
; Writes an 8-bit value to a 6845 register.
;
; Inputs:
;	AH = 6845 register #
;	AL = 8-bit value to write
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	DX
;
; Called by:
;	set_hwmode, write_crtc16
;
DEFPROC	write_crtc8
	mov	dx,ds:[CT_PORT]
	ASSERT	Z,<cmp dh,03h>
	xchg	al,ah
	out	dx,al			; select 6845 register
	inc	dx
	xchg	al,ah
	out	dx,al			; output AL
	ret
ENDPROC	write_crtc8

CODE	ends

	end
