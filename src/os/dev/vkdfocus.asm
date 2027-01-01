;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Focus
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The rest of the driver's code after con_opt (see vkdvid.asm), which is
; separate only because vkdvid.asm has no symbol space for it: the key traps,
; focus switching, scroll buffers, and video buffers and slots (but not what
; opening and closing a console does, or windows; see vkdopen.asm and
; vkdwin.asm), and then the driver's initialization code (ddvkd_init), which
; is where the resident code ends.
;
	BIOSAPI equ 1
	BIOSKEY equ 1
	CLKTIMER equ 1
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

	EXTBYTE	<adapters,bios_lock,gfx_hold,req_switch,shown_page>
	EXTBYTE	<mode_hid,vio_ses>
	EXTBYTE	<one_con>
	EXTWORD	<con_place,ct_focus,ct_head,frame_seg,kbd_focus,mode_ctx>
	EXTWORD	<save_seg,win_gate,gfx_ptr,gfx_seg>
	EXTWORD	<IOCTBL>
	extrn	ddvkd_int09:far
	extrn	ddvkd_int10:far
	extrn	ddvkd_int29:far
	extrn	ddvkd_req:far
	EXTNEAR	<draw_border,find_page,free_buf,hide_cursor>
	EXTNEAR	<free_seg,ddvkd_none,kbd_update>
	EXTNEAR	<chk_blocked,chk_owner,chk_vpage,con_opt>
	extrn	ddvkd_int0a:far
	EXTNEAR	<copy_addr,get_frame,get_place,get_text>
	EXTNEAR	<mode_switch,restore_screen,show_cursor,show_page>
	EXTNEAR	<video_off,video_on>
	EXTNEAR	<slot_addr,unlock_bios>
	EXTNEAR	<chk_mode,lock_ses,unlock_ses>
	EXTNEAR	<ioctl_offpage,key_sels>
	EXTNEAR	<ddvkd_getchar,ddvkd_setkeys,ddvkd_getmode,ddvkd_setmode>
	extrn	gfx_gate:far
	extrn	gfx_far:far
	extrn	gfx_real:far
	extrn	gfx_rrow:far
	extrn	gfx_rmem:far
	EXTNEAR	<gfx_farend,int10_hid>
	IF	ENABLE_WINDOWS
	EXTNEAR	<scroll_mark,write_mark,chk_window,end_window>
	EXTNEAR	<ddvkd_getclr,ddvkd_setclr>
	extrn	ddvkd_reqw:far
	extrn	ddvkd_vid:far
	ENDIF
	EXTLONG	<kbd_int,video_int,wait_ptr>

kbd_tail	dw	0	; BIOS buffer tail before a key (see kbd_scan)
	public	home_ctx,req_ctx
home_ctx	dw	0	; context for CTRL-ESC (see ddvkd_focus)
req_ctx		dw	0	; context for req_switch (0 for the next)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; kbd_scan
;
; If the context with focus has a program with BIOS data of its own (see
; ddvkd_setkeys), adds a scan code to the queue there (see KQ_TAIL in
; bios.inc), unless the queue is full.  The data is the program's to change,
; so the selector covers the queue wherever a byte's index puts it.
;
; It also saves the BIOS keyboard buffer's tail in kbd_tail, before the BIOS
; handles the interrupt, so that trap_key can tell whether it added a key.
;
; Inputs:
;	AL = scan code (and interrupts are off)
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddvkd_int09
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	kbd_scan
	push	bx
	push	ds
	mov	bx,BIOS
	mov	ds,bx
	ASSUME	DS:BIOS
	mov	bx,[BUFFER_TAIL]
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[kbd_tail],bx
	ASSUME	DS:NOTHING
	mov	bx,[kbd_focus]
	test	bx,bx
	jz	ks9
	mov	ds,bx
	mov	bx,ds:[CT_BIOS]
	test	bx,bx			; any BIOS data to update?
	jz	ks9			; no
	mov	ds,bx
	mov	bl,ds:[KQ_TAIL - BIOS_DATA]
	mov	bh,0
	mov	ds:[bx + KQ_CODES - BIOS_DATA],al
	inc	bx
	cmp	bl,KQ_MAX
	jb	ks1
	mov	bl,0
ks1:	cmp	bl,ds:[KQ_HEAD - BIOS_DATA]	; would that fill the queue?
	je	ks9			; yes
	mov	ds:[KQ_TAIL - BIOS_DATA],bl
ks9:	pop	ds
	pop	bx
	ret
ENDPROC	kbd_scan

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; kbd_now
;
; The rest of kbd_update, which jumps here with the flags on the stack.
;
; Inputs:
;	DS = CONSOLE context (with BIOS data to update)
;
; Outputs:
;	None
;
; Modifies:
;	None (the flags on the stack are restored)
;
; Called by:
;	kbd_update
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	kbd_now
	push	ax
	push	cx
	push	si
	push	di
	push	ds
	push	es
	mov	ax,ds
	mov	es,ds:[CT_BIOS]
	mov	si,BIOS
	mov	ds,si
	mov	si,offset KB_FLAG
	mov	di,si
	mov	cx,offset KB_BUFFER + size KB_BUFFER - offset KB_FLAG
	cli
	cld
	rep	movsb
	cmp	ax,[kbd_focus]		; does the context have the keyboard?
	je	ku8			; yes
	mov	ax,es:[di - size KB_BUFFER - 4]
	mov	es:[di - size KB_BUFFER - 2],ax	; BUFFER_TAIL = BUFFER_HEAD
ku8:	pop	es
	pop	ds
	pop	di
	pop	si
	pop	cx
	pop	ax
