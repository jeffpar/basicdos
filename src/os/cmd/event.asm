;
; BASIC-DOS Command Processor: Event Trapping
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Generates and runs the code for "ON KEY(n) GOSUB line", "ON TIMER(n) GOSUB
; line", "KEY(n) ON|OFF|STOP", and "TIMER ON|OFF|STOP".  A program's events
; have a block of their own (see EVT and EVT_SEG), which the first ON KEY or
; ON TIMER statement allocates as it's generated, so that every line generated
; after it begins with a call to evCheck (see genEvCheck); a line generated
; before it never checks for events (each WEND checks, too, for one-line
; loops).  Every EV_POLL checks, evCheck gets any trapped keys that were
; pressed from the console (which removes them from the keys that the program
; reads; see IOCTL_TRAPKEYS) and checks the TIMER, and then runs the handler
; of the first pending event that's ON, as a GOSUB that returns through
; evReturn.  As in MSBASIC, the event is stopped until then, so its handler
; isn't entered again.
;
; The block is freed when the program ends (see keepCode) or CHAINs (see
; doChain), and a BAS or BAT file that the program runs starts without one
; (see saveChains and restoreChains).
;
; This module is linked after INIT.OBJ, so it's outside COMMAND's core (see
; CMD.LRF): genCommands reports "Not enough memory" for TIMER if only the core
; was loaded, ON and KEY reach it through upper code, and the core calls it
; only when EVT_SEG is set, which nothing else does.
;
	DOSFUNC equ 1
	BIOSKEY equ 1
	include	cmd.inc
	include	gen.inc
	include	bios.inc

CODE	SEGMENT

	EXTNEAR	<genLong,genGoto,genCallCS,genPushImm,genPushImmLong>
	EXTNEAR	<getNextToken,peekNextToken,doGosub,rtError,strIllegal>
	EXTABS	<TOK_GOSUB,TOK_TIMER,TOK_ON,TOK_OFF,TOK_STOP>

	ASSUME	CS:CODE, DS:DATA, ES:DATA, SS:DATA

EV_MAX		equ	TRAP_MAX + 1	; KEY(1) through KEY(20), then TIMER
EV_TIMER	equ	TRAP_MAX	; TIMER's index
EV_USER		equ	14		; index of KEY(15), the first user key
EV_POLL		equ	16		; checks between polls (see evCheck)

EVT		struc
EVT_COUNT	db	?		; lines until the next poll
EVT_NKEYS	db	?		; # of keys that are ON (see evKeys)
EVT_STATE	db	EV_MAX dup (?)	; each trap's EVS_* bits
EVT_ADDR	dd	EV_MAX dup (?)	; each trap's handler (a JMP), if any
EVT_KEYS	dw	TRAP_MAX dup (?); the keys to trap (see IOCTL_TRAPKEYS)
EVT_USER	dw	6 dup (?)	; KEY 15-20's keys (see evUser)
EVT_SECS	dd	?		; TIMER's interval, in seconds
EVT_LEFT	dd	?		; seconds left until TIMER's next event
EVT_LAST	dd	?		; when TIMER was checked (see evNow)
EVT		ends

EVS_ON		equ	01h		; ON (or STOP)
EVS_STOP	equ	02h		; STOP
EVS_PEND	equ	04h		; an event is pending
EVS_RUN		equ	08h		; the handler is running

EVA_OFF		equ	0		; evSet's actions
EVA_ON		equ	1
EVA_STOP	equ	2
EVA_SET		equ	3		; set the handler (ON ... GOSUB line)
EVA_CLR		equ	4		; remove the handler (ON ... GOSUB 0)
EVA_TIMER	equ	100h		; (the action is for TIMER, not KEY(n))

;
; The scan codes of KEY(1) through KEY(14): F1-F10 and the cursor keys.
;
KEY_SCANS	db	SCAN_F1,SCAN_F2,SCAN_F3,SCAN_F4,SCAN_F5
		db	SCAN_F6,SCAN_F7,SCAN_F8,SCAN_F9,SCAN_F10
		db	SCAN_UP,SCAN_LEFT,SCAN_RIGHT,SCAN_DOWN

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
; genEvState
;
; Generate code for the ON, OFF, or STOP of "KEY(n) ON|OFF|STOP" (after the
; code that pushes n) or "TIMER ON|OFF|STOP" (after the code that pushes a
; zero), which pushes EVA_ON, EVA_OFF, or EVA_STOP (plus EVA_TIMER for TIMER)
; and calls evSet.
;
; Inputs:
;	AX = next token (AH = class, AL = token)
;	CL = 0 for KEY(n), 1 for TIMER
;	DS:BX -> TOKLETs (at that token)
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genKeyDef, genTimer
;
DEFPROC	genEvState
	cmp	ah,CLS_KEYWORD
	jne	ges8
	mov	dh,cl			; DH = 1 for TIMER (see EVA_TIMER)
	mov	dl,EVA_OFF
	cmp	al,TOK_OFF
	je	ges1
	inc	dx			; EVA_ON
	cmp	al,TOK_ON
	je	ges1
	inc	dx			; EVA_STOP
	cmp	al,TOK_STOP
	jne	ges8
