;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Windows
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The driver's code for contexts attached to GFX.DLL's windows (see
; set_window), whose text and graphics GFX.DLL draws for us, which is included
; only if ENABLE_WINDOWS is set (see vkddev.inc), and for programs that draw in
; the EGA and VGA's modes with a request or a call gate (see gfx_request and
; gfx_gate), which always is.
; Like the rest of the code after con_opt (see vkdvid.asm), only more than one
; console needs it.
;
	BIOSAPI equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	vkddev.inc
	include	sm.inc

DEV	group	CODE

CODE	segment byte public 'CODE'

	EXTBYTE	<adapters,bios_lock,mode_hid>
	EXTWORD	<ct_head,kbd_focus,mode_ctx>
	EXTLONG	<video_int>
	extrn	ddvkd_int10:far
	extrn	ddvkd_req:far
	extrn	gfx_far:far
	EXTNEAR	<add_packet,alloc_sys,chk_blocked,chk_context>
	EXTNEAR	<ddvkd_getchar,get_font>
	EXTNEAR	<ddvkd_getclr,ddvkd_getmode,ddvkd_none,ddvkd_setclr>
	EXTNEAR	<ddvkd_setmode,free_buf,get_cursor,get_sesctx>
	EXTNEAR	<scroll>
	EXTNEAR	<set_geometry,set_slot,unlock_bios,update_cursor>
	EXTNEAR	<wait_focus,wake_ctxs>

	IF	ENABLE_WINDOWS
win_draw	dd	0	; -> GFXDRAW (see draw_window)
	ENDIF
	public	win_gate,gfx_ptr,gfx_seg
win_gate	dw	0	; call gate to gfx_gate (see ddvkd_init)
gfx_ptr		dw	0	; (gfx_far's offset in gfx_seg, or gfr0's)
gfx_seg		dw	0	; gfx_far's segment (or selector), if any

	IF	ENABLE_WINDOWS

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_window
;
; For ddvkd_focus: attaches the context to one of GFX.DLL's windows on the
; session manager's screen, for a session that then shares the video ports
; (see SETKEYS_WINDOW), or detaches it, or returns its window.  If it's
; attached to one already, for the same session, only the window changes.
;
; With WINDOW_TEXT, we draw the context's text there (see draw_window), and
; its programs' graphics (see gfx_request), so no session shares the ports,
; but the request has to come from the session that has the screen, since we
; use its GFX.DLL until it ends (see ddvkd_focus).  Until then, a context
; that's detached keeps WINDOW_TEXT in CT_WIN, without a window #, since its
; programs' graphics can still go to its buffer (see gfx_draw).
;
; Inputs:
;	CH = window # (0 for none) and any WINDOW_TEXT, or GETWINDOW
;	DX = session # (unless WINDOW_TEXT)
;	ES:DI -> DDPRW (WINDOW_TEXT only: DDPRW_ADDR = GFXDRAW)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if successful, set if not (eg, the session that wants to
;	share the ports doesn't have them, its mode isn't SM_MODE, or the
;	context has no text to draw)
;	DL = window #, DH = 1 if it has the keyboard, or 0 (GETWINDOW only)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ddvkd_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_window
	cmp	ch,GETWINDOW		; just a query?
	jne	swn1			; no
	mov	ax,ds
	sub	ax,[kbd_focus]
	cmp	ax,1			; carry set if it has the keyboard
	mov	dl,ds:[CT_WIN].LB
	mov	dh,0
	adc	dh,dh			; (carry is clear)
	ret
swn1:	mov	al,ch
	mov	ah,dl			; AX = new CT_WIN
	test	al,al			; detaching it?
	jz	swn2			; yes
	push	ax
	call	chk_window		; does a context have SM_MODE?
	jne	swn8			; no
	test	ch,ch			; are we drawing its text?
	js	swn5			; yes
	mov	ax,(CPU_SETLDT SHL 8) OR SETLDT_SHARE
	call	far ptr DDINT_CPU	; share the ports with session DL
	jnc	swn1a
swn8:	pop	ax
	jmp	ddvkd_none
swn5:	test	ds:[CT_STATUS],CTSTAT_INT10
	jnz	swn8			; (it has no text)
	call	get_sesctx		; AX = this session's context
	cmp	ax,[mode_ctx]		; does it have the screen?
	jne	swn8			; no
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ax,es:[di].DDPRW_ADDR._OFF
	mov	[win_draw]._OFF,ax
	mov	ax,es:[di].DDPRW_ADDR._SEG
	mov	[win_draw]._SEG,ax
	pop	ds
	ASSUME	DS:NOTHING
	mov	ds:[CT_DRAWN].LB,0	; (GFX.DLL draws all of a new window)
	cmp	ds:[CT_GBUF],0
	jne	swn1a			; (its new cells will do)
	mov	ds:[CT_SCROLL],-1	; (see draw_window)
swn1a:	pop	ax
;
; Nothing can draw from here until it has the new window and its pixels.
;
swn2:	push	ax
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL
	call	save_page
	pop	ax
	test	al,al			; detaching it?
	jnz	swn2a			; no
	mov	al,ds:[CT_WIN].LB
	and	al,WINDOW_TEXT		; yes, so keep only that
swn2a:	xchg	ax,ds:[CT_WIN]
	test	al,al			; was it attached (and sharing them)?
	jle	swn4			; no
	cmp	ah,ds:[CT_WIN].HB	; for another session?
	jne	swn3			; yes
	cmp	ds:[CT_WIN].LB,0	; or not any more?
	jne	swn4			; no
swn3:	call	unshare
swn4:	push	si
	push	di
	call	set_slot
	pop	di
	pop	si
;
; If the context is in a graphics mode (see gfx_setmode), a new window needs
; its colors and pixels, and its programs may be waiting for our GFX.DLL (see
; gfx_request), as a program that wants such a mode may be, too.
;
	call	load_page
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL
	jmp	wake_ctxs		; (and carry is clear)
