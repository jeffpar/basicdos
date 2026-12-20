;
; BASIC-DOS System Runtime Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for READ and RESTORE (see genmisc.asm), and TIMER.
;
; This module is part of COMMAND's overlay (see tail.asm), so although it's
; outside COMMAND's core (see CMD.LRF), it's also available to programs on a
; 64K machine.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	fpu.inc

CODE    SEGMENT

	EXTNEAR	<allocStr,rtError,fpuOp>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readData
;
; Used by "READ var[,var]...", which calls us for each var, to get the next
; DATA item as a string.  Rather than collecting DATA items when the program
; is generated, we scan the program's text for them as needed, keeping track
; of where we are in DATA_STATE (see genInit and freeCache, which reset it).
; A quoted item may contain commas and colons (but not quotes), and an
; unquoted item ends at a comma, colon, or the end of the line, with leading
; and trailing whitespace removed.
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated (the item's string value)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genRead, genReadVars
;
DEFPROC	readData,FAR
	RETVAR	retItem,dword
	ENTER
	push	ds
	mov	di,ss:[PSP_HEAP]
	mov	si,ss:[di].DATA_STATE.DATA_OFF
	mov	dx,ss:[di].DATA_STATE.DATA_END
	mov	cx,ss:[di].DATA_STATE.DATA_SEG
	jcxz	rdt0			; start at the first line
	mov	ds,cx
	test	dx,dx			; at the start of a line?
	jz	rdt1			; yes
	cmp	byte ptr ss:[di].DATA_STATE.DATA_ITEM,0
	je	rdt3			; look for another DATA statement
	jmp	rdt6			; get the next DATA item

rdtX:	mov	al,BERR_NODATA		; "Out of DATA"
	jmp	rtError

rdt0:	mov	cx,ss:[di].TBLKDEF.BLK_NEXT
	jcxz	rdtX			; there's no program text
	mov	ds,cx
	mov	si,size TBLK
rdt1:	cmp	si,ds:[BLK_FREE]	; any more lines in this block?
	jb	rdt2			; yes
	mov	cx,ds:[BLK_NEXT]	; no, so go to the next block
	jcxz	rdtX			; there are no more
	mov	ds,cx
	mov	si,size TBLK
	jmp	rdt1
rdt2:	lodsw				; skip the line's label #
	lodsb
	mov	ah,0
	mov	dx,si
	add	dx,ax			; DX = end of the line
;
; Check the statement at DS:SI for DATA (or REM, which ends the line).
;
rdt3:	call	dataSkip		; skip whitespace
	mov	cx,dx
	sub	cx,si			; CX = # chars left on the line
	jbe	rdtN			; none
	cmp	byte ptr [si],"'"	; remark?
	je	rdtN			; yes
	mov	ax,[si]
	and	ax,0DFDFh		; (upper-case letters)
	cmp	cx,3
	jb	rdt4
	cmp	ax,'ER'			; "RE"?
	jne	rdt3a
	mov	al,[si+2]
	and	al,0DFh
	cmp	al,'M'			; "REM"?
	je	rdtN			; yes, so skip the line
rdt3a:	cmp	cx,4
	jb	rdt4
	cmp	ax,'AD'			; "DA"?
	jne	rdt4
	mov	ax,[si+2]
	and	ax,0DFDFh
	cmp	ax,'AT'			; "DATA"?
	jne	rdt4
	cmp	cx,4			; anything after it?
	je	rdt3b			; no
	mov	al,[si+4]
	and	al,0DFh
	sub	al,'A'
	cmp	al,26			; another letter (eg, "DATAX")?
	jb	rdt4			; yes
rdt3b:	add	si,4			; DS:SI -> 1st DATA item
	jmp	short rdt6
;
; Skip the statement (ie, up to a colon outside of quotes, or a remark).
;
rdt4:	cmp	si,dx
	jae	rdtN
	lodsb
	cmp	al,'"'
	je	rdt5
	cmp	al,"'"
	je	rdtN
	cmp	al,':'
	je	rdt3
	jmp	rdt4
rdt5:	cmp	si,dx
	jae	rdtN
	lodsb
	cmp	al,'"'
	jne	rdt5
	jmp	rdt4
rdtN:	mov	si,dx			; go to the next line
	jmp	rdt1
;
; Get the DATA item at DS:SI (from CX to BX).
;
rdt6:	call	dataSkip		; skip whitespace
	mov	cx,si			; CX -> start of item
	mov	bx,si			; BX -> end of item
	cmp	si,dx
	jae	rdt9			; the item is empty
	cmp	byte ptr [si],'"'	; quoted item?
	jne	rdt7			; no
	inc	si
	mov	cx,si
rdt6a:	cmp	si,dx
	jae	rdt6b
	lodsb
	cmp	al,'"'
	jne	rdt6a
	dec	si			; SI -> closing quote
rdt6b:	mov	bx,si
	jmp	short rdt9

rdt7:	cmp	si,dx
	jae	rdt8
	mov	al,[si]
	cmp	al,','
	je	rdt8
	cmp	al,':'
	je	rdt8
	inc	si
	jmp	rdt7
rdt8:	mov	bx,si			; remove trailing whitespace
rdt8a:	cmp	bx,cx
	jbe	rdt9
	mov	al,[bx-1]
	cmp	al,' '
	je	rdt8b
	cmp	al,CHR_TAB
	jne	rdt9
rdt8b:	dec	bx
	jmp	rdt8a
;
; Find the delimiter that follows the item: a comma means there are more
; items, whereas a colon (or the end of the line) ends the DATA statement.
;
rdt9:	mov	ah,1			; AH = 1 (more items)
rdt9a:	cmp	si,dx
	jae	rdt9b
	lodsb
	cmp	al,','
	je	rdt9c
	cmp	al,':'
	jne	rdt9a
rdt9b:	mov	ah,0			; AH = 0 (no more items)
rdt9c:	mov	di,ss:[PSP_HEAP]
	mov	ss:[di].DATA_STATE.DATA_OFF,si
	mov	ss:[di].DATA_STATE.DATA_SEG,ds
	mov	ss:[di].DATA_STATE.DATA_END,dx
	mov	byte ptr ss:[di].DATA_STATE.DATA_ITEM,ah
	mov	si,cx
	mov	cx,bx
	sub	cx,si			; CX = length of item
	sub	ax,ax
	cwd				; DX:AX = empty string
	jcxz	rdt10
	call	allocStr		; ES:DI -> new string
	mov	ax,di
	mov	dx,es			; DX:AX = string value
	inc	di
	rep	movsb			; copy the item to it
rdt10:	mov	[retItem]._OFF,ax
	mov	[retItem]._SEG,dx
	pop	ds
	LEAVE
	RETURN
ENDPROC	readData

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dataSkip
;
; Skips spaces and tabs in DATA text.
;
; Inputs:
;	DS:SI -> text
;	DX = end of text
;
; Outputs:
;	DS:SI -> first character that isn't a space or tab (or DX)
;
; Modifies:
;	AL, SI
;
; Called by:
;	readData
;
DEFPROC	dataSkip
dsk1:	cmp	si,dx
	jae	dsk9
	mov	al,[si]
	cmp	al,' '
	je	dsk2
	cmp	al,CHR_TAB
	jne	dsk9
dsk2:	inc	si
	jmp	dsk1
dsk9:	ret
ENDPROC	dataSkip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; restoreData
;
; Used by "RESTORE [line]": with no line # (zero), the next READ starts over
; with the first DATA item; otherwise, it starts with the first DATA item at
; or after the specified line (which must exist).
;
; Inputs:
;	32-bit line # (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	genRestore
;
DEFPROC	restoreData,FAR
	ARGVAR	dataLine,dword
	ENTER
	push	ds
	mov	di,ss:[PSP_HEAP]
	sub	ax,ax
	mov	ss:[di].DATA_STATE.DATA_SEG,ax	; start over
	mov	dx,[dataLine].LW
	test	dx,dx			; line # specified?
	jz	rst9			; no
	mov	cx,ss:[di].TBLKDEF.BLK_NEXT
rst1:	jcxz	rst8			; no more blocks
	mov	ds,cx
	mov	si,size TBLK
rst2:	cmp	si,ds:[BLK_FREE]	; any more lines in this block?
	jae	rst3			; no
	cmp	[si],dx			; is this the line?
	je	rst4			; yes
	mov	al,[si+2]
	mov	ah,0
	add	si,ax
	add	si,3			; skip the label #, length, and text
	jmp	rst2
rst3:	mov	cx,ds:[BLK_NEXT]
	jmp	rst1
rst4:	mov	ss:[di].DATA_STATE.DATA_OFF,si
	mov	ss:[di].DATA_STATE.DATA_SEG,ds
	mov	word ptr ss:[di].DATA_STATE.DATA_END,0
rst9:	pop	ds
	LEAVE
	RETURN
rst8:	mov	al,BERR_NOLINE		; "Undefined line number"
	jmp	rtError
ENDPROC	restoreData

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getTimer (TIMER)
;
; Returns the number of seconds since midnight, with hundredths (from the
; DOS time, like TIME$), as a double; without the FPU driver, there are no
; doubles, so it returns whole seconds instead (see genFuncExpr).
;
; Inputs:
;	pointer to double result (in a slot), or 32-bit return value if there's
;	no FPU driver
;
; Outputs:
;	double (or 32-bit) result updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	TIMER_DATA (TIMER)
;
DEFPROC	getTimer,FAR
	RETVAR	pTimer,dword
	LOCVAR	timerBuf,byte,16
	ENTER
	mov	ah,DOS_MSC_GETTIME
	int	21h			; CH,CL,DH,DL = hour,min,sec,1/100s
	mov	bx,dx			; BH = seconds, BL = hundredths
	mov	al,60
	mul	ch
	mov	ch,0
	add	ax,cx			; AX = minutes since midnight
	cmp	word ptr ss:[PSP_FPUTBL]._SEG,0
	jne	gt1			; FPU driver present
	mov	cx,60
	mul	cx
	add	al,bh
	adc	ah,0
	adc	dx,0			; DX:AX = seconds since midnight
	mov	[pTimer].LW,ax
	mov	[pTimer].HW,dx
	jmp	short gt9
gt1:	mov	cx,6000
	mul	cx			; DX:AX = minutes in hundredths
	xchg	cx,ax
	mov	al,100
	mul	bh
	add	al,bl
	adc	ah,0
	add	ax,cx
	adc	dx,0			; DX:AX = hundredths since midnight
	push	dx
	push	ax			; push that long
	sub	cx,cx
	push	cx
	mov	cl,100
	push	cx			; and 100
	push	ss
	pop	es
	lea	di,[timerBuf]		; ES:DI -> two doubles
	mov	bx,FPU_CVT2LD
	call	fpuOp			; convert both longs to doubles
	les	di,[pTimer]		; ES:DI -> result
	mov	bx,FPU_DIV
	call	fpuOp			; and divide them
	pop	ax
	pop	ax			; discard the result's far pointer
gt9:	LEAVE
	RETURN
ENDPROC	getTimer

	even
	DEFLBL	OVL_END,byte		; end of the overlay (see tail.asm)

CODE	ENDS

	end
