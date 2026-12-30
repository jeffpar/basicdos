;
; BASIC-DOS Command Processor: Tail and Overlay Management
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The core's last modules before INIT.OBJ (from CORE_TAIL in mem.asm through
; time.asm; see CMD.LRF) are its "tail": the prompt and the DOS commands,
; which a running program can do without.  On a 64K machine, if a program
; runs out of memory, allocBlockMin discards the tail (dropTail), and it's
; reloaded from COMMAND.COM (loadTail) when the program runs one of those
; commands (see chkUpper), or before the next prompt (needTail).
;
; As with the code outside the core, nothing else in the core can call the
; tail, except through genUpper (or main, which calls needTail first).
;
; On those machines, the "overlay" can also take the tail's place (loadOvl):
; the modules from OVL_BEG (in genmisc.asm) to OVL_END (in sys.asm), which
; aren't in the core, but include the statements and functions that small
; programs are most likely to need (eg, OPEN, ON ERROR, READ, and INKEY$).
; Since they're linked elsewhere in COMMAND.COM, they come from COMMAND.OVL,
; which is linked with them in the tail's place (see OVL.LRF and mkovl.asm);
; the linker gives the rest of COMMAND the same addresses either way.
;
; The code generated from then on calls the overlay, so it must be there
; whenever that code runs.  If the program runs one of the tail's commands, or
; an external program, the overlay is reloaded when that's done (needOvl), and
; a function defined while the overlay was loaded reloads it when it's called
; (see genFuncExpr).  Until the next prompt, the tail isn't discarded.
;
; The overlay calls the core directly (and vice versa, via chkUpper), but it
; must use genUpper or callUpper, or check PSP_CODESIZE, before it calls
; anything else, and the core must not compare the address of anything in it.
;
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<resParas,toParas,resSum,resLoad,resWait,setCtrlC,rcIgnore>
	EXTNEAR	<freeCache,freeAllVars,freeAllText>
	EXTWORD	<TRANS_SUM,TAIL_SUM,TAIL_END>
	EXTBYTE	<CORE_TAIL,CORE_INIT,OVL_BEG,OVL_END>
	EXTBYTE	<OVL_IN,OVL_ON,OVL_PATH>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkUpper
