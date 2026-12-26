;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Video
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The driver's video code (scrolling, pages, and modes), which is linked
; after vkddev.asm, vkdscr.asm, and vkdkbd.asm, and before vkdwin.asm,
; vkdgfx.asm, and vkdfocus.asm (the rest of the code after con_opt, which
; ends with the driver's initialization code).
;
	BIOSAPI equ 1
	BIOSKEY equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	vkddev.inc

DEV	group	CODE

CODE	segment byte public 'CODE'

	EXTBYTE	<adapters,bios_lock,max_cols,req_switch,shown_page>
	EXTBYTE	<one_con,mode_hid,font_cell,font_rows,vio_ses>
	EXTWORD	<bios_ctx,con_place,ct_focus,ct_head,mode_ctx>
	EXTWORD	<save_seg,save_addr,vga_addr,vga_state,font_seg>
	EXTNEAR	<draw_border,draw_cursor,free_buf,alloc_sys,set_gfxclr>
	EXTNEAR	<write_crtc16,write_crtc8,ddvkd_none,kbd_update>
	EXTNEAR	<release_now,scroll_buf,swap_now,switch_now,update_slots>
	EXTNEAR	<block_now,mark_scroll,set_vio,wait_now,wake_ctxs>
	EXTNEAR	<chk_gmode,hide_windows,show_windows,get_cursor>
	EXTLONG	<video_int>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scroll
;
; Set CL to +/- lines to scroll (negative scrolls down).  To clear all the
; scrolling rows (the entire interior, unless ddvkd_scroll changed them), set
; CL >= # lines (eg, 100).  To clear the entire context, including any border,
; set CL to zero (typically only done when destroying a context).
;
; Inputs:
;	CL = # lines
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_close, ddvkd_open, ddvkd_scroll, ddvkd_setmode, draw_char,
;	gfx_setmode, save_screen, set_pmode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	scroll
	push	bx
	push	cx
	push	dx
	xchg	ax,cx			; AL = # lines now
	mov	bl,VIDEO_SCROLL		; scroll up # lines in AL
	mov	cx,ds:[CT_CONPOS]
	mov	dx,cx
	test	al,al			; zero?
	jnz	scr0			; no
	add	dx,ds:[CT_CONDIM]	; yes, clear entire context
	jmp	short scr2		; (including border, if any)
scr0:	jns	scr0a			; scroll down (negative)?
	neg	al			; yes
	mov	bl,VIDEO_SCROLLDN
scr0a:	cmp	al,ds:[CT_CONDIM].HB
	jb	scr1
	mov	al,0			; zero tells BIOS to clear all lines
scr1:	add	cx,ds:[CT_SCRMIN]	; CH = row, CL = col of upper left
	add	dx,ds:[CT_SCRMAX]	; DH = row, DL = col of lower right
scr2:
	mov	bh,ds:[CT_COLOR].LB	; BH = fill attributes
;
; An MDA underlines a space whose attributes are 01h (or 09h, etc), so if
; those are the current attributes (eg, after COLOR 1 or COLOR 9), the new
; lines get 07h (or 0Fh, etc) instead, rather than staying underlined after
; the attributes change; a CGA's 01h is blue, which a space doesn't show.
;
	mov	ah,77h
	and	ah,bh
	dec	ah			; underlined (01h)?
	jnz	scr2a			; no
	or	bh,06h			; yes, so use 07h
scr2a:	call	chk_graphics		; graphics mode?
	jnc	scr3			; no
	mov	bh,0			; yes, BH = fill pixels (background)
;
; The BIOS scrolls a context only if it has the entire screen (see mode_ctx
; and update_mode) or the context's page is displayed
; (the mouse driver hides its pointer around a BIOS scroll); otherwise, we
; scroll the page ourselves, with no BIOS data to update (and a virtual page
; is one the BIOS can't reach anyway), as we do for a context that another
; context is blocking (whose page may be in a buffer; see save_screen).
;
; A focus switch at interrupt time can change which page is displayed, and
; move the context to or from a virtual page (see swap_page), so interrupts
; stay off from this check until the BIOS is locked (by scroll_buf, or by
; ddvkd_int10; see video_ctx).
;
scr3:	mov	ah,bl
	cli
	push	bx
	mov	bx,ds
	cmp	bx,[mode_ctx]		; does it have the entire screen?
	je	scr4			; yes
	xchg	ax,bx
	call	chk_blocked		; is another context blocking it?
	xchg	ax,bx
	jc	scr3a			; yes
	call	get_place		; BX = con_place index
	mov	bl,shown_page[bx]
	cmp	bl,ds:[CT_PAGE]		; is the context's page displayed?
	je	scr4			; yes
scr3a:	pop	bx
	call	scroll_buf
	jmp	short scr9
scr4:	pop	bx
	call	video_ctx
scr9:	pop	dx
	pop	cx
	pop	bx
	DEFLBL	scroll_mark,near
	call	mark_scroll		; the cells changed (see ddvkd_init)
	ret
ENDPROC	scroll

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; video_ctx
;
; Issues INT 10h on behalf of a context, which ddvkd_int10 uses instead of the
; session's context, and without waiting for the context to have focus.
;
; Inputs:
;	DS = CONSOLE context
;	Other inputs are those of the INT 10h function
;
; Outputs:
;	Those of the INT 10h function
;
; Modifies:
;	Whatever the INT 10h function modifies
;
; Called by:
;	ddvkd_close, ddvkd_getchar, ddvkd_setclr, ddvkd_setmode, draw_cursor,
;	scroll, set_bios, set_font, write_context, write_curpos
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	video_ctx
	cli
	push	es
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	[bios_ctx],ds
	pop	es
	ASSUME	ES:NOTHING
	int	INT_VIDEO
	sti
	ret
ENDPROC	video_ctx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_focus
;
; Waits until the context has focus, unless it's the context that is blocking
; the others (mode_ctx), which owns the screen whether it has focus or not
; (unless it's hidden; see hide_mode).
; The wait ID is the context segment with an offset of 1 (which no packet
; has); switch_focus ends the wait.  The only console (see con_opt) always
; has focus, so the rest is in wait_now.
;
; Inputs:
;	AX = CONSOLE context
;	Interrupts off (so that no focus switch comes between the check and
;	the wait)
;
; Outputs:
;	ZF set (and carry clear) if no wait was needed; otherwise, ZF clear,
;	and carry set if the wait was interrupted (eg, by ABORT)
;
; Modifies:
;	None
;
; Called by:
;	ddvkd_int10, ddvkd_ioctl
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	wait_focus
	cmp	ax,[ct_focus]		; does the context have focus?
	jne	wf1			; no
	ret				; yes (ZF set, carry clear)
wf1:	jmp	wait_now		; (see con_opt)
ENDPROC	wait_focus

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_snow
;
; Checks whether the context's page is in a CGA's video memory, where writes
; outside of retrace cause "snow" (see write_curpos and scroll_buf).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	Carry set if the context's page is in a CGA's video memory (not an
;	EGA's or VGA's, which have no "snow"; see ddvkd_init)
;
; Modifies:
;	None
;
; Called by:
;	scroll_buf, write_curpos
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_snow
	call	chk_vpage
	cmc
	jnc	cn9			; it's on a virtual page
	cmp	ds:[CT_PORT].LB,0B5h	; carry set if it's an MDA (0B4h)
	cmc
	jnc	cn9
	ASSERT	ADAPTER_EGA,GT,<ADAPTER_MDA OR ADAPTER_CGA>
	cmp	[adapters],ADAPTER_EGA	; carry clear if it's an EGA or VGA
cn9:	ret
ENDPROC	chk_snow

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_curtype
;
; Sets the hardware cursor to the current type (ie, shape).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX
;
; Called by:
;	ddvkd_setins, show_cursor
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_curtype
;
; While the following code works just fine (aside from modifying slightly
; different registers), it's better to use the BIOS, because it turns out
; later BIOSes will perform cursor emulation, which automatically converts
; CGA-based cursor sizes (0-7) to higher-res values.
;
	; mov	bx,ds:[CT_CURTYPE]	; BX = new values
	; mov	ah,CRTC_CURTOP		; AH = 6845 register #
	; jmp	write_crtc16		; write them
;
; Unfortunately, when we call the BIOS here, we are NOT necessarily running
; in the session for which the call is intended.  When we're called from
; ddvkd_setins, we are, but when we're called from show_cursor, which is
; called from switch_focus, we may not be.
;
; The simplest solution is to call update_biosdata and then invoke the
; original INT 10h code, bypassing ddvkd_int10.  Be aware that this will be
; required for any video BIOS call made on behalf of a context that is not
; ALSO the running context.
;
	mov	ax,ds
	call	chk_blocked		; (see draw_cursor)
	jc	sct9
	call	update_biosdata
	mov	cx,ds:[CT_CURTYPE]
	cmp	[font_rows],0		; a font with rows of its own?
	je	sct1			; no
	call	font_cursor		; yes, so adjust CX for its lines
sct1:	mov	ah,VIDEO_SETCTYPE
	pushf
	call	[video_int]
sct9:	ret
ENDPROC	set_curtype

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_cursor
;
; Wrapper for draw_cursor and set_curtype (used when switching focus).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	release_mode, release_now, set_pmode, switch_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	show_cursor
	call	draw_cursor
	jmp	set_curtype
ENDPROC	show_cursor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unlock_bios
;
; While locking is as simple as incrementing bios_lock, unlocking requires
; decrementing, checking for an unlocked (zero) state, and then checking for
; any pending switch requests.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_int10, ddvkd_setins, draw_window, gfx_draw, scroll_buf,
;	switch_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	unlock_bios
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	dec	[bios_lock]		; BIOS unlocked now?
	jnz	ub9			; no
	mov	al,0
	xchg	[req_switch],al
	test	al,al			; pending switch request?
	jz	ub9			; no
	push	bx
	push	cx
	push	dx
	mov	cx,[ct_focus]		; CX = context
	call	switch_now		; perform the requested switch now
	pop	dx
	pop	cx
	pop	bx
ub9:	pop	ds
	ASSUME	DS:NOTHING
	ret
ENDPROC	unlock_bios

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_graphics
;
; Checks whether the context is in one of a CGA's graphics modes.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	Carry set if the context's video mode is a (CGA) graphics mode (4-6)
;
; Modifies:
;	AH
;
; Called by:
;	ddvkd_getclr, ddvkd_setclr, get_text, scroll, update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_graphics
	mov	ah,ds:[CT_MODE]
	sub	ah,4
	cmp	ah,3
	ret
ENDPROC	chk_graphics

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_mode
;
; Like chk_blocked (see below), except that while the context that has the
; screen (mode_ctx) is hidden, the others are still blocked, and it isn't.
;
; Inputs:
;	AX = CONSOLE context
;
; Outputs:
;	Carry set if another context on its adapter has the screen
;
; Modifies:
;	None
;
; Called by:
;	ddvkd_ioctl
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_mode
	push	cx
	mov	cl,0			; (as if mode_ctx isn't hidden)
	jmp	short cb0
ENDPROC	chk_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_blocked
;
; While a context is in any mode other than its original mode (see
; update_mode), every other context on the same adapter is blocked: it can't
; display its page, move the cursor, or change the mode, and unless its
; memory is in a buffer (see chk_output), its output waits (see ddvkd_write
; and ddvkd_ioctl) and its border isn't drawn, until that context returns to
; its original mode (see release_mode).  While that context is hidden
; instead (see hide_mode), it's the only one that's blocked, but chk_mode
; still says that another context has the screen, since none of the others
; can change the mode until it returns.
;
; Inputs:
;	AX = CONSOLE context
;
; Outputs:
;	Carry set if the context is blocked
;
; Modifies:
;	None
;
; Called by:
;	chk_mode (via cb0), chk_output, ddvkd_open, draw_cursor, hide_cursor,
;	mode_switch, save_screen, scroll, set_curtype, set_slot, show_now,
;	swap_now, wait_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_blocked
	push	cx
	mov	cl,[mode_hid]
cb0:	push	bx
	push	ds
	mov	bx,[mode_ctx]
	test	bx,bx			; is any context blocking the others?
	jz	cb9			; no (and carry is clear)
	cmp	bx,ax			; is it this context?
	je	cb8			; yes (and carry is clear)
	mov	ds,bx
	mov	bx,ds:[CT_PORT]
	mov	ds,ax
	cmp	bx,ds:[CT_PORT]		; is this context on the same adapter?
	clc
	jne	cb9			; no
	stc				; yes
cb8:	sbb	bl,bl			; BL = FFh if it's another context
	xor	bl,cl			; (or if it's this one, and hidden)
	shr	bl,1			; carry set if it's blocked
cb9:	pop	ds
	pop	bx
	pop	cx
	ret
ENDPROC	chk_blocked

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; release_mode
;
; Called when the context blocking the others (mode_ctx) returns to its
; original mode (or is closed): the borders of the other contexts on the same
; adapter are redrawn, and every waiting write (or IOCTL) can try again (see
; release_now).  The only console (see con_opt) blocks nothing, so it just
; gets its cursor back (and update_mode redraws its border).
;
; Inputs:
;	DS = CONSOLE context (mode_ctx)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	release_mode
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	[mode_ctx],0
	ASSUME	ES:NOTHING
	call	chk_opt			; one console only?
	jc	show_cursor		; yes
	jmp	release_now		; no (see con_opt)
ENDPROC	release_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_output
;
; The output of a blocked context goes on if its memory is a buffer (a
; virtual page, or the copy of the adapter's memory that save_screen made);
; only output to the adapter's memory waits.  The only console is never
; blocked, so the rest of this is after con_opt.
;
; Inputs:
;	AX = CONSOLE context
;
; Outputs:
;	Carry set if the context's output must wait
;
; Modifies:
;	None
;
; Called by:
;	ddvkd_ioctl, ddvkd_write, draw_border
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_output
	call	chk_blocked		; is another context blocking it?
	jnc	cot9			; no
	jmp	chk_saved		; yes (see con_opt)
cot9:	ret
ENDPROC	chk_output

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; slot_addr
;
; Returns the address and length of the video memory of the context's adapter
; (see set_slot).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	DX:CX = address of the context's adapter's video memory, SI:DI = length
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	copy_alloc, ddvkd_getmode, hide_vga, keep_others, restore_screen,
;	set_slot, xchg_copy
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	slot_addr
	call	get_frame
	mov	di,4000h		; 16K for a CGA
	cmp	ah,0B8h			; is it one?
	je	sa1			; yes
	mov	di,1000h		; 4K for an MDA
sa1:	mov	cx,16
	mul	cx
	xchg	cx,ax			; DX:CX = its address
	sub	si,si			; SI:DI = its length
	ret
ENDPROC	slot_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_sesctx
;
; Returns the context of the current session's console, if it's one of ours.
;
; Inputs:
;	None
;
; Outputs:
;	AX = the current session's context and ZF clear if it's one of ours;
;	otherwise, AX is zero and ZF is set (see chk_context)
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_int10, ddvkd_open, set_window
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_sesctx
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL	; AX = the session's context
	push	ax
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL
	pop	ax
ENDPROC	get_sesctx			; fall into chk_context

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_context
;
; Verify that a context (eg, the active session's context returned by
; DOSUTIL LOCK) is one of our contexts, since a session's console may be
; another device (eg, CON=COM1:9600,N,8,1 in CONFIG.BD).
;
; Inputs:
;	AX = context segment (zero if none)
;
; Outputs:
;	If the context is ours, AX is unchanged and ZF is clear;
;	otherwise, AX is zero and ZF is set
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_int10, ddvkd_open, ddvkd_reqw, get_sesctx (falls into it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_context
	push	cx
	push	ds
	mov	cx,[ct_head]		; CX = 1st context
cx1:	jcxz	cx8			; no more contexts
	cmp	ax,cx			; is this the context?
	je	cx9			; yes (and ZF is set, so clear it below)
	mov	ds,cx
	mov	cx,ds:[CT_NEXT]		; CX = next context
	jmp	cx1
cx8:	sub	ax,ax			; not ours, so zero AX (and set ZF)
	jmp	short cx9a
cx9:	test	ax,ax			; clear ZF (AX can't be zero here)
cx9a:	pop	ds
	pop	cx
	ret
ENDPROC	chk_context

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; update_biosdata
;
; Called whenever the BIOS data should be updated to reflect current context
; state.  The main benefit is improved compatibility with apps that bypass our
; services (ie, access the BIOS directly).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	AX = previous EQUIP_FLAG
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_int10, get_biosdata, open_nofocus, set_curtype, set_hwmode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	update_biosdata
	push	es
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	ASSERT	STRUCT,ds:[0],CT

	mov	al,ds:[CT_MODE]
	xchg	[CRT_MODE],al
	mov	ds:[CTS_MODE],al

	mov	ax,ds:[CT_COLS]
	xchg	[CRT_COLS],ax
	mov	ds:[CTS_COLS],ax

	mov	ax,ds:[CT_PORT]
	xchg	[ADDR_6845],ax
	mov	ds:[CTS_PORT],ax

	mov	ax,ds:[CT_CURTYPE]
	mov	[CURSOR_MODE],ax
;
; To the BIOS, the context's page is the active page (eg, so that a BIOS
; scroll affects that page), whether or not it's displayed (see show_page).
;
	push	bx
	call	get_bpage		; BH = page to the BIOS
	mov	al,bh
	xchg	[ACTIVE_PAGE],al
	mov	ds:[CTS_PAGE],al

	call	get_start
	xchg	[CRT_START],ax
	mov	ds:[CTS_START],ax

	mov	bl,bh
	mov	bh,0
	add	bx,bx			; BX = page's index in CURSOR_POSN
	call	get_cursor		; AX = cursor pos within context
	add	ax,ds:[CT_CONPOS]	; add context pos to get screen pos
	mov	CURSOR_POSN[bx],ax
	pop	bx

	mov	ax,ds:[CT_EQUIP]
	xchg	[EQUIP_FLAG],ax
	pop	es
	ret
ENDPROC	update_biosdata

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_rows
;
; If ddvkd_setmode asked for more than 25 rows (CT_ROWS, which applies only
; to this mode set), the BIOS gives us those rows when we load its 8x8 font,
; or the font from set_font that has them (see load_rows), while the BIOS data
; still describes this context.  An EGA's BIOS assumes 14-line characters when
; it converts cursor types, which would hide the cursor in shorter characters,
; so its cursor emulation is turned off as long as the rows are displayed (bit
; 0 of EGA_MISC_INFO), and a VGA goes back to 400 scan lines at its next mode
; set, whoever sets it.  With the usual rows, a font from set_font for those,
; if any, replaces the BIOS's (see load_font).
;
; Inputs:
;	DS = CONSOLE context (whose mode the BIOS just set)
;
; Outputs:
;	CH = rows
;
; Modifies:
;	CH, ES
;
; Called by:
;	set_hwmode, update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_rows
	mov	ch,25
	test	[adapters],ADAPTER_EGA
	jz	sr9
	push	ax
	push	bx
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	and	[EGA_MISC_INFO],NOT 1
	mov	bl,0
	xchg	bl,ds:[CT_ROWS]
	test	bl,bl			; more rows?
	jnz	sr7			; yes
	cmp	[font_cell],bl		; no, but is there a font to load?
	je	sr8			; no
	call	load_font
	jmp	short sr8
sr7:	mov	ch,bl
	or	[EGA_MISC_INFO],1
	ASSUME	ES:NOTHING
	cmp	[font_cell],0		; is there a font?
	je	sr7a			; no
	call	load_rows		; did it have the rows?
	jnc	sr7b			; yes
sr7a:	mov	ax,VIDEO_FONT8X8
	mov	bl,0			; (font block 0)
	pushf
	call	[video_int]
sr7b:	mov	ax,(VIDEO_ALTSEL SHL 8) OR 2
	mov	bl,VALT_SCANLINES
	pushf
	call	[video_int]
sr8:	pop	bx
	pop	ax
sr9:	ret
ENDPROC	set_rows

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; update_mode
;
; This is update_context for video mode changes, whether they come from
; IOCTL_SETMODE or from anyone else calling INT 10h directly.
;
; A mode change affects the entire screen, so in any mode other than the one
; it was created in, the context becomes a full-screen context with no border.
; In a text mode (0-3), the VKD driver still writes directly to the screen
; (see get_curpos, which uses the mode's columns); in any other mode, it uses
; INT 10h passthrough (CTSTAT_INT10), which allows text output to work in
; graphics modes, where text is always drawn in color 3.  When the mode is set
; back to the original mode, the context's original geometry (including any
; border) is restored.
;
; A text mode that set_pmode sets in place enters at um0c instead, since the
; BIOS has nothing to tell us: the context stays on its own page (AH), and
; it blocks no other context (SI is non-zero).
;
; Inputs:
;	DS = CONSOLE context
;	AX = previous EQUIP_FLAG
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_int10, set_pmode (via um0c)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	update_mode
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	es
	mov	bl,ds:[CT_MODE]		; BL = previous mode
	call	set_rows		; CH = rows
	call	update_context		; update CT_MODE, CT_COLS, etc
	sub	si,si			; SI = 0 (the BIOS set the mode)
	mov	ah,0			; AH = page 0
um0c:	mov	cl,ds:[CT_COLS].LB	; CX = full screen
	sub	dx,dx			; DX = top left
	mov	al,ds:[CT_MODE]
	cmp	al,MODE_CO80+1		; carry set if it's a text mode (0-3)
	cmc
	sbb	bh,bh
	and	bh,CTSTAT_INT10		; BH = no border, passthrough if not
	cmp	al,ds:[CTO_MODE]	; back to the original mode?
	jne	um1			; no
	cmp	ch,25			; (which always has 25 rows)
	jne	um1
	mov	cx,ds:[CTO_DIM]		; yes, so restore the original geometry
	mov	dx,ds:[CTO_POS]
	mov	bh,ds:[CTO_STATUS]
	mov	ah,ds:[CTO_PAGE]
um1:	mov	ds:[CT_PAGE],ah
	mov	al,ds:[CT_STATUS]
	and	al,NOT (CTSTAT_BORDER OR CTSTAT_INT10)
	or	al,bh
	mov	ds:[CT_STATUS],al
	call	set_geometry
	mov	ax,ds:[CT_CURMIN]
	mov	ds:[CT_CURPOS],ax	; (the BIOS homes the cursor, too)
	mov	ax,ds:[CT_DEFTYPE]
	mov	ds:[CT_CURTYPE],ax	; (and resets its type)
;
; Graphics modes start with text color 3, background 0, and palette 1 (the
; BIOS default).  Text modes keep the current colors, unless we're leaving a
; graphics mode, in which case the default colors are restored.
;
; A context in any mode other than its original mode occupies the entire
; screen (and the BIOS cleared it), so it also blocks every other context on
; the same adapter (see chk_blocked), until it returns to its original mode
; (see release_mode).  A mode that the BIOS set without that (eg, the same
; mode, for a context that shares its page) releases the memory of the other
; contexts that save_screen saved, too.
;
	mov	al,ds:[CT_MODE]
	cmp	al,ds:[CTO_MODE]	; back to the original mode?
	jne	um5			; no
	cmp	ds:[CT_CONDIM].HB,25	; (and not with more than 25 rows?)
	jb	um6			; yes
um5:	test	si,si			; was the mode set in place?
	jnz	um6			; yes, so there's nothing to block
	push	es
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	[mode_ctx],ds		; no, so block the other contexts
	pop	es
	ASSUME	ES:NOTHING
	call	chk_opt			; one console only?
	jc	um7			; yes, so there are no others
	call	block_now		; (see con_opt)
	jmp	short um7
um6:	mov	ax,ds
	cmp	ax,[mode_ctx]		; was this context blocking the others?
	je	um6a			; yes
	cmp	[save_seg],0		; or did it save their memory anyway?
	je	um7			; no
um6a:	push	bx
	call	release_mode		; yes, so unblock them
	pop	bx
um7:	mov	ax,1003h
	call	chk_graphics		; new mode graphics?
	jc	um8			; yes
	sub	bl,4
	cmp	bl,3			; old mode graphics?
	jae	um9			; no
	mov	ax,0707h
um8:	mov	ds:[CT_COLOR],ax
um9:	call	draw_border		; redraw the border, if any
;
; The BIOS displays page 0 after a mode change, so display the page of the
; context with focus again (which may also exchange a virtual page that the
; mode change displayed for another context; see swap_page).
;
	push	ds
	mov	ds,[ct_focus]
	call	show_page
	pop	ds
	pop	es
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	update_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_geometry
;
; Sets the context's dimensions and position, and then determines the cursor
; minimums and maximums from the context size, and the offset of the context
; on the screen (within its page).
;
; Inputs:
;	CL = columns, CH = rows
;	DL = x, DH = y (of the top left)
;	BH = CTSTAT_BORDER bit (set if the context has a border)
;	DS = CONSOLE context (with CT_PAGE set)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	ddvkd_open, ddvkd_setmode, gfx_setmode, update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_geometry
	mov	ax,0101h
	push	cx
	sub	cx,ax
	mov	ds:[CT_CONDIM],cx	; set CT_CONDIM (CL,CH)
	mov	ds:[CT_CONPOS],dx	; set CT_CONPOS (DL,DH)
	mov	al,bh
	and	al,CTSTAT_BORDER
	mov	ah,al			; AX = 0101h for border, 0000h for none
	mov	ds:[CT_CURMIN],ax	; set CT_CURMIN (AL,AH)
	mov	ds:[CT_SCRMIN],ax	; (every row is a scrolling row)
	sub	cx,ax
	mov	ds:[CT_CURMAX],cx	; set CT_CURMAX (CL,CH)
	mov	ds:[CT_SCRMAX],cx
	pop	cx
	sub	cx,ax
	sub	cx,ax
	mov	ds:[CT_CURDIM],cx	; set CT_CURDIM (width and height)
	call	get_start
	xchg	cx,ax			; CX = offset of the page
	mov	al,dh
	mul	[max_cols]
	add	ax,ax
	mov	dh,0
	add	dx,dx
	add	ax,dx
	add	ax,cx
	mov	ds:[CT_SCREEN]._OFF,ax
	ret
ENDPROC	set_geometry

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_text
;
; Returns the offset of the context's page in a text mode (see get_start),
; where the context's video memory starts at its own page, or 0 in a graphics
; mode, where it's the entire frame.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	AX = offset of the context's page (or 0), and carry set in a graphics
;	mode (or on a virtual page; see get_start)
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_getmode, set_slot
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_text
	cmp	ds:[CT_MODE],MODE_MONO	; a mode up to the MDA's?
	ja	gt8			; no
	call	chk_graphics		; a CGA graphics mode?
	jnc	get_start		; no, so a text mode (0-3 or 7)
gt8:	sub	ax,ax
	stc
	ret
ENDPROC	get_text

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_start
;
; Returns the offset of the context's page in its adapter's video memory (or
; 0 for a virtual page, whose buffer holds only that page).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	AX = offset of the context's page (4K per page), and carry set if
;	the page is virtual
;
; Modifies:
;	AX
;
; Called by:
;	get_text, scroll_buf, set_geometry, show_now, update_biosdata
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_start
	sub	ax,ax
	call	chk_vpage		; is the page virtual?
	jc	gs9			; yes, so it starts at offset 0
	mov	al,16
	mul	ds:[CT_PAGE]
	xchg	al,ah			; AX = page * 1000h
gs9:	ret
ENDPROC	get_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_place
;
; Returns the con_place (and shown_page) index of the context's adapter.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	BX = con_place index of the context's adapter (0 or 4)
;
; Modifies:
;	BX
;
; Called by:
;	chk_vpage, hide_mode, scroll, show_now, show_other, swap_now
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_place
	mov	bl,ds:[CT_STATUS]
	and	bx,CTSTAT_ADAPTER	; BX = 0 or 2
	shl	bx,1
	ret
ENDPROC	get_place

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_vpage
;
; Checks whether the context is on a virtual page (beyond its adapter's
; pages).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	Carry set if the context is on a virtual page (see swap_page)
;
; Modifies:
;	None
;
; Called by:
;	chk_snow, ddvkd_open, free_vbuf, get_start, set_slot, show_now,
;	swap_page
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_vpage
	push	bx
	call	get_place
	mov	bl,byte ptr con_place[bx+3]	; BL = # pages of the adapter
	cmp	ds:[CT_PAGE],bl		; is the page beyond them?
	cmc				; (carry set if so)
	pop	bx
	ret
ENDPROC	chk_vpage

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_bpage
;
; Returns the context's page as the BIOS knows it.  The BIOS keeps a cursor
; position for each of BIOS_PAGES pages (CURSOR_POSN), but a virtual page can
; be any page up to MAX_PAGES, so the BIOS gets one of its own pages instead
; (BIOS_PAGES is a power of 2).  A virtual page's context never has the BIOS
; draw on that page, since its screen is in a buffer, so sharing that page's
; cursor position with another context does no harm; update_biosdata sets it
; before each BIOS call anyway.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	BH = page
;
; Modifies:
;	BH
;
; Called by:
;	ddvkd_getchar, draw_cursor, update_biosdata, update_context,
;	write_curpos
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_bpage
	mov	bh,ds:[CT_PAGE]
	and	bh,BIOS_PAGES - 1
	ret
ENDPROC	get_bpage

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_frame
;
; Returns the segment of the video memory of the context's adapter (B000h for
; an MDA, B800h otherwise).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	AX = segment of the context's adapter's video memory
;
; Modifies:
;	AX
;
; Called by:
;	chk_mem, ddvkd_open, hide_vga, keep_others, restore_screen,
;	save_screen, slot_addr, swap_now, xchg_copy
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_frame
	mov	ax,0B000h
	cmp	ds:[CT_PORT].LB,0B4h	; monochrome adapter?
	je	gf9			; yes
	mov	ah,0B8h
gf9:	ret
ENDPROC	get_frame

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; update_context
;
; This is the reverse of update_biosdata.
;
; Inputs:
;	DS = CONSOLE context
;	AX = previous EQUIP_FLAG
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_int10, get_biosdata, update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	update_context
	push	es
	push	ax
	mov	ax,BIOS
	mov	es,ax
	pop	ax
	ASSUME	ES:BIOS
	mov	[EQUIP_FLAG],ax

	mov	al,ds:[CTS_MODE]
	xchg	[CRT_MODE],al
	mov	ds:[CT_MODE],al

	mov	ax,ds:[CTS_COLS]
	xchg	[CRT_COLS],ax
	mov	ds:[CT_COLS],ax

	mov	ax,ds:[CTS_PORT]
	mov	[ADDR_6845],ax

	mov	al,ds:[CTS_PAGE]
	mov	[ACTIVE_PAGE],al

	mov	ax,ds:[CTS_START]
	mov	[CRT_START],ax

	; mov	ax,[CURSOR_MODE]	; we don't trust CURSOR_MODE
	; mov	ds:[CT_CURTYPE],ax	; update_curtype explains why

	push	bx
	call	get_bpage		; BH = page to the BIOS
	mov	bl,bh
	mov	bh,0
	add	bx,bx			; BX = page's index in CURSOR_POSN
	mov	bx,CURSOR_POSN[bx]
	sub	bx,ds:[CT_CONPOS]	; BX = the BIOS's cursor position
;
; If the BIOS didn't move the cursor, leave CT_CURPOS alone, since it may
; have a pending scroll, which the BIOS never sees (see get_cursor).
;
	call	get_cursor		; AX = the position we gave it
	cmp	ax,bx			; unchanged?
	je	uc9			; yes
	mov	ds:[CT_CURPOS],bx
uc9:	pop	bx
	pop	es
	ret
ENDPROC	update_context

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_biosdata
;
; Returns a byte of the BIOS data as the context sees it, for a program that
; reads the BIOS data directly (eg, BASIC's PEEK(&H449) after DEF SEG=0),
; since the video fields (eg, the mode, columns, and adapter port) describe
; whichever context used the BIOS last.  The context's own values are in the
; BIOS data only while update_biosdata has put them there, so we do the same,
; with interrupts off, and read the byte before update_context puts the others
; back.  Every other session is stopped while one uses the BIOS (see
; ddvkd_int10), so no BIOS call is in progress.
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_LBA = offset of the byte in the BIOS data, eg,
;	49h for the mode)
;	DS = CONSOLE context
;
; Outputs:
;	DX = the byte, and carry clear
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	ddvkd_getmode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_biosdata
	mov	bx,es:[di].DDPRW_LBA
	mov	bh,0			; BX = offset (0-FFh)
	pushf
	cli
	call	update_biosdata		; AX = previous EQUIP_FLAG
	push	es
	mov	dx,BIOS
	mov	es,dx
	mov	dl,es:[bx]
	mov	dh,bh			; DX = the byte
	pop	es
	call	update_context
	popf
	clc
	ret
ENDPROC	get_biosdata

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; update_curtype
;
; Due to a bug in the original IBM PC (5150) BIOS, the initial cursor top and
; bottom scan lines are stored in the high and low *nibbles* of CURSOR_MODE.LB
; instead of the high and low *bytes* of CURSOR_MODE.  Here's the buggy code:
;
;	F177:	C70660006700	MOV	CURSOR_MODE,67H
;
; So, we'll check for that combo (ie, 67h low, 00h high) and compensate.
;
; What's worse is that the same initial values (6,7) are stored in CURSOR_MODE
; for the MDA as well, even though the MDA's defaults are different (11,12),
; and this behavior seems to be true regardless of BIOS revision.  Bummer.
;
; A VGA's BIOS stores the values for its 16-line characters (13,14) instead,
; which would put the cursor below the 8-line characters of 43 or 50 rows
; (see set_rows), so we use the CGA's values, which the BIOS converts with
; the rest (its cursor emulation), as an EGA's does.
;
; Inputs:
;	ES = BIOS
;
; Outputs:
;	AX = cursor type (AH = top scanline, AL = bottom scanline)
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_open
;
	ASSUME	CS:CODE, DS:NOTHING, ES:BIOS, SS:NOTHING
DEFPROC	update_curtype
	mov	ax,[CURSOR_MODE]
	cmp	ax,0067h		; buggy cursor scanline values?
	je	uct0			; yes
	cmp	ax,0D0Eh		; or a VGA's 16-line values?
	jne	uct1			; no
uct0:	mov	ax,0607h		; yes, fix them
uct1:	cmp	[ADDR_6845].LB,0B4h	; MDA?
	jne	uct2			; no
	cmp	ax,0607h		; bogus values for MDA?
	jne	uct2			; no
	mov	ax,0B0Ch		; yes, fix them
uct2:	mov	[CURSOR_MODE],ax
	ret
ENDPROC	update_curtype

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_opt
;
; Checks whether there's only one console (see con_opt).
;
; Inputs:
;	None
;
; Outputs:
;	Carry set if there's only one console, which means that nothing after
;	con_opt can be called
;
; Modifies:
;	None
;
; Called by:
;	ddvkd_close, ddvkd_int09, ddvkd_int10, ddvkd_open, ddvkd_setkeys,
;	release_mode, show_page (also via co9), update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_opt
	cmp	[one_con],1		; (carry set if it's zero)
	cmc
co9:	ret
ENDPROC	chk_opt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_int0a (IRQ2 hardware interrupt handler)
;
; Ends an IRQ2 interrupt, which an EGA or VGA can raise at every vertical
; retrace (on a PC AT, as IRQ9, which the ROM ends on the slave PIC and then
; issues an INT 0Ah for).  Otherwise, the ROM's default handler would mask
; whichever IRQ was in service when it arrived (eg, COM2's, if its handler had
; enabled interrupts), and that device would never interrupt again.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddvkd_init (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_int0a,far
	push	ax
	mov	al,20h			; EOI the master PIC
	out	20h,al
	pop	ax
	iret
ENDPROC	ddvkd_int0a

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_page
;
; Displays the context's page, if it has focus and isn't blocked by another
; context (see chk_blocked); a virtual page is exchanged with the page that
; the adapter is displaying first (see swap_page), and the adapter's mode
; is changed if the context has a text mode of its own (see set_pmode).
;
; The only console's page is always displayed, so there's nothing to do for
; it, and the rest of this is after con_opt.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CH, DX
;
; Called by:
;	release_now, switch_focus, update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	show_page
	call	chk_opt			; one console only?
	jc	co9			; yes
ENDPROC	show_page			; fall into show_now (after con_opt)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; Everything from here to ddvkd_init is for more than one console: switching
; the focus, the virtual pages that consoles beyond an adapter's own pages
; use, the text modes that pages can have, unblocking contexts after a mode
; change (see release_mode), placing, opening, and closing contexts beside
; others, and updating the BIOS keyboard data of a program with its own (see
; set_bios).  A machine with 64K or less has room for none of it, so
; ddvkd_init ends the resident code here instead, sets one_con, and
; ddvkd_open then refuses a second console; nothing before this calls any of
; it for the only console (see chk_opt), which always has the focus and a page
; of its own.  The video memory selectors (see set_slot) are here too, since
; they exist only in protected mode, which needs more than 64K.
;
	DEFLBL	con_opt,near

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_now
;
; The rest of show_page, for more than one console.  Its show_ctx entry
; displays the context's page whether or not it has focus.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CH, DX
;
; Called by:
;	show_other (via show_ctx), show_page (falls into it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	show_now
	mov	ax,ds
	cmp	ax,[ct_focus]		; does the context have focus?
	jne	sp9			; no
	DEFLBL	show_ctx,near		; (see show_other)
	call	chk_blocked		; is another context blocking it?
	jc	sp9			; yes
	call	swap_page
	call	chk_vpage		; still on a virtual page?
	jc	sp9			; yes (see swap_page)
	call	get_place		; BX = con_place index
	push	es
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	al,ds:[CT_PAGE]
	mov	shown_page[bx],al	; record the page being displayed
;
; The adapter's text mode follows the page (see set_pmode), unless the BIOS
; set the mode for this context (see mode_ctx), which may be a graphics mode,
; or have more rows.  When that context returns to its original mode, the
; BIOS sets the adapter's mode again, to a mode that set_hwmode may set once
; more, since we don't record it.  An MDA has only one mode, which is always
; the mode being displayed.
;
	mov	al,ds:[CT_MODE]
	mov	dx,ds
	cmp	dx,[mode_ctx]		; set by the BIOS?
	je	sp2			; yes
	cmp	al,shown_page[bx+1]	; is it the mode being displayed?
	je	sp2			; yes
	mov	shown_page[bx+1],al	; no, but it is now
	call	set_hwmode
sp2:	pop	es
	ASSUME	ES:NOTHING
;
; In one of an EGA or VGA's graphics modes (0Dh-13h), the start address is
; the context's programs' to set (eg, to flip pages), and it's just been
; restored with the rest of the adapter's state (see show_vga).
;
	cmp	ds:[CT_MODE],0Dh
	jae	sp9
	call	get_start		; AX = offset of the context's page
	shr	ax,1
	xchg	bx,ax			; BX = start address (in cells)
	mov	ah,CRTC_STARTHI
	call	write_crtc16
sp9:	ret
ENDPROC	show_now

;
; CGA_MODES has the mode register values that set_hwmode programs.  Their low
; 2 bits are 0 for 40 columns, 1 for 80 columns, and 2 for graphics, which is
; also the order of the BIOS's 6845 values for them (see INT_VPT).
;
	DEFLBL	CGA_MODES,byte
	db	2Ch,28h,2Dh,29h		; modes 0-3
	db	2Ah,2Eh,1Eh		; and modes 4-6

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_hwmode
;
; Sets an adapter's mode without clearing its memory.  The BIOS of an EGA or
; VGA does that if bit 7 of the mode is set (and then set_rows loads its rows
; or font, which every mode set replaces).  A CGA's BIOS always clears all
; 16K, so we program a CGA ourselves: the 6845's timing and character height
; registers (0-9), and the mode and color select registers, along with the
; BIOS's copies of those two (the BIOS writes the former to the mode register
; again after it scrolls, for example).
;
; The 6845's values come from the BIOS's video parameter table, because they
; aren't always a CGA's: a COMPAQ Portable's 80-column text has 14-line
; characters (unless CTRL-ALT-< selected a CGA's), and its BIOS sets cursor
; types to match, which 8-line characters wouldn't display.
;
; Inputs:
;	AL = mode (0-6)
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CH, DX, ES
;
; Called by:
;	set_mode, show_now
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_hwmode
	test	[adapters],ADAPTER_EGA
	jz	shm1			; it's a CGA
	push	ax
	call	update_biosdata		; (the BIOS needs its EQUIP_FLAG)
	pop	ax
	push	bp
	or	al,80h			; bit 7 = no clear
	mov	ah,VIDEO_SETMODE
	pushf
	call	[video_int]
	pop	bp
	jmp	set_rows
shm1:	push	cx
	push	si
	push	es
	mov	bx,offset CGA_MODES
	xlat	CGA_MODES
	mov	bh,al			; BH = mode register value
	mov	dx,ds:[CT_PORT]
	add	dl,4			; DX = mode register port
	and	al,NOT 08h
	out	dx,al			; turn the display off meanwhile
	and	al,03h			; AL = 0, 1, or 2 (see CGA_MODES)
	mov	ah,16
	mul	ah			; AX = offset of the 6845's values
	xchg	si,ax
	mov	al,INT_VPT
	call	far ptr DDINT_GETVEC	; DX:CX -> video parameter table
	add	si,cx
	mov	es,dx			; ES:SI -> values
	mov	ah,0			; AH = 6845 register #
	cld
shm3:	lods	byte ptr es:[si]
	call	write_crtc8		; (DX = 6845 data port)
	inc	ah
	cmp	ah,10
	jb	shm3
	add	dl,3			; DX = mode register port again
	mov	al,bh
	out	dx,al			; new mode, with the display on
	mov	bx,BIOS
	mov	es,bx
	ASSUME	ES:BIOS
	mov	[CRT_MODE_SET],al
;
; The color select register gets the BIOS's value for the mode, too: no
; border, and palette 1 (or white pixels, in mode 6).
;
	cmp	al,1Eh			; mode 6?
	mov	al,30h
	jne	shm6			; no
	mov	al,3Fh
shm6:	inc	dx
	out	dx,al
	mov	[CRT_PALLETTE],al
	pop	es
	ASSUME	ES:NOTHING
	pop	si
	pop	cx
	ret
ENDPROC	set_hwmode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_pmode
;
; A context with a page of its own (ie, one created with all 80 columns and
; 25 rows) changes from one 25-row text mode (0-3) to another in place: it
; stays on its page, which we clear ourselves, and the mode becomes the
; page's mode, which the adapter is given whenever the page is displayed
; (see show_page and set_hwmode).  The BIOS never sets the mode, so the
; adapter's other pages aren't cleared, and no other context is blocked.
; The page is cleared in both modes, since a 40-column mode uses only half
; of it, and the other half would otherwise keep 80-column text that could
; reappear later (eg, in the copy that save_screen makes).
;
; Any other mode change still belongs to the BIOS, and takes the entire
; screen (see update_mode): a change to or from a graphics mode or more
; rows (ie, by a context that has the entire screen now; see mode_ctx), a
; change by a context that shares its page, and any change on an MDA.
;
; Inputs:
;	DS = CONSOLE context
;	[BP+4] = mode requested (ie, the AL that ddvkd_int10 was given)
;
; Outputs:
;	Carry clear if the mode was set in place; otherwise, carry set
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_int10
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_pmode
	mov	al,[bp+4]		; AL = mode requested
	call	chk_pmode		; can it change in place?
	jnc	spm0			; yes
	ret
spm0:	push	si
	mov	si,ds			; SI != 0 (see update_mode)
	push	bx
	push	cx
	push	dx
	push	ax
	mov	cl,0
	call	scroll			; clear it in the old mode
	pop	ax			; AL = mode requested (scroll changes AX)
	call	spm1			; update the context
	mov	cl,100
	call	scroll			; and in the new (inside any border)
	mov	ax,ds
	cmp	ax,[ct_focus]
	jne	spm6
	call	show_cursor
spm6:	pop	dx
	pop	cx
	pop	bx
	pop	si
	clc
	ret
;
; update_mode does the rest, so we enter it (at um0c) with the registers that
; it saves on the stack, and it returns to our caller above.
;
spm1:	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	es
	mov	bl,al
	xchg	bl,ds:[CT_MODE]		; BL = previous mode
	mov	cx,(25 SHL 8) OR 40	; CH = rows
	cmp	al,2			; a 40-column mode (0 or 1)?
	jb	spm2			; yes
	mov	cl,80
spm2:	mov	ds:[CT_COLS].LB,cl
	mov	ah,ds:[CTO_PAGE]	; AH = the context's own page
	jmp	um0c
ENDPROC	set_pmode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_offpage
;
; Checks whether a context on a virtual page can change to the mode requested
; in place (see set_pmode), which then needs neither the screen nor focus,
; and neither does a request of -1, which never changes the mode, or a mode
; that it can use in a window (see chk_gmode).  chk_pmode
; checks just the mode (in AL), for set_pmode.  The only console (see
; con_opt) is never on a virtual page, so ddvkd_init skips its call there
; (see ioctl_offpage).
;
; Inputs:
;	CL = video mode requested (AL for chk_pmode)
;	CH = rows requested (chk_offpage only)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if the mode can be set in place; otherwise, carry set
;
; Modifies:
;	AL (chk_offpage only)
;
; Called by:
;	ddvkd_ioctl (chk_offpage), set_pmode (chk_pmode)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_offpage
	call	chk_gmode		; a graphics mode, in its window?
	jnc	cpm9			; yes
	cmp	cl,-1			; a request of -1?
	je	cpm7			; yes (it never changes the mode)
	call	chk_vpage		; is it on a virtual page?
	cmc
	jc	cpm9			; no
	mov	al,cl
	cmp	ch,25			; the usual 25 rows?
	je	chk_pmode		; yes
	cmp	ch,1			; or rows omitted (0)?
	cmc				; (carry set if not)
	jc	cpm9
	DEFLBL	chk_pmode,near
	cmp	al,MODE_CO80+1		; a text mode (0-3)?
	jae	cpm8			; no
	cmp	ds:[CT_ROWS],0		; with the usual 25 rows?
	jne	cpm8			; no
	cmp	ds:[CTO_DIM],(25 SHL 8) OR 80
	jne	cpm8			; the context shares its page
	cmp	ds:[CT_PORT].LB,0B4h	; monochrome adapter?
	je	cpm8			; yes
	push	ax
	mov	ax,ds
	cmp	ax,[mode_ctx]		; does it have the entire screen?
	pop	ax
	je	cpm8			; yes
cpm7:	clc
	ret
cpm8:	stc
cpm9:	ret
ENDPROC	chk_offpage


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swap_page
;
; A context beyond its adapter's pages is on a virtual page instead: a buffer
; in system memory, shared by every context on that page (see get_vbuf).  To
; display it, its page is exchanged with the page that the adapter is
; displaying (shown_page): both their contents and the page numbers of the
; contexts on them, so the contexts that were displayed now use the buffer,
; and the adapter's own pages never need buffers just to save them.  If no
; context moves to the buffer (eg, they've all been closed), it's freed.
;
; Nothing is exchanged while the context is blocked (see chk_blocked), which
; also keeps any context in a mode other than its original mode on the screen
; (eg, one that uses INT 10h, since the BIOS can't write to a buffer).  The
; contexts' video memory selectors follow their new pages (see set_slot).
; The caller has locked the BIOS (see bios_lock), so no switch or other swap
; can interrupt this one.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	save_screen, show_now
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	swap_page
	call	chk_vpage		; is the context on a virtual page?
	jnc	swp10			; no
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	push	ds
	push	es
	call	swap_now
	call	update_slots
	pop	es
	pop	ds
	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
swp10:	ret
ENDPROC	swap_page

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; save_screen
;
; Called by ddvkd_int10 before the BIOS sets a mode that set_pmode can't,
; after swap_page has displayed the context's page.  The BIOS clears the
; adapter's memory, and the context then has the entire screen (see
; update_mode), so if no context has it yet, and other contexts on the
; adapter have their pages (or regions) there, that memory is copied to a
; buffer (save_seg; see copy_alloc), which they then use instead: their
; output goes on (see chk_output), their video memory selectors map the
; buffer (see set_slot), and restore_screen copies it back when the screen
; is given up.  The context's own region is cleared first, as the BIOS would
; clear it, so that it comes back empty.  If there's no memory for the
; buffer, the others are simply blocked.
;
; A context that has the screen but is hidden (see hide_mode) sets a mode
; only when it's closed (its own requests wait until it's displayed again),
; and the others are on the screen then, so their memory is copied again
; first (see keep_others).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_int10
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	save_screen
	call	swap_page
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	es
	mov	ax,ds
	cmp	[mode_ctx],0		; does any context have the screen?
	je	svs1			; no
	cmp	[mode_ctx],ax		; this one?
	jne	svs9			; no
	call	chk_blocked		; is it hidden?
	jnc	svs9			; no (so the others are saved already)
	call	keep_others		; yes, so save them again
	call	vga_free		; (and its own state isn't needed now)
	jmp	short svs9
svs1:	call	get_frame
	mov	dx,ax			; (a move to the same memory)
	call	move_ctxs		; is another context in the adapter's?
	jnc	svs9			; no
	call	copy_alloc		; AX = the copy, DI = its length
	jc	svs9			; (no memory, so they're blocked)
	push	ax
	push	ds:[CT_COLOR]
	mov	ds:[CT_COLOR].LB,07h	; (the attributes the BIOS clears with)
	mov	cl,0
	call	scroll			; clear this context (and any border)
	pop	ds:[CT_COLOR]
	pop	ax
	push	ds
	mov	ds,dx
	mov	es,ax
	mov	cx,di
	shr	cx,1
	sub	si,si
	sub	di,di
	rep	movsw			; copy the adapter's memory
	pop	ds
	xchg	ax,dx			; AX = adapter's memory, DX = the copy
	call	move_ctxs		; and the others use the copy
svs9:	pop	es
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	save_screen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; move_ctxs
;
; Moves the other contexts on a context's adapter from one copy of its memory
; to another (eg, from the adapter's memory to save_seg).
;
; Inputs:
;	DS = CONSOLE context (which doesn't move)
;	AX = memory to move from
;	DX = memory to move to
;
; Outputs:
;	Carry set if any context was in the memory to move from
;
; Modifies:
;	BX, ES
;
; Called by:
;	hide_mode, hide_vga, keep_others, restore_screen, save_screen,
;	show_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	move_ctxs
	push	cx
	push	bp
	sub	bp,bp			; BP = # contexts moved
	mov	cx,ds:[CT_PORT]		; CX = adapter port
	mov	bx,[ct_head]
mvc1:	test	bx,bx
	jz	mvc8
	mov	es,bx
	cmp	es:[CT_PORT],cx		; is it on the same adapter?
	jne	mvc2			; no
	cmp	es:[CT_SCREEN]._SEG,ax	; and in the memory to move from?
	jne	mvc2			; no
	push	ax
	mov	ax,ds
	cmp	ax,bx			; is it the context that doesn't move?
	pop	ax
	je	mvc2			; yes
	mov	es:[CT_SCREEN]._SEG,dx	; no, so it moves
	inc	bp
mvc2:	mov	bx,es:[CT_NEXT]
	jmp	mvc1
mvc8:	neg	bp			; carry set if any moved
	pop	bp
	pop	cx
	ret
ENDPROC	move_ctxs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copy_alloc
;
; Allocates the buffer for a copy of an adapter's memory (save_seg), which
; holds the other contexts' memory while a context has the screen (see
; save_screen), or that context's memory while it's hidden (see hide_mode).
; On an 80386, the buffer starts on a page boundary in the block that holds
; it (save_addr), so that a V86 machine can have its pages, too (see v86_vid
; and copy_addr).
;
; Inputs:
;	DS = CONSOLE context (on the adapter)
;
; Outputs:
;	Carry clear if successful: AX = save_seg, DI = length of the copy
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	mode_switch, save_ctx, save_screen
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	copy_alloc
	push	bx
	push	cx
	push	dx
	push	ds
	call	slot_addr		; SI:DI = length of adapter's memory
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	push	di
	call	chk_paged		; an 80386?
	jb	cal1			; no
	add	di,1000h-16		; yes (room for a page boundary)
cal1:	mov	bx,MCBOWNER_SYSTEM
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_NONE
	call	far ptr DDINT_CPU	; DX:CX = the block's address
	pop	di			; DI = length of the copy
	jc	cal9
	mov	save_addr[0],cx
	mov	save_addr[2],dx
	call	copy_addr		; DX:CX = its first page boundary
	mov	ax,CPU_MAP SHL 8	; (a GDT data selector, SI:DI = length)
	call	far ptr DDINT_CPU	; AX = its selector (or segment)
	jc	cal8
	mov	[save_seg],ax
	jmp	short cal9
cal8:	call	free_copy		; (the block)
	stc
cal9:	pop	ds
	ASSUME	DS:NOTHING
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	copy_alloc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; save_ctx
;
; A context that ddvkd_open puts in the adapter's memory while another
; context is blocking it uses the other contexts' copy (see save_screen), or
; if there's none yet (eg, the context that has the screen was alone), a new
; one, which starts blank.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if successful (the context's CT_SCREEN._SEG is the copy);
;	carry set if there's no memory for a new one
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_open
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	save_ctx
	mov	ax,[save_seg]
	test	ax,ax			; is there a copy?
	jnz	svc8			; yes
	push	cx
	push	si
	push	di
	push	es
	call	copy_alloc		; AX = the copy, DI = its length
	jc	svc7
	mov	es,ax
	mov	cx,di
	shr	cx,1
	sub	di,di
	push	ax
	mov	ax,0720h
	rep	stosw			; clear it
	pop	ax
svc7:	pop	es
	pop	di
	pop	si
	pop	cx
	jc	svc9
svc8:	mov	ds:[CT_SCREEN]._SEG,ax	; the context uses the copy
svc9:	ret
ENDPROC	save_ctx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mode_switch
;
; A switch to another context on the adapter of the context that has the
; screen (mode_ctx) hides that context first (see hide_mode, or in one of an
; EGA or VGA's graphics modes, hide_vga), and a switch back to it displays it
; again (see show_mode and show_vga).  If there's no buffer to hide it in
; (see copy_alloc and vga_alloc), the switch can't happen.
;
; The buffer for the other contexts' memory (save_seg) exists only if one of
; them was in the adapter's memory when the context took the screen (see
; save_screen); if none was (eg, the session manager, started alone), the
; buffer is allocated now, as blank cells, which the adapter's memory gets.
;
; Inputs:
;	CX = context to switch to
;
; Outputs:
;	Carry set if the switch can't happen
;
; Modifies:
;	None
;
; Called by:
;	switch_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	mode_switch
	push	ax
	mov	ax,[mode_ctx]
	test	ax,ax			; does any context have the screen?
	jz	msw9			; no (and carry is clear)
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	mov	ds,ax			; DS = context with the screen
	cmp	ax,cx			; switching to it?
	jne	msw2			; no
	call	chk_blocked		; yes; is it hidden?
	jnc	msw8			; no
	cmp	ds:[CT_MODE],0Dh	; yes; in a graphics mode of a VGA?
	jb	msw1			; no
	call	show_vga		; yes, so restore its state
	call	show_windows
	jmp	short msw7
msw1:	call	show_mode		; display it again
	jmp	short msw7
msw2:	call	chk_blocked		; is it hidden already?
	jc	msw7			; yes
	mov	es,cx
	mov	ax,es:[CT_PORT]
	cmp	ax,ds:[CT_PORT]		; is the other context on its adapter?
	jne	msw7			; no
	cmp	[save_seg],0		; is there a copy of the others?
	jne	msw2b			; yes
	call	copy_alloc		; AX = the copy, DI = its length
	jc	msw8			; (no memory, so it can't be hidden)
	push	cx
	mov	es,ax
	mov	cx,di
	shr	cx,1
	mov	ax,0720h
	sub	di,di
	rep	stosw			; blank cells
	pop	cx
;
; A context in one of an EGA or VGA's graphics modes (0Dh-13h) has more
; memory than the buffer holds, and its programs set the adapter's registers
; themselves (see CPU_V86), so it's hidden by saving all of its state (see
; hide_vga), which only a VGA in protected mode can do.
;
msw2b:	cmp	ds:[CT_MODE],0Dh
	jb	msw2a
	call	hide_vga
	jc	msw8
	jmp	short msw7
msw2a:	call	hide_mode
msw7:	clc
msw8:	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
msw9:	pop	ax
	ret
ENDPROC	mode_switch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hide_mode
;
; Hides the context that has the screen (mode_ctx) so that another context
; on its adapter can be displayed: the adapter's memory and the other
; contexts' copy (see save_screen) are exchanged, so the buffer has its
; memory now (where its video memory selector maps it, so that its programs
; can keep drawing) and they use the adapter's again, in the other context's
; mode, which is set without clearing anything (see set_hwmode).  While
; it's hidden (mode_hid), it's the only context that's blocked (see
; chk_blocked), so its output waits, and so does any INT 10h call from its
; session (see wait_focus).
;
; Inputs:
;	DS = CONSOLE context (mode_ctx)
;	CX = context to display
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	hide_vga (via shown_mode), mode_switch, show_mode (via shown_mode),
;	show_vga (via shown_mode)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	hide_mode
	push	cx
	call	xchg_copy		; AX = adapter's memory, DX = the copy
	pop	bx
	push	ds
	mov	ds,bx			; DS = context to display
	call	set_mode
	mov	cl,ds:[CT_MODE]
	pop	ds
	xchg	ax,dx
	call	move_ctxs		; the others use the adapter's again
	mov	al,-1			; AL = new mode_hid
	DEFLBL	shown_mode,near
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	[mode_hid],al
	call	get_place		; BX = con_place index
	mov	shown_page[bx+1],cl	; (the mode being displayed)
	ASSUME	ES:NOTHING
	call	set_vio			; (whose ports it has while it's shown)
	jmp	wake_ctxs		; (and their video memory selectors)
ENDPROC	hide_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_mode
;
; Displays a hidden context again (see hide_mode): the adapter's memory and
; the buffer are exchanged again, so the other contexts use their copy and
; the context has the adapter's, and its mode is set again (see set_mode),
; with its background and palette in modes 4 and 5.  The rest of what the
; context's programs set themselves (eg, with OUT) isn't.
;
; Inputs:
;	DS = CONSOLE context (mode_ctx)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	mode_switch
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	show_mode
	call	xchg_copy		; AX = adapter's memory, DX = the copy
	call	move_ctxs		; the others use the copy again
	call	set_mode
	mov	al,ds:[CT_MODE]
	sub	al,4
	cmp	al,2			; mode 4 or 5?
	jae	shw2			; no
	mov	cl,ds:[CT_COLOR].HB
	call	set_gfxclr		; yes, so set background and palette
shw2:	mov	al,0			; AL = new mode_hid
	mov	cl,ds:[CT_MODE]
	jmp	shown_mode
ENDPROC	show_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hide_vga
;
; Hides the context that has the screen (mode_ctx) in one of a
; VGA's graphics modes (0Dh-13h), whose programs set the adapter's registers
; themselves, so its programs must stop, and the adapter's state must be
; saved: the BIOS saves its registers, DAC, and BIOS data (VIDEO_STATE), and
; all four planes are copied (see vga_save), to a block of their own (see
; vga_alloc); then the other context's mode is set, and the other contexts
; use the adapter's memory again, with their copy (see save_screen) put back
; there.  While the context is hidden, its video memory selector isn't
; present (see set_slot), so its programs wait when they touch it, and a V86
; machine that had the adapter's ports doesn't run at all (see CPU_V86).
; First, though, the graphics in any windows there are saved separately, since
; the programs that draw them don't wait (see hide_windows).
;
; Inputs:
;	DS = CONSOLE context (mode_ctx)
;	CX = context to display
;
; Outputs:
;	Carry set if it can't be hidden
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	mode_switch
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	hide_vga
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	push	cx
	call	vga_alloc		; is there a VGA, and memory for it?
	jc	hg8			; no
	call	hide_windows
	call	vga_save
	pop	cx
	pop	ds
	ASSUME	DS:NOTHING
	push	ds
	mov	ds,cx			; DS = context to display
	call	set_mode
	call	vga_off			; (until its memory is back)
	mov	cl,ds:[CT_MODE]
	pop	ds
	push	cx
	call	slot_addr		; SI:DI = length of adapter's memory
	call	get_frame		; AX = its segment
	mov	dx,[save_seg]
	push	ds
	mov	es,ax
	mov	ds,dx
	mov	cx,di
	shr	cx,1
	sub	di,di			; (and SI is zero)
	rep	movsw			; the others' memory goes back
	pop	ds
	call	vga_on
	xchg	ax,dx			; AX = the copy, DX = adapter's memory
	call	move_ctxs		; and they use the adapter's again
	pop	cx
	mov	al,-1			; AL = new mode_hid
	jmp	shown_mode		; (which clears carry)
hg8:	pop	cx
	pop	ds
	ret
ENDPROC	hide_vga

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_vga
;
; Does the reverse of hide_vga: the other contexts go back to their copy, the
; planes and then the rest of the adapter's state are restored (see
; vga_restore), and the context's selector is present again, so its programs
; continue.
;
; Inputs:
;	DS = CONSOLE context (mode_ctx)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	mode_switch
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	show_vga
	call	keep_others		; the others use their copy again
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	call	vga_restore
	call	vga_free
	pop	ds
	ASSUME	DS:NOTHING
	mov	al,0			; AL = new mode_hid
	mov	cl,ds:[CT_MODE]
	jmp	shown_mode
ENDPROC	show_vga

;
; VGA_IDX lists the index registers that vga_save and vga_restore copy (the
; DAC's state and address last, which vga_restore treats differently).
;
	DEFLBL	VGA_IDX,byte
	db	0C4h,0CEh,0D4h,0C7h,0C8h
VGA_NIDX	equ	$ - VGA_IDX

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_alloc
;
; Allocates the block for a VGA's state (see hide_vga): its four 64K planes,
; followed by what the BIOS saves (its registers, DAC, and BIOS data; see
; VIDEO_STATE), which only a VGA's BIOS can (since an EGA's registers can't
; be read), and only in protected mode, where the block can be anywhere (in
; real mode, a program would also write the adapter's memory itself).
;
; Inputs:
;	DS = CODE
;
; Outputs:
;	Carry clear if successful (vga_addr and vga_state set)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	hide_vga
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	vga_alloc
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	cmp	[CPU_TYPE],2		; protected mode? (carry set if not)
	ASSUME	ES:NOTHING
	jb	vga9			; no
	mov	ax,VIDEO_GETDCC
	pushf
	call	[video_int]
	cmp	al,1Ah			; a VGA?
	jne	vga8			; no
	mov	ax,VIDEO_STATE SHL 8
	mov	cx,7			; (registers, BIOS data, and DAC)
	pushf
	call	[video_int]		; BX = blocks of 64 bytes
	cmp	al,VIDEO_STATE		; does the BIOS have the function?
	jne	vga8			; no
	mov	cl,6
	shl	bx,cl
	mov	[vga_state],bx
	lea	di,[bx+VGA_NIDX+1]
	mov	si,4			; SI:DI = 4 planes, the state, and
					; a copy of the index registers
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_NONE
	call	far ptr DDINT_CPU	; DX:CX = the block's address
	jc	vga9
	mov	vga_addr[0],cx
	mov	vga_addr[2],dx
	ret				; (and carry is clear)
vga8:	stc
vga9:	ret
ENDPROC	vga_alloc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_save
;
; Has the BIOS save the adapter's state (see VIDEO_STATE), and then sets the
; registers that let us read each plane in turn (see vga_raw) and copies
; them to the block (see vga_alloc).  The index registers (and the DAC's
; state and address) are copied, too, before the BIOS saves the state (since
; its own register accesses change them), so that a program interrupted
; between an index and its data continues as before (see VGA_IDX); a DAC
; color that's only partly written or read can't be.  The BIOS saves the
; latches through the last byte of each plane, which it overwrites (see
; vga_latch).
;
; Inputs:
;	DS = CODE
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	hide_vga
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	vga_save
	mov	al,1			; save
	call	vga_bios
	call	vga_raw
	sub	bx,bx			; BX = plane
vgs1:	mov	dx,3CEh
	mov	ah,bl
	mov	al,4
	out	dx,ax			; read map select = this plane
	push	bx
	call	vga_map			; AX = selector for its copy
	mov	es,ax
	push	ds
	mov	ax,0A000h
	mov	ds,ax
	sub	si,si
	sub	di,di
	mov	cx,8000h
	rep	movsw
	pop	ds
	call	vga_unmap
	pop	bx
	inc	bx
	cmp	bl,4
	jb	vgs1
	ret
ENDPROC	vga_save

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_restore
;
; Copies the planes back from the block (see vga_save), and then has the
; BIOS restore the state, which includes the registers that vga_raw changed,
; and reloads the latches, which the BIOS restores wrongly (see vga_latch),
; and the index registers, which it changes.
;
; Its vga_bios entry has the BIOS save the state (AL = 1, for vga_save) or
; restore it (AL = 2), copying the index registers before a save or after a
; restore.
;
; Inputs:
;	DS = CODE
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	show_vga, vga_save (via vga_bios)
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	vga_restore
	call	vga_raw
	sub	bx,bx			; BX = plane
vgr1:	mov	dx,3C4h
	mov	cl,bl
	mov	ah,1
	shl	ah,cl
	mov	al,2
	out	dx,ax			; map mask = this plane
	push	bx
	call	vga_map			; AX = selector for its copy
	push	ds
	mov	ds,ax
	mov	ax,0A000h
	mov	es,ax
	sub	si,si
	sub	di,di
	mov	cx,8000h
	rep	movsw
	mov	ax,ds
	pop	ds
	mov	es,ax			; ES = the copy's selector
	call	vga_unmap
	pop	bx
	inc	bx
	cmp	bl,4
	jb	vgr1
	mov	al,2			; restore
	DEFLBL	vga_bios,near
	push	ax
	mov	bx,4
	call	vga_map			; AX = selector for the state
	mov	es,ax
	pop	ax
	mov	di,[vga_state]		; ES:DI -> the index registers' copy
	mov	si,offset VGA_IDX
	mov	dh,3			; (DL comes from VGA_IDX)
	mov	cx,VGA_NIDX
	cmp	al,1			; save?
	jne	vgr2			; no
vgr1a:	lods	byte ptr cs:[si]
	mov	dl,al
	in	al,dx
	stosb
	loop	vgr1a
;
; The attribute controller's index (3C0h) is copied with its flip-flop (in
; bit 7: set if the next OUT to 3C0h is data), which no port reports: the
; value of the index's register goes to 3C0h, where it's either written
; again (as data, and the index is the same) or becomes the index.
;
	mov	dl,0C0h
	in	al,dx			; AL = index
	mov	ah,al
	inc	dx
	in	al,dx			; AL = its register's value
	dec	dx
	out	dx,al
	in	al,dx			; is the index the same?
	cmp	al,ah
	xchg	ax,bx			; BH = index
	mov	al,bh
	jne	vgr1b			; no (the flip-flop was on the index)
	or	al,80h			; yes (it was on data)
vgr1b:	stosb
	mov	al,1
vgr2:	push	cx
	push	si
	push	di
	mov	ah,VIDEO_STATE
	mov	cx,7			; (registers, BIOS data, and DAC)
	sub	bx,bx			; ES:BX -> the state
	pushf
	call	[video_int]
	pop	di
	pop	si
	pop	cx
	jcxz	vgr9			; (it was a save)
	push	cx
	push	si
	call	vga_latch
	pop	si
	pop	cx
	mov	dh,3
	dec	cx
	dec	cx			; (all but the DAC's)
vgr3:	lods	byte ptr cs:[si]
	mov	dl,al
	mov	al,es:[di]
	inc	di
	out	dx,al
	loop	vgr3
;
; The DAC's address (3C8h) is the next color to read when it's reading
; (its state, 3C7h, is 3), and the color to read is what goes to 3C7h.
;
	mov	ax,es:[di]		; AL = DAC state, AH = its address
	mov	dl,0C8h
	cmp	al,3			; reading?
	jne	vgr4			; no
	dec	ah
	dec	dx			; DX = 3C7h
vgr4:	mov	al,ah
	out	dx,al
	mov	ah,es:[di+2]		; AH = attribute index and flip-flop
	mov	dl,0DAh
	in	al,dx			; (the flip-flop is on the index now)
	mov	dl,0C0h
	mov	al,ah
	and	al,7Fh
	out	dx,al			; (and on data now)
	test	ah,ah			; was it on data?
	js	vgr9			; yes
	mov	dl,0DAh
	in	al,dx			; no
vgr9:
ENDPROC	vga_restore			; fall into vga_unmap

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_unmap
;
; Frees the selector in ES (from vga_map).
;
; Inputs:
;	ES = selector
;	DS = CODE
;
; Outputs:
;	ES = DS
;
; Modifies:
;	AX, BX, CX, ES
;
; Called by:
;	vga_restore (also falls into it), vga_save
;
DEFPROC	vga_unmap
	mov	bx,es
	push	ds
	pop	es
	sub	cx,cx			; (CX = 0 for one selector)
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU
	ret
ENDPROC	vga_unmap

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_map
;
; Returns a selector for plane BX's copy (0-3), or the state's (4), in the
; block (see vga_alloc).  The state's selector covers 64K, too, since the
; BIOS's restore reads past it (eg, its port address at 463h, while DS is
; the state's), which real mode allows.
;
; Inputs:
;	BX = plane (0-3), or 4 for the state
;	DS = CODE
;
; Outputs:
;	AX = selector
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	vga_restore, vga_save
;
DEFPROC	vga_map
	mov	cx,vga_addr[0]
	mov	dx,vga_addr[2]
	add	dx,bx			; (64K for each plane)
	sub	di,di
	mov	si,1			; SI:DI = 64K
	mov	ax,CPU_MAP SHL 8	; (a GDT data selector)
	call	far ptr DDINT_CPU
	ret
ENDPROC	vga_map

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_raw
;
; Sets the registers that make each plane a 64K array at A0000h: no chain-4
; or odd/even addressing, read mode 0 and write mode 0 (with no set/reset,
; rotation, or function, and every bit written), with the screen off, since
; it would show the planes that way while they're copied (the mode that's
; set afterward, or the state that's restored, turns it on).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	vga_latch, vga_restore, vga_save
;
DEFPROC	vga_raw
	call	vga_off
	mov	dx,3C4h
	mov	ax,0604h		; memory mode
	out	dx,ax
	mov	dl,0CEh
	mov	ax,0001h		; enable set/reset
	out	dx,ax
	mov	al,03h			; data rotate
	out	dx,ax
	mov	al,05h			; mode
	out	dx,ax
	mov	ax,0506h		; miscellaneous
	out	dx,ax
	mov	ax,0FF08h		; bit mask
	out	dx,ax
	ret
ENDPROC	vga_raw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_latch
;
; Loads the latches again after the BIOS restores the state, since the IBM
; VGA BIOS loads them from the wrong planes (its map masks are 0, 1, 2, and
; 4, rather than 1, 2, 4, and 8): each byte that it saved is written to the
; last byte of its plane, which is then read, and the registers that changes
; are set again from the state.
;
; Inputs:
;	ES = the state's selector
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	vga_restore
;
DEFPROC	vga_latch
	push	ds
	mov	bx,es:[0]		; ES:BX -> the hardware state
	call	vga_raw
	mov	ax,0A000h
	mov	ds,ax
	mov	dx,3C4h
	mov	ax,0102h		; AH = plane 0's map mask
	lea	si,[bx+42h]		; (the latches)
vgl1:	out	dx,ax
	mov	cl,es:[si]
	mov	ds:[0FFFFh],cl
	inc	si
	shl	ah,1
	cmp	ah,10h
	jb	vgl1
	mov	cl,ds:[0FFFFh]		; (which loads them)
	pop	ds
	mov	al,1			; (DX = 3C4h)
	lea	si,[bx+5]		; sequencer registers 1-4
	mov	cx,4
	call	vgl2
	mov	dl,0CEh
	mov	al,0
	lea	si,[bx+37h]		; graphics registers 0-8
	mov	cl,9
vgl2:	mov	ah,es:[si]
	out	dx,ax
	inc	ax			; (the next register)
	inc	si
	loop	vgl2
	ret
ENDPROC	vga_latch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_off
;
; Turns the screen off, and its vga_on entry turns it on again, with the
; screen off bit of the sequencer's clocking mode register.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	hide_vga (also via vga_on), vga_raw
;
DEFPROC	vga_off
	push	ax
	mov	ah,20h
	jmp	short vgb1
	DEFLBL	vga_on,near
	push	ax
	mov	ah,0
vgb1:	push	dx
	mov	dx,3C4h
	mov	al,1
	out	dx,al
	inc	dx
	in	al,dx
	and	al,NOT 20h
	or	al,ah
	out	dx,al
	pop	dx
	pop	ax
	ret
ENDPROC	vga_off

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_owner
;
; The registers of a context's adapter are a program's if the context that
; has the screen (mode_ctx) is on it, shown, and in one of an EGA or VGA's
; graphics modes (0Dh-13h), whose programs set them themselves (see
; hide_vga), so a focus switch leaves its cursor alone.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	Carry set if the registers of its adapter are a program's
;
; Modifies:
;	None
;
; Called by:
;	switch_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_owner
	push	ax
	push	es
	mov	ax,[mode_ctx]
	test	ax,ax			; does a context have the screen?
	jz	cw9			; no (and carry is clear)
	mov	es,ax
	mov	ax,es:[CT_PORT]
	cmp	ax,ds:[CT_PORT]		; is it on this adapter,
	jne	cw8			; no
	cmp	[mode_hid],0		; and shown,
	jne	cw8			; no
	cmp	es:[CT_MODE],0Dh	; in one of those modes?
	cmc				; (carry set if so)
	jmp	short cw9
cw8:	clc
cw9:	pop	es
	pop	ax
	ret
ENDPROC	chk_owner

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vga_free
;
; Frees the block (see vga_alloc), if any.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	save_screen, show_vga
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	vga_free
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	sub	cx,cx
	sub	dx,dx
	xchg	cx,vga_addr[0]
	xchg	dx,vga_addr[2]		; DX:CX = the block (or zero)
	mov	ax,cx
	or	ax,dx			; is there one?
	jz	vgf9			; no
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU
vgf9:	pop	ds
	ASSUME	DS:NOTHING
	ret
ENDPROC	vga_free

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_mode
;
; Sets the adapter's mode to a context's, without clearing its memory (see
; set_hwmode), and with the context's rows, if it has more than 25 (which
; set_hwmode's call to set_rows loads).  An MDA has only one mode.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	BX, CX, ES
;
; Called by:
;	hide_mode, hide_vga, show_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_mode
	cmp	ds:[CT_PORT].LB,0B4h	; monochrome adapter?
	je	smd9			; yes
	push	ax
	push	dx
	mov	ah,ds:[CT_CONDIM].HB
	inc	ah			; AH = rows
	cmp	ah,25			; more than 25?
	jbe	smd1			; no
	mov	ds:[CT_ROWS],ah		; yes (see set_rows)
	mov	al,2			; a VGA displays 350 scan lines for 43
	cmp	ah,43
	jne	smd0
	dec	ax			; and 400 for any others
smd0:	mov	ah,VIDEO_ALTSEL
	mov	bl,VALT_SCANLINES
	pushf
	call	[video_int]
smd1:	mov	al,ds:[CT_MODE]
	call	set_hwmode
	pop	dx
	pop	ax
smd9:	ret
ENDPROC	set_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_font (IOCTL_SETFONT)
;
; Gives an EGA or VGA's 25-row text modes a font of our own (eg, from MODE
; FONT), which we keep in system memory and load after every mode set (see
; load_font), until a request with no lines returns the adapter's own font.
; A BASIC string holds at most 255 bytes, so a font can arrive in pieces:
; each has the lines of characters DL and up, and the font is loaded once
; it has its last character (FFh).  A font with fewer lines than the
; adapter's characters (14 on an EGA, 16 on a VGA) gets blank lines above and
; below each character, except that a line-drawing or block character
; (B0h-DFh) repeats its top and bottom lines, so it still meets its
; neighbors.
;
; Or if bit 7 of DH is set, the font is for as many rows as the adapter's scan
; lines have room for (font_rows), so it's kept as it is, and only a mode set
; that asks for those rows loads it (see ddvkd_setmode and load_rows); until
; then, and in other consoles, 25-row modes use the adapter's own font.  Such
; a font has at least 8 lines, for 50 rows at most.  There's only one font at
; a time, whichever kind it is.  The only console has no fonts (see
; ddvkd_init).
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_ADDR -> the characters' lines)
;	CX = length of the lines
;	DL = first character
;	DH = lines per character (0 for the adapter's own font), with bit 7
;	set for a font with rows of its own
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if successful
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_font
	test	[adapters],ADAPTER_EGA	; is there an EGA or VGA?
	jz	fn1			; no
	cmp	ds:[CT_PORT].LB,0B4h	; is the context on it?
	jne	fn2			; yes
fn1:	jmp	ddvkd_none
fn2:	mov	ax,VIDEO_GETDCC
	pushf
	call	[video_int]
	mov	bx,(14 SHL 8) OR 1	; BH = an EGA's lines, BL = its font
	cmp	al,1Ah			; a VGA?
	jne	fn3			; no
	mov	bx,(16 SHL 8) OR 4	; yes
fn3:	mov	al,dh
	and	al,7Fh			; AL = the font's lines
	cmp	al,bh			; more than the adapter's?
	ja	fn1			; yes
	cmp	al,dh			; a font with rows of its own?
	je	fn3b			; no
	cmp	al,bh			; yes, so it must have fewer lines
	je	fn1
	cmp	al,8			; but no fewer than 8
	jb	fn1
fn3b:	push	di
	push	es
	push	bp
	push	ds
	lds	si,es:[di].DDPRW_ADDR	; DS:SI -> the characters' lines
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	test	dh,dh			; the adapter's own font?
	jnz	fn4			; no
	sub	cx,cx
	mov	[font_cell],cl		; (no font; see set_rows)
	mov	[font_rows],cl
	xchg	cx,[font_seg]		; CX = our font, if any
	jcxz	fn3a
	call	free_buf
fn3a:	mov	al,bl
	mov	ah,VIDEO_FONT SHR 8	; AX = function for the adapter's font
	mov	bl,0			; (font block 0)
	jmp	short fn7
fn4:	mov	bp,cx			; BP = length of the lines
	mov	ax,[font_seg]
	test	ax,ax			; do we have a font yet?
	jnz	fn5			; yes
	mov	ah,bh
	xchg	di,ax			; DI = length of 256 characters
	call	alloc_sys		; AX = its segment
	jc	fn10
	mov	[font_seg],ax
fn5:	push	ax
	mov	al,0
	test	dh,dh			; does it have rows of its own?
	jns	fn5a			; no
	and	dh,7Fh
	mov	al,25
	mul	bh			; AX = the adapter's scan lines
	div	dh			; AL = the font's rows
	mov	bh,dh			; BH = its lines (so none are added)
fn5a:	mov	[font_rows],al
	mov	[font_cell],bh
	pop	es			; ES = the font's segment
	ASSUME	ES:NOTHING
	mov	al,dl
	mul	bh
	xchg	di,ax			; ES:DI -> character DL's lines
	sub	bh,dh			; BH = lines to add
	mov	bl,bh
	shr	bl,1			; BL = lines above
	sub	bh,bl			; BH = lines below
	mov	ch,0
fn6:	mov	al,dh
	cbw
	sub	bp,ax			; lines for another character?
	jb	fn8			; no
	mov	al,dl
	sub	al,0B0h
	cmp	al,30h			; a line-drawing or block character?
	sbb	ah,ah			; AH = FFh if so
	mov	al,[si]
	and	al,ah			; AL = its top line, or 0
	mov	cl,bl
	rep	stosb
	mov	cl,dh
	rep	movsb
	mov	al,[si-1]
	and	al,ah			; AL = its bottom line, or 0
	mov	cl,bh
	rep	stosb
	inc	dl			; was that the last character?
	jnz	fn6			; no
	cmp	[font_rows],0		; yes; does it have rows of its own?
	jne	fn8			; yes, so wait for a mode with them
	call	font_regs		; no, so load the font
;
; The font is loaded now if the adapter is in a 25-row text mode (ie, no
; context has another mode), or otherwise when one is set (see load_font).
;
fn7:	pop	ds			; DS = CONSOLE context again
	cmp	[mode_ctx],0		; does a context have another mode?
	jne	fn9			; yes
	call	video_ctx
	jmp	short fn9
fn8:	pop	ds
fn9:	pop	bp
	pop	es
	pop	di
	clc
	ret
fn10:	pop	ds
	pop	bp
	pop	es
	pop	di
	jmp	ddvkd_none
ENDPROC	set_font

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_font
;
; Loads our font (see set_font) after the BIOS has set a 25-row mode (see
; set_rows), if it's a text mode, since every mode set loads the BIOS's font,
; and if the font is for 25 rows.
;
; Inputs:
;	DS = CONSOLE context (whose mode the BIOS just set)
;	ES = BIOS
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, ES
;
; Called by:
;	set_rows
;
	ASSUME	CS:CODE, DS:NOTHING, ES:BIOS, SS:NOTHING
DEFPROC	load_font
	cmp	[CRT_MODE],MODE_CO80	; a text mode (0-3)?
	ja	lf9			; no
	cmp	[font_rows],0		; does the font have rows of its own?
	jne	lf9			; yes
	push	cx
	push	dx
	push	bp
	call	font_regs
	pushf
	call	[video_int]
	pop	bp
	pop	dx
	pop	cx
lf9:	ret
ENDPROC	load_font

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_rows
;
; Loads our font (see set_font) after the BIOS has set a text mode for more
; than 25 rows (see set_rows), if the font has those rows, which the BIOS then
; gives us.  An 8-line font replaces the BIOS's 8x8 font for any rows (eg, for
; a VGA's 43 rows, since they have 350 scan lines instead of 400).
;
; Inputs:
;	CH = rows
;	DS = CONSOLE context (whose mode the BIOS just set)
;
; Outputs:
;	Carry clear if the font was loaded, set if it doesn't have the rows
;
; Modifies:
;	AX, BX, ES
;
; Called by:
;	set_rows
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	load_rows
	cmp	ch,[font_rows]		; are these the font's rows?
	je	lr1			; yes
	cmp	[font_cell],8		; no, but does it have 8 lines?
	stc
	jne	lr9			; no
lr1:	push	cx
	push	dx
	push	bp
	call	font_regs
	mov	al,VIDEO_FONTROWS AND 0FFh
	pushf
	call	[video_int]
	mov	cx,ds:[CT_DEFTYPE]	; the mode set the cursor's type, too
	call	fit_cursor		; (see update_mode)
	mov	ah,VIDEO_SETCTYPE
	pushf
	call	[video_int]
	pop	bp
	pop	dx
	pop	cx
	clc
lr9:	ret
ENDPROC	load_rows

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; font_cursor
;
; If the context has the rows of our font (see set_font), converts a cursor
; type for 8-line characters to the font's lines, since the BIOS's cursor
; emulation is off (see set_rows): the bottom scan line moves down by the
; difference, and so does the top one, unless it's in the top half.
; fit_cursor does that whatever the context's rows are.
;
; Inputs:
;	CX = cursor type (CH = top scan line, CL = bottom scan line)
;	DS = CONSOLE context
;
; Outputs:
;	CX = cursor type
;
; Modifies:
;	AX, CX
;
; Called by:
;	load_rows (fit_cursor), set_curtype
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	font_cursor
	mov	al,ds:[CT_CONDIM].HB
	inc	ax			; AL = rows
	cmp	al,[font_rows]		; the font's rows?
	jne	fc9			; no
	DEFLBL	fit_cursor,near
	mov	al,[font_cell]
	sub	al,8			; AL = lines more than 8
	add	cl,al
	cmp	ch,4			; top scan line in the top half?
	jb	fc9			; yes
	add	ch,al
fc9:	ret
ENDPROC	font_cursor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; font_regs
;
; Sets the inputs of VIDEO_FONT for our font (see set_font).
;
; Inputs:
;	None
;
; Outputs:
;	AX = VIDEO_FONT, BH = lines per character, BL = 0 (font block 0)
;	CX = 256 characters, DX = 0 (the first), ES:BP -> our font
;
; Modifies:
;	AX, BX, CX, DX, BP, ES
;
; Called by:
;	load_font, load_rows, set_font
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	font_regs
	mov	es,[font_seg]
	sub	bp,bp			; ES:BP -> our font
	mov	cx,256			; CX = all its characters
	sub	dx,dx			; DX = the first
	mov	bh,[font_cell]		; BH = their lines
	mov	bl,0			; (font block 0)
	mov	ax,VIDEO_FONT
	ret
ENDPROC	font_regs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; xchg_copy
;
; Exchanges an adapter's memory with the buffer (see copy_alloc).
;
; Inputs:
;	DS = CONSOLE context (on the adapter)
;
; Outputs:
;	AX = adapter's memory, DX = save_seg
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	hide_mode, show_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	xchg_copy
	call	slot_addr		; SI:DI = length of adapter's memory
	call	get_frame		; AX = its segment
	mov	dx,[save_seg]
	push	ax
	push	ds
	mov	es,ax
	mov	ds,dx
	mov	cx,di
	shr	cx,1
	sub	di,di			; (and SI is zero)
xc1:	mov	ax,es:[di]
	movsw
	mov	[si-2],ax
	loop	xc1
	pop	ds
	pop	ax
	ret
ENDPROC	xchg_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; keep_others
;
; Before the BIOS sets a mode for a hidden context (ie, when it's closed),
; which clears the adapter's memory, the other contexts on its adapter go
; back to their copy (see save_screen), which replaces the context's own.
;
; Inputs:
;	DS = CONSOLE context (mode_ctx)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	save_screen, show_vga
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	keep_others
	call	slot_addr		; SI:DI = length of adapter's memory
	call	get_frame		; AX = its segment
	mov	dx,[save_seg]
	push	ds
	mov	ds,ax
	mov	es,dx
	mov	cx,di
	shr	cx,1
	sub	di,di			; (and SI is zero)
	rep	movsw			; copy the others' memory
	pop	ds
	call	move_ctxs		; and they use the copy again
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	[mode_hid],0		; (the context isn't hidden now)
	ASSUME	ES:NOTHING
	ret
ENDPROC	keep_others

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_saved
;
; The rest of chk_output, for a blocked context.
;
; Inputs:
;	AX = CONSOLE context
;
; Outputs:
;	Carry set if the context's memory is the adapter's
;
; Modifies:
;	None
;
; Called by:
;	chk_output
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_saved
	push	ds
	mov	ds,ax
	call	chk_mem			; is its memory the adapter's?
	pop	ds
	stc
	je	csv9			; yes
	clc				; no (it's a buffer)
csv9:	ret
ENDPROC	chk_saved

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_mem
;
; Checks whether the context's memory is its adapter's video memory.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	ZF set if the context's memory is the adapter's (not a buffer)
;
; Modifies:
;	None
;
; Called by:
;	chk_saved, scroll_buf
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_mem
	push	ax
	call	get_frame
	cmp	ax,ds:[CT_SCREEN]._SEG
	pop	ax
	ret
ENDPROC	chk_mem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; restore_screen
;
; When the context that had the entire screen gives it up (see release_now),
; the BIOS has just set a mode for it again, clearing the adapter's memory,
; so the other contexts' copy (see save_screen) is copied back, they use the
; adapter's memory again, and the buffer is freed.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	release_now
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	restore_screen
	call	slot_addr		; SI:DI = length of adapter's memory
	call	get_frame
	xchg	dx,ax			; DX = its segment
	mov	ax,[save_seg]
	test	ax,ax			; is there a copy?
	jz	rss9			; no
	call	move_ctxs		; the others use the adapter's again
	push	ds
	mov	ds,ax
	mov	es,dx
	mov	cx,di
	shr	cx,1
	sub	di,di			; (and SI is zero)
	rep	movsw			; copy theirs back
	mov	ds,dx			; (DS can't hold the one being freed)
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	[save_seg],0
	ASSUME	ES:NOTHING
	xchg	bx,ax			; BX = the copy's selector
	sub	cx,cx			; (CX = 0 for one selector)
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU
	call	free_copy		; and free its block
	pop	ds
rss9:	ret
ENDPROC	restore_screen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; free_copy
;
; Frees the block that holds the copy of an adapter's memory (see
; copy_alloc).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	copy_alloc, restore_screen
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	free_copy
	mov	cx,save_addr[0]
	mov	dx,save_addr[2]		; DX:CX = the block
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU
	ret
ENDPROC	free_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copy_addr
;
; Returns the address of the copy of an adapter's memory (see copy_alloc).
;
; Inputs:
;	None
;
; Outputs:
;	DX:CX = the address of the copy of an adapter's memory (on an 80386,
;	the first page boundary in its block; see copy_alloc)
;
; Modifies:
;	CX, DX
;
; Called by:
;	copy_alloc, set_slot
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	copy_addr
	mov	cx,save_addr[0]
	mov	dx,save_addr[2]
	call	chk_paged		; an 80386?
	jb	cad9			; no
	add	cx,0FFFh
	adc	dx,0
	and	cx,0F000h
cad9:	ret
ENDPROC	copy_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_paged
;
; Checks whether the processor is an 80386, whose driver uses pages.
;
; Inputs:
;	None
;
; Outputs:
;	Carry set (ie, below) if the processor is not an 80386, which is the
;	only one whose driver uses pages
;
; Modifies:
;	None
;
; Called by:
;	copy_addr, copy_alloc
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_paged
	push	ax
	push	ds
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	cmp	[CPU_TYPE],3
	pop	ds
	ASSUME	DS:NOTHING
	pop	ax
	ret
ENDPROC	chk_paged

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_bios
;
; The rest of ddvkd_setkeys, for a request with CL bit 1 set, or one that
; ends the updates, which means that the program whose BIOS data it was (a
; V86 machine) has ended, normally or not (eg, DOS's reset_keys after a
; CTRL-ALT-DEL): if it left the context in one of an EGA or VGA's graphics
; modes (0Dh-13h), whose registers its programs set themselves, the context
; gets its original mode again, so that it can display text (and be hidden).
;
; Inputs:
;	CL bit 1 = 1 for BIOS data to update (DX = selector), 0 for none
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	ddvkd_setkeys
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_bios
	mov	bx,ds:[CT_BIOS]
	test	cl,2			; BIOS data to update?
	jnz	sbi2			; yes
	test	bx,bx			; no, so were we updating any?
	jz	sbi9			; no
	mov	ds:[CT_BIOS],0
	sub	cx,cx			; (one selector)
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU
	cmp	ds:[CT_MODE],0Dh	; in one of those graphics modes?
	jb	sbi9			; no
	mov	al,ds:[CTO_MODE]
	mov	ah,VIDEO_SETMODE
	call	video_ctx		; (see update_mode and release_mode)
	jmp	short sbi9
sbi2:	test	bx,bx			; are we updating it already?
	jnz	sbi9			; yes
	push	si
	push	di
	mov	bx,dx
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL
	call	far ptr DDINT_CPU	; DX:CX = the address of its memory
	jc	sbi8			; (there are no selectors in real mode)
	add	cx,BIOS_DATA
	adc	dx,0
	sub	si,si
	mov	di,300h			; SI:DI = length (see kbd_scan)
	mov	ax,CPU_MAP SHL 8	; (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = selector for its BIOS data
	jc	sbi8
	mov	ds:[CT_BIOS],ax
	call	kbd_update
sbi8:	pop	di
	pop	si
sbi9:	clc
	ret
ENDPROC	set_bios

CODE	ends

	end
