;
; BASIC-DOS Graphics Components Library
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; GFX.DLL is an NE library (see GFX.DEF) of drawing functions for the VGA's
; mode 12h (640x480, 16 colors, four planes), which the session manager
; (SM.EXE) uses, and the start of a library of graphical components.  Every
; program shares its code, and each session has its own copy of its data
; (see ne_inst), so a session's console and font are set once (GFXINIT), for
; all of the session's programs.
;
; The functions are far procedures that use the Pascal calling convention,
; as OS/2's do (see DOSCALLS.ASM): the caller pushes the parameters in the
; order they're listed (a far pointer's selector first), the function removes
; them, and it returns its result (if any) in AX, preserving BP, SI, DI, DS,
; and ES, as Microsoft C requires.  Drawing uses the graphics controller's
; ports, which CPU$ lends to the session whose console has the screen in one
; of the EGA or VGA's graphics modes (see SETLDT_VIDEO), and which the
; drawing functions use at ring 2 (see IOPL_TEXT), and the console's video
; memory selector (see IOCTL_GETMODE).  Every drawing function writes with
; set/reset enabled for all four planes, so a write's data doesn't matter: a
; read-modify-write (OR) loads the latches, and the bit mask register picks
; the pixels that get the set/reset color.
;
	DOSFUNC equ 1
	include	macros.inc
	include	dosapi.inc
	include	devapi.inc
	include	sm.inc

	.286p

_DATA	segment word public 'DATA'
vsel	dw	0		; video memory selector (see GFXINIT)
fnt_sel	dw	0		; the 8x8 font (see GFXINIT)
fnt_off	dw	0
FONT_AB	db	30h,78h,0CCh,0CCh,0FCh,0CCh,0CCh,00h	; "A" in the 8x8 font
	db	0FCh,66h,66h,7Ch,66h,66h,0FCh,00h	; and "B"
FNT_PATH db	"?:\BD\FNT\IBM-0808.FNT",0	; (the system drive's)
_DATA	ends
_BSS	segment word public 'BSS'
fnt_buf	db	FNT_LEN dup(?)	; the font, if FNT_PATH has it
_BSS	ends

DGROUP	group	_DATA,_BSS

CODE	segment word public 'CODE'

	ASSUME	CS:CODE, DS:DGROUP, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXINIT (int GfxInit(void), ordinal 1)
;
; Gets the video memory selector of STDOUT's console (in the mode that it's
; in now, which must be SM_MODE) and an 8x8 font: IBM-0808.FNT in the system
; drive's BD\FNT folder (FNT_PATH), where BASIC-DOS keeps its fonts, or else
; the VGA's own, which is in its ROM: ring 3 can't ask the BIOS where (INT
; 10h function 1130h), so we look for the glyphs of "A" and "B" (FONT_AB) in
; a read-only selector for the ROM (see DOS_UTL_MAPSEG), and the font is 41h
; glyphs before them.
;
; Inputs:
;	None
;
; Outputs:
;	AX = 0, or -1 if it can't
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXINIT,FAR
	push	si
	push	di
	push	ds
	push	es
	mov	ax,DGROUP
	mov	ds,ax
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETMODE
	mov	bx,STDOUT
	mov	cl,1			; (its video memory selector)
	int	21h			; DX = selector
	jc	gi8
	mov	[vsel],dx
	mov	ax,DOS_MSC_GETSWC OR 4
	int	21h			; DH = system drive letter
	mov	[FNT_PATH],dh
	mov	dx,offset FNT_PATH
	mov	ax,DOS_HDL_OPENRO
	int	21h			; AX = handle
	jc	gi1
	xchg	bx,ax
	mov	cx,FNT_LEN
	mov	dx,offset fnt_buf
	mov	ah,DOS_HDL_READ
	int	21h			; AX = bytes read
	jnc	gi0
	sub	ax,ax			; (none, if the read failed)
gi0:	xchg	si,ax			; SI = bytes read
	mov	ah,DOS_HDL_CLOSE
	int	21h
	cmp	si,FNT_LEN		; is it the whole font?
	jne	gi1			; no
	mov	[fnt_sel],ds
	mov	[fnt_off],offset fnt_buf
	jmp	short gi7
gi1:	mov	ax,(DOS_UTL_MAPSEG SHL 8) OR 0
	mov	bx,0C000h
	int	INT_DOSUTIL		; AX = the ROM's selector
	jc	gi8
	mov	es,ax
	sub	di,di
	mov	dx,8000h - 16		; DX = bytes to look through
	cld
gi2:	push	di
	mov	si,offset FONT_AB
	mov	cx,16
	repe	cmpsb			; the glyphs here?
	pop	di
	je	gi3			; yes
	inc	di
	dec	dx
	jnz	gi2
gi8:	mov	ax,-1
	jmp	short gi9
gi3:	sub	di,41h * 8
	mov	[fnt_sel],es
	mov	[fnt_off],di
gi7:	sub	ax,ax
gi9:	pop	es
	pop	ds
	pop	di
	pop	si
	ret
ENDPROC	GFXINIT

