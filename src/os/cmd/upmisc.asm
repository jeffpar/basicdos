;
; BASIC-DOS Runtime for Less Common BASIC Statements and Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The functions behind the statements in genmisc.asm (except READ and
; RESTORE, whose functions are in sys.asm), CSRLIN, ERL, ERR, PEEK, POS,
; PROMPT$, RND, SCREEN, SGN, TAB, and VIEW PRINT (see gengfx.asm), and the
; prompt that PROMPT$ describes.  rtError, which runs the ON ERROR handler,
; stays in the core (see flow.asm).
;
; This module is linked after INIT.OBJ, so it's outside COMMAND's core (see
; CMD.LRF): genFuncExpr reports "Not enough memory" for these functions if
; only the core was loaded, and main uses the default prompt.
;
	DOSFUNC equ 1
	GFXDEFS equ 1
	include	cmd.inc
	include	str.inc

CODE	SEGMENT

	EXTNEAR	<getArgs,ioctlCon,mouseCall,strIllegal,allocStr,getFrame>
	EXTNEAR	<peekBios>
	EXTNEAR	<rtError,strKeep,setKeep,markCursor,screenCursor,findStmtSP>
	EXTWORD	<CODE_DS>

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setScreen
;
; Used by "SCREEN [mode][,burst]" (any additional arguments are ignored).
;
; Mode is 0 for text, 1 for 320x200 graphics, or 2 for 640x200 graphics, and
; burst enables color in mode 0 if it's non-zero, and disables it in mode 1.
; SCREEN 0 keeps the current width (40 columns after SCREEN 1, 80 after
; SCREEN 2, or a terminal's 132; see setWidth), and omitted values keep their
; current settings.  Nothing happens
; if STDOUT doesn't support video modes, or if the video mode is unchanged.
;
; Every combination of these settings is an index into MODE_TBL:
;
;	index = mode * 4 + 2 (if color is disabled) + 1 (if 80 columns)
;
; and MODE_INFO maps video modes 0-7 back to their indexes.
;
; Inputs:
;	N numeric expressions pushed on stack (only 1st 2 are processed)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	genScreen, setWidth (via ss4, via ss4b, via ss9a)
;
DEFPROC	setScreen,FAR
	call	getArgs			; AX = mode, DX = burst
	push	dx
	push	ax
	call	getMode			; BL = index, BH = video mode
	pop	ax
	pop	dx
	jc	ss9			; not supported
	mov	ch,0			; CH = 0 (no rows requested)
	test	ax,ax			; mode omitted?
	js	ss2			; yes
	cmp	al,2
	ja	ss8
	and	bl,3			; keep the color and width bits
	shl	al,1
	shl	al,1
	or	bl,al
	cmp	al,4			; SCREEN 1?
	jne	ss2			; no
	and	bl,NOT 1		; yes, so it's 40 columns
ss2:	cmp	bh,MODE_WIDE		; 132 columns?
	jne	ss2a			; no
	test	bl,0Ch			; yes, and SCREEN 0 keeps them
	jz	ss9
ss2a:	test	dx,dx			; burst omitted?
	js	ss4			; yes
	cmp	dx,1			; carry set if burst is zero
	sbb	al,al			; AL = -1 if burst is zero
	test	bl,0Ch			; graphics mode?
	jz	ss3			; no
	not	al			; yes, so burst has the opposite effect
ss3:	and	al,2			; AL = 2 if color is disabled
	and	bl,NOT 2
	or	bl,al

ss4:	mov	cl,bh			; CL = current video mode
	mov	bh,0
	mov	al,cs:MODE_TBL[bx]	; AL = new video mode
ss4b:	cmp	al,cl			; any change?
	mov	cl,al			; CL = new video mode
	jne	ss4a			; yes
;
; The mode is the same, so unless rows were requested (see setWidth) and the
; console has some other number of rows, there's nothing to do (other than
; noting that the program uses the screen; see markCursor).
;
	call	markCursor
	test	ch,ch
	jz	ss9
	mov	al,IOCTL_GETDIM
	call	ioctlCon		; DH = # rows
	cmp	dh,ch
	jne	ss4a
ss9:	ret
ss8:	jmp	strIllegal
ss4a:	mov	bx,ss:[PSP_HEAP]
	mov	word ptr ss:[bx].GFX_DATA.GFX_FLAGS,0	; (and GFX_MODE)
;
; If a program whose mode was saved selects a graphics mode (4-6), mark the
; saved mode, so that restoreMode restores it when the program ends.
;
	mov	al,cl
	sub	al,4
	cmp	al,3			; is it a graphics mode?
	jae	ss5			; no
	cmp	byte ptr ss:[bx].GFX_DATA.GFX_SAVED,0	; is a mode saved?
	je	ss5			; no
	or	byte ptr ss:[bx].GFX_DATA.GFX_SAVED,80h
ss5:	push	cx
	mov	ax,2
	call	mouseCall		; hide the mouse pointer, if any
	pop	cx
	mov	al,IOCTL_SETMODE
	call	ioctlCon
	pushf
	call	screenCursor		; (a new mode displays the cursor again)
	mov	ax,1
	call	mouseCall		; and show it again (in the new mode)
	popf
	jc	ss8			; the adapter doesn't support the mode
	mov	al,IOCTL_GETDIM
	call	ioctlCon		; DL = # columns now (eg, for DIR /W)
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].CON_COLS,dl
ss9a:	ret
ENDPROC	setScreen

