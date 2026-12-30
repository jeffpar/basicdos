;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Opening and Closing
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; More of the driver's code after con_opt (see vkdvid.asm), which is separate
; only because vkdfocus.asm has no symbol space for it: what ddvkd_open and
; ddvkd_close do with pages, focus, and sound, what IOCTL_SETKEYS and
; IOCTL_TRAPKEYS do, and how a page that isn't displayed scrolls, when there
; can be more than one console.
;
	BIOSAPI equ 1
	CLKTIMER equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	vkddev.inc
	include	sm.inc

DEV	group	CODE

CODE	segment byte public 'CODE'

	EXTBYTE	<bios_lock,max_cols,max_rows,mode_hid,shown_page>
	EXTWORD	<con_place,ct_focus,ct_head,home_ctx,kbd_focus,mode_ctx>
	EXTWORD	<req_ctx>
	EXTNEAR	<ddvkd_none,ddvkd_setkeys,switch_req>
	EXTNEAR	<draw_cursor,get_place,get_sesctx,lock_ses,unlock_ses>
	IF	ENABLE_WINDOWS
	EXTNEAR	<set_window,end_window,gfx_end>
	ENDIF
	EXTNEAR	<hide_cursor,set_kbd,show_ctx,switch_to,update_biosdata>
	EXTNEAR	<chk_mem,chk_snow,get_curpos,get_start,unlock_bios>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_page
;
; Finds a context on a page of an adapter.
;
; Inputs:
;	AL = CTSTAT_ADAPTER bit, AH = page
;
; Outputs:
;	Carry clear if a context in our chain is on that page (ES = context);
;	carry set if none
;
; Modifies:
;	ES
;
; Called by:
;	free_vbuf, get_vbuf, next_page, show_other
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	find_page
	push	bx
	mov	bx,[ct_head]
fp1:	test	bx,bx			; any more contexts?
	stc
	jz	fp9			; no
	mov	es,bx
	mov	bl,es:[CT_STATUS]
	and	bl,CTSTAT_ADAPTER
	mov	bh,es:[CTO_PAGE]
	cmp	bx,ax			; is this context on the page?
	je	fp9			; yes (and carry is clear)
	mov	bx,es:[CT_NEXT]
	jmp	fp1
fp9:	pop	bx
	ret
ENDPROC	find_page

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; next_page
;
; For ddvkd_open: a context that starts a page goes on the first page with no
; contexts, so that the pages of closed contexts (eg, from START) are used
; again, before any virtual page that would need a buffer.  So does a context
; whose adapter's next position is on a page that no context uses any more
; (eg, after a half-width START console closes, the next one starts at the
; left again, rather than beside where it was).  While another context has
; the adapter's screen to itself (mode_ctx, shown; eg, the session manager in
; a graphics mode), a new context goes on a virtual page, whose buffer it can
; use right away, rather than on a page of the adapter's memory, where its
; output would wait.
;
; Inputs:
;	BH = CTSTAT bits, SI = con_place index
;	DS = CODE
;
; Outputs:
;	Carry set if there's no page left
;
; Modifies:
;	AX, ES
;
; Called by:
;	ddvkd_open
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	next_page
	mov	al,bh
	and	al,CTSTAT_ADAPTER	; AL = adapter bit
	mov	ah,0			; AH = first page it can use
	cmp	[mode_ctx],0		; does a context have a screen?
	je	np0b			; no
	cmp	[mode_hid],ah		; and is it shown?
	jne	np0b			; no
	mov	es,[mode_ctx]
	mov	ah,es:[CT_STATUS]
	and	ah,CTSTAT_ADAPTER
	cmp	ah,al			; on this adapter?
	mov	ah,0
	jne	np0b			; no
	mov	ah,byte ptr con_place[si+3]	; yes, so a virtual page
np0b:	cmp	byte ptr con_place[si+2],ah	; next position before it?
	jb	np0			; yes
	cmp	word ptr con_place[si],0	; at the top left of a page?
	je	np0				; yes
	push	ax
	mov	ah,byte ptr con_place[si+2]	; AH = its page
	call	find_page		; is a context still on it?
	pop	ax
	jnc	np9			; yes (and carry is clear)
np0:	mov	word ptr con_place[si],0	; start at a top left
	dec	ah
np1:	inc	ah
	cmp	ah,MAX_PAGES		; any page left?
	cmc
	jc	np9			; no
	call	find_page		; is it in use?
	jnc	np1			; yes
	mov	byte ptr con_place[si+2],ah
	clc