ENDPROC	set_window

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; end_window
;
; Detaches a context from its window, if any (see set_window).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	close_focus, set_slot, set_window (via unshare, with AH = session #)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	end_window
	sub	ax,ax
	xchg	ax,ds:[CT_WIN]
	test	al,al			; was it attached (and sharing ports)?
	jle	ew9			; no
	DEFLBL	unshare,near
	push	cx
	mov	dl,ah
	or	dl,VIO_UNSHARE
	mov	ax,(CPU_SETLDT SHL 8) OR SETLDT_SHARE
	call	far ptr DDINT_CPU
	pop	cx
ew9:	ret
ENDPROC	end_window

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hide_windows, show_windows
;
; Before the screen with GFX.DLL's windows is hidden, hide_windows saves the
; graphics of every context that has one, since GFX.DLL draws them in the
; contexts' buffers until the screen is back (see get_win), when show_windows
; puts them (and their colors) back.
;
; Inputs:
;	BIOS and session locked (see switch_to)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	hide_vga (hide_windows), mode_switch (show_windows)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	hide_windows
	mov	bx,offset save_page
	jmp	short hwn0
	DEFLBL	show_windows,near
	mov	bx,offset load_page
hwn0:	push	ds
	mov	ax,[ct_head]
hwn1:	mov	ds,ax
	push	bx
	call	chk_shown		; does it have a window?
	jc	hwn2			; no
	call	bx
hwn2:	pop	bx
	mov	ax,ds:[CT_NEXT]
	test	ax,ax
	jnz	hwn1
	pop	ds
	ret
ENDPROC	hide_windows

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_draw, get_win
;
; Finds where GFX.DLL draws for a context now.  The get_draw entry returns
; what its cursor looks like there, too.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	AL = its window # with WINDOW_TEXT, or just WINDOW_TEXT if it has none
;	or it's hidden (so graphics go to its buffer)
;	AH = WD_CURHI (get_draw only)
;	SF clear if GFX.DLL doesn't draw for it
;
; Modifies:
;	AX (get_win: AL)
;
; Called by:
;	draw_window (get_draw), gfx_draw (get_win)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_draw
	mov	ah,ds:[CT_CURTYPE].HB
	and	ah,NOT WDGFX
	cmp	ds:[CT_GBUF],0		; is it in a graphics mode?
	je	get_win			; no
	mov	ah,WDGFX OR WDCUR_OFF	; yes, and it has no cursor
	DEFLBL	get_win,near
	mov	al,ds:[CT_WIN].LB
	cmp	[mode_hid],0		; is the screen hidden?
	je	gwn1			; no
	and	al,WINDOW_TEXT
gwn1:	test	al,al
	ret
ENDPROC	get_draw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_window
;
; Checks whether a context has the screen in the mode that GFX.DLL draws in.
;
; Inputs:
;	None
;
; Outputs:
;	ZF set if so, clear if not
;
; Modifies:
;	AX
;
; Called by:
;	set_slot, set_window, win_colors
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_window
	mov	ax,[mode_ctx]
	cmp	ax,1			; does any context have the screen?
	jb	ckw9			; no (and ZF is clear)
	push	ds
	mov	ds,ax
	mov	al,ds:[CT_MODE]
	pop	ds
	cmp	al,SM_MODE
	je	ckw9
	cmp	al,SM_EGAMODE		; or an EGA's?
ckw9:	ret
ENDPROC	chk_window

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_reqw
;
; Driver request, for more than one console: calls ddvkd_req, and then, if the
; request's context has been attached to one of GFX.DLL's windows for its text
; (see set_window), draws whatever the request changed (see draw_window).
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	As for ddvkd_req
;
; Modifies:
;	Any
;
; Called by:
;	ddvkd_init (sets DDH_REQUEST)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_reqw,far
	push	es:[bx].DDP_CONTEXT	; (an IOCTL replaces it)
	push	cs
	call	near ptr ddvkd_req
	pop	ax
	call	chk_context		; is the context ours (and still open)?
	jz	drq9			; no
	mov	ds,ax
	cmp	ds:[CT_WIN].LB,0	; do we draw its text?
	jge	drq9			; no
	call	draw_window
drq9:	ret
ENDPROC	ddvkd_reqw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw_window
;
; Has GFX.DLL draw the context's cells that changed (see mark_dirty) in its
; window, and its cursor, if it moved (see WDRAW and GFXDRAW).  Without a
; window that's shown, only a context in a graphics mode is drawn, in its
; buffer (see gfx_setmode).  Neither the session nor the console with focus
; can change meanwhile, and the BIOS stays locked for our INT 10h call (see
; ddvkd_vid).
;
; When set_window attaches the context, its session may be in the middle of
; scrolling it, so CT_SCROLL is -1 then, and we draw everything both now and
; the next time.
;
; Most requests change nothing that GFX.DLL draws (eg, a program that polls
; the keyboard), so CT_DRAWN records what it last drew, and we return before
; locking anything if that's the same, and no cells changed or scrolled.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	Any but DS
;
; Called by:
;	ddvkd_reqw
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	draw_window
	cmp	ds:[CT_DIRTY].LB,-1	; did any cells change?
	jne	drw0a			; yes
	cmp	ds:[CT_SCROLL],0	; did they scroll (or are all new)?
	jne	drw0a			; yes
	call	get_draw
	cmp	ax,ds:[CT_DRAWN]	; the same window and cursor type?
	jne	drw0a			; no
	call	get_cursor
	cmp	ax,ds:[CT_DRAWN+2]	; has the cursor moved?
	jne	drw0a			; yes
	mov	ax,ds:[CT_CONDIM]
	cmp	ax,ds:[CT_DRAWN+4]	; new dimensions?
	jne	drw0a			; yes
	ret				; no, so there's nothing to draw
drw0a:	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	inc	[bios_lock]
	pop	ds
	ASSUME	DS:NOTHING
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL
	call	get_draw		; is GFX.DLL still there?
	jns	drw9			; no
	cmp	al,WINDOW_TEXT		; does it have a window?
	jne	drw0			; yes
	cmp	ds:[CT_GBUF],0		; no, but is it in a graphics mode?
	je	drw9			; no
drw0:	mov	bx,-1
	sub	dx,dx
	xchg	bx,ds:[CT_DIRTY]	; BX = top left of the changed cells
	xchg	dx,ds:[CT_DIRTY2]	; DX = bottom right (and none now)
	mov	cx,0
	xchg	cl,ds:[CT_SCROLL]	; CL = # of lines scrolled
	cmp	cl,-1			; everything?
	jne	drw1			; no
	mov	ds:[CT_SCROLL],-2	; yes, and the next time
drw1:	push	cx			; WD_SCROLL
	push	ds:[CT_SCREEN]._SEG	; WD_CELLS
	push	ds:[CT_SCREEN]._OFF
	push	ds:[CT_COLS]		; WD_COLS
	push	ds:[CT_CONDIM]		; WD_DIM
	xchg	si,ax
	call	get_cursor
	push	ax			; WD_CUR
	xchg	ax,si
	push	dx			; WD_BR
	push	bx			; WD_TL
	push	ax			; WD_WIN and WD_CURHI
	mov	bp,sp
	mov	dx,ds:[CT_GBUF]
	mov	ah,0			; (not VIDEO_WINDOW)
	call	[win_draw]
	pop	ds:[CT_DRAWN]		; record WD_WIN and WD_CURHI,
	pop	ax
	pop	ax
	pop	ds:[CT_DRAWN+2]		; WD_CUR,
	pop	ds:[CT_DRAWN+4]		; and WD_DIM
	ASSERT	<WD_DIM>,EQ,<8>
	add	sp,size WDRAW - 10
drw9:	call	unlock_bios
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL
	ret
ENDPROC	draw_window

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_gmode
;
; Checks whether the context can use a mode in a window (see gfx_setmode): it
; must be one of the CGA's 320x200 modes, and the context must have at least
; 40 columns and 25 rows, and have been attached to a window for its text (see
; set_window).  chk_shown checks whether it has one now, on the screen.
;
; Inputs:
;	CL = video mode requested, CH = rows requested (chk_gmode only)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if so, set if not
;
; Modifies:
;	AL (chk_gmode only)
;
; Called by:
;	chk_offpage, gfx_page (chk_shown), gfx_setmode, hide_windows
;	(chk_shown), win_colors (chk_shown)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_gmode
	mov	al,cl
	sub	al,4
	cmp	al,2			; mode 4 or 5?
	cmc
	jc	cgm9			; no
	test	ch,ch			; with the usual 25 rows?
	jz	cgm1			; yes
	cmp	ch,25
	stc
	jne	cgm9			; no
cgm1:	cmp	ds:[CTO_DIM].LB,40
	jb	cgm9
	cmp	ds:[CTO_DIM].HB,25
	jb	cgm9
	cmp	ds:[CT_WIN].LB,WINDOW_TEXT
	ret				; (carry set if not)
	DEFLBL	chk_shown,near
	cmp	ds:[CT_WIN].LB,WINDOW_TEXT + 1
	jb	cgm9
	cmp	[mode_hid],1		; (carry set if it's shown)
	cmc
cgm9:	ret
ENDPROC	chk_gmode

	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_setmode (IOCTL_SETMODE)
;
; A context that's attached to a window for its text can use the CGA's 320x200
; graphics modes there (see chk_gmode).  The mode is virtual (see chk_vmode),
; since the screen's mode is the session manager's: the context's text is
; still in its text page, and GFX.DLL draws whatever its programs ask it to
; (see gfx_request).  The pixels are only on the screen, until the context
; loses the window, or it's hidden, when they go to a buffer (CT_GBUF, which
; also says that the context is in such a mode), where GFX.DLL draws until
; they're on the screen again.  Any other mode ends it (see gfx_end).
;
; Unlike a real mode, text is in color 3 on color 0, which are 7 and 4 here
; (see WGFX_COLOR); CT_COLOR.HB has the background and palette, as it does
; in a real one (see ddvkd_setclr), plus bit 7 if the palette is intense, as
; it is until something sets either one.
;
; The only console is never in a window, so ddvkd_init has IOCTBL use
; ddvkd_setmode instead, and the usual handlers instead of the other gfx_*
; functions here.
;
; Inputs:
;	As for ddvkd_setmode
;
; Outputs:
;	As for ddvkd_setmode
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_setmode
	IF	ENABLE_WINDOWS
	call	chk_gmode		; a mode for its window?
	jnc	gsm1			; yes
	cmp	ds:[CT_GBUF],0		; no, but is it in one?
	jne	gsm0			; yes
	ENDIF
;
; The BIOS doesn't check whether its adapter has a mode, so we do, for the
; modes that only an EGA or VGA has (see SM.EXE, which tries a VGA's first).
;
gsm0a:	cmp	cl,0Dh
	jb	gsm0b
	cmp	cl,13h			; one of an EGA or VGA's modes?
	ja	gsm0b			; no
	call	chk_ega			; does its adapter have it?
	jc	gsm8			; no
gsm0b:	jmp	ddvkd_setmode
gsm8:	jmp	ddvkd_none
	IF	ENABLE_WINDOWS
gsm0:	push	cx
	call	gfx_end
	pop	cx
	jmp	gsm0a

gsm1:	cmp	ds:[CT_GBUF],0		; is it in one now?
	jne	gsm2			; yes
	push	di
	mov	di,GBUF_LEN
	call	alloc_sys
	pop	di
	jc	gsm8
	mov	ds:[CT_GBUF],ax
gsm2:	inc	cx
	mov	ds:[CT_VMODE],cl
	mov	es,ds:[CT_GBUF]
	sub	di,di
	mov	ax,di
	mov	cx,GBUF_LEN / 2
	cld
	rep	stosw
	mov	ds:[CT_COLOR],9047h
	and	ds:[CT_STATUS],NOT CTSTAT_BORDER
	mov	bh,cl			; (no border)
	mov	cx,(25 SHL 8) OR 40
	mov	dx,ds:[CTO_POS]
	call	set_geometry
	mov	cl,0
	call	scroll			; clear all of it (see WDGFX_NEW)
	call	win_colors
	mov	dx,ds:[CT_CURMIN]
	jmp	update_cursor		; home the cursor (and clear carry)
	ENDIF
ENDPROC	gfx_setmode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_ega
;
; Checks whether the context's adapter has one of the graphics modes that only
; an EGA or VGA has.  An EGA has none above 10h, which also needs an Enhanced
; Color Display (which is what switch settings of 2, 3, 8, and 9 mean) and
; more than 64K.
;
; Inputs:
;	CL = mode (0Dh-13h)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if so, set if not
;
; Modifies:
;	AX
;
; Called by:
;	gfx_getmode, gfx_setmode
;
DEFPROC	chk_ega
	test	[adapters],ADAPTER_EGA
	jz	cke8
	cmp	ds:[CT_PORT].LB,0B4h	; is its display monochrome?
	je	cke8			; yes
	cmp	cl,SM_EGAMODE		; one of the high resolution modes?
	cmc
	jnc	cke9			; no
	push	bx
	mov	ax,VIDEO_GETDCC
	pushf
	call	[video_int]
	cmp	al,1Ah			; is it a VGA?
	je	cke7			; yes (and carry is clear)
	cmp	cl,SM_EGAMODE		; no, so is it a VGA's mode?
	stc
	jne	cke7			; yes
	push	cx
	mov	ah,VIDEO_ALTSEL
	mov	bl,VALT_EGAINFO
	pushf
	call	[video_int]		; BL = memory, CL = switches
	and	cl,0Eh
	cmp	cl,8
	je	cke1
	cmp	cl,2
	stc
	jne	cke2			; no Enhanced Color Display
cke1:	cmp	bl,1			; (carry set if it has only 64K)
cke2:	pop	cx
cke7:	pop	bx
	ret
cke8:	stc
cke9:	ret
ENDPROC	chk_ega

	IF	ENABLE_WINDOWS

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_end
;
; Ends the context's graphics mode, if it's in one (see gfx_setmode).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	close_focus, gfx_setmode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_end
	push	cx
	sub	cx,cx
	xchg	cx,ds:[CT_GBUF]
	jcxz	gfe9			; it isn't
	push	es
	push	ds
	pop	es			; (ES can't hold the block)
	call	free_buf
	pop	es
	mov	ds:[CT_COLOR],0707h
	call	win_colors
gfe9:	pop	cx
	ret
ENDPROC	gfx_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; win_colors, set_colors
;
; Sets the screen's colors for the context's window, if it's shown in one:
; 8-11 for an odd window, or 12-15 for an even one (see WGFX_COLOR).  If the
; context is in a graphics mode there (see gfx_setmode), they're that mode's
; four colors; otherwise, they're the usual ones, as they are again (for
; set_colors, with AX = 0) before the context leaves the window.
;
; Color 0 is the background, and the others are 2, 4, and 6 (green, red, and
; brown) or 3, 5, and 7 (cyan, magenta, and white), plus 8 if intense.  The
; palette registers' values for those are the BIOS's: 38h-3Fh for the intense
; ones, and 14h for brown.
;
; Inputs:
;	AX = 0 for the usual colors (set_colors only)
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	gfx_end, gfx_setclr, gfx_setmode, load_page, save_page (set_colors)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	win_colors
	mov	ax,ds:[CT_GBUF]
	DEFLBL	set_colors,near
	call	chk_shown		; attached to a window that's shown?
	jc	gfc10			; no
	push	bx
	push	cx
	push	dx
	xchg	dx,ax			; DX = 0 for the usual colors
	call	chk_window		; does it have GFX.DLL's mode?
	jne	gfc9			; no
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL
	mov	bl,ds:[CT_WIN].LB
	and	bl,1			; an odd window?
	add	bl,bl
	add	bl,bl
	xor	bl,WGFX_COLOR XOR WGFX_EVEN ; BL = the window's first color
	ASSERT	<WGFX_ODD - WGFX_EVEN>,EQ,<4>
	mov	ch,0			; CH = the mode's color
gfc1:	mov	al,bl
	test	dx,dx			; the usual colors?
	jz	gfc4			; yes
	mov	cl,ds:[CT_COLOR].HB
	mov	al,ch
	test	al,al			; the background?
	jnz	gfc2			; no
	mov	al,cl
	and	al,0Fh
	jmp	short gfc4
gfc2:	add	al,al
	test	cl,10h			; palette 1?
	jz	gfc3			; no
	inc	ax
gfc3:	test	cl,cl			; intense?
	jns	gfc4			; no
	or	al,08h
gfc4:	cmp	al,6			; brown?
	jne	gfc5			; no
	mov	al,14h
gfc5:	cmp	al,8			; intense?
	jb	gfc6			; no
	cmp	al,14h
	je	gfc6
	add	al,38h - 8
gfc6:	mov	bh,al			; BH = the register's new value
	mov	ax,VIDEO_SETREG
	pushf
	call	[video_int]
	inc	bx
	inc	ch
	cmp	ch,4
	jb	gfc1
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL
gfc9:	pop	dx
	pop	cx
	pop	bx
gfc10:	ret
ENDPROC	win_colors

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_getclr (IOCTL_GETCOLOR)
;
; Like ddvkd_getclr, for a graphics mode in a window, too.
;
; Inputs:
;	As for ddvkd_getclr
;
; Outputs:
;	As for ddvkd_getclr
;
; Modifies:
;	AH, DX
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_getclr
	call	ddvkd_getclr
	cmp	ds:[CT_GBUF],0		; (which clears carry)
	je	ggc9
	mov	dl,dh
	and	dl,7Fh			; DL = background and palette
ggc9:	ret
ENDPROC	gfx_getclr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_setclr (IOCTL_SETCOLOR)
;
; Like ddvkd_setclr, for a graphics mode in a window, too.
;
; Inputs:
;	As for ddvkd_setclr
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_setclr
	cmp	ds:[CT_GBUF],0
	jne	gsc1
	jmp	ddvkd_setclr
gsc1:	mov	al,ds:[CT_COLOR].HB
	xor	cl,al
	and	cl,dl
	xor	cl,al			; CL = its value with DL's bits set
	and	cl,7Fh			; (and it's not intense)
	mov	ds:[CT_COLOR].HB,cl
	call	win_colors
	clc
	ret
ENDPROC	gfx_setclr

	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_getmode (IOCTL_GETMODE)
;
; Like ddvkd_getmode, except that in a graphics mode in a window, there's no
; video memory (DX = 0), so programs have to use gfx_request.
;
; For CL = 4, it returns the segment (or selector) of the context's far entry
; for drawing, which programs call at offset 0 with DS:SI -> WGFX: gfx_far
; (see vkdgfx.asm), which draws in the video memory that the caller has in
; ES, or in a graphics mode in a window, a call gate to gfx_gate, which does
; what gfx_request does.  There's no gate (DX = 0) in real mode, or if the
; context isn't the session's own, which is the only one that gfx_gate can
; find.  A program needs the gate for an EGA or VGA's modes, too, but only in
; protected mode, where it can't use the ports that gfx_far uses (or at least
; not on an 80286).  The only console has no entry, and doesn't know that (see
; ddvkd_init), but nor is there room for a program that would ask.
;
; For CL = 5, it checks whether the context's adapter has one of the EGA or
; VGA's graphics modes (so there's no need to set one to find out), and for
; CL = 6, it returns the name of the context's font (see get_font).
;
; For CL = 7 and 8, it reads and writes a port (see gfx_port).
;
; Inputs:
;	As for ddvkd_getmode, or CL = 4, or CL = 5 and DX = mode (0Dh-13h),
;	or CL = 6 and DX = position in the font's name, or CL = 7 and DX =
;	port, or CL = 8, DX = port, and CH = value
;
; Outputs:
;	As for ddvkd_getmode, or DX = the entry's selector (0 if none), or DX
;	= -1 if the adapter doesn't have that mode (unchanged if it does), or
;	DX = a character of the font's name (0 if none), or DX = the byte read
;
; Modifies:
;	AX, BX, CX, DX, DS
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_getmode
	cmp	cl,4			; the drawing entry?
	je	ggm2			; yes
	ja	ggm5			; no, a mode to check
	IF	ENABLE_WINDOWS
	cmp	cl,1			; video memory?
	jne	ggm1			; no
	cmp	ds:[CT_GBUF],0		; (which clears carry)
	mov	dx,0
	jne	ggm9
	ENDIF
