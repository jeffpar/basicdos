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
; This module and evhelp.asm (genOnEvent and the event block's helpers,
; which call DOS, separate only because this module has no symbol space for
; both DOS's definitions and the BIOS's) are linked after INIT.OBJ, so
; they're outside COMMAND's core (see CMD.LRF): genCommands reports "Not
; enough memory" for TIMER if only the core was loaded, ON and KEY reach it
; through upper code, and the core calls it only when EVT_SEG is set, which
; nothing else does.
;
	BIOSKEY equ 1
	include	cmd.inc
	include	gen.inc
	include	event.inc
	include	bios.inc

CODE	SEGMENT

	EXTNEAR	<genCallCS,genPushImm,genPushImmLong>
	EXTNEAR	<getNextToken,doGosub,rtError,strIllegal>
	EXTNEAR	<evAlloc,evKeys,evSend,evReset,evLoad,evNow>
	EXTABS	<TOK_ON,TOK_OFF,TOK_STOP>

	ASSUME	CS:CODE, DS:DATA, ES:DATA, SS:DATA

;
; The scan codes of KEY(1) through KEY(14): F1-F10 and the cursor keys.
;
	DEFLBL	KEY_SCANS,byte
		db	SCAN_F1,SCAN_F2,SCAN_F3,SCAN_F4,SCAN_F5
		db	SCAN_F6,SCAN_F7,SCAN_F8,SCAN_F9,SCAN_F10
		db	SCAN_UP,SCAN_LEFT,SCAN_RIGHT,SCAN_DOWN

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
;	evUser (via evNoMem), genEvState, genOnEvent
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
	jc	evNoMem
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
	DEFLBL	evNoMem,near
	mov	al,BERR_NOMEMORY	; "Out of memory"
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

CODE	ENDS

	end