np9:	ret
ENDPROC	next_page

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; next_place
;
; For ddvkd_open: advances the adapter's next position: downward, then
; rightward, and then to the top left of the next page.  It also clears the
; fields that only more than one console needs.
;
; Inputs:
;	AX = the context (which isn't attached to a window; see set_window)
;	CL,CH = its columns and rows, DL,DH = its position
;	SI = con_place index
;	DS = CODE
;
; Outputs:
;	None
;
; Modifies:
;	ES
;
; Called by:
;	ddvkd_open
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	next_place
	mov	es,ax
	IF	ENABLE_WINDOWS
	mov	es:[CT_WIN],0
	mov	es:[CT_GBUF],0
	ENDIF
	push	ax
	mov	ax,dx
	add	ah,ch			; AH = row below the context
	cmp	ah,[max_rows]		; at the bottom of the page?
	jb	nx1			; no
	mov	ah,0			; yes, so back to the top
	add	al,cl			; AL = column right of the context
	cmp	al,[max_cols]		; at the right edge of the page?
	jb	nx1			; no
	mov	al,0			; yes, so the next page
	inc	byte ptr con_place[si+2]
nx1:	mov	con_place[si],ax
	pop	ax
	ret
ENDPROC	next_place

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; open_nofocus
;
; For ddvkd_open, when the new context doesn't have the focus: its cursor is
; hidden, the BIOS data is restored from the context with focus, and the
; focus goes to the new context if it's taking it (see switch_to).
;
; If the session that's opening it has a context that the session manager
; shows in a window (see set_window), the session manager keeps the screen,
; and the new context takes only the keyboard, if that context has it (the
; session manager then shows the new one; see SM.C).
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	ddvkd_open
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	open_nofocus
	call	hide_cursor		; hide its cursor
	push	ds			; and restore BIOS with data from focus
	mov	ds,[ct_focus]
	call	update_biosdata
	call	draw_cursor		; (whose cursor we may have hidden)
	pop	ds
	mov	cx,ds:[CT_PARENT]	; CX = context with focus, if taking it
	jcxz	onf9
	IF	ENABLE_WINDOWS
	call	get_sesctx		; AX = the session's context
	jz	onf1			; it isn't ours
	cmp	ax,[ct_focus]		; is it on the screen itself?
	je	onf1			; yes
	mov	bx,ds
	mov	ds,ax
	cmp	ds:[CT_WIN].LB,0	; is the session manager using it?
	mov	ds,bx
	jge	onf1			; no
	sub	cx,cx
	cmp	ax,[kbd_focus]		; yes, so does it have the keyboard?
	jne	onf0			; no, so there's nothing to take
	xchg	cx,ax
onf0:	mov	ds:[CT_PARENT],cx	; (see close_focus)
	jcxz	onf9
	xchg	ax,bx			; AX = this context
	jmp	set_kbd
	ENDIF
onf1:	mov	bx,ds			; BX = this context
	jmp	switch_to
onf9:	ret
ENDPROC	open_nofocus

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; close_focus
;
; For ddvkd_close: any context that took the focus from the closing context
; takes it back from that context's parent instead (eg, if START made B from
; A and C from B, and B closes first, then C's focus goes back to A), and if
; the closing context has focus, it goes back to the parent, if any (or else
; the next context; see switch_to).  If it has only the keyboard, that goes
; back to the parent, too (or else the context on the screen).  It also gives
; up its window, if any.
;
; Inputs:
;	CX = ES = CONSOLE context (closing)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	ddvkd_close
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	close_focus
	push	ds
	mov	ds,cx
	IF	ENABLE_WINDOWS
	call	gfx_end
	call	end_window
	ENDIF
	mov	ax,cx
	call	clear_home		; (see ddvkd_focus)
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	cmp	[req_ctx],cx		; is a switch to it waiting?
	jne	cf0			; no
	mov	[req_ctx],0		; yes, so switch to the next instead
	ASSUME	DS:NOTHING
cf0:
	mov	ax,es:[CT_PARENT]	; AX = this context's parent, if any
	mov	dx,[ct_head]
cf1:	mov	ds,dx
	cmp	ds:[CT_PARENT],cx	; did it take the focus from this one?
	jne	cf2			; no
	mov	ds:[CT_PARENT],ax	; yes
cf2:	mov	dx,ds:[CT_NEXT]
	test	dx,dx
	jnz	cf1
	pop	ds
	cmp	[ct_focus],cx		; does this context have focus?
	jne	cf8			; no
	xchg	bx,ax			; BX = parent, if any
	jmp	switch_to
cf8:	cmp	[kbd_focus],cx		; does it have the keyboard?
	jne	cf9			; no
	test	ax,ax			; yes, so is there a parent?
	jnz	cf8a			; yes
	mov	ax,[ct_focus]
cf8a:	jmp	set_kbd
cf9:	ret
ENDPROC	close_focus

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; close_sound
;
; For ddvkd_close: has the CLOCK driver turn off the closing context's sound,
; if it owns the current one (see CLKX_SOUND), so that a session that ends
; (eg, with KILL) doesn't leave its sound playing.
;
; Inputs:
;	CX = CONSOLE context (closing)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX
;
; Called by:
;	ddvkd_close
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	close_sound
	push	es
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	les	bx,[CLOCK_DEVICE]	; ES:BX -> CLOCK driver header
	ASSUME	ES:NOTHING
	mov	ax,es
	test	ax,ax			; is there a CLOCK driver?
	jz	cso9			; no
	push	es
	push	es:[bx + size DDH].CLKX_SOUND
	mov	bx,sp
	call	dword ptr ss:[bx]
	pop	ax
	pop	ax
cso9:	pop	es
	ret
ENDPROC	close_sound

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_other
;
; When a context closes, and its adapter is displaying its page, with no other
; context on it (eg, a START console on one monitor, whose focus goes back to
; a console on the other), the adapter displays the page of its first other
; context instead, if any, rather than an empty page.
;
; Inputs:
;	ES = CONSOLE context (no longer in our chain)
;	DS = CODE
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	ddvkd_close
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	show_other
	push	ds
	push	es
	mov	al,es:[CT_STATUS]
	and	al,CTSTAT_ADAPTER	; AL = its adapter bit
	mov	ah,es:[CTO_PAGE]	; AH = its page
	push	es
	call	find_page		; is another context on the page?
	pop	ds			; DS = the closing context
	ASSUME	DS:NOTHING
	jnc	so9			; yes
	call	get_place		; BX = con_place index
	mov	ah,ds:[CT_PAGE]
	cmp	ah,shown_page[bx]	; is its page being displayed?
	jne	so9			; no
	mov	cx,[ct_head]
so1:	jcxz	so9			; no other context
	mov	ds,cx
	mov	ah,ds:[CT_STATUS]
	and	ah,CTSTAT_ADAPTER
	cmp	ah,al			; on the same adapter?
	je	so2			; yes
	mov	cx,ds:[CT_NEXT]
	jmp	so1
so2:	call	show_ctx		; display its page
so9:	pop	es
	pop	ds
	ret
ENDPROC	show_other

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_focus (IOCTL_SETKEYS)
;
; Gives the context the keyboard for CL = SETKEYS_FOCUS (see set_kbd),
; attaches it to a window for SETKEYS_WINDOW (see set_window), and leaves any
; other IOCTL_SETKEYS to ddvkd_setkeys.  The only console (see
; con_opt) always has the keyboard, so ddvkd_init points IOCTBL at
; ddvkd_setkeys instead.
;
; CL = SETKEYS_SWITCH gives the context the screen and the keyboard, as the
; switch hotkey would, and from then on, CTRL-ESC gives them to the context of
; the session that asked (eg, the session manager; see trap_key), until its
; program ends or it closes.
;
; CL = 0 for the context that has the screen can mean that its program ended
; (see PSP_RAWKEYS), and GFX.DLL with it, so we stop using it (see set_window),
; and stop trapping any keys for it (see ddvkd_traps).
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = IOCTL_SETKEYS bits (see ddvkd_setkeys)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear, unless ddvkd_setkeys or set_window sets it
;	DX = window # and keyboard (SETKEYS_WINDOW with CH = GETWINDOW only)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_focus
	test	cl,SETKEYS_FOCUS	; giving the context the keyboard?
	jnz	dfc1			; yes
	test	cl,SETKEYS_SWITCH	; and the screen?
	jnz	dfc4			; yes
	test	cl,SETKEYS_WINDOW	; attaching it to a window?
	IF	ENABLE_WINDOWS
	jz	dfc0			; no
	jmp	set_window
	ELSE
	jnz	dfc4a			; yes, but we have none
	ENDIF
dfc0:	mov	ax,ds
	test	cl,cl			; turning everything off?
	jnz	dfc3			; no
	call	clear_home		; yes, so CTRL-ESC is just a key again
	cmp	ax,[mode_ctx]		; for the context that has the screen?
	jne	dfc3			; no
	IF	ENABLE_WINDOWS
	mov	ax,[ct_head]
dfc2:	mov	ds,ax
	cmp	ds:[CT_WIN].LB,cl	; is GFX.DLL drawing its text?
	jge	dfc2a			; no
	mov	ds:[CT_WIN].LB,cl	; not any more
dfc2a:	mov	ax,ds:[CT_NEXT]
	test	ax,ax
	jnz	dfc2
	mov	ds,[mode_ctx]
	ENDIF
	mov	ds:[CT_NTRAPS],cl
dfc3:	jmp	ddvkd_setkeys
dfc1:	mov	ax,ds
	jmp	set_kbd
dfc4:	mov	bx,ds			; BX = this context
	call	get_sesctx		; AX = the session's context
	jnz	dfc5
dfc4a:	jmp	ddvkd_none		; it isn't ours
dfc5:	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[home_ctx],ax
	pop	ds
	ASSUME	DS:NOTHING
	mov	cx,[ct_focus]
	call	switch_req
	clc
	ret
ENDPROC	ddvkd_focus

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_traps (IOCTL_TRAPKEYS)
;
; Sets the keys that the context traps (see trap_key), if CX is nonzero, and
; returns the number of one that's pending, if any, which is then no longer
; pending.  Each key is a word, with a scan code (LO) and the states it needs
; (HI: 03h for SHIFT, 04h for CTRL, 08h for ALT), or zero for none; a key that
; is set again stays pending.  The only console has none (see ddvkd_init).
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_ADDR -> the keys)
;	CX = number of keys (at most TRAP_MAX), or 0 to keep them
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear, DX = number of a pending key (1 for the first), or 0;
;	an error if there are too many keys
;
; Modifies:
;	AX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_traps
	cmp	cx,TRAP_MAX		; too many keys?
	ja	dt8			; yes
	cld
	jcxz	dt3
	mov	ds:[CT_NTRAPS],cl
	push	ds
	lds	si,es:[di].DDPRW_ADDR	; DS:SI -> the keys
	pop	es			; ES = context
	mov	di,offset CT_TRAPS