ggm1:	clc
	jmp	ddvkd_getmode
ggm2:	call	get_sesctx		; AX = this session's context
	mov	cx,ds
	mov	dx,[gfx_seg]
	IF	ENABLE_WINDOWS
	cmp	ds:[CT_GBUF],0		; in a graphics mode in a window?
	jne	ggm3			; yes
	ENDIF
	cmp	ds:[CT_MODE],0Dh	; in one of the EGA or VGA's modes?
	jb	ggm8			; no
	cmp	[win_gate],0		; yes, but is there a gate?
	je	ggm9			; no (and carry is clear)
ggm3:	sub	dx,dx
	cmp	ax,cx			; is it this context?
	jne	ggm8			; no
	mov	dx,[win_gate]
ggm8:	clc
ggm9:	ret
ggm5:	cmp	cl,6			; the font's name?
	jb	ggm6			; no
	ja	gfx_port		; no, a port to read or write
	jmp	get_font
ggm6:	mov	cl,dl
	call	chk_ega
	jnc	ggm9
	mov	dx,-1
	jmp	ggm8
ENDPROC	gfx_getmode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_port (IOCTL_GETMODE, with CL = 7 or 8)
;
; Reads or writes one of the ports of the context's adapter, for a program in
; protected mode, which can't (see COMMAND's INP and OUT).  The adapter shows
; one context at a time, so the program waits until the context has the screen,
; as it would to change the mode (see ddvkd_ioctl).
;
; A CRTC register takes two requests, one to select it and another to read or
; write it, and we may move the cursor in between (or display another context),
; which selects other registers, so we keep the context's last selection and
; repeat it before the second request.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = 7 to read port DX, or 8 to write CH to it
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if successful (DX = the byte read), or set if it's not one
;	of the adapter's ports, or the wait was interrupted
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	gfx_getmode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_port
	mov	bx,ds:[CT_PORT]		; BX = the CRTC's index port
	mov	ax,dx
	sub	ax,3B0h
	cmp	bl,0B4h			; an MDA?
	je	gpt1			; yes
	sub	ax,3C0h - 3B0h
	cmp	ax,20h			; no, so is it 3C0h-3DFh?
	jmp	short gpt2
