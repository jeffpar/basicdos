;
; BASIC-DOS Video and Keyboard (VKD) Device Driver
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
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

DEV	group	CODE,DATA

CODE	segment para public 'CODE'

;
; The rest of the driver (see vkdscr.asm, vkdkbd.asm, vkdvid.asm, vkdfont.asm,
; vkdwin.asm, vkdgfx.asm, vkdopen.asm, and vkdfocus.asm), which is linked
; after this module.
;
	EXTNEAR	<chk_blocked,chk_context,chk_graphics,chk_vpage,get_frame>
	EXTNEAR	<get_sesctx,scroll,set_curtype,set_geometry,set_slot,get_text>
	EXTNEAR	<slot_addr,save_screen,unlock_bios,get_biosdata>
	EXTNEAR	<chk_opt,chk_output,chk_mode,set_pmode,save_ctx>
	EXTNEAR	<update_biosdata,update_context,update_curtype,update_mode>
	EXTNEAR	<video_ctx,wait_focus,write_char,write_context>
	EXTNEAR	<write_curpos,get_vbuf,free_vbuf,next_page,next_place>
	EXTNEAR	<open_nofocus,close_focus,close_sound,show_other,set_font>
	EXTNEAR	<ddvkd_traps,ddvkd_focus,chk_offpage,get_bpage>
	EXTNEAR	<gfx_getclr,gfx_getmode,gfx_request,gfx_setclr,gfx_setmode>
;
; The driver's screen functions (see vkdscr.asm), linked after this module.
;
	EXTNEAR	<draw_border,draw_cursor,get_curpos,move_cursor,update_cursor>
	EXTNEAR	<get_cursor>
;
; The driver's keyboard functions (see vkdkbd.asm), linked after those.
;
	EXTNEAR	<ddvkd_instat,ddvkd_setkeys,kbd_update,pull_kbd>
	extrn	ddvkd_init:far

	public	VKD
VKD	DDH	<offset DEV:ddvkd_end+16,,DDATTR_COLON+DDATTR_STDIN+DDATTR_STDOUT+DDATTR_OPEN+DDATTR_CHAR,offset ddvkd_init,-1,2020202020444B56h>

	DEFLBL	CMDTBL,word
	dw	ddvkd_none,   ddvkd_none,   ddvkd_none,   ddvkd_ioctl	; 00-03
	dw	ddvkd_read,   ddvkd_none,   ddvkd_none,   ddvkd_inflush	; 04-07
	dw	ddvkd_write,  ddvkd_none,   ddvkd_none,   ddvkd_outflush; 08-0B
	dw	ddvkd_none,   ddvkd_open,   ddvkd_close			; 0C-0E
	DEFABS	CMDTBL_SIZE,<($ - CMDTBL) SHR 1>

	DEFLBL	IOCTBL,word
	dw	ddvkd_getdd,  ddvkd_none,   ddvkd_none,   ddvkd_none	; 00-03
	dw	ddvkd_none,   ddvkd_none,   ddvkd_instat, ddvkd_none	; 04-07
	dw	ddvkd_none,   ddvkd_getdim, ddvkd_getpos, ddvkd_getlen	; D0-D3
	dw	ddvkd_movcur, ddvkd_setins, ddvkd_scroll, gfx_getclr	; D4-D7
	dw	gfx_setclr,   ddvkd_setpos, gfx_getmode,  gfx_setmode	; D8-DB
	dw	gfx_request,  ddvkd_focus,  set_font,     ddvkd_traps	; DC-DF
	DEFABS	IOCTBL_SIZE,<($ - IOCTBL) SHR 1>

	DEFLBL	CON_PARMS,word
	dw	80,16,80, 25,4,25
	dw	0,0,1, 0,0,2, 0,0,1

	DEFWORD	ct_head,0	; head of context chain
	DEFWORD	ct_focus,0	; segment of context with focus
	DEFWORD	kbd_focus,0	; and with the keyboard (see set_kbd)
	DEFWORD	mode_ctx,0	; context not in its original mode
	DEFWORD	save_seg,0	; copy of the others' memory (see save_screen)
	DEFWORD	save_addr,<0,0>	; and its block's address
	DEFWORD	vga_addr,<0,0>	; a hidden VGA context's block (see hide_vga)
	DEFWORD	vga_state,0	; and the length of its state
	DEFWORD	frame_seg,0	; frame buffer segment of PRIMARY adapter
	DEFBYTE	max_rows,25	; TODO: use this for something...
	DEFBYTE	max_cols,80	; TODO: set to correct value in ddvkd_init
	DEFBYTE	bios_lock,0	; non-zero if BIOS lock in effect
	DEFBYTE	req_switch,0	; non-zero if a context switch is requested
	DEFBYTE	one_con,0	; non-zero if only one console (see con_opt)
	DEFBYTE	adapters,0	; video adapters present (see ADAPTER_*)
	DEFBYTE	mode_hid,0	; FFh if mode_ctx is hidden (see hide_mode)
	DEFBYTE	vio_ses,0FFh	; session with the video ports (see set_vio)
	DEFWORD	bios_ctx,0	; context for our own INT 10h call (see scroll)
	DEFWORD	font_seg,0	; font for EGA/VGA text modes (see set_font)
	DEFBYTE	font_cell,0	; and its lines per character (0 if none)
	DEFBYTE	font_rows,0	; and its rows, if it's not for 25 rows
;
; Where the next context goes on each adapter (primary, then alternate; see
; ddvkd_open): the position (X,Y) of its top left, followed by its page (LO)
; and the adapter's number of pages (HI), which ddvkd_init sets to 1 for an
; MDA (a CGA has 4 pages of 4K each).  Pages beyond those are virtual pages,
; kept in system memory (see swap_page).
;
	DEFWORD	con_place,<0,0400h,0,0400h>
;
; The page that each adapter is displaying, followed by its text mode (see
; show_page), indexed like con_place (so only bytes 0, 1, 4, and 5 are
; used).  ddvkd_init sets the primary adapter's mode, and an alternate MDA's;
; an alternate CGA starts in MODE_CO80 (see ddvkd_open).
;
	DEFBYTE	shown_page,<0,0,0,0,0,MODE_CO80>

	DEFPTR	kbd_int,0	; original keyboard hardware interrupt handler
	DEFPTR	video_int,0	; original video services interrupt handler
	DEFPTR	wait_ptr,0FFFFh,0	; chain of waiting packets (none)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_req
;
; Driver request: calls the request's CMDTBL handler.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	Varies
;
; Modifies:
;	Any
;
; Called by:
;	ddvkd_init (sets DDH_REQUEST), ddvkd_reqw
;
        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_req,far
	mov	di,bx			; ES:DI -> DDP
	mov	bl,es:[di].DDP_CMD
	cmp	bl,CMDTBL_SIZE
	jb	ddq1
	mov	bl,0
ddq1:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	bh,0
	add	bx,bx
	call	CMDTBL[bx]
	ret
ENDPROC	ddvkd_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_ioctl
;
; Calls the IOCTBL handler for an IOCTL (or ddvkd_none, without a context or a
; handler), waiting first, for an IOCTL that draws on the screen, while the
; context's output must wait, and for a mode change, while another context has
; the screen or the context doesn't have focus.
;
; Inputs:
;	ES:DI -> DDPRW
;
; Outputs:
;	Varies
;
; Modifies:
;	AX, BX, CX, DX, DS
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_ioctl
	mov	bl,es:[di].DDP_CODE	; IOCTL code from DDP_CODE
	cmp	bl,IOCTL_OUTSTATUS	; standard sub-function code?
	jbe	dio1			; yes
	sub	bl,IOCTL_CON - 8	; no, BASIC-DOS specific sub-function
dio1:	mov	dx,es:[di].DDP_CONTEXT
	test	dx,dx			; was a context provided?
	jz	dio2			; no, force call to ddvkd_none
	mov	ds,dx
	ASSUME	DS:NOTHING
	cmp	bl,IOCTBL_SIZE		; table entry exist?
	jae	dio2			; no
;
; IOCTLs that draw on the screen (eg, a CLS or COLOR from another session)
; must wait while the context's output does (see chk_output), and a mode
; change waits while another context has the screen (see chk_mode).
;
	cmp	bl,IOCTL_SCROLL - (IOCTL_CON - 8)
	je	dio1a
	cmp	bl,IOCTL_SETCOLOR - (IOCTL_CON - 8)
	je	dio1a
	cmp	bl,IOCTL_SETPOS - (IOCTL_CON - 8)
	je	dio1a			; (it can erase; see ddvkd_setpos)
	cmp	bl,IOCTL_SETMODE - (IOCTL_CON - 8)
	jne	dio3
dio1a:	mov	ax,ds
	call	chk_output		; must our output wait?
	jc	dio1b			; yes
	cmp	bl,IOCTL_SETMODE - (IOCTL_CON - 8)
	jne	dio3
