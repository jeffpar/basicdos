;
; BASIC-DOS Physical (COM) Serial Device Driver: Packets and Buffers
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The code that waits on request packets, parses a port's parameters, and
; moves data through its input and output buffers (and comdev.asm's ESC
; timer), which is linked after comdev.asm and before comcon.asm (so it's
; part of COM1's driver, whose code every port uses).
;
	BIOSAPI equ 1
	CLKTIMER equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	uart.inc
	include	dosapi.inc
	include	comdev.inc

DEV	group	CODE

CODE	segment para public 'CODE'

	EXTNEAR	<check_rts,read_lsr,read_rbr,write_thr>
	EXTNEAR	<ioctl_cmd,paint,push_key,raw_input,switch_to>
	EXTWORD	<ct_seg,COM_PARMS>
	EXTBYTE	<OPT_NAMES>
	EXTLONG	<wait_ptr>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; add_packet
;
; Adds a packet to the chain of waiting packets (wait_ptr) and waits on it
; (DOS_UTL_WAIT) until wake_packet ends the wait; if the wait is interrupted
; instead, the packet is removed from the chain (see remove_packet).
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	Carry clear if the packet was satisfied, set if the wait was interrupted
;
; Modifies:
;	AX
;
; Called by:
;	ddcom_ioctl, ddcom_read, ddcom_write, ioctl_out, wait_output
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	add_packet
	cli
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ax,di
	xchg	[wait_ptr]._OFF,ax
	mov	es:[di].DDP_PTR._OFF,ax
	mov	ax,es
	xchg	[wait_ptr]._SEG,ax
	mov	es:[di].DDP_PTR._SEG,ax
	pop	ds
	ASSUME	DS:NOTHING
;
; The WAIT condition will be satisfied when enough data is received
; (for a READ packet) or when the context is ready (for a WRITE packet).
;
	push	dx
	mov	dx,es			; DX:DI -> packet (aka "wait ID")
	mov	ah,DOS_UTL_WAIT
	call	far ptr DDINT_UTIL	; wait on DX:DI (see int_util)
	jnc	ap9
;
; The wait was interrupted (eg, by ABORT or CTRLC), so the packet must be
; removed from the chain.  However, if it's no longer on the chain, then our
; interrupt handler satisfied it after all, so treat that as success.
;
	call	remove_packet		; carry clear if packet removed
	cmc				; carry set if packet removed
ap9:	pop	dx
	sti
	ret
ENDPROC	add_packet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; remove_packet
;
; Removes a packet from the chain of waiting packets, if it's still there.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	Carry clear if the packet was removed, set if it wasn't found
;
; Modifies:
;	AX
;
; Called by:
;	add_packet
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	remove_packet
	push	bx
	push	cx
	push	ds
	mov	ds,cs:[0].DDH_DATA
	mov	bx,offset wait_ptr	; DS:BX -> first link
	mov	cx,es			; CX:DI -> packet to remove
	pushf
	cli
rp1:	mov	ax,[bx]._OFF
	cmp	ax,-1			; end of chain?
	je	rp8			; yes, packet not found
	cmp	ax,di
	jne	rp2
	cmp	[bx]._SEG,cx
	je	rp3
rp2:	lds	bx,dword ptr [bx]	; DS:BX -> next packet
	lea	bx,[bx].DDP_PTR		; DS:BX -> its link
	jmp	rp1
rp3:	mov	ax,es:[di].DDP_PTR._OFF	; unlink the packet
	mov	[bx]._OFF,ax
	mov	ax,es:[di].DDP_PTR._SEG
	mov	[bx]._SEG,ax
	popf
	clc
	jmp	short rp9
rp8:	popf
	stc
rp9:	pop	ds
	pop	cx
	pop	bx
	ret
ENDPROC	remove_packet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_parms
;
; Parses the port parameters that follow a context descriptor's colon.
;
; Inputs:
;	DS:SI -> parameter string:
;	[baud],[parity],[databits],[stopbits],[options],[inbuflen],[outbuflen]
;
; where [options] are optional names from OPT_NAMES (see get_option).  Parsing
; stops at the end of the string, and any missing values use their defaults.
;
; Outputs:
;	If carry clear:
;	CX = baud rate
;	BH = parity indicator (unvalidated; should be one of 'N', 'O', or 'E')
;	BL = terminal type (TERM_*), plus CTSTAT_XON and/or CTSTAT_RTS
;	DL = data bits
;	DH = stop bits
;	SI = input buffer length
;	AX = output buffer length
;	If carry set, an option was not recognized
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	ddcom_open
;
DEFPROC	get_parms
	push	di
	push	es
	push	cs
	pop	es
	mov	bl,10			; use base 10
	mov	di,offset COM_PARMS	; ES:DI -> parm defaults/limits
	DOSUTIL	ATOI16			; updates SI, DI, and AX
	xchg	cx,ax			; CX = baud rate
	lodsb
	and	al,0DFh			; (upper-case, eg, "COM1:300,e,7")
	mov	bh,al			; BH = parity indicator ('N', 'O', 'E')
	lodsb
	DOSUTIL	ATOI16
	mov	dl,al			; DL = data bits
	DOSUTIL	ATOI16
	mov	dh,al			; DH = stop bits
;
; ATOI16 advances SI past the delimiter following a number, so whenever that
; delimiter wasn't a comma, we've reached the end of the parameters.
;
	mov	ax,TERM_ANSI		; AL = default terminal type, AH = 0
gp0:	cmp	byte ptr [si-1],','	; any more parameters?
	jne	gp1			; no
	call	get_option		; AL = terminal type, AH = options
	jc	gp9			; unrecognized option
	jnz	gp0			; found one, so check for another
gp1:	or	al,ah			; AL = terminal type and options
	push	ax			; save terminal type and options
	mov	ax,es:[di]		; AX = default input buffer length
	cmp	byte ptr [si-1],','	; any more parameters?
	jne	gp2			; no
	DOSUTIL	ATOI16			; AX = input buffer length
	sub	di,6			; use the input limits for output, too
gp2:	push	ax			; save input buffer length
	mov	ax,128			; AX = default output buffer length
	cmp	byte ptr [si-1],','	; any more parameters?
	jne	gp3			; no
	DOSUTIL	ATOI16			; AX = output buffer length
gp3:	pop	si			; SI = input buffer length
	pop	di			; DI = terminal type
	xchg	ax,di			; AL = terminal type, DI = output length
	mov	bl,al			; BL = terminal type
	xchg	ax,di			; AX = output buffer length
	clc
gp9:	pop	es
	pop	di
	ret
ENDPROC	get_parms

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_option
;
; If the next parameter begins with a letter, it must be one of the names in
; OPT_NAMES (in upper or lower case): a terminal type, XON, or RTS.
;
; Inputs:
;	AL = terminal type
;	AH = options (CTSTAT_XON, CTSTAT_RTS)
;	DS:SI -> next parameter
;
; Outputs:
;	If carry clear and ZF clear, a name was found, so AL or AH is updated,
;	and SI is advanced past the name and its delimiter (like ATOI16);
;	if carry clear and ZF set, there was no name; carry set if the name
;	was not recognized
;
; Modifies:
;	AX, SI
;
; Called by:
;	get_parms
;
DEFPROC	get_option
	push	bx
	push	cx
	push	di
	xchg	cx,ax			; CX = terminal type and options
	mov	al,[si]
	and	al,0DFh			; convert to upper-case
	cmp	al,'A'			; does parameter begin with a letter?
	jb	go8			; no
	cmp	al,'Z'
	ja	go8			; no
	mov	di,offset OPT_NAMES	; CS:DI -> option names
	sub	bx,bx			; BX = option index
go1:	push	si
go2:	mov	al,[si]
	cmp	al,'a'
	jb	go3
	cmp	al,'z'
	ja	go3
	sub	al,20h			; convert to upper-case
go3:	mov	ah,cs:[di]
	inc	di
	test	ah,ah			; end of name?
	jz	go4			; yes
	cmp	al,ah
	jne	go5			; mismatch
	inc	si
	jmp	go2
go4:	cmp	al,','			; name must be followed by a comma
	je	go6
	cmp	al,CHR_SPACE		; or the end of the string (NUL, or any
	jae	go5			; other CONTROL char, eg, CR or LF)
go6:	pop	ax			; discard saved SI
	inc	si			; advance SI past the delimiter
	cmp	bl,TERM_COUNT		; terminal type?
	jae	go7			; no
	mov	cl,bl			; CL = terminal type
	cmp	bl,TERM_VT100		; a VT100 relies on XON/XOFF
	jne	go7a
	or	ch,CTSTAT_XON
	jmp	short go7a
go7:	mov	al,CTSTAT_XON
	je	go7b			; XON (it follows the terminal types)
	mov	al,CTSTAT_RTS		; the only other option is RTS
go7b:	or	ch,al
go7a:	test	sp,sp			; ZF clear (and carry clear)
	jmp	short go9

go5:	pop	si			; restore SI
go5a:	test	ah,ah			; skip remainder of the name
	jz	go5b
	mov	ah,cs:[di]
	inc	di
	jmp	go5a
go5b:	inc	bx			; advance option index
	cmp	byte ptr cs:[di],0	; end of OPT_NAMES?
	jne	go1			; no
	stc				; unrecognized name
	jmp	short go9

go8:	cmp	ax,ax			; no name (ZF set, carry clear)
go9:	xchg	ax,cx			; AX = terminal type and options
	pop	di
	pop	cx
	pop	bx
	ret
ENDPROC	get_option

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; peek_buffer
;
; Checks whether a ring buffer in the context has any data.
;
; Inputs:
;	SI -> RINGBUF in context
;	DS = context
;
; Outputs:
;	ZF clear if data available, ZF set if empty
;
; Modifies:
;	BX
;
; Called by:
;	ioctl_cmd, push_output, wait_output
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	peek_buffer
	ASSERT	STRUCT,ds:[0],CT
	mov	bx,[si].BUFHEAD
	cmp	bx,[si].BUFTAIL
	ret
ENDPROC	peek_buffer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pull_buffer
;
; Call with interrupts off when calling from non-interrupt code (eg, when
; pulling bytes for a read request).
;
; Inputs:
;	SI -> RINGBUF in context
;	DS = context
;
; Outputs:
;	CF clear if data available in AL, CF set if empty
;
; Modifies:
;	AX, BX
;
; Called by:
;	pull_input, pull_output
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	pull_buffer
	ASSERT	STRUCT,ds:[0],CT
	mov	bx,[si].BUFHEAD
	cmp	bx,[si].BUFTAIL
	stc
	je	pl9			; buffer empty
	mov	al,[bx]
	inc	bx
	cmp	bx,[si].BUFEND
	jb	pl2
	mov	bx,[si].BUFOFF
pl2:	mov	[si].BUFHEAD,bx
	clc
pl9:	ret
ENDPROC	pull_buffer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; push_buffer
;
; Call with interrupts off when calling from non-interrupt code (eg, when
; pushing bytes from a write request).
;
; Inputs:
;	SI -> RINGBUF in context
;	DS = context
;
; Outputs:
;	CF clear if room (BX -> available space), CF set if full
;
; Modifies:
;	BX
;
; Called by:
;	push_byte, push_key, push_output
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	push_buffer
	ASSERT	STRUCT,ds:[0],CT
	push	ax
	mov	bx,[si].BUFTAIL
	mov	ax,bx			; AX -> potential free space
	inc	bx
	cmp	bx,[si].BUFEND
	jb	ps1
	mov	bx,[si].BUFOFF
ps1:	cmp	bx,[si].BUFHEAD
	stc
	je	ps9
	mov	[si].BUFTAIL,bx
	xchg	bx,ax
	clc
ps9:	pop	ax
	ret
ENDPROC	push_buffer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; count_input
;
; Counts the bytes in CT_INPUT.
;
; Inputs:
;	DS = context
;
; Outputs:
;	DX = # of bytes
;	AX = half the buffer's size, and carry set if DX is less
;
; Modifies:
;	AX, DX
;
; Called by:
;	check_rts, ioctl_cmd, wake_packet
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	count_input
	mov	ax,ds:[CT_INPUT].BUFEND
	sub	ax,ds:[CT_INPUT].BUFOFF	; AX = buffer size
	mov	dx,ds:[CT_INPUT].BUFTAIL
	sub	dx,ds:[CT_INPUT].BUFHEAD; DX = bytes buffered
	jns	ci1
	add	dx,ax			; (they wrap around the end)
ci1:	shr	ax,1
	cmp	dx,ax
	ret
ENDPROC	count_input

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scan_input
;
; Counts the bytes in CT_INPUT through the first one that could end an item,
; or if there isn't one, one more than what's there, since a read of the item
; has to wait for at least that (see IOCTL_INSCAN).  The interrupt handler can
; only add bytes after BUFTAIL, so interrupts can stay on.
;
; Inputs:
;	DS = context
;	CL = highest byte that could end an item
;	CH = most bytes to count
;
; Outputs:
;	DX = # of bytes (at least 1)
;
; Modifies:
;	AL, BX, DX
;
; Called by:
;	ioctl_cmd
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	scan_input
	mov	dx,1
	mov	bx,ds:[CT_INPUT].BUFHEAD
sci1:	cmp	bx,ds:[CT_INPUT].BUFTAIL
	je	sci9			; there are no more
	mov	al,[bx]
	inc	bx
	cmp	bx,ds:[CT_INPUT].BUFEND
	jb	sci2
	mov	bx,ds:[CT_INPUT].BUFOFF
sci2:	cmp	al,cl			; could it end an item?
	jbe	sci9			; yes
	cmp	dl,ch			; is that enough?
	je	sci9			; yes
	inc	dx
	jmp	sci1
sci9:	ret
ENDPROC	scan_input

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pull_input
;
; Moves bytes from CT_INPUT to a READ request's buffer, until it's satisfied
; or there are no more bytes.
;
; Inputs:
;	DS = context
;	ES:DI -> DDPRW
;
; Outputs:
;	Carry clear if request satisfied; otherwise, set, with interrupts off
;	(so that ddcom_read can't miss a byte before it waits for one)
;
; Modifies:
;	AX, SI
;
; Called by:
;	ddcom_read
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	pull_input
	push	bx
	mov	si,offset CT_INPUT
pli1:	cli
	call	pull_buffer
	jc	pli9
	sti
	push	ds
	lds	bx,es:[di].DDPRW_ADDR	; DS:BX -> next read/write address
	mov	[bx],al
	inc	bx
	mov	es:[di].DDPRW_ADDR._OFF,bx
	pop	ds
	dec	es:[di].DDPRW_LENGTH	; have we satisfied the request yet?
	jnz	pli1			; no (and carry is still clear)
pli9:	call	check_rts		; (the buffer may have room again)
	pop	bx
	ret
ENDPROC	pull_input

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; push_input
;
; Add a byte from the receiver to CT_INPUT (if there's no more room, it's
; discarded, and the next read by handle fails, but with RTS/CTS flow control,
; check_rts asks the other end to stop sending first).
;
; If the port has more than one console, the HOTKEY setting (or SWITCH_KEY,
; without one) isn't input: it gives the focus to the next one (see
; switch_to), even in raw keys mode, and the rest of this interrupt's input is
; the new console's.
;
; This is also where we check for hotkeys, similar to check_hotkey in the
; VKD driver, since a serial context may be serving as a console (eg, when
; CONFIG.SYS contains "CON=COM1:9600,N,8,1").
;
; CTRLS toggles the context's PAUSED state (unless the context is waiting for
; input, in which case CTRLS is passed through, because the CONIO buffered
; input code uses it for input control), and while paused, any other byte
; (eg, CTRLQ) ends the pause and is consumed.
;
; With XON/XOFF flow control (the XON option, eg, for a VT100 that sends XOFF
; when its buffer fills), XOFF (CTRLS) always pauses, XON (CTRLQ) always ends
; the pause (nothing else does, not even DDC_OUTFLUSH), both are always
; consumed (even when the context is waiting for input), and any other byte is
; data.
;
; CTRLC is buffered like any other byte, and is also reported to DOS as a
; HOTKEY, which is all the VKD driver does as well; it's up to DOS to discard
; any type-ahead or end any pause (see DDC_INFLUSH and DDC_OUTFLUSH).
;
; Inputs:
;	DS = context
;
; Outputs:
;	DS = context with focus
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ddcom_int
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	push_input
	call	read_rbr		; AL = received byte
	ASSERT	STRUCT,ds:[0],CT
	mov	bx,BIOS
	mov	es,bx
	ASSUME	ES:BIOS
	mov	ah,es:[HOT_KEY]		; AH = the HOTKEY setting, if any
	ASSUME	ES:NOTHING
	test	ah,ah
	jnz	psi0c
	mov	ah,SWITCH_KEY		; AH = our own key