gpt1:	cmp	ax,0Ch			; is it 3B0h-3BBh (3BCh is LPT1)?
gpt2:	jb	gpt3			; yes
	jmp	ddvkd_none
gpt3:	cli
	mov	ax,ds
	call	chk_blocked		; does another context have the screen?
	jc	gpt4			; yes
	call	wait_focus
	je	gpt6			; no wait was needed
	jnc	gpt3			; the wait ended, so check again
	jmp	short gpt5
gpt4:	call	add_packet		; wait (as ddvkd_write does)
	jnc	gpt3			; check again
gpt5:	sti				; the wait was interrupted
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_WRFAULT
	stc
	ret
gpt6:	mov	al,ds:[CT_CRTC].LB
	dec	dx
	cmp	dx,bx			; the CRTC's data port?
	jne	gpt7			; no
	out	dx,al			; yes, so select its register again
gpt7:	inc	dx
	mov	al,ch
	cmp	cl,7			; read?
	je	gpt8			; yes
	out	dx,al
	cmp	dx,bx			; the CRTC's index port?
	jne	gpt9			; no
	mov	ds:[CT_CRTC].LB,al	; yes, so remember the selection
	jmp	short gpt9
gpt8:	in	al,dx
gpt9:	sti
	mov	ah,0
	xchg	dx,ax			; DX = the byte read, if any
	clc
	ret