ges1:	add	bx,size TOKLET		; consume ON, OFF, or STOP
	GENPUSH	dx
	GENCALL	evSet
	clc
	ret
ges8:	stc
	ret
ENDPROC	genEvState

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genTimer
;
; Generate code for "TIMER ON|OFF|STOP" (see genEvState).  TIMER is also a
; function (see getTimer), which genExpr handles.
;
; Inputs:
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
;	KEYWORD_TOKENS (TIMER)
;
DEFPROC	genTimer
	GENPUSH	0,0			; (TIMER has no n)
	mov	al,CLS_KEYWORD
	call	getNextToken		; (which skips any whitespace)
	jbe	ges8
	sub	bx,size TOKLET		; DS:BX -> the keyword (for genEvState)
	mov	ah,CLS_KEYWORD
	mov	cl,1
	jmp	genEvState
ENDPROC	genTimer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genEvCheck
;
; Generate a call to evCheck at the start of a line (and at a WEND), unless
; the line is in a function block, which runs in the middle of an expression
; (see gnl5).
;
; Inputs:
;	SS:BX -> heap
;	ES:DI -> code block
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	genWend, getNextLine
;
DEFPROC	genEvCheck
	test	ss:[bx].GEN_FLAGS,GEN_DEF; a line in a function block?
	jnz	gec9			; yes
	push	cx
	GENCALL	evCheck
	pop	cx
