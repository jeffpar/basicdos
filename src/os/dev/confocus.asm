;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Focus
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The rest of the driver's code after con_opt (see convid.asm), which is
; separate only because convid.asm has no symbol space for it: the key traps,
; focus switching, scroll buffers, video buffers and slots, and pages, and
; then the driver's initialization code (ddcon_init), which is where the
; resident code ends.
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
	include	condev.inc
	include	sm.inc

DEV	group	CODE

CODE	segment byte public 'CODE'

	EXTBYTE	<adapters,bios_lock,max_cols,max_rows,req_switch,shown_page>
	EXTBYTE	<mode_hid,vio_ses>
	EXTBYTE	<one_con>
	EXTWORD	<con_place,ct_focus,ct_head,frame_seg,kbd_focus,mode_ctx>
	EXTWORD	<save_seg>
	EXTWORD	<IOCTBL>
	extrn	ddcon_int09:far
	extrn	ddcon_int10:far
	extrn	ddcon_int29:far
	extrn	ddcon_req:far
	EXTNEAR	<draw_border,draw_cursor,free_buf,get_curpos,hide_cursor>
	EXTNEAR	<free_seg,ddcon_none,kbd_update>
	EXTNEAR	<chk_blocked,chk_mem,chk_owner,chk_snow,chk_vpage,con_opt>
	extrn	ddcon_int0a:far
	EXTNEAR	<copy_addr,get_frame,get_place,get_start,get_text>
	EXTNEAR	<mode_switch,restore_screen,show_ctx,show_cursor,show_page>
	EXTNEAR	<slot_addr,unlock_bios,update_biosdata>
	EXTNEAR	<scroll_mark,write_mark,ioctl_offpage>
	EXTNEAR	<ddcon_getchar,ddcon_setkeys>
	EXTLONG	<kbd_int,video_int,wait_ptr>

kbd_tail	dw	0	; BIOS buffer tail before a key (see kbd_scan)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; kbd_scan
;
; If the context with focus has a program with BIOS data of its own (see
; ddcon_setkeys), adds a scan code to the queue there (see KQ_TAIL in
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
;	ddcon_int09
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
; If the context with focus traps keys (see ddcon_traps), and the BIOS has
; just added one of them to its keyboard buffer, removes it from the buffer
; and marks it pending.  A key matches a trap with its scan code and the same
; SHIFT (03h for either one), CTRL, and ALT states.
;
; Inputs:
;	CX = context with focus, if any (and interrupts are off)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX, DI, ES
;
; Called by:
;	ddcon_int09
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	trap_key
	jcxz	tk9
	mov	es,cx
	cmp	es:[CT_NTRAPS],0	; any keys to trap?
	je	tk9			; no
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
	mov	di,offset CT_TRAPS
	mov	cl,es:[CT_NTRAPS]
	mov	ch,0
tk2:	mov	dx,es:[di]
	and	dh,7Fh			; (ignore the pending bit)
	cmp	dx,ax			; a key to trap?
	je	tk3			; yes
	scasw				; (DI += 2)
	loop	tk2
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
; ddcon_traps (IOCTL_TRAPKEYS)
;
; Sets the keys that the context traps (see trap_key), if CX is nonzero, and
; returns the number of one that's pending, if any, which is then no longer
; pending.  Each key is a word, with a scan code (LO) and the states it needs
; (HI: 03h for SHIFT, 04h for CTRL, 08h for ALT), or zero for none; a key that
; is set again stays pending.  The only console has none (see ddcon_init).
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
DEFPROC	ddcon_traps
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
dt8:	jmp	ddcon_none
dt9:	ret
ENDPROC	ddcon_traps

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcon_focus (IOCTL_SETKEYS)
;
; Gives the context the keyboard for CL = SETKEYS_FOCUS (falling into
; set_kbd), and leaves any other IOCTL_SETKEYS to ddcon_setkeys.  The only
; console (see con_opt) always has the keyboard, so ddcon_init points IOCTBL
; at ddcon_setkeys instead.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = IOCTL_SETKEYS bits (see ddcon_setkeys)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear, unless ddcon_setkeys sets it
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddcon_focus
	test	cl,SETKEYS_FOCUS	; giving the context the keyboard?
	jnz	dfc1			; yes
	jmp	ddcon_setkeys
dfc1:	mov	ax,ds
ENDPROC	ddcon_focus			; fall into set_kbd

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
;	close_focus, ddcon_focus, switch_focus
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
; ddcon_open and ddcon_close use switch_to instead, which switches focus to a
; particular context (BX), unless BX is zero.
;
; Inputs:
;	CX = focus context, if any
;	BX = context to switch to, or 0 for the next (switch_to only)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	check_hotkey, close_focus (via switch_to),
;	open_nofocus (via switch_to), unlock_bios (via switch_now)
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
;
; If bios_lock is set, then the switch must be deferred until the lock
; is released.  It may well be that there's no context to switch TO, but
; it's cheaper to defer now and ask questions later.
;
	cmp	[bios_lock],0
	je	switch_now
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	inc	[req_switch]
	pop	ds
	ASSUME	DS:NOTHING
	ret

	DEFLBL	switch_now,near
	sub	bx,bx			; BX = 0 (the next context)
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
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL	; lock the current session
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
sf7:	mov	ah,DOS_UTL_ENDWAIT
	call	far ptr DDINT_UTIL
	jnc	sf7			; (until no more are found)
sf8:	pop	es
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL	; unlock the current session
	call	unlock_bios		; (and any switch requested meanwhile)
	pop	ds
	pop	di
	pop	si
	pop	cx
sf9:	ret
ENDPROC	switch_focus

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
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL	; lock it (and clear carry)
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
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL	; yes, so unlock it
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
;	ddcon_open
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
; The rest of release_mode, for more than one console.  hide_mode enters at
; wake_ctxs, which skips restoring and redrawing the other contexts.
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
;	hide_mode (via wake_ctxs), release_mode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	release_now
	call	set_vio			; (the ports, if lent, come back)
	call	restore_screen		; (if save_screen saved anything)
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
; set_slot
;
; In protected mode, a program draws on a context's video memory through an
; LDT selector that we create for the context (see ddcon_getmode) and decide
; what it maps (CPU_MAP with MEMF_REMAP), which we change only when the
; sessions that use it aren't running (eg, when another context's mode change
; blocks them).  It maps the adapter's video memory, since the context has a
; region (or page) of its own there: in a text mode, only the context's page
; (4K), so that a program's offset 0 is its own page, as it would be on page
; 0, and it can't write on another context's page (unless the context has the
; screen to itself; see mode_ctx), or a virtual page's buffer while that page
; isn't displayed (see swap_page).  In an EGA or VGA's graphics modes, which
; have the screen to themselves, it maps that memory (A0000h), which the 80386
; driver also takes to mean that a V86 machine can use the video ports (see
; CPU_V86).  While another context is blocking it (see chk_blocked), it maps
; the copy of the adapter's memory that save_screen made, so the program keeps
; running; if there's no copy, the selector is not present, so a program that
; loads it waits (see SELID_WAIT), as its output does.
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
;	ddcon_getmode, update_slots
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_slot
	mov	bx,ds:[CT_SLOT]
	test	bx,bx			; does it have a selector?
	jnz	ss0			; yes
	ret
