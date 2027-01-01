;
; BASIC-DOS Video and Keyboard (VKD) Device Driver: Fonts
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The driver's code for an EGA or VGA's fonts (see set_font), including what
; programs that load their own need (see set_vgatext and set_bios), which was
; part of vkdvid.asm.  Like the rest of the code after con_opt (see
; vkdvid.asm), only more than one console needs it.
;
	BIOSAPI equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	vkddev.inc

DEV	group	CODE

CODE	segment byte public 'CODE'

	EXTBYTE	<adapters,font_cell,font_rows,mode_hid>
	EXTWORD	<font_seg,mode_ctx,save_seg>
	EXTLONG	<video_int>
	EXTNEAR	<alloc_sys,ddvkd_none,free_buf,get_frame,kbd_update>
	EXTNEAR	<update_cursor,video_ctx>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_font (IOCTL_SETFONT)
;
; Gives an EGA or VGA's 25-row text modes a font of our own (eg, from MODE
; FONT), which we keep in system memory and load after every mode set (see
; load_font), until a request with no lines returns the adapter's own font.
; A BASIC string holds at most 255 bytes, so a font can arrive in pieces:
; each has the lines of characters DL and up, and the font is loaded once
; it has its last character (FFh).  A font with fewer lines than the
; adapter's characters (14 on an EGA, 16 on a VGA) gets blank lines above and
; below each character, except that a line-drawing or block character
; (B0h-DFh) repeats its top and bottom lines, so it still meets its
; neighbors.
;
; Or if bit 7 of DH is set, the font is for as many rows as the adapter's scan
; lines have room for (font_rows), so it's kept as it is, and only a mode set
; that asks for those rows loads it (see ddvkd_setmode and load_rows); until
; then, and in other consoles, 25-row modes use the adapter's own font.  Such
; a font has at least 8 lines, for 50 rows at most.  There's only one font at
; a time, whichever kind it is.  The only console has no fonts (see
; ddvkd_init).
;
; The font's name (eg, for MODE to display; see get_font) comes before its
; lines, in a request of its own once it's loaded, with bit 7 of DH set and no
; lines; until then, it's "?".
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_ADDR -> the characters' lines)
;	CX = length of the lines
;	DL = first character
;	DH = lines per character (0 for the adapter's own font), with bit 7
;	set for a font with rows of its own, or if there are no lines, for
;	the font's name (CX < FONT_NAME)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear if successful
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	IOCTBL
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_font
	test	[adapters],ADAPTER_EGA	; is there an EGA or VGA?
	jz	fn1			; no
	cmp	ds:[CT_PORT].LB,0B4h	; is the context on it?
	jne	fn2			; yes
fn1:	test	dh,dh			; the adapter's own font?
	jz	fn1a			; yes, so there's no more to do
fn1c:	jmp	ddvkd_none
;
; Save the font's name, if there's a font, and the name isn't too long.
;
fn1b:	test	al,al			; is this a name?
	jnz	fn1			; no
	mov	ax,[font_seg]
	test	ax,ax
	jz	fn1
	cmp	cx,FONT_NAME
	jae	fn1
	push	di
	push	ds
	push	es
	lds	si,es:[di].DDPRW_ADDR	; DS:SI -> the name
	mov	es,ax
	sub	di,di			; ES:DI -> our copy (carry is clear)
	rep	movsb
	mov	es:[di],cl		; (end it with a null)
	pop	es
	pop	ds
	pop	di
fn1a:	ret

fn2:	mov	ax,VIDEO_GETDCC
	pushf
	call	[video_int]
	mov	bx,(14 SHL 8) OR 1	; BH = an EGA's lines, BL = its font
	cmp	al,1Ah			; a VGA?
	jne	fn3			; no
	mov	bx,(16 SHL 8) OR 4	; yes
fn3:	mov	al,dh
	and	al,7Fh			; AL = the font's lines
	cmp	al,bh			; more than the adapter's?
	ja	fn1			; yes
	cmp	al,dh			; a font with rows of its own?
	je	fn3b			; no
	cmp	al,bh			; yes, so it must have fewer lines
	je	fn1
	cmp	al,8			; but no fewer than 8
	jb	fn1b			; (or it has none, just a name)
fn3b:	push	di
	push	es
	push	bp
	push	ds
	lds	si,es:[di].DDPRW_ADDR	; DS:SI -> the characters' lines
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	test	dh,dh			; the adapter's own font?
	jnz	fn4			; no
	sub	cx,cx
	mov	[font_cell],cl		; (no font; see set_rows)
	mov	[font_rows],cl
	xchg	cx,[font_seg]		; CX = our font, if any
	jcxz	fn3a
	call	free_buf
fn3a:	mov	al,bl
	mov	ah,VIDEO_FONT SHR 8	; AX = function for the adapter's font
	mov	bl,0			; (font block 0)
	jmp	fn7
fn10:	pop	ds
	pop	bp
	pop	es
	pop	di
	jmp	fn1c
fn4:	mov	bp,cx			; BP = length of the lines
	mov	ax,[font_seg]
	test	ax,ax			; do we have a font yet?
	jnz	fn5			; yes
	mov	ah,bh
	mov	al,FONT_NAME
	xchg	di,ax			; DI = length of name + 256 characters
	call	alloc_sys		; AX = its segment
	jc	fn10
	mov	[font_seg],ax
fn5:	push	ax
	mov	al,0
	test	dh,dh			; does it have rows of its own?
	jns	fn5a			; no
	and	dh,7Fh
	mov	al,25
	mul	bh			; AX = the adapter's scan lines
	div	dh			; AL = the font's rows
	mov	bh,dh			; BH = its lines (so none are added)
fn5a:	mov	[font_rows],al
	mov	[font_cell],bh
	pop	es			; ES = the font's segment
	ASSUME	ES:NOTHING
	mov	al,dl
	mul	bh
	xchg	di,ax
	test	di,di			; the first character?
	jnz	fn5b			; no
	mov	word ptr es:[di],'?'	; yes, so the font has no name yet
fn5b:	add	di,FONT_NAME		; ES:DI -> character DL's lines
	sub	bh,dh			; BH = lines to add
	mov	bl,bh
	shr	bl,1			; BL = lines above
	sub	bh,bl			; BH = lines below
	mov	ch,0
fn6:	mov	al,dh
	cbw
	sub	bp,ax			; lines for another character?
	jb	fn8			; no
	mov	al,dl
	sub	al,0B0h
	cmp	al,30h			; a line-drawing or block character?
	sbb	ah,ah			; AH = FFh if so
	mov	al,[si]
	and	al,ah			; AL = its top line, or 0
	mov	cl,bl
	rep	stosb
	mov	cl,dh
	rep	movsb
	mov	al,[si-1]
	and	al,ah			; AL = its bottom line, or 0
	mov	cl,bh
	rep	stosb
	inc	dl			; was that the last character?
	jnz	fn6			; no
	cmp	[font_rows],0		; yes; does it have rows of its own?
	jne	fn8			; yes, so wait for a mode with them
	call	font_regs		; no, so load the font
;
; The font is loaded now if the adapter is in a 25-row text mode (ie, no
; context has another mode), or otherwise when one is set (see load_font).
;
fn7:	pop	ds			; DS = CONSOLE context again
	cmp	[mode_ctx],0		; does a context have another mode?
	jne	fn9			; yes
	call	video_ctx
	jmp	short fn9
fn8:	pop	ds
fn9:	pop	bp
	pop	es
	pop	di
	clc
	ret
ENDPROC	set_font

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_font (IOCTL_GETMODE, with CL = 6)
;
; Returns a character of our font's name (see set_font), if the context is
; using it: a font for 25 rows is for any context with no more than that, and
; one with rows of its own is for a context with those rows, or if it has 8
; lines, with any number over 25 (see load_rows).  Interrupts are off so that
; another session can't free the font.
;
; Inputs:
;	DX = character's position (0 for the first)
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear, DX = character, or 0 if there are no more (or there's no
;	name, because the context is using its adapter's own font)
;
; Modifies:
;	AX, BX, CX, DX, DS
;
; Called by:
;	gfx_getmode
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_font
	mov	bx,dx
	and	bx,FONT_NAME - 1	; BX = position
	sub	dx,dx
	cmp	ds:[CT_PORT].LB,0B4h	; is the context on an MDA?
	je	gfn9			; yes
	mov	al,ds:[CT_CONDIM].HB
	inc	ax			; AL = rows
	cli
	mov	cl,[font_cell]		; CL = the font's lines
	mov	ch,[font_rows]		; CH = its rows, if it has its own
	jcxz	gfn8			; no font
	cmp	al,ch			; are these the font's rows?
	je	gfn2			; yes
	cmp	al,25			; more than 25?
	ja	gfn1			; yes
	test	ch,ch			; no, so is the font for 25?
	jz	gfn2			; yes
	jmp	short gfn8
gfn1:	cmp	cl,8			; does it have 8 lines?
	jne	gfn8			; no
gfn2:	mov	ds,[font_seg]
	mov	dl,[bx]
gfn8:	sti
gfn9:	clc
	ret
ENDPROC	get_font

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_font
;
; Loads our font (see set_font) after the BIOS has set a 25-row mode (see
; set_rows), if it's a text mode, since every mode set loads the BIOS's font,
; and if the font is for 25 rows.
;
; Inputs:
;	DS = CONSOLE context (whose mode the BIOS just set)
;	ES = BIOS
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, ES
;
; Called by:
;	set_rows
;
	ASSUME	CS:CODE, DS:NOTHING, ES:BIOS, SS:NOTHING
DEFPROC	load_font
	cmp	[CRT_MODE],MODE_CO80	; a text mode (0-3)?
	ja	lf9			; no
	cmp	[font_rows],0		; does the font have rows of its own?
	jne	lf9			; yes
	push	cx
	push	dx
	push	bp
	call	font_regs
	pushf
	call	[video_int]
	pop	bp
	pop	dx
	pop	cx
lf9:	ret
ENDPROC	load_font

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_rows
;
; Loads our font (see set_font) after the BIOS has set a text mode for more
; than 25 rows (see set_rows), if the font has those rows, which the BIOS then
; gives us.  An 8-line font replaces the BIOS's 8x8 font for any rows (eg, for
; a VGA's 43 or 60 rows, since they have 350 or 480 scan lines, not 400).
;
; Inputs:
;	CH = rows
;	DS = CONSOLE context (whose mode the BIOS just set)
;
; Outputs:
;	Carry clear if the font was loaded, set if it doesn't have the rows
;
; Modifies:
;	AX, BX, ES
;
; Called by:
;	set_rows
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	load_rows
	cmp	ch,[font_rows]		; are these the font's rows?
	je	lr1			; yes
	cmp	[font_cell],8		; no, but does it have 8 lines?
	stc
	jne	lr9			; no
lr1:	push	cx
	push	dx
	push	bp
	call	font_regs
	mov	al,VIDEO_FONTROWS AND 0FFh
	pushf
	call	[video_int]
	mov	cx,ds:[CT_DEFTYPE]	; the mode set the cursor's type, too
	call	fit_cursor		; (see update_mode)
	mov	ah,VIDEO_SETCTYPE
	pushf
	call	[video_int]
	pop	bp
	pop	dx
	pop	cx
	clc
lr9:	ret
ENDPROC	load_rows

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rows_60
;
; Gives a VGA text mode 480 scan lines, and so 60 rows of 8-line characters,
; after set_rows has given it 50 (with 400 scan lines).  A VGA's BIOS has no
; more than 400 for text, so this sets the vertical timing of mode 12h (which
; is 60Hz instead of 70Hz) and its sync polarity, which tells a monitor how
; many scan lines there are, and updates the BIOS data to match.  The next
; mode set, whoever sets it, replaces all of that.
;
; Inputs:
;	DS = CONSOLE context (whose mode the BIOS just set)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, ES
;
; Called by:
;	set_rows
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	rows_60
	push	dx
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	mov	[EGA_MISC_INFO-3],59	; (the last row)
	mov	al,(60 - 50) * 2
	mul	[CRT_COLS].LB
	add	[CRT_LEN],ax		; the BIOS's page size grows, too
	ASSUME	ES:NOTHING
	mov	dx,ds:[CT_PORT]		; DX = CRTC's port (3D4h)
	mov	bx,offset CRTC_480
r61:	mov	ax,cs:[bx]
	out	dx,ax
	inc	bx
	inc	bx
	cmp	ah,8Ch			; was that the last one?
	jne	r61			; no
	mov	dl,0CCh
	in	al,dx			; AL = miscellaneous output register
	and	al,0Dh			; keep its port and clock bits
	or	al,0E2h			; (bits 6-7 = 480 scan lines)
	mov	dl,0C2h
	out	dx,al
	pop	dx
	ret
ENDPROC	rows_60
;
; The CRTC registers that rows_60 sets (register, value), from mode 12h.  Bit
; 7 of register 11h protects registers 0-7, so it's cleared first, and set
; again last.
;
CRTC_480	db	11h,0Ch, 06h,0Bh, 07h,3Eh, 10h,0EAh
		db	12h,0DFh, 15h,0E7h, 16h,04h, 11h,8Ch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; font_cursor
;
; If the context has the rows of our font (see set_font), converts a cursor
; type for 8-line characters to the font's lines, since the BIOS's cursor
; emulation is off (see set_rows): the bottom scan line moves down by the
; difference, and so does the top one, unless it's in the top half.
; fit_cursor does that whatever the context's rows are.
;
; Inputs:
;	CX = cursor type (CH = top scan line, CL = bottom scan line)
;	DS = CONSOLE context
;
; Outputs:
;	CX = cursor type
;
; Modifies:
;	AX, CX
;
; Called by:
;	load_rows (fit_cursor), set_curtype
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	font_cursor
	mov	al,ds:[CT_CONDIM].HB
	inc	ax			; AL = rows
	cmp	al,[font_rows]		; the font's rows?
	jne	fc9			; no
	DEFLBL	fit_cursor,near
	mov	al,[font_cell]
	sub	al,8			; AL = lines more than 8
	add	cl,al
	cmp	ch,4			; top scan line in the top half?
	jb	fc9			; yes
	add	ch,al
fc9:	ret
ENDPROC	font_cursor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; font_regs
;
; Sets the inputs of VIDEO_FONT for our font (see set_font).
;
; Inputs:
;	None
;
; Outputs:
;	AX = VIDEO_FONT, BH = lines per character, BL = 0 (font block 0)
;	CX = 256 characters, DX = 0 (the first), ES:BP -> our font
;
; Modifies:
;	AX, BX, CX, DX, BP, ES
;
; Called by:
;	load_font, load_rows, set_font
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	font_regs
	mov	es,[font_seg]
	mov	bp,FONT_NAME		; ES:BP -> our font (after its name)
	mov	cx,256			; CX = all its characters
	sub	dx,dx			; DX = the first
	mov	bh,[font_cell]		; BH = their lines
	mov	bl,0			; (font block 0)
	mov	ax,VIDEO_FONT
	ret
ENDPROC	font_regs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_vgatext
;
; Gives an EGA or VGA to the context's programs in a text mode, as if it were
; one of the adapter's graphics modes (0Dh-13h): the context has the screen
; (see mode_ctx), from the adapter's first page, its video memory selector has
; all of the adapter's memory (see set_slot), its session has the video ports
; (see set_vio), and a switch to another context saves all of the adapter's
; state (see hide_vga).  CT_MODE is the mode plus MODE_ADAPTER, which is why
; every check for those graphics modes includes it, and CT_ROWS tells
; set_rows to set that, once the BIOS has set the mode.  V86 does this when a
; machine's program loads a font itself, for example.
;
; Neither this nor end_vgatext, which takes the adapter back, clears the
; context's text (bit 7 tells the BIOS that, too; see move_text); setting any
; other mode takes the adapter back, too, and does.
;
; Inputs:
;	AH = VIDEO_SETMODE, AL = mode (0-3) + MODE_ADAPTER
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	ddvkd_setmode, set_bios (end_vgatext)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_vgatext
	cmp	al,ds:[CT_MODE]		; does it have the adapter already?
	je	svt9			; yes (and carry is clear)
	push	ds:[CT_CURPOS]
	mov	ds:[CT_ROWS],MODE_ADAPTER
	call	video_ctx
	mov	al,0
	call	move_text
	jmp	short svt1
	DEFLBL	end_vgatext,near
	push	ds:[CT_CURPOS]
	push	ax
	mov	al,1
	call	move_text
	pop	ax
	call	video_ctx
svt1:	pop	dx
	cmp	ds:[CTO_DIM],(25 SHL 8) OR 80
	je	svt2
	mov	dx,ds:[CT_CURMIN]	; (its text didn't move)
svt2:	jmp	update_cursor		; (which also clears carry)
svt9:	ret
ENDPROC	set_vgatext

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; move_text
;
; Moves the text of a context with a page of its own between that page, which
; is in the copy of the adapter's memory (see save_screen), if there is one,
; and the adapter's first page (see set_vgatext).  It leaves blank cells where
; the text was, unless it's the same page.
;
; Inputs:
;	AL = 0 to move it to the first page, 1 to move it back
;	DS = CONSOLE context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	set_vgatext
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	move_text
	cmp	ds:[CTO_DIM],(25 SHL 8) OR 80
	jne	mvt9			; (the context shares its page)
	cmp	[mode_hid],0		; is the context hidden?
	jne	mvt9			; yes (the first page is another's)
	push	si
	push	di
	push	ds
	push	es
	xchg	bx,ax			; BL = direction
	call	get_frame
	mov	dx,ax			; AX:SI -> the first page
	sub	si,si
	mov	cx,[save_seg]
	jcxz	mvt1
	mov	dx,cx
mvt1:	mov	bh,ds:[CTO_PAGE]
	mov	cl,4
	shl	bh,cl
	test	bl,bl			; to the first page?
	mov	bl,0
	mov	di,bx			; DX:DI -> the context's page
	jnz	mvt2			; no
	xchg	ax,dx
	xchg	si,di
mvt2:	mov	ds,ax
	mov	es,dx
	mov	cx,80 * 25
	cld
mvt3:	mov	ax,0720h
	xchg	ax,[si]
	inc	si
	inc	si
	stosw
	loop	mvt3
	pop	es
	pop	ds
	pop	di
	pop	si
mvt9:	ret
ENDPROC	move_text

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_bios
;
; The rest of ddvkd_setkeys, for a request with CL bit 1 set, or one that
; ends the updates, which means that the program whose BIOS data it was (a
; V86 machine) has ended, normally or not (eg, DOS's reset_keys after a
; CTRL-ALT-DEL): if it left the context in one of an EGA or VGA's graphics
; modes (0Dh-13h), whose registers its programs set themselves, the context
; gets its original mode again, so that it can display text (and be hidden).
;
; Inputs:
;	CL bit 1 = 1 for BIOS data to update (DX = selector), 0 for none
;	DS = CONSOLE context
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	ddvkd_setkeys
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_bios
	mov	bx,ds:[CT_BIOS]
	test	cl,2			; BIOS data to update?
	jnz	sbi2			; yes
	test	bx,bx			; no, so were we updating any?
	jz	sbi9			; no
	mov	ds:[CT_BIOS],0
	sub	cx,cx			; (one selector)
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU
	mov	ah,VIDEO_SETMODE
	mov	al,ds:[CT_MODE]
	cmp	al,0Dh			; in one of those graphics modes?
	jb	sbi9			; no
	test	al,al			; or a text mode with the adapter?
	js	sbi1			; yes
	mov	al,ds:[CTO_MODE]
	call	video_ctx		; (see update_mode and release_mode)
	jmp	short sbi9
sbi1:	call	end_vgatext		; (which keeps its text)
	jmp	short sbi9
sbi2:	test	bx,bx			; are we updating it already?
	jnz	sbi9			; yes
	push	si
	push	di
	mov	bx,dx
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL
	call	far ptr DDINT_CPU	; DX:CX = the address of its memory
	jc	sbi8			; (there are no selectors in real mode)
	add	cx,BIOS_DATA
	adc	dx,0
	sub	si,si
	mov	di,300h			; SI:DI = length (see kbd_scan)
	mov	ax,CPU_MAP SHL 8	; (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = selector for its BIOS data
	jc	sbi8
	mov	ds:[CT_BIOS],ax
	call	kbd_update
sbi8:	pop	di
	pop	si
sbi9:	clc
	ret
ENDPROC	set_bios

CODE	ends

	end