;
; A mode that stays within the context (a virtual mode, or a page of its own
; that changes in place, or a graphics mode in its window; see chk_vmode and
; chk_offpage) needs neither the screen nor focus, so it never waits, even
; while another context has the screen (eg, a program in a window of the
; Session Manager, SM.EXE).
;
	mov	cx,es:[di].DDPRW_LENGTH	; CL = mode, CH = rows
	call	chk_vmode		; does the screen's mode change?
	jnc	dio3			; no
	DEFLBL	ioctl_offpage,near
	call	chk_offpage		; can it change in place, off screen?
	jnc	dio3			; yes (see ddvkd_init)
	mov	ax,ds			; AX = context again
	call	chk_mode		; does another context have the screen?
	jnc	dio1d			; no
dio1b:	push	bx
	call	add_packet		; yes, so wait (as ddvkd_write does)
	pop	bx
	jnc	dio1a			; check again
dio1c:	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_WRFAULT
	ret
;
; Any other mode change affects the entire screen, so it also waits until the
; context has focus (see wait_focus).
;
dio1d:	cli
	call	wait_focus
	sti
	je	dio3			; no wait was needed
	jnc	dio1a			; the wait ended, so check again
	jmp	dio1c			; the wait was interrupted
dio2:	mov	bl,8			; no, use entry for C0h (ddvkd_none)
dio3:	mov	bh,0
	add	bx,bx
	mov	cx,es:[di].DDPRW_LENGTH	; CX = IOCTL input value
	mov	dx,es:[di].DDPRW_LBA	; DX = IOCTL input value
	push	di			; some of the IOCTL subfunctions
	push	es			; modify DI and ES, so we save them
	call	IOCTBL[bx]
	pop	es
	pop	di
	jc	dio9
dio7:	mov	es:[di].DDP_CONTEXT,dx	; return pos or length in packet context
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
dio9:	ret
ENDPROC	ddvkd_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_getdd (AL = 00h: Get Device Data)
;
; Returns the device data.
;
; Inputs:
;	ES:DI -> DDPRW
;	DS = CONSOLE context
;
; Outputs:
;	DX = device data bits
;
; Modifies:
;	DX
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_getdd
;
; This is enough to make PC DOS 2.00 BASICA start successfully on BASIC-DOS.
; I haven't checked but it's probably verifying STDIN/STDOUT wasn't redirected.
;
	; mov	dx,[VKD].DDH_ATTR	; TODO: PC DOS 2.00 returns 80D3h
	mov	dx,80D3h
	ret
ENDPROC	ddvkd_getdd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_getdim
;
; Returns the dimensions of the context's cursor area (IOCTL_GETDIM).
;
; Inputs:
;	ES:DI -> DDPRW
;	DS = CONSOLE context
;
; Outputs:
;	DL = # columns
;	DH = # rows
;
; Modifies:
;	DX
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_getdim
	mov	dx,ds:[CT_CURDIM]
	ret
ENDPROC	ddvkd_getdim

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_getpos
;
; This IOCTL is used in conjunction with IOCTL_GETLEN to obtain the display
; length of a series of bytes (up to 255).  Generally, all the caller cares
; about is the column, which is then passed to IOCTL_GETLEN.
;
; Inputs:
;	ES:DI -> DDPRW
;	DS = CONSOLE context
;
; Outputs:
;	DX = current cursor position (DL = col, DH = row), zero-based.
;
; Modifies:
;	AX, DX
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_getpos
	call	get_cursor
	xchg	dx,ax			; DX = current cursor position
	sub	dx,ds:[CT_CURMIN]	; make both row and col zero-based
	ret
ENDPROC	ddvkd_getpos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_getchar (IOCTL_GETCHAR)
;
; Returns the character and attributes at a position in the context (for the
; SCREEN function).  A context using INT 10h passthrough (which includes every
; graphics mode) reads them with INT 10h, whose graphics mode support matches
; the pixels against the ROM font, and then restores the cursor.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = col, CH = row (zero-based)
;	DS = CONSOLE context
;
; Outputs:
;	If carry clear, DL = character, DH = attributes; carry set if the
;	position is outside the context
;
; Modifies:
;	AX, BX, DX, DI
;
; Called by:
;	gfx_request, IOCTBL (one console)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_getchar
	mov	dx,ds:[CT_CURMAX]
	sub	dx,ds:[CT_CURMIN]	; DL, DH = max col, row (zero-based)
	cmp	cl,dl
	ja	dgr8
	cmp	ch,dh
	ja	dgr8
	mov	dx,cx
	add	dx,ds:[CT_CURMIN]	; DL, DH = col, row in the context
	test	ds:[CT_STATUS],CTSTAT_INT10
	jnz	dgr5
	call	get_curpos		; BX = screen offset for (DL,DH)
	cli				; (see write_curpos)
	push	es
	les	di,ds:[CT_SCREEN]	; ES:DI -> screen location
	mov	dx,es:[di+bx]		; DL = character, DH = attributes
	pop	es
	sti
	clc
	ret
dgr5:	add	dx,ds:[CT_CONPOS]	; DL = screen col, DH = screen row
	call	get_bpage		; BH = display page
	mov	ah,VIDEO_SETCPOS
	call	video_ctx
	mov	ah,08h			; AL = character, AH = attributes
	call	video_ctx		; (read char and attributes)
	push	ax
	call	draw_cursor		; restore the cursor
	pop	dx
	clc
	ret
dgr8:	jmp	dsp8			; (DDERR_SEEK, like ddvkd_setpos)
ENDPROC	ddvkd_getchar

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_getlen
;
; This IOCTL returns the display length of a series of bytes (up to 255).
;
; This assists DOS function DOS_TTY_INPUT (AH = 0Ah), which cannot accurately
; erase TAB characters (or the entire buffer) without knowing both the starting
; position (from IOCTL_GETPOS) and the display length of the buffer.
;
; TAB characters are more complicated than usual, since the total number of
; columns in a context are not always multiples of 8, and tabs must always wrap
; to column 1 on the following line.
;
; Inputs:
;	ES:DI -> DDPRW
;	CX = number of bytes (up to 255)
;	DX = starting cursor position; see IOCTL_GETPOS
;	DS = CONSOLE context
;
; Outputs:
;	DH = total display length, DL = length delta (of the final character)
;
; Modifies:
;	AX, BX, CX, DX, SI, DS
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_getlen
	mov	bx,dx			; BX = starting cursor position
	add	bx,ds:[CT_CURMIN]	; zero-based, so adjust to our mins
	sub	dx,dx			; DL = current len, DH = previous len
	mov	ah,ds:[CT_CURMAX].LB	; AH = column max
	mov	bh,ds:[CT_CURMIN].LB	; BH = column min
	lds	si,es:[di].DDPRW_ADDR
	mov	ch,0			; CL = length (255 character maximum)
	jcxz	dgl9			; nothing to do
	ASSUME	DS:NOTHING

dgl2:	lodsb
	mov	dh,dl			; current len -> previous len
	cmp	al,CHR_TAB
	jne	dgl4
	mov	al,bl			; for CHR_TAB
	sub	al,bh			; mimic write_context's TAB logic
	and	al,07h
	neg	al
	add	al,8			; AL = # output chars
dgl3:	inc	bl
	inc	dl
	cmp	bl,ah			; column still below limit?
	jbe	dgl3a			; yes
	mov	bl,bh			; no, so reset column and stop
	jmp	short dgl5
dgl3a:	dec	al
	jnz	dgl3
	jmp	short dgl5

dgl4:	cmp	al,CHR_SPACE		; CONTROL character?
	mov	al,1			; AL = # output chars
	jae	dgl4a			; no
	inc	ax			; add 1 for the "^" (see con_out)
dgl4a:	inc	bl			; advance the column
	inc	dl			; advance the length
	cmp	bl,ah			; column still below limit?
	jbe	dgl4b			; yes
	mov	bl,bh			; no, so reset column and keep going
dgl4b:	dec	al
	jnz	dgl4a

dgl5:	loop	dgl2
	sub	dl,dh			; DL = length delta for final character
	add	dh,dl			; DH = total length

dgl9:	ret
ENDPROC	ddvkd_getlen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_movcur
;
; Moves the cursor (IOCTL_MOVCUR).
;
; Inputs:
;	ES:DI -> DDPRW
;	CX = +/- columns to move cursor horizontally
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_movcur
	call	move_cursor
	ret
ENDPROC	ddvkd_movcur

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_setins
;
; NOTE: There is no "insert mode" flag; the mode is considered OFF (0)
; if bits 0-4 of CT_CURTYPE.HB are set, and ON (1) if bits 0-4 are clear.
;
; Inputs:
;	ES:DI -> DDPRW
;	CX = 0 to clear insert mode, 1 to set
;	DS = CONSOLE context
;
; Outputs:
;	DX = previous insert mode (0 if cleared, 1 if set)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	ddvkd_setpos (via focus_curtype), IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_setins
	mov	ax,ds:[CT_DEFTYPE]
	ror	cl,1			; move CL bit 0 to bit 7 (and carry)
	jnc	dsi1			; "insert mode" requested?
	and	ah,0E0h			; yes, clear bits 0-4 of CT_CURTYPE.HB
