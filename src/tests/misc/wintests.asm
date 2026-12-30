;
; BASIC-DOS Window Tests
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; WINTESTS.EXE is an NE program (see WINTESTS.DEF) that tests GFX.DLL's
; windows (see GFXOPEN), and how two sessions share the adapter (see
; SETLDT_SHARE in cpu.inc).  It draws on the left side of the screen, while
; a copy of
; itself ("WINTESTS C"), in a session whose console is attached to a window
; on the right side, draws there: both repeat the same drawing, as fast as
; they can, and read it back to check it, so each is often interrupted in the
; middle of the other's (the copy also draws past its window's edges).  The
; copy leaves its result in the window as a color, and then the first one
; checks that nothing around the window changed.  Then it does it all again
; with a copy that never stops ("WINTESTS F"), and ends that session.
;
; Finally, it writes text on a console attached to another window (see
; GFXATTACH), and checks what the VKD driver draws there as the text changes
; and scrolls, and as the window follows the cursor.
;
; It needs an EGA or VGA, and it changes the video mode, so it's not a
; regression test.  In real mode, or without GFX.DLL, there's nothing to test,
; nor is there if the VKD driver was built without windows (as it is, unless
; ENABLE_WINDOWS is set; see vkddev.inc).
;
	BIOSAPI equ 1
	DOSFUNC equ 1
	DOSPSP equ 1
	include	macros.inc
	include	bios.inc
	include	dosapi.inc
	include	devapi.inc
	include	sm.inc

	IFNDEF	STUB
	.286c
	extrn	GFXINIT:far,GFXFILL:far,GFXTEXT:far,GFXATTACH:far
	extrn	GFXOPEN:far,GFXCLOSE:far,GFXPOINT:far

DRAW_W	equ	200		; the size of the area that each one draws on
DRAW_H	equ	150
WINX	equ	320		; the window's position
WINY	equ	100
TXTY	equ	256		; the text window's (at WINX, too)
REFY	equ	328		; where we draw the same text to compare
				; (all of it within an EGA's 350 rows)
TXT_ROWS equ	8		; # of rows of text it has
COPIES	equ	60		; # of drawings the copy checks
LIMIT	equ	1000		; # we check while waiting for it
C_BACK	equ	1		; the screen's color
C_PASS	equ	2		; the window's color if the copy passed
C_FAIL	equ	4		; or failed (every drawing uses 8-15)

FAIL_DRAW equ	1		; our drawing was wrong
FAIL_COPY equ	2		; the copy's was
FAIL_EDGE equ	4		; something around the window changed
FAIL_TIME equ	8		; the copy didn't finish
FAIL_OPEN equ	16		; couldn't start it, or attach its console
FAIL_TEXT equ	32		; a console's text wasn't drawn in its window

_DATA	segment word public 'DATA'
result	dw	0		; FAIL_* bits
count	dw	0		; # of drawings
over	dw	0		; # of pixels to draw past the edges
sums	dw	0,0		; the first drawing's checksums
hcon	dw	0		; the copy's console
hwin	dw	0		; and window
session	dw	0		; and session #
con	db	"CON:40,25,0,2,0",0
cmdline	db	"WINTESTS.EXE "
cmdtype	db	"C",0
text	db	"Windows 1",0
lines	db	24 dup (13,10),"Text win"
N_LINES	equ	$ - lines
more	db	13,10,"x"
N_MORE	equ	$ - more
textz	db	"Text win",0
spbuf	SPB	<0,,SFH_NONE,SFH_NONE,SFH_NONE,SFH_NONE,SFH_NONE>
passed	db	"WINTESTS passed",13,10,'$'
failed	db	"WINTESTS failed ("
failnum	db	"00)",13,10,'$'
skipped	db	"WINTESTS skipped (no EGA or VGA)",13,10,'$'
nowins	db	"WINTESTS skipped (windows are disabled)",13,10,'$'
_DATA	ends

STACK	segment	stack
	dw	512 dup (?)
STACK	ends

DGROUP	group	_DATA,STACK
	ENDIF

CODE	segment word public 'CODE'

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

	IFDEF	STUB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; The stub's entry point: says that the tests were skipped, and exits (exit
; code 0).
;
; Inputs:
;	CS = CODE
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	BASIC-DOS (runs the stub, in real mode)
;
DEFPROC	main
	push	cs
	pop	ds
	mov	dx,offset skipped
	mov	ah,DOS_TTY_PRINT
	int	21h
	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
