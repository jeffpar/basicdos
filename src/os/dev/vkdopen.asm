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
; ddvkd_close do with pages, focus, and sound, when there can be more than one
; console.
;
	BIOSAPI equ 1
	CLKTIMER equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	vkddev.inc

DEV	group	CODE

CODE	segment byte public 'CODE'

	EXTBYTE	<max_cols,max_rows,mode_hid,shown_page>
	EXTWORD	<con_place,ct_focus,ct_head,kbd_focus,mode_ctx>
	EXTNEAR	<draw_cursor,end_window,get_place,get_sesctx,gfx_end>
	EXTNEAR	<hide_cursor,set_kbd,show_ctx,switch_to,update_biosdata>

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
	mov	es:[CT_WIN],0
	mov	es:[CT_GBUF],0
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
	call	gfx_end
	call	end_window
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

CODE	ends

	end
