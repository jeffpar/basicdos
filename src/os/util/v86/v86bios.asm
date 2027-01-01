;
; BASIC-DOS V86 Utility: BIOS Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The machine has no ROM BIOS of its own to call (its code does I/O, which a
; V86 machine can't), so the common video (INT 10h), keyboard (INT 16h), and
; printer (INT 17h) functions that its programs ask for are done here, with
; the console driver's functions (see IOCTL_CON in devapi.inc) and DOS's,
; for the current PSP's STDERR (the screen), STDIN (the keys), and STDPRN,
; and so is the BIOS tick count (INT 1Ah), and the error that a system
; function (INT 15h) returns, and mouse functions (INT 33h) go to the
; system's mouse driver.
; So they work on any console that those functions do (eg, a terminal), and
; only as well: a window is always as wide as the screen, and a character
; that the console acts on (eg, RETURN) can't be drawn.  A mode that the
; console's adapter has but its driver doesn't draw in (an EGA or VGA's
; graphics modes) is for programs that draw for themselves, in the video
; memory that the machine has then (and with the video ports; see CPU_V86).
; The other video functions (eg, an EGA's or VGA's palette and fonts), and
; in those graphics modes, all but setting the mode, are the adapter's ROM's,
; whose code only uses the video ports and memory, so the machine runs it.
;
	BIOSAPI equ 1
	include	v86host.inc

CODE    SEGMENT word public 'CODE'

	EXTBYTE	<VARS>
	EXTWORD	<machine>
	EXTNEAR	<run,pft_load,seg_ptr,sim_far>
	EXTERNS	<rom_vid>,dword

	.286c

        ASSUME  CS:CODE, DS:CODE, ES:NOTHING, SS:CODE

;
; The handlers (in int10) for video functions 00h-0Fh (AH).
;
	DEFLBL	I10_PROCS,word
	dw	v0,v1,v2,v3,v4,v9,v6,v6,v10,v11,v11,v9,v9,v9,v14,v15
I10_MAX	equ	($ - I10_PROCS) / 2 - 1

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int10
;
; Does the video function that the machine's program asked for (00h-0Fh, and
; 1130h; the ones with no console equivalent do nothing), and then runs the
; machine again; any other function, and in an EGA or VGA graphics mode,
; any but 00h, goes to the ROM's handler (see dc8).
;
; Inputs:
;	The machine's registers (AH = function)
;
; Outputs:
;	The machine's registers updated (as the function says)
;
; Modifies:
;	Any
;
; Called by:
;	I10_PROCS (the handlers at its labels v0-v15), main
;
DEFPROC	int10
	call	pft_load
	mov	ax,word ptr [VARS+VR_EAX]
	mov	cx,word ptr [VARS+VR_ECX]
	mov	dx,word ptr [VARS+VR_EDX]
	mov	di,ax
	shr	di,8			; setting the mode?
	jz	v0			; yes (that's always ours)
	cmp	[rom_gfx],0		; is everything else the ROM's?
	jne	dc8			; yes
	cmp	di,I10_MAX		; one of the functions we know?
	ja	dc1			; no
	shl	di,1
	jmp	I10_PROCS[di]
;
; Get the font information (AX = 1130h), which only an EGA's or VGA's BIOS
; has (and is how many programs know there's one, and count its rows): the
; ROM gets it from the machine's BIOS data (the character height, at 485h, is
; zero without one), where the last row (at 484h) is the console's.  Loading
; a text font (AX = 1100h-111Fh) does nothing, since the font and rows are
; the console's (and the ROM's would write the font at A0000h, which the
; machine doesn't have in a text mode, unless it has the adapter; see
; io_vga); the graphics font functions (1120h and up) are the ROM's.
;
dc1:	cmp	ah,VIDEO_FONT SHR 8	; a font function?
	jne	dc8			; no
	mov	cl,0
	mov	al,IOCTL_GETMODE
	call	con_ioctl		; DL = the console's mode
	test	dl,dl			; MODE_ADAPTER?
	js	dc8			; yes
	mov	al,byte ptr [VARS+VR_EAX]
	cmp	al,20h			; a text font (the console's), 00h-1Fh?
	jb	dc9			; yes (so it does nothing)
	cmp	al,VIDEO_GETFONT AND 0FFh
	jne	dc8
	sub	ax,ax
	mov	di,BIOS_DATA + offset EGA_MISC_INFO - 2
	call	seg_ptr			; ES:DI -> the character height
	cmp	es:[di],ax
	je	dc9			; no EGA or VGA
	mov	al,IOCTL_GETDIM
	call	con_ioctl		; DH = rows
	dec	dh
	mov	es:[di-1],dh
;
; Any other function is the ROM's (eg, an EGA's or VGA's palette, fonts, and
; display combination), if there's a ROM handler (rom_vid; otherwise, it does
; nothing): the machine runs it, with the frame that the program's INT left.
; Without a graphics mode, the machine doesn't have the video ports, which
; it then reads as FFh and writes nothing to (see io_none and io_crtc),
; unless it has the adapter (see io_vga).
;
dc8:	mov	dx,word ptr [rom_vid+2]
	test	dx,dx			; is there a ROM handler?
	jz	dc9			; no
	mov	cx,word ptr [rom_vid]
	mov	ax,word ptr [VARS+VR_EIP]
	mov	bx,word ptr [VARS+VR_CS]
	jmp	sim_far