ku9:	popf
	ret
ENDPROC	kbd_now

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; trap_key
;
; If the context with focus traps keys (see ddvkd_traps), and the BIOS has
; just added one of them to its keyboard buffer, removes it from the buffer
; and marks it pending.  A key matches a trap with its scan code and the same
; SHIFT (03h for either one), CTRL, and ALT states.
;
; It also looks for CTRL-ESC, which switches to the session manager, if it's
; running (see SETKEYS_SWITCH); otherwise, CTRL-ESC is the same key as ESC.
;
; Inputs:
;	CX = context with focus, if any (and interrupts are off)
;
; Outputs:
;	None (interrupts are on after CTRL-ESC)
;
; Modifies:
;	AX, BX, DX, DI, ES
;
; Called by:
;	ddvkd_int09
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	trap_key
	jcxz	tk9
	mov	es,cx
	push	cx
	push	ds
	mov	bx,[kbd_tail]		; BX -> where the BIOS adds a key
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	cmp	bx,[BUFFER_TAIL]	; did it add one?
	je	tk8			; no
	mov	ah,[KB_FLAG]
	and	ah,0Fh			; AH = SHIFT, CTRL, and ALT states
	test	ah,03h			; either SHIFT key?
	jz	tk1			; no
	or	ah,03h			; yes
tk1:	mov	al,[bx+1]		; AL = scan code
	test	al,al			; (zero for an ALT+keypad character)
	jz	tk8
	mov	dx,[home_ctx]
	test	dx,dx			; is the session manager running?
	jz	tk1a			; no
	cmp	ax,(CTL_SHIFT SHL 8) OR SCAN_ESC	; CTRL-ESC?
	je	tk4			; yes
tk1a:	mov	di,offset CT_TRAPS
	mov	cl,es:[CT_NTRAPS]
	mov	ch,0
	jcxz	tk8			; no keys to trap
tk2:	mov	dx,es:[di]
	and	dh,7Fh			; (ignore the pending bit)
	cmp	dx,ax			; a key to trap?
	je	tk3			; yes
	scasw				; (DI += 2)
	loop	tk2
	jmp	short tk8
tk4:	mov	[BUFFER_TAIL],bx	; remove it from the buffer
	mov	cx,[ct_focus]
	mov	bx,dx
	sti				; (as check_hotkey does)
	call	switch_req
	jmp	short tk8
tk3:	or	byte ptr es:[di+1],80h	; mark it pending
	mov	[BUFFER_TAIL],bx	; and remove it from the buffer
tk8:	pop	ds
	ASSUME	DS:NOTHING
	pop	cx
