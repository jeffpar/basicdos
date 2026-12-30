;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Keyboard Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The driver's keyboard functions (the keyboard interrupt handler, hotkeys,
; and the key buffers), which are linked after vkdscr.asm.  The updates of a
; program's own BIOS keyboard data (kbd_scan and kbd_now) and the key traps
; (trap_key) are in vkdfocus.asm, after con_opt (see vkdvid.asm), since the
; only console never has any (see ddvkd_setkeys and ddvkd_traps).
;
	BIOSAPI equ 1
	BIOSKEY equ 1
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

	EXTBYTE	<one_con>
	EXTWORD	<kbd_focus>
	EXTLONG	<kbd_int,wait_ptr>
	EXTNEAR	<chk_opt,kbd_now,kbd_scan,set_bios,switch_focus>
	EXTNEAR	<trap_key,wait_sels>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_int09 (keyboard hardware interrupt handler)
;
; When a key appears in the BIOS keyboard buffer, and the context with focus
; has a read request waiting for one, end its wait, so that ddvkd_read reads
; the key.  Otherwise, let it stay in the BIOS buffer.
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
;	ddvkd_init
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_int09,far
	call	far ptr DDINT_ENTER
	jc	i09c

	push	ax
	push	cx
	push	ds
	in	al,60h			; peek at the scan code
	call	chk_opt			; one console only?
	jc	i08			; yes
	call	kbd_scan		; no (see con_opt)
i08:	mov	ah,al			; AH = scan code
	mov	cx,BIOS
	mov	ds,cx
	mov	al,ds:[KB_FLAG]
	and	al,CTL_SHIFT OR ALT_SHIFT	; AL = CTRL and ALT states
;
; The BIOS treats CTRL-NUMLOCK as a pause, spinning until the next key, which
; would stop every session, so we set HOLD_STATE first, since every BIOS
; ignores NUMLOCK while it's set (as it does during a pause); check_hotkey
; clears it and pauses the console with focus instead.
;
	cmp	ax,SCAN_NUM SHL 8 OR CTL_SHIFT	; CTRL-NUMLOCK (without ALT)?
	jne	i08a			; no
	or	ds:[KB_FLAG_1],HOLD_STATE
;
; After notifying DOS of the "CTRL-ALT-DEL" hotkey, we're going to
; clear the CTL_SHIFT flag in order to let the BIOS process the interrupt
; without rebooting the machine.
;
i08a:	cmp	ax,SCAN_DEL SHL 8 OR CTL_SHIFT OR ALT_SHIFT	; CTRL-ALT-DEL?
	jne	i09			; no
	mov	cx,[kbd_focus]		; CX = context
	jcxz	i09
	push	dx
	mov	dx,CHR_CTRLD		; DL = char code, DH = scan code
	mov	ah,DOS_UTL_HOTKEY
	call	far ptr DDINT_UTIL	; notify DOS
	and	ds:[KB_FLAG],NOT CTL_SHIFT
	mov	ds,cx
	ASSERT	STRUCT,ds:[0],CT
	or	ds:[CT_STATUS],CTSTAT_ABORT
	pop	dx
i09:	pop	ds
	pop	cx
	pop	ax
	clc

i09c:	pushf
	call	[kbd_int]
	jnc	i09d			; carry set if DOS isn't ready
	jmp	i09z

i09d:	push	ax
	push	bx
	push	cx
	push	dx
	push	di
	push	ds
	push	es

	mov	cx,[kbd_focus]		; CX = context
	call	chk_opt			; one console only?
	jc	i09d1			; yes
	call	trap_key		; no (see con_opt)
i09d1:	call	check_hotkey		; (which enables interrupts)
	jc	i09e
	xchg	dx,ax			; DL = char code, DH = scan code
	mov	ah,DOS_UTL_HOTKEY
	call	far ptr DDINT_UTIL	; notify DOS

i09e:	mov	ds,cx			; DS = context
	mov	cx,cs:[0].DDH_DATA
	mov	es,cx
	mov	bx,offset wait_ptr	; CX:BX -> ptr
	les	di,es:[bx]		; ES:DI -> packet, if any
	ASSUME	ES:NOTHING

i09f:	cmp	di,-1			; end of chain?
	je	i09w			; yes

	ASSERT	STRUCT,es:[di],DDP

	mov	dx,ds
	cmp	es:[di].DDP_CONTEXT,dx	; packet from console with focus?
	jne	i09i			; no

	cmp	es:[di].DDP_CMD,DDC_READ; READ packet?
	je	i09g			; yes, look for keyboard data