psi0c:	cmp	al,ah			; the key that switches consoles?
	jne	psi0b			; no
	mov	bx,ds:[CT_NEXT]
	mov	cx,ds
	cmp	bx,cx			; is there another console?
	je	psi0b			; no, so it's just a key
	call	switch_to
	mov	es,ds:[CT_DRV]
	ASSUME	ES:CODE
	mov	ds,es:[ct_seg]		; (unless the switch had to wait)
	ASSUME	ES:NOTHING
	ret
psi0b:	cmp	al,CHR_CTRLC		; CTRLC?
	jne	psi0a			; no
	test	ds:[CT_STATUS],CTSTAT_RAWKEYS
	jz	psi6			; yes (unless raw keys)
psi0a:	test	ds:[CT_STATUS],CTSTAT_XON
	jz	psi1			; no XON/XOFF flow control
	cmp	al,CHR_CTRLS		; XOFF?
	jne	psi0			; no
	or	ds:[CT_STATUS],CTSTAT_PAUSED
	jmp	short psi9
psi0:	cmp	al,CHR_CTRLQ		; XON?
	jne	psi3			; no, so it's data
	and	ds:[CT_STATUS],NOT CTSTAT_PAUSED
	jmp	short psi5
psi1:	test	ds:[CT_STATUS],CTSTAT_INPUT OR CTSTAT_RAWKEYS
	jnz	psi3			; input wait or raw keys: no PAUSE
	cmp	al,CHR_CTRLS		; CTRLS?
	jne	psi2			; no (anything else unpauses)
	xor	ds:[CT_STATUS],CTSTAT_PAUSED
	jmp	short psi5