gec9:	ret
ENDPROC	genEvCheck

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evSet
;
; Used by "ON KEY(n) GOSUB line" and "ON TIMER(n) GOSUB line" (to set a
; handler, whose code is a call to evSet followed by a 5-byte JMP to the line,
; so we record the address of the JMP and return past it), "GOSUB 0" (to
; remove the handler), and "KEY(n) ON|OFF|STOP" and "TIMER ON|OFF|STOP".  ON
; traps the events, OFF ignores them (and forgets any that's pending), and
; STOP traps them, but runs the handler only once the trap is ON again.  The
; console traps every key that's ON or STOP (see evKeys), and TIMER's seconds
; start when it's turned ON or its handler is set.
;
; Inputs:
;	32-bit key # (1-20) or TIMER's seconds (1-86400), or 0 (popped)
;	action (popped; see EVA_*)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	evUser (via st0), genEvState, genOnEvent
;
DEFPROC	evSet,FAR
	pop	si
	pop	dx			; DX:SI = return address
	pop	cx			; CX = action
	pop	ax
	pop	bx			; BX:AX = key # or TIMER's seconds
	push	dx
	push	si
	push	ax
	call	evAlloc			; ES = the program's event block
	pop	ax
	jc	st0
	mov	di,EV_TIMER
	test	ch,ch			; TIMER?
	jnz	st1			; yes
	test	bx,bx
	jnz	st0a
	dec	ax
	cmp	ax,TRAP_MAX		; key 1-20?
	jae	st0a			; no
	xchg	di,ax			; DI = its index
	jmp	short st2
st0:	mov	al,BERR_NOMEMORY	; "Out of memory"
	jmp	rtError
st0a:	jmp	strIllegal
st1:	cmp	cl,EVA_SET		; ON TIMER(n)?
	jne	st2			; no
	sub	ax,1
	sbb	bx,0			; BX:AX = seconds - 1
	cmp	bx,1
	ja	st0a
	jb	st1a
	cmp	ax,20864		; more than 86400 (65536 + 20864)?
	jae	st0a			; yes
st1a:	add	ax,1
	adc	bx,0
	mov	es:[EVT_SECS].LW,ax
	mov	es:[EVT_SECS].HW,bx
st2:	cmp	cl,EVA_SET		; a handler?
	jae	st5			; yes
	mov	al,es:[EVT_STATE][di]
	and	al,EVS_PEND OR EVS_RUN
	cmp	cl,EVA_OFF
	jne	st3
	and	al,EVS_RUN		; (OFF forgets a pending event)
	jmp	short st4
st3:	or	al,EVS_ON
	cmp	cl,EVA_STOP
	jne	st4
	or	al,EVS_STOP
st4:	xchg	al,es:[EVT_STATE][di]	; AL = the previous state
	cmp	di,EV_TIMER		; TIMER?
	je	st4a			; yes
	call	evKeys			; no, so update the keys to trap
	ret
st4a:	test	al,EVS_ON		; was TIMER ON (or STOP) already?
	jnz	st6a			; yes
	call	evReset			; no, so its seconds start now
	ret
st5:	pop	si
	pop	dx			; DX:SI -> the JMP to the handler
	push	dx
	add	di,di
	add	di,di			; DI = index * 4
	cmp	cl,EVA_CLR		; ON ... GOSUB 0?
	jne	st6			; no
	mov	es:[EVT_ADDR][di]._SEG,0	; yes, so there's no handler
	push	si
	ret
st6:	mov	es:[EVT_ADDR][di]._OFF,si
	mov	es:[EVT_ADDR][di]._SEG,dx
	add	si,5
	push	si			; (return past the JMP)
	cmp	di,EV_TIMER * 4		; ON TIMER(n)?
	jne	st6a			; no
	call	evReset			; yes, so its seconds start again
st6a:	ret
ENDPROC	evSet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evCheck
;
; Called at the start of every line generated after the program's first ON
; KEY or ON TIMER statement, and at each WEND (see genEvCheck): every EV_POLL
; calls, it records the trapped keys that were pressed (see evSend) and
; whether TIMER's seconds have run out, and then, for the first pending event
; that's ON (and not STOP or already being handled) and has a handler, does
; a GOSUB to the handler: the GOSUB's return address is evReturn, with the
; event's index and our return address underneath, so that RETURN goes
; there, which then returns to the line (or WEND).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genEvCheck
;
DEFPROC	evCheck,FAR
	mov	bx,ss:[PSP_HEAP]
	mov	cx,ss:[bx].EVT_SEG
	jcxz	ec0			; there are no events yet (see evSet)
	mov	es,cx
	dec	es:[EVT_COUNT]		; time to poll?
	jz	ec0a			; yes
ec0:	ret
ec0a:	mov	es:[EVT_COUNT],EV_POLL
	cmp	es:[EVT_NKEYS],0	; are any keys ON?
	je	ec2			; no
ec1:	sub	cx,cx
	call	evSend			; DX = a key that was pressed, if any
	jc	ec2
	test	dx,dx
	jnz	ec1
;
; If TIMER is ON, subtract the seconds since it was last checked from its
; seconds left; when they run out, an event is pending, and they start again.
;
ec2:	test	es:[EVT_STATE][EV_TIMER],EVS_ON
	jz	ec4
	call	evNow			; DX:AX = now
	mov	cx,ax
	mov	bx,dx
	sub	ax,es:[EVT_LAST].LW
	sbb	dx,es:[EVT_LAST].HW	; DX:AX = seconds since the last check
	jns	ec2a
	add	ax,20864		; (86400 - 65536)
	adc	dx,1			; (it's after midnight)
ec2a:	mov	es:[EVT_LAST].LW,cx
	mov	es:[EVT_LAST].HW,bx
	sub	es:[EVT_LEFT].LW,ax
	sbb	es:[EVT_LEFT].HW,dx
	js	ec3			; time's up
	jnz	ec4			; (more than 64K seconds left)
	cmp	es:[EVT_LEFT].LW,0
	jne	ec4
ec3:	or	es:[EVT_STATE][EV_TIMER],EVS_PEND
	call	evLoad
;
; Look for an event to handle.
;
ec4:	sub	si,si
ec5:	mov	al,es:[EVT_STATE][si]
	and	al,EVS_ON OR EVS_STOP OR EVS_PEND OR EVS_RUN
	cmp	al,EVS_ON OR EVS_PEND	; is it an event to handle now?
	jne	ec6			; no
	mov	di,si
	add	di,di
	add	di,di			; DI = index * 4
	cmp	es:[EVT_ADDR][di]._SEG,0	; does it have a handler?
	jne	ec7			; yes
ec6:	inc	si
	cmp	si,EV_MAX
	jb	ec5
ec6a:	ret
ec7:	xor	es:[EVT_STATE][si],EVS_PEND OR EVS_RUN
	push	si			; (for evReturn)
	push	cs
	mov	ax,offset evReturn
	mov	bx,offset doGosub
	call	bx			; (a far call to doGosub)
	jmp	dword ptr es:[EVT_ADDR][di]	; jump to the handler's JMP
ENDPROC	evCheck

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; evReturn
;
; The RETURN of an event's handler comes here (see evCheck): the event can be
; handled again, and we return to the line that the event interrupted.
;
; Inputs:
;	The event's index on the stack, and the line's address under it
;
; Outputs:
;	None
;
; Modifies:
;	BX, CX, SI, ES
;
; Called by:
;	evCheck (via doReturn)
;
DEFPROC	evReturn,FAR
	pop	si			; SI = the event's index
	mov	bx,ss:[PSP_HEAP]
	mov	cx,ss:[bx].EVT_SEG
	jcxz	er9
	mov	es,cx
	and	es:[EVT_STATE][si],NOT EVS_RUN
er9:	ret
ENDPROC	evReturn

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
	jmp	st0			; (not enough memory)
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