ENDPROC	gfx_port

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_request (IOCTL_GETCHAR)
;
; With CH = DRAW_GFX, has GFX.DLL draw (or get) some of the context's pixels
; (see WGFX and gfx_draw), for a program in a graphics mode for a window;
; otherwise, it's ddvkd_getchar's.  If the session manager has ended, and
; GFX.DLL with it, the program waits until another one attaches the context to
; a window (see set_window).  In one of the EGA or VGA's modes, gfx_far draws,
; and the program waits while the context doesn't have the screen.
;
; Only DOS has verified the caller's WG_DATA, so WGFX is copied before we use
; it, and GFX.DLL relies on just WG_LEN for the data's size.
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_ADDR -> WGFX)
;	CH = DRAW_GFX (CX is ddvkd_getchar's input otherwise)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear, or set if the context isn't in such a mode, or its wait
;	was interrupted
;
; Modifies:
;	Any but DS, ES, and DI
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_request
	cmp	ch,DRAW_GFX
	je	grq1
	jmp	ddvkd_getchar
grq1:	push	bp
	sub	sp,size WGFX
	mov	bp,sp
	push	ds
	push	es
	push	di
	lds	si,es:[di].DDPRW_ADDR
	push	ss
	pop	es
	mov	di,bp
	mov	cx,size WGFX / 2
	cld
	rep	movsw
	pop	di
	pop	es
	pop	ds
grq3:	call	gfx_chk			; can it (still) draw that?
	jc	grq7			; no
	cli
	call	gfx_ready		; can we draw now?
	jnc	grq4			; yes
	call	add_packet		; no, so wait (as ddvkd_write does)
	jnc	grq3			; check again
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_WRFAULT
	jmp	short grq8
grq4:	sti
	push	es
	push	di
	call	gfx_draw
	pop	di
	pop	es
	jc	grq3			; (it isn't now)
	jmp	short grq9
grq7:	call	ddvkd_none
grq8:	stc
grq9:	lea	sp,[bp+size WGFX]	; (carry is unchanged)
	pop	bp
	ret
ENDPROC	gfx_request

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_chk
;
; For gfx_gate and gfx_request: limits a program's WGFX to the mode's colors
; and pixels, and checks that it's something a program can ask for.  In the
; EGA and VGA's modes, gfx_far can draw anything (see gfx_draw).
;
; Inputs:
;	SS:BP -> WGFX
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if so, set if it's not a WGF_* function, or the context
;	isn't in a graphics mode for a window, or one of the EGA or VGA's
;
; Modifies:
;	AX
;
; Called by:
;	gfx_gate, gfx_request
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_chk
	cmp	ds:[CT_MODE],0Dh	; an EGA or VGA's mode?
	jb	gck0			; no (and carry is set)
	mov	al,WGF_SCAN
	cmp	al,[bp].WG_FUNC		; (carry set if it's no function)
	IF	ENABLE_WINDOWS
	ret
gck0:	and	[bp].WG_COLOR,3
	or	[bp].WG_COLOR,WGFX_COLOR
	mov	ax,319
	cmp	[bp].WG_VX2,ax
	jle	gck1
	mov	[bp].WG_VX2,ax
gck1:	mov	ax,199
	cmp	[bp].WG_VY2,ax
	jle	gck2
	mov	[bp].WG_VY2,ax
gck2:	mov	al,WGF_LAST
	cmp	al,[bp].WG_FUNC		; is it a WGF_* function?
	jb	gck9			; no
	cmp	ds:[CT_GBUF],1		; in such a mode (carry set if not)?
gck9:
	ELSE
gck0:
	ENDIF
	ret
ENDPROC	gfx_chk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_ready
;
; Checks whether something can draw for the context now: GFX.DLL, in its
; window (or buffer), or gfx_far, while it has the screen.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if so, set if its programs have to wait
;
; Modifies:
;	AX
;
; Called by:
;	gfx_draw, gfx_request
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_ready
	IF	ENABLE_WINDOWS
	cmp	ds:[CT_WIN].LB,0	; is GFX.DLL there?
	jl	grd9			; yes (and carry is clear)
	ENDIF
	cmp	ds:[CT_MODE],0Dh	; an EGA or VGA's mode?
	jb	grd9			; no (and carry is set)
	mov	ax,ds
	jmp	chk_blocked		; is it hidden?
grd9:	ret
ENDPROC	gfx_ready

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_draw
;
; Has GFX.DLL draw (or get) some of the context's pixels, with the same locks
; as draw_window: in its window, or in its buffer (see get_win); or in one of
; the EGA or VGA's modes, has gfx_far draw them on the screen.  gfx_gate
; has locked the session already, since it has to before it locks the BIOS:
; a program that's ended while only the BIOS is locked would leave it locked.
;
; Inputs:
;	SS:BP -> WGFX (WG_WIN is set here for a window)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if successful, set if the program has to wait
;
; Modifies:
;	Any but BP, DS, and WGFX
;
; Called by:
;	gfx_gate (gfx_locked), gfx_page, gfx_request
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_draw
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL
	DEFLBL	gfx_locked,near
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	inc	[bios_lock]
	pop	ds
	ASSUME	DS:NOTHING
	call	gfx_ready		; can we draw now?
	jc	gdr9			; no
	IF	ENABLE_WINDOWS
	cmp	ds:[CT_MODE],0Dh	; an EGA or VGA's mode?
	jb	gdr1			; no
	ENDIF
	push	ds
	push	ss
	pop	ds
	mov	si,bp			; DS:SI -> WGFX
	mov	ax,VGA_SEG
	mov	es,ax
	call	dword ptr [gfx_ptr]	; (gfx_far, which clears carry)
	pop	ds
	IF	ENABLE_WINDOWS
	jmp	short gdr9
gdr1:	call	get_win
	mov	[bp].WG_WIN,al
	mov	dx,ds:[CT_GBUF]
	mov	ah,WINDOW_GFX
	call	[win_draw]
	clc
	ENDIF
gdr9:	pushf
	call	unlock_bios
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL
	popf
	ret
ENDPROC	gfx_draw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; gfx_gate
;
; What gfx_request does, without a request: a ring 3 program in a graphics
; mode for a window (or one of the EGA or VGA's) calls this through the call
; gate that gfx_getmode returns
; (see ddvkd_init), so we're at ring 0, on its session's ring 0 stack, with
; the gate's frame (IP, CS, SP, and SS).  Nothing in DOS knows that we're
; here, so the session can be switched, or its program ended, whenever it's
; not locked; ending a program starts over at the top of that stack, where an
; interrupt's frame has to be (see r3_term), so we make it one first, with
; the caller's flags, and return with IRET.
;
; We do what DOS does for a request, too (see r3_ioctl): the caller loaded
; its DS, so only the WGFX has to be inside it, but the data's selector is
; just a number, which gets the caller's RPL, and has to be writable there.
;
; A caller that the gate can't help makes the request instead: one at ring 0
; (the gate didn't switch stacks), or with an address that isn't valid, or
; when nothing can draw yet (see gfx_ready), so gfx_request waits.
;
; Inputs:
;	DS:SI -> WGFX
;
; Outputs:
;	Carry clear if successful, set if the caller has to make the request
;
; Modifies:
;	None
;
; Called by:
;	Programs (through the gate)
;
	.286p
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	gfx_gate,far
	pushf				; (the caller's, so interrupts are on)
	cli
	push	bp
	mov	bp,sp
	test	byte ptr [bp+6],3	; did the gate switch stacks?
	jnz	ggt1			; yes
	pop	bp
	popf
	stc
	ret
ggt1:	push	ax
	mov	ax,[bp+2]
	xchg	ax,[bp+6]		; FLAGS go after CS,
	xchg	ax,[bp+4]		; which goes after IP,
	mov	[bp+2],ax		; which goes first
	pop	ax
	sti				; SS:BP -> BP, IP, CS, FLAGS, SP, SS
	pusha
	push	ds
	push	es
	sub	sp,size WGFX
	mov	bp,sp			; SS:BP -> our WGFX
	mov	dx,ds
	lsl	ax,dx			; AX = limit of the caller's segment
	jnz	ggt7
	sub	ax,si
	jb	ggt7
	cmp	ax,size WGFX - 1	; is all of its WGFX inside?
	jb	ggt7			; no
	push	ss
	pop	es
	mov	di,bp
	mov	cx,size WGFX / 2
	cld
	rep	movsw
	or	[bp].WG_DATA._SEG,3	; (its RPL is the caller's)
	mov	cx,[bp].WG_LEN
	jcxz	ggt2			; (there's no more)
	mov	dx,[bp].WG_DATA._SEG
	verw	dx			; can the caller read and write that?
	jnz	ggt7			; no
	lsl	ax,dx
	sub	ax,[bp].WG_DATA._OFF
	jb	ggt7
	dec	cx
	cmp	ax,cx			; is all of the data inside?
	jb	ggt7			; no
ggt2:	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL	; AX = the session's context
	call	chk_context		; is it one of ours?
	jz	ggt6			; no
	mov	ds,ax
	call	gfx_chk			; can it draw that?
	jc	ggt6			; no
	call	gfx_locked		; (carry set if it has to wait)
	jmp	short ggt8
ggt6:	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL
ggt7:	stc
;
; The caller gets our carry in the FLAGS of its frame, which follow our WGFX,
; ES, DS, the registers that PUSHA saved, BP, IP, and CS.
;
ggt8:	lahf
	mov	byte ptr [bp+size WGFX+2+2+16+6],ah
	lea	sp,[bp+size WGFX]
	pop	es
	pop	ds
	popa
	pop	bp
	iret
ENDPROC	gfx_gate
	.8086

	IF	ENABLE_WINDOWS

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_page, save_page
;
; If the context is in a graphics mode in its window (see gfx_setmode), copies
; all of its pixels to or from its buffer, or fills them, or the entire window.
; The save_page entry copies them to its buffer, and then the window's colors
; are the usual ones again; load_page does the rest, for a new window, after it
; sets the window's colors.
;
; Inputs:
;	AL = WGF_* function, AH = color (WGF_FILL only: 0 for all of the
;	window), for gfx_page (only load_page uses it)
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	hide_windows (save_page and load_page), set_window (ditto)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	load_page
	call	win_colors
	mov	ax,WGF_FILL		; (black)
	call	gfx_page
	mov	ax,(WGFX_COLOR SHL 8) OR WGF_FILL
	call	gfx_page		; (planes 2 and 3)
	mov	al,WGF_LOAD		; (planes 0 and 1)
	jmp	short gfx_page
	DEFLBL	save_page,near
	mov	al,WGF_SAVE
	call	gfx_page
	sub	ax,ax
	jmp	set_colors
	DEFLBL	gfx_page,near
	call	chk_shown
	jc	gpg9
	cmp	ds:[CT_GBUF],0
	je	gpg9
	push	es
	push	bp
	sub	si,si			; SI = 0
	mov	cx,319			; CX, DX = the mode's last x and y
	mov	dx,199
	cmp	ax,WGF_FILL		; or more than the window's
	jne	gpg1
	mov	cx,7FFFh
	mov	dx,cx
gpg1:	mov	di,GBUF_LEN
	push	di			; WG_LEN
	push	si			; WG_DATA (none)
	push	si
	mov	bh,2
	mov	bl,ah
	push	bx			; WG_COLOR and WG_SKIP
	push	dx			; WG_VY2, WG_VX2, WG_VY1, and WG_VX1
	push	cx
	push	si
	push	si
	push	dx			; WG_Y2, WG_X2, WG_Y1, and WG_X1
	push	cx
	push	si
	push	si
	mov	ah,al
	push	ax			; WG_WIN and WG_FUNC
	mov	bp,sp
	call	gfx_draw
	add	sp,size WGFX
	pop	bp
	pop	es
gpg9:	ret
ENDPROC	load_page

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_vid
;
; INT 10h, for more than one console: GFXDRAW, which draw_window called, uses
; VIDEO_WINDOW to have us call it again, now that MOUSE has hidden any pointer
; that's in the way.  The video ports are ours until the session that had them
; uses them again (see VIO_NONE).  Everything else is for ddvkd_int10.
;
; Inputs:
;	AH = function
;	SS:BP -> WDRAW (VIDEO_WINDOW only)
;
; Outputs:
;	As for ddvkd_int10
;
; Modifies:
;	None, or for VIDEO_WINDOW, AX, BX, CX, DX, SI, DI
;
; Called by:
;	ddvkd_init (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_vid,far
	cmp	ah,VIDEO_WINDOW
	jne	dvd1
	cmp	[bios_lock],0		; is it GFXDRAW's?
	je	dvd1			; no
	mov	ax,(CPU_SETLDT SHL 8) OR SETLDT_SHARE
	mov	dl,VIO_NONE
	call	far ptr DDINT_CPU
	mov	ah,VIDEO_WINDOW
	call	[win_draw]
	iret
dvd1:	jmp	near ptr ddvkd_int10
ENDPROC	ddvkd_vid

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mark_scroll
;
; Adds the cells that a scroll changed to the rectangle of the context's cells
; that changed (see mark_dirty), and the mark_cell entry adds one cell.  When
; all of the context scrolls up, only the new lines at the bottom are added:
; the rectangle moves up with its cells, and CT_SCROLL counts the lines, so
; that the pixels can be moved, too (see draw_window).  The only console (see
; con_opt) has no such rectangle, so ddvkd_init skips their calls (see
; scroll_mark and write_mark) instead.
;
; Inputs:
;	CL = # of lines (as for scroll; mark_scroll only)
;	DH,DL = row,col of the cell (mark_cell only)
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	scroll, write_curpos (mark_cell)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	mark_scroll
	pushf
	push	ax
	push	cx
	push	dx
	mov	al,cl			; AL = # of lines
	sub	cx,cx
	mov	dx,ds:[CT_CONDIM]	; CX, DX = the entire context
	test	al,al			; scrolling up?
	jle	mks8			; no (clearing it, or scrolling down)
	cmp	al,dh			; does any line remain?
	ja	mks8			; no
	cmp	cx,ds:[CT_SCRMIN]	; does all of it scroll?
	jne	mks8			; no
	cmp	dx,ds:[CT_SCRMAX]
	jne	mks8
	cli				; (see mark_dirty)
	add	ds:[CT_SCROLL],al
	jnc	mks1
	mov	ds:[CT_SCROLL],-1	; (more than any context has)
mks1:	sub	ds:[CT_DIRTY].HB,al
	jnc	mks2
	mov	ds:[CT_DIRTY].HB,ch
mks2:	sub	ds:[CT_DIRTY2].HB,al	; did all of it scroll off?
	jnc	mks3			; no
	mov	ds:[CT_DIRTY],-1	; yes, so it's empty
	mov	ds:[CT_DIRTY2],cx
mks3:	mov	ch,dh
	sub	ch,al
	inc	ch			; CX = top left of the new lines
	jmp	short mks8
	DEFLBL	mark_cell,near
	pushf
	push	ax
	push	cx
	push	dx
	mov	cx,dx			; (one cell)
mks8:	call	mark_dirty
	pop	dx
	pop	cx
	pop	ax
	popf
	ret
ENDPROC	mark_scroll

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mark_dirty
;
; Adds a rectangle of the context's cells to the rectangle that changed (see
; draw_window), with interrupts off, since draw_window can empty it at any
; time from another session.
;
; Inputs:
;	CH,CL = row,col of top left
;	DH,DL = row,col of bottom right
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	mark_scroll
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	mark_dirty
	pushf
	cli
	cmp	cl,ds:[CT_DIRTY].LB	; left of the rectangle?
	jae	mkd1			; no
	mov	ds:[CT_DIRTY].LB,cl
mkd1:	cmp	ch,ds:[CT_DIRTY].HB	; above it?
	jae	mkd2			; no
	mov	ds:[CT_DIRTY].HB,ch
mkd2:	cmp	dl,ds:[CT_DIRTY2].LB	; right of it?
	jbe	mkd3			; no
	mov	ds:[CT_DIRTY2].LB,dl
mkd3:	cmp	dh,ds:[CT_DIRTY2].HB	; below it?
	jbe	mkd4			; no
	mov	ds:[CT_DIRTY2].HB,dh
mkd4:	popf
	ret
ENDPROC	mark_dirty

	ENDIF

CODE	ends

	end