ENDPROC	main

skipped	db	"WINTESTS skipped",13,10,'$'

	ELSE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; WINTESTS' entry point (see the description at the top of this file).
;
; Inputs:
;	SS:SP -> DGROUP's stack
;
; Outputs:
;	None (it exits, with exit code 1 if a test failed)
;
; Modifies:
;	Any
;
; Called by:
;	BASIC-DOS (loads the NE program)
;
DEFPROC	main
	mov	ax,DGROUP
	mov	ds,ax
	ASSUME	DS:DGROUP
	cld
	mov	ah,DOS_PSP_GET
	int	21h
	mov	es,bx
	mov	al,es:[PSP_CMDTAIL+2]	; (after a space)
	cmp	al,"C"			; are we the copy?
	je	mc			; yes
	cmp	al,"F"
	jne	mm
mc:	jmp	copy
mm:	mov	bx,STDOUT
	mov	cx,(GETWINDOW SHL 8) OR SETKEYS_WINDOW
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETKEYS
	int	21h			; does the console know of windows?
	jnc	mm1			; yes
	mov	dx,offset DGROUP:nowins
	jmp	m9
mm1:	mov	cl,SM_MODE
m0:	push	cx
	call	set_mode
	mov	cl,0
	call	get_mode
	pop	cx
	cmp	dl,cl			; does the adapter have the mode?
	je	m2			; yes
	cmp	cl,SM_EGAMODE		; no, so try an EGA's
	mov	cl,SM_EGAMODE
	jne	m0
	mov	cl,MODE_CO80
	call	set_mode
	mov	dx,offset DGROUP:skipped
	jmp	short m9
m2:	call	GFXINIT
	push	0
	push	0
	push	640
	push	480
	push	C_BACK
	call	GFXFILL
	call	run_copy		; test it with a copy that ends
	test	[result],FAIL_OPEN
	jnz	m7
	mov	[cmdtype],"F"
	call	run_copy		; and one that doesn't
	call	text_win
m7:	mov	cl,MODE_CO80
	call	set_mode
	mov	dx,offset DGROUP:passed
	mov	ax,[result]
	test	ax,ax
	jz	m9
	aam				; AH and AL = its digits
	add	word ptr [failnum],ax
	mov	al,byte ptr [failnum]
	xchg	al,byte ptr [failnum+1]
	mov	byte ptr [failnum],al
	mov	dx,offset DGROUP:failed