dt2:	lodsw
	mov	dx,es:[di]
	and	dh,7Fh
	cmp	ax,dx			; the same key?
	je	dt2a			; yes, so it keeps its pending bit
	mov	es:[di],ax
dt2a:	scasw				; (DI += 2)
	loop	dt2
	push	es
	pop	ds			; DS = context again
dt3:	sub	dx,dx
	mov	cl,ds:[CT_NTRAPS]
	mov	ch,0
	jcxz	dt9			; no keys
	mov	si,offset CT_TRAPS
dt4:	inc	dx
	lodsw
	test	ah,80h			; is the key pending?
	jnz	dt5			; yes
	loop	dt4
	sub	dx,dx			; no key is (and carry is clear)
	ret
dt5:	and	byte ptr [si-1],7Fh	; it's no longer pending (carry clear)
	ret
dt8:	jmp	ddvkd_none
dt9:	ret
ENDPROC	ddvkd_traps

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; clear_home
;
; If CTRL-ESC switches to a context (see ddvkd_focus), it doesn't any more.
;
; Inputs:
;	AX = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	close_focus, ddvkd_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	clear_home
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	cmp	[home_ctx],ax
	jne	ch9
	mov	[home_ctx],0
ch9:	pop	ds
	ASSUME	DS:NOTHING
	ret