psi2:	test	ds:[CT_STATUS],CTSTAT_PAUSED
	jz	psi3
	and	ds:[CT_STATUS],NOT CTSTAT_PAUSED
	jmp	short psi5

;
; A VT100's keys are always translated (eg, its cursor keys become the PC's;
; see raw_input), as are an ANSI terminal's keys in raw keys mode, but not
; otherwise, since an ANSI port may be a program's data port (eg, COM1 in
; COMM.BAS), where escape sequences are data.
;
psi3:	test	ds:[CT_STATUS],CTSTAT_RAWKEYS
	jnz	psi3a
	cmp	ds:[CT_TERM],TERM_VT100	; VT100 terminal?
	jne	psi3b			; no
psi3a:	call	raw_input		; translate its keys
	jc	psi9			; nothing to buffer (yet)
psi3b:	call	push_byte
	jmp	short psi9
;
; CTRLC detected: buffer it, and notify DOS.
;
psi6:	call	push_byte
	push	cx
	mov	cx,ds			; CX = context
	mov	dx,CHR_CTRLC		; DL = char code, DH = scan code (none)
	mov	ah,DOS_UTL_HOTKEY
	call	far ptr DDINT_UTIL	; notify DOS
	pop	cx
	jmp	short psi9
;
; PAUSE state changed; if we're no longer paused, resume output.
;
psi5:	test	ds:[CT_STATUS],CTSTAT_PAUSED
	jnz	psi9
	call	resume_output