;
; For WRITE packets (which we'll assume this is for now), we need to end the
; wait if the context is no longer paused (ie, if check_hotkey cleared PAUSED).
;
	ASSERT	STRUCT,ds:[0],CT
	test	ds:[CT_STATUS],CTSTAT_PAUSED
	jz	i09h			; yes, we're no longer paused
	jmp	short i09i		; still paused, check next packet

;
; We can't store the key in the request's buffer, which can belong to any
; session's program: with programs at ring 3, every session has its own LDT,
; and the one that's active now may give the buffer's selector other memory.
;
i09g:	call	ddvkd_instat
	test	dx,dx			; is a key waiting?
	jnz	i09h			; yes
	test	ds:[CT_STATUS],CTSTAT_ABORT
	jz	i09i			; no, and no ABORT is pending
	inc	es:[di].DDP_STATUS	; (tell ddvkd_read that there's no key)
;
; Notify DOS that this packet is done waiting.
;
i09h:	and	ds:[CT_STATUS],NOT CTSTAT_INPUT
	mov	dx,es			; DX:DI -> packet (aka "wait ID")
	mov	ah,DOS_UTL_ENDWAIT
	call	far ptr DDINT_UTIL	; end the wait on DX:DI (see int_util)
;
; If carry is set, ENDWAIT failed, because an ABORT or CTRLC interrupted the
; wait (nothing we can do about that).  It can't be because the wait hasn't
; started yet, since pull_kbd leaves interrupts off when it finds no key, and
; they stay off until DOS has recorded the wait (see add_packet).
;
; In any case, proceed with packet removal now.
;
	cli
	mov	ax,es:[di].DDP_PTR._OFF
	mov	dx,es:[di].DDP_PTR._SEG
	mov	es,cx
	mov	es:[bx]._OFF,ax
	mov	es:[bx]._SEG,dx
	or	ds:[CT_STATUS],CTSTAT_ABORT
	jmp	short i09w

i09i:	lea	bx,[di].DDP_PTR		; update prev addr ptr in CX:BX
	mov	cx,es

	les	di,es:[di].DDP_PTR
	jmp	i09f

;
; No context has the keyboard if every console is another device's (eg, with
; only CON=COM1:9600,N,8,1), so then there's no more to do (carry is clear).
;
i09w:	mov	cx,ds
	jcxz	i09x
	ASSERT	STRUCT,ds:[0],CT
	call	kbd_update		; (the keys may have changed)
	test	ds:[CT_STATUS],CTSTAT_ABORT
	jz	i09x
	and	ds:[CT_STATUS],NOT CTSTAT_ABORT
	stc
i09x:
	DEFLBL	key_sels,near
	call	wait_sels		; can we restore ES and DS yet?
	pop	es
	pop	ds
	pop	di
	pop	dx
	pop	cx
	pop	bx
	pop	ax
i09z:	jmp	far ptr DDINT_LEAVE
ENDPROC	ddvkd_int09

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; check_hotkey
;
; Check for key combinations considered "hotkeys" by BASIC-DOS; if a hotkey
; is detected, carry is cleared, indicating that a DOSUTIL HOTKEY notification
; should be issued.
;
; For example, CTRLC and CTRL-BREAK (which reports its own hotkey; see ch1)
; are considered hotkeys, so that DOS functions need not "poll" the console to
; determine if either has been typed.  Ditto for CTRLP, which DOS likes to use
; for turning "printer echo" on and off.
;
; Another advantage to using HOTKEY notifications is the hotkeys don't get
; buried in the input stream; as soon as they're typed, notification occurs.
;
; This function also includes some internal hotkey checks; eg, CTRLS for
; toggling the console's PAUSE state, CTRL-NUMLOCK for setting it, and
; SHIFT-TAB (or BDSYS's HOTKEY setting, if any; see HOT_KEY) for toggling
; focus between consoles; internal hotkeys do not generate system HOTKEY
; notifications.
;
; TODO: CTRLC can still get "buried" in a sense: if you fill up the ROM's
; keyboard buffer, the ROM will never add CTRLC, so it's CTRL_BREAK to the
; rescue again.  One alternative is to maintain our own (per console) buffer
; and always suck the ROM's buffer dry; that's better for session focus, but
; there are ripple effects: for example, we would be forced to simulate at
; least some of the ROM BIOS keyboard services then.  An intermediate hack
; would be to always toss the last key whenever the buffer has reached
; capacity, so that there's always room for one more key....
;
; Inputs:
;	CX = focus context, if any
;	Interrupts disabled
;
; Outputs:
;	If carry clear, AL = hotkey char code, AH = hotkey scan code
;	Interrupts enabled
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	ddvkd_int09
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	check_hotkey
	push	ds
	mov	bx,BIOS
	mov	ds,bx
	ASSUME	DS:BIOS
;
; HOLD_STATE is set if ddvkd_int09 stopped a CTRL-NUMLOCK pause in the BIOS
; (or if this key ended a BIOS pause that began some other way), so we clear
; it before enabling interrupts (otherwise the BIOS would discard the next key
; to end the pause), and pause the console instead (see ch1c).
;
	mov	al,[KB_FLAG_1]
	and	[KB_FLAG_1],NOT HOLD_STATE
	sti
	mov	bx,[BUFFER_TAIL]
	test	al,HOLD_STATE		; was it set?
	mov	ax,SCAN_NUM SHL 8	; AX = CTRL-NUMLOCK
	jnz	ch1a			; yes
	cmp	bx,[BUFFER_HEAD]
	je	ch0a			; BIOS buffer empty
	sub	bx,2			; rewind the tail
	cmp	bx,offset KB_BUFFER
	jae	ch0
	add	bx,size KB_BUFFER
ch0:	mov	ax,[bx]			; AL = char code, AH = scan code
;
; Let's take care of internal hotkeys first (in part because it seems
; unlikely we would want them to affect things like a console's PAUSE state).
;
	cmp	al,[HOT_KEY]		; the HOTKEY setting (zero if none)?
	jne	ch1			; no
	test	al,al			; without one, the key is SHIFT-TAB
	jnz	ch0b			; (which has no character either)
	cmp	ah,SCAN_TAB
	jne	ch1
ch0b:	mov	[BUFFER_TAIL],bx	; update tail, consuming the character
	cmp	[one_con],0		; is there anything to switch to?
	jne	ch0a			; no (see con_opt)
	call	switch_focus
ch0a:	stc				; (no system hotkey)
	pop	ds
	ret
;
; CTRL-BREAK (which the BIOS stores as zero) is reported to DOS as hotkey zero,
; which DOS treats like CTRL-ALT-DEL (see ddvkd_int09): DOS only notices CTRLC
; when a program calls DOS, whereas an ABORT also stops a program that doesn't
; (eg, a BASIC loop with no I/O).  If it was an ABORT, the key is removed from
; the buffer; otherwise (a program has hooked INT 1Bh; see utl_hotkey), it's
; left there for the program, as on PC DOS.
;
ch1:	test	ax,ax			; CTRL-BREAK?
	jnz	ch1a			; no
	xchg	dx,ax			; DL = char code, DH = scan code
	mov	ah,DOS_UTL_HOTKEY
	call	far ptr DDINT_UTIL	; notify DOS
	jc	ch8			; a program's INT 1Bh handles it
	mov	[BUFFER_TAIL],bx	; remove it from the buffer
	jcxz	ch8
	push	ds
	mov	ds,cx
	ASSUME	DS:NOTHING
	or	ds:[CT_STATUS],CTSTAT_ABORT
	pop	ds
	ASSUME	DS:BIOS
	jmp	short ch8		; (DOS has been notified)
;
; In raw keys mode, CTRLC, CTRLS, and CTRLP are just keys (eg, for VI's
; WordStar keys).
;
ch1a:	jcxz	ch1b
	push	ds
	mov	ds,cx
	ASSUME	DS:NOTHING
	test	ds:[CT_STATUS],CTSTAT_RAWKEYS
	pop	ds
	ASSUME	DS:BIOS
	jnz	ch0a			; raw keys mode
;
; CTRLC is reported to DOS and left in the buffer, and that's all; the driver
; doesn't discard any type-ahead or end any pause, since DOS does that
; consistently for every console device (see DDC_INFLUSH and DDC_OUTFLUSH).
;
ch1b:	cmp	al,CHR_CTRLC		; CTRLC?
	je	ch9			; yes, return carry clear
;
; Do PAUSE checks next, because only CTRLS toggles PAUSE, and everything else
; disables it.
;
	jcxz	ch6
	push	ds
	mov	ds,cx
	ASSUME	DS:NOTHING
	ASSERT	STRUCT,ds:[0],CT
;
; This is currently the sole use of CTSTAT_INPUT: to avoid treating CTRLS as
; a pause key if the context is waiting for input.  This makes it possible for
; the CONIO buffered input code to use CTRLS for input control as well.
;
	test	ds:[CT_STATUS],CTSTAT_INPUT
	stc
	jnz	ch3
	cmp	al,CHR_CTRLS		; CTRLS?
	jne	ch1c			; no
	xor	ds:[CT_STATUS],CTSTAT_PAUSED
	jmp	short ch3
;
; CTRL-NUMLOCK always pauses (as the BIOS's pause does, even when repeated),
; and since it's not in the BIOS buffer, carry stays set, so that ch3 doesn't
; consume anything.
;
ch1c:	cmp	ax,SCAN_NUM SHL 8	; CTRL-NUMLOCK?
	jne	ch2			; no (anything else unpauses)
	or	ds:[CT_STATUS],CTSTAT_PAUSED
	stc
	jmp	short ch3
ch2:	test	ds:[CT_STATUS],CTSTAT_PAUSED
	stc
	jz	ch3
	and	ds:[CT_STATUS],NOT CTSTAT_PAUSED
ch3:	pop	ds
	ASSUME	DS:BIOS
	jc	ch6
	mov	[BUFFER_TAIL],bx	; update tail, consuming the character
	jmp	short ch8

ch6:	cmp	al,CHR_CTRLP		; CTRLP?
	je	ch9			; yes, return carry clear

ch8:	stc
ch9:	pop	ds
	ret
ENDPROC	check_hotkey

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pull_kbd
;
; Moves keys from the BIOS keyboard buffer to a READ request's buffer (a
; non-ASCII key as a zero followed by its scan code), until it's satisfied or
; there are no more keys.
;
; Inputs:
;	ES:DI -> DDPRW
;
; Outputs:
;	Carry clear if request satisfied; otherwise, set, with interrupts off
;	(so that ddvkd_read can't miss a key before it waits for one)
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_read
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	pull_kbd
	push	bx
	push	ds
;
; A non-ASCII key (eg, a cursor key) is returned as a zero followed by its
; scan code, as on PC DOS, so the scan code is held in CT_SCAN until then;
; the DOS line editor maps those keys to its editing keys (see read_line).
;
pl1:	mov	ds,es:[di].DDP_CONTEXT
	sub	ax,ax
	xchg	al,ds:[CT_SCAN]
	test	al,al			; pending scan code?
	jnz	pl7			; yes

	mov	bx,BIOS
	mov	ds,bx
	ASSUME	DS:BIOS
	cli
	mov	bx,[BUFFER_HEAD]
	cmp	bx,[BUFFER_TAIL]
	stc
	je	pl9			; BIOS buffer empty
	mov	ax,[bx]			; AL = char code, AH = scan code
	add	bx,2
	cmp	bx,offset KB_BUFFER + size KB_BUFFER
	jne	pl2
	sub	bx,size KB_BUFFER
pl2:	mov	[BUFFER_HEAD],bx
	sti

	test	al,al			; ASCII zero?
	jz	pl4			; yes, must be a special-function key
	cmp	al,0E0h			; ditto for E0h, which future keyboards
	jne	pl7			; may generate....
pl4:	mov	ds,es:[di].DDP_CONTEXT
	mov	ds:[CT_SCAN],ah		; return the scan code next
	mov	al,0

pl7:	lds	bx,es:[di].DDPRW_ADDR	; DS:BX -> next read/write address
	ASSUME	DS:NOTHING
	mov	[bx],al
	IFDEF MAXDEBUG
	test	al,al
	jnz	pl8
	xchg	al,ah
	DPRINTF	<"null character, scan code %#04x\r\n">,ax
	ENDIF
pl8:	inc	bx
	mov	es:[di].DDPRW_ADDR._OFF,bx
	dec	es:[di].DDPRW_LENGTH	; have we satisfied the request yet?
	jnz	pl1			; no
	clc

pl9:	pop	ds
	ASSUME	DS:NOTHING
	pop	bx
	ret
ENDPROC	pull_kbd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_instat (AL = 06h: Input Status)
;
; Returns whether a key is waiting for the context: the rest of a non-ASCII
; key (see pull_kbd), or while the context has focus, a key in the BIOS
; keyboard buffer (eg, so that V86 can tell when a program's wait for a key
; would end, without reading the key).
;
; Inputs:
;	DS = context
;
; Outputs:
;	Carry clear, DX = nonzero if a key is waiting, zero if not
;
; Modifies:
;	AX, DX
;
; Called by:
;	IOCTBL, ddvkd_int09
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_instat
	mov	dl,ds:[CT_SCAN]
	mov	dh,0			; DX = nonzero if a scan code waits
	mov	ax,ds
	xor	ax,[kbd_focus]		; does the context have the keyboard?
	jnz	di9			; no (carry clear)
	push	ds
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	mov	ax,[BUFFER_TAIL]
	sub	ax,[BUFFER_HEAD]	; AX = nonzero if keys are waiting
	pop	ds
	ASSUME	DS:NOTHING
	or	dx,ax			; (carry clear)
di9:	ret
ENDPROC	ddvkd_instat

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_setkeys (IOCTL_SETKEYS)
;
; In raw keys mode, CTRLC, CTRLS, and CTRLP are just keys, rather than hotkeys
; (see check_hotkey); non-ASCII keys (eg, cursor keys) are always returned as
; a zero followed by the key's scan code (see pull_kbd).
;
; A program that runs code with BIOS data of its own (eg, V86.COM's V86
; machine) also sets CL bit 1, with a selector for that code's low memory
; (ie, with its BIOS data at 400h) in DX: until an IOCTL_SETKEYS without bit
; 1, we keep the keyboard data there current (see kbd_update), as the ROM
; does for the BIOS's.  DOS sends one if the program ends without doing so
; (see PSP_RAWKEYS).
;
; Only raw keys mode is needed for the only console (see con_opt), so the
; rest is in set_bios.
;
; CL = SETKEYS_FOCUS changes nothing else, but gives the context the keyboard
; (for the session manager, which keeps the screen; see set_kbd), or with
; the context on the screen, takes it back, and CL = SETKEYS_SWITCH gives it
; the screen, too; ddvkd_focus does those, except for the only console (see
; con_opt), which always has both.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL bit 0 = 1 for raw keys, 0 for normal keys
;	CL bit 1 = 1 for BIOS data to update (DX = selector), 0 for none
;	CL bit 2 = 1 for the keyboard (SETKEYS_FOCUS), and nothing else
;	CL bit 4 = 1 for the screen, too (SETKEYS_SWITCH), and nothing else
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	IOCTBL, ddvkd_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_setkeys
	test	cl,SETKEYS_FOCUS OR SETKEYS_SWITCH
	jnz	dsk6			; it has both already (see ddvkd_focus)
	mov	ds:[CT_SCAN],0
	and	ds:[CT_STATUS],NOT CTSTAT_RAWKEYS
	test	cl,1			; raw keys requested?
	jz	dsk1			; no
	or	ds:[CT_STATUS],CTSTAT_RAWKEYS
dsk1:	test	cl,2			; BIOS data to update?
	jnz	dsk2			; yes
	cmp	ds:[CT_BIOS],0		; no, so were we updating any?
	je	dsk7			; no (and carry is clear)
dsk2:	call	chk_opt			; one console only?
	jc	dsk6			; yes, so there's no set_bios
	jmp	set_bios
dsk6:	clc
dsk7:	ret
ENDPROC	ddvkd_setkeys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; kbd_update
;
; If the context's program has BIOS data of its own (see ddvkd_setkeys),
; copies the BIOS's keyboard data (the shift states and the buffer) to it;
; a context without focus has no keys, so its buffer is empty.  It's called
; whenever that data may have changed: after a keyboard interrupt, a read, a
; flush, and a change of focus.
;
; The only console never has any (see ddvkd_setkeys), so only this test is
; resident, and the rest is in kbd_now.
;
; Inputs:
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	None (the flags are preserved, too)
;
; Called by:
;	ddvkd_inflush, ddvkd_int09, ddvkd_read, set_bios, set_kbd,
;	switch_focus
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	kbd_update
	pushf
	cmp	ds:[CT_BIOS],0		; any BIOS data to update?
	jne	ku1			; yes
	popf
	ret
ku1:	jmp	kbd_now
ENDPROC	kbd_update

CODE	ends

	end