ENDPROC	clear_home

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scroll_buf
;
; Scrolls (or clears) a window of a page that isn't displayed (a virtual
; page's buffer, or another page of the adapter), like the BIOS's VIDEO_SCROLL
; and VIDEO_SCROLLDN functions do on the screen, with the BIOS locked, so that
; no swap_page moves the context meanwhile, and unless the page is in a CGA's
; memory (see below), with the session locked, too, so that no other session
; moves it or frees its buffer (see save_screen and restore_screen).
;
; Moving a CGA's memory causes "snow" on the page it's displaying, but unlike
; the BIOS, we don't blank the display meanwhile, since the flicker would have
; no visible cause; instead, each row is moved (or filled) during vertical
; retrace (see scroll_wait), so a scroll can take a number of frames.
;
; Inputs:
;	AH = VIDEO_SCROLL or VIDEO_SCROLLDN
;	AL = # lines (0 to clear the window)
;	BH = fill attributes
;	CH,CL = row,col of top left
;	DH,DL = row,col of bottom right
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	scroll
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	scroll_buf
	push	si
	push	di
	push	bp
	push	es
	call	chk_snow		; is the page in CGA memory?
	jnc	sb0			; no
	call	chk_mem			; and not in a buffer?
	stc
	je	sb0a			; yes, so the session isn't locked