MODE_TBL	db	1,3,0,2,4,6,5,6,6,6,6,6
MODE_INFO	db	2,0,3,1,4,6,9,1

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getMode
;
; Returns the current video mode of STDOUT (see IOCTL_GETMODE).
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear (ie, STDOUT supports video modes):
;	BH = current video mode (or 3 if it's 7, the MDA's 80-column mode)
;	BL = index of BH in MODE_TBL (see setScreen)
;
; Modifies:
;	AX, BX, CL, DX
;
; Called by:
;	setScreen, setWidth
;
DEFPROC	getMode
	mov	al,IOCTL_GETMODE
	mov	cl,0			; CL = 0 for the video mode
	call	ioctlCon		; DL = video mode
	jc	gm9
	cmp	dl,7			; MDA mode?
	jne	gm1			; no
	mov	dl,3			; yes, treat it like mode 3
gm1:	mov	bl,dl
	and	bx,7
	mov	bl,cs:MODE_INFO[bx]
	mov	bh,dl
gm9:	ret
ENDPROC	getMode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setWidth
;
; Used by "WIDTH 40" and "WIDTH 80".  Like MSBASIC, WIDTH in a graphics mode
; selects SCREEN 1 (40) or SCREEN 2 (80); see setScreen for details.  WIDTH 132
; requests MODE_WIDE, which only a VT100 terminal has.
;
; As in later versions of MSBASIC, a second value is the number of rows (25,
; or with the right adapter, 43 or 50; see IOCTL_SETMODE), which the console
; checks.  They're set even if the columns aren't changing, and they last
; until the next mode change (any change without rows selects 25 again).
;
; Inputs:
;	N numeric expressions pushed on stack (only the first 2 are processed)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	genWidth, widthDev
;
DEFPROC	setWidth,FAR
	call	getArgs			; AX = width, DX = rows (-1 if omitted)
	inc	dx
	jz	sw0			; DX = 0 if the rows were omitted
	dec	dx
sw0:	push	dx
	push	ax
	call	getMode			; BL = index, BH = video mode
	pop	ax
	pop	cx
	mov	ch,cl			; CH = rows (0 if none requested)
	jc	ss9a			; not supported
	and	bl,NOT 1		; presume 40 columns
	cmp	ax,40
	je	sw1
	inc	bx			; 80 columns
	cmp	ax,80
	je	sw1
	cmp	ax,132			; a terminal's columns?
	mov	cl,bh			; CL = current video mode
	mov	al,MODE_WIDE
	je	sw3
	jmp	strIllegal
sw3:	jmp	ss4b
sw1:	test	bl,0Ch			; graphics mode?
	jz	sw2			; no
	and	bl,3			; yes, keep the color and width bits
	or	bl,4			; for SCREEN 1 (MODE_TBL maps 80 to 2)
sw2:	jmp	ss4
ENDPROC	setWidth

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setRows
;
; Used by "VIEW PRINT [top TO bottom]" to set the console's scrolling rows
; (starting at 1), or to make every row a scrolling row again if they're
; omitted, and move the cursor to the first one.  Nothing happens if STDOUT
; isn't a console, and rows that the console can't scroll (eg, any rows on a
; GENERIC terminal) are an illegal function call.
;
; Inputs:
;	N numeric expressions pushed on stack (see genView)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	genView
;
DEFPROC	setRows,FAR
	call	getArgs			; AX = top, DX = bottom
	push	dx
	push	ax
	mov	al,IOCTL_GETDIM
	call	ioctlCon		; DH = # rows
	pop	ax
	pop	cx
	jc	srw9			; not a console
	mov	dl,0
	test	ax,ax			; rows omitted?
	js	srw1			; yes, so use them all
	mov	dh,cl			; DH = last row + 1
	mov	dl,al
	dec	dl			; DL = first row (zero-based)
;
; The console checks the rows, too, but DX must not be zero (eg, VIEW PRINT
; 1 TO 0), since that would clear the scrolling rows instead (see CLS).
;
	cmp	dl,dh
	jae	srw8
srw1:	sub	cx,cx
	mov	al,IOCTL_SCROLL
	call	ioctlCon
	jnc	srw9
srw8:	jmp	strIllegal
srw9:	ret
ENDPROC	setRows

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getPos (POS)
;
; Returns the cursor's column, starting at 1 (or 1 if STDOUT isn't a
; console).  The parameter of POS is ignored.
;
; Inputs:
;	32-bit return value
;	32-bit value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	MID_DATA (the PREDEF_VARS entry for POS that follows it)
;
DEFPROC	getPos,FAR
	RETVAR	retPos,dword
	ARGVAR	lPos,dword
	ENTER
	call	getCol			; AX = column
	mov	[retPos].LW,ax
	mov	[retPos].HW,0
	LEAVE
	RETURN
ENDPROC	getPos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getCsrlin (CSRLIN)
;
; Returns the cursor's row, starting at 1 (or 1 if STDOUT isn't a console).
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	pv6 (the PREDEF_VARS entry for CSRLIN)
;
DEFPROC	getCsrlin,FAR
	RETVAR	retCsrlin,dword
	ENTER
	call	getCol
	mov	al,dh			; AL = row (zero-based)
	inc	ax
	mov	[retCsrlin].LW,ax
	mov	[retCsrlin].HW,0
	LEAVE
	RETURN
