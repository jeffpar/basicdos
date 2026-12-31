;
; BASIC-DOS Mouse Device Driver
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; MOUSE supports a PS/2 mouse through the BIOS, or a Microsoft-compatible
; serial mouse on any COM port, with a minimal INT 33h interface (functions
; 00h-08h, 0Bh, 10h, and 1Fh), plus one BASIC-DOS function (MOUSE_EVENT) that
; returns queued button events.  The pointer is drawn only in MDA and CGA
; modes (an inverted character cell in text modes 0-3 and 7, and an arrow in
; graphics modes 4-6), and in EGA mode 10h and VGA mode 12h (an arrow, drawn
; a plane at a time; see ptr_update).  If no mouse responds at boot, the
; driver isn't installed (and uses no memory).  A mouse that does respond
; stays off until a program calls INT 33h, and function 1Fh (MOUSE_DISABLE)
; turns it off again (see ddmou_int33).
;
; Like Microsoft's driver, positions are "virtual" coordinates (640x200 in
; every mode except 10h and 12h, which are 640x350 and 640x480), with one
; mickey per horizontal pixel and two per vertical one.
;
; Anything a program draws on top of the pointer is preserved when the
; pointer moves, because only the bits the pointer actually changed (and
; that still have the pointer's values) are restored; see ptr_update.  The
; pointer is also hidden around every INT 10h call that may change the screen
; (eg, scrolls, graphics text output, and mode changes), except for graphics
; text output that doesn't overlap the pointer (see chk_cell).
;
	BIOSAPI equ 1

	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	uart.inc
	include	sm.inc

DEV	group	CODE,DATA

CODE	segment para public 'CODE'

	public	MOUSE
MOUSE	DDH	<offset DEV:ddmou_end+16,,DDATTR_COLON+DDATTR_CHAR,offset ddmou_init,-1,2020204553554F4Dh>

MOUSE_MAXFN	equ	10h	; highest standard function supported

VT_NONE		equ	0	; unsupported video mode (no pointer)
VT_TEXT		equ	1	; text modes 0-3 and 7
VT_CGA2		equ	2	; graphics modes 4 and 5 (2 bits per pixel)
VT_CGA1		equ	3	; graphics mode 6 (1 bit per pixel)
VT_VGA		equ	4	; graphics modes 10h and 12h (1 bit per plane)

QUEUE_MAX	equ	8	; events in queue (must be a power of two)
EVENT_SIZE	equ	6	; event code, buttons, x, and y
ROW_BYTES	equ	3	; video bytes saved per pointer row

	DEFLBL	MOU_TBL,word
	dw	m_reset, m_show, m_hide, m_getpos			; 00-03
	dw	m_setpos, m_btninfo, m_btninfo, m_setx, m_sety		; 04-08
	dw	m_none, m_none, m_mickeys, m_none, m_none, m_none	; 09-0E
	dw	m_none, m_condoff					; 0F-10

;
; The pointer shape, 8 pixels wide, as pairs of bytes: the pixels the pointer
; covers (the outline is black), and the pixels that are white.
;
	DEFLBL	SHAPE,byte
	db	80h,00h, 0C0h,00h, 0E0h,40h, 0F0h,60h	; B......., BB......
	db	0F8h,70h, 0FCh,78h, 0FEh,7Ch, 0FFh,70h	; BWB....., BWWB....
	db	0FCh,58h, 0DEh,0Ch, 9Eh,0Ch, 0Ch,00h	; (etc)
	DEFLBL	SHAPE_END,byte
SHAPE_ROWS	equ	(SHAPE_END - SHAPE) SHR 1
;
; The graphics controller registers that pu_vga changes, and their values:
; enable set/reset (none), data rotate (none, replace), read map select (set
; for each plane), mode (write mode 0, read mode 0), and bit mask (every bit).
;
	DEFLBL	VGA_REGS,byte
	db	1,0, 3,0, 4,0, 5,0, 8,0FFh
VGA_NREGS	equ	($ - VGA_REGS) SHR 1
SAVE_LEN	equ	SHAPE_ROWS * ROW_BYTES
;
; DEFBYTE can't take an expression for its repeat count, so these do.
;
QBUF_LEN	equ	QUEUE_MAX * EVENT_SIZE
MASK_LEN	equ	ROW_BYTES * 2
SBUF_LEN	equ	SAVE_LEN * 2	; size of each half of sav_buf
SBUF2_LEN	equ	SBUF_LEN * 2	; size of sav_buf for one plane
SBUF8_LEN	equ	SBUF2_LEN * 4	; (and for all of a VGA's)

UPD_ERASE	equ	01h	; ptr_update operations
UPD_DRAW	equ	02h

;
; The current position and its limits (each as value, minimum, maximum),
; in the same order as DEF_POS, which m_reset copies them from.  Vertical
; positions are kept in mickeys (two per pixel).
;
	DEFLBL	DEF_POS,word
	dw	320,0,639, 200,0,399
	DEFWORD	cur_x,320
	DEFWORD	min_x,0
	DEFWORD	max_x,639
	DEFWORD	cur_y2,200
	DEFWORD	min_y2,0
	DEFWORD	max_y2,399
;
; Then what m_reset zeroes: the mickeys moved since the last m_mickeys, and
; for each event code (1-4; see add_event), a count, x, and y (m_btninfo).
;
	DEFWORD	mick_x,0
	DEFWORD	mick_y,0
	DEFWORD	btn_info,0,12
MICK_LEN	equ	14		; words that m_reset zeroes

	DEFWORD	old_x,0		; position of the drawn pointer (see get_scr)
	DEFWORD	old_y,0
	DEFWORD	port_base,0	; base port of the mouse's COM port
	DEFWORD	vid_seg,0B800h	; video memory segment
	DEFWORD	vid_rows,200	; screen rows in graphics modes (pixels)
	DEFWORD	old_buf,0	; sav_buf half used by the drawn pointer
	DEFWORD	new_buf,0	; sav_buf half used by the new pointer
	DEFWORD	pd_y,0		; pu_draw's screen row
	DEFWORD	pd_r,0		; pu_draw's pointer row
	DEFWORD	pd_c0,0		; pu_draw's 1st byte relative to old_xb
;
; The drawn (old) pointer's location, followed by the new pointer's location,
; in the same order (see ptr_update).
;
	DEFWORD	old_xb,0	; byte offset of the pointer within a row
	DEFWORD	old_n,0		; bytes per row on the screen
	DEFWORD	old_rows,0	; rows on the screen
	DEFWORD	old_addr,0,SHAPE_ROWS
	DEFWORD	new_xb,0
	DEFWORD	new_n,0
	DEFWORD	new_rows,0
	DEFWORD	new_addr,0,SHAPE_ROWS
	DEFPTR	int10_ptr	; original INT 10h handler
	DEFBYTE	hidden,-1	; zero if the pointer is visible
	DEFBYTE	drawn,0		; non-zero if the pointer is on the screen
	DEFBYTE	vid_type,VT_NONE
	DEFBYTE	vid_shift,3	; text column width (as a shift count)
	DEFBYTE	pr_sh,0		; pixel shift within the pointer's 1st byte
	DEFBYTE	upd_ops,0	; UPD_* operations (see ptr_update)
	DEFBYTE	buttons,0	; button state (bit 0 left, bit 1 right)
	DEFBYTE	ps2_on,0	; 1 if the PS/2 mouse is enabled
	DEFBYTE	pkt_cnt,0	; bytes of the current packet received
	DEFBYTE	pkt_b1,0	; 1st byte of the current packet
	DEFBYTE	pkt_b2,0	; 2nd byte of the current packet
	DEFBYTE	q_head,0	; next event to remove
	DEFBYTE	q_tail,0	; next event to add
	DEFBYTE	q_buf,0,QBUF_LEN
	DEFBYTE	row_mask,0,MASK_LEN
	DEFBYTE	ers_buf,0,SAVE_LEN

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddmou_req
;
; Driver request.  There are no driver commands (other than INIT); see
; INT 33h instead.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	DDP_STATUS updated
;
; Modifies:
;	None
;
; Called by:
;	ddmou_init (sets DDH_REQUEST)
;
        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddmou_req,far
	mov	es:[bx].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	ret
ENDPROC	ddmou_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddmou_int33 (INT 33h mouse services)
;
; Every function preserves all registers other than its outputs.  Every call
; also powers the mouse on (ddmou_init leaves it off), except MOUSE_DISABLE
; (function 1Fh), which powers it off, so the mouse reports nothing (and in
; PCjs, doesn't capture the browser's pointer) unless a program is using it.
; Powering a serial mouse on resets it, so it sends an "M", which ddmou_irq
; treats as an incomplete packet.  A PS/2 mouse is enabled or disabled only
; when that changes (see ps2_on), because the BIOS function is slow, and it
; discards any movement (and partial packet) that the mouse hasn't reported.
; Unlike Microsoft's, MOUSE_DISABLE returns only AX (1Fh), since this driver
; can't be removed, and it doesn't hide the pointer.
;
; Inputs:
;	AX = function (see MOU_TBL and MOUSE_EVENT)
;
; Outputs:
;	Varies
;
; Modifies:
;	None (other than the function's outputs)
;
; Called by:
;	INT 33h (from programs), ddmou_init (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddmou_int33,far
	sti
	cld
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	push	ax
	push	dx
	push	bx
	mov	dx,[port_base]
	test	dx,dx			; a serial mouse?
	jz	mi0			; no, use the PS/2 BIOS
	add	dx,REG_MCR
	cmp	ax,MOUSE_DISABLE	; disabling the mouse?
	mov	al,MCR_DTR OR MCR_RTS OR MCR_OUT2
	jne	mi1			; no, so power it on
	mov	al,MCR_OUT2		; yes, so power it off
mi1:	out	dx,al
	jmp	short mi2
mi0:	mov	bh,1			; enable the PS/2 mouse
	cmp	ax,MOUSE_DISABLE	; unless it's being disabled
	jne	mi0a
	dec	bh
mi0a:	cmp	bh,[ps2_on]		; is it already?
	je	mi2			; yes
	mov	[ps2_on],bh
	mov	ax,CAS_MOUSE_ENABLE
	int	INT_CASSETTE
mi2:	pop	bx
	pop	dx
	pop	ax
	cmp	ax,MOUSE_EVENT
	je	m_event
	cmp	ax,MOUSE_MAXFN
	ja	mi9
	push	si
	mov	si,ax
	add	si,si
	call	MOU_TBL[si]
	pop	si
mi9:	pop	ds
	iret
;
; MOUSE_EVENT: if BX is zero, remove the next button event from the queue,
; and return its code in AX (1 = left button pressed, 2 = left released,
; 3 = right pressed, 4 = right released), with BX = the buttons, and CX, DX
; = the position at the time of the event; if there are no events (or BX is
; non-zero), AX is zero and BX, CX, and DX are the current values.
;
; Unlike the other functions, the position is returned in screen units:
; pixels in graphics modes, or a column and row (starting at 1) in text modes.
;
m_event:
	push	si
	cli
	mov	si,bx			; SI = request
	mov	bl,[buttons]
	mov	bh,0
	sub	ax,ax			; AX = zero (no event)
	mov	cx,[cur_x]
	mov	dx,[cur_y2]
	shr	dx,1
	test	si,si			; event requested?
	jnz	me8			; no
	mov	al,[q_head]
	cmp	al,[q_tail]		; any events?
	je	me7			; no
	mov	ah,EVENT_SIZE
	mul	ah
	xchg	si,ax
	add	si,offset q_buf		; SI -> event
	lodsw
	mov	bl,ah			; BX = buttons
	mov	ah,0			; AX = event code
	mov	cx,[si]
	mov	dx,[si+2]		; CX, DX = position
	inc	[q_head]
	and	[q_head],QUEUE_MAX-1
	jmp	short me8
me7:	mov	al,0
me8:	sti
	call	get_scr			; convert CX, DX to screen units
	cmp	[vid_type],VT_TEXT
	jne	me9
	inc	cx			; text columns and rows start at 1
	inc	dx
me9:	pop	si
	jmp	mi9
ENDPROC	ddmou_int33

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_reset (function 00h)
;
; Hides the pointer, centers it, resets the limits and the counts (see
; m_btninfo and m_mickeys), empties the event queue, and determines the
; video mode, whose rows set the vertical limit (and center).  Its m_none
; entry (for the unsupported functions in MOU_TBL) just returns.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	AX = -1 (mouse installed), BX = 2 (number of buttons)
;
; Modifies:
;	AX, BX
;
; Called by:
;	MOU_TBL (also via m_none)
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	m_reset
	push	cx
	push	si
	push	di
	push	es
	pushf
	cli
	mov	[hidden],0		; ptr_hide will make this -1
	call	ptr_hide
	push	ds
	pop	es
	mov	si,offset DEF_POS
	mov	di,offset cur_x
	mov	cx,6
	rep	movsw			; (DI -> mick_x now)
	mov	cl,MICK_LEN
	sub	ax,ax
	rep	stosw
	mov	al,[q_tail]
	mov	[q_head],al
	popf
	call	get_mode
	mov	ax,[vid_rows]
	mov	[cur_y2],ax		; (two mickeys per row)
	add	ax,ax
	dec	ax
	mov	[max_y2],ax
	pop	es
	pop	di
	pop	si
	pop	cx
	mov	ax,-1
	mov	bx,2
	DEFLBL	m_none,near
	ret
ENDPROC	m_reset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_show (function 01h)
;
; Shows the pointer.  As with Microsoft's driver, every m_hide must be
; matched by an m_show before the pointer will be visible again (and
; redundant m_shows are ignored).  The video mode is determined again
; whenever the pointer becomes visible, so a program should hide the pointer
; before changing modes.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	MOU_TBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	m_show
	stc
	jmp	ptr_show
ENDPROC	m_show

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_hide (function 02h)
;
; Hides the pointer; every m_hide must be matched by an m_show (see m_show).
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	MOU_TBL
;
DEFPROC	m_hide
	jmp	ptr_hide
ENDPROC	m_hide

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_condoff (function 10h)
;
; Like Microsoft's "conditional off", this hides the pointer if it overlaps
; the specified area, and like m_hide, it must be matched by an m_show.  If
; the pointer doesn't overlap the area, it stays on the screen (and m_show
; moves it, if necessary), but it's marked hidden in the meantime, so that it
; can't move into the area.  Unlike Microsoft's driver, it doesn't hide the
; pointer if it moves into the area later (it can't, until m_show).
;
; Inputs:
;	CX, DX = upper left x, y
;	SI, DI = lower right x, y (SI is on the stack; see ddmou_int33)
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	MOU_TBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	m_condoff
	push	bp
	mov	bp,sp
	push	cx
	push	dx
	push	si
	push	di
	mov	si,[bp+4]		; SI = caller's SI
	pushf
	cli
	call	chk_rect		; does the area overlap the pointer?
	jc	mco2			; yes
	cmp	[hidden],0		; no, so if the pointer is visible,
	jne	mco1
	dec	[hidden]		; mark it hidden (but leave it drawn)
mco1:	popf
	jmp	short mco9
mco2:	popf
	cmp	[hidden],0		; is the pointer visible?
	jne	mco3			; no
	call	ptr_hide		; yes, so hide it
	jmp	short mco9
mco3:	call	ptr_clear		; erase it, if it's still drawn
mco9:	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bp
	ret
ENDPROC	m_condoff

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_rect
;
; Checks whether an area overlaps the drawn pointer, in a graphics mode.
;
; Inputs:
;	CX, DX = upper left x, y (virtual)
;	SI, DI = lower right x, y (virtual)
;
; Outputs:
;	Carry clear if no overlap, set if overlap (or not a graphics mode)
;
; Modifies:
;	CX, DX, SI, DI
;
; Called by:
;	ddmou_int10, m_condoff
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	chk_rect
	cmp	[vid_type],VT_CGA2	; graphics mode?
	jb	cr8			; no
	cmp	[drawn],0		; is the pointer drawn?
	je	cr9			; no (carry is clear)
	push	ax
	call	get_scr			; CX, DX = upper left (screen)
	xchg	cx,si
	xchg	dx,di
	call	get_scr			; CX, DX = lower right (screen)
	mov	ax,[old_x]
	cmp	cx,ax			; is the area left of the pointer?
	jl	cr7			; yes
	add	ax,7
	cmp	si,ax			; is it right of the pointer?
	jg	cr7			; yes
	mov	ax,[old_y]
	cmp	dx,ax			; is it above the pointer?
	jl	cr7			; yes
	add	ax,SHAPE_ROWS - 1
	cmp	di,ax			; is it below the pointer?
	jg	cr7			; yes
	stc
	jmp	short cr7a
cr7:	clc
cr7a:	pop	ax
	ret
cr8:	stc
cr9:	ret
ENDPROC	chk_rect

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_getpos (function 03h)
;
; Returns the buttons and the current position.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	BX = buttons (bit 0 left, bit 1 right)
;	CX = x, DX = y (virtual coordinates)
;
; Modifies:
;	BX, CX, DX
;
; Called by:
;	MOU_TBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	m_getpos
	mov	bl,[buttons]
	mov	bh,0
	mov	cx,[cur_x]
	mov	dx,[cur_y2]
	shr	dx,1
	ret
ENDPROC	m_getpos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_btninfo (functions 05h and 06h)
;
; Returns the buttons, and for button BX (0 = left, 1 = right), the number of
; times it's been pressed (05h) or released (06h) since the last call (or
; m_reset), and the position at the last one, and zeroes that number.
;
; Inputs:
;	AX = function, BX = button
;	DS = CS
;
; Outputs:
;	AX = buttons, BX = count, CX = x, DX = y (virtual coordinates)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	MOU_TBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	m_btninfo
	and	bx,1
	shl	bx,1
	sub	al,5			; AL = 0 (pressed) or 1 (released)
	add	al,bl			; AL = the event code - 1
	mov	ah,6
	mul	ah
	xchg	bx,ax			; BX -> the code's btn_info entry
	sub	ax,ax
	cli
	xchg	ax,[btn_info+bx]	; AX = its count (and zero it)
	mov	cx,[btn_info+bx+2]
	mov	dx,[btn_info+bx+4]
	sti
	xchg	bx,ax			; BX = the count
	mov	al,[buttons]
	mov	ah,0
	ret
ENDPROC	m_btninfo

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_setpos (function 04h)
;
; Sets the current position, and moves the pointer (within the limits).
;
; Inputs:
;	CX = x, DX = y (virtual coordinates)
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	MOU_TBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	m_setpos
	mov	[cur_x],cx
	push	dx
	shl	dx,1
	mov	[cur_y2],dx
	pop	dx
	jmp	ptr_move
ENDPROC	m_setpos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_setx (function 07h)
;
; Sets the horizontal limits, and moves the pointer within them (using
; m_sety's code).
;
; Inputs:
;	CX = minimum, DX = maximum (in either order)
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	MOU_TBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	m_setx
	push	cx
	push	dx
	push	si
	mov	si,offset min_x
	jmp	short msr
ENDPROC	m_setx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_sety (function 08h)
;
; Sets the vertical limits (in mickeys, including the 2nd mickey of the
; maximum), and moves the pointer within them.
;
; Inputs:
;	CX = minimum, DX = maximum (in either order)
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	m_setx (via msr), MOU_TBL
;
DEFPROC	m_sety
	push	cx
	push	dx
	push	si
	mov	si,offset min_y2
	shl	cx,1
	shl	dx,1
msr:	cmp	cx,dx
	jle	msr1
	xchg	cx,dx
msr1:	mov	[si],cx
	cmp	si,offset min_y2	; vertical limits?
	jne	msr2			; no
	inc	dx			; yes, include the 2nd mickey
msr2:	mov	[si+2],dx
	pop	si
	pop	dx
	pop	cx
	jmp	ptr_move
ENDPROC	m_sety

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; m_mickeys (function 0Bh)
;
; Returns the mickeys that the mouse has moved since the last call (or
; m_reset), and zeroes them.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	CX = horizontal mickeys, DX = vertical mickeys
;
; Modifies:
;	CX, DX
;
; Called by:
;	MOU_TBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	m_mickeys
	sub	cx,cx
	sub	dx,dx
	xchg	cx,[mick_x]
	xchg	dx,[mick_y]
	ret
ENDPROC	m_mickeys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddmou_int10 (BIOS video services)
;
; If the pointer is visible (or still drawn), hide it around any INT 10h
; function that may change the screen; ie, anything other than 01h-03h
; (cursor functions) and 0Fh (get mode).  After a mode change (function
; 00h), the mode is determined again before the pointer is redrawn.
;
; Hiding and redrawing the pointer in a graphics mode is slow, so character
; writes (functions 09h and 0Ah) that don't overlap the pointer leave it on
; the screen; it's only marked hidden during the call (so that it can't move
; onto the characters being written), and then it's moved, if necessary.  So
; does the VKD driver's drawing in a window (see VIDEO_WINDOW).
;
; Inputs:
;	AH = function (and the function's other inputs)
;
; Outputs:
;	Those of the original INT 10h handler (int10_ptr)
;
; Modifies:
;	Whatever the original INT 10h handler modifies
;
; Called by:
;	INT 10h (from programs and drivers), ddmou_init (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddmou_int10,far
	cmp	[hidden],0		; is the pointer visible?
	je	i10v			; yes
	cmp	[drawn],0		; is it still drawn (see m_condoff)?
	je	i10x			; no
i10v:	cmp	ah,0Fh
	je	i10x
	test	ah,ah
	jz	i10a
	cmp	ah,3
	jbe	i10x
	cmp	ah,9			; character write?
	jb	i10a			; no
	cmp	ah,0Ah
	ja	i10w			; no
	call	chk_cell		; does it overlap the pointer?
	jnc	i10c			; no
i10a:	push	ax			; save the function
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	call	ptr_hide
	pop	ds
	ASSUME	DS:NOTHING
	pushf
	call	[int10_ptr]
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	push	bp
	mov	bp,sp
	cmp	byte ptr [bp+5],1	; carry set if function was 00h
	pop	bp
	call	ptr_show
	pop	ds
	ASSUME	DS:NOTHING
	add	sp,2
	iret
i10c:	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	dec	[hidden]		; leave the pointer alone
	pop	ds
	ASSUME	DS:NOTHING
	pushf
	call	[int10_ptr]
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	inc	[hidden]
	call	ptr_move		; and then move it, if necessary
	pop	ds
	ASSUME	DS:NOTHING
	iret
i10w:	cmp	ah,VIDEO_WINDOW		; drawing in a window?
	jne	i10a			; no
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	call	chk_rect		; does it overlap the pointer?
	pop	ds
	ASSUME	DS:NOTHING
	jnc	i10c			; no
	jmp	i10a
i10x:	jmp	[int10_ptr]
ENDPROC	ddmou_int10

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_cell
;
; Checks whether the characters that INT 10h function 09h or 0Ah will write
; (CX of them, at the page 0 cursor position) overlap the drawn pointer, in a
; CGA graphics mode, where each character cell is 8x8 pixels (mode 12h's
; cells are taller, so they're always treated as overlapping).
;
; Inputs:
;	CX = character count
;
; Outputs:
;	Carry clear if no overlap, set if overlap (or not a graphics mode)
;
; Modifies:
;	None
;
; Called by:
;	ddmou_int10
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_cell
	cmp	[vid_type],VT_CGA2	; graphics mode?
	jb	cc8			; no
	cmp	[vid_type],VT_VGA	; with 8x8 cells?
	je	cc8			; no
	cmp	[drawn],0		; is the pointer drawn?
	je	cc9			; no (carry is clear)
	push	ax
	push	dx
	push	ds
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	mov	dx,[CURSOR_POSN]	; DL = column, DH = row
	pop	ds
	ASSUME	DS:NOTHING
	mov	ax,[old_y]
	call	cc_cell
	cmp	dh,al			; above the pointer's top row?
	jb	cc7			; yes
	mov	ax,[old_y]
	add	ax,SHAPE_ROWS - 1
	call	cc_cell
	cmp	dh,al			; below the pointer's bottom row?
	ja	cc7			; yes
	mov	ax,[old_x]
	add	ax,7
	call	cc_cell
	cmp	dl,al			; right of the pointer's last column?
	ja	cc7			; yes
	mov	ax,[old_x]
	call	cc_cell
	mov	dh,0
	add	dx,cx			; DX = column after the last character
	cmp	dx,ax			; left of the pointer's first column?
	jbe	cc7			; yes
	stc
	jmp	short cc7a
cc7:	clc
cc7a:	pop	dx
	pop	ax
	ret
cc8:	stc
cc9:	ret
cc_cell:
	shr	ax,1			; convert pixels to cells
	shr	ax,1
	shr	ax,1
	ret
ENDPROC	chk_cell

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddmou_irq (serial mouse hardware interrupt handler)
;
; Collects each packet from the mouse, adds its deltas to the position,
; moves the pointer, and queues an event for each button that changed.
; Each packet is 3 bytes, where only the 1st byte has bit 6 set:
;
;	byte 1:	0 1 L R Y7 Y6 X7 X6
;	byte 2:	0 0 X5 X4 X3 X2 X1 X0
;	byte 3:	0 0 Y5 Y4 Y3 Y2 Y1 Y0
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
;	ddmou_init (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddmou_irq,far
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	push	ds
	push	es
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	es,cs:[0].DDH_DATA
	cld
	mov	dx,[port_base]
	in	al,dx			; read the RBR
	test	al,40h			; 1st byte of a packet?
	jz	irq1			; no
	mov	[pkt_b1],al
	mov	[pkt_cnt],1
	jmp	irq8
irq1:	cmp	[pkt_cnt],1		; is this the 2nd byte?
	jne	irq2			; no
	mov	[pkt_b2],al
	inc	[pkt_cnt]
	jmp	short irq8
irq2:	cmp	[pkt_cnt],2		; is this the 3rd byte?
	jne	irq8			; no (we're out of sync)
	mov	[pkt_cnt],0
	mov	bl,[pkt_b1]
	mov	ah,bl
	mov	cl,4
	shl	ah,cl
	and	ah,0C0h
	or	al,ah
	cbw
	xchg	dx,ax			; DX = y delta
	mov	al,bl
	mov	cl,6
	shl	al,cl
	or	al,[pkt_b2]
	cbw				; AX = x delta
	sub	cx,cx			; CL = button state
	test	bl,20h			; left button down?
	jz	irq3			; no
	inc	cx
irq3:	test	bl,10h			; right button down?
	jz	irq4			; no
	or	cl,2
irq4:	mov	bl,cl
	call	mouse_packet
irq8:	mov	al,20h			; EOI the interrupt
	out	20h,al
	pop	es
	pop	ds
	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	iret
ENDPROC	ddmou_irq

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddmou_com
;
; Fails every request to the COM driver of a serial mouse's port, starting
; with any open.  Otherwise, an open that programs the port (eg, for a
; "CON=COM1:9600,N,8,1" console) would enable interrupts that ddmou_irq
; doesn't service, and which then never stop.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	DDP_STATUS = error (see dev_request)
;
; Modifies:
;	None
;
; Called by:
;	ddcom_req (through ddcom_cmdp, which claim_port sets)
;
DEFPROC	ddmou_com,far
	mov	es:[bx].DDP_STATUS,DDSTAT_ERROR OR ERR_SHARE
	ret
ENDPROC	ddmou_com

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddmou_ps2 (PS/2 BIOS packet handler)
;
; Receives the three bytes of a PS/2 packet from the BIOS.  Its x and y
; sign bits are separate from the data bytes, and positive PS/2 y movement
; is upward, so y is negated for the driver's downward-positive coordinates.
;
; Inputs:
;	Stacked AX = status, BX = x, CX = y, DX = zero
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	The BIOS's IRQ12 handler (installed by ddmou_init)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddmou_ps2,far
	push	bp
	mov	bp,sp
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	es,cs:[0].DDH_DATA
	cld
	mov	bl,byte ptr [bp+12]	; BL = packet status
	sub	ax,ax
	mov	al,byte ptr [bp+10]	; AX = unsigned x byte
	test	bl,10h			; negative x?
	jz	ps1
	dec	ah			; yes, extend its separate sign
ps1:	sub	dx,dx
	mov	dl,byte ptr [bp+8]	; DX = unsigned y byte
	test	bl,20h			; negative y?
	jz	ps2
	dec	dh			; yes, extend its separate sign
ps2:	neg	dx			; make downward movement positive
	and	bl,3			; BL = button state
	call	mouse_packet
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	pop	bp
	ret
ENDPROC	ddmou_ps2

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mouse_packet
;
; Adds a mouse packet's deltas to the position, moves the pointer, and queues
; an event for each button that changed.
;
; Inputs:
;	AX = x delta, DX = y delta, BL = buttons
;	DS = ES = CS
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	ddmou_irq, ddmou_ps2
;
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:NOTHING
DEFPROC	mouse_packet
	add	[cur_x],ax
	add	[mick_x],ax
	add	[cur_y2],dx
	add	[mick_y],dx
	push	bx
	call	do_move			; clamp the position, move the pointer
	mov	es,cs:[0].DDH_DATA
	pop	bx
	mov	al,bl
	xchg	[buttons],al
	xor	al,[buttons]		; AL = buttons that changed
	mov	ah,[buttons]		; AH = new button state
	mov	cl,1			; CL = event code for 1st button
mp1:	shr	al,1			; did this button change?
	jnc	mp3			; no
	push	ax
	mov	al,cl
	test	ah,1			; is it down now?
	jnz	mp2			; yes
	inc	ax			; no, so it's a release event
mp2:	call	add_event
	pop	ax
mp3:	shr	ah,1
	add	cl,2
	cmp	cl,5
	jb	mp1
	ret
ENDPROC	mouse_packet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; add_event
;
; Counts an event and records its position (for m_btninfo), and adds it
; (with the current buttons and position) to the queue, unless the queue is
; full.
;
; Inputs:
;	AL = event code
;	DS = ES = CS
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX, DI
;
; Called by:
;	mouse_packet
;
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:NOTHING
DEFPROC	add_event
	push	ax
	dec	ax
	mov	ah,6
	mul	ah
	xchg	di,ax			; DI -> the event's btn_info entry
	inc	[btn_info+di]		; count it
	mov	ax,[cur_x]
	mov	[btn_info+di+2],ax	; and record its position
	mov	ax,[cur_y2]
	shr	ax,1
	mov	[btn_info+di+4],ax
	pop	ax
	mov	dl,[q_tail]
	mov	dh,dl
	inc	dh
	and	dh,QUEUE_MAX-1
	cmp	dh,[q_head]		; is the queue full?
	je	ae9			; yes
	push	ax
	mov	al,EVENT_SIZE
	mul	dl
	add	ax,offset q_buf
	xchg	di,ax			; DI -> event
	pop	ax
	mov	ah,[buttons]
	stosw				; store the code and buttons
	mov	ax,[cur_x]
	stosw
	mov	ax,[cur_y2]
	shr	ax,1
	stosw
	mov	[q_tail],dh
ae9:	ret
ENDPROC	add_event

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ptr_hide
;
; Decrements the hidden count and erases the pointer, by calling do_hide
; with interrupts disabled.  Like ptr_show, ptr_clear, and ptr_move, this
; preserves all registers (and the interrupt flag).
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddmou_int10, m_condoff, m_hide, m_reset
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ptr_hide
	push	si
	mov	si,offset do_hide
	jmp	short ptr_call
ENDPROC	ptr_hide

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ptr_show
;
; Shows the pointer (if the hidden count reaches zero), by calling do_show
; with interrupts disabled; preserves all registers (and the interrupt flag).
;
; Inputs:
;	DS = CS
;	Carry set to determine the mode if the pointer appears
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddmou_int10, m_show
;
DEFPROC	ptr_show
	push	si
	mov	si,offset do_show
	jmp	short ptr_call
ENDPROC	ptr_show

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ptr_clear
;
; Erases the pointer (if it's drawn) without changing the hidden count, by
; calling do_erase with interrupts disabled; preserves all registers (and
; the interrupt flag).
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	m_condoff
;
DEFPROC	ptr_clear
	push	si
	mov	si,offset do_erase
	jmp	short ptr_call
ENDPROC	ptr_clear

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ptr_move
;
; Clamps the position and moves the pointer, by calling do_move with
; interrupts disabled; preserves all registers (and the interrupt flag).
; Its ptr_call entry (with SI pushed, and SI -> the function to call) is
; shared by ptr_hide, ptr_show, and ptr_clear.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddmou_int10, m_setpos, m_sety, ptr_clear (via ptr_call),
;	ptr_hide (via ptr_call), ptr_show (via ptr_call)
;
DEFPROC	ptr_move
	push	si
	mov	si,offset do_move
	DEFLBL	ptr_call,near
	push	ax
	push	bx
	push	cx
	push	dx
	push	di
	push	bp
	push	es
	pushf
	cld
	call	si
	popf
	pop	es
	pop	bp
	pop	di
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	pop	si
	ret
ENDPROC	ptr_move

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_hide
;
; Disables interrupts, decrements the hidden count, and erases the pointer
; (if it's drawn).  Its do_erase entry erases the pointer without changing
; the hidden count.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, SI, DI, BP, ES
;
; Called by:
;	ptr_clear (via do_erase, through ptr_call), ptr_hide (through ptr_call)
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	do_hide
	cli
	dec	[hidden]
	DEFLBL	do_erase,near
	cli
	jmp	short ptr_erase
ENDPROC	do_hide

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_show
;
; Increments the hidden count (unless the pointer is already visible), and
; if that makes it visible, disables interrupts and draws the pointer (or
; moves it, if it's still drawn).
;
; Inputs:
;	DS = CS
;	Carry set to determine the mode if the pointer appears
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	do_move (shares ds9), ptr_show (through ptr_call)
;
DEFPROC	do_show
	jnc	ds1
	cmp	[hidden],-1		; will the pointer appear?
	jne	ds1			; no
	call	get_mode		; yes, so determine the mode
ds1:	cli
	cmp	[hidden],0		; already visible?
	je	ds9			; yes
	inc	[hidden]
	jz	do_move			; draw it (or move it, if still drawn)
ds9:	ret
ENDPROC	do_show

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_move
;
; Disables interrupts, clamps the current position to its limits, and if
; the pointer is visible, draws it, or moves it if its position changed.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	ddmou_irq, do_show (jumps to it), ptr_move (through ptr_call)
;
DEFPROC	do_move
	cli
	mov	si,offset cur_x
	call	clamp
	mov	si,offset cur_y2
	call	clamp
	cmp	[hidden],0		; is the pointer visible?
	jne	ds9			; no
	cmp	[drawn],0		; is it drawn?
	je	ptr_draw		; no
	call	get_pos			; CX, DX = new position
	cmp	cx,[old_x]
	jne	dm1
	cmp	dx,[old_y]
	je	ds9			; the pointer hasn't moved
dm1:	mov	al,UPD_ERASE OR UPD_DRAW
	jmp	short ptr_update
ENDPROC	do_move

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ptr_draw
;
; Draws the pointer at the current position, unless the video mode is
; unsupported.
;
; Inputs:
;	DS = CS (and interrupts disabled)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	do_move
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ptr_draw
	cmp	[vid_type],VT_NONE
	je	pe9
	call	get_pos
	mov	al,UPD_DRAW
	jmp	short ptr_update
ENDPROC	ptr_draw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ptr_erase
;
; Erases the pointer, if it's drawn.
;
; Inputs:
;	DS = CS (and interrupts disabled)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, SI, DI, BP, ES
;
; Called by:
;	do_hide, ptr_draw (shares pe9)
;
DEFPROC	ptr_erase
	cmp	[drawn],0		; is the pointer drawn?
	je	pe9			; no
	mov	al,UPD_ERASE
	jmp	short ptr_update
pe9:	ret
ENDPROC	ptr_erase

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ptr_update
;
; Erases the pointer, draws it, or both (ie, moves it).  Drawing saves each
; video byte the pointer overlaps (S) and the byte it drew (D) in one half of
; sav_buf, and erasing restores only the bits that the pointer changed and
; that still have the pointer's values (ie, it leaves alone anything drawn on
; top of the pointer).
;
; To move the pointer smoothly (ie, so that the screen is never caught with
; the pointer missing or partly drawn), all the new video bytes are computed
; first, without touching the screen: the old pointer's restored bytes go in
; ers_buf, and the new pointer's bytes (which may overlap the old pointer, in
; which case they're computed from ers_buf, and ers_buf is updated to match)
; go in the other half of sav_buf.  Then they're all copied to the screen at
; once (see pu_blit), new pointer first.
;
; Inputs:
;	AL = UPD_ERASE and/or UPD_DRAW
;	CX, DX = new position, if UPD_DRAW (see get_scr)
;	DS = CS (and interrupts disabled)
;
; Outputs:
;	drawn updated (and if UPD_DRAW, old_x, old_y, old_buf, and old_xb
;	through old_addr = the new pointer's), unless the VGA isn't showing
;	the screen (see pu_vga)
;
; Modifies:
;	AX, BX, CX, SI, DI, BP, ES
;
; Called by:
;	do_move, ptr_draw, ptr_erase
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ptr_update
	push	cx
	push	dx
	mov	[upd_ops],al
	mov	es,[vid_seg]
	mov	si,offset sav_buf
	cmp	[old_buf],si		; is the old pointer in the 1st half?
	jne	pu0			; no
	add	si,SBUF_LEN		; yes, so use the 2nd half
pu0:	mov	[new_buf],si
	cmp	[vid_type],VT_TEXT
	jne	pu2
;
; In text modes, the pointer is a single character cell.
;
	test	al,UPD_ERASE
	jz	pu1
	mov	cx,[old_x]
	mov	dx,[old_y]
	sub	bp,bp
	mov	si,[old_buf]
	call	pu_text
pu1:	pop	dx
	pop	cx
	push	cx
	push	dx
	test	[upd_ops],UPD_DRAW
	jz	pu1a
	mov	bp,1
	mov	si,[new_buf]
	call	pu_text
pu1a:	jmp	pu8
;
; In graphics modes, compute everything, and then copy it to the screen (a
; plane at a time in mode 12h, unless the VGA isn't showing the screen, in
; which case nothing changes).
;
pu2:	cmp	[vid_type],VT_VGA
	jne	pu3
	call	pu_vga
	jnc	pu8
	pop	dx
	pop	cx
	ret
pu3:	call	pu_gfx

pu8:	pop	dx
	pop	cx
	mov	al,UPD_DRAW
	and	al,[upd_ops]
	mov	[drawn],al		; drawn if UPD_DRAW (or else erased)
	jz	pu9
	mov	[old_x],cx
	mov	[old_y],dx
	mov	ax,[new_buf]
	mov	[old_buf],ax
	push	ds
	pop	es
	mov	si,offset new_xb	; copy new_xb, new_n, new_rows, and
	mov	di,offset old_xb	; new_addr to old_xb, old_n, old_rows,
	mov	cx,SHAPE_ROWS + 3	; and old_addr
	rep	movsw
pu9:	ret
ENDPROC	ptr_update

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pu_gfx
;
; Computes the old pointer's restored bytes and the new pointer's bytes (see
; pu_erase and pu_draw), and copies them to the screen, new pointer first.
;
; Inputs:
;	CX, DX = new position, if UPD_DRAW
;	DS = CS, ES = video memory
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	ptr_update, pu_vga
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	pu_gfx
	push	cx
	push	dx
	test	[upd_ops],UPD_ERASE
	jz	pg1
	call	pu_erase
pg1:	pop	dx
	pop	cx
	test	[upd_ops],UPD_DRAW
	jz	pg2
	call	pu_draw
	mov	si,[new_buf]
	add	si,SAVE_LEN		; SI -> the new pointer's bytes
	mov	bx,offset new_addr
	mov	ax,[new_n]
	mov	dx,[new_rows]
	call	pu_blit
pg2:	test	[upd_ops],UPD_ERASE
	jz	pg9
	mov	si,offset ers_buf	; SI -> old pointer's restored bytes
	mov	bx,offset old_addr
	mov	ax,[old_n]
	mov	dx,[old_rows]
	jmp	pu_blit
pg9:	ret
ENDPROC	pu_gfx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pu_vga
;
; Calls pu_gfx for each of a VGA's four planes (in mode 12h), with its
; registers set to read and write only that plane, and with that plane's own
; sav_buf halves (the pointer is black where it covers a pixel, and white
; where it's white, so every plane gets the same bits).  The pointer moves at
; interrupt time, so a program may be drawing meanwhile: we save every
; register we change (and the indexes), and then restore them.
;
; The VGA may not be showing the screen that get_mode found (eg, another
; console has it now), so unless the VGA is in a graphics mode with its memory
; at A0000h, nothing is drawn or erased.
;
; Mode 10h (640x350, which get_mode gives 350 rows) may be an EGA's, whose
; registers can't be read, so the BIOS's mode says whether it's on the screen,
; and the registers are left with the BIOS's values, unless ring 2 code that
; recorded its own was interrupted (see VIO_REGS).
;
; Inputs:
;	CX, DX = new position, if UPD_DRAW
;	DS = CS, ES = video memory (and interrupts disabled)
;
; Outputs:
;	Carry clear if the planes were updated, set if not
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	ptr_update
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	pu_vga
	push	cx
	push	dx
	mov	bp,sp			; BP -> the new position
	mov	dx,3CEh			; DX = graphics controller index
	cmp	[vid_rows],350		; mode 10h?
	jne	pv0			; no
	push	ds
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	cmp	[CRT_MODE],SM_EGAMODE	; is the screen still in it?
	pop	ds
	ASSUME	DS:CODE
	je	pv0b			; yes
	stc
	jmp	pv8
pv0b:	mov	si,offset VGA_REGS
	mov	cx,VGA_NREGS
pv0a:	lodsw
	out	dx,ax			; set each register
	loop	pv0a
	jmp	short pv1a
pv0:	mov	dl,0C4h			; DX = sequencer index
	in	al,dx
	push	ax			; save the index
	mov	al,2
	out	dx,al
	inc	dx
	in	al,dx
	push	ax			; and the map mask
	mov	dl,0CEh			; DX = graphics controller index
	in	al,dx
	push	ax			; save the index
	mov	al,6
	out	dx,al
	inc	dx
	in	al,dx			; AL = miscellaneous register
	dec	dx
	and	al,0Dh
	cmp	al,05h			; graphics mode, with memory at A0000h?
	stc
	jne	pv7			; no
	mov	si,offset VGA_REGS
	mov	cx,VGA_NREGS
pv1:	lodsw				; AL = register, AH = its new value
	xchg	bx,ax
	mov	al,bl
	out	dx,al
	inc	dx
	in	al,dx
	dec	dx
	mov	ah,al
	mov	al,bl
	push	ax			; save its old value
	xchg	ax,bx
	out	dx,ax			; and set its new value
	loop	pv1
pv1a:	mov	bl,3			; BL = plane
pv2:	mov	al,4			; read map select
	mov	ah,bl
	out	dx,ax
	mov	dl,0C4h
	mov	cl,bl
	mov	ah,1
	shl	ah,cl
	mov	al,2			; map mask
	out	dx,ax
	mov	dl,0CEh
	mov	al,SBUF2_LEN
	mul	bl			; AX = the plane's sav_buf offset
	add	[old_buf],ax
	add	[new_buf],ax
	push	ax
	push	bx
	push	dx
	push	bp
	mov	cx,[bp+2]
	mov	dx,[bp]
	call	pu_gfx
	pop	bp
	pop	dx
	pop	bx
	pop	ax
	sub	[old_buf],ax
	sub	[new_buf],ax
	dec	bl
	jns	pv2
	cmp	[vid_rows],350		; mode 10h?
	jne	pv5			; no
;
; The registers have the BIOS's values again, except for the map mask, and
; CPU sets those of any ring 2 code that we interrupted (see VIO_REGS).
;
	mov	dl,0C4h
	mov	ax,0F02h
	out	dx,ax
	mov	ax,(CPU_SETLDT SHL 8) OR SETLDT_SHARE
	mov	dl,VIO_REGS
	call	far ptr DDINT_CPU
	clc
	jmp	short pv8
pv5:	mov	cx,VGA_NREGS
pv6:	pop	ax
	out	dx,ax			; restore each register
	loop	pv6
	clc
pv7:	pop	ax
	out	dx,al			; restore the index
	mov	dl,0C4h
	pop	ax
	mov	ah,al
	mov	al,2
	out	dx,ax			; restore the map mask
	pop	ax
	out	dx,al			; and the index
pv8:	pop	dx
	pop	cx
	ret
ENDPROC	pu_vga

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pu_erase
;
; Computes the old pointer's restored bytes (in ers_buf), restoring only the
; bits that the pointer changed and that still have the pointer's values.
;
; Inputs:
;	DS = CS, ES = video memory
;
; Outputs:
;	ers_buf = the old pointer's restored bytes
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	ptr_update
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	pu_erase
	mov	si,[old_buf]
	mov	bp,offset ers_buf
	mov	bx,offset old_addr
	mov	dl,byte ptr [old_rows]
pe1:	dec	dl
	js	pe4
	mov	di,[bx]
	mov	cx,[old_n]
	push	si
	push	bp
pe2:	mov	al,es:[di]		; AL = current byte (C)
	mov	ah,[si+SAVE_LEN]	; AH = drawn byte (D)
	mov	dh,ah
	xor	ah,al
	not	ah			; AH = bits where C equals D
	xor	dh,[si]			; DH = bits the pointer changed
	and	ah,dh
	xor	al,ah			; restore them
	mov	ds:[bp],al
	inc	si
	inc	di
	inc	bp
	loop	pe2
	pop	bp
	pop	si
	add	si,ROW_BYTES
	add	bp,ROW_BYTES
	inc	bx
	inc	bx
	jmp	pe1
pe4:	ret
ENDPROC	pu_erase

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pu_draw
;
; Computes the new pointer's bytes, saving the bytes underneath (S) and the
; bytes to draw (D) in new_buf, along with the address of each row.  Where the
; new pointer overlaps the old one (if it's being erased), the bytes underneath
; are the old pointer's restored bytes in ers_buf, which are then replaced with
; the new pointer's bytes, so that pu_blit can copy ers_buf after new_buf.
;
; Inputs:
;	CX = x, DX = y (pixels)
;	DS = CS, ES = video memory
;
; Outputs:
;	new_buf's S and D bytes, new_xb, new_n, new_rows, and new_addr set
;	(and ers_buf updated where the pointers overlap)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	ptr_update
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	pu_draw
	mov	[pd_y],dx
	mov	bl,cl			; BL = pixel shift, CX = byte offset
	cmp	[vid_type],VT_CGA1	; 1 bit per pixel (or per plane)?
	jae	pd1			; yes
	and	bl,3			; 2 bits per pixel
	shl	bl,1
	shr	cx,1
	jmp	short pd2
pd1:	and	bl,7			; 1 bit per pixel
	shr	cx,1
	shr	cx,1
pd2:	shr	cx,1
	mov	[pr_sh],bl
	mov	[new_xb],cx
	mov	ax,cx
	sub	ax,[old_xb]
	mov	[pd_c0],ax		; old pointer's column of the 1st byte
	mov	ax,80
	sub	ax,cx
	cmp	ax,ROW_BYTES		; how many bytes are on the screen?
	jbe	pd3
	mov	ax,ROW_BYTES
pd3:	mov	[new_n],ax
	mov	ax,[vid_rows]
	sub	ax,dx
	cmp	ax,SHAPE_ROWS		; how many rows are on the screen?
	jbe	pd4
	mov	ax,SHAPE_ROWS
pd4:	mov	[new_rows],ax
	mov	[pd_r],0

pd5:	mov	bx,[pd_r]
	cmp	bx,[new_rows]
	jb	pd5a
	ret
pd5a:	mov	si,bx
	add	si,si
	add	si,bx
	add	si,[new_buf]		; SI -> new_buf for the row
	add	bx,bx
	push	bx
	add	bx,offset SHAPE
	call	pr_mask			; build the row's masks
	pop	bx
	mov	dx,[pd_y]
	add	dx,[pd_r]		; DX = screen row
	mov	ax,dx
	sub	bp,bp			; BP = 0 (the row's bank)
	cmp	[vid_type],VT_VGA	; are the rows interleaved?
	je	pd6			; no
	shr	ax,1			; yes, and odd rows start at 2000h
	jnc	pd6
	mov	bp,2000h
pd6:	mov	cl,4
	shl	ax,cl
	add	bp,ax
	shl	ax,1
	shl	ax,1
	add	ax,bp			; AX = offset of the row
	add	ax,[new_xb]
	mov	new_addr[bx],ax
	xchg	di,ax			; DI -> 1st byte
	mov	bp,-1			; BP = -1 if no overlap
	test	[upd_ops],UPD_ERASE
	jz	pd7
	sub	dx,[old_y]		; DX = old pointer's row
	cmp	dx,[old_rows]
	jae	pd7
	mov	bp,dx
	add	bp,bp
	add	bp,dx
	add	bp,[pd_c0]		; BP = ers_buf index of the 1st byte
pd7:	mov	cx,[new_n]
	sub	bx,bx
pd8:	mov	al,es:[di]		; AL = byte underneath (S)
	cmp	bp,-1
	je	pd8a
	mov	dx,bx
	add	dx,[pd_c0]
	cmp	dx,[old_n]		; overlapping the old pointer?
	jae	pd8a			; no
	mov	dx,bp
	add	dx,bx
	xchg	bx,dx			; BX = ers_buf index
	mov	al,ers_buf[bx]		; S is the old pointer's restored byte
	xchg	bx,dx
	call	pd_byte
	xchg	bx,dx
	mov	ers_buf[bx],al		; and D replaces it
	xchg	bx,dx
	jmp	short pd8b
pd8a:	call	pd_byte
pd8b:	inc	si
	inc	di
	inc	bx
	loop	pd8
	inc	[pd_r]
	jmp	pd5
;
; Save S, and compute and save D (in AL).
;
pd_byte:
	mov	[si],al
	mov	ah,row_mask[bx]
	not	ah
	and	al,ah
	xor	al,row_mask[bx+ROW_BYTES]
	mov	[si+SAVE_LEN],al
	ret
ENDPROC	pu_draw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pu_blit
;
; Copies computed pointer bytes to the screen, as quickly as possible.
;
; Inputs:
;	AX = bytes per row
;	DX = rows
;	DS:BX -> row addresses
;	DS:SI -> bytes (ROW_BYTES per row)
;	ES = video memory
;
; Outputs:
;	None
;
; Modifies:
;	BX, CX, DX, SI, DI
;
; Called by:
;	ptr_update
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	pu_blit
	test	dx,dx
	jz	bl9
bl1:	mov	di,[bx]
	mov	cx,ax
	rep	movsb
	sub	si,ax
	add	si,ROW_BYTES
	inc	bx
	inc	bx
	dec	dx
	jnz	bl1
bl9:	ret
ENDPROC	pu_blit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pu_text
;
; Erases or draws the pointer in a text mode, by inverting the attribute of
; a character cell (the character itself is never changed).  Drawing saves
; the inverted attribute (D), and erasing restores only the bits that still
; have the pointer's values.  On a CGA, we wait for a retrace before reading
; or writing video memory, to avoid "snow".
;
; Inputs:
;	CX = column, DX = row
;	SI -> sav_buf half
;	BP = 1 to draw, 0 to erase
;	DS = CS, ES = video memory
;
; Outputs:
;	D saved in the sav_buf half, if drawing
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	ptr_update
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	pu_text
	mov	ax,1280
	mov	bx,cx
	mov	cl,[vid_shift]
	shr	ax,cl			; AX = 160 or 80 bytes per row
	mul	dx
	add	ax,bx
	add	ax,bx
	inc	ax
	xchg	di,ax			; DI -> attribute of the cell
	call	snow_wait
	mov	al,es:[di]		; AL = current attribute (C)
	test	bp,bp			; drawing?
	jz	pt1			; no
	xor	al,77h			; yes, invert it
	mov	[si+SAVE_LEN],al	; and save it (D)
	jmp	short pt2
pt1:	mov	ah,[si+SAVE_LEN]	; AH = D
	xor	ah,al
	not	ah			; AH = bits where C equals D
	and	ah,77h			; that the pointer inverted
	xor	al,ah			; restore them
pt2:	call	snow_wait
	stosb
	ret
ENDPROC	pu_text

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; snow_wait
;
; On a CGA, waits for the start of a horizontal retrace (unless a vertical
; retrace is in progress), when video memory can be accessed without "snow".
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	pu_text
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	snow_wait
	cmp	byte ptr [vid_seg+1],0B8h
	jne	sw9			; not a CGA
	push	ax
	push	dx
	mov	dx,3DAh			; DX -> CGA status register
	in	al,dx
	test	al,08h			; vertical retrace?
	jnz	sw8			; yes, so there's plenty of time
sw1:	in	al,dx
	test	al,01h			; wait for the display to be enabled
	jnz	sw1
sw2:	in	al,dx
	test	al,01h			; and then for a horizontal retrace
	jz	sw2
sw8:	pop	dx
	pop	ax
sw9:	ret
ENDPROC	snow_wait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pr_mask
;
; Builds row_mask from a row of SHAPE, shifted into position (in modes 4 and
; 5, each bit of the shape becomes two bits).
;
; Inputs:
;	DS:BX -> SHAPE row
;
; Outputs:
;	row_mask = the row's covered bits, followed by its white bits
;
; Modifies:
;	AX, DX
;
; Called by:
;	pu_draw
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	pr_mask
	push	cx
	push	di
	mov	di,offset row_mask
	mov	al,[bx]
	call	pm1
	mov	al,[bx+1]
	call	pm1
	pop	di
	pop	cx
	ret
pm1:	mov	ah,al
	mov	al,0
	cmp	[vid_type],VT_CGA1	; 1 bit per pixel (or per plane)?
	jae	pm3			; yes
	mov	dl,ah
	mov	cx,8
pm2:	shl	dl,1			; double each bit
	sbb	dh,dh
	shl	dh,1
	rcl	ax,1
	shl	dh,1
	rcl	ax,1
	loop	pm2
pm3:	mov	cl,[pr_sh]
	mov	ch,0
	mov	dl,ch
	jcxz	pm5
pm4:	shr	ax,1
	rcr	dl,1
	loop	pm4
pm5:	xchg	al,ah
	mov	[di],ax
	mov	[di+2],dl
	add	di,ROW_BYTES
	ret
ENDPROC	pr_mask

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; clamp
;
; Limits a value to its minimum and maximum.
;
; Inputs:
;	DS:SI -> value, minimum, and maximum
;
; Outputs:
;	Value updated (and SI -> minimum)
;
; Modifies:
;	AX, SI
;
; Called by:
;	do_move
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	clamp
	lodsw
	cmp	ax,[si]
	jge	cl1
	mov	ax,[si]
cl1:	cmp	ax,[si+2]
	jle	cl2
	mov	ax,[si+2]
cl2:	mov	[si-2],ax
	ret
ENDPROC	clamp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_pos
;
; Returns the current position in screen units: a column and row (starting
; at 0) in text modes, or pixels in graphics modes.  Its get_scr entry
; converts the virtual position in CX, DX to screen units.
;
; Inputs:
;	DS = CS
;	CX, DX = virtual position (get_scr only)
;
; Outputs:
;	CX, DX = position
;
; Modifies:
;	CX, DX
;
; Called by:
;	chk_rect (via get_scr), ddmou_int33 (via get_scr), do_move, ptr_draw
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	get_pos
	mov	cx,[cur_x]
	mov	dx,[cur_y2]
	shr	dx,1
	DEFLBL	get_scr,near
	push	ax
	mov	al,[vid_type]
	cmp	al,VT_TEXT
	jne	gs2
	xchg	ax,cx
	mov	cl,[vid_shift]
	shr	ax,cl			; AX = column
	mov	cl,3
	shr	dx,cl			; DX = row
	xchg	cx,ax
	jmp	short gs9
gs2:	cmp	al,VT_CGA2
	jne	gs9
	shr	cx,1
gs9:	pop	ax
	ret
ENDPROC	get_pos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_mode
;
; Determines the video mode (using INT 10h function 0Fh, which the VKD
; driver answers for the caller's session), and the corresponding pointer
; type, video memory segment, rows, and text column width.  A different type
; means a different screen (eg, another console's), so no pointer is drawn.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	vid_type, vid_seg, vid_rows, and vid_shift set (and drawn zeroed if
;	vid_type changed)
;
; Modifies:
;	None
;
; Called by:
;	ddmou_init, do_show, m_reset
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	get_mode
	push	ax
	push	bx
	push	dx
	push	bp			; some BIOS functions trash BP
	mov	ah,0Fh
	pushf
	call	[int10_ptr]		; AL = mode, AH = columns
	pop	bp
	mov	dx,0B800h
	mov	bl,VT_TEXT
	cmp	al,7			; MDA?
	jne	gm1			; no
	mov	dh,0B0h
	jmp	short gm3
gm1:	cmp	al,4			; text mode?
	jb	gm3			; yes
	inc	bx			; BL = VT_CGA2
	cmp	al,6
	jb	gm3
	je	gm2
	mov	bl,VT_NONE - 1		; unsupported mode
	cmp	al,SM_MODE		; VGA 640x480?
	je	gm1a			; yes
	cmp	al,SM_EGAMODE		; EGA 640x350?
	jne	gm2			; no
gm1a:	mov	bl,VT_VGA - 1
	mov	dh,0A0h
gm2:	inc	bx
gm3:	cmp	[vid_type],bl		; a different type?
	je	gm3a			; no
	mov	[drawn],0		; yes, so no pointer is drawn
gm3a:	mov	[vid_type],bl
	mov	[vid_seg],dx
	mov	dx,200			; DX = rows (in pixels)
	cmp	bl,VT_VGA
	jne	gm3b
	mov	dx,480
	cmp	al,SM_MODE
	je	gm3b
	mov	dx,350			; (see pu_vga)
gm3b:	mov	[vid_rows],dx
	mov	al,3			; 8 virtual pixels per column
	cmp	ah,40			; 40 columns?
	ja	gm4			; no
	inc	ax			; 16 virtual pixels per column
gm4:	mov	[vid_shift],al
	pop	dx
	pop	bx
	pop	ax
	ret
ENDPROC	get_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddmou_init
;
; Driver initialization.  Looks first for a PS/2 mouse through the BIOS, then
; for a serial mouse on each COM port.  If one responds, installs INT 33h and
; INT 10h handlers, plus the serial mouse's hardware interrupt or the PS/2
; BIOS packet handler, and turns the mouse off until it's used (see
; ddmou_int33); otherwise, DDPI_END remains zero, so the driver isn't
; installed.  A serial mouse's port can't be opened as a COM device (see
; ddmou_com).
;
; Inputs:
;	ES:BX -> DDPI
;
; Outputs:
;	DDPI's DDPI_END updated
;
; Modifies:
;	AX, CX, DX, SI, DI, DS
;
; Called by:
;	MOUSE (DDH_REQUEST, for DDC_INIT)
;
;
; sav_buf overlays this init code, which is discarded once it returns, so the
; buffer's bytes don't take up room in MOUDEV.COM (DDPI_END includes them).
;
	DEFLBL	sav_buf,byte
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddmou_init,far
	push	bx
	push	es
	mov	ax,CAS_MOUSE_INIT
	mov	bh,3			; request three-byte PS/2 packets
;
; Some BIOSes (eg, the COMPAQ Portable's) have only an IRET for INT 15h, which
; returns our own carry, so it must be set for them to fail this call.
;
	stc
	int	INT_CASSETTE
	jc	in0			; the BIOS found no PS/2 mouse
	push	cs
	pop	es
	mov	bx,offset ddmou_ps2
	mov	ax,CAS_MOUSE_HANDLER
	int	INT_CASSETTE
	jc	in0			; the BIOS has no packet handler
	sub	dx,dx			; zero port means PS/2
	jmp	short in3

in0:	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	sti
	mov	si,offset RS232_BASE
	mov	cx,4
in1:	lods	word ptr [si]
	xchg	dx,ax			; DX = port, if any
	test	dx,dx
	jz	in2
	call	find_mouse		; is there a mouse on this port?
	jnc	in3			; yes
in2:	loop	in1
	jmp	short in9		; no mouse, so DDPI_END stays zero

in3:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[port_base],dx
	cli
	push	dx
	test	dx,dx			; a PS/2 mouse?
	jz	in4			; yes, its BIOS handler is installed
	call	claim_port
	call	find_irq		; AL = the port's IRQ
	xchg	cx,ax
	mov	bx,(0FEh SHL 8) OR INT_HW_TMR
	rol	bh,cl			; BH = the IRQ's mask bit (clear)
	add	bl,cl			; BL = its vector
	mov	al,bl
	mov	cx,offset ddmou_irq
	mov	dx,cs
	call	far ptr DDINT_SETVEC

in4:	mov	al,INT_MOUSE
	mov	cx,offset ddmou_int33
	mov	dx,cs
	call	far ptr DDINT_SETVEC
	mov	al,INT_VIDEO
	mov	cx,offset ddmou_int10
	mov	dx,cs
	call	far ptr DDINT_SETVEC	; DX:CX = previous vector
	mov	[int10_ptr]._OFF,cx
	mov	[int10_ptr]._SEG,dx
	pop	dx
	test	dx,dx			; a PS/2 mouse?
	jz	in5			; yes, no UART or PIC setup
	inc	dx			; DX -> IER
	mov	al,01h			; enable RBR (data received) interrupts
	out	dx,al
	sub	dx,1
	in	al,dx			; discard any data
	add	dx,REG_MCR
	mov	al,MCR_OUT2		; turn off DTR and RTS (but not OUT2)
	out	dx,al
	in	al,21h
	and	al,bh			; unmask the IRQ
	out	21h,al
in5:	sti
	call	get_mode
	pop	es
	pop	bx
	mov	es:[bx].DDPI_END._OFF,offset ddmou_init + SBUF8_LEN
	mov	ds:[0].DDH_REQUEST,offset DEV:ddmou_req
	ret

in9:	pop	es
	pop	bx
	ret
ENDPROC	ddmou_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_mouse
;
; Resets the device on a COM port the way a Microsoft serial mouse expects
; (DTR and RTS are turned off and then on again), and waits for the mouse to
; identify itself with an "M".  If there's no mouse, the port's settings are
; restored.
;
; Inputs:
;	DX = port
;	DS = BIOS
;
; Outputs:
;	Carry clear if a mouse was found (port set to 1200 baud, 7N1)
;
; Modifies:
;	AX, BX
;
; Called by:
;	ddmou_init
;
	ASSUME	CS:CODE, DS:BIOS, ES:NOTHING, SS:NOTHING
DEFPROC	find_mouse
	push	cx
	add	dx,3			; DX -> LCR
	in	al,dx
	push	ax			; save LCR
	mov	al,80h			; set DLAB
	out	dx,al
	sub	dx,3			; DX -> DLL
	in	al,dx
	mov	bl,al
	inc	dx
	in	al,dx
	mov	bh,al
	push	bx			; save the divisor
	mov	al,0
	out	dx,al
	dec	dx
	mov	al,96			; 115200 / 96 = 1200 baud
	out	dx,al
	add	dx,3
	mov	al,02h			; 7 data bits, no parity, 1 stop bit
	out	dx,al
	inc	dx			; DX -> MCR
	in	al,dx
	push	ax			; save MCR
	mov	al,0			; turn off DTR and RTS
	out	dx,al
	mov	bl,2
	call	wait_ticks		; for the mouse to reset
	sub	dx,4
	in	al,dx			; discard any data
	add	dx,4
	mov	al,0Bh			; turn on DTR, RTS, and OUT2
	out	dx,al
	inc	dx			; DX -> LSR
	mov	bl,3
	call	wait_ticks		; for the mouse to respond
	jc	pb8			; no response
	sub	dx,5
	in	al,dx			; AL = response
	add	dx,5
	cmp	al,'M'			; Microsoft mouse?
	jne	pb8			; no
	sub	dx,5
	add	sp,6			; discard the saved settings
	jmp	short pb9		; (carry is clear)

pb8:	dec	dx			; DX -> MCR
	pop	ax
	out	dx,al			; restore MCR
	dec	dx			; DX -> LCR
	mov	al,80h
	out	dx,al
	sub	dx,3
	pop	ax
	out	dx,al			; restore DLL
	inc	dx
	mov	al,ah
	out	dx,al			; restore DLM
	add	dx,2
	pop	ax
	out	dx,al			; restore LCR
	sub	dx,3
	stc
pb9:	pop	cx
	ret
ENDPROC	find_mouse

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; claim_port
;
; Finds the COM driver of the mouse's port, if it's loaded, and has it use
; ddmou_com, so that nothing else can open the port.
;
; Inputs:
;	CL = 4 for COM1, 3 for COM2, 2 for COM3, or 1 for COM4
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DI, ES
;
; Called by:
;	ddmou_init
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	claim_port
	mov	ax,('5' SHL 8) OR 'M'
	sub	ah,cl			; AX = 2nd half of its name (eg, "M1")
	mov	cx,BIOS
	mov	es,cx
	ASSUME	ES:BIOS
	lea	di,[DD_LIST]		; ES:DI -> the first link
	ASSUME	ES:NOTHING
cp1:	cmp	es:[di].DDH_NEXT_OFF,-1	; end of the list?
	je	cp9			; yes, so the port has no driver
	les	di,es:[di]
	mov	es,es:[di].DDH_DATA	; ES:DI -> next driver
	cmp	word ptr es:[di].DDH_NAME,'OC'
	jne	cp1
	cmp	word ptr es:[di].DDH_NAME+2,ax
	jne	cp1
	mov	word ptr es:[di + size DDH],offset ddmou_com
	mov	word ptr es:[di + size DDH + 2],cs
cp9:	ret
ENDPROC	claim_port

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_ticks
;
; Waits for BL timer ticks, or for data, if DX -> LSR.
;
; Inputs:
;	BL = ticks
;	DX = port
;	DS = BIOS
;
; Outputs:
;	Carry clear if data is ready (DX -> LSR), set if not
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	find_mouse
;
	ASSUME	CS:CODE, DS:BIOS, ES:NOTHING, SS:NOTHING
DEFPROC	wait_ticks
	mov	bh,byte ptr [TIMER_LOW]
	sub	cx,cx			; CX = maximum iterations
wt1:	in	al,dx
	test	dl,1			; LSR (an odd port)?
	jz	wt2			; no
	test	al,01h			; data ready?
	jnz	wt9			; yes (and carry is clear)
wt2:	cmp	bh,byte ptr [TIMER_LOW]
	je	wt3
	mov	bh,byte ptr [TIMER_LOW]
	dec	bl
	jz	wt8
wt3:	loop	wt1
wt8:	stc
wt9:	ret
ENDPROC	wait_ticks

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
	include	findirq.inc

CODE	ends

DATA	segment para public 'DATA'

ddmou_end	db	16 dup(0)

DATA	ends

	end