m9:	mov	ah,DOS_TTY_PRINT
	int	21h
	cmp	[result],1		; carry set if every test passed
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	sbb	al,0			; AL = 0 if so (or 1)
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copy
;
; The copy: draws in its window (and past its edges), leaves the result there
; as a color, and exits, unless it's not supposed to stop.
;
; Inputs:
;	AL = "C" or "F" (if it doesn't stop)
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	copy
	push	ax
	call	GFXINIT
	pop	ax
	mov	[over],7
c1:	push	ax
	call	draw
	pop	ax
	cmp	al,"F"
	je	c1
	cmp	[count],COPIES
	jb	c1
	push	0
	push	0
	push	DRAW_W
	push	DRAW_H
	mov	ax,C_PASS
	cmp	[result],0
	je	c2
	mov	ax,C_FAIL
c2:	push	ax
	call	GFXFILL
	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
ENDPROC	copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; run_copy
;
; Starts a copy (cmdtype) in a session whose console is attached to a window,
; draws until it's done (or for a while, if it doesn't stop, and then ends its
; session, and draws some more), and checks the pixels around the window.
;
; Inputs:
;	DS = DGROUP
;
; Outputs:
;	result updated
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	run_copy
	push	WINX			; clear the last copy's result
	push	WINY
	push	DRAW_W
	push	DRAW_H
	push	C_BACK
	call	GFXFILL
	push	WINX
	push	WINY
	push	DRAW_W
	push	DRAW_H
	call	GFXOPEN
	mov	[hwin],ax
	test	ax,ax
	jz	r8
	mov	dx,offset DGROUP:con
	mov	ax,DOS_HDL_OPENRW
	int	21h
	jc	r8
	mov	[hcon],ax
	xchg	si,ax
	mov	ah,DOS_PSP_GET
	int	21h
	mov	es,bx
	mov	al,es:[PSP_PFT][si]	; AL = the console's SFH
	push	ds
	pop	es
	mov	bx,offset DGROUP:spbuf
	mov	[bx].SPB_SFHIN,al
	mov	[bx].SPB_SFHOUT,al
	mov	[bx].SPB_SFHERR,al
	mov	word ptr [bx].SPB_CMDLINE,offset DGROUP:cmdline
	mov	word ptr [bx].SPB_CMDLINE+2,ds
	sub	cx,cx
	mov	ax,(DOS_UTL_LOAD SHL 8) OR 1
	int	INT_DOSUTIL		; CL = its session #
	jc	r8
	mov	ch,0
	mov	[session],cx
	mov	dx,cx
	mov	ch,byte ptr [hwin]
	mov	cl,SETKEYS_WINDOW
	mov	bx,[hcon]
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETKEYS
	int	21h			; attach the console to the window
	jc	r8
	mov	cx,[session]
	mov	ah,DOS_UTL_START
	int	INT_DOSUTIL
	mov	bx,[hcon]
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jmp	short r1
r8:	or	[result],FAIL_OPEN
	ret
r1:	mov	cx,LIMIT
	cmp	[cmdtype],"C"		; will it stop?
	je	r2			; yes
	mov	cx,30
r2:	push	cx
	call	draw
	push	WINX + 50
	push	WINY + 120
	call	GFXPOINT
	pop	cx
	cmp	ax,C_PASS		; is it done?
	je	r4			; yes
	cmp	ax,C_FAIL
	je	r3			; yes, but it failed
	loop	r2
	cmp	[cmdtype],"C"
	jne	r5
	or	[result],FAIL_TIME
	jmp	short r5
r3:	or	[result],FAIL_COPY
r4:	mov	cx,[session]
	mov	ah,DOS_UTL_WAITEND
	int	INT_DOSUTIL
	jmp	short r6
r5:	mov	cx,[session]
	mov	ax,(DOS_UTL_END SHL 8) OR 1	; (the session)
	int	INT_DOSUTIL
	mov	cx,[session]
	mov	ah,DOS_UTL_WAITEND
	int	INT_DOSUTIL
	mov	cx,10
r5a:	push	cx
	call	draw
	pop	cx
	loop	r5a
r6:	push	[hwin]
	call	GFXCLOSE
;
; Check the rows above and below the window, and the columns beside it.
;
	mov	si,WINX - 1
r7:	push	si
	push	WINY - 1
	call	GFXPOINT
	mov	bx,ax
	push	bx
	push	si
	push	WINY + DRAW_H
	call	GFXPOINT
	pop	bx
	or	bx,ax
	cmp	bx,C_BACK
	jne	r9
	inc	si
	cmp	si,WINX + DRAW_W
	jbe	r7
	mov	si,WINY - 1