ENDPROC	getCsrlin

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getScreen (SCREEN)
;
; Used by "SCREEN(row,col[,z])" to return the character code at row and col
; (starting at 1), or as in MSBASIC, its attributes if z is non-zero.  A
; position outside the console (or a STDOUT that isn't a console) is an
; illegal function call.
;
; Inputs:
;	32-bit return value
;	3 32-bit values (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	pv6 (the PREDEF_VARS entry for SCREEN)
;
DEFPROC	getScreen,FAR
	RETVAR	retScreen,dword
	ARGVAR	scrRow,dword
	ARGVAR	scrCol,dword
	ARGVAR	scrAttr,dword
	ENTER
	mov	cx,[scrCol].LW
	mov	dx,[scrRow].LW
	mov	ax,[scrCol].HW
	or	ax,[scrRow].HW
	or	al,ch
	or	al,dh
	or	al,ah			; are row and col both 0-255?
	jnz	gsc8			; no
	mov	ch,dl			; CL = col, CH = row
	sub	cx,0101h		; make them zero-based (0 is illegal)
	mov	al,IOCTL_GETCHAR
	call	ioctlCon		; DL = character, DH = attributes
	jc	gsc8
	mov	ax,[scrAttr].LW
	or	ax,[scrAttr].HW		; attributes requested?
	jz	gsc1			; no
	mov	dl,dh
gsc1:	mov	dh,0
	mov	[retScreen].LW,dx
	mov	[retScreen].HW,0
	LEAVE
	RETURN
gsc8:	jmp	strIllegal
ENDPROC	getScreen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getCol
;
; Returns the cursor's position (with column 1 and row 0 if STDOUT isn't a
; console).
;
; Inputs:
;	None
;
; Outputs:
;	AX = column (starting at 1), DH = row (zero-based)
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	getCsrlin, getPos, strTab
;
DEFPROC	getCol
	mov	al,IOCTL_GETPOS
	call	ioctlCon		; DL = col, DH = row (zero-based)
	jnc	gcl1
	sub	dx,dx			; (not supported)
gcl1:	mov	al,dl
	mov	ah,0
	inc	ax
	ret
ENDPROC	getCol

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strTab (TAB)
;
; Used by "PRINT TAB(n)" to move the cursor to column n, by returning enough
; spaces to get there; if the cursor is already past column n, the string
; begins with CRLF, so the spaces start on the next line (as in MSBASIC).
;
; Inputs:
;	32-bit return value
;	32-bit column (popped)
;
; Outputs:
;	32-bit return value updated (string value)
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	STR_DATA (the PREDEF_VARS entry for TAB that follows it)
;
DEFPROC	strTab,FAR
	RETVAR	retTab,dword
	ARGVAR	lTab,dword
	ENTER
	call	getCol			; AX = current column
	mov	cx,[lTab].LW
	cmp	[lTab].HW,0
	jne	st8
	cmp	cx,254			; (room for CRLF and 253 spaces)
	ja	st8
	sub	bx,bx			; BX = 0 (no CRLF)
	jcxz	st1
	dec	cx			; CX = # spaces to column n
st1:	inc	cx
	sub	cx,ax			; CX = # spaces from current column
	jae	st2			; we're not past column n
	add	cx,ax			; we are, so start a new line
	dec	cx			; CX = # spaces from column 1
	mov	bx,CHR_RETURN OR (CHR_LINEFEED SHL 8)
	inc	cx
	inc	cx			; (and room for CRLF)
st2:	sub	ax,ax
	cwd				; DX:AX = empty string
	jcxz	st9
	call	allocStr		; ES:DI -> new string
	push	di
	inc	di
	test	bx,bx			; CRLF first?
	jz	st3			; no
	xchg	ax,bx
	stosw
	dec	cx
	dec	cx
st3:	mov	al,' '
	rep	stosb
	pop	ax
	mov	dx,es			; DX:AX = string value
st9:	mov	[retTab]._OFF,ax
	mov	[retTab]._SEG,dx
	LEAVE
	RETURN
st8:	jmp	strIllegal
ENDPROC	strTab

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getRnd (RND)
;
; Returns a pseudo-random double from 0 up to (but not including) 1; the
; arg is processed like getRndLong's.  The double is the next 31-bit value
; from nextRnd divided by 2^31, which we build directly (no FPU required).
;
; Inputs:
;	pointer to double result (in a slot)
;	1 32-bit arg on stack (popped)
;
; Outputs:
;	double result updated
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	MID_DATA (the PREDEF_VARS entry for RND that follows it)
;
DEFPROC	getRnd,FAR
	RETVAR	pRnd,dword
	ARGVAR	seedRnd,dword
	ENTER
	mov	dx,[seedRnd].HW
	mov	ax,[seedRnd].LW
	call	nextRnd			; CX:BX = 0 to MAXINT
	sub	dx,dx			; DX = high word of the double
	mov	ax,cx
	or	ax,bx			; zero?
	jz	gr9			; yes, so the double is zero, too
	mov	dx,3FEh			; exponent for values from .5 to 1
gr1:	test	ch,40h			; is bit 30 set yet?
	jnz	gr2			; yes
	shl	bx,1
	rcl	cx,1
	dec	dx			; no, so shift and adjust the exponent
	jmp	gr1
;
; Drop bits 31 and 30 (the latter is implied by the exponent), and then
; shift the remaining 30 bits, along with the exponent in DX, by 4 more bits,
; so that the top 20 bits are in the low bits of DX and all of CX.
;
gr2:	shl	bx,1
	rcl	cx,1
	shl	bx,1
	rcl	cx,1
	mov	ax,4
gr3:	shl	bx,1
	rcl	cx,1
	rcl	dx,1
	dec	ax
	jnz	gr3
gr9:	les	di,[pRnd]
	sub	ax,ax
	stosw
	xchg	ax,bx
	stosw
	xchg	ax,cx
	stosw
	xchg	ax,dx
	stosw
	LEAVE
	RETURN
ENDPROC	getRnd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getRndLong (RND%)
;
; If the arg is negative, it's used to re-seed the generator; if it's zero,
; we return the last pseudo-random number; any other value (ie, 1 to MAXINT)
; is ignored and we simply produce the next pseudo-random number.
;
; Inputs:
;	32-bit return value
;	1 32-bit arg on stack (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	MID_DATA (the PREDEF_VARS entry for RND% that follows it)
;
DEFPROC	getRndLong,FAR
	RETVAR	retRndLong,dword
	ARGVAR	seed,dword
	ENTER
	mov	dx,[seed].HW
	mov	ax,[seed].LW
	call	nextRnd
	mov	[retRndLong].HW,cx
	mov	[retRndLong].LW,bx
	LEAVE
	RETURN
ENDPROC	getRndLong

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextRnd
;
; Uses Marsaglia's 32-bit "xorshift" generator (x ^= x << 13; x ^= x >> 17;
; x ^= x << 5), whose bits are all equally random, which needs no MULs, and
; whose non-zero states form a single cycle of 2^32-1, as long as every shift
; includes every bit (eg, x << 13 shifts bits 16-18 from CX into DX; without
; them, the longest cycle is 1409286102, and some seeds repeat after 3).
; The state can't be zero, so a zero state (eg, initially) is replaced with
; a fixed seed; every program gets the same sequence of numbers (as in
; MSBASIC) unless it re-seeds the generator with a negative arg.
;
; Inputs:
;	DX:AX = arg (see getRndLong)
;
; Outputs:
;	CX:BX = pseudo-random number (0 to MAXINT)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	getRnd, getRndLong, randomize
;
DEFPROC	nextRnd
	mov	cx,ax
	or	cx,dx
	mov	bx,ss:[PSP_HEAP]
	mov	cx,ss:[bx].RND_SEED.HW
	mov	bx,ss:[bx].RND_SEED.LW
	jz	rnd9			; zero arg: return the last number
	test	dx,dx			; (its high word has the arg's sign)
	jns	rnd1
	mov	bx,ax			; negative arg: use it as the seed
	mov	cx,dx
rnd1:	mov	ax,cx
	or	ax,bx			; is the state zero?
	jnz	rnd2			; no
	mov	cx,9268h		; yes, so use a fixed seed
	mov	bx,0E8A2h
rnd2:	push	cx
	mov	dx,bx
	sub	ax,ax			; CX:DX:AX = state << 16
	REPT	3
	shr	cx,1
	rcr	dx,1
	rcr	ax,1
	ENDM				; DX:AX = state << 13
	pop	cx
	xor	cx,dx
	xor	bx,ax
	mov	ax,cx
	shr	ax,1			; AX = state >> 17
	xor	bx,ax
	mov	dx,cx
	mov	ax,bx
	REPT	5
	shl	ax,1
	rcl	dx,1
	ENDM				; DX:AX = state << 5
	xor	cx,dx
	xor	bx,ax
	mov	ax,bx
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].RND_SEED.HW,cx
	mov	ss:[bx].RND_SEED.LW,ax
	xchg	bx,ax
rnd9:	and	cx,7FFFh		; never return a negative result
	ret
ENDPROC	nextRnd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; randomize
;
; Used by "RANDOMIZE [seed]" to re-seed the random number generator (see
; nextRnd), so that the same seed always produces the same sequence.  Unlike
; MSBASIC, which prompts for a seed if there isn't one, we use the BIOS tick
; count (much like "RANDOMIZE TIMER").
;
; The generator then takes a few steps, because xorshift is linear: seeds
; that differ in only a few bits (eg, 1 and 2) would otherwise start with
; related numbers (270369 and 540738), and a small seed with a small one.
;
; Inputs:
;	32-bit seed (popped)
;	16-bit flag (popped): non-zero to use the BIOS tick count instead
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	genRandomize
;
DEFPROC	randomize,FAR
	ARGVAR	lSeed,dword
	ARGVAR	wSeedTicks,word
	ENTER
	mov	ax,[lSeed].LW
	mov	dx,[lSeed].HW
	mov	bx,[wSeedTicks]
	test	bl,bl			; use the BIOS tick count?
	jz	rz1			; no
	DOSUTIL	GETTIME,1		; DX:AX = BIOS tick count
rz1:	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].RND_SEED.LW,ax
	mov	ss:[bx].RND_SEED.HW,dx
	mov	si,4