;
; A virtual page's buffer (whose address get_vbuf stored after the page) is
; the context's video memory until the page is displayed (see swap_page),
; even while another context is blocking it, since only the page uses it.
;
ss0:	call	chk_vpage		; is it on a virtual page?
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
	mov	dx,SELID_WAIT
	mov	di,bx			; DX:DI = its wait ID
ss3:	mov	ah,DOS_UTL_ENDWAIT
	call	far ptr DDINT_UTIL	; end each wait for it
	jnc	ss3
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
;	ddcon_close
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
; For ddcon_open: a context that starts a page goes on the first page with no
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
;	ddcon_open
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
; For ddcon_open: advances the adapter's next position: downward, then
; rightward, and then to the top left of the next page.
;
; Inputs:
;	CL,CH = context's columns and rows, DL,DH = its position
;	SI = con_place index
;	DS = CODE
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddcon_open
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	next_place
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
; For ddcon_open, when the new context doesn't have the focus: its cursor is
; hidden, the BIOS data is restored from the context with focus, and the
; focus goes to the new context if it's taking it (see switch_to).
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
;	ddcon_open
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
	mov	bx,ds			; BX = this context
	jmp	switch_to
ENDPROC	open_nofocus

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; close_focus
;
; For ddcon_close: any context that took the focus from the closing context
; takes it back from that context's parent instead (eg, if START made B from
; A and C from B, and B closes first, then C's focus goes back to A), and if
; the closing context has focus, it goes back to the parent, if any (or else
; the next context; see switch_to).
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
;	ddcon_close
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	close_focus
	mov	ax,es:[CT_PARENT]	; AX = this context's parent, if any
	mov	dx,[ct_head]
	push	ds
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
	mov	ax,[ct_focus]		; yes, so give it back
	jmp	set_kbd