sb0:	push	ax
	call	lock_ses		; lock it (and clear carry)
	pop	ax
sb0a:	sbb	bp,bp
	push	bp			; (BP = 0 if the session is locked)
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	inc	[bios_lock]
	pop	ds
	ASSUME	DS:NOTHING
	sti				; (see scroll)
	push	ds
	push	bx			; save BH (fill attributes)
	sub	dx,cx
	add	dx,0101h		; DH = rows, DL = columns
	cmp	al,dh			; every line (or more)?
	jae	sb1			; yes
	test	al,al			; clearing the window?
	jnz	sb2			; no
sb1:	mov	al,dh			; AL = # lines to clear
sb2:	mov	bl,ds:[CT_COLS].LB	; (the columns of its mode)
	mov	bh,0
	add	bx,bx
	mov	bp,bx			; BP = bytes per row
	cmp	ah,VIDEO_SCROLL		; scrolling up?
	je	sb3			; yes
	add	ch,dh
	dec	ch			; no, so start at the bottom row
	neg	bp			; and move upward
sb3:	push	dx
	mov	dx,cx
	call	get_curpos		; BX = offset of the first row
	pop	dx
	push	ax
	call	get_start		; (an adapter's page has an offset)
	add	bx,ax
	pop	ax
	mov	di,bx			; DI -> first row
	call	chk_snow		; is the page in CGA memory?
	sbb	bh,bh			; BH = -1 if so (see scroll_wait)
	call	chk_mem			; unless it's in a buffer
	je	sb3a
	mov	bh,0
sb3a:
	mov	es,ds:[CT_SCREEN]._SEG
	push	es
	pop	ds			; DS = ES = buffer
	cbw
	xchg	cx,ax			; CX = # lines
	mov	bl,cl			; BL = # lines to fill
	mov	si,di
sb4:	add	si,bp
	loop	sb4			; SI -> row that moves to the first row
	sub	dh,bl			; DH = # lines to move
	jmp	short sb6
sb5:	call	scroll_wait
	mov	cl,dl
	push	si
	push	di
	rep	movsw
	pop	di
	pop	si
	add	si,bp
	add	di,bp
sb6:	dec	dh
	jns	sb5
	pop	ax			; AH = fill attributes
	mov	al,' '
sb7:	call	scroll_wait
	mov	cl,dl
	push	di
	rep	stosw
	pop	di
	add	di,bp
	dec	bl
	jnz	sb7
	sti				; (see scroll_wait)
	pop	ds
	pop	bp
	pop	es
	test	bp,bp			; is the session locked?
	jnz	sb9			; no
	call	unlock_ses		; yes, so unlock it
sb9:	pop	bp
	pop	di
	pop	si
	jmp	unlock_bios
ENDPROC	scroll_buf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scroll_wait
;
; Before scroll_buf moves or fills a row of a CGA's memory, waits until the
; CGA is in vertical retrace, and returns with interrupts off.  The retrace
; bit is set for the first 16 of the 38 scan lines between frames, so when
; it's set, at least 22 scan lines (1.4ms) remain, and a row of 80 columns
; takes an 8088 about 0.4ms.  Interrupts are allowed between rows; whatever
; time they take, the bit is tested again afterward.
;
; Inputs:
;	BH = 0 if the page isn't in a CGA's memory (nothing to wait for)
;
; Outputs:
;	Interrupts off (unless BH = 0)
;
; Modifies:
;	None
;
; Called by:
;	scroll_buf
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	scroll_wait
	test	bh,bh
	jz	sw9
	push	ax
	push	dx
sw1:	sti				; (in effect after the next opcode)
	mov	dx,3DAh
	cli
	in	al,dx
	test	al,08h			; in vertical retrace?
	jz	sw1			; not yet
	pop	dx
	pop	ax
sw9:	ret
ENDPROC	scroll_wait

CODE	ends

	end