psi9:	jmp	check_rts
ENDPROC	push_input

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; push_byte
;
; Adds a byte to CT_INPUT, or if there's no more room, records that input was
; lost (see ddcom_read).
;
; Inputs:
;	AL = byte
;	DS = context
;
; Outputs:
;	None
;
; Modifies:
;	BX, SI
;
; Called by:
;	push_input
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	push_byte
	mov	si,offset CT_INPUT
	call	push_buffer
	jc	psb8
	mov	[bx],al
	ret
psb8:	mov	ds:[CT_LOST],si		; (any non-zero value)
	ret
ENDPROC	push_byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; end_esc
;
; Ends any escape sequence (and cancels the timer for a held ESC).
;
; Inputs:
;	DS = context
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	ddcom_close, ioctl_cmd, raw_byte, switch_to
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	end_esc
	mov	ds:[CT_ESC],0
	push	ax
	sub	ax,ax
	call	esc_timer
	pop	ax
	ret
ENDPROC	end_esc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; esc_timer
;
; Starts (or cancels) the context's timer for a held ESC, using the CLOCK
; driver's timer function (see CLKX); without CLOCK, an ESC is held until
; the next byte arrives.
;
; Inputs:
;	AX = milliseconds (0 to cancel)
;	DS = context
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	end_esc, raw_byte
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	esc_timer
	push	bx
	push	cx
	push	di
	push	es
	xchg	cx,ax			; CX = milliseconds
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	les	bx,[CLOCK_DEVICE]		; ES:BX -> CLOCK driver header
	ASSUME	ES:NOTHING
	mov	ax,es
	test	ax,ax			; is there a CLOCK driver?
	jz	et9			; no
	push	es
	push	es:[bx + size DDH].CLKX_TIMER
	mov	ds:[CT_TIMER].TMR_FUNC._OFF,offset esc_timeout
	mov	ds:[CT_TIMER].TMR_FUNC._SEG,cs
	push	ds
	pop	es
	mov	di,offset CT_TIMER	; ES:DI -> timer
	mov	bx,sp
	call	dword ptr ss:[bx]
	add	sp,4