cf9:	ret
ENDPROC	close_focus

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; close_sound
;
; For ddcon_close: has the CLOCK driver turn off the closing context's sound,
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
;	ddcon_close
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
;	ddcon_close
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
; ddcon_cells (IOCTL_GETCHAR)
;
; Reads the context's cells in bulk for a row of GETCELLS (see get_cells,
; which follows), and leaves any other IOCTL_GETCHAR to ddcon_getchar.  The
; only console (see con_opt) has no cells to read, so ddcon_init points
; IOCTBL at ddcon_getchar instead.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = col (or for GETCELLS, see get_cells), CH = row or GETCELLS
;	DX = length of the buffer (GETCELLS only)
;	DS = CONSOLE context
;
; Outputs:
;	See ddcon_getchar or get_cells
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddcon_cells
	cmp	ch,GETCELLS		; reading cells in bulk?
	je	get_cells		; yes
	jmp	ddcon_getchar
ENDPROC	ddcon_cells

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_cells (IOCTL_GETCHAR with CH = GETCELLS)
;
; Copies a context's cells to the caller's buffer in bulk (for the session
; manager, which opens the console of a session, eg, "@2"): a CELLS header,
; with the context's dimensions, the rectangle of cells that changed since
; the last call (see mark_dirty), and whether the context has the keyboard
; (see set_kbd), followed by the context's cells, a row of its columns at a
; time, of which only those in the rectangle are copied.  CL = 1 makes the
; rectangle the entire context.  A context using INT 10h passthrough (which
; includes every graphics mode) has no cells.
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_ADDR -> buffer)
;	CL = 0 for the cells that changed, 1 for every cell
;	DX = length of the buffer
;	DS = CONSOLE context
;
; Outputs:
;	If carry clear, DX = cursor position (see CT_CURPOS); carry set if the
;	context has no cells or the buffer is too small for them
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	ddcon_cells
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_cells
	test	ds:[CT_STATUS],CTSTAT_INT10
	jz	gcl1			; the context has cells
gcl0:	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	stc
	ret
gcl1:	mov	ax,ds:[CT_CONDIM]
	add	ax,0101h		; AL = columns, AH = rows
	mov	bl,al
	mov	bh,0
	add	bx,bx			; BX = bytes per row in the buffer
	mul	ah
	add	ax,ax
	add	ax,size CELLS		; AX = bytes the buffer needs
	cmp	ax,dx			; does it have them?
	ja	gcl0			; no
	push	si
	push	bp
	mov	bp,bx			; BP = bytes per row in the buffer
	les	di,es:[di].DDPRW_ADDR	; ES:DI -> buffer
	mov	ax,ds:[CT_CONDIM]
	stosw				; CELLS_DIM
	mov	bx,-1
	sub	dx,dx
	cli				; (see mark_dirty)
	xchg	bx,ds:[CT_DIRTY]	; BX = top left of the changed cells
	xchg	dx,ds:[CT_DIRTY2]	; DX = bottom right (and none now)
	sti
	dec	cl			; every cell?
	jnz	gcl2			; no
	sub	bx,bx
	mov	dx,ax			; yes
;
; After a mode change, the rectangle can extend past the context.
;
gcl2:	cmp	dl,al			; past the last column?
	jbe	gcl3			; no
	mov	dl,al
gcl3:	cmp	dh,ah			; past the last row?
	jbe	gcl4			; no
	mov	dh,ah
gcl4:	mov	ax,bx
	stosw				; CELLS_TL
	mov	ax,dx
	stosw				; CELLS_BR
	mov	ax,ds
	sub	ax,[kbd_focus]
	cmp	ax,1			; does it have the keyboard?
	sbb	ax,ax
	neg	ax			; AX = 1 if so, 0 if not
	stosw				; CELLS_KBD
	sub	dl,bl			; DL = columns - 1
	jb	gcl7			; (no cells changed)
	sub	dh,bh			; DH = rows - 1
	jb	gcl7
	push	dx
	mov	dx,bx
	call	get_curpos		; BX = offset of the top left
	mov	si,bx
	mov	ax,bp
	shr	ax,1			; AX = columns
	mul	dh
	add	al,dl
	adc	ah,0
	add	ax,ax
	add	di,ax			; DI -> its cell in the buffer
	pop	dx
	mov	bl,ds:[CT_COLS].LB	; (the columns of the context's mode)
	mov	bh,0
	add	bx,bx			; BX = bytes per row in the context
	mov	ch,0
gcl5:	mov	cl,dl
	inc	cx			; CX = columns to copy
	push	si
	push	di
	push	ds
	cli				; (see write_curpos)
	add	si,ds:[CT_SCREEN]._OFF
	mov	ds,ds:[CT_SCREEN]._SEG
	rep	movsw
	sti
	pop	ds
	pop	di
	pop	si
	add	si,bx
	add	di,bp
	dec	dh
	jns	gcl5
gcl7:	mov	dx,ds:[CT_CURPOS]	; DX = cursor position
	clc
	pop	bp
	pop	si
	ret
ENDPROC	get_cells

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mark_scr
;
; Adds a rectangle in the screen's rows and columns (eg, from scroll) to the
; rectangle of the context's cells that changed (see mark_dirty), and the
; mark_cell entry adds one cell, in the context's.  The only console (see
; con_opt) has no such rectangle, so ddcon_init skips their calls (see
; scroll_mark and write_mark) instead.
;
; Inputs:
;	CH,CL = row,col of top left (mark_scr only)
;	DH,DL = row,col of bottom right (or of the cell)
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
DEFPROC	mark_scr
	push	cx
	push	dx
	sub	cx,ds:[CT_CONPOS]	; (in the context's rows and columns)
	sub	dx,ds:[CT_CONPOS]
	jmp	short mks1
	DEFLBL	mark_cell,near
	push	cx
	push	dx
	mov	cx,dx			; (one cell)
mks1:	call	mark_dirty
	pop	dx
	pop	cx
	ret
ENDPROC	mark_scr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mark_dirty
;
; Adds a rectangle of the context's cells to the rectangle that changed (see
; get_cells), with interrupts off, since get_cells can empty it at any time
; from another session.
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
;	mark_scr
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
sv3:	xchg	dl,[vio_ses]		; remember to whom (DL = before)
;
; Whoever they were held for can stop waiting (and try again).
;
	mov	dh,0
	mov	di,dx
	mov	dx,SELID_WAIT		; DX:DI = the wait ID for its ports