dsi1:	xchg	ds:[CT_CURTYPE],ax	; AX = previous CT_CURTYPE
	sub	dx,dx
	test	ah,1Fh			; were bits 0-4 clear?
	jnz	dsi2			; no, DX = 0
	inc	dx			; yes, DX = 1

	DEFLBL	focus_curtype,near
;
; Lock the BIOS first, so that a focus switch at interrupt time can't come
; between the focus check and the BIOS call (which would give the new focus
; context our cursor type) or in the middle of the BIOS's 6845 writes.
;
dsi2:	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	inc	[bios_lock]
	pop	ds
	ASSUME	DS:NOTHING
	mov	ax,ds
	cmp	ax,[ct_focus]		; does this context have focus?
	jne	dsi9			; no, leave cursor alone
	call	set_curtype		; update CT_CURTYPE
dsi9:	call	unlock_bios
	clc				; (ddvkd_ioctl requires carry clear)
	ret
ENDPROC	ddvkd_setins

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_scroll
;
; Scrolls or clears the context's scrolling rows, which are all the rows of
; its interior, unless CX = 0 and DX is non-zero, which sets them instead:
; a LINEFEED on the last scrolling row then scrolls only those rows.  The
; cursor can still be moved to any row (eg, to update a status row); changing
; the video mode makes every row a scrolling row again (see set_geometry).
;
; Inputs:
;	ES:DI -> DDPRW
;	CX = +/- lines to scroll, 0 to clear
;	DX = 0, or if CX = 0, the scrolling rows to set: DL = first row
;	(zero-based) and DH = last row + 1
;	DS = CONSOLE context
;
; Outputs:
;	Carry set if the rows are outside the context; in all other cases,
;	the cursor is moved to the first scrolling row
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_scroll
	test	cx,cx			; clearing the scrolling rows?
	jnz	dcs1			; no
	test	dx,dx			; setting them?
	jnz	dcs3			; yes
	call	draw_border		; good idea to redraw border, too
	mov	cl,100
dcs1:	call	scroll
	cmp	cl,100
	jne	dcs9
dcs2:	mov	dx,ds:[CT_SCRMIN]
	call	update_cursor
dcs9:	ret
dcs3:	cmp	dl,dh			; is there at least one row?
	jae	dcs7			; no
	cmp	dh,ds:[CT_CURDIM].HB	; do they end below the interior?
	ja	dcs7			; yes
	mov	al,ds:[CT_CURMIN].HB
	add	dl,al			; DL = first row in the context
	add	dh,al
	dec	dh			; DH = last row in the context
	mov	ds:[CT_SCRMIN].HB,dl
	mov	ds:[CT_SCRMAX].HB,dh
	jmp	dcs2
dcs7:	jmp	ddvkd_none
ENDPROC	ddvkd_scroll

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_getclr
;
; Returns the context's attributes (IOCTL_GETCOLOR).
;
; Inputs:
;	ES:DI -> DDPRW
;	DS = CONSOLE context
;
; Outputs:
;	DL = fill attributes
;	DH = border attributes
;
; In graphics modes, DL contains the background color (low nibble) and
; palette (high nibble) instead; see ddvkd_setclr.
;
; Modifies:
;	AH, DX
;
; Called by:
;	ddvkd_setclr, gfx_getclr, IOCTBL (one console)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_getclr
	mov	dx,ds:[CT_COLOR]
	call	chk_graphics		; graphics mode?
	jnc	dgc9			; no
	mov	dl,dh			; yes, return background and palette