rz2:	mov	ax,si			; DX:AX = SI (a positive arg, so
	cwd				; nextRnd steps the generator)
	call	nextRnd
	dec	si
	jnz	rz2
	LEAVE
	RETURN
ENDPROC	randomize

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSgn (SGN)
;
; Returns -1 if x is negative, 0 if x is zero, or 1 if x is positive.
;
; Inputs:
;	32-bit return value
;	far pointer to double (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, DX, SI, ES
;
; Called by:
;	MID_DATA (the PREDEF_VARS entry for SGN that follows it)
;
DEFPROC	getSgn,FAR
	RETVAR	retSgn,dword
	ARGVAR	pSgn,dword
	ENTER
	les	si,[pSgn]
	mov	dx,es:[si+6]
	and	dh,7Fh			; clear DX's sign too, for signed zero
	mov	ax,dx
	or	ax,es:[si+4]
	or	ax,es:[si+2]
	or	ax,es:[si]		; zero?
	jz	sg9			; yes (DX:AX = 0)
	mov	ax,1
	cwd				; DX:AX = 1
	test	es:[si+6],8000h		; negative?
	jz	sg9			; no
	neg	ax
	cwd				; DX:AX = -1
sg9:	mov	[retSgn].LW,ax
	mov	[retSgn].HW,dx
	LEAVE
	RETURN
ENDPROC	getSgn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; defSegBasic
;
; Used by "DEF SEG" (without a segment), which selects BASIC's own data
; segment (ie, our heap), using defSeg's code.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	genDefSeg
;
DEFPROC	defSegBasic,FAR
	mov	ax,ss
	mov	bx,-1			; (no segment; see peekBios)
	jmp	short dfs1
ENDPROC	defSegBasic

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; defSeg
;
; Used by "DEF SEG=segment" (and, via defSegBasic, by "DEF SEG", which selects
; BASIC's own data segment; ie, our heap).  We store its selector (or
; segment) XOR SS, and the segment itself NOT (for peekBios, which looks for
; the BIOS data), so that the zero-initialized default is the heap, which has
; no segment of that kind (FFFFh).  The segment that starts the
; console's video memory (B800h, or B000h in an MDA's mode 7, or A000h in an
; EGA or VGA graphics mode) is the console's own (see getFrame), so that a
; POKE there goes to its own page (eg, a page in a buffer while another
; console is on the screen; see IOCTL_GETMODE).  In protected mode, any other
; video memory (A000h-BFFFh) may be another console's, so it's no memory at
; all, as if its adapter weren't there (see getSeg).  Any other segment comes
; from DOS_UTL_MAPSEG, which in protected mode is a read-only selector for it.
;
; Inputs:
;	1 32-bit arg on stack (-32768 to 65535)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	defSegBasic (via dfs1), genDefSeg
;
DEFPROC	defSeg,FAR
	pop	cx
	pop	dx			; DX:CX = return address
	pop	ax
	pop	bx			; BX:AX = segment
	push	dx
	push	cx
	call	chkWord
	push	ax
	call	getFrame		; DL = video mode, AX = video memory
	pop	bx			; BX = segment
	jc	dfs0a			; the console has no video memory
	mov	dh,0B0h			; (an MDA's)
	cmp	dl,7			; mode 7?
	je	dfs0			; yes
	mov	dh,0B8h			; (a CGA's, or an EGA's text modes)
	cmp	dl,0Dh			; an EGA or VGA graphics mode?
	jb	dfs0			; no
	mov	dh,0A0h
dfs0:	mov	dl,0			; DX = the segment its memory starts
	cmp	bx,dx			; is it that segment?
	je	dfs1			; yes, so AX is its own
dfs0a:	mov	al,bh
	sub	al,0A0h
	cmp	al,20h			; other video memory (A000h-BFFFh)?
	jae	dfs0b			; no
	mov	ax,cs
	cmp	ax,cs:[CODE_DS]		; real mode?
	je	dfs0b			; yes
	sub	ax,ax			; AX = 0 (no memory; see getSeg)
	jmp	short dfs1
dfs0b:	DOSUTIL	MAPSEG,0		; AX = its selector (or segment)
	jnc	dfs1
	mov	al,BERR_NOMEMORY	; "Out of memory"
	jmp	rtError
dfs1:	mov	cx,ss
	xor	ax,cx			; AX = selector (or segment) XOR SS
	not	bx
	mov	cx,bx			; CX = NOT segment
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].PEEK_SEG.LW,ax
	mov	ss:[bx].PEEK_SEG.HW,cx
	ret