tk9:	ret
ENDPROC	trap_key

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_kbd
;
; Gives a context the keyboard without the screen (for the session manager,
; which keeps the screen while the session that it shows gets the keys; see
; IOCTL_SETKEYS), or gives it back to the context on the screen (ct_focus).
; The context with the keyboard gets the hotkeys, too (eg, CTRLC), except
; the switch hotkey, which gives the keyboard back (see switch_focus); a
; focus switch moves the keyboard with the screen.
;
; Inputs:
;	AX = context
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX
;
; Called by:
;	close_focus, ddvkd_focus, switch_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_kbd
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	xchg	ax,[kbd_focus]		; AX = context that had it
	ASSUME	DS:NOTHING
	mov	ds,ax
	call	kbd_update		; (it has no keys now)
	mov	ds,[kbd_focus]
	call	kbd_update		; (and it has the BIOS's)
	pop	ds
	clc
	ret
ENDPROC	set_kbd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; switch_focus
;
; Switch focus to the next console context in our chain.
;
; This is called from check_hotkey, which is called at interrupt time, as
; well as whenever the bios_lock is released with a switch request pending.
; ddvkd_open and ddvkd_close use switch_to instead, which switches focus to a
; particular context (BX), unless BX is zero.  switch_req does the same, but
; like switch_focus, it waits if the BIOS is locked, and it does nothing if the
; context already has the focus.
;
; Inputs:
;	CX = focus context, if any
;	BX = context to switch to, or 0 for the next (switch_req and
;	switch_to only)
;	DS = CODE (switch_now only)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	check_hotkey, close_focus (via switch_to),
;	open_nofocus (via switch_to), unlock_bios (via switch_now),
;	ddvkd_focus and trap_key (via switch_req)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	switch_focus
;
; While another context has the keyboard (see set_kbd), the context on the
; screen gets it back instead.
;
	mov	ax,[ct_focus]
	cmp	ax,[kbd_focus]		; does another have the keyboard?
	jne	set_kbd			; yes
	sub	bx,bx			; BX = 0 (the next context)
	DEFLBL	switch_req,near
	cmp	bx,[ct_focus]		; does it have the focus already?
	je	swr9			; yes
;
; If bios_lock is set, then the switch must be deferred until the lock
; is released.  It may well be that there's no context to switch TO, but
; it's cheaper to defer now and ask questions later.  A program that's
; reading a row of the screen defers it, too (see gfx_rrow).
;
	cmp	word ptr [bios_lock],0
	je	switch_to
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[req_ctx],bx
	inc	[req_switch]
	pop	ds
swr9:	ret

	DEFLBL	switch_now,near
	cmp	[gfx_hold],0		; is a program reading a row?
	je	swr1			; no
	inc	[req_switch]		; yes, so the request is still pending
	ret
swr1:	sub	bx,bx
	xchg	bx,[req_ctx]		; BX = the context requested, if any
	ASSUME	DS:NOTHING
	DEFLBL	switch_to,near
	push	cx
	push	si
	push	di
	push	ds
	mov	si,bx			; SI = context to switch to, if any
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	inc	[bios_lock]		; defer switches until this one is done
	ASSUME	DS:NOTHING
	call	lock_ses		; lock the current session
	push	es
	jcxz	sf8			; nothing to do
	mov	ds,cx
	ASSERT	STRUCT,ds:[0],CT
	mov	cx,si			; a particular context?
	jcxz	sf0			; no
	jmp	short sf2
sf0:	mov	cx,ds:[CT_NEXT]
	jcxz	sf1
	jmp	short sf2
sf1:	mov	cx,[ct_head]
	cmp	cx,[ct_focus]
	je	sf8			; nothing to do
sf2:	call	mode_switch		; can the switch happen?
	jc	sf8			; no
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	xchg	cx,[ct_focus]
	mov	ax,[ct_focus]
	xchg	ax,[kbd_focus]		; (the keyboard goes with the focus)
	ASSUME	ES:NOTHING
	mov	ds,ax
	call	kbd_update		; (it has no keys now)
	mov	ds,cx
	call	draw_border		; redraw the border and hide
	call	chk_owner		; the cursor of the outgoing context
	jc	sf3			; (unless a program has the registers)
	call	hide_cursor
sf3:	mov	ds,[ct_focus]
	call	kbd_update		; (and it has the BIOS's)
	call	show_page		; display the page, redraw the border,
	call	draw_border		; and show the cursor of the incoming
	call	chk_owner		; context
	jc	sf6
	call	show_cursor
;
; End the wait of every session that was waiting for this context to have
; focus (see wait_focus), even if a program has the registers.
;
sf6:	mov	dx,ds
	mov	di,1			; DX:DI = wait ID
	call	end_waits
sf8:	pop	es
	call	unlock_ses		; unlock the current session
	call	unlock_bios		; (and any switch requested meanwhile)
	pop	ds
	pop	di
	pop	si
	pop	cx
sf9:	ret
ENDPROC	switch_focus

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; end_waits
;
; Ends every session's wait for a wait ID (each ENDWAIT ends just one).
; end_selwait does that for a selector's (see SELID_WAIT).
;
; Inputs:
;	DX:DI = wait ID (DI = selector ID for end_selwait)
;
; Outputs:
;	Carry set
;
; Modifies:
;	AH, DX (end_selwait only)
;
; Called by:
;	release_now, set_slot (via end_selwait), set_vio (via end_selwait),
;	switch_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	end_selwait
	mov	dx,SELID_WAIT
	DEFLBL	end_waits,near
	mov	ah,DOS_UTL_ENDWAIT
	call	far ptr DDINT_UTIL
	jnc	end_waits		; (until no more are found)
	ret
ENDPROC	end_selwait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swap_now
;
; Does the exchange for swap_page (see above).
;
; Inputs:
;	DS = CONSOLE context (on a virtual page)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, DS, ES
;
; Called by:
;	swap_page
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	swap_now
	mov	ax,ds
	call	chk_blocked		; is another context blocking it?
	jnc	swp0			; no
	ret
swp0:	call	get_place		; BX = con_place index
	mov	cl,shown_page[bx]	; CL = displayed page
	mov	ch,ds:[CT_PAGE]		; CH = virtual page
	mov	dx,ds:[CT_PORT]		; DX = adapter port
;
; The next context goes on the other page now, if it was going on either.
;
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	al,byte ptr con_place[bx+2]
	cmp	al,ch
	jne	swp2a
	mov	byte ptr con_place[bx+2],cl
swp2a:	cmp	al,cl
	jne	swp2b
	mov	byte ptr con_place[bx+2],ch
	ASSUME	ES:NOTHING
swp2b:	call	get_frame		; AX = adapter's video memory
	mov	si,ds:[CT_SCREEN]._SEG	; SI = buffer
	mov	es,ax
	mov	bp,ax			; BP = adapter's video memory, too
	mov	al,16
	mul	cl
	xchg	al,ah
	xchg	di,ax			; ES:DI -> displayed page
	push	di
	push	cx
	mov	ds,si
	sub	si,si			; DS:SI -> buffer
	mov	cx,PAGE_LEN SHR 1
swp3:	mov	ax,es:[di]
	movsw
	mov	[si-2],ax
	loop	swp3
	pop	cx
	pop	di			; DI = offset of the displayed page
	mov	si,ds			; SI = buffer again
	mov	ax,bp			; AX = adapter's video memory again
	sub	bp,bp			; BP = # contexts moved to the buffer
	mov	bx,[ct_head]
swp4:	test	bx,bx
	jz	swp7
	mov	es,bx
	cmp	es:[CT_PORT],dx		; same adapter?
	jne	swp6			; no
	cmp	es:[CTO_PAGE],ch	; on the virtual page?
	jne	swp5			; no
	mov	es:[CT_SCREEN]._SEG,ax	; yes, so it's displayed now
	add	es:[CT_SCREEN]._OFF,di
	mov	es:[CT_PAGE],cl
	mov	es:[CTO_PAGE],cl
	jmp	short swp6
swp5:	cmp	es:[CTO_PAGE],cl	; on the displayed page?
	jne	swp6			; no
;
; The context that has the screen stays, since its screen isn't the page:
; it's hidden (see hide_mode and hide_vga), or else nothing could be swapped.
;
	cmp	bx,[mode_ctx]		; is it that context?
	je	swp6			; yes
	mov	es:[CT_SCREEN]._SEG,si	; no, so it's in the buffer now
	sub	es:[CT_SCREEN]._OFF,di
	mov	es:[CT_PAGE],ch
	mov	es:[CTO_PAGE],ch
	inc	bp
swp6:	mov	bx,es:[CT_NEXT]
	jmp	swp4
swp7:	test	bp,bp			; did any context move to the buffer?
	jnz	swp9			; yes
	mov	cx,si
	mov	ds,cs:[0].DDH_DATA	; (DS can't hold the block being freed)
	call	free_buf		; no, so free it
swp9:	ret
ENDPROC	swap_now

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_vbuf
;
; Every context on a virtual page shares the page's buffer (see swap_page),
; so a new context on one uses the buffer of another context on the page, or
; else allocates a cleared buffer, owned by the system, since it outlives any
; program that opened a context.
;
; Inputs:
;	AX = new CONSOLE context (not in our chain yet)
;	BL = virtual page, BH = CTSTAT bits
;
; Outputs:
;	Carry clear if successful (the context's CT_SCREEN._SEG is the buffer);
;	otherwise, carry set, and the context has been freed
;
; Modifies:
;	ES
;
; Called by:
;	ddvkd_open
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_vbuf
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ax			; (context)
	mov	al,bh
	and	al,CTSTAT_ADAPTER
	mov	ah,bl			; AH = page, AL = adapter bit
	call	find_page		; ES = a context on the page, if any
	jc	gvb1			; none
	mov	ax,es:[CT_SCREEN]._SEG	; AX = its buffer
	jmp	short gvb2
;
; The buffer's address follows the page, for its video memory selector (see
; set_slot), so we allocate it as alloc_sys would, but keep the address.
;
gvb1:	sub	si,si
	mov	di,PAGE_LEN + 4		; SI:DI = length
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,CPU_ALLOC SHL 8	; AL = 0 (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = selector, DX:CX = address
	pop	es			; ES = context
	jc	gvb8
	push	es
	mov	es,ax
	mov	es:[PAGE_LEN],cx
	mov	es:[PAGE_LEN+2],dx
	mov	cx,PAGE_LEN SHR 1
	sub	di,di
	mov	ax,0720h
	rep	stosw			; clear the buffer
	mov	ax,es
gvb2:	pop	es			; ES = context
	mov	es:[CT_SCREEN]._SEG,ax	; (and carry is clear)
	jmp	short gvb9
gvb8:	call	free_seg		; free the context
	stc
gvb9:	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	get_vbuf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; release_now
;
; The rest of release_mode, for more than one console.  hide_mode and
; set_window enter at wake_ctxs, which skips restoring and redrawing the other
; contexts.  Unless the context was hidden, the display is off meanwhile,
; since the others' memory comes back before the right page is displayed.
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
;	hide_mode (via wake_ctxs), release_mode, set_window (via wake_ctxs)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	release_now
	call	set_vio			; (the ports, if lent, come back)
	cmp	[mode_hid],0		; is the context hidden?
	jne	rg0			; yes (so its memory isn't displayed)
	call	video_off
rg0:	call	restore_screen		; (if save_screen saved anything)
	mov	dx,WAITID_MODE
	mov	di,dx
	call	end_waits		; and end any wait for it (wait_mode)
	push	ds
	mov	ax,ds:[CT_PORT]		; AX = adapter port
	mov	cx,[ct_head]
rg1:	jcxz	rg3
	mov	ds,cx
	cmp	ds:[CT_PORT],ax		; context on the same adapter?
	jne	rg2			; no
	push	ax
	call	draw_border		; yes, redraw its border (if any)
	call	show_page		; and display its page (if it has focus)
;
; The mode change also moved the cursor and reset its type, so restore those
; of the context with focus.
;
	mov	ax,ds
	cmp	ax,[ct_focus]
	jne	rg1a
	call	show_cursor
rg1a:	pop	ax
rg2:	mov	cx,ds:[CT_NEXT]
	jmp	rg1
rg3:	pop	ds
	call	video_on		; (if show_page didn't already)
	DEFLBL	wake_ctxs,near		; (see hide_mode)
	call	update_slots		; (and give them their video memory)
;
; Now end the wait for every waiting packet that isn't a READ packet (ie,
; every blocked write or IOCTL); each one checks again whether it's blocked
; (or paused), and if so, simply waits again.  Each packet is removed from
; the chain before its wait is ended, so that it can safely be added again.
;
	push	ds
	mov	ds,cs:[0].DDH_DATA
	mov	bx,offset wait_ptr	; DS:BX -> link to the first packet
	cli
rg4:	les	di,dword ptr [bx]	; ES:DI -> next packet
	cmp	di,-1			; end of chain?
	je	rg9			; yes
	cmp	es:[di].DDP_CMD,DDC_READ; READ packet?
	je	rg5			; yes, leave it alone
	mov	ax,es:[di].DDP_PTR._OFF	; no, so unlink it
	mov	[bx]._OFF,ax
	mov	ax,es:[di].DDP_PTR._SEG
	mov	[bx]._SEG,ax
	mov	dx,es			; DX:DI -> packet (aka "wait ID")
	mov	ah,DOS_UTL_ENDWAIT
	call	far ptr DDINT_UTIL	; end the wait on DX:DI (see int_util)
	cli
	jmp	rg4			; (DS:BX still -> the same link)
rg5:	push	es
	pop	ds
	lea	bx,[di].DDP_PTR		; DS:BX -> this packet's link
	jmp	rg4
rg9:	sti
	pop	ds
	ret
ENDPROC	release_now

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; update_slots
;
; Calls set_slot for every context, after a change to which context is
; blocking the others (mode_ctx).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	release_now, swap_page, update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	update_slots
	push	ds
	mov	cx,[ct_head]
us1:	jcxz	us9
	mov	ds,cx
	call	set_slot
	mov	cx,ds:[CT_NEXT]
	jmp	us1
us9:	pop	ds
	ret
ENDPROC	update_slots

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_sels
;
; For ddvkd_int09, before it restores ES and DS: if the key switched consoles
; while a program was drawing on its context's video memory, the program's
; selector may not be present now (see set_slot), and an interrupt handler
; can't wait for it, as DOS does when it resumes a program (see sel_wait).  So
; in that case, we end the interrupt first (which also lets the other sessions
; run), and then restore the registers here, where DOS can wait.
;
; Inputs:
;	Stack: return address, and then ES, DS, DI, DX, CX, BX, AX, and the
;	interrupt's IP, CS, and FLAGS
;	Carry as for DDINT_LEAVE
;
; Outputs:
;	None (carry unchanged), or it returns from the interrupt
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	ddvkd_int09
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	wait_sels
	push	bp
	mov	bp,sp
	pushf
	cmp	[mode_ctx],0		; does a context have the screen?
	je	wls8			; no, so no selector has changed
	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU
	test	ah,CPUF_PM		; protected mode?
	jz	wls8			; no
	mov	bx,[bp+4]		; BX = ES
	call	chk_sel
	jc	wls1			; it's not present
	mov	bx,[bp+6]		; BX = DS
	call	chk_sel
	jnc	wls8			; they're both present
wls1:	pushf
	push	cs
	mov	ax,offset wls2
	push	ax
	stc				; (reschedule)
	jmp	far ptr DDINT_LEAVE	; it returns to wls2
wls2:	mov	sp,bp
	pop	bp
	pop	ax			; discard our return address
	pop	es			; (a fault here waits; see dos_fault)
	pop	ds
	pop	di
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	iret
wls8:	popf
	pop	bp
	ret
ENDPROC	wait_sels

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_sel
;
; Checks whether a selector is in the LDT and not present.
;
; Inputs:
;	BX = selector
;
; Outputs:
;	Carry set if so, clear if not
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	wait_sels
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_sel
	test	bl,4			; an LDT selector (and carry is clear)?
	jz	cks9			; no
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL
	call	far ptr DDINT_CPU
cks9:	ret
ENDPROC	chk_sel

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_slot
;
; In protected mode, a program draws on a context's video memory through an
; LDT selector that we create for the context (see ddvkd_getmode) and decide
; what it maps (CPU_MAP with MEMF_REMAP), which we change only when the
; sessions that use it aren't running (eg, when another context's mode change
; blocks them, or a key interrupts one; see wait_sels).  It maps the adapter's
; video memory, since the context has a region (or page) of its own there: in a
; text mode, only the context's page (4K), so that a program's offset 0 is its
; own page, as it would be on page 0, and it can't write on another context's
; page (unless the context has the screen to itself; see mode_ctx), or a
; virtual page's buffer while that page isn't displayed (see swap_page).  In an
; EGA or VGA's graphics modes, which have the screen to themselves, it maps
; that memory (A0000h), which the 80386 driver also takes to mean that a V86
; machine can use the video ports (see CPU_V86), and in a text mode with the
; adapter (see set_vgatext), the text memory, too.  While another context is
; blocking it (see chk_blocked), it maps the copy of the adapter's memory that
; save_screen made, so the program keeps running; if there's no copy, the
; selector is not present, so a program that loads it waits (see SELID_WAIT),
; as its output does.
;
; A context attached to a window (see set_window) also uses the memory at
; A0000h, unless we draw its text there, but it isn't present while the
; context that has the screen is hidden; if that context has given up the
; mode, this one isn't attached any more.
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
;	ddvkd_getmode, update_slots
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_slot
	IF	ENABLE_WINDOWS
	cmp	ds:[CT_WIN].LB,0	; is it attached to a window?
	je	ss0			; no
	call	chk_window		; still?
	je	ss0			; yes
	call	end_window		; no
	ENDIF
ss0:	mov	bx,ds:[CT_SLOT]
	test	bx,bx			; does it have a selector?
	jnz	ss0f			; yes
	ret
ss0f:
	IF	ENABLE_WINDOWS
	cmp	ds:[CT_WIN].LB,0	; does it draw in a window?
	jle	ss0e			; no
	sub	cx,cx
	sub	si,si
	mov	di,si			; SI:DI = 0
	cmp	[mode_hid],0		; is that window hidden?
	jne	ss2			; yes
	mov	dx,000Ah		; DX:CX = A0000h
	inc	si			; SI:DI = 64K
	jmp	short ss2
	ENDIF
;
; A virtual page's buffer (whose address get_vbuf stored after the page) is
; the context's video memory until the page is displayed (see swap_page),
; even while another context is blocking it, since only the page uses it.
;
ss0e:	call	chk_vpage		; is it on a virtual page?
	jnc	ss0a			; no
	push	ds
	mov	ds,ds:[CT_SCREEN]._SEG	; DS = its buffer
	mov	cx,ds:[PAGE_LEN]
	mov	dx,ds:[PAGE_LEN+2]	; DX:CX = the buffer's address
	pop	ds
	sub	si,si
	mov	di,PAGE_LEN		; SI:DI = its length
	jmp	short ss2
ss0a:	call	slot_addr		; DX:CX = address, SI:DI = length
;
; An EGA or VGA's graphics modes (0Dh-13h) use the 64K at A0000h instead,
; and a text mode starts at the context's page (AX = its offset).
;
	cmp	ds:[CT_MODE],0Dh	; is the context in one of those?
	jb	ss0b			; no
	mov	dx,000Ah
	sub	cx,cx			; DX:CX = A0000h
	mov	di,cx
	inc	si			; SI:DI = 64K
	cmp	ds:[CT_MODE],MODE_ADAPTER	; or is it a text mode?
	jb	ss0b			; no
	inc	si			; yes, so SI:DI = 128K
ss0b:	call	get_text		; AX = offset of the context's page
	push	ax
	jc	ss0c			; (a graphics mode)
	sub	di,ax			; SI:DI = length from there
	mov	ax,ds
	cmp	ax,[mode_ctx]		; does it have the entire screen?
	je	ss0c			; yes, so it keeps the rest
	mov	di,1000h		; no, so SI:DI = its page (4K)
ss0c:	mov	ax,ds
	call	chk_blocked		; is another context blocking it?
	jnc	ss1			; no
	cmp	ds:[CT_MODE],0Dh	; hidden in a VGA graphics mode?
	jae	ss0d			; yes, so its programs wait
	call	copy_addr		; DX:CX = the copy of adapter's memory
	mov	ax,ds
	cmp	ax,[mode_ctx]		; is it hidden there (see hide_mode)?
	je	ss1			; yes
	mov	ax,ds:[CT_SCREEN]._SEG
	cmp	ax,[save_seg]		; is its memory the copy?
	je	ss1			; yes
ss0d:	sub	si,si
	sub	di,di			; no, so take it away (SI:DI = 0)
ss1:	pop	ax
	add	cx,ax
	adc	dx,0			; DX:CX = its page (or in the copy)
ss2:	mov	ax,(CPU_MAP SHL 8) OR MEMF_REMAP
	call	far ptr DDINT_CPU
	or	si,di			; is it present now?
	jz	ss9			; no
	mov	di,bx
	call	end_selwait		; yes, so end each wait for it
ss9:	ret
ENDPROC	set_slot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; free_vbuf
;
; Frees a context's virtual page buffer if no other context is on that page.
;
; Inputs:
;	ES = CONSOLE context (no longer in our chain)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	ddvkd_close
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	free_vbuf
	push	ds
	push	es
	pop	ds			; DS = context
	call	chk_vpage		; is it on a virtual page?
	jnc	fvb9			; no
	mov	al,ds:[CT_STATUS]
	and	al,CTSTAT_ADAPTER
	mov	ah,ds:[CTO_PAGE]	; AH = page, AL = adapter bit
	call	find_page		; is another context on the page?
	push	ds
	pop	es			; (ES = context again)
	jnc	fvb9			; yes
	mov	cx,ds:[CT_SCREEN]._SEG
	call	free_buf		; no, so free the buffer
fvb9:	pop	ds
	ret
ENDPROC	free_vbuf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_now
;
; The rest of wait_focus, for a context without focus (so never the only
; console; see con_opt).
;
; Inputs:
;	AX = CONSOLE context
;	Interrupts off
;
; Outputs:
;	As for wait_focus
;
; Modifies:
;	None
;
; Called by:
;	wait_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	wait_now
	cmp	ax,[mode_ctx]		; is it blocking the others?
	jne	wn1			; no
	call	chk_blocked		; yes, unless it's hidden
	jnc	wn9
	DEFLBL	wait_id,near		; (see wait_mode)
wn1:	push	dx
	push	di
	mov	dx,ax
	mov	di,1			; DX:DI = wait ID
	mov	ah,DOS_UTL_WAIT		; (int_util preserves all but carry,
	call	far ptr DDINT_UTIL	; so ZF is still clear)
	mov	ax,dx
	pop	di
	pop	dx
wn9:	ret
ENDPROC	wait_now

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_mode
;
; Waits until no other context has the screen (see chk_mode), for a context
; that needs it for its new mode.  If the context is displayed, there's nothing
; more to see there until then, so the session manager (if it's running) gets
; the screen, and shows that the session is blocked: DOS_UTL_QRYSCB recognizes
; the segment of the wait ID (see WAITID_MODE).  release_now ends the wait.
;
; Inputs:
;	DS = CONSOLE context
;	AX = same
;
; Outputs:
;	Carry set if the wait was interrupted (eg, by ABORT)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	ddvkd_ioctl
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	wait_mode
	mov	cx,[ct_focus]
	cmp	ax,cx			; is the context displayed?
	jne	wm1			; no
	push	bx
	mov	bx,[home_ctx]
	test	bx,bx			; is the session manager running?
	jz	wm0			; no
	call	switch_req
wm0:	pop	bx
	mov	ax,ds
wm1:	cli				; (so that it can't end before we wait)
	call	chk_mode		; does another still have the screen?
	mov	ax,WAITID_MODE
	jnc	wm9			; no
	call	wait_id
wm9:	sti
	ret
ENDPROC	wait_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; block_now
;
; The rest of update_mode's blocking of the other contexts, for more than one
; console: it lends the active session the video ports, if any (see
; lend_vio), and updates the other contexts' video memory selectors (see
; update_slots).
;
; Inputs:
;	DS = CONSOLE context (mode_ctx)
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	update_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	block_now
	mov	dl,0FEh			; (the active session)
	call	lend_vio
	push	bx
	call	update_slots
	pop	bx
	ret
ENDPROC	block_now

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_vio
;
; Lends the video ports (see SETLDT_VIDEO) to the session of the context
; that has the screen (mode_ctx) while it's shown in one of an EGA or VGA's
; graphics modes (0Dh-13h), whose programs set the adapter's registers
; themselves (as a V86 machine's do; see CPU_V86), and takes them back
; otherwise.  The session is the one that set the mode (see block_now,
; which uses the lend_vio entry with DL = FEh),
; which vio_ses remembers for when the context is shown again (see
; shown_mode).  While the context is hidden, they're held for that session
; (VIO_HELD), so a program of its that uses one waits until they're lent
; again, or taken back (see dos_fault).
;
; Inputs:
;	DL = session # (lend_vio only)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	block_now (lend_vio), release_now, shown_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_vio
	push	dx
	mov	dl,cs:[vio_ses]
	jmp	short sv0
	DEFLBL	lend_vio,near
	push	dx
sv0:	push	cx
	push	di
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ax,[mode_ctx]
	test	ax,ax			; does any context have the screen?
	jz	sv1			; no
	push	ds
	mov	ds,ax
	cmp	ds:[CT_MODE],0Dh	; in one of the EGA or VGA's modes?
	pop	ds
	jb	sv1			; no
	cmp	[mode_hid],0		; is it hidden?
	je	sv2			; no
	or	dl,VIO_HELD		; yes, so hold them for the session
	db	0B9h			; (MOV CX,imm16 skips the next MOV)
sv1:	mov	dl,0FFh			; no session gets the ports
sv2:	mov	ax,(CPU_SETLDT SHL 8) OR SETLDT_VIDEO
	call	far ptr DDINT_CPU	; DL = the session # (or FFh)
	test	dl,VIO_HELD		; held (or lent to none, if FFh)?
	jz	sv3			; no
	cmp	dl,0FFh			; lent to none?
	jne	sv9			; no, held
sv3:	mov	[vio_ses],dl		; remember to whom
;
; Whoever they were held for can stop waiting (and try again).
;
	sub	di,di			; (the wait ID for the ports)
	call	end_selwait
sv9:	pop	ds
	ASSUME	DS:NOTHING
	pop	di
	pop	cx
	pop	dx
	ret
ENDPROC	set_vio

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_init
;
; Driver initialization.
;
; Inputs:
;	ES:BX -> DDPI
;
; Outputs:
;	DDPI's DDPI_END updated
;
; Modifies:
;	Any
;
; Called by:
;	VKD (DDH_REQUEST, for DDC_INIT)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_init,far
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS

	mov	ax,[EQUIP_FLAG]		; AX = EQUIP_FLAG
	mov	dl,[CRT_MODE]
	cmp	[MEMORY_SIZE],64	; more than 64K of memory?
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	shown_page[1],dl	; the mode displayed (see show_page)
	mov	es:[bx].DDPI_END._OFF,offset ddvkd_init
	ja	ddn0			; yes
	mov	es:[bx].DDPI_END._OFF,offset con_opt
	inc	[one_con]		; one console only (see con_opt)
	mov	IOCTBL[(IOCTL_SETFONT - (IOCTL_CON - 8)) * 2],offset ddvkd_none
	mov	IOCTBL[(IOCTL_TRAPKEYS - (IOCTL_CON-8)) * 2],offset ddvkd_none
;
; Nor is there room for what only the Session Manager uses (see mark_scroll,
; chk_offpage, ddvkd_focus, and gfx_request) or only protected mode needs (see
; wait_sels):
; calls to it are skipped, and its IOCTLs go straight to their usual handlers.
; Requests and INT 10h calls go straight to theirs, too (see ddvkd_reqw).
;
	IF	ENABLE_WINDOWS
	mov	word ptr [scroll_mark],01EBh	; (JMP $+3 over the CALL)
	mov	word ptr [write_mark],01EBh
	mov	IOCTBL[(IOCTL_GETCOLOR-(IOCTL_CON-8))*2],offset ddvkd_getclr
	mov	IOCTBL[(IOCTL_SETCOLOR-(IOCTL_CON-8))*2],offset ddvkd_setclr
	ENDIF
	mov	word ptr [key_sels],01EBh	; (JMP $+3 over the CALL)
	mov	word ptr [ioctl_offpage],03EBh	; (and the JNC after it)
	mov	word ptr [int10_hid],03EBh	; (ditto)
	mov	IOCTBL[(IOCTL_SETKEYS-(IOCTL_CON-8))*2],offset ddvkd_setkeys
	mov	IOCTBL[(IOCTL_GETCHAR-(IOCTL_CON-8))*2],offset ddvkd_getchar
	mov	IOCTBL[(IOCTL_GETMODE-(IOCTL_CON-8))*2],offset ddvkd_getmode
	mov	IOCTBL[(IOCTL_SETMODE-(IOCTL_CON-8))*2],offset ddvkd_setmode
ddn0:
	mov	ds:[0].DDH_REQUEST,offset DEV:ddvkd_req
	cmp	[one_con],0
	jne	ddn0a
	IF	ENABLE_WINDOWS
	mov	ds:[0].DDH_REQUEST,offset DEV:ddvkd_reqw
	ENDIF
;
; Programs draw with gfx_far, which needs a segment of its own (see
; vkdgfx.asm), and in protected mode, programs in an EGA or VGA's graphics
; modes (or a window's) can draw through a call gate (see gfx_gate), which is
; faster than a request.
;
	push	ax
	push	bx
	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU	; AH = CPUF_* flags
	and	ah,CPUF_PM
	push	ax
	mov	al,0
	jz	ddn0c			; (in real mode, CS is a segment)
	mov	al,ADDR_SEL
ddn0c:	mov	ah,CPU_SEGINFO
	mov	bx,cs
	call	far ptr DDINT_CPU	; DX:CX = our address
	add	cx,offset DEV:gfx_far
	adc	dx,0
	sub	si,si
	mov	di,offset DEV:gfx_farend
	sub	di,offset DEV:gfx_far	; SI:DI = gfx_far's length
	mov	ax,(CPU_MAP SHL 8) OR MEMF_CODE OR MEMF_CONFORM
	call	far ptr DDINT_CPU	; AX = its segment (or selector)
	jc	ddn0d
	mov	[gfx_seg],ax
ddn0d:	pop	ax
	test	ah,ah			; protected mode?
	jnz	ddn0e			; yes
	call	init_real		; no
	jmp	short ddn0b
ddn0e:	mov	ax,(CPU_ALIAS SHL 8) OR MEMF_GATE OR MEMF_USER
	mov	bx,cs
	mov	dx,offset DEV:gfx_gate
	mov	cl,0			; (no parameters)
	call	far ptr DDINT_CPU	; AX = the gate's selector
	jc	ddn0b
	mov	[win_gate],ax
ddn0b:	pop	bx
	pop	ax
ddn0a:
;
; Determine what kind of video console we're dealing with (MONO or COLOR)
; and what the frame buffer segment is.
;
	mov	dx,0B000h
	mov	si,offset con_place+3	; SI -> # pages of the primary adapter
	and	ax,EQ_VIDEO_MODE
	cmp	ax,EQ_VIDEO_MONO
	je	ddn1
	mov	dx,0B800h
	add	si,4			; SI -> # pages of the alternate adapter
	mov	shown_page[5],MODE_MONO	; (and that's its only mode)
ddn1:	mov	[frame_seg],dx
	mov	byte ptr [si],1		; an MDA has only one page
;
; Record which adapters are present (see ADAPTER_*), by writing a test value
; to each adapter's cursor position (low) register, which is readable, and
; reading it back; ddvkd_open uses this to reject a context for an absent
; alternate adapter.
;
	push	bx
	mov	dx,3B4h			; start with the MDA
	mov	bl,ADAPTER_MDA
ddn2:	mov	al,0Fh			; cursor position (low)
	out	dx,al
	inc	dx
	in	al,dx
	mov	ah,al			; AH = original value
	mov	al,55h
	out	dx,al
	in	al,dx
	xchg	al,ah			; AH = value read back
	out	dx,al			; restore the original value
	cmp	ah,55h			; did the adapter respond?
	jne	ddn3			; no
	or	[adapters],bl
ddn3:	mov	dx,3D4h			; then the CGA
	shl	bl,1
	cmp	bl,ADAPTER_CGA
	je	ddn2
;
; An EGA or VGA at the CGA's ports has no "snow" to avoid (see chk_snow), and
; only their BIOS has this function, which returns BH = 0 if the adapter is
; using those ports (an older BIOS returns with BL unchanged).
;
	mov	ah,VIDEO_ALTSEL
	mov	bl,VALT_EGAINFO
	int	INT_VIDEO
	cmp	bl,VALT_EGAINFO		; is there an EGA or VGA?
	je	ddn4			; no
	test	bh,bh			; at the CGA's ports?
	jnz	ddn4			; no
	or	[adapters],ADAPTER_EGA
ddn4:	pop	bx
;
; Install an INT 09h hardware interrupt handler, which we'll use to detect
; keys added to the BIOS keyboard buffer.
;
	mov	al,INT_HW_KBD
	mov	cx,offset ddvkd_int09
	cli
	call	set_vec			; DX:CX = previous vector
	mov	[kbd_int]._OFF,cx
	mov	[kbd_int]._SEG,dx
	sti
;
; Install an INT 10h services handler to reflect context data into BIOS data.
;
	mov	al,INT_VIDEO
	mov	cx,offset ddvkd_int10
	IF	ENABLE_WINDOWS
	cmp	[one_con],0
	jne	ddn5
	mov	cx,offset ddvkd_vid
	ENDIF
ddn5:	call	set_vec			; DX:CX = previous vector
	mov	[video_int]._OFF,cx
	mov	[video_int]._SEG,dx
;
; Install an INT 29h ("FAST PUTCHAR") handler; I think traditionally DOS
; installed its own handler, but that's really our responsibility, especially
; if we want all INT 29h I/O to go through the "system console" -- which for
; now is nothing more than whichever console was opened first.
;
	mov	al,INT_FASTCON
	mov	cx,offset ddvkd_int29
	call	set_vec
;
; Install an IRQ2 handler (see ddvkd_int0a).
;
	mov	al,INT_HW_IRQ2
	mov	cx,offset ddvkd_int0a
	call	set_vec
	ret
ENDPROC	ddvkd_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_vec
;
; Sets an interrupt vector to a handler of ours.
;
; Inputs:
;	AL = vector #
;	CX = offset of the handler
;
; Outputs:
;	DX:CX = previous vector
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	ddvkd_init (and like it, not resident)
;
DEFPROC	set_vec
	mov	dx,cs
	call	far ptr DDINT_SETVEC
	ret
ENDPROC	set_vec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; init_real
;
; In real mode, a program would draw on the screen even while its console is
; hidden, so gfx_far's functions become far jumps to ours (see gfx_real).
;
; Inputs:
;	DS = CODE
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	ddvkd_init (and like it, not resident)
;
DEFPROC	init_real
	cld
	mov	si,offset DEV:gfx_jmps
	mov	bx,offset DEV:gfx_far	; DS:BX -> gfx_far
	mov	cx,3
inr1:	mov	byte ptr [bx],0EAh	; (JMP FAR)
	inc	bx
	lodsw
	mov	[bx],ax
	mov	[bx+2],cs
	add	bx,4
	loop	inr1
	sub	bx,offset DEV:gfx_far	; BX = gfr0's offset in gfx_seg
	mov	[gfx_ptr],bx
	ret
gfx_jmps	dw	offset DEV:gfx_real,offset DEV:gfx_rrow
		dw	offset DEV:gfx_rmem
ENDPROC	init_real

CODE	ends

	end