r7a:	push	WINX - 1
	push	si
	call	GFXPOINT
	mov	bx,ax
	push	bx
	push	WINX + DRAW_W
	push	si
	call	GFXPOINT
	pop	bx
	or	bx,ax
	cmp	bx,C_BACK
	jne	r9
	inc	si
	cmp	si,WINY + DRAW_H
	jbe	r7a
	ret
r9:	or	[result],FAIL_EDGE
	ret
ENDPROC	run_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; text_win
;
; Writes text on a console attached to a window, and checks the window.
;
; Inputs:
;	DS = DGROUP
;
; Outputs:
;	result updated
;
; Modifies:
;	Any
;
; Called by:
;	main
;
DEFPROC	text_win
	push	WINX			; draw the text ourselves
	push	REFY
	push	ds
	push	offset DGROUP:textz
	push	7
	push	0
	call	GFXTEXT
	push	WINX
	push	TXTY
	push	160
	push	TXT_ROWS * 8
	call	GFXOPEN
	mov	[hwin],ax
	mov	dx,offset DGROUP:con
	mov	ax,DOS_HDL_OPENRW
	int	21h
	jc	t8
	mov	[hcon],ax
	push	ax
	push	[hwin]
	call	GFXATTACH
	test	ax,ax
	jnz	t8
	mov	dx,offset DGROUP:lines + N_LINES - 8
	mov	cx,8
	call	write
	mov	bx,TXTY			; it's on the first row
	call	chk_text
	mov	dx,offset DGROUP:lines
	mov	cx,N_LINES
	call	write
	mov	bx,TXTY + (TXT_ROWS - 1) * 8	; now it's on the last one
	call	chk_text
	mov	dx,offset DGROUP:more
	mov	cx,N_MORE
	call	write
	mov	bx,TXTY + (TXT_ROWS - 2) * 8	; and then the one above that
	call	chk_text
	push	[hcon]
	push	0
	call	GFXATTACH
	mov	dx,offset DGROUP:more
	mov	cx,N_MORE
	call	write
	mov	bx,TXTY + (TXT_ROWS - 2) * 8	; where it stays now
	call	chk_text
	mov	bx,[hcon]
	mov	ah,DOS_HDL_CLOSE
	int	21h
	push	[hwin]
	call	GFXCLOSE
	ret
t8:	or	[result],FAIL_TEXT
	ret
ENDPROC	text_win

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write
;
; Writes text on the console.
;
; Inputs:
;	DS:DX -> text, CX = length
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX
;
; Called by:
;	text_win
;
DEFPROC	write
	mov	bx,[hcon]
	mov	ah,DOS_HDL_WRITE
	int	21h
	ret
ENDPROC	write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_text
;
; Compares the 8 characters at the left edge of the window to the ones that
; text_win drew.
;
; Inputs:
;	BX = y
;
; Outputs:
;	result updated if they're different
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	text_win
;
DEFPROC	chk_text
	mov	di,REFY
ct1:	mov	si,WINX
ct2:	push	bx
	push	si
	push	bx
	call	GFXPOINT
	push	ax
	push	si
	push	di
	call	GFXPOINT
	pop	cx
	pop	bx
	cmp	ax,cx
	jne	ct8
	inc	si
	cmp	si,WINX + 64
	jb	ct2
	inc	bx
	inc	di
	cmp	di,REFY + 8
	jb	ct1
	ret
ct8:	or	[result],FAIL_TEXT
	ret