dc9:	jmp	run
;
; Set the mode (AL), which is also the machine's (in its BIOS data), and in
; an EGA or VGA graphics mode (0Dh and up), which the console gives the whole
; screen (and the video ports), the ROM sets it again, for the machine (eg,
; its BIOS data and font vectors), and everything else is the ROM's, too;
; or set the cursor's type (hidden if CH bit 5 is set), or its position (DH
; = row, DL = column).
;
v0:	and	al,7Fh
	push	ax
	xchg	cx,ax			; CL = mode
	mov	al,IOCTL_SETMODE
	call	con_ioctl
	pop	cx			; CL = mode
	jc	v9			; (the console doesn't have it)
	sub	ax,ax
	mov	di,BIOS_DATA + offset CRT_MODE
	call	seg_ptr
	mov	es:[di],cl
	cmp	cl,0Dh			; an EGA or VGA graphics mode?
	jb	v0a			; no (AL = 0)
	inc	ax			; yes (AL = 1; carry is clear)
v0a:	mov	[rom_gfx],al
	jnc	dc8
	jmp	short v9
v1:	and	ch,20h
	cmp	ch,1			; carry set if not hidden
	mov	dx,0
	adc	dl,dl			; DL = 1 to show it, or 0
	mov	cx,-1			; (it stays where it is)
	jmp	short v2a
v2:	mov	cx,dx
	mov	dx,00FFh		; (it stays as visible as it is)
v2a:	mov	al,IOCTL_SETPOS
v8:	call	con_ioctl
v9:	jmp	run
;
; Get the cursor's position (DH = row, DL = column) and type (CX).
;
v3:	mov	al,IOCTL_GETPOS
	call	con_ioctl
	mov	word ptr [VARS+VR_EDX],dx
	mov	word ptr [VARS+VR_ECX],0607h
	jmp	v9
;
; There's no light pen (AH = 0).
;
v4:	mov	byte ptr [VARS+VR_EAX+1],0
	jmp	v9
;
; Scroll rows CH through DH up (06h) or down (07h) by AL rows, or clear them
; if AL is zero, filling with attributes BH: they become the scrolling rows
; while we scroll them, and then the scrolling rows are every row again.
; The cursor and the console's attributes stay as they were (see v12).
;
v6:	call	con_save
	mov	cl,byte ptr [VARS+VR_EBX+1]
	call	set_color
	mov	dl,byte ptr [VARS+VR_ECX+1]
	mov	dh,byte ptr [VARS+VR_EDX+1]
	inc	dh			; DL = first row, DH = last row + 1
	call	set_rows
	mov	ax,word ptr [VARS+VR_EAX]
	mov	cl,al
	mov	ch,0			; CX = rows (up)
	cmp	ah,VIDEO_SCROLL
	je	v6a
	neg	cx			; (down)
v6a:	sub	dx,dx			; (CX = 0 and DX = 0 clears them)
	mov	al,IOCTL_SCROLL
	call	con_ioctl
	mov	al,IOCTL_GETDIM
	call	con_ioctl		; DH = rows
	mov	dl,0
	call	set_rows
	jmp	v12
;
; Get the character (AL) and attributes (AH) at the cursor.
;
v10:	mov	al,IOCTL_GETPOS
	call	con_ioctl
	mov	cx,dx
	mov	al,IOCTL_GETCHAR
	call	con_ioctl		; DL = character, DH = attributes
	jnc	v10a
	mov	dx,0720h		; (the console can't say, so a space)
v10a:	mov	word ptr [VARS+VR_EAX],dx
	jmp	v9
;
; Write CX copies of the character AL at the cursor, which doesn't move, with
; attributes BL (09h) or the ones in use (0Ah).
;
v11:	call	con_save
	mov	ax,word ptr [VARS+VR_EAX]
	cmp	ah,VIDEO_WRITECA
	jne	v11a
	mov	cl,byte ptr [VARS+VR_EBX]
	call	set_color
v11a:	mov	cx,word ptr [VARS+VR_ECX]
	cmp	cx,BUF_LEN		; more than V_BUF holds?
	jbe	v11b			; no
	mov	cx,BUF_LEN
v11b:	mov	di,offset VARS + V_BUF
	push	ds
	pop	es
	push	cx
	mov	al,byte ptr [VARS+VR_EAX]
	rep	stosb
	pop	cx
;
; The console wraps (and scrolls) after a write that reaches the end of its
; last row, which the BIOS doesn't do, so for one of those, the last row
; isn't a scrolling row meanwhile.
;
	mov	bp,sp
	push	cx
	mov	al,IOCTL_GETDIM
	call	con_ioctl		; DL = columns, DH = rows
	pop	cx
	sub	di,di			; DI = 0 unless it's one of those
	mov	bx,[bp+2]		; BL = column, BH = row
	dec	dh
	cmp	bh,dh			; on the last row?
	jne	v11c			; no
	mov	al,bl
	mov	ah,0
	add	ax,cx
	mov	bl,dl
	mov	bh,0
	cmp	ax,bx			; and reaching its last column?
	jb	v11c			; no
	push	cx
	mov	dl,0			; DL = first row, DH = last row
	mov	di,dx
	call	set_rows		; (which moves the cursor)
	mov	cx,[bp+2]
	mov	dx,00FFh
	mov	al,IOCTL_SETPOS
	call	con_ioctl
	pop	cx
v11c:	mov	dx,offset VARS + V_BUF
	call	con_write
	test	di,di
	jz	v12
	mov	dx,di
	inc	dh			; every row is a scrolling row again
	call	set_rows
;
; Restore the console's attributes and the cursor (see con_save).
;
v12:	pop	cx			; CL = attributes
	call	set_color
	pop	dx			; DL = column, DH = row
	jmp	v2
;
; Write the character AL, as a terminal would.
;
v14:	mov	dx,offset VARS + VR_EAX
	mov	cx,1
	call	con_write
	jmp	v9
;
; Get the mode (AL) and the number of columns (AH); the page (BH) is zero.
;
v15:	mov	cl,0
	mov	al,IOCTL_GETMODE
	call	con_ioctl		; DL = mode
	jnc	v15a
	mov	dl,MODE_CO80		; (the console has no modes)
v15a:	push	dx
	mov	al,IOCTL_GETDIM
	call	con_ioctl		; DL = columns
	pop	ax
	mov	ah,dl
	mov	word ptr [VARS+VR_EAX],ax
	mov	byte ptr [VARS+VR_EBX+1],0
	jmp	v9
ENDPROC	int10

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_save
;
; Leaves the cursor's position and the console's attributes on the stack (in
; that order, after it returns), for v12 (in int10) to restore.
;
; Inputs:
;	None
;
; Outputs:
;	Two words pushed: DL = column and DH = row, then DL = attributes
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	int10
;
DEFPROC	con_save
	pop	si			; (our return address)
	mov	al,IOCTL_GETPOS
	call	con_ioctl
	push	dx			; DL = column, DH = row
	mov	al,IOCTL_GETCOLOR
	call	con_ioctl
	push	dx			; DL = attributes
	jmp	si
ENDPROC	con_save

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_rows
;
; Sets the console's scrolling rows, which moves the cursor.
;
; Inputs:
;	DL = first row, DH = last row + 1
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	int10
;
DEFPROC	set_rows
	sub	cx,cx
	mov	al,IOCTL_SCROLL
	jmp	short con_ioctl
ENDPROC	set_rows

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_color
;
; Sets the console's attributes (all of them, but not the border's).
;
; Inputs:
;	CL = attributes
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	int10
;
DEFPROC	set_color
	mov	dx,00FFh		; (all of them, and not the border's)
	mov	al,IOCTL_SETCOLOR
ENDPROC	set_color			; fall into con_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_ioctl
;
; Does the console function AL (IOCTL_*) with CX and DX, on STDERR (the
; current PSP's console; see pft_load).  Its con_dos entry does the DOS
; function AH on STDERR (for con_write).
;
; Inputs:
;	AL = IOCTL_* (AH = DOS function, for con_dos), CX and DX as it needs
;
; Outputs:
;	Carry set if error; otherwise, the function's results (eg, in DX)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	con_save, con_write (via con_dos), int10, io_crtc, main, pop_on,
;	set_color (falls into it), set_rows, vid_frame
;
DEFPROC	con_ioctl
	mov	ah,DOS_HDL_IOCTL
	DEFLBL	con_dos,near
	mov	bx,STDERR
	int	21h
	ret
ENDPROC	con_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vid_frame
;
; Returns where our console's video memory goes in a new machine, if its
; selector holds a buffer instead of the adapter's memory (eg, a console on a
; virtual page that isn't displayed; see v86_vsel): the start of its frame,
; which its video mode says (B0000h for an MDA's mode 7, or else B8000h).
;
; Inputs:
;	None
;
; Outputs:
;	CL = the frame's first page (0B0h or 0B8h)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	main
;
DEFPROC	vid_frame
	mov	cl,0
	mov	al,IOCTL_GETMODE
	call	con_ioctl		; DL = its video mode
	mov	cl,0B0h
	cmp	dl,MODE_MONO		; an MDA's?
	je	vf9			; yes
	mov	cl,0B8h
vf9:	ret
ENDPROC	vid_frame

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_write
;
; Writes CX bytes at DX to STDERR (see con_ioctl).
;
; Inputs:
;	DS:DX -> bytes, CX = length
;
; Outputs:
;	Carry clear if successful, AX = bytes written; set if error
;
; Modifies:
;	AX, BX
;
; Called by:
;	int10, mem_need, pop_on
;
DEFPROC	con_write
	mov	ah,DOS_HDL_WRITE
	jmp	con_dos
ENDPROC	con_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int16
;
; Does the keyboard function that the machine's program asked for, and then
; runs the machine again: 00h waits for a key (AL = character, or zero, and
; AH = scan code; see key_get), 01h returns the next key without removing it
; (or the zero flag set if there's none), and 02h returns the shift states
; (KB_FLAG, in the machine's BIOS data, which a video console keeps current,
; and which a TSR's hot key may need); 10h-12h are the same.
;
; Inputs:
;	The machine's registers (AH = function)
;
; Outputs:
;	The machine's AX and zero flag updated
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	int16
	call	pft_load
	mov	ax,word ptr [VARS+VR_EAX]
	and	ah,NOT 10h
	cmp	ah,KBD_CHECK
	ja	k2
	mov	si,ax			; SI = 0 for KBD_CHECK
	xor	si,KBD_CHECK SHL 8
	and	si,0FF00h
	call	key_get			; AX = key (zero flag set if none)
	jz	k3
	and	byte ptr [VARS+VR_EFL],NOT FL_ZERO
	test	si,si			; KBD_READ?
	jz	k1			; no
	mov	[key_have],0
k1:	mov	word ptr [VARS+VR_EAX],ax
k9:	jmp	run
k2:	cmp	ah,KBD_CHECK + 1	; the shift states?
	jne	k9			; no
	sub	ax,ax
	mov	di,BIOS_DATA + offset KB_FLAG
	call	seg_ptr
	mov	al,es:[di]		; (which the console keeps current)
	mov	byte ptr [VARS+VR_EAX],al
	jmp	k9
k3:	or	byte ptr [VARS+VR_EFL],FL_ZERO
	jmp	k9
ENDPROC	int16

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; key_get
;
; Returns the next key, which stays in key_ax until KBD_READ takes it.  We
; read it in raw keys mode (see set_keys), so that CTRL-C is a key, as
; it is for the BIOS, and every other key is as DOS returns it: a character,
; or a zero and then a scan code.
;
; DOS returns no scan code with a character, but some programs need it (eg,
; Turbo Vision's know RETURN only as 1C0Dh).  A video console keeps the BIOS's
; keyboard buffer in the machine's BIOS data current (see set_keys), and the
; entry before BUFFER_HEAD is always the last key read (the buffer is full
; before it would be reused), so if that has the same character, we use its
; scan code; otherwise (eg, on a terminal), AH = 0.
;
; Inputs:
;	SI = 0 to return at once if there's no key, or nonzero to wait
;
; Outputs:
;	Zero flag clear: AX = key (AL = character, or zero; AH = scan code)
;	Zero flag set if there's no key
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	int16
;
DEFPROC	key_get
	mov	ax,[key_ax]
	cmp	[key_have],0		; do we have one already?
	jne	kg9			; yes
	mov	cl,3
	call	set_keys
	test	si,si			; waiting for one?
	jnz	kg1			; yes
	mov	dl,0FFh
	mov	ah,DOS_TTY_IO
	int	21h			; is there one?
	jz	kg8			; no
	jmp	short kg1a
kg1:	mov	ah,DOS_TTY_IN
	int	21h
kg1a:	mov	ah,0
	test	al,al			; a scan code next?
	jnz	kg1b			; no
	mov	ah,DOS_TTY_IN
	int	21h
	mov	ah,al
	mov	al,0
	jmp	short kg2
kg1b:	push	ax
	mov	al,0
	mov	di,BIOS_DATA
	call	seg_ptr
	pop	ax
	mov	bx,es:[di+offset BUFFER_HEAD]
	cmp	bx,offset KB_BUFFER	; is the entry before it the last one?
	jne	kg1c			; no
	add	bx,size KB_BUFFER
kg1c:	mov	bx,es:[di+bx-2]
	cmp	bl,al			; is it the key we just read?
	jne	kg2			; no
	mov	ah,bh
	cmp	ah,0E0h			; one of the keypad's extra keys?
	jne	kg2			; no
	mov	ah,1Ch			; return what the BIOS does for them
	cmp	al,'/'			; (RETURN's or slash's scan code)
	jne	kg2
	mov	ah,35h
kg2:	mov	[key_ax],ax
	inc	[key_have]		; (which clears the zero flag)
kg8:	pushf
	push	ax
	mov	cl,2
	call	set_keys
	pop	ax
	popf
kg9:	ret
ENDPROC	key_get

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_keys
;
; Sets the console's raw keys mode (CL bit 0), and tells it where the
; machine's BIOS data is (CL bit 1, and the machine's first selector), so
; that it keeps the keyboard data there current (see IOCTL_SETKEYS): some
; programs call INT 16h only when the BIOS's keyboard buffer isn't empty (eg,
; BASIC compares BUFFER_HEAD and BUFFER_TAIL).  CL = 0 ends that.
;
; Inputs:
;	CL = mode bits (see above)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	key_get, main, tick
;
DEFPROC	set_keys
	mov	dx,[machine]
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETKEYS
	mov	bx,STDIN
	int	21h
	ret
ENDPROC	set_keys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int17
;
; Does the printer function that the machine's program asked for: 00h prints
; the character AL, by writing it to the current PSP's STDPRN, and returns
; the status that 01h (initialize) and 02h (get status) always return, which
; is selected and not busy (90h), or if the write failed, a time-out (01h).
;
; Inputs:
;	The machine's registers (AH = function, AL = character)
;
; Outputs:
;	The machine's AH = status
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	int17
	call	pft_load
	cmp	byte ptr [VARS+VR_EAX+1],0
	jne	p8
	mov	dx,offset VARS + VR_EAX
	mov	cx,1
	mov	bx,STDPRN
	mov	ah,DOS_HDL_WRITE
	int	21h
	mov	al,01h
	jc	p9
p8:	mov	al,90h
p9:	mov	byte ptr [VARS+VR_EAX+1],al
	jmp	run
ENDPROC	int17

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int33
;
; Does the mouse function that the machine's program asked for, with the
; system's mouse driver (whose functions take and return only registers, in
; the same virtual coordinates in every mode), which the machine has only if
; the system does (see init_mem); do_exit powers the mouse off again.  Once
; the machine has called one, MOUSE_GETPOS doesn't come here (see mou_copy).
;
; Inputs:
;	The machine's registers (AX = function)
;
; Outputs:
;	The machine's AX, BX, CX, and DX, as the function returns them
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	int33
	mov	[mou_used],1
	mov	ax,word ptr [VARS+VR_EAX]
	mov	bx,word ptr [VARS+VR_EBX]
	mov	cx,word ptr [VARS+VR_ECX]
	mov	dx,word ptr [VARS+VR_EDX]
	mov	si,word ptr [VARS+VR_ESI]
	mov	di,word ptr [VARS+VR_EDI]
	int	INT_MOUSE
	mov	word ptr [VARS+VR_EAX],ax
	mov	word ptr [VARS+VR_EBX],bx
	mov	word ptr [VARS+VR_ECX],cx
	mov	word ptr [VARS+VR_EDX],dx
	jmp	run
ENDPROC	int33

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int1a
;
; Does the time function that the machine's program asked for: 00h returns
; the BIOS tick count in CX:DX (eg, for a C program's startup code), with AL
; zero, since midnight is DOS's to see; any other returns with carry set, as
; the real-time clock functions do when there's no clock.
; Its int15 entry does a system function (INT 15h), none of which we support
; (eg, a program that asks for the system configuration, C0h, to see if it's
; on a PS/2), so each returns carry set and AH = 86h, as an older BIOS does.
;
; Inputs:
;	The machine's registers (AH = function)
;
; Outputs:
;	The machine's CX:DX and AL (or carry, and AH for int15) updated
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	int1a
	cmp	byte ptr [VARS+VR_EAX+1],TIME_GETTICKS
	jne	t8
	DOSUTIL	GETTIME,1		; DX:AX = BIOS tick count
	mov	word ptr [VARS+VR_EDX],ax
	mov	word ptr [VARS+VR_ECX],dx
	mov	byte ptr [VARS+VR_EAX],0
	jmp	short t9
	DEFLBL	int15,near
	mov	byte ptr [VARS+VR_EAX+1],CASERR_BADFUNC
t8:	or	byte ptr [VARS+VR_EFL],FL_CARRY
t9:	jmp	run
ENDPROC	int1a

	DEFWORD	key_ax,0		; the next key (see key_get)
	DEFBYTE	mou_used,0		; nonzero if the machine used INT 33h
	DEFBYTE	rom_gfx,0		; nonzero if the ROM does all but 00h
	DEFBYTE	key_have,0		; nonzero if key_ax has one

CODE	ENDS

	end