ENDPROC	defSeg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; peekByte (PEEK)
;
; Returns the byte at DEF SEG:offset.
;
; Inputs:
;	32-bit return value
;	32-bit offset (popped)
;
; Outputs:
;	32-bit return value updated with the byte at DEF SEG:offset (or 255,
;	as where there's no memory, if offset is past the segment's end; see
;	getSeg)
;
; Modifies:
;	AX, BX, DX, ES
;
; Called by:
;	pv4 (the PREDEF_VARS entry for PEEK)
;
DEFPROC	peekByte,FAR
	RETVAR	retPeek,dword
	ARGVAR	peekOff,dword
	ENTER
	mov	ax,[peekOff].LW
	mov	bx,[peekOff].HW
	call	chkWord
	call	getSeg			; ES = segment, carry if past its end
	xchg	bx,ax
	mov	ax,0FFh			; (FFh past its end)
	jc	pk1
	mov	al,es:[bx]
	call	peekBios		; (the console's own BIOS video data)
pk1:	mov	[retPeek].LW,ax
	mov	[retPeek].HW,0
	LEAVE
	RETURN
ENDPROC	peekByte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pokeByte
;
; Used by "POKE offset,value" to store value (0-255) at DEF SEG:offset.
;
; Inputs:
;	2 32-bit args on stack
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genPoke
;
DEFPROC	pokeByte,FAR
	pop	si
	pop	di			; DI:SI = return address
	pop	cx
	pop	dx			; DX:CX = value
	pop	ax
	pop	bx			; BX:AX = offset
	push	di
	push	si
	call	chkWord
	test	dx,dx
	jnz	cw8
	test	ch,ch
	jnz	cw8
	call	getSeg			; ES = DEF SEG segment
;
; A POKE past the segment's end, or to a read-only segment (eg, the common
; "DEF SEG=&H40:POKE &H17,64" that turns on CAPS LOCK), is ignored, as if the
; memory were ROM (see getSeg).
;
	jc	pb9			; past its end
	jnz	pb9			; read-only
	xchg	bx,ax
	mov	es:[bx],cl
