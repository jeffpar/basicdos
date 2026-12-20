;
; BASIC-DOS More Utility
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: MORE [file]
;
; Displays input (or the specified file) one screen at a time.  After each
; screen, "-- More --" is displayed, and a key is read from STDERR (since
; STDIN is usually a pipe); press ENTER to display one more line, any other key
; to display another screen, or CTRL-C to stop.
;
	include	utilvars.inc

CODE    SEGMENT

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; MORE's entry point: parses the arguments, opens the file (if any), gets the
; console dimensions, and displays the lines of input, waiting for a key
; before each line that won't fit on the current page.
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (runs the program)
;
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	mov	bp,ds:[PSP_HEAP]	; BP -> UTILVARS
	call	getArgs
	cmp	[bp].UV_NFILES,0	; was a file specified?
	je	m1			; no
	mov	dx,[bp].UV_FILES
	call	openFile
	jc	m9
;
; Get the console dimensions (DL = cols, DH = rows).
;
m1:	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDIM
	mov	bx,STDOUT
	int	21h
	jnc	m2
	mov	dx,(25 SHL 8) OR 80	; STDOUT doesn't support GETDIM
m2:	dec	dh			; leave the last row for the prompt
	mov	word ptr [bp].UV_COLS,dx; and UV_ROWS

m3:	call	readLine		; DX -> line, CX = length
	jc	m9
	call	countRows		; AL = # rows the line will occupy
	add	al,[bp].UV_USED
	cmp	al,[bp].UV_ROWS		; will it fit on this page?
	jbe	m4			; yes
	push	cx
	push	dx
	call	waitKey
	pop	dx
	pop	cx
;
; ENTER displays only this line, so it fills the page, and the next line (if
; any) will wait for another key.
;
	cmp	al,CHR_RETURN		; was ENTER pressed?
	mov	al,[bp].UV_ROWS
	je	m4			; yes
	call	countRows		; no, so this line starts a new page
m4:	mov	[bp].UV_USED,al
	call	writeOut
	jmp	m3

m9:	jmp	exit
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; countRows
;
; Calculates the number of console rows a line will occupy, assuming that
; output wraps at the last column and that tabs stop every 8 columns.
;
; Inputs:
;	BP -> UTILVARS
;	DX -> line
;	CX = length
;
; Outputs:
;	AL = # rows
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	main
;
DEFPROC	countRows
	push	cx
	mov	si,dx
	sub	bx,bx			; BL = column, BH = extra rows
cr1:	lodsb
	cmp	al,CHR_RETURN		; end of the line?
	je	cr9			; yes
	cmp	al,CHR_LINEFEED
	je	cr9
	cmp	al,CHR_TAB
	jne	cr2
	or	bl,7			; advance to the next tab stop
cr2:	inc	bx
	cmp	bl,[bp].UV_COLS		; past the last column?
	jb	cr3			; no
	sub	bl,[bp].UV_COLS		; yes, so wrap
	inc	bh
cr3:	loop	cr1
cr9:	mov	al,bh
	inc	ax			; AL = # rows
	pop	cx
	ret
ENDPROC	countRows

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; waitKey
;
; Displays the prompt, waits for a key, and then erases the prompt.
;
; Inputs:
;	None
;
; Outputs:
;	AL = the key (never CHR_RETURN if the read failed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	main
;
DEFPROC	waitKey
	mov	dx,offset MORE_MSG
	mov	cx,MORE_LEN
	call	writeOut
wk1:	push	ax
	mov	dx,sp
	mov	cx,1
	mov	bx,STDERR
	mov	ah,DOS_HDL_READ
	int	21h
	pop	dx			; DL = the byte (if any)
	jc	wk2
	dec	ax			; was a byte read?
	jnz	wk2			; no
	test	dl,dl			; non-ASCII key (null + scan code)?
	jz	wk1			; yes, so read its scan code, too
wk2:	push	dx
	mov	dx,offset ERASE_MSG
	mov	cx,ERASE_LEN
	call	writeOut
	pop	ax			; AL = the key
	ret
ENDPROC	waitKey

MORE_MSG	db	"-- More --"
MORE_LEN	equ	$ - MORE_MSG
ERASE_MSG	db	13,"          ",13
ERASE_LEN	equ	$ - ERASE_MSG

SW_LIST	db	0
SW_LEN	equ	$ - SW_LIST

	include	utilproc.inc

	COMHEAP	<size UTILVARS + STACK_LEN>

CODE	ENDS

	end	main
