;
; BASIC-DOS Session Loading
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; scb_load, which loads a program into a session, and the routines that only it
; uses (see session.asm for the rest of the session services).
;
	DOSPSP equ 1
	include	macros.inc
	include	bios.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTBYTE	<scb_locked,def_drive,bpb_total,prog_user,load_user>
	EXTWORD	<scb_active,load_reserve>
	EXTNEAR	<get_scb,scb_closeh,load_command,r3_load,r3_setldt,r3_stage>
	EXTNEAR	<sfh_add_ref,sfh_context,get_cdir>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_load
;
; Load a program into an available session.
;
; Inputs:
;	REG_ES:REG_BX -> SPB (Session Parameter Block)
;	REG_CH = number of programs the caller will load next (eg, the rest
;	of a pipeline; see load_program)
;	REG_AL = 1 for a session with an LDT of its own (eg, for START),
;	instead of the caller's (otherwise 0)
;	REG_DX = environment for the program (0 for none), if SPB_ENVSEG is
;	-1 (ie, from sysinit; see shell_env)
;
; Outputs:
;	Carry clear if successful:
;		REG_CL = session (SCB) #
;		REG_AX = program size (if SPB_ENVSEG is -1)
;		REG_DI:REG_BX -> program data (if SPB_ENVSEG is -1)
;	Carry set if error, AX = error code (eg, no SCB, no program, etc),
;		and REG_CL = session (SCB) # if an SCB was available
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	r3_stage (via scb_load1), utl_load
;
DEFPROC	scb_load,DOS
	cmp	byte ptr [bp].REG_AL,1	; a session with its own LDT?
	jne	scb_load1		; no
	cmp	[prog_user],0		; ring 3 programs?
	je	scb_load1		; no, so there are no LDTs
	jmp	r3_stage		; yes, so copy the SPB first
	DEFLBL	scb_load1,near
	mov	al,[prog_user]
	or	al,1			; nonzero while loading (see mem_alloc)
	mov	[load_user],al		; and MEMF_USER for ring 3 programs
	mov	cl,[bp].REG_CH		; CL = programs the caller will load next
	mov	ch,0
	mov	[load_reserve],cx	; (see load_program)
	mov	cl,-1
	call	scb_lock		; lock a free SCB
	jnc	sl0a			; got one
	jmp	sl8			; (a near jump, since sl8 is now far)
sl0a:	push	ax			; save previous SCB
	mov	dl,[bx].SCB_NUM		; (init_scb needs AX intact)
	mov	[bp].REG_CL,dl		; REG_CL = session (SCB) #
	mov	di,[bp].REG_BX
	mov	es,[bp].REG_ES		; ES:DI -> SPB
	ASSUME	ES:NOTHING
	call	init_scb		; initialize the SCB
;
; With programs at ring 3, the loaded session's LDT becomes the active one, so
; that load_command allocates the program's memory there.  The SPB and the
; command line stay addressable, since a program's new session shares its LDT,
; and sysinit's SPBs are in kernel memory (see init_scb).
;
	cmp	[prog_user],0		; ring 3 programs?
	je	sl0b			; no
	call	r3_setldt		; make the session's LDT active
