;
; BASIC-DOS Command Processor: Event Trapping Helpers
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The parts of event trapping that call DOS (see event.asm): genOnEvent
; (for a line #), and the helpers for the program's event block (allocating,
; freeing, and restoring it, giving the console its keys to trap, and
; TIMER's clock), which are separate only because event.asm has no symbol
; space for them (it has the BIOS's scan codes instead; see KEY_SCANS).
; Like event.asm, this module is linked after INIT.OBJ, outside COMMAND's
; core (see CMD.LRF).
;
	DOSFUNC equ 1
	include	cmd.inc
	include	gen.inc
	include	event.inc

CODE	SEGMENT

	EXTNEAR	<genLong,genGoto,genCallCS,genPushImm,peekNextToken,evNoMem>
	EXTBYTE	<KEY_SCANS>
	extrn	evSet:far
	EXTABS	<TOK_GOSUB,TOK_TIMER>

	ASSUME	CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genOnEvent
;
; Generate code for "ON KEY(n) GOSUB line" or "ON TIMER(n) GOSUB line", which
; looks like:
;
;	(push n, converted to a long)
;	push	EVA_SET (plus EVA_TIMER for TIMER)
;	call	evSet
;	jmp	line
;
; or, for "GOSUB 0", which removes the handler, a push of EVA_CLR (plus
; EVA_TIMER) and the call.  It also gives the program its event block, if it
; doesn't have one yet, so that the lines generated after this one check for
; events (see genEvCheck); without memory for it, evSet reports the error.
;
; Inputs:
;	AL = TOK_KEY or TOK_TIMER (the next token)
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genOn
;
DEFPROC	genOnEvent
	sub	dx,dx
	cmp	al,TOK_TIMER		; ON TIMER?
	jne	goe1			; no
	mov	dh,EVA_TIMER SHR 8	; yes
goe1:	push	dx
	push	es
	call	evAlloc
	pop	es
	mov	si,ds:[PSP_HEAP]
	mov	bx,[si].TOKLET_NEXT	; consume KEY or TIMER
	call	genLong			; push n
	pop	dx
	jc	goe9
	cmp	ah,CLS_KEYWORD
	jne	goe8
	cmp	al,TOK_GOSUB
	jne	goe8
	add	bx,size TOKLET		; consume GOSUB
	mov	al,CLS_DEC
	call	peekNextToken
	jbe	goe8
	push	dx
	DOSUTIL	ATOI32D			; DX:AX = line #
	or	ax,dx
	pop	dx
	jnz	goe2
	mov	si,ds:[PSP_HEAP]
	mov	bx,[si].TOKLET_NEXT	; consume the zero
	add	dl,EVA_CLR
	GENPUSH	dx
	GENCALL	evSet
	clc
	ret
goe2:	add	dl,EVA_SET
	GENPUSH	dx
	GENCALL	evSet
	jmp	genGoto			; JMP line (always 5 bytes)
goe8:	stc
goe9:	ret
ENDPROC	genOnEvent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evUser
;
; For "KEY n,string" with n = 15-20 (see keyDef): the string's two characters
; are the states that the key needs (eg, 04h for CTRL, 08h for ALT, or 01h-03h
; for SHIFT; the others, such as CAPS LOCK, are ignored) and its scan code.
;
; Inputs:
;	AX = user key (0-5 for keys 15-20)
;	CL = states
;	CH = scan code
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, ES
;
; Called by:
;	keyDef
;
DEFPROC	evUser
	push	ax
	call	evAlloc			; ES = the program's event block
	pop	bx
	jnc	eu1
	jmp	evNoMem		; (not enough memory)
eu1:	and	cl,0Fh			; CL = SHIFT, CTRL, and ALT
	test	cl,03h			; either SHIFT key?
	jz	eu2			; no
	or	cl,03h			; yes (see trap_key)
eu2:	xchg	cl,ch			; CX = states (HI) and scan code (LO)
	add	bx,bx
	mov	es:[EVT_USER][bx],cx	; (and falls into evKeys)
ENDPROC	evUser

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evKeys
;
; Gives the console the keys that are ON (or STOP), so that it traps them.
;
; Inputs:
;	ES = event block
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	evCheck (via evSend), evClear (via evSend), evRestore, evSet, evUser
;	(falls into it)
;
DEFPROC	evKeys
	sub	si,si
	mov	es:[EVT_NKEYS],0
ek1:	sub	ax,ax			; (a key that's OFF)
	test	es:[EVT_STATE][si],EVS_ON
	jz	ek3
	inc	es:[EVT_NKEYS]
	cmp	si,EV_USER		; a user key?
	jae	ek2			; yes
	mov	al,cs:KEY_SCANS[si]
	jmp	short ek3
ek2:	mov	bx,si
	add	bx,bx
	mov	ax,es:[EVT_USER - EV_USER * 2][bx]
ek3:	mov	bx,si
	add	bx,bx
	mov	es:[EVT_KEYS][bx],ax
	inc	si
	cmp	si,TRAP_MAX
	jb	ek1
	mov	cx,TRAP_MAX
	DEFLBL	evSend,near
;
; evSend: send CX keys (or 0 to keep them), and record a pending key.
;
	push	ds
	push	es
	pop	ds
	mov	si,offset EVT_KEYS	; DS:SI -> the keys
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_TRAPKEYS
	mov	bx,STDIN
	int	21h			; DX = a key that was pressed, if any
	pop	ds
	jc	ek9			; (eg, STDIN isn't the console)
	mov	si,dx
	dec	si			; SI = its index
	js	ek9			; (there isn't one)
	or	es:[EVT_STATE][si],EVS_PEND
ek9:	ret
ENDPROC	evKeys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evReset
;
; Starts TIMER's seconds now (see evCheck).  Its evLoad entry starts them at
; the last check instead.
;
; Inputs:
;	ES = event block
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	evCheck (via evLoad), evSet
;
DEFPROC	evReset
	call	evNow
	mov	es:[EVT_LAST].LW,ax
	mov	es:[EVT_LAST].HW,dx
	DEFLBL	evLoad,near
	mov	ax,es:[EVT_SECS].LW
	mov	dx,es:[EVT_SECS].HW
	mov	es:[EVT_LEFT].LW,ax
	mov	es:[EVT_LEFT].HW,dx
	ret
ENDPROC	evReset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evNow
;
; Returns the time, as the number of seconds since midnight.
;
; Inputs:
;	None
;
; Outputs:
;	DX:AX = seconds
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	evCheck, evReset
;
DEFPROC	evNow
	mov	ah,DOS_MSC_GETTIME
	int	21h			; CH,CL,DH = hour,min,sec
	mov	bl,dh
	mov	al,60
	mul	ch
	mov	ch,0
	add	ax,cx			; AX = minutes since midnight
	mov	cx,60
	mul	cx
	add	al,bl
	adc	ah,0
	adc	dx,0			; DX:AX = seconds since midnight
	ret
ENDPROC	evNow

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evAlloc
;
; Returns the program's event block, allocating it (with nothing ON) if it
; doesn't have one yet.
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear and ES = event block if successful, carry set if not
;
; Modifies:
;	AX, ES
;
; Called by:
;	evSet, evUser, genOnEvent
;
DEFPROC	evAlloc
	push	bx
	mov	bx,ss:[PSP_HEAP]
	mov	ax,ss:[bx].EVT_SEG
	test	ax,ax			; is there a block yet?
	jnz	ea8			; yes
	push	bx
	mov	bx,(size EVT + 15) SHR 4
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_HIGH
	int	21h			; AX = the block's segment
	pop	bx
	jc	ea9
	mov	ss:[bx].EVT_SEG,ax
	push	cx
	push	di
	mov	es,ax
	sub	di,di
	mov	cx,size EVT
	mov	al,0
	rep	stosb
	inc	es:[EVT_COUNT]		; (poll at the next line)
	pop	di
	pop	cx
	mov	ax,es
ea8:	mov	es,ax			; (carry clear)
ea9:	pop	bx
	ret
ENDPROC	evAlloc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evFree
;
; Frees the program's event block (EVT_SEG must be set), so that the console
; no longer traps any keys.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX
;
; Called by:
;	doChain, keepCode
;
DEFPROC	evFree
	push	bx
	push	es
	mov	bx,ss:[PSP_HEAP]
	sub	cx,cx
	xchg	cx,ss:[bx].EVT_SEG
	call	evClear
	mov	ah,DOS_MEM_FREE
	int	21h
	pop	es
	pop	bx
	ret
ENDPROC	evFree

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evClear
;
; Tells the console to trap no keys, when the program's event block is freed
; (see evFree) or set aside while the program runs a BAS or BAT file (see
; saveChains).
;
; Inputs:
;	CX = event block
;
; Outputs:
;	ES = event block
;
; Modifies:
;	ES
;
; Called by:
;	evFree, saveChains
;
DEFPROC	evClear
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	mov	es,cx
	mov	es:[EVT_KEYS],0		; (one key that's OFF)
	mov	cx,1
	call	evSend
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	evClear

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evRestore
;
; For restoreChains, with the event block that saveChains set aside: if the
; caller's chains are being restored, so is its event block (and the console
; traps its keys again); otherwise, the block is freed.
;
; Inputs:
;	AL = 0 to restore the block, nonzero to free it
;	CX = event block
;
; Outputs:
;	None
;
; Modifies:
;	CX, SI, ES
;
; Called by:
;	restoreChains
;
DEFPROC	evRestore
	push	ax
	push	bx
	push	dx
	mov	es,cx
	test	al,al			; restoring the block?
	jnz	rs1			; no
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].EVT_SEG,cx
	call	evKeys
	jmp	short rs9
rs1:	mov	ah,DOS_MEM_FREE
	int	21h
rs9:	pop	dx
	pop	bx
	pop	ax
	ret
ENDPROC	evRestore

CODE	ENDS

	end