et9:	xchg	ax,cx			; restore AX
	pop	es
	pop	di
	pop	cx
	pop	bx
	ret
ENDPROC	esc_timer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; esc_timeout
;
; Called by the CLOCK driver when a held ESC's timer expires: no other byte
; arrived, so it was just an ESC; buffer it, and end any read waiting for it.
;
; Inputs:
;	ES:DI -> timer (ES = context)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	esc_timer (sets CT_TIMER's TMR_FUNC, which CLOCK calls)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	esc_timeout,far
	push	ds
	push	es
	pop	ds			; DS = context
	cmp	ds:[CT_ESC],1		; still holding an ESC?
	jne	eto9			; no
	mov	ds:[CT_ESC],0
	mov	al,CHR_ESCAPE
	call	push_key
	call	wake_packet
eto9:	pop	ds
	ret
ENDPROC	esc_timeout

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wake_packet
;
; Ends the wait of the first packet for the context that can now proceed: a
; READ packet whose data has arrived (or INPUT_STEP bytes of it, or enough to
; half fill a short CT_INPUT), or a WRITE packet whose context is no longer
; busy (ie, not full, paused, or being repainted).
;
; We can't store the data in the READ request's buffer, which can belong to
; any session's program: with programs at ring 3, every session has its own
; LDT, and the one that's active now may give the buffer's selector other
; memory.  So ddcom_read does that, when its session resumes.
;
; Inputs:
;	DS = context
;
; Outputs:
;	Carry set if a wait was ended (so an interrupt handler should yield)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ddcom_int, esc_timeout, switch_to
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	wake_packet
	mov	cx,cs:[0].DDH_DATA
	mov	es,cx
	mov	bx,offset wait_ptr	; CX:BX -> ptr
	les	di,es:[bx]		; ES:DI -> packet, if any
wk1:	cmp	di,-1			; end of chain?
	je	wk9			; yes (with carry clear)

	ASSERT	STRUCT,es:[di],DDP

	mov	ax,ds
	cmp	es:[di].DDP_CONTEXT,ax	; for this context?
	jne	wk8			; no
	cmp	es:[di].DDP_CMD,DDC_READ; READ packet?
	je	wk2			; yes, look for buffered data

	ASSERT	STRUCT,ds:[0],CT

	test	ds:[CT_STATUS],CTSTAT_BUSY
	jz	wk3			; transmitter is no longer busy
	jmp	short wk8		; still busy, check next packet
wk2:	call	count_input		; DX = # of bytes
	jae	wk3			; half full (so check_rts dropped RTS)
	cmp	dx,INPUT_STEP		; enough to begin with?
	jae	wk3			; yes
	cmp	dx,es:[di].DDPRW_LENGTH	; no, but is it all that's needed?
	jb	wk8			; no, check next packet
wk3:	and	ds:[CT_STATUS],NOT CTSTAT_INPUT
	mov	dx,es			; DX:DI -> packet (aka "wait ID")
	mov	ah,DOS_UTL_ENDWAIT
	call	far ptr DDINT_UTIL	; end the wait on DX:DI (see int_util)
;
; If ENDWAIT returns an error, it's because the wait was interrupted (eg, by
; ABORT or CTRLC) before we could end it; add_packet will see that the packet
; has been removed and treat its wait as ended normally.  It can't be because
; we got ahead of the WAIT call, since pull_input leaves interrupts off when
; it needs more data, and they stay off until DOS has recorded the wait.
;
; In any case, proceed with the packet removal now.
;
	cli
	mov	ax,es:[di].DDP_PTR._OFF
	mov	dx,es:[di].DDP_PTR._SEG
	mov	es,cx
	mov	es:[bx]._OFF,ax
	mov	es:[bx]._SEG,dx
	sti
	stc
	ret