;
; Checks whether an address outside the core is loaded, loading the tail or
; the overlay if that's where it is.
;
; Inputs:
;	DX = offset (as linked in COMMAND.COM)
;
; Outputs:
;	Carry clear if it's loaded, DX = offset (where it's loaded); otherwise,
;	carry set (and DX unchanged, unless there's no room for the overlay)
;
; Modifies:
;	AX, DX
;
; Called by:
;	genCommands, genFuncExpr, genUpper, rtError
;
DEFPROC	chkUpper
	cmp	dx,offset DGROUP:CORE_TAIL
	cmc
	jnc	cu9			; it's in the core
	cmp	dx,offset DGROUP:CORE_INIT
	jb	loadTail		; it's in the core's tail
	cmp	dx,ss:[PSP_CODESIZE]
	cmc
	jnc	cu9			; everything is loaded
	cmp	cs:[OVL_PATH],1		; is there an overlay?
	jb	cu9			; no
	cmp	dx,offset DGROUP:OVL_BEG
	jb	cu9			; it's not in the overlay
	cmp	dx,offset DGROUP:OVL_END
	cmc
	jc	cu9			; it's not in the overlay
	sub	dx,offset DGROUP:OVL_BEG
	add	dx,offset DGROUP:CORE_TAIL
	jmp	short loadOvl
cu9:	ret
ENDPROC	chkUpper

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; loadTail
;
; Reloads the core's tail, if it was discarded (or replaced).  loadOvl loads
; the overlay in its place, saving the checksum with the tail (the checksum
; with the overlay is always zero; see mkovl.asm).
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear if it's loaded, set if there's no room for it
;
; Modifies:
;	AX
;
; Called by:
;	chkUpper (also via loadOvl), genFuncExpr (via loadOvl), needOvl (via
;	loadOvl), needTail, parseDOS (for a pipeline)
;
DEFPROC	loadTail
	mov	al,0			; AL = 0 for the tail
	jmp	short lt1
	DEFLBL	loadOvl,near
	mov	al,1			; AL = 1 for the overlay
lt1:	cmp	word ptr ss:[PSP_CODESIZE],offset DGROUP:CORE_TAIL
	je	lt2			; neither is loaded
	cmp	al,cs:[OVL_IN]
	je	lt9			; it's loaded (and carry is clear)
lt2:	push	bx
	push	cx
	push	dx
	push	si
	push	ds
	push	es
	push	ax
	push	ss
	pop	ds
	push	ss
	pop	es
	mov	bx,offset DGROUP:CORE_INIT
	call	toParas
	mov	ah,DOS_MEM_REALLOC
	int	21h
	pop	bx			; BL = 0 or 1
	jc	lt8			; there's no room
	mov	dx,offset rcIgnore	; CTRLC must wait until it's loaded
	call	setCtrlC
	mov	si,offset DGROUP:CORE_TAIL
	ASSUME	DS:CODE			; (DS = CS, since we own the code)
	mov	ax,[TAIL_SUM]
	mov	[OVL_IN],bl
	test	bl,bl			; loading the tail?
	jz	lt4			; yes
	mov	[OVL_ON],bl
	cmp	ds:[PSP_CODESIZE],si	; is the tail loaded?
	je	lt3			; no
	mov	ax,[TRANS_SUM]
	mov	[TAIL_SUM],ax		; yes, so save the checksum with it
lt3:	sub	ax,ax
lt4:	mov	[TRANS_SUM],ax
	ASSUME	DS:DATA
	mov	word ptr ds:[PSP_CODESIZE],offset DGROUP:CORE_INIT
	call	resLoad
	clc
lt8:	pop	es
	pop	ds
	pop	si
	pop	dx
	pop	cx
	pop	bx
lt9:	ret
ENDPROC	loadTail

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dropTail
;
; Discards the core's tail, if it's loaded, TAIL_END allows it, and a BAT or
; BAS file is being loaded or run (see PSP_BASIC), so that the tail can't be
; running, too: its only functions that allocate blocks are those that enter
; lines at the prompt.  The tail must stay once the program needs the overlay,
; so that there's always room to load the overlay again.
;
; dropOvl discards the overlay, if it's loaded, for an external program.
;
; Inputs:
;	DS = SS
;
; Outputs:
;	Carry clear if the tail was discarded, set if not
;
; Modifies:
;	AX
;
; Called by:
;	allocBlockMin, cmdFile (via dropOvl)
;
DEFPROC	dropTail
	mov	ax,ds:[PSP_CODESIZE]
	cmp	ax,cs:[TAIL_END]	; is there a tail to discard?
	jne	dt8			; no
	cmp	ds:[PSP_BASIC],0	; is a program running?
	je	dt8			; no
	cmp	cs:[OVL_ON],0		; does it need the overlay?
	jne	dt8			; yes
	jmp	short dt1
	DEFLBL	dropOvl,near
	cmp	cs:[OVL_IN],0		; is the overlay loaded?
	je	dt9			; no
dt1:	push	bx
	push	cx
	push	si
	push	es
	push	ss
	pop	es
	mov	word ptr ds:[PSP_CODESIZE],offset DGROUP:CORE_TAIL
	call	resParas
	mov	ah,DOS_MEM_REALLOC
	int	21h
	call	resSum			; AX = checksum without either one
	ASSUME	DS:CODE			; (DS = CS, since we own the code)
	xchg	ax,[TRANS_SUM]
	cmp	[OVL_IN],0		; was the tail loaded?
	jne	dt2			; no
	mov	[TAIL_SUM],ax		; yes, so save the checksum with it
dt2:	mov	[OVL_IN],0
	ASSUME	DS:DATA
	pop	es
	pop	si
	pop	cx
	pop	bx
	clc
	ret
dt8:	stc
dt9:	ret
ENDPROC	dropTail

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; needOvl
;
; Reloads the overlay, if the running code needs it, before returning to that
; code from a DOS command (or another program), which may have replaced it.
;
; Inputs:
;	None
;
; Outputs:
;	None (if there's no room, we wait for it, as runTransient does)
;
; Modifies:
;	AX
;
; Called by:
;	callDOS
;
DEFPROC	needOvl
	cmp	cs:[OVL_ON],0
	je	dt9
	call	loadOvl
	jnc	dt9
	push	dx
	push	ds
	push	ss
	pop	ds
	call	resWait
	pop	ds
	pop	dx
	jmp	needOvl
ENDPROC	needOvl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; needTail
;
; Reloads the core's tail for the prompt.  If what the last program left in
; memory is in the way, we free its code, then all variables, and then its
; text, until there's room.  Its code isn't kept if it needed the overlay.
;
; Inputs:
;	DS = ES = SS
;
; Outputs:
;	None (if there's still no room, we wait for it, as runTransient does)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	main
;
DEFPROC	needTail
	cmp	cs:[OVL_ON],0
	je	nt1
	ASSUME	DS:CODE			; (DS = CS, since we own the code)
	mov	[OVL_ON],0
	ASSUME	DS:DATA
	call	freeCache
nt1:	call	loadTail
	jnc	nt9
	call	freeCache
	call	loadTail
	jnc	nt9
	call	freeAllVars
	call	loadTail
	jnc	nt9
	call	freeAllText
	call	loadTail
	jnc	nt9
	call	resWait
	jmp	nt1
nt9:	ret
ENDPROC	needTail

CODE	ENDS

	end