sl0b:	push	bx			; save SCB
	mov	bx,es:[di].SPB_ENVSEG
	push	bx			; BX = ENVSEG, if any
	sub	dx,dx			; DX = 0 (the caller's environment)
	inc	bx			; from sysinit (-1)?
	jnz	sl0c			; no
	mov	dx,[bp].REG_DX		; yes, DX = the SHELL's environment
sl0c:	lds	si,es:[di].SPB_CMDLINE
	ASSUME	DS:NOTHING
	call	load_command		; DS:SI -> command line
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	pop	cx			; CX = ENVSEG
	pop	bx			; BX -> current SCB again
	jc	sl6			; release session references on load error
;
; A session that sysinit loads (ENVSEG -1) starts with its SHELL, whose
; PSP_SHELL lets it know that its exit would close the session (eg, COMMAND
; ignores EXIT); load_command returns ES -> PSP.
;
	inc	cx			; from sysinit?
	jnz	sl4			; no
	inc	es:[PSP_SHELL]		; yes
sl4:	dec	cx
;
; If successful, load_command returns the initial program stack in DX:AX
; (which, for a ring 3 program, r3_load moves to the session's ring 0 stack).
;
; In addition, it records cache information in the TMP registers, which most
; most callers can/will ignore, but which sysinit uses to speed up successive
; LOAD requests.
;
	cmp	[prog_user],0		; ring 3 programs?
	je	sl5			; no
	push	cx
	call	r3_load
	pop	cx
sl5:	mov	[bx].SCB_STACK._OFF,ax	; DX:AX == initial stack
	mov	[bx].SCB_STACK._SEG,dx
	or	[bx].SCB_STATUS,SCSTAT_LOAD
	mov	[bx].SCB_ENVSEG,cx
;
; Since we start the SCB's first program by going through dos_leave, we need
; to bump SCB_INDOS (which init_scb has reset).
;
	inc	[bx].SCB_INDOS

	inc	cx			; was ENVSEG -1?
	jnz	sl7			; no, leave REG_AX, REG_ES:REG_BX alone
	mov	ax,[bp].TMP_CX
	mov	[bp].REG_AX,ax		; REG_AX = program size
	mov	ax,[bp].TMP_BX
	mov	[bp].REG_BX,ax
;
; For a ring 3 program, that's a selector in the loaded session's LDT, which
; isn't ours again by the time we return, so it can't be returned in REG_ES.
;
	mov	ax,[bp].TMP_ES
	mov	[bp].REG_DI,ax		; REG_DI:REG_BX -> program data
	jmp	short sl7
;
; Undo init_scb's handle references, preserving the original load error.
; Sysinit's handles already belonged to the session and were not incremented.
; The session's I/O isn't ended (see scb_endio), since a pipe would then tell
; its other end that we're done with it, before our caller can try the load
; again (eg, cmdFile, after freeing memory).
;
sl6:	push	ax
	push	bx
	inc	cx			; was ENVSEG -1 (from sysinit)?
	jz	sl6a			; yes, leave its handles alone
	call	scb_closeh
sl6a:	pop	bx
	pop	ax
	stc

sl7:	pop	cx			; recover previous SCB
	call	scb_unlock		; unlock (BX -> previous SCB)
;
; Preserve the load result (carry) across the LDT restore: both the prog_user
; test below and r3_setldt (via CPU_SETLDT) clobber the carry that tells our
; caller whether the load failed (eg, with a sharing violation).
;
	pushf
	cmp	[prog_user],0		; ring 3 programs?
	je	sl7a			; no
	call	r3_setldt		; restore the caller's LDT
sl7a:	popf
sl8:	jnc	sl9
	mov	[bp].REG_AX,ax		; return error code to caller
sl9:	mov	[load_user],0		; (see mem_alloc)
	ret
ENDPROC	scb_load

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_lock
;
; Activate and lock the specified SCB
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	On success, carry clear, AX -> previous SCB, BX -> current SCB
;	On failure, carry set (if SCB invalid or not initialized for use)
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	scb_load
;
DEFPROC	scb_lock,DOS
	ASSUME	ES:NOTHING
	inc	[scb_locked]
	call	get_scb
	jc	sk9
	mov	ax,bx			; AX = current SCB
	xchg	bx,[scb_active]		; BX -> previous SCB, if any
	ASSERT	STRUCT,[bx],SCB
	xchg	bx,ax			; BX -> current SCB, AX -> previous SCB
	ASSERT	STRUCT,[bx],SCB
	push	ax
	push	dx
	lea	si,[bx].SCB_EXIT	; SI -> SCB vectors
	mov	al,INT_DOSEXIT
sk1:	call	far ptr DDINT_GETVEC	; DX:CX = vector
	mov	[si]._OFF,cx
	mov	[si]._SEG,dx
	add	si,4
	inc	ax
	cmp	al,INT_DOSERROR		; copied all 3 vectors?
	jbe	sk1			; no
	pop	dx
	pop	ax
	ret
sk9:	dec	[scb_locked]
	ret
ENDPROC	scb_lock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_unlock
;
; Restore the previous SCB and lock state.
;
; Inputs:
;	BX -> current SCB
;	CX -> previous SCB
;
; Outputs:
;	None
;
; Modifies:
;	BX
;
; Preserves:
;	Flags
;
; Called by:
;	scb_load
;
DEFPROC	scb_unlock,DOS
	ASSUME	ES:NOTHING
	pushf
	ASSERT	STRUCT,[bx],SCB
	mov	[scb_active],cx
	mov	bx,cx			; BX -> previous SCB
	ASSERT	STRUCT,[bx],SCB
	dec	[scb_locked]
	popf
	ret
ENDPROC	scb_unlock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; init_scb
;
; Initialize the SCB in preparation for program loading.  Now that
; COMMAND.COM is using the LOAD interface to start background processes,
; more initialization is required (eg, copying the current SCB's settings,
; such as SCB_CURDRV).
;
; Inputs:
;	AX = previous SCB
;	DS:BX -> SCB (Session Control Block)
;	ES:DI -> SPB (Session Parameter Block)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	scb_load
;
DEFPROC	init_scb,DOS
	push	di
	ASSUME	ES:NOTHING
	ASSERT	STRUCT,[bx],SCB
;
; Before we overlay the SCB handles with those from the SPB, we start by
; copying the current SCB's handles (if any).  Ditto for the SCB's parent
; (if any), switch character, current drive, etc.
;
	mov	[bx].SCB_PARENT,ax	; (see ses_home)
;
; A session that used this SCB before may have left a count in SCB_INDOS: once
; psp_term closes a session, it spins in scb_yield, and if the yield that
; finally switches away is one that a hardware interrupt issued (see
; int_leave), that call's count is never removed.  With a stale count, the
; new session's SCB_INDOS never returned to zero, so dos_leave never acted on
; an ABORT (eg, KILL), and a program that retried its failed console read
; (eg, DEBUG) hung the system.  So reset it, unless this SCB is the caller's
; (ie, sysinit's, whose LOAD call is counted in the SCB it's loading).
;
	cmp	ax,bx			; is the caller using this SCB?
	je	si0c			; yes, so its count is valid
	mov	[bx].SCB_INDOS,0
si0c:
	xchg	si,ax			; DS:SI -> previous SCB
	mov	dx,es:[di].SPB_ENVSEG	; DX = SPB_ENVSEG (-1 if from sysinit)
;
; A session that a program loads (eg, a pipeline's next program) shares that
; program's LDT, and with programs at ring 3, each session that sysinit loads
; (or that a program loads with REG_AL = 1; eg, START) has an LDT of its own,
; whose # is the session's # (otherwise, every program uses LDT 0, since the
; active LDT never changes).
;
	mov	al,[si].SCB_LDT		; AL = the loading session's LDT #
	cmp	dx,-1			; from sysinit?
	je	si00			; yes
	cmp	byte ptr [bp].REG_AL,1	; is its own LDT requested?
	jne	si0b			; no, so the new session shares it
si00:	cmp	[prog_user],0		; ring 3 programs?
	je	si0b			; no
	mov	al,[bx].SCB_NUM		; yes, so it gets its own
si0b:	mov	[bx].SCB_LDT,al
	push	es
	push	di
	push	ds
	pop	es
	ASSUME	ES:DOS
;
; Copy the current drive, switch char, and path char, along with the current
; directory of every drive, from the previous SCB, unless SPB_ENVSEG is -1
; (ie, from sysinit), in which case we use the defaults (and every root).
;
	push	bx
	mov	al,0
	call	get_cdir
	mov	di,bx			; ES:DI -> new SCB's directories
	mov	bx,si
	mov	al,0
	call	get_cdir		; BX -> previous SCB's directories
	mov	cl,[bpb_total]
	mov	ch,0
	IFDEF	DOS32
	shl	cx,1			; (CLN_SIZE SHR 1 words per drive)
	ENDIF
	push	si
	lea	ax,[si].SCB_CURDRV	; AX -> previous SCB's settings
	mov	si,bx
	cmp	dx,-1			; from sysinit?
	jne	si0			; no
	sub	ax,ax
	rep	stosw			; every directory is the root
	mov	ax,offset def_drive	; AX -> default settings
si0:	rep	movsw			; (CX is zero if we just zeroed them)
	pop	si
	pop	bx
	xchg	si,ax
	lea	di,[bx].SCB_CURDRV
	ASSERT	<SCB_CURDRV+1>,EQ,<SCB_SWCHAR>
	ASSERT	<SCB_CURDRV+2>,EQ,<SCB_PATHCHAR>
	movsw
	movsb
	xchg	si,ax			; DS:SI -> previous SCB again
	pop	di
	pop	es
	ASSUME	ES:NOTHING
	inc	dx			; is SPB_ENVSEG -1?
	jz	si0a			; yes, don't copy handles
	ASSERT	<SCB_SFHIN>,EQ,2
	lodsw				; use LODSW as a quick SI += 2
	lodsw				; load SFHIN, SFHOUT
	mov	word ptr [bx].SCB_SFHIN,ax
	lodsw				; load SFHERR, SFHAUX
	mov	word ptr [bx].SCB_SFHERR,ax
	lodsb				; load SFHPRN
	mov	[bx].SCB_SFHPRN,al
si0a:	dec	dx
;
; Now copy any valid SFHs from the SPB into the SCB.
;
	mov	cx,5
	lea	si,[di].SPB_SFHIN	; ES:SI -> 1st SFH in the SPB
	lea	di,[bx].SCB_SFHIN	; DS:DI -> 1st SFH in the SCB
si1:	lods	byte ptr es:[si]
	cmp	al,SFH_NONE		; was an SFH supplied?
	je	si2			; no
	mov	[di],al			; update the SCB
si2:	inc	dx			; is SPB_ENVSEG -1 (from sysinit)?
	jz	si3			; yes, so leave SFH alone
	mov	al,[di]			; AL = SFH (no harm if SFH_NONE)
	mov	ah,1			; add 1 session ref
	call	sfh_add_ref		; (in addition to any program refs)
si3:	inc	di
	dec	dx
	loop	si1
;
; Now that we're done fiddling with SFHs, get the CONSOLE context from SFHOUT.
;
	mov	al,[bx].SCB_SFHOUT
	call	sfh_context
	mov	[bx].SCB_CONTEXT,ax

	mov	[bx].SCB_STATUS,SCSTAT_INIT
	pop	di
	ret
ENDPROC	init_scb

DOS	ends

	end