dgc9:	ret
ENDPROC	ddvkd_getclr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_setclr
;
; Sets the context's attributes (IOCTL_SETCOLOR), or in a graphics mode, its
; background and palette.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = fill attributes
;	CH = border attributes
;	DL, DH = the bits of CL, CH to set (the other bits keep their current
;	values, so a caller needn't get them first; see IOCTL_GETCOLOR)
;	DS = CONSOLE context
;
; In graphics modes, the low nibble of CL is the background color and the
; high nibble is the palette (only bit 0 matters), and CH is ignored; text
; is always drawn in color 3, so we save these values in CT_COLOR.HB, which
; is otherwise unused, since graphics mode contexts have no border.  In the EGA
; and VGA's modes, CL is the same as in text modes, but its background color is
; the entire screen's.
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	gfx_setclr, IOCTBL (one console), show_mode (via set_gfxclr)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_setclr
	mov	bx,dx			; BX = bits to set
	call	ddvkd_getclr		; DX = current attributes
	xor	cx,dx
	and	cx,bx
	xor	cx,dx			; CX = attributes with those bits set
	call	chk_graphics		; graphics mode?
	jc	sc5			; yes
	mov	ax,cx
	xchg	ds:[CT_COLOR],ax
	mov	bl,cl
	cmp	ds:[CT_MODE],0Dh	; an EGA or VGA's graphics mode?
	jae	sc6			; yes
	cmp	ah,ch			; border color changed?
	je	sc9			; no
	call	draw_border
sc9:	ret
sc6:	mov	cl,4
	shr	bl,cl
	and	bl,7
	mov	bh,0			; BL = background color, BH = 0
	jmp	short set_palette

sc5:	mov	ds:[CT_COLOR].HB,cl
	DEFLBL	set_gfxclr,near		; (see show_mode)
	mov	bl,cl
	and	bl,0Fh			; BL = background color
	mov	bh,0			; BH = 0 (set background)
	call	set_palette
	mov	bx,0100h		; BH = 1 (set palette), BL = 0
	test	cl,10h			; palette 1?
	jz	set_palette		; no
	inc	bx			; yes
	DEFLBL	set_palette,near
	mov	ah,VIDEO_SETPAL
	jmp	video_ctx		; (with the context's BIOS data)
ENDPROC	ddvkd_setclr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_setpos
;
; Sets the cursor position (IOCTL_SETPOS), and optionally erases to the end of
; the row and shows or hides the cursor.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = col, CH = row (zero-based, like IOCTL_GETPOS), or -1 to keep
;	the current col or row
;	DL = 0 to hide the cursor, 1 to show it, or any other value to
;	leave it alone
;	DH = 1 to erase from the new position to the end of the row
;	DS = CONSOLE context
;
; Outputs:
;	Carry set if the position is outside the context (DDERR_SEEK)
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_setpos
	call	get_cursor
	sub	ax,ds:[CT_CURMIN]	; AL = current col, AH = current row
	cmp	cl,-1			; keep the current col?
	jne	dsp0b			; no
	mov	cl,al
dsp0b:	cmp	ch,-1			; keep the current row?
	jne	dsp0c			; no
	mov	ch,ah
dsp0c:	cmp	cl,ds:[CT_CURDIM].LB
	jae	dsp8
	cmp	ch,ds:[CT_CURDIM].HB
	jae	dsp8
	push	dx
	mov	bx,dx
	mov	dx,cx
	add	dx,ds:[CT_CURMIN]	; DX = new cursor position
	dec	bh			; erase to the end of the row?
	jnz	dsp0			; no
	push	dx
	mov	cl,CHR_SPACE
	mov	ah,ds:[CT_COLOR].LB	; AH = attributes
dsp0a:	call	write_curpos		; (as draw_char does)
	inc	dx
	cmp	dl,ds:[CT_CURMAX].LB
	jle	dsp0a
	pop	dx
dsp0:	call	update_cursor		; (which also clears carry)
	pop	dx
	cmp	dl,1			; change the cursor's visibility?
	ja	dsp9			; no
;
; Like ddvkd_setins, we start with the default cursor type; to hide the
; cursor, we set bit 5 of the top scan line (the 6845's "no cursor" mode).
; As a result, the next IOCTL_SETINS (eg, from the DOS line editor) makes
; the cursor visible again, which is how BASIC's LOCATE ,,0 behaves, too.
;
	mov	ax,ds:[CT_DEFTYPE]
	test	dl,dl			; hide the cursor?
	jnz	dsp1			; no
	or	ah,20h			; yes
dsp1:	mov	ds:[CT_CURTYPE],ax
	jmp	focus_curtype		; update the cursor if we have focus
dsp8:	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_SEEK
	stc
dsp9:	ret
ENDPROC	ddvkd_setpos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_getmode
;
; Returns the context's video mode, or (if CL is 1) the segment of its video
; memory, which is all a program needs to draw directly (eg, the graphics
; statements; see gfxInit), which in a text mode starts at the context's own
; page, so that offset 0 is its top left (see get_text).  In protected mode,
; that's an LDT selector of the context's own (see set_slot), so that we can
; take it away while another context is using the screen; the context's
; sessions share its LDT (see SCB_LDT).  In real mode, it's the segment of
; the context's page (or of the adapter's first page, if the page is
; virtual, since its buffer moves; see swap_page).  If CL is 2, it returns
; the number of contexts instead, and whether this one has focus (eg, so that
; COMMAND.COM can mention SHIFT-TAB, which switches between them, only on the
; console that the user sees).  If CL is 3, it returns a byte of the BIOS data
; as the context sees it (see get_biosdata).  The only console returns -1 if CL
; is 5, since a machine that has room for no more can't draw in an EGA or
; VGA's modes (see gfx_getmode, which does the rest for any other console).
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = 0 for the video mode, 1 for the video memory, 2 for the number of
;	contexts, 3 for a byte of the BIOS data (DX = its offset; see
;	get_biosdata)
;	DS = CONSOLE context
;
; Outputs:
;	DL = video mode, DX = segment (or selector) of video memory, DL =
;	number of contexts and DH = 1 if this context has focus (0 if not),
;	or DX = the BIOS data byte
;
; Modifies:
;	AX, BX, CX, DX, DS
;
; Called by:
;	gfx_getmode, IOCTBL (one console)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_getmode
	mov	dl,ds:[CT_VMODE]
	dec	dl			; is there a virtual mode?
	jns	dgm0a			; yes, so that's the context's mode
	mov	dl,ds:[CT_MODE]
dgm0a:	dec	cl			; video memory instead?
	jz	dgm0			; yes
	js	dgm9			; no, it's the mode they want
	dec	cl			; the number of contexts?
	jz	dgn0			; yes
	dec	cl			; a byte of the BIOS data?
	jnz	dgm5			; no
	jmp	get_biosdata
dgm5:	dec	cl			; (is there a drawing entry?)
	jz	dgm9
	mov	dx,-1			; (or an EGA or VGA's mode?)
	ret
dgn0:	sub	dx,dx
	mov	ax,ds
	cmp	ax,[ct_focus]		; does this context have focus?
	jne	dgn1			; no
	inc	dh			; yes (DH = 1)
dgn1:	mov	cx,[ct_head]
dgn2:	jcxz	dgm9
	inc	dx
	mov	ds,cx
	mov	cx,ds:[CT_NEXT]
	jmp	dgn2
dgm0:	mov	dx,ds:[CT_SLOT]
	test	dx,dx			; does it have a selector yet?
	jnz	dgm3			; yes
	push	si
	push	di			; (ES:DI -> DDPRW, for ddvkd_none)
	call	slot_addr		; DX:CX = address, SI:DI = length
	mov	ax,(CPU_MAP SHL 8) OR MEMF_LDT OR MEMF_USER
	call	far ptr DDINT_CPU	; AX = selector (or segment), DX = ID
	jc	dgm8
	test	al,4			; the segment itself (real mode)?
	jz	dgm1			; yes (an LDT selector has TI set)
	mov	ds:[CT_SLOT],dx
	push	dx
	call	set_slot		; (not present, if we're blocked)
	pop	dx
	pop	di
	pop	si
dgm3:	mov	dh,0
	mov	cl,3
	shl	dx,cl
	or	dl,7			; DX = its selector (LDT, RPL 3)
	ret
dgm1:	pop	di
	pop	si
	mov	dx,0A000h		; DX = VGA_SEG (see sm.inc)
	cmp	ds:[CT_MODE],0Dh	; an EGA or VGA's graphics mode?
	jae	dgm9			; yes (and carry is clear)
	xchg	dx,ax			; DX = segment
	call	get_text		; AX = offset of the context's page
	mov	cl,4
	shr	ax,cl
	add	dx,ax			; DX = its page's segment
dgm9:	ret
dgm8:	pop	di
	pop	si
	jmp	ddvkd_none
ENDPROC	ddvkd_getmode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_setmode
;
; Sets a new video mode (0-6 on a CGA, or 7 on an MDA, where modes 2 and 3
; are treated as 7 as well; an EGA or VGA has its own graphics modes, too,
; 0Dh-13h) for the context's adapter.  The new mode affects
; the entire screen, so the context becomes a full-screen context (see
; update_mode), unless the mode is virtual (see chk_vmode): then the screen's
; mode stays the same, and the context is simply cleared, without its border
; (or with it again, when the original mode is requested).
;
; A text mode (0-3) can also have 43 rows on an EGA or VGA, or 50 or 60 on a
; VGA, using the adapter's 8x8 font, or as many rows as set_font's font gives
; (see font_rows), which update_mode loads as soon as the mode is set (see
; CT_ROWS).  A VGA displays 350 scan lines for 43 rows and 400 for any others
; (or 480 for 60 rows, which its BIOS can't do, so rows_60 turns the 400 into
; 480 afterward), which it must be told before the mode is set; only its BIOS
; has that function, so that's also how we know that it's a VGA.
;
; Inputs:
;	ES:DI -> DDPRW
;	CL = video mode
;	CH = rows (0 or 25 for the mode's usual 25 rows, or 43, 50, or 60)
;	DS = CONSOLE context
;
; Outputs:
;	Carry set if the mode or rows aren't supported by the adapter
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	gfx_setmode, IOCTBL (one console)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_setmode
	call	chk_vmode		; does the screen's mode change?
	jc	dsm0			; yes
	mov	bh,0			; BH = no border
	mov	al,cl
	inc	ax			; AL = virtual mode + 1
	cmp	cl,ds:[CT_MODE]		; is the original mode requested?
	jne	dsm0a			; no
	mov	bh,ds:[CTO_STATUS]	; yes, so the border (if any) returns
	mov	al,0
dsm0a:	mov	ds:[CT_VMODE],al
	mov	cx,ds:[CTO_DIM]
	mov	dx,ds:[CTO_POS]
	mov	al,ds:[CT_STATUS]
	and	al,NOT CTSTAT_BORDER
	or	al,bh
	mov	ds:[CT_STATUS],al
	call	set_geometry
	mov	cl,0
	call	scroll			; clear the entire context
	call	draw_border
	mov	dx,ds:[CT_CURMIN]
	jmp	update_cursor		; home the cursor (and clear carry)
dsm0:	cmp	ds:[CT_PORT].LB,0B4h	; monochrome adapter?
	jne	dsm1			; no
	cmp	cl,MODE_MONO
	je	dsm2
	sub	cl,2
	cmp	cl,1			; mode 2 or 3?
	ja	dsm8			; no
	mov	cl,MODE_MONO
	jmp	short dsm2
dsm1:	cmp	cl,6			; CGA modes 0-6,
	jbe	dsm2
	cmp	cl,0Dh			; or the graphics modes (0Dh-13h)
	jb	dsm8
	cmp	cl,13h
	ja	dsm8
	test	[adapters],ADAPTER_EGA	; of an EGA or VGA (which ignores
	jz	dsm8			; any mode that it doesn't have)
;
; ddvkd_int10 does the rest for this context, which may not be the session's
; context (see video_ctx): it locks the BIOS and the session, displays a
; virtual page, and updates the context for the new mode (see update_mode).
;
dsm2:	test	ch,ch			; rows omitted?
	jz	dsm5			; yes
	cmp	ch,25			; the usual rows?
	je	dsm5			; yes
	cmp	cl,MODE_CO80		; more rows need a text mode (0-3)
	ja	dsm8
	test	[adapters],ADAPTER_EGA	; on an EGA or VGA
	jz	dsm8
	mov	ax,(VIDEO_ALTSEL SHL 8) OR 1
	cmp	ch,43			; 43 rows (350 scan lines)?
	je	dsm3			; yes
	inc	ax			; no, 400 scan lines
	cmp	ch,[font_rows]		; our font's rows?
	je	dsm3			; yes
	cmp	ch,50			; or 50 rows?
	je	dsm3			; yes
	cmp	ch,60			; or 60 rows?
	jne	dsm8			; no, and those are the only choices
	call	chk_opt			; one console only?
	jc	dsm8			; yes, so there's no rows_60
dsm3:	mov	bl,VALT_SCANLINES
	push	cx
	call	video_ctx		; AL = 12h if it's a VGA
	pop	cx
	sub	al,VIDEO_ALTSEL		; AL = 0 if so
	cmp	ch,50			; fewer rows work on either adapter,
	jb	dsm4
	test	al,al			; but 50 and 60 need the VGA
	jnz	dsm8
dsm4:	mov	ds:[CT_ROWS],ch		; (see update_mode)
dsm5:	mov	ds:[CT_VMODE],0		; (a virtual mode ends here, too)
	mov	al,cl
	mov	ah,VIDEO_SETMODE
	call	video_ctx
	clc
	ret
dsm8:	jmp	ddvkd_none
ENDPROC	ddvkd_setmode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_vmode
;
; A context that shares the screen (eg, one of two 40-column contexts on an
; 80-column screen) can't change the screen's mode without taking the entire
; screen (see update_mode).  But if it's as wide as the text mode requested
; (eg, a program in a 40-column context asks for 40 columns), there's no need
; to: the mode becomes the context's virtual mode (CT_VMODE, which is what
; IOCTL_GETMODE then reports), and the context gives up its border, so the
; program gets all the context's columns and rows.  Requesting the original
; mode ends the virtual mode, and so does a mode of -1, which is a request to
; do only that (it fails if there's no virtual mode; see COMMAND's CLS).
;
; More than 25 rows are never virtual (see ddvkd_setmode): they always change
; the screen's mode, and so does any request from a context that has them.
;
; Inputs:
;	CL = video mode requested
;	CH = rows requested
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if the mode is (or ends) a virtual mode (and if CL was
;	-1, it's now the original mode), set if the screen's mode must change
;
; Modifies:
;	AX, CL
;
; Called by:
;	ddvkd_ioctl, ddvkd_setmode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	chk_vmode
	cmp	ch,25			; more than 25 rows requested?
	ja	cvm8			; yes
	cmp	ds:[CT_CONDIM].HB,25	; or displayed now?
	jae	cvm8			; yes
	mov	al,ds:[CT_MODE]
	cmp	al,ds:[CTO_MODE]	; is the context in its original mode?
	jne	cvm8			; no
	cmp	cl,-1			; only ending the virtual mode?
	jne	cvm0			; no
	cmp	ds:[CT_VMODE],1		; yes; carry set if there isn't one
	jc	cvm9
	mov	cl,al			; (and carry is clear)
	ret
cvm0:	cmp	cl,al			; is that the mode requested?
	jne	cvm1			; no
	cmp	ds:[CT_VMODE],1		; yes; carry set if there's no virtual
	ret				; mode to end
cvm1:	cmp	cl,MODE_CO80+1		; a text mode (0-3)?
	jae	cvm8			; no
	mov	ah,40
	cmp	cl,2			; a 40-column mode (0 or 1)?
	jb	cvm2			; yes
	mov	ah,80
cvm2:	cmp	ah,ds:[CTO_DIM].LB	; as wide as the context?
	jne	cvm8			; no
	cmp	ah,ds:[CT_COLS].LB	; and as wide as the screen?
	je	cvm8			; yes, so there's nothing virtual
	clc
	ret
cvm8:	stc
cvm9:	ret
ENDPROC	chk_vmode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_read
;
; Reads keys for the request's context, waiting for them unless the request
; doesn't block; a context without focus gets none.
;
; Inputs:
;	ES:DI -> DDPRW
;
; Outputs:
;	DDP updated
;
; Modifies:
;	Any
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_read
	mov	cx,es:[di].DDPRW_LENGTH
	jcxz	dcr8
;
; If the current context doesn't have the keyboard, then we're not going to
; bother checking the keyboard buffer.  We still won't block non-blocking
; requests, but no data will be returned as long as it doesn't.
;
	mov	dx,es:[di].DDP_CONTEXT
	cmp	dx,[kbd_focus]
	jne	dcr0a
	ASSUME	DS:NOTHING

dcr0:	call	pull_kbd
	push	ds
	mov	ds,dx
	call	kbd_update		; (which preserves the flags)
	pop	ds
	jnc	dcr8
;
; For READ requests that cannot be satisfied, we add this packet to an
; internal chain of "reading" packets, and then tell DOS that we're waiting;
; DOS will suspend the current SCB until we notify DOS that this packet's
; conditions are satisfied.
;
; For character devices, DDP_UNIT contains the I/O mode (IO_RAW, IO_COOKED,
; or IO_DIRECT).
;
dcr0a:	cmp	es:[di].DDP_UNIT,0
	jge	dcr1		; normal blocking request (not IO_DIRECT)
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_NOTREADY
	jmp	short dcr9

dcr1:	mov	ds,dx
	ASSERT	STRUCT,ds:[0],CT
	or	ds:[CT_STATUS],CTSTAT_INPUT
	call	add_packet
	jc	dcr2
;
; The wait ends when there's a key for us to read (see ddvkd_int09), unless an
; ABORT ends it, in which case it's a read fault too, since the request wasn't
; satisfied.
;
	cmp	es:[di].DDP_STATUS,0	; is there a key?
	je	dcr0			; yes
dcr2:	and	ds:[CT_STATUS],NOT CTSTAT_INPUT
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_RDFAULT
	jmp	short dcr9

dcr8:	mov	es:[di].DDP_STATUS,DDSTAT_DONE

dcr9:	sti
	ret
ENDPROC	ddvkd_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_write
;
; Writes the request's bytes to its context (or without one, with INT 10h),
; waiting while the context is paused or its output must wait.
;
; Inputs:
;	ES:DI -> DDPRW
;
; Outputs:
;	DDP updated
;
; Modifies:
;	Any
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_write
	mov	cx,es:[di].DDPRW_LENGTH
	jcxz	dcw8

	lds	si,es:[di].DDPRW_ADDR
	ASSUME	DS:NOTHING
	mov	dx,es:[di].DDP_CONTEXT
	test	dx,dx
	jnz	dcw2

dcw1:	lodsb
	call	write_char
	loop	dcw1
	jmp	short dcw8

dcw2:	push	es
	mov	es,dx
dcw3:	test	es:[CT_STATUS],CTSTAT_PAUSED
	jnz	dcw3a
	push	ax
	mov	ax,es
	call	chk_output		; must our output wait?
	pop	ax
	jnc	dcw4			; no
;
; For WRITE requests that cannot be satisfied (because the context is paused
; or its output must wait), we add this packet to an internal chain of
; "writing" packets, and then tell DOS that we're waiting; DOS will suspend
; the current SCB until we notify DOS that this packet's conditions are
; satisfied.
;
dcw3a:	pop	es			; ES:DI -> packet again
	mov	es:[di].DDPRW_LENGTH,cx
	mov	es:[di].DDPRW_ADDR._OFF,si
	call	add_packet
	jnc	dcw2			; if return is OK, try writing again
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_WRFAULT
	jmp	short dcw9

dcw4:	lodsb
	call	write_context
	loop	dcw3
	pop	es
;
; DOS reports the number of bytes written as the original length minus
; DDPRW_LENGTH (the number of bytes remaining), so we must zero it.
;
dcw8:	mov	es:[di].DDPRW_LENGTH,cx	; CX is zero
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
dcw9:	ret
ENDPROC	ddvkd_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_atoi
;
; Gets the next value of a context descriptor (see ddvkd_open).  ATOI16
; advances SI past whatever follows a value, so if that was the null that
; ends the descriptor, SI goes back to it first; otherwise, the values that
; a short descriptor omits (eg, "VKD:80,25") would come from whatever
; follows it in memory.
;
; Inputs:
;	BL = 10
;	DS:SI -> descriptor
;	ES:DI -> next entry in CON_PARMS
;
; Outputs:
;	AX = value (the entry's default if there's none), SI and DI updated
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	ddvkd_open
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	con_atoi
	cmp	byte ptr [si-1],0	; did the last value end the string?
	jne	ca1			; no
	dec	si			; yes, so the rest are defaults
ca1:	DOSUTIL	ATOI16
	ret
ENDPROC	con_atoi

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_open
;
; Opens a context (or with no descriptor, adds a reference to the session's).
;
; The format of the optional context descriptor is:
;
;	[device]:[cols],[rows],[border],[adapter],[focus]
;
; where [device] is "VKD" (otherwise you wouldn't be here), [cols] is number
; of columns (up to 80), [rows] is number of rows (up to 25), [border] is 1 for
; a border or 0 for none, [adapter] is the adapter #, in case there is more
; than one video adapter (adapter 0 is the default, and 2 is the adapter of
; the session's own context, which START uses), or its name (MDA or CGA, as
; START /A gives it), and [focus] is 1 to take
; the focus (eg, for START), which goes back to the context that had it when
; this one closes (see ddvkd_close).  The first context always gets the focus.
; Values can be omitted (eg, "VKD:,,1"), including all those at the end (eg,
; "VKD:80,25"), and their defaults (see CON_PARMS) are 80, 25, 0, 0, and 0.
;
; Without a descriptor (ie, "VKD" or "VKD:"), no context is created: the
; open adds a reference to the session's current context instead.
;
; Each adapter's contexts are placed automatically, starting at the top left
; of its first page and filling the page downward, then rightward, and then
; the next page, until the adapter has no pages left (see con_place); the
; pages after those (up to MAX_PAGES) are virtual pages (see swap_page).
;
; Obviously future hardware (imagine an ENHANCED Graphics Adapter, for example)
; will be able to support more rows and other features, but we're designing
; exclusively for the MDA and CGA for now.
;
; Inputs:
;	ES:DI -> DDP
;	[DDP].DDP_PTR -> context descriptor (eg, "VKD:80,25")
;
; Outputs:
;	[DDP].DDP_CONTEXT set with
;
; Modifies:
;	Any
;
; Notes:
;	We presume that the current SCB is locked for duration of this call;
;	if that presumption ever proves false, then use the DOSUTIL LOCK API.
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_open
	push	di
	push	es

	push	ds
	lds	si,es:[di].DDP_PTR
	ASSUME	DS:NOTHING
;
; DDP_PTR points to the device name: "VKD", or "CON" when a session whose
; console is ours opens CON with a descriptor (eg, START's "CON:80,25,0,0,1";
; see chk_devname), which is no different.  Any descriptor follows the colon.
;
dco0b:	lodsb
	test	al,al			; end of the name?
	jz	dco0			; yes
	cmp	al,':'			; is it a colon?
	jne	dco0b			; no
	cmp	byte ptr [si],0		; anything after the colon?
	jne	dco1			; yes
dco0:	pop	ds
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL	; get the current context in AX
	call	chk_context		; is it one of ours?
	jz	dco0a			; no (eg, the session console is COM1)
	mov	ds,ax
	ASSERT	STRUCT,ds:[0],CT
	inc	ds:[CT_REFS]
dco0a:	push	ax
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL	; unlock the current session
	pop	ax
	cmp	ax,1			; set carry if no context (AX is zero)
	jmp	dco7
;
; The device name consists of "VKD:...."  We're not sure what "...." is yet,
; but hopefully it conforms to the context descriptor format described above.
;
dco1:	push	cs
	pop	es
	mov	bl,10			; use base 10
	mov	di,offset CON_PARMS	; ES:DI -> parm defaults/limits
	call	con_atoi		; updates SI, DI, and AX
	mov	cl,al			; CL = cols
	call	con_atoi
	mov	ch,al			; CH = rows
	call	con_atoi
	mov	bh,al			; BH = border (0 for none)
	ASSERT	CTSTAT_BORDER,EQ,01h
;
; The adapter can also be named (MDA or CGA): bit 3 of its first letter is
; set for M and clear for C, while in the high byte of the primary adapter's
; frame buffer segment (B0h or B8h), it's the reverse, so their XOR has bit 3
; set if the named adapter is the primary.
;
	cmp	byte ptr [si-1],0	; did the border end the descriptor?
	je	dco1n			; yes
	cmp	byte ptr [si],'A'	; is the adapter a name?
	jb	dco1n			; no
	lodsb
	xor	al,byte ptr cs:[frame_seg+1]
	mov	ah,al			; AH bit 3 set if it's the primary
dco1m:	lodsb
	cmp	al,','			; skip the rest of the name
	ja	dco1m
	scasw
	scasw
	scasw				; (and CON_PARMS' adapter entry)
	and	ah,08h
	cmp	ah,1
	sbb	al,al
	and	al,CTSTAT_ADAPTER	; AL = 2 if it's the alternate
	jmp	short dco1o
dco1n:	call	con_atoi
	shl	al,1
dco1o:	or	bh,al			; BH includes adapter bit, too
	ASSERT	CTSTAT_ADAPTER,EQ,02h
	ASSERT	CTSTAT_SAME,EQ,04h
	call	con_atoi
	xchg	di,ax			; DI = 1 to take the focus
	pop	ds
	ASSUME	DS:CODE
;
; A machine with 64K or less gets only one console (see con_opt).
;
	cmp	[one_con],0
	je	dco1q
	cmp	[ct_head],0		; is there a console already?
	je	dco1q			; no
	stc
	jmp	dco7
dco1q:
;
; An adapter of 2 is the adapter of the session's context, if it has one of
; ours (otherwise, the primary adapter).
;
	test	bh,CTSTAT_SAME		; session's adapter requested?
	jz	dco1s			; no
	xor	bh,CTSTAT_SAME
	call	get_sesctx		; AX = the session's context
	jz	dco1s			; it isn't ours
	mov	es,ax
	mov	al,es:[CT_STATUS]
	and	al,CTSTAT_ADAPTER
	or	bh,al			; BH = that context's adapter bit
dco1s:	test	bh,CTSTAT_ADAPTER	; alternate adapter requested?
	jz	dco1w			; no
	cmp	[adapters],ADAPTER_MDA OR ADAPTER_CGA
	je	dco1w			; it's present
;
; A missing adapter (eg, START /A:MDA on a machine without one) isn't found.
;
	pop	es
	pop	di			; ES:DI -> DDP again
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + ERR_NOFILE
	ret
;
; Place the context at the adapter's next position (see con_place), reducing
; its size to fit the rest of the page, as long as it's still at least the
; minimum size (see CON_PARMS).
;
dco1w:	mov	al,bh
	and	ax,CTSTAT_ADAPTER	; AX = 0 or 2
	shl	ax,1
	xchg	si,ax			; SI = 0 (primary) or 4 (alternate)
;
; A context that starts a page goes on the first page with no contexts (see
; next_page), except the only console (see con_opt), which is always at the
; top left of page 0, since we don't advance the adapter's position for it.
;
	call	chk_opt			; one console only?
	jc	dco1v			; yes
	call	next_page		; (see con_opt)
	jc	dco1x			; no page left
dco1v:	mov	ax,con_place[si+2]	; AL = page, AH = # pages
	cmp	al,MAX_PAGES		; is there a page left?
	cmc
	jc	dco1x			; no
	mov	bl,al			; BL = page
	mov	dx,con_place[si]	; DL = x, DH = y
	mov	al,[max_cols]
	sub	al,dl			; AL = columns left
	cmp	cl,al			; are there enough?
	jbe	dco1t			; yes
	mov	cl,al			; no, so use what's left
dco1t:	mov	al,[max_rows]
	sub	al,dh			; AL = rows left
	cmp	ch,al			; are there enough?
	jbe	dco1u			; yes
	mov	ch,al			; no, so use what's left
dco1u:	cmp	cl,16			; still at least the minimum columns?
	jb	dco1x			; no
	cmp	ch,4			; still at least the minimum rows?
	jb	dco1x			; no

	push	di
	mov	di,size CONTEXT
	call	chk_opt			; one console only?
	jnc	dco1ua			; no
	mov	di,offset CT_TRAPS	; yes, so it has no key traps
dco1ua:	call	alloc_sys		; AX = the context's segment
	pop	di
	jc	dco1x
	cmp	bl,byte ptr con_place[si+3]
	jb	dco1a			; not a virtual page
	call	get_vbuf		; find (or allocate) its buffer
	jnc	dco1a
dco1x:	jmp	dco7
;
; Advance the adapter's next position (see next_place), unless it's the only
; console.
;
dco1a:	call	chk_opt			; one console only?
	jc	dco1b			; yes
	call	next_place		; (see con_opt)
dco1b:
	neg	di			; set carry if taking the focus
	sbb	di,di
	and	di,[ct_focus]		; DI = context giving it up, if any
	mov	ds,ax
	ASSUME	DS:NOTHING
	DBGINIT	STRUCT,ds:[0],CT
;
; Inserting the new context at the head of the chain (ct_head) is the
; simplest way to update the chain, but we prefer to chain the contexts
; in the order they were created, to provide more natural focus cycling.
;
;	xchg	[ct_head],ax
;	mov	ds:[CT_NEXT],ax
;
dco2:	mov	ds:[CT_NEXT],0
	mov	ds:[CT_PARENT],di
	mov	word ptr ds:[CT_SCAN],0	; (and CT_NTRAPS after it)
	mov	ds:[CT_BIOS],0
	mov	ds:[CT_SLOT],0		; no video memory selector yet
	mov	ds:[CT_PAGE],bl
	mov	ds:[CTO_PAGE],bl
	mov	bl,1			; set CT_REFS to 1 and CT_STATUS to BH
	mov	word ptr ds:[CT_REFS],bx
	sub	si,si			; SI = 0 (see below)
	mov	di,offset ct_head
	mov	es,cs:[0].DDH_DATA
dco2a:	mov	ax,es:[di]		; ES:DI -> next context segment
	test	ax,ax
	jz	dco2b
	mov	es,ax
	mov	di,offset CT_NEXT
;
; Since we're stepping through every context, this is a good opportunity
; to look for one on the same adapter (SI), since it has everything we need
; to know about the adapter (see below).
;
	mov	al,es:[di].CT_STATUS
	xor	al,bh
	test	al,CTSTAT_ADAPTER	; is it on the same adapter?
	jnz	dco2a			; no
	mov	si,es			; yes
	jmp	dco2a
dco2b:	mov	es:[di],ds
;
; Set the context's dimensions (CL,CH) and position (DL,DH), saving them so
; that they can be restored later (see update_mode).
;
	mov	ds:[CTO_DIM],cx
	mov	ds:[CTO_POS],dx
	mov	al,bh
	and	al,CTSTAT_BORDER
	mov	ds:[CTO_STATUS],al
	mov	word ptr ds:[CT_VMODE],0	; (and the CT_ROWS after it)
	call	set_geometry
	mov	ds:[CT_COLOR],0707h	; default fill and border attributes
;
; Importing the BIOS CURSOR_POSN into CURPOS seemed like a nice idea initially,
; but now that we're clearing interior below, it seems best to use a default.
;
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	; mov	ax,[CURSOR_POSN]
	mov	ax,ds:[CT_CURMIN]	; get CT_CURMIN
	mov	ds:[CT_CURPOS],ax	; set CT_CURPOS (X and Y)
;
; The adapter's original mode, port, equipment flags, and default cursor type
; come from another context on the adapter, if there is one, because the BIOS
; data describes whichever adapter was used last (eg, by the context with
; focus), which may not be this one.
;
	test	si,si			; another context on the adapter?
	jz	dco3			; no
	push	ds
	mov	ds,si
	mov	bl,ds:[CTO_MODE]
	mov	cx,ds:[CT_EQUIP]
	mov	dx,ds:[CT_PORT]
	mov	ax,ds:[CT_DEFTYPE]
	pop	ds
	jmp	short dco4
;
; Otherwise, they come from the BIOS data, if that describes the adapter (ie,
; it has the adapter's port); if not, the adapter must be initialized first.
;
; WARNING: The following code to support alternate adapters is very fragile;
; it assumes we're dealing EXCLUSIVELY with MDA and CGA adapters, and that the
; monitor bits in the equipment flags are always set to either EQ_VIDEO_MONO
; (30h) or EQ_VIDEO_CO80 (20h), and therefore by toggling EQ_VIDEO_CO40 (10h)
; prior to INT 10h initialization of the adapter, the correct "equipment" will
; be enabled.
;
dco3:	mov	bl,[CRT_MODE]
	mov	cx,[EQUIP_FLAG]		; snapshot the equipment flags
	mov	dx,3B4h
	mov	al,[frame_seg].HB	; AL = B0h (MDA) or B8h (CGA)
	shr	al,1
	shr	al,1			; bit 1 is set if the primary is a CGA
	xor	al,bh
	test	al,CTSTAT_ADAPTER	; is the context's adapter the MDA?
	jz	dco3a			; yes
	mov	dl,0D4h			; no, so its port is 3D4h
dco3a:	cmp	dx,[ADDR_6845]		; does the BIOS data describe it?
	je	dco3c			; yes
	xor	cl,EQ_VIDEO_CO40
	mov	bl,MODE_MONO		; default
	cmp	dl,0B4h
	je	dco3b
	mov	bl,MODE_CO80
dco3b:	xchg	[EQUIP_FLAG],cx
;
; We bypass ddvkd_int10 here, because it would treat this mode change as a
; change to the session's context (see update_mode), which isn't this one.
;
	mov	al,bl			; AL = new video mode
	mov	ah,VIDEO_SETMODE
	pushf
	call	[video_int]
	xchg	[EQUIP_FLAG],cx
dco3c:	call	update_curtype		; AX = default cursor type
dco4:	mov	ds:[CT_CURTYPE],ax
	mov	ds:[CT_DEFTYPE],ax
	mov	ds:[CT_PORT],dx
	mov	ds:[CT_EQUIP],cx
	mov	ds:[CT_MODE],bl
	mov	ds:[CTO_MODE],bl
	mov	ax,80
	cmp	bl,2			; is it a 40-column mode (0 or 1)?
	jae	dco4a			; no
	mov	al,40
dco4a:	mov	ds:[CT_COLS],ax
	call	chk_vpage		; is it on a virtual page?
	jc	dco4b			; yes (see get_vbuf)
	call	get_frame
	mov	ds:[CT_SCREEN]._SEG,ax
	mov	ax,ds
	call	chk_blocked		; is another context blocking it?
	jnc	dco4b			; no
	call	save_ctx		; yes (see con_opt)
dco4b:
;
; If we're creating a session on a secondary adapter, then like the mode
; change above, we must temporarily change EQUIP_FLAG, because until we finish
; this open call, the DOSUTIL LOCK function will be unable to tell our INT 10h
; hook what the correct context is.
;
	xchg	[EQUIP_FLAG],cx
	push	cx
	mov	cl,100
	call	scroll			; clear the context's interior
	pop	[EQUIP_FLAG]
;
; If no context has focus, this one gets it, now that it's in our chain and
; ready for a focus switch at interrupt time.
;
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	cmp	[ct_focus],0
	jne	dco5
	mov	[ct_focus],ds
	mov	[kbd_focus],ds
dco5:
	ASSUME	ES:NOTHING
	call	draw_border		; draw the context's border, if any

	mov	ax,ds
	cmp	ax,[ct_focus]		; does new context have focus?
	je	dco6			; yes (as the only console always does)
	call	open_nofocus		; no (see con_opt)
dco6:	clc
;
; An unavailable adapter or a failure to allocate memory is an open error,
; and an open's error is a DOS error code (see dev_request).
;
dco7:	pop	es
	pop	di			; ES:DI -> DDP again
	jnc	dco8
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + ERR_NOMEMORY
	jmp	short dco9

dco8:	mov	es:[di].DDP_CONTEXT,ds
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
dco9:	ret
ENDPROC	ddvkd_open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_close
;
; Closes a reference to a context, and once it has none, restores its original
; mode (if another), gives its focus back, and frees it.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	DDP updated
;
; Modifies:
;	Any
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_close
	mov	cx,es:[di].DDP_CONTEXT
	push	es
	jcxz	dcc0			; no context
	mov	es,cx
	dec	es:[CT_REFS]
	jz	dcc0a
dcc0:	jmp	short dcc7
dcc0a:
;
; If the context isn't in its original mode, then the other contexts on the
; same adapter are blocked (see chk_blocked), so restore the context's original
; mode and unblock them.
;
	cmp	[mode_ctx],cx
	jne	dcc1
	push	ds
	mov	ds,cx
	ASSUME	DS:NOTHING
	mov	al,ds:[CTO_MODE]
	mov	ah,VIDEO_SETMODE
	call	video_ctx		; (see update_mode and release_mode)
	pop	ds
	ASSUME	DS:CODE

;
; If this context has focus, it goes back to the parent, if any (or else the
; next context; see close_focus).  If it's our last context, no context has
; focus now, as when we started (eg, with CON=COM1, after a program's own
; VKD context closes, or a CON=VKD console's last session ends), and the
; next one we open gets it.  And if its session's sound is playing, it stops
; (see close_sound); with one console, sessions share it, so it doesn't close
; when one ends.
;
dcc1:	call	chk_opt			; one console only?
	jc	dcc1c			; yes
	call	close_focus		; (see con_opt)
	call	close_sound
dcc1c:	cmp	[ct_focus],cx		; is there another context?
	jne	dcc2			; yes, and it has focus
	sub	ax,ax
	mov	[ct_focus],ax		; no, so none has focus
	mov	[kbd_focus],ax
;
; Remove the context from our chain.
;
; Clear the context first, because ddvkd_int10 must still find it in our chain
; (see chk_context); otherwise, the BIOS would clear whichever page is active.
;
dcc2:	push	ds
	mov	ds,cx
	push	cx
	mov	cl,0			; clear the entire context
	call	scroll
	pop	ax			; AX = context to free
	pop	ds
	push	ds
	mov	bx,offset ct_head	; DS:BX -> 1st context
dcc3:	mov	cx,[bx].CT_NEXT
	ASSERT	NZ,<test cx,cx>
	jcxz	dcc4			; context not found
	cmp	cx,ax
	je	dcc4
	mov	ds,cx
	ASSUME	DS:NOTHING
	sub	bx,bx			; DS:BX -> next context
	jmp	dcc3			; keep looking
dcc4:	mov	cx,es:[CT_NEXT]		; move this context's CT_NEXT
	mov	[bx].CT_NEXT,cx		; to the previous context's CT_NEXT
	pop	ds
	ASSUME	DS:CODE
;
; We are now free to free the context segment in ES (and its virtual page's
; buffer, if no other context is on that page), once its adapter is
; displaying another context's page, if its own page is now empty.
;
	call	chk_opt			; one console only?
	jc	dcc5			; yes, so it has no virtual page
	call	show_other		; (see con_opt)
	call	free_vbuf		; (see con_opt)
dcc5:	call	free_ctx

dcc7:	pop	es

	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	ddvkd_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; free_ctx
;
; Frees a context's memory, and its video memory selector, if any (whose
; sessions are all gone).
;
; Inputs:
;	ES = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, ES
;
; Called by:
;	ddvkd_close, get_vbuf (via free_seg)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	free_ctx
	mov	bx,es:[CT_SLOT]
	test	bx,bx			; is there a selector?
	jz	free_seg		; no
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU	; free it (by its ID)
	DEFLBL	free_seg,near		; (see get_vbuf)
	mov	cx,es
	mov	es,cs:[0].DDH_DATA	; (ES can't hold the block being freed)
	jmp	short free_buf
ENDPROC	free_ctx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; alloc_sys
;
; Contexts and virtual page buffers are owned by the system, rather than by
; the program that opens a context (eg, START), since they outlive it.
;
; Inputs:
;	DI = length
;
; Outputs:
;	Carry clear if successful, AX = segment (or selector)
;
; Modifies:
;	AX
;
; Called by:
;	ddvkd_open, gfx_setmode, set_font
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	alloc_sys
	push	bx
	push	cx
	push	dx
	push	si			; (ddvkd_open's con_place index)
	sub	si,si			; SI:DI = length
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,CPU_ALLOC SHL 8	; AL = 0 (a GDT data selector)
	call	far ptr DDINT_CPU
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	alloc_sys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; free_buf
;
; Frees a context or a virtual page buffer.
;
; Inputs:
;	CX = context or virtual page buffer (from alloc_sys), which DS and ES
;	must not hold (since CPU reloads them)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	free_ctx, free_vbuf, gfx_end, set_font, swap_now
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	free_buf
	mov	dx,-1			; DX = -1 means CX is a segment
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU
	ret
ENDPROC	free_buf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_none
;
; Handler for unimplemented functions.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	Carry set, DDP_STATUS = DDERR_UNKCMD error
;
; Modifies:
;	None
;
; Called by:
;	CMDTBL, ddvkd_getmode, ddvkd_init, ddvkd_scroll, ddvkd_setmode,
;	ddvkd_traps, gfx_request, gfx_setmode, IOCTBL, set_font
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_none
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	stc
	ret
ENDPROC	ddvkd_none

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_inflush
;
; Discards the context's keyboard type-ahead, which can only be in the BIOS
; keyboard buffer if the context has focus.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	DDP updated
;
; Modifies:
;	AX
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_inflush
	mov	ax,es:[di].DDP_CONTEXT
	cmp	ax,[kbd_focus]		; does the context have the keyboard?
	jne	dif9			; no
	push	ds
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	cli
	mov	ax,[BUFFER_TAIL]
	mov	[BUFFER_HEAD],ax	; the buffer is now empty
	sti
	mov	ds,es:[di].DDP_CONTEXT
	call	kbd_update
	pop	ds
	ASSUME	DS:CODE
dif9:	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	ddvkd_inflush

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_outflush
;
; Ends the context's pause (see check_hotkey), if any; VKD output isn't
; buffered, so there's nothing to discard.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	DDP updated
;
; Modifies:
;	AX
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_outflush
	mov	ax,es:[di].DDP_CONTEXT
	test	ax,ax			; is there a context?
	jz	dof9			; no
	push	ds
	mov	ds,ax
	ASSUME	DS:NOTHING
	and	ds:[CT_STATUS],NOT CTSTAT_PAUSED
	pop	ds
	ASSUME	DS:CODE
dof9:	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	ddvkd_outflush

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_int10 (BIOS video services)
;
; Originally, the plan was to ignore apps that issue INT 10h and support only
; "well-behaved" apps that use DOS/CONSOLE interfaces, but we can't ignore the
; INT 10h functions we issue ourselves (like mode changes and scrolls), so we
; now perform BIOS data context switching on all INT 10h calls.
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
;	ddvkd_init, ddvkd_vid
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddvkd_int10,far
;
; We preserve the original AX for inspection after the call (but we still
; return the updated AX), and we preserve BP, which has the added benefit of
; fixing an INT 10h "bug" where certain functions would trash BP, and makes
; it easier for this code to access data on the stack.
;
; The BIOS says for INT 10h:
;
;	CS,SS,DS,ES,BX,CX,DX PRESERVED DURING CALL
;	ALL OTHERS DESTROYED
;
; but in fact, SI, DI, and flags are explicitly preserved as well, BP is
; trashed by only a few functions (scroll and graphics read), and virtually
; no other BIOS services alter BP.  So rather than let this odd behavior
; expose us to potential bugs downstream, we preserve BP, too.
;
	push	bp
	push	ax
;
; BIOS locking prevents focus switches and DOS locking prevents session
; switches, both of which are problematic in the middle of certain INT 10h
; operations, especially mode changes and scrolls.  Originally, the scroll
; function issued its own locks, but locking at this level makes that
; unnecessary now.
;
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
;
; BASIC-DOS programs have no reason to call INT 10h (and at ring 3, they
; can't), and the BIOS knows only about the screen (eg, it can't draw on a
; virtual page, and its cursor calls change the cursor that's displayed), so
; a session whose context doesn't have focus waits here until it does (see
; wait_focus).  Our own calls on
; behalf of a context (bios_ctx) and calls made while the BIOS is locked (eg,
; by the BIOS itself, in the middle of another INT 10h) never wait.  If the
; wait is interrupted (eg, by KILL), we return without calling the BIOS.
;
	cmp	[bios_ctx],0		; is this one of our own calls?
	jne	i10v			; yes
	cmp	[bios_lock],0		; is the BIOS locked?
	jne	i10v			; yes
;
; Getting the mode only reads the context's BIOS data (see update_biosdata),
; so it never waits either (eg, MOUSE asking for the mode of a session whose
; console is hidden; see get_mode in moudev.asm).
;
	cmp	ah,VIDEO_GETMODE	; getting the mode?
	je	i10v			; yes
i10u:	call	get_sesctx		; is the session's context ours?
	jz	i10v			; no
	call	wait_focus
	je	i10v			; no wait was needed
	jnc	i10u			; the wait ended, so check again
	pop	ds
	pop	ax
	pop	bp
	iret
i10v:	inc	[bios_lock]
;
; DOSUTIL LOCK has been updated to return the active session's CONSOLE
; context in AX.  However, during system initialization, that context may
; not exist yet, and if the session's CONSOLE is another device (eg, COM1),
; then the context isn't ours either.
;
	mov	ah,DOS_UTL_LOCK
	call	far ptr DDINT_UTIL	; ensure EQUIP_FLAG remains stable
	cmp	[bios_ctx],0		; is a specific context requested?
	je	i10y			; no
	mov	ax,[bios_ctx]		; yes (see scroll)
	mov	[bios_ctx],0
i10y:	pop	ds
	ASSUME	DS:NOTHING
	call	chk_context		; zero AX if the context isn't ours
	push	ax			; save the context segment
	test	ax,ax			; is it valid?
	jz	i10a			; no
	push	ds			; yes
	mov	ds,ax			; load it
	mov	bp,sp
	cmp	byte ptr [bp+5],VIDEO_SETMODE	; setting a video mode?
	jne	i10z			; no
	call	chk_opt			; one console only?
	jc	i10z			; yes (see con_opt)
	call	set_pmode		; can the mode be set in place?
	jnc	i10p			; yes, and it has been
	call	save_screen		; no (see save_screen)
i10z:	call	update_biosdata		; returns current EQUIP_FLAG
	pop	ds

i10a:	push	ax			; save EQUIP_FLAG
	mov	bp,sp
;
; Each context has a page of its own, and selecting another would display
; some other context's page, so we ignore VIDEO_SETPAGE, unless the context
; is using the entire screen (see mode_ctx).
;
	cmp	byte ptr [bp+5],VIDEO_SETPAGE
	jne	i10d
	mov	ax,[bp+2]		; AX = context
	test	ax,ax			; is it ours?
	jz	i10d			; no
	cmp	ax,[mode_ctx]
	mov	ax,[bp+4]		; AX = caller's AX
	jne	i10e			; ignore it
i10d:	mov	ax,[bp+4]		; AX = caller's AX
	mov	bp,[bp+6]		; BP = caller's BP

	pushf
	call	[video_int]		; issue the original INT 10h

i10e:	mov	bp,sp
	xchg	[bp+4],ax		; update AX return value on stack
	cmp	word ptr [bp+2],0	; is the context segment valid?
	je	i10x			; no
	push	ds			; yes
	mov	ds,[bp+2]		; load it
	cmp	ah,VIDEO_SETMODE	; did the caller set a video mode?
	mov	ax,[bp]			; AX = EQUIP_FLAG from update_biosdata
	jne	i10b			; no
	call	update_mode		; yes (see update_mode)
	jmp	short i10c
i10b:	call	update_context
i10c:	pop	ds

i10x:	pop	ax			; clean up the stack
	pop	ax			; (eg, ADD SP,4)
;
; Unlock the BIOS before the session, because unlocking the session can end
; the program (eg, after a CTRL-BREAK during the BIOS call; see int_leave).
;
	call	unlock_bios
	mov	ah,DOS_UTL_UNLOCK
	call	far ptr DDINT_UTIL	; unlock the current session

	pop	ax
	pop	bp
	iret
;
; set_pmode set the mode without the BIOS, so there's no more to do.
;
i10p:	pop	ds
	push	ax			; (i10x removes two words)
	jmp	i10x
ENDPROC	ddvkd_int10

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddvkd_int29 (handler for INT_FASTCON: fast console I/O)
;
; The handler for INT_FASTCON (fast console output), which writes to the
; context with focus.
;
; Inputs:
;	AL = character to display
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
DEFPROC	ddvkd_int29,far
	push	dx
	mov	dx,[ct_focus]		; for now, use the context with focus
	test	dx,dx
	jnz	i29a
	call	write_char
	jmp	short i29b
i29a:	push	es
	mov	es,dx
	call	write_context
	pop	es
i29b:	pop	dx
	iret
ENDPROC	ddvkd_int29

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; add_packet
;
; Adds a request packet to the chain of waiting packets, and waits until its
; conditions are satisfied.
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
;	ddvkd_ioctl, ddvkd_read, ddvkd_write, gfx_request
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
; (for a READ packet) or when the context is unpaused (for a WRITE packet).
;
	push	dx
	mov	dx,es			; DX:DI -> packet (aka "wait ID")
	mov	ah,DOS_UTL_WAIT
	call	far ptr DDINT_UTIL	; wait on DX:DI (see int_util)
	jnc	ap9
;
; The wait was interrupted (eg, by ABORT or CTRLC), so the packet must be
; removed from the chain.  However, if it's no longer on the chain, then our
; interrupt handler satisfied it after all (eg, it delivered the CTRLC that
; interrupted the wait), so treat that as success.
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

CODE	ends

DATA	segment para public 'DATA'

ddvkd_end	db	16 dup(0)

DATA	ends

	end