pb9:	ret
ENDPROC	pokeByte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkWord
;
; Checks that a 32-bit value is a valid segment or offset.
;
; Inputs:
;	BX:AX = 32-bit value
;
; Outputs:
;	None (an "Illegal function call" error occurs if BX:AX isn't
;	-32768 to 65535, the range of segments and offsets in MSBASIC)
;
; Modifies:
;	BX
;
; Called by:
;	defSeg, peekByte, pokeByte (also via cw8)
;
DEFPROC	chkWord
	test	bx,bx
	jz	cw9
	inc	bx
	jnz	cw8
	test	ax,ax
	js	cw9
cw8:	jmp	strIllegal
cw9:	ret
ENDPROC	chkWord

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSeg
;
; Returns the DEF SEG segment, which PEEK_SEG stores XOR SS (see defSeg), and
; checks an offset in it.  In protected mode, the segment may be shorter than
; 64K (eg, a console's own page; see getFrame), so we check the offset with
; LSL, and it may be read-only (any segment other than the heap and the
; console's video memory; see defSeg), so we check that with VERW; both can
; run only in protected mode, which is when CS (a code alias) isn't the same
; as CODE_DS.  There, selector 0 is no memory (eg, another console's video
; memory; see defSeg), so every offset is past its end.
;
; Inputs:
;	AX = offset
;
; Outputs:
;	ES = DEF SEG segment
;	Carry set if the offset is past the segment's end; otherwise, ZF set if
;	the segment is writable
;
; Modifies:
;	BX, DX, ES
;
; Called by:
;	peekByte, pokeByte
;
DEFPROC	getSeg
	mov	dx,ss
	mov	bx,ss:[PSP_HEAP]
	xor	dx,ss:[bx].PEEK_SEG.LW
	mov	es,dx
	mov	bx,cs
	cmp	bx,cs:[CODE_DS]		; real mode?
	je	gs9			; yes (ZF set, and carry clear)
	cmp	dx,1			; selector 0 (no memory)?
	jb	gs9			; yes (carry set)
	.286p
	lsl	bx,dx			; BX = the segment's limit
	cmp	bx,ax			; is the offset past it?
	jb	gs9			; yes
	verw	dx			; is the segment writable?
	.8086
gs9:	ret
ENDPROC	getSeg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swapVars
;
; Used by "SWAP var1,var2", which exchanges the values of two variables (or
; array elements) of the same type.  A string in the pool records its owner,
; so after swapping strings, we update their owners.
;
; Inputs:
;	far pointer to 1st variable (popped)
;	far pointer to 2nd variable (popped)
;	16-bit type (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	genSwap
;
DEFPROC	swapVars,FAR
	ARGVAR	pSwapA,dword
	ARGVAR	pSwapB,dword
	ARGVAR	wSwapType,word
	ENTER
	push	ds
	lds	si,[pSwapA]
	les	di,[pSwapB]
	mov	ax,[wSwapType]
	mov	cx,2			; CX = # words for a long or string
	cmp	al,VAR_DOUBLE
	jne	swv1
	add	cx,cx			; or 4 for a double
swv1:	mov	ax,[si]
	xchg	ax,es:[di]
	mov	[si],ax
	inc	si
	inc	si
	inc	di
	inc	di
	loop	swv1
	mov	ax,[wSwapType]
	cmp	al,VAR_STR		; strings?
	jne	swv9			; no
	lds	si,[pSwapA]
	call	swapOwner
	lds	si,[pSwapB]
	call	swapOwner
swv9:	pop	ds
	LEAVE
	RETURN
ENDPROC	swapVars

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swapOwner
;
; Makes the variable at DS:SI the owner of its pool string, if any (or its
; holder, if the variable is a local; see setStr).
;
; Inputs:
;	DS:SI -> string variable
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DI, ES
;
; Called by:
;	swapVars
;
DEFPROC	swapOwner
	les	di,[si]			; ES:DI = string value
	test	di,di			; empty?
	jz	so9			; yes
	cmp	es:[BLK_SIG],SIG_SBLK	; in the pool?
	jne	so9			; no
	cmp	byte ptr es:[di-STR_HDR],STR_HELD
	jb	so9			; not owned or held (see setStr)
	mov	ax,ss
	mov	cx,ds
	cmp	ax,cx			; is the variable a local?
	mov	al,STR_OWNED
	jne	so1			; no
	dec	ax			; yes (AL = STR_HELD)
so1:	mov	es:[di-STR_HDR],al
	mov	es:[di-STR_HDR+1],si
	mov	es:[di-STR_HDR+3],ds
so9:	ret
ENDPROC	swapOwner

;
; PROMPT_MAX is the longest prompt format that PROMPT_BUF holds (with its
; length byte and null).
;
PROMPT_MAX	equ	DOS_REGS - PROMPT_BUF - 2

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strPrompt (PROMPT$)
;
; Returns the format of the prompt (see showPrompt), which is kept in CMDHEAP
; (PROMPT_BUF), like PATH$ (see strPath), so it survives NEW, CLEAR, RUN, etc.
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genLet, pv6 (the PREDEF_VARS entry for PROMPT$)
;
DEFPROC	strPrompt,FAR
	mov	si,PROMPT_BUF
	jmp	strKeep
ENDPROC	strPrompt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setPrompt (PROMPT$ = string)
;
; Copies up to PROMPT_MAX characters of the string to PROMPT_BUF (see setPath).
;
; Inputs:
;	string value (popped)
;
; Outputs:
;	None (the string value is removed from the stack)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genSetPrompt
;
DEFPROC	setPrompt,FAR
	mov	di,PROMPT_BUF
	mov	dl,PROMPT_MAX
	jmp	setKeep
ENDPROC	setPrompt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; showPrompt
;
; Displays the prompt that PROMPT$ describes.  It's a PRINTF format whose
; specifiers get their values from their letters: %s is the current drive and
; directory, %g is the mode character ('>', ']', or ')'; see printPrompt), %l
; is its left counterpart ('<', '[', or '('), %d (or %u or %x) is the session
; number, the date letters (%F, %W, %M, %D, %X, and %Y) use today's date, and
; the time letters (%G, %H, %N, %S, and %A) use the current time.  sprintf
; has no %g, and its l is a size, so we change both to c in a copy of the
; format.
;
; We pass the values as typed parameters (see DOS_UTL_TPRINTF), and any other
; specifier that takes a value (%c, %f, or a * width or precision) gets a
; VAR_NONE value, which sprintf displays as-is, so every specifier gets the
; value it expects, and none of them reads past the values we pushed.
;
; Inputs:
;	AL = mode character, AH = its left counterpart (see printPrompt)
;	DS = SS
;	LINEBUF = current drive and directory (see getCurDir)
;
; Outputs:
;	ES = SS
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	printPrompt
;
DEFPROC	showPrompt
	push	bx
	push	bp
	mov	bp,sp
	push	ax			; [bp-2] = mode characters
	DOSUTIL	GETCSN			; CL = session #
	mov	ch,0
	inc	cx			; (from 1, as START lists them)
	push	cx			; [bp-4] = session #
	DOSUTIL	GETDATE			; AX = date
	push	ax			; [bp-6] = date
	DOSUTIL	GETTIME,0		; AX = time
	push	ax			; [bp-8] = time
	sub	sp,PROMPT_MAX + 2	; [bp-8-PROMPT_MAX-2] = format copy
	mov	di,sp
	push	ss
	pop	es
	mov	si,ds:[PSP_HEAP]
	lea	si,[si].PROMPT_BUF+1
	mov	cx,PROMPT_MAX + 1
	rep	movsb			; copy the format and its null
	mov	si,sp			; DS:SI -> format copy
	sub	sp,(PROMPT_MAX / 2) * 6	; room for every value
	mov	bx,sp			; SS:BX -> next value
	push	cs
	pop	es
shp1:	lodsb
	cmp	al,'%'			; a specifier?
	je	shp3			; yes
shp2:	test	al,al			; end of the format?
	jnz	shp1			; no
	push	ss
	pop	es			; (main's ES, which CS isn't in PM)
	lea	bx,[bp-8-PROMPT_MAX-2]	; DS:BX -> format copy
	DOSUTIL	TPRINTF
	mov	sp,bp
	pop	bp
	pop	bx
	ret
;
; Look up the specifier's next character.  If it isn't in PROMPT_SPECS (eg,
; %n, %%, or the null), the specifier ends without a value; otherwise, CX is
; its distance from the end of PROMPT_SPECS, which tells us what it needs.
;
shp3:	lodsb
	mov	di,offset PROMPT_SPECS
	mov	cx,PROMPT_SPECLEN
	repne	scasb
	jne	shp2			; the specifier ends
	cmp	cl,14			; a flag, width, precision, or size?
	jb	shp3			; yes, so the specifier continues
	sub	ax,ax			; AX = VAR_NONE
	cmp	cl,17			; %c, %f, or *?
	jb	shp8			; yes
	mov	dx,ss
	mov	di,ds:[PSP_HEAP]
	lea	di,[di].LINEBUF		; DX:DI -> current directory
	mov	al,VAR_STR
	je	shp8			; %s
	mov	al,VAR_LONG
	sub	dx,dx
	mov	di,[bp-2]		; the mode character
	cmp	cl,20			; %g or %l?
	jae	shp4			; no
	mov	byte ptr [si-1],'c'	; yes, so sprintf sees %c
	cmp	cl,18			; %g?
	je	shp8			; yes
	mov	di,[bp-1]		; no, %l (only the low byte matters)
	jmp	short shp8
shp4:	mov	di,[bp-4]		; the session #
	cmp	cl,23			; %d, %u, or %x?
	jb	shp8			; yes
	mov	di,[bp-6]		; the date
	cmp	cl,29			; a date letter?
	jb	shp8			; yes
	mov	di,[bp-8]		; the time
shp8:	mov	[bx],ax			; type
	mov	[bx+2],di		; value
	mov	[bx+4],dx
	add	bx,6
	jmp	shp1
ENDPROC	showPrompt
;
; The characters that can follow a '%', in order of decreasing CX (see shp3).
;
PROMPT_SPECS	db	"GHNSA"		; time letters (29-33)
		db	"FWMDXY"	; date letters (23-28)
		db	"dux"		; session # (20-22)
		db	"l"		; left character (19)
		db	"g"		; mode character (18)
		db	"s"		; current directory (17)
		db	"cf*"		; no value (14-16)
		db	"-#.b0123456789"; flags, width, precision, size (0-13)
PROMPT_SPECLEN	equ	$ - PROMPT_SPECS

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; onError
;
; Used by "ON ERROR GOTO line", whose code is a call to onError followed by
; a 5-byte JMP to the line (see genOnError); we record the address of the JMP
; as the ON ERROR handler, and then return past it.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	genOn
;
DEFPROC	onError,FAR
	pop	ax
	pop	dx			; DX:AX -> JMP
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].ERR_ADDR._OFF,ax
	mov	ss:[bx].ERR_ADDR._SEG,dx
	add	ax,5
	push	dx
	push	ax
	ret
ENDPROC	onError

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; offError
;
; Used by "ON ERROR GOTO 0", which removes the ON ERROR handler.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	BX
;
; Called by:
;	genOn
;
DEFPROC	offError,FAR
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].ERR_ADDR._SEG,0
	ret
ENDPROC	offError

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; resumeErr
;
; Used by "RESUME line" (before the JMP to the line), to end error handling
; and restore the stack to the start of the statement with the error (see
; findStmtSP), so that, as in MSBASIC, any GOSUBs it was in are still active.
; It's a "RESUME without error" error if no error is being handled.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AL, BX, CX, DX, SI
;
; Called by:
;	genResume
;
DEFPROC	resumeErr,FAR
	mov	bx,ss:[PSP_HEAP]
	mov	al,BERR_NOERROR		; "RESUME without error"
	cmp	byte ptr ss:[bx].ERR_NUM.HB,0
	je	rse8			; no error is being handled (see rse8)
	mov	byte ptr ss:[bx].ERR_NUM.HB,0
	call	findStmtSP		; SI = SP of the statement
	pop	cx
	pop	dx			; DX:CX = return address
	mov	sp,si
	push	dx
	push	cx
	ret
ENDPROC	resumeErr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; raiseError
;
; Used by "ERROR n", which simulates error n (1-255).
;
; Inputs:
;	1 32-bit arg on stack
;
; Outputs:
;	None (does not return)
;
; Modifies:
;	Any
;
; Called by:
;	genError, resumeErr (via rse8)
;
DEFPROC	raiseError,FAR
	mov	bx,sp			; (our return address stays on the
	mov	ax,ss:[bx+4]		; stack for findErl)
	mov	dx,ss:[bx+6]		; DX:AX = error #
	test	dx,dx
	jnz	rse9
	dec	ax
	cmp	ax,255
	inc	ax
	jb	rse8
rse9:	mov	al,BERR_ILLFUNC		; "Illegal function call"
rse8:	jmp	rtError
ENDPROC	raiseError

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getErr (ERR)
;
; Returns the number of the last error (for ERR).
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated with the last error #
;
; Modifies:
;	AX, BX
;
; Called by:
;	PREDEF_VARS (ERR)
;
DEFPROC	getErr,FAR
	RETVAR	retErr,dword
	ENTER
	mov	bx,ss:[PSP_HEAP]
	mov	al,byte ptr ss:[bx].ERR_NUM
	mov	ah,0
	mov	[retErr].LW,ax
	mov	[retErr].HW,0
	LEAVE
	RETURN
ENDPROC	getErr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getErl (ERL)
;
; Returns the line # of the last runtime error (see findErl).
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX
;
; Called by:
;	PREDEF_VARS (ERL)
;
DEFPROC	getErl,FAR
	RETVAR	retErl,dword
	ENTER
	mov	bx,ss:[PSP_HEAP]
	mov	ax,ss:[bx].ERR_LINE
	mov	[retErl].LW,ax
	mov	[retErl].HW,0
	LEAVE
	RETURN
ENDPROC	getErl

CODE	ENDS

	end