wk8:	lea	bx,[di].DDP_PTR		; update prev addr ptr in CX:BX
	mov	cx,es
	les	di,es:[di].DDP_PTR
	jmp	wk1
wk9:	ret
ENDPROC	wake_packet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pull_output
;
; Remove a byte from CT_OUTPUT and transmit it.  If there are no more bytes,
; then clear CTSTAT_XMTFULL (unless the screen is being repainted; see paint).
;
; If the context is paused (or held because CTS is low), nothing is
; transmitted; resume_output restarts transmission when that ends.
;
; Inputs:
;	DS = context
;	ES:DI -> DDPRW
;
; Outputs:
;	If carry clear, AL = byte; otherwise carry set
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	ddcom_int, resume_output
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	pull_output
	test	ds:[CT_STATUS],CTSTAT_PAUSED OR CTSTAT_CTSOFF
	stc
	jnz	plo9			; paused or held, so transmit nothing
	mov	si,offset CT_OUTPUT
	call	pull_buffer
	jc	plo7
	call	write_thr
	jmp	short plo9
;
; The buffer is empty; if the screen is being repainted, add the next part
; (push_output transmits the first byte itself).
;
plo7:	test	ds:[CT_STATUS],CTSTAT_PAINT
	jz	plo8
	jmp	paint