CODE	ends

;
; The drawing functions are in a segment of their own, which GFX.DEF marks
; IOPL: with ring 3 programs, it runs at ring 2, where it can use the video
; ports while they're lent to its session, and programs call it through call
; gates (see ne_imp), each of which copies the parameter words that GFX.DEF
; gives its function onto the session's ring 2 stack.  Nothing here may call
; DOS, which ring 2 can't, and any pointer a program passes is used only to
; read, with the caller's RPL (ARPL), so that a program can't read ring 2's
; memory through it.
;
IOPL_TEXT segment word public 'CODE'

	ASSUME	CS:IOPL_TEXT, DS:DGROUP, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXFILL (void GfxFill(int x, int y, int w, int h, int color), ordinal 2)
;
; Fills a rectangle with a color.  The bit mask is set once for each column
; of bytes: the left one, the whole bytes between, and the right one.
;
; Inputs:
;	[BP+14] = x, [BP+12] = y, [BP+10] = w, [BP+8] = h, [BP+6] = color
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	GFXTEXT, programs (GFX import)
;
DEFPROC	GFXFILL,FAR
	push	bp
	mov	bp,sp
	push	si
	push	di
	push	ds
	push	es
	mov	ax,DGROUP
	mov	ds,ax
	mov	ax,[bp+12]
	mov	cx,SM_ROWBYTES
	mul	cx
	xchg	di,ax			; DI = the first row's offset
	mov	ah,[bp+6]
	call	set_color		; (and DX = VGA_GCIDX)
	mov	es,[vsel]
	mov	bx,[bp+14]		; BX = x
	mov	cx,[bp+10]		; CX = width
	jcxz	gf9
	add	cx,bx
	dec	cx
	mov	si,cx			; SI = the last pixel's x
	mov	cl,bl
	and	cl,7
	mov	al,0FFh
	shr	al,cl			; AL = the left byte's mask
	mov	cx,si
	and	cl,7
	mov	ah,80h
	sar	ah,cl			; AH = the right byte's mask
	shr	bx,3
	shr	si,3
	add	di,bx			; DI -> the left byte
	sub	si,bx			; SI = # of bytes after it
	jnz	gf1
	and	al,ah			; (there's one byte)
gf1:	mov	cx,[bp+8]		; CX = height
	jcxz	gf9
	xchg	bx,ax			; BL = left mask, BH = right mask
	mov	al,bl
	call	fill_col
	dec	si			; was that the only byte?
	js	gf9			; yes
	jz	gf3			; no, but there's none between
gf2:	inc	di
	mov	al,0FFh
	call	fill_col
	dec	si
	jnz	gf2
gf3:	inc	di
	mov	al,bh
	call	fill_col
gf9:	pop	es
	pop	ds
	pop	di
	pop	si
	pop	bp
	ret	10
ENDPROC	GFXFILL

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fill_col
;
; Writes the set/reset color to the pixels in mask AL of CX rows, from the
; byte at ES:DI down.
;
; Inputs:
;	AL = mask, CX = # of rows, DX = VGA_GCIDX, ES:DI -> top byte
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	GFXFILL
;
DEFPROC	fill_col
	push	cx
	push	di
	mov	ah,al
	mov	al,GC_MASK
	out	dx,ax
fc1:	or	es:[di],al		; (the latches load, then the color)
	add	di,SM_ROWBYTES
	loop	fc1
	pop	di
	pop	cx
	ret
ENDPROC	fill_col

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_color
;
; Makes AH the set/reset color, for all four planes.
;
; Inputs:
;	AH = color
;
; Outputs:
;	DX = VGA_GCIDX
;
; Modifies:
;	AX, DX
;
; Called by:
;	GFXFILL, GFXTEXT
;
DEFPROC	set_color
	mov	dx,VGA_GCIDX
	mov	al,GC_SETRES
	out	dx,ax
	mov	ax,(0Fh SHL 8) OR GC_ENABLE
	out	dx,ax
	ret
ENDPROC	set_color

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXTEXT (void GfxText(int x, int y, char far *s, int fg, int bg),
; ordinal 3)
;
; Draws a string in the 8x8 font at x and y, in color fg on color bg (or on
; what's there, if bg is -1): the background is filled first, so that each
; glyph's rows need only the foreground's writes (two bytes per row, unless
; x is a multiple of 8, when the second byte's mask is empty).
;
; Inputs:
;	[BP+16] = x, [BP+14] = y, [BP+10] = s, [BP+8] = fg, [BP+6] = bg
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXTEXT,FAR
	push	bp
	mov	bp,sp
	mov	ax,[bp+4]		; AX = the caller's CS
	arpl	word ptr [bp+12],ax	; (s gets the caller's RPL)
	push	si
	push	di
	push	ds
	push	es
	mov	ax,DGROUP
	mov	ds,ax
	push	[fnt_sel]		; [BP-10] = the font's selector
	push	[fnt_off]		; [BP-12] = and offset
	mov	ax,[bp+6]
	test	ax,ax			; any background?
	js	gt1			; no
	les	di,[bp+10]
	mov	cx,-1
	mov	al,0
	repne	scasb
	not	cx
	dec	cx
	shl	cx,3			; CX = width
	push	word ptr [bp+16]	; x
	push	word ptr [bp+14]	; y
	push	cx			; w
	mov	ax,8
	push	ax			; h
	push	word ptr [bp+6]		; color
	call	GFXFILL
gt1:	mov	ax,[bp+14]
	mov	cx,SM_ROWBYTES
	mul	cx
	mov	di,[bp+16]
	mov	cx,di
	shr	di,3
	add	di,ax			; DI -> the first glyph's top byte
	and	cl,7			; CL = the glyphs' shift
	mov	ah,[bp+8]
	call	set_color		; (and DX = VGA_GCIDX)
	mov	es,[vsel]
	lds	si,[bp+10]		; DS:SI -> the string
	ASSUME	DS:NOTHING
gt2:	lodsb
	test	al,al			; the end of the string?
	jz	gt9			; yes
	push	ds
	push	si
	mov	ah,0
	mov	si,ax
	shl	si,3
	add	si,[bp-12]
	mov	ds,[bp-10]		; DS:SI -> the glyph
	mov	ch,8
	push	di
gt4:	lodsb
	mov	ah,al
	mov	al,0
	shr	ax,cl			; AH = first byte's bits, AL = next's
	mov	bl,al
	mov	al,GC_MASK
	out	dx,ax
	or	es:[di],al
	mov	ah,bl
	out	dx,ax
	or	es:[di+1],al		; (with no bits if the shift is zero)
	add	di,SM_ROWBYTES
	dec	ch
	jnz	gt4
	pop	di
	inc	di
	pop	si
	pop	ds
	jmp	gt2
gt9:	lea	sp,[bp-8]
	pop	es
	pop	ds
	ASSUME	DS:DGROUP
	pop	di
	pop	si
	pop	bp
	ret	12
ENDPROC	GFXTEXT

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; GFXCELLS (void GfxCells(int x, int y, unsigned far *cells, int n),
; ordinal 4)
;
; Draws n of a console's cells (characters and attributes, as IOCTL_GETCHAR
; reads them) in a row at x (a multiple of 8) and y, each with its
; attributes' colors (the blink bit is ignored): a write with every bit in
; the mask fills the cell with its background color, without the latches,
; and then each of the glyph's rows that has pixels gets the foreground
; color.
;
; Inputs:
;	[BP+14] = x, [BP+12] = y, [BP+8] = cells, [BP+6] = n
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	programs (GFX import)
;
DEFPROC	GFXCELLS,FAR
	push	bp
	mov	bp,sp
	mov	ax,[bp+4]		; AX = the caller's CS
	arpl	word ptr [bp+10],ax	; (cells gets the caller's RPL)
	push	si
	push	di
	push	ds
	push	es
	mov	ax,DGROUP
	mov	ds,ax
	push	[fnt_sel]		; [BP-10] = the font's selector
	push	[fnt_off]		; [BP-12] = and offset
	mov	ax,[bp+12]
	mov	cx,SM_ROWBYTES
	mul	cx
	mov	di,[bp+14]
	shr	di,3
	add	di,ax			; DI -> the first cell's top byte
	mov	es,[vsel]
	mov	cx,[bp+6]
	jcxz	gc9
	mov	dx,VGA_GCIDX
	mov	ax,(0Fh SHL 8) OR GC_ENABLE
	out	dx,ax
	lds	si,[bp+8]		; DS:SI -> the cells
	ASSUME	DS:NOTHING
gc1:	push	cx
	lodsw				; AL = character, AH = attributes
	push	ds
	mov	ds,[bp-10]
	mov	cl,ah
	mov	ah,0
	xchg	bx,ax
	shl	bx,3
	add	bx,[bp-12]		; DS:BX -> the glyph
	mov	ah,cl
	shr	ah,4
	and	ah,07h			; AH = background
	mov	al,GC_SETRES
	out	dx,ax
	mov	ax,(0FFh SHL 8) OR GC_MASK
	out	dx,ax
	push	di
	mov	ch,8
gc2:	mov	es:[di],al
	add	di,SM_ROWBYTES
	dec	ch
	jnz	gc2
	pop	di
	mov	ah,cl
	and	ah,0Fh			; AH = foreground
	mov	al,GC_SETRES
	out	dx,ax
	push	di
	mov	ch,8
gc3:	mov	ah,[bx]
	inc	bx
	test	ah,ah			; any pixels in this row?
	jz	gc4			; no
	mov	al,GC_MASK
	out	dx,ax
	or	es:[di],al		; (the latches load, then the color)
gc4:	add	di,SM_ROWBYTES
	dec	ch
	jnz	gc3
	pop	di
	inc	di
	pop	ds
	pop	cx
	loop	gc1
gc9:	lea	sp,[bp-8]
	pop	es
	pop	ds
	ASSUME	DS:DGROUP
	pop	di
	pop	si
	pop	bp
	ret	10
ENDPROC	GFXCELLS

IOPL_TEXT ends

	end