ENDPROC	chk_text

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; draw
;
; Draws a rectangle, a smaller one in it, and two strings, in colors
; that depend on count, and checks them.
;
; Inputs:
;	DS = DGROUP
;
; Outputs:
;	count and result updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	copy, run_copy
;
DEFPROC	draw
	mov	si,[count]
	inc	[count]
	and	si,7
	lea	di,[si+3]
	and	di,7
	or	si,8			; SI = outside color
	or	di,8			; DI = inside color
	mov	ax,[over]
	neg	ax
	push	ax
	push	ax
	neg	ax
	add	ax,ax
	mov	bx,ax
	add	ax,DRAW_W
	push	ax
	add	bx,DRAW_H
	push	bx
	push	si
	call	GFXFILL
	push	13
	push	17
	push	DRAW_W - 30
	push	DRAW_H - 40
	push	di
	call	GFXFILL
	mov	cx,si
	push	0
	push	0
	call	chk_color
	push	DRAW_W - 1
	push	DRAW_H - 1
	call	chk_color
	push	12
	push	17
	call	chk_color
	push	13
	push	16
	call	chk_color
	push	13 + DRAW_W - 30
	push	17
	call	chk_color
	mov	cx,di
	push	13
	push	17
	call	chk_color
	push	13 + DRAW_W - 30 - 1
	push	17 + DRAW_H - 40 - 1
	call	chk_color
	push	21
	push	30
	push	ds
	push	offset DGROUP:text
	push	9
	push	14
	call	GFXTEXT
	mov	bx,30
	mov	di,offset DGROUP:sums
	call	chk_sum
	push	24
	push	50
	push	ds
	push	offset DGROUP:textz
	push	12
	push	3
	call	GFXTEXT
	mov	bx,50
	mov	di,offset DGROUP:sums+2
	call	chk_sum
	cmp	[over],0		; are we the copy?
	je	d9			; no
	push	DRAW_W - 12		; yes, so go past the edges
	push	100
	push	ds
	push	offset DGROUP:text
	push	9
	push	14
	call	GFXTEXT
	push	-12
	push	DRAW_H - 4
	push	ds
	push	offset DGROUP:text
	push	9
	push	14
	call	GFXTEXT
d9:	ret
ENDPROC	draw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_color
;
; Checks a pixel's color.
;
; Inputs:
;	CX = color
;	[BP+6] = x, [BP+4] = y (which it removes)
;
; Outputs:
;	result updated if it has another color
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	draw
;
DEFPROC	chk_color
	push	bp
	mov	bp,sp
	push	cx
	push	word ptr [bp+6]
	push	word ptr [bp+4]
	call	GFXPOINT
	pop	cx
	cmp	ax,cx
	je	cc9
	or	[result],FAIL_DRAW
cc9:	pop	bp
	ret	4
ENDPROC	chk_color

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_sum
;
; Sums the colors of an area 64 pixels wide and 8 high at x = 24, and compares
; that to the first drawing's sum.
;
; Inputs:
;	BX = y, DS:DI -> sum (or 0, before the first drawing)
;
; Outputs:
;	result updated if the sum is different
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	draw
;
DEFPROC	chk_sum
	push	bp
	sub	bp,bp			; BP = sum
	mov	si,8
cs1:	mov	cx,64
cs2:	push	bx
	push	cx
	mov	ax,cx
	add	ax,23
	push	ax
	push	bx
	call	GFXPOINT
	pop	cx
	pop	bx
	rol	bp,1
	add	bp,ax
	loop	cs2
	inc	bx
	dec	si
	jnz	cs1
	or	bp,1			; (never zero)
	cmp	word ptr [di],0		; the first one?
	jne	cs3			; no
	mov	[di],bp
cs3:	cmp	[di],bp
	je	cs9
	or	[result],FAIL_DRAW
cs9:	pop	bp
	ret
ENDPROC	chk_sum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_mode
;
; Sets the console's video mode, or gets it.
;
; Inputs:
;	CL = mode (or 0 for get_mode)
;
; Outputs:
;	Carry clear if successful, set if not
;	DL = mode (get_mode only)
;
; Modifies:
;	AX, BX, CH, DX
;
; Called by:
;	main
;
DEFPROC	set_mode
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETMODE
	jmp	short sm1
	DEFLBL	get_mode,near
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETMODE
sm1:	mov	ch,0
	mov	bx,STDOUT
	int	21h
	ret
ENDPROC	set_mode

	ENDIF

CODE	ends

	end	main