sv8:	mov	ah,DOS_UTL_ENDWAIT
	call	far ptr DDINT_UTIL	; end each wait for them
	jnc	sv8
sv9:	pop	ds
	ASSUME	DS:NOTHING
	pop	di
	pop	cx
	pop	dx
	ret
ENDPROC	set_vio

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcon_init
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
DEFPROC	ddcon_init,far
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS

	mov	ax,[EQUIP_FLAG]		; AX = EQUIP_FLAG
	mov	dl,[CRT_MODE]
	cmp	[MEMORY_SIZE],64	; more than 64K of memory?
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	shown_page[1],dl	; the mode displayed (see show_page)
	mov	es:[bx].DDPI_END._OFF,offset ddcon_init
	ja	ddn0			; yes
	mov	es:[bx].DDPI_END._OFF,offset con_opt
	inc	[one_con]		; one console only (see con_opt)
	mov	IOCTBL[(IOCTL_SETFONT - (IOCTL_CON - 8)) * 2],offset ddcon_none
	mov	IOCTBL[(IOCTL_TRAPKEYS - (IOCTL_CON-8)) * 2],offset ddcon_none
;
; Nor is there room for what only the Session Manager uses (see mark_scr,
; chk_offpage, ddcon_cells, and ddcon_focus): calls to it are skipped, and
; its IOCTLs go straight to their usual handlers.
;
	mov	word ptr [scroll_mark],01EBh	; (JMP $+3 over the CALL)
	mov	word ptr [write_mark],01EBh
	mov	word ptr [ioctl_offpage],03EBh	; (and the JNC after it)
	mov	IOCTBL[(IOCTL_GETCHAR-(IOCTL_CON-8))*2],offset ddcon_getchar
	mov	IOCTBL[(IOCTL_SETKEYS-(IOCTL_CON-8))*2],offset ddcon_setkeys
ddn0:
	mov	ds:[0].DDH_REQUEST,offset DEV:ddcon_req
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
; reading it back; ddcon_open uses this to reject a context for an absent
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
	mov	cx,offset ddcon_int09
	mov	dx,cs
	cli
	call	far ptr DDINT_SETVEC	; DX:CX = previous vector
	mov	[kbd_int]._OFF,cx
	mov	[kbd_int]._SEG,dx
	sti
;
; Install an INT 10h services handler to reflect context data into BIOS data.
;
	mov	al,INT_VIDEO
	mov	cx,offset ddcon_int10
	mov	dx,cs
	call	far ptr DDINT_SETVEC	; DX:CX = previous vector
	mov	[video_int]._OFF,cx
	mov	[video_int]._SEG,dx
;
; Install an INT 29h ("FAST PUTCHAR") handler; I think traditionally DOS
; installed its own handler, but that's really our responsibility, especially
; if we want all INT 29h I/O to go through the "system console" -- which for
; now is nothing more than whichever console was opened first.
;
	mov	al,INT_FASTCON
	mov	cx,offset ddcon_int29
	mov	dx,cs
	call	far ptr DDINT_SETVEC
;
; Install an IRQ2 handler (see ddcon_int0a).
;
	mov	al,INT_HW_IRQ2
	mov	cx,offset ddcon_int0a
	mov	dx,cs
	call	far ptr DDINT_SETVEC
	ret
ENDPROC	ddcon_init

CODE	ends

	end