;
; TODO: Think about the best time to clear CTSTAT_XMTFULL.  In theory, I can
; clear it every time we remove a single byte, instead of waiting for the buffer
; to become completely empty, but that could create increased context-switching
; overhead with minimal benefit.
;
plo8:	and	ds:[CT_STATUS],NOT CTSTAT_XMTFULL
plo9:	ret
ENDPROC	pull_output

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; push_output
;
; Add a byte to CT_OUTPUT, unless the context doesn't have the focus, in which
; case there's nothing to do: its shadow is all that changes (see update_col),
; and its screen is repainted from that when it gets the focus.
;
; Inputs:
;	AL = byte
;	DS = context
;
; Outputs:
;	CF clear if successful, CF set if buffer full
;
; Modifies:
;	BX, DX, SI
;
; Called by:
;	ddcom_open, ioctl_out, write_context
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	push_output
	cmp	ds:[CT_BACK],0		; does it have the focus?
	jne	pso9a			; no (and carry is clear)
	cli
	mov	si,offset CT_OUTPUT
	test	ds:[CT_STATUS],CTSTAT_PAUSED OR CTSTAT_CTSOFF
	jnz	pso7			; output is paused or held, so buffer
	call	peek_buffer		; anything in the output buffer?
	jnz	pso7			; yes, so continue to buffer
	push	ax
	call	read_lsr
	test	al,LSR_THRE		; is the transmitter is available?
	pop	ax
	jz	pso7			; no, so once again, we must buffer
	call	write_thr		; prime the pump
	jmp	short pso9
pso7:	call	push_buffer		; is there room in the buffer?
	jc	pso8			; no, mark it full
	mov	[bx],al			; yes, save the data
	jmp	short pso9
pso8:	or	ds:[CT_STATUS],CTSTAT_XMTFULL
	stc
pso9:	sti
pso9a:	ret
ENDPROC	push_output

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; resume_output
;
; Called when a pause ends.  Since pull_output transmits nothing while paused,
; any THR interrupt that occurred during the pause was lost, so if the
; transmitter is available, we must "prime the pump" again.
;
; Inputs:
;	DS = context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX, SI
;
; Called by:
;	check_cts, ddcom_shutdown, push_input, switch_to, wait_output (via
;	rso9)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	resume_output
	cli
	call	read_lsr
	test	al,LSR_THRE		; is the transmitter available?
	jz	rso9			; no, so a THR interrupt is still due
	call	pull_output
rso9:	sti
	ret
ENDPROC	resume_output

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_output
;
; Called when a context's last reference is closed, so that output still in
; its buffer is sent before the buffer is freed (eg, a program's last PRINT #
; to a COM device before CLOSE), and for DDC_SHUTDOWN, before the system
; restarts.  It waits the way ddcom_write waits for room:
; pull_output clears CTSTAT_XMTFULL when the buffer is empty, and wake_packet
; then ends the wait (which CTRL-C can also end, discarding the rest).
;
; Inputs:
;	DS = context
;	ES:DI -> DDP
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	ddcom_close, ddcom_shutdown
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	wait_output
	mov	si,offset CT_OUTPUT
	cli
	call	peek_buffer		; any output left?
	jz	rso9			; no
	or	ds:[CT_STATUS],CTSTAT_XMTFULL
	jmp	add_packet		; wait (add_packet ends with STI)
ENDPROC	wait_output

CODE	ends

	end
