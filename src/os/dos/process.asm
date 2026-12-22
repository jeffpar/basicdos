;
; BASIC-DOS Process Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc

	.8087

DOS	segment word public 'CODE'

	EXTWORD	<dos_data,call5_gate>
	EXTBYTE	<scb_locked,prog_user,load_user>
	EXTWORD	<mcb_limit,scb_active,load_reserve,end_hook>
	EXTLONG	<scb_table,sfb_table>
	EXTNEAR	<sfh_add_ref,pfh_close,sfh_close,sfb_close,reset_keys>
	EXTNEAR	<mcb_getsize,mcb_free_all,mcb_findpsp,scb_endio>
	EXTNEAR	<mem_alias,mem_pmode,load_ne,r3_start,r3_resume,seg_addr>
	EXTNEAR	<r3_setldt,r3_share,get_scb,mcb_findsize>
	EXTNEAR	<dos_check,dos_leave,dos_leave2,dos_ctrlc,dos_error>
	EXTNEAR	<mcb_setname,mcb_setenv,scb_getnum,scb_release,scb_close>
	EXTNEAR	<msc_sigctrlc,msc_retctrlc,scb_abort,scb_yield>
	EXTWORD	<ivt_save>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_term (REG_AH = 00h)
;
; Terminates the current program, with exit code 0.  Its psp_termcode entry
; takes the exit code in AL and the exit type (EXTYPE_*) in AH.
;
; Inputs:
;	None (AX = exit code and type at psp_termcode)
;
; Outputs:
;	None (it returns to the parent through PSP_EXIT)
;
; Modifies:
;	Any
;
; Called by:
;	FUNCTBL, psp_return (via psp_termcode), r3_term (via psp_termcode),
;	utl_term (via psp_termcode)
;
DEFPROC	psp_term,DOS
	sub	ax,ax			; default exit code/type

	DEFLBL	psp_termcode,near
	ASSERT	Z,<cmp [scb_locked],-1>	; SCBs should never be locked now

	push	ax
	call	get_psp
	mov	es,ax
	pop	ax
	ASSUME	ES:NOTHING
	mov	bx,[scb_active]		; BX -> SCB
;
; FPU's functions don't disable interrupts, so an ABORT could have ended the
; program in the middle of one, leaving values on the FPU stack; reset it
; (which is harmless without an FPU).
;
	fninit
	mov	si,es:[PSP_PARENT]
	test	si,si			; if program has a parent
	jnz	pt1			; then the SCB is still healthy
;
; A session's last program (eg, its shell) isn't ended by an ABORT
; (CTRL-ALT-DEL), a critical error ABORT (see dev_error), or a divide,
; overflow, or CPU fault (see dos_dverr and dos_fault): each becomes a CTRLC
; signal instead (minus the echo for the errors, since each was reported),
; which a shell's CTRLC handler answers by returning to its prompt.  Any other
; exit (eg, EXIT, or a CTRLC its handler doesn't catch) ends the program, and
; its session closes (see pt1b); when no session is left, the system halts.
; A KILL (see scb_end) ends the last program too, unless it's the SHELL of a
; session that sysinit loaded (see PSP_SHELL), which KILL only interrupts.
;
	cmp	ah,EXTYPE_ABORT		; ABORT request?
	jne	pt0			; no
	test	[bx].SCB_STATUS,SCSTAT_KILL
	jz	pt0a			; the session isn't ending
	cmp	es:[PSP_SHELL],0	; is it a SHELL? (see scb_load)
	je	pt1			; no, so it ends (see scb_end)
	and	[bx].SCB_STATUS,NOT SCSTAT_KILL
pt0a:	sti
	jmp	msc_sigctrlc		; signal CTRLC (does not return)
;
; EXTYPE_ERROR and up (nothing uses EXTYPE_KEEP yet, and EXTYPE_ABORT was
; handled above) are the errors that abort.
;
pt0:	cmp	ah,EXTYPE_ERROR		; an error ABORT?
	jb	pt1			; no
	sti
	jmp	msc_retctrlc		; signal CTRLC quietly (never returns)
;
; Close process file handles.
;
pt1:	push	ax			; save exit code/type on stack
	call	[end_hook]		; (in protected mode, ne_end)
	cmp	es:[PSP_RAWKEYS],0	; did the program leave raw keys on?
	je	pt1a			; no
	call	reset_keys		; yes, so turn them off
pt1a:	call	psp_close		; close all the process file handles
	call	psp_restvec		; restore any vectors left hooked
;
; Restore the SCB's CTRLC and ERROR handlers from the values in the PSP.
;
	push	es:[PSP_EXIT]._SEG	; push PSP_EXIT (exit return address)
	push	es:[PSP_EXIT]._OFF

	mov	ax,es:[PSP_CTRLC]._OFF	; brute-force restoration
	mov	[bx].SCB_CTRLC._OFF,ax	; of CTRLC and ERROR handlers
	mov	ax,es:[PSP_CTRLC]._SEG
	mov	[bx].SCB_CTRLC._SEG,ax

	mov	ax,es:[PSP_ERROR]._OFF
	mov	[bx].SCB_ERROR._OFF,ax
	mov	ax,es:[PSP_ERROR]._SEG
	mov	[bx].SCB_ERROR._SEG,ax

	mov	ax,es:[PSP_DTAPREV]._OFF; restore the previous DTA
	mov	[bx].SCB_DTA._OFF,ax	; (PC DOS may require every process
	mov	ax,es:[PSP_DTAPREV]._SEG; to restore this itself after an exec)
	mov	[bx].SCB_DTA._SEG,ax
;
; Just as scb_load had to bump SCB_INDOS, we must now reduce it, because
; this call isn't returning anywhere.
;
	dec	[bx].SCB_INDOS

	mov	al,es:[PSP_SCB]		; save SCB #
	push	ax
	push	si			; save PSP of parent
;
; We're still using the program's stack, so once its memory is freed, we
; must not switch sessions (another session could reuse that memory) until
; we're done with it; and since ending a session's I/O can switch sessions,
; a parent-less program's session I/O must be ended first (see scb_endio).
;
	test	si,si			; parent-less program?
	jnz	pt1b			; no
;
; If no other session has started, this one's exit ends the system, so say so
; on its console (while its handles are still open) and stop.
;
	mov	di,[scb_table]._OFF	; DI -> the first SCB
pt1c:	cmp	di,bx			; this session?
	je	pt1d			; yes, skip it
	test	[di].SCB_STATUS,SCSTAT_START
	jnz	pt1e			; another session is running
pt1d:	add	di,size SCB
	cmp	di,[scb_table]._SEG
	jb	pt1c
	mov	bl,[bx].SCB_SFHOUT	; BL = the session's console SFH
	CCALL	DOS_UTL_HPRINTF,<13,10,"System halted",13,10>
	sti
	jmp	$			; "halt"
pt1e:	push	es
	call	scb_endio		; BX -> SCB
	pop	es
pt1b:	LOCK_SCB
	mov	ax,es
	push	ds
	pop	es			; (ES can't hold a selector we free)
	call	mcb_free_all		; free all blocks owned by PSP in AX
	pop	ax			; restore PSP of parent
	pop	cx			; CL = SCB #
;
; If this is a parent-less program, close the SCB and yield.
;
	call	set_psp			; update SCB_PSP (even if zero)
	test	ax,ax
	jnz	pt8
	call	scb_close		; close SCB # CL
	dec	[scb_locked]		; (carry unchanged)
	jc	pt7
	jmp	scb_yield		; and call scb_yield with AX = zero
	ASSERT	NEVER
pt7:	ret

pt8:	mov	es,ax			; ES = PSP of parent
	mov	bx,[scb_active]
	test	[bx].SCB_STATUS,SCSTAT_KILL
	jz	pt8k			; the session isn't ending
	cmp	es:[PSP_SHELL],0	; is the parent a SHELL?
	je	pt8j			; no
	and	[bx].SCB_STATUS,NOT SCSTAT_KILL
	jmp	short pt8k		; yes, so it keeps running
pt8j:	call	scb_abort		; the parent must end, too
pt8k:	cmp	[prog_user],0		; ring 3 programs?
	je	pt8a			; no
	call	r3_resume		; the parent's ring 0 stack
	mov	cl,es:[PSP_SCB]		; and its LDT (the parent may be in a
	call	get_scb			; different session; see dos_leave2)
	call	r3_setldt
pt8a:
	pop	dx
	pop	cx			; we now have PSP_EXIT in CX:DX
	pop	ax			; AX = exit code (saved on entry above)
	mov	word ptr es:[PSP_EXCODE],ax

	cli
	mov	ss,es:[PSP_STACK]._SEG
	mov	sp,es:[PSP_STACK]._OFF
	dec	[scb_locked]		; (interrupts are off until dos_leave2)
;
; When a program (eg, SYMDEB.EXE) loads another program using DOS_PSP_EXEC1,
; it will necessarily be exec'ing the program itself, which means we can't be
; sure the stack used at the time of loading will be identical to the stack
; used at time of exec'ing.  So we will use dos_leave2 to bypass the REG_CHECK
; *and* we will create a fresh IRET frame at the top of REG_FRAME.
;
	IF REG_CHECK
	add	sp,2
	ENDIF
	mov	bp,sp
	mov	[bp].REG_IP,dx		; copy PSP_EXIT to caller's CS:IP
	mov	[bp].REG_CS,cx		; (normally they will be identical)
	mov	word ptr [bp].REG_FL,FL_DEFAULT
	jmp	dos_leave2		; let dos_leave turn interrupts back on
ENDPROC	psp_term

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_copy (REG_AH = 26h)
;
; Initializes the PSP with current memory values and vectors and then copies
; rest of the PSP from the current PSP.
;
; Inputs:
;	REG_DX = segment of new PSP
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	FUNCTBL, r3_pspcopy
;
DEFPROC	psp_copy,DOS
	mov	bx,[mcb_limit]		; BX = PSP paras (default)
	call	get_psp
	jz	pcp1
	mov	es,ax
	ASSUME	ES:NOTHING
	mov	bx,es:[PSP_PARAS]	; BX = PSP_PARAS from current PSP
pcp1:	call	psp_init		; returns ES:DI -> PSP_PARENT
	ASSERT	NZ,<test ax,ax>
	mov	ds,ax
	ASSUME	DS:NOTHING
	mov	si,PSP_PARENT
	mov	cx,(size PSP - PSP_PARENT) SHR 1
	rep	movsw
;
; The copy hasn't enabled raw keys or exception signals, it isn't a SHELL
; (see scb_load), and it isn't running a BASIC program (see PSP_BASIC).
;
	ASSERT	<PSP_RAWKEYS + 1>,EQ,<PSP_SHELL>
	mov	word ptr es:[PSP_RAWKEYS],0
	ASSERT	<PSP_SIGNALS + 1>,EQ,<PSP_BASIC>
	mov	word ptr es:[PSP_SIGNALS],0
	ret
ENDPROC	psp_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_exec (REG_AH = 4Bh)
;
; As in PC DOS, the new program gets a copy of the caller's environment
; (EPB_ENVSEG), or if that's zero, of the parent's (see load_program).
;
; Inputs:
;	REG_AL = subfunction
;		0: load program
;		1: load program w/o starting
;		2: start program
;		6: load program w/o starting (BASIC-DOS only; see REG_CH)
;	REG_ES:REG_BX -> Exec Parameter Block (EPB)
;	REG_DS:REG_DX -> program name
;	REG_CH = number of programs the caller will load next (eg, the rest
;	of a pipeline), for subfunction 6 only (see load_program)
;
; Outputs:
;	If successful, carry clear
;	If error, carry set, AX = error code
;
; Modifies:
;	Any
;
; Called by:
;	FUNCTBL, r3_exec
;
DEFPROC	psp_exec,DOS
	sub	cx,cx
	cmp	al,6			; will CH programs follow?
	jne	px0			; no
	mov	cl,[bp].REG_CH		; yes, CL = programs that will follow
	mov	al,ch			; and AL = 0 (a valid subfunction)
px0:	mov	[load_reserve],cx
;
; A program that we load (subfunction 0 or 1) runs at ring 3 if programs do
; (see prog_user), so its memory gets DPL 3 selectors while we load it (see
; mem_alloc and mem_alias).
;
	mov	ah,[prog_user]
	cmp	al,2			; valid subfunction?
	je	px5
	mov	[load_user],ah		; MEMF_USER (or zero)
	cmc
	mov	ax,ERR_INVALID
	jc	pxx			; AX = error code if not

	mov	ds,[bp].REG_DS
	ASSUME	DS:NOTHING
	mov	si,dx			; DS:SI -> program (from DS:DX)
	mov	es,[bp].REG_ES
	mov	bx,[bp].REG_BX		; ES:BX -> EPB
	mov	ax,es:[bx].EPB_ENVSEG	; AX = environment to copy
	call	load_program		; load the program
	ASSUME	ES:NOTHING
	jc	pxx			; AX should contain an error code
;
; Use load_args to build the FCBs and CMDTAIL in the PSP from the EBP.
;
	mov	ds,[bp].REG_ES
	mov	bx,[bp].REG_BX		; DS:BX -> EPB (from ES:BX)
	call	load_args		; DX:AX -> new stack
	cmp	byte ptr [bp].REG_AL,0	; was AL zero?
	je	px3			; yes, so start the program
;
; This is a DOS_PSP_EXEC1 call: an undocumented call that only loads the
; program, fills in the undocumented EPB_INIT_SP and EPB_INIT_IP fields,
; and then returns to the caller.
;
; Note that EPB_INIT_SP will normally be PSP_STACK (PSP:2Eh) - 2, since we
; push a zero on the stack, and EPB_INIT_IP should match PSP_START (PSP:40h).
;
; The current PSP is the new PSP (which is still in ES) and DX:AX now points
; to the program's stack.  However, the stack we created contains our usual
; REG_FRAME, which the caller has no use for, so we remove it.  In fact, the
; new stack is supposed to contain only the initial value for REG_AX, which
; we take care of below.
;
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	[load_user],0		; (see mem_alias)
	pop	ds
	ASSUME	DS:NOTHING
	IF REG_CHECK
	add	ax,REG_CHECK
	ENDIF
	mov	di,ax
	add	ax,size REG_FRAME-2	; leave just REG_FL on the stack
	mov	[bx].EPB_INIT_SP._OFF,ax
	mov	[bx].EPB_INIT_SP._SEG,dx; return the program's SS:SP
	mov	es,dx			; ES:DI -> REG_FRAME
	mov	ax,es:[di].REG_AX
	mov	es:[di].REG_FL,ax	; store REG_AX in place of REG_FL
	les	di,dword ptr es:[di].REG_IP
	mov	[bx].EPB_INIT_IP._OFF,di
	mov	[bx].EPB_INIT_IP._SEG,es; return the program's CS:IP
	clc
	ret
;
; This was a DOS_PSP_EXEC call, and unlike scb_load, it's a synchronous
; operation, meaning we launch the program directly from this call.
;
px3:	cmp	cs:[prog_user],0	; ring 3 programs?
	je	px3a			; no
	jmp	r3_start		; (which may start it at ring 3)
px3a:	cli
	mov	ss,dx			; switch to the new program's stack
	mov	sp,ax
	jmp	dos_leave		; and let dos_leave turn interrupts on
pxx:	jmp	short px9
;
; This is a DOS_PSP_EXEC2 "start" request.  ES:BX must point to a previously
; initialized EPB with EPB_INIT_SP pointing to REG_FL in a REG_FRAME, and the
; current PSP must be the new PSP (ie, exactly as DOS_PSP_EXEC1 left it).
;
; In addition, we copy the caller's REG_CS:REG_IP into PSP_EXIT, because we
; don't want the program returning to the original EXEC call on termination.
;
px5:	mov	ds,[bp].REG_ES
	mov	bx,[bp].REG_BX		; DS:BX -> EPB (from REG_ES:REG_BX)
	les	di,[bx].EPB_INIT_IP	; ES:DI = REG_CS:REG_IP for program
	lds	si,[bx].EPB_INIT_SP	; DS:SI -> stack (@REG_FL)
	sub	si,size REG_FRAME-2	; DS:SI -> REG_FRAME
;
; Set the trap flag in REG_FL if the caller asked for it in DX, so that a
; debugger (eg, DEBUG) can start the program single-stepping; other callers
; (eg, COMMAND) clear DX, so they leave it off.
;
	mov	ax,[bp].REG_DX
	and	ax,FL_TRAP
	or	ax,FL_DEFAULT
	mov	[si].REG_FL,ax		; fix REG_FL
	mov	[si].REG_CS,es
	mov	[si].REG_IP,di		; update REG_CS:REG_IP on frame
	mov	dx,ds
	call	get_psp
	jz	px7
	mov	ds,ax			; DS -> new PSP

	push	ds
	mov	ds,ds:[PSP_PARENT]	; in addition, the stack ptr
	mov	ax,bp			; that load_program normally saves
	IF REG_CHECK			; in the previous PSP is based on the
	sub	ax,2			; assumption that the same INT 21h
	ENDIF				; both loaded and exec'ed us
	mov	ds:[PSP_STACK]._OFF,ax	;
	mov	ds:[PSP_STACK]._SEG,ss	; so, re-save the current stack ptr
	pop	ds

	mov	ax,[bp].REG_IP
	mov	ds:[PSP_EXIT]._OFF,ax
	mov	ax,[bp].REG_CS
	mov	ds:[PSP_EXIT]._SEG,ax
px7:	xchg	ax,si			; DX:AX -> REG_FRAME
	IF REG_CHECK
	sub	ax,REG_CHECK
	ENDIF
	jmp	px3

px9:	mov	[bp].REG_AX,ax		; return any error code in REG_AX
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	[load_user],0
	stc
	ret
ENDPROC	psp_exec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_return (REG_AH = 4Ch)
;
; Terminates the current program with a return code.
;
; Inputs:
;	REG_AL = return code
;
; Outputs:
;	None (see psp_term)
;
; Modifies:
;	Any
;
; Called by:
;	FUNCTBL
;
DEFPROC	psp_return,DOS
	mov	ah,EXTYPE_NORMAL
	jmp	psp_termcode
ENDPROC	psp_return

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_retcode (REG_AH = 4Dh)
;
; Returns the exit code (AL) and exit type (AH) from the child process.
;
; Inputs:
;	None
;
; Outputs:
;	REG_AL = exit code
;	REG_AH = exit type (see EXTYPE_*)
;
; Modifies:
;	AX
;
; Called by:
;	FUNCTBL
;
DEFPROC	psp_retcode,DOS
	call	get_psp
	mov	ds,ax
	mov	ax,word ptr ds:[PSP_EXCODE]
	mov	[bp].REG_AX,ax
;
; If the child was terminated by CTRLC, signal CTRLC to the caller, too, so
; that it ripples up through every parent (eg, MAKE) until one (eg, COMMAND)
; handles it.  Reset the exit type first, so that if the caller's handler
; restarts this call, the call simply returns.
;
	xor	ah,EXTYPE_CTRLC		; terminated by CTRLC (XOR clears carry)?
	jnz	pr9			; no
	mov	ds:[PSP_EXTYPE],EXTYPE_NORMAL
	jmp	msc_retctrlc		; signal CTRLC (does not return)
pr9:	ret
ENDPROC	psp_retcode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_set (REG_AH = 50h)
;
; Sets the current PSP.
;
; Inputs:
;	REG_BX = segment of new PSP
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	FUNCTBL, r3_pspset
;
DEFPROC	psp_set,DOS
	mov	ax,[bp].REG_BX
	jmp	set_psp
ENDPROC	psp_set

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_get (REG_AH = 51h)
;
; Returns the current PSP.
;
; Inputs:
;	None
;
; Outputs:
;	REG_BX = segment of current PSP
;
; Modifies:
;	AX
;
; Called by:
;	FUNCTBL
;
DEFPROC	psp_get,DOS
	call	get_psp
	mov	[bp].REG_BX,ax
	ret
ENDPROC	psp_get

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_create (REG_AH = 55h)
;
; Creates a new PSP with a process file table filled with file handles
; from the parent PSP, or failing that, file handles from the active SCB.
;
; Inputs:
;	REG_DX = segment of new PSP
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	FUNCTBL, r3_pspcopy
;
DEFPROC	psp_create,DOS
	mov	bx,[mcb_limit]		; BX = PSP paras (default)
	call	psp_init		; returns ES:DI -> PSP_PARENT
	stosw				; update PSP_PARENT
;
; If there's a parent PSP, we copy all the handles from it; otherwise,
; we copy the first 5 handles from the SCB and fill the rest with SFH_NONE.
;
	test	ax,ax
	jz	pc0
	mov	ds,ax
	ASSUME	DS:NOTHING
	mov	si,PSP_PFT
	mov	cx,size PSP_PFT
	jmp	short pc1

pc0:	mov	cx,5
	lea	si,[bx].SCB_SFHIN
pc1:	lodsb
	stosb
	mov	ah,1
	call	sfh_add_ref
	loop	pc1

	mov	cx,PSP_PFT + size PSP_PFT
	sub	cx,di			; CX = # handles left
	mov	al,SFH_NONE		; AL = 0FFh (indicates unused entry)
	rep	stosb			; finish up PSP_PFT (20 bytes total)

	mov	cl,(size PSP - PSP_ENVSEG) SHR 1
	sub	ax,ax
	rep	stosw			; zero the rest of the PSP
	mov	di,PSP_DOSCALL
	mov	ax,OP_INT21
	stosw
	mov	al,OP_RETF
	stosb
	call	mem_pmode		; carry set in protected mode
	ASSERT	<PSPMODE_REAL + 1>,EQ,<PSPMODE_PROT>
	adc	es:[PSP_MODE],PSPMODE_REAL
	mov	di,PSP_FCB1
	mov	al,' '
	mov	cl,size FCB_NAME
	rep	stosb
	mov	cl,size FCB_NAME
	mov	di,PSP_FCB2
	rep	stosb
	mov	di,PSP_CMDTAIL
	mov	ax,0D00h
	stosw
	ret
ENDPROC	psp_create

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_command
;
; This is a wrapper around load_program, which takes care of splitting a
; command line into a program name and a command tail, as well as creating
; the (up to) two initial FCBs.
;
; Inputs:
;	DS:SI -> command line
;	DX = environment to copy (0 for the caller's; see load_program)
;
; Outputs:
;	If successful, carry clear, DX:AX -> new stack (from load_args)
;	If error, carry set, AX = error code (ERR_BADFORMAT if the tail is
;	longer than the 126 characters that PSP_CMDTAIL can hold)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	scb_load
;
DEFPROC	load_command,DOS
	ASSUME	DS:NOTHING,ES:NOTHING

	push	si			; save starting point
lc1:	lodsb
	cmp	al,CHR_SPACE
	ja	lc1
	dec	si
	mov	bx,si			; BX -> separator
	DOSUTIL	STRLEN			; AX = length of the tail at DS:SI
	pop	si
	cmp	ax,127			; does the tail fit in PSP_CMDTAIL?
	jae	lc8			; no
	mov	ah,[bx]			; AL = length, AH = separator
	mov	byte ptr [bx],0

	push	ax
	push	bx
	push	ds
	push	si
	xchg	ax,dx			; AX = environment to copy
	call	load_program		; DS:SI -> program name
	pop	si
	pop	ds
	pop	bx
	pop	cx
	jc	lc9			; if carry set, AX is error code
;
; DS:SI -> command line, CL = tail length, CH = separator, BX = separator
; address, and ES:DI -> new program's stack.
;
	push	ds
	push	bp
	sub	sp,size EPB
	mov	bp,sp			; BP -> EPB followed by two FCBs
	mov	[bp].EPB_ENVSEG,0
	mov	[bx],ch			; restore separator
	dec	bx
	xchg	[bx],cl			; set length
	mov	[bp].EPB_CMDTAIL._OFF,bx
	mov	[bp].EPB_CMDTAIL._SEG,ds
	mov	[bp].EPB_FCB1._OFF,-1	; tell load_args to build the FCBs
	push	bx
	mov	bx,bp
	push	ss
	pop	ds			; DS:BX -> EBP
	call	load_args
	pop	bx
	add	sp,size EPB
	pop	bp
	pop	ds
	mov	[bx],cl			; restore byte overwritten by length
	ASSERT	NC
	ret

lc8:	mov	ax,ERR_BADFORMAT
	stc
lc9:	ret
ENDPROC	load_command

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_args
;
; NOTE: If EPB_FCB1._OFF is -1, then this function will build both FCBs
; from the command tail at EPB_CMDTAIL (and EPB_FCB1._SEG is ignored).
;
; NOTE: While EPB_CMDTAIL normally ends with a CHR_RETURN, load_command
; doesn't bother, because it knows load_args will copy only the specified
; number of tail characters and then output CHR_RETURN.
;
; load_program has already given the new PSP its environment (a copy of
; EPB_ENVSEG's), so EPB_ENVSEG is ignored here.
;
; Inputs:
;	DS:BX -> EPB
;	ES:DI -> new stack
;
; Outputs:
;	ES -> PSP
;	DX:AX -> new stack
;
; Modifies:
;	AX, DX, DI, ES
;
; Called by:
;	load_command, psp_exec
;
DEFPROC	load_args,DOS
	ASSUME	DS:NOTHING,ES:NOTHING

	push	es			; save ES:DI (new program's stack)
	push	di
	push	cx
	push	si
	call	get_psp
	mov	es,ax			; ES -> PSP
	push	ds			; DS:BX -> EPB again
	mov	di,PSP_FCB1		; ES:DI -> PSP_FCB1
;
; Check EPB_FCB1's offset before loading the pointer, since with -1 there,
; its segment can be anything (eg, an invalid selector in protected mode).
;
	cmp	[bx].EPB_FCB1._OFF,-1	; build the FCBs?
	jne	la1			; no
	lds	si,[bx].EPB_CMDTAIL
	inc	si
	mov	ax,(DOS_FCB_PARSE SHL 8) or 01h
	int	21h
	mov	ax,(DOS_FCB_PARSE SHL 8) or 01h
	mov	di,PSP_FCB2
	int	21h
	jmp	short la2

la1:	lds	si,[bx].EPB_FCB1
	mov	cx,size FCB
	rep	movsb			; fill in PSP_FCB1
	pop	ds
	push	ds			; DS:BX -> EPB again
	lds	si,[bx].EPB_FCB2
	mov	di,PSP_FCB2
	mov	cx,size FCB
	rep	movsb			; fill in PSP_FCB2

la2:	pop	ds
	push	ds			; DS:BX -> EPB again
	lds	si,[bx].EPB_CMDTAIL
	mov	di,PSP_CMDTAIL
	mov	cl,[si]
	mov	ch,0
	inc	cx
	rep	movsb			; fill in PSP_CMDTAIL
	mov	al,CHR_RETURN
	stosb
	pop	ds			; DS:BX -> EPB again

	pop	si
	pop	cx
	pop	ax
	pop	dx			; recover new program's stack in DX:AX
	ret
ENDPROC	load_args

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_program
;
; Loads a program into a new PSP block (see load_args for its command tail and
; FCBs).
;
; Inputs:
;	AX = environment to copy (zero for the caller's, if any)
;	DS:SI -> name of program
;
; Outputs:
;	If successful, carry clear, ES:DI -> new stack
;	If error, carry set, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	load_command, load_le (via load_done, via load_fail),
;	load_ne (via load_done, via load_fail), psp_exec
;
DEFPROC	load_program,DOS
	ASSUME	DS:NOTHING,ES:NOTHING
;
; We used to start off with a small allocation (10h paras), since that's
; all we initially need for the PSP, but that can get us into trouble later
; if there isn't enough free space after the block.  So it's actually best
; to allocate the largest possible block now.  We'll shrink it down once
; we know how large the program is.
;
; TODO: Allocating all memory can get us into trouble with other sessions,
; if they need any memory while this function is running.  So, while we
; originally didn't want to wrap this entire operation with LOCK_SCB, because
; 1) it's lengthy and 2) everything it does other than the memory allocations
; is session-local, that's the only solution we have available at the moment.
;
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	LOCK_SCB
	ASSUME	ES:NOTHING
;
; As PC DOS does, give the program a copy of its environment (AX, or if that's
; zero, the caller's), since a program may resize or free its environment (eg,
; a bound OS/2 program's DOS stub does), and the caller's may not even be a
; block of its own (eg, CL386 builds one in its data segment).  The copy goes
; at the top of memory, out of the program's way, and the new PSP owns it (see
; lp1); DI = its segment, or zero if there's no environment.
;
	sub	di,di			; DI = 0 (no environment)
	test	ax,ax			; environment specified?
	jnz	lpe1			; yes
	call	get_psp			; no, so the caller's
	jz	lpe9			; there's no caller
	mov	es,ax
	mov	ax,es:[PSP_ENVSEG]
	test	ax,ax			; does the caller have one?
	jz	lpe9			; no
lpe1:	mov	es,ax			; ES:DI -> environment
	mov	cx,8000h		; (an environment can be up to 32K)
	mov	al,0
lpe2:	scasb				; the empty string (its end)?
	je	lpe4			; yes, so DI = its length
	repne	scasb			; no, so skip the rest of the string
	je	lpe2
	mov	ax,ERR_BADFORMAT	; there's no end within 32K
	stc
lpe3:	jmp	lp9
lpe4:	mov	bx,di
	add	bx,15
	mov	cl,4
	shr	bx,cl			; BX = paras
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_EBLK OR MCBTYPE_HIGH
	int	21h			; AX = segment for the copy
	jc	lpe3
	mov	cx,di			; CX = length
	push	ds
	push	si
	push	es
	pop	ds
	sub	si,si			; DS:SI -> environment
	mov	es,ax
	sub	di,di			; ES:DI -> copy
	rep	movsb
	xchg	di,ax			; DI = the copy's segment
	pop	si
	pop	ds			; DS:SI -> name of program again
lpe9:	mov	bx,0FFFFh		; alloc a PSP segment
	mov	ax,DOS_MEM_ALLOC SHL 8	; with the largest size possible,
	int	21h			; or failing that, get max paras avail
	jnc	lp1			; (a block that big may be free)
	cmp	bx,11h			; enough memory to do anything useful?
	jb	lp0			; no
	mov	ax,DOS_MEM_ALLOC SHL 8	; BX = max paras avail
	int	21h			; returns a new segment in AX
	jnc	lp1
lp0:	push	ax			; abort
	mov	es,di
	mov	ah,DOS_MEM_FREE		; free the environment's copy, if any
	test	di,di
	jz	lp0a
	int	21h
lp0a:	pop	ax			; AX = error code
	stc
	jmp	lp9

lp1:	mov	[bp].TMP_DX,bx		; TMP_DX = size of segment (in paras)
	xchg	dx,ax			; DX = segment for new PSP
	mov	ah,DOS_PSP_CREATE
	int	21h			; create new PSP at DX
	mov	es,dx
	mov	es:[PSP_ENVSEG],di	; its environment (or zero)
	mov	cx,di
	jcxz	lp1a
	call	mcb_setenv		; which the new PSP owns
lp1a:
;
; Let's update the PSP_STACK field in the current PSP before we switch to
; the new PSP, since we rely on it to gracefully return to the caller when
; this new program terminates.  PC DOS updates PSP_STACK on every DOS call,
; because it loves switching stacks; we do not.
;
	call	get_psp
	jz	lp2			; jump if no PSP exists yet
	mov	es,ax
	ASSUME	ES:NOTHING
	mov	bx,bp
	IF REG_CHECK
	sub	bx,2
	ENDIF
	mov	es:[PSP_STACK]._OFF,bx
	mov	es:[PSP_STACK]._SEG,ss

lp2:	push	ax			; save original PSP
	xchg	ax,dx			; AX = new PSP
	call	set_psp

	mov	dx,si			; DS:DX -> name of program
	mov	ax,DOS_HDL_OPENRO
	int	21h			; open the file
	jc	lpf1
	xchg	bx,ax			; BX = file handle

	call	get_psp
	mov	ds,ax			; DS = segment of new PSP
	mov	ax,[bp].REG_IP
	mov	ds:[PSP_EXIT]._OFF,ax	; update the PSP's exit address
	mov	ax,[bp].REG_CS
	mov	ds:[PSP_EXIT]._SEG,ax

	sub	cx,cx
	sub	dx,dx
	mov	[bp].TMP_CX,cx
	mov	[bp].TMP_AX,cx		; end of a core, if any (see lpm)
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_END
	int	21h			; returns new file position in DX:AX
	jc	lpc1
	test	dx,dx
	jnz	lp3
	mov	[bp].TMP_CX,ax		; record size ONLY if < 64K
;
; Now that we have a file size, verify that the PSP segment is large enough.
; We don't know EXACTLY how much we need yet, because there might be a COMHEAP
; signature if it's a COM file, and EXE files have numerous unknowns at this
; point.  But having at LEAST as much memory as there are bytes in the file
; (plus a little extra) is necessary for the next stage of the loading process.
;
; How much is "a little extra"?  Currently, it's 40h paragraphs (1Kb).  See
; the discussion below ("Determine a reasonable amount to add to the minimum").
;
lp3:	add	ax,15
	adc	dx,0			; round DX:AX to next paragraph
	mov	cx,16
	cmp	dx,cx			; can we safely divide DX:AX by 16?
	ja	lpc2			; no, the program is much too large
	div	cx			; AX = # paras
	mov	si,ax			; SI = # paras in file
	add	ax,50h			; AX = min paras (10h for PSP + 40h)
	cmp	ax,[bp].TMP_DX		; can the segment accommodate that?
	jbe	lp3a			; yes
	jmp	lpm			; no, but the code may be shared
lpne:	jmp	load_ne			; (see lp6a)
lp3a:
	sub	cx,cx
	sub	dx,dx
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_BEG
	int	21h			; reset file position to beginning
	jc	lpc1
;
; Regardless whether this is a COM or EXE file, we're going to read the first
; 512 bytes (or less if that's all there is) and decide what to do next.
;
	push	ds
	pop	es			; DS = ES = PSP segment
	mov	dx,size PSP
	mov	[bp].TMP_ES,ds
	mov	[bp].TMP_BX,dx
	mov	cx,200h
	mov	ah,DOS_HDL_READ		; BX = file handle, CX = # bytes
	int	21h
	jnc	lp6
lpc1:	jmp	lpc
lpc2:	mov	ax,ERR_NOMEMORY
	jmp	short lpc1

lp6:	mov	di,dx			; DS:DI -> end of PSP
	cmp	[di].EXE_SIG,SIG_EXE
	je	lp6a
	jmp	lp7
lpf1:	jmp	lpf

lp6a:	cmp	ax,size EXEHDR
	jb	lpc2			; file too small
;
; In protected mode, an MZ program's relocations can't work, but an NE
; program's can, so load_ne loads it instead, and then continues at
; load_done (or load_fail).
;
	call	mem_pmode		; protected mode?
	jc	lpne			; yes (see neload.asm)
;
; The file can be longer than its image (eg, the NE image after a dual MZ/NE
; program's MZ image, or a program's overlays), so we load no more than the
; header's whole blocks.  DX is unused at this point.
;
	mov	dx,[di].EXE_NBLOCKS
	mov	cl,5
	shl	dx,cl			; DX = # paras in those blocks
	cmp	dx,si			; fewer than are in the file?
	jae	lp6a1			; no
	mov	si,dx			; yes, so that's how many we load
lp6a1:
;
; Load the EXE file.  First, we move all the header data we've already read
; to the top of the allocated memory, then determine how much more header data
; there is to read, read that as well, and then read the rest of the file
; into the bottom of the allocated memory.
;
	mov	dx,ds
	add	dx,si
	add	dx,10h
	sub	dx,[di].EXE_PARASHDR

	push	si			; save allocated paras
	push	es
	mov	si,di			; DS:SI -> actual EXEHDR
	sub	di,di
	mov	es,dx			; ES:DI -> space for EXEHDR
	mov	cx,ax			; CX = # of bytes read so far
	shr	cx,1
	rep	movsw			; move them into place
	jnc	lp6b
	movsb
lp6b:	mov	ds,dx
	mov	dx,di			; DS:DX -> space for remaining hdr data
	pop	es
	pop	si

	mov	cl,4
	shr	ax,cl			; AX = # paras read
	mov	di,ds:[0].EXE_PARASHDR
	sub	di,ax			; DI = # paras left to read
	jb	lp6b1			; header is smaller than what we read
	shl	di,cl			; DI = # bytes left to read
	mov	cx,di			; CX = # bytes
	jcxz	lp6c
	mov	ah,DOS_HDL_READ		; BX = file handle, CX = # bytes
	int	21h
	jc	lpc1
	jmp	short lp6c
;
; The header is smaller than the 512 bytes we read (eg, LZEXE-compressed
; programs have a 32-byte header), so seek to the start of the load image.
;
lp6b1:	mov	dx,ds:[0].EXE_PARASHDR
	shl	dx,cl			; CX:DX = header size in bytes
	sub	cx,cx
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_BEG
	int	21h
	jc	lpc1

lp6c:	push	es
	push	ds
	pop	es			; ES = header segment
	pop	dx			; DX = PSP segment
	add	dx,10h
	sub	si,es:[EXE_PARASHDR]	; SI = # paras left to read
lp6d:	mov	ds,dx
	sub	dx,dx			; DS:DX -> next read location
	mov	ax,800h			; read 32K at a time
	cmp	si,ax
	jae	lp6d1
	mov	ax,si			; or whatever's left
lp6d1:	sub	si,ax
	mov	cl,4
	shl	ax,cl
	xchg	cx,ax			; CX = # bytes
	mov	ah,DOS_HDL_READ		; BX = file handle
	int	21h
	jc	lp6d2
	mov	dx,ds
	cmp	ax,cx			; done?
	jb	lp6e			; presumably
	test	si,si			; any left?
	jz	lp6e			; no
	add	dx,800h			; add 32K of paras to segment
	jmp	lp6d
lp6d2:	jmp	lpc
;
; Time to start working through the relocation entries in the ES segment.
;
lp6e:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the file
	pop	ax
	jc	lp6d2			; (closing it again does no harm)
	add	ax,15
	mov	cl,4
	shr	ax,cl
	add	dx,ax			; DX = next available segment
	call	get_psp
	add	ax,10h			; AX = base segment of EXE
	mov	cx,es:[EXE_NRELOCS]
	mov	di,es:[EXE_OFFRELOC]	; ES:DI -> first relocation entry
	jcxz	lp6g			; it's always possible there are none
lp6f:	mov	bx,es:[di]._OFF		; BX = offset
	mov	si,es:[di]._SEG		; SI = segment
	add	si,ax
	mov	ds,si
	add	[bx],ax			; add base segment to DS:[BX]
	add	di,4
	loop	lp6f
;
; DX - (AX - 10h) is the base # of paragraphs required for the EXE.  Add the
; minimum specified in the EXEHDR, plus whatever more the maximum asks for, up
; to 64K (see below).
;
lp6g:	push	es:[EXE_START_SEG]
	push	es:[EXE_START_OFF]
	mov	si,es:[EXE_STACK_SEG]
	mov	di,es:[EXE_STACK_OFF]
	push	si
;
; The stub that LINK gives an NE program with no STUB has its code, message,
; and stack in one segment, and its stack (EXE_STUBSP) is too small for our
; DOS functions, which would overwrite the message and then the code.  Raising
; SP by 300h is safe, since every EXE gets at least 1Kb beyond its image.
; Other small stacks are left alone, because they usually have data above them.
;
	test	si,si			; stack in the image's first segment?
	jnz	lp6g1			; no
	cmp	di,EXE_STUBSP		; LINK's default stub?
	jne	lp6g1			; no
	mov	di,EXE_STUBSP + 300h	; yes
lp6g1:	push	di
	mov	si,es:[EXE_PARASMIN]
	mov	di,es:[EXE_PARASMAX]
	sub	ax,10h
	mov	es,ax			; ES = PSP segment
	sub	dx,ax			; DX = base # paras
;
; TODO: Determine a reasonable amount to add to the minimum.  SYMDEB.EXE 4.0
; was the first non-BASIC-DOS EXE I tried to load, and if I provided only its
; minimum of 11h paragraphs (for a total of 90Bh), it would trash the memory
; pool when creating a PSP, so it's unclear the minimum, at least in SYMDEB's
; case, can be fully trusted.
;
; More info on SYMDEB.EXE 4.0 and PC DOS 2.00: it seems the smallest amount of
; free memory where DOS 2.0 will still load SYMDEB is when COMMAND.COM "owns"
; at least 967h paras in the final memory segment (CHKDSK reports 38336 bytes
; free at that point; SYMDEB.EXE is 37021 bytes).
;
; The PSP that SYMDEB created under those conditions was located at 7FAFh
; (this was on a 512K machine so the para limit was 8000h), so the PSP had 51h
; paragraphs available to it.  However, SYMDEB could not load even a tiny
; (11-byte) COM file; it would report "EXEC failure", which seems odd with 51h
; paragraphs available.  Also, the word at 7FAF:0006 (memory size) contained
; 8460h, which seems way too large.
;
; I also discovered that if I tried to load "SYMDEB E.COM" (where E.COM was an
; 11-byte COM file) with 8 more paras available (96Fh total), the system would
; crash while trying to load E.COM.  I haven't investigated further, so it's
; unclear if the cause is a DOS/EXEC bug or a SYMDEB bug.
;
; Anyway, since BASIC-DOS can successfully load SYMDEB.EXE 4.0 with only 92Bh
; paras (considerably less than 967h), either we're being insufficiently
; conservative, or PC DOS had some EXEC overhead (perhaps in the transient
; portion of COMMAND.COM) that it couldn't eliminate.
;
	cmp	si,40h			; is additional minimum at least 1Kb?
	jae	lp6h			; yes
	mov	si,40h			; no, set minimum to 1Kb (in paras)
;
; The maximum is usually FFFFh ("give me all the memory"), so we honor it,
; as DOS does, up to a fair share of what's available: 1/N, where N is one
; plus the number of other sessions that have loaded a program, plus the
; number of programs the caller will load next (load_reserve; eg, the rest
; of a pipeline), so that they can all run something.  Some programs need all
; they can get (eg, WOLF3D.EXE sizes its far heap from PSP_PARAS and requires
; roughly 528K), while others merely size their stack or heap from it (eg,
; LINK.EXE 3.x puts its stack at the top of its 64K data segment, and if the
; stack ends up smaller than 25K, it fails with "Insufficient stack space").
;
lp6h:	mov	bx,di			; BX = maximum
	mov	cx,[bp].TMP_DX
	sub	cx,dx			; CX = paras available beyond base
	push	si
	push	dx
	mov	dx,[load_reserve]
	inc	dx			; DX = N (this session plus those to come)
	mov	si,[scb_table]._OFF
lp6j:	cmp	si,[scb_active]		; is this the session we're loading?
	je	lp6j2			; yes, it's already counted
	test	cs:[si].SCB_STATUS,SCSTAT_LOAD
	jz	lp6j2			; nothing loaded in this session
	inc	dx			; count it
lp6j2:	add	si,size SCB
	cmp	si,[scb_table]._SEG
	jb	lp6j
	push	ax
	xchg	ax,cx			; AX = paras available
	mov	cx,dx			; CX = N
	sub	dx,dx
	div	cx
	xchg	cx,ax			; CX = our share (AX = N, discarded)
	pop	ax
	pop	dx
	pop	si
	cmp	bx,cx
	jbe	lp6k
	mov	bx,cx			; BX = smaller of that and our share
lp6k:	cmp	bx,si
	jae	lp6l
	mov	bx,si			; but never less than the minimum
;
; A minimum that can never be met (eg, FFFFh in the MZ stub that LINK 5.00
; gives an NE program with no STUB) mustn't wrap around to a small size, so DX
; becomes FFFFh, which lp8 can't allocate, as DOS reports a program too big
; to fit in memory.
;
lp6l:	add	dx,bx			; DX = base + additional
	sbb	cx,cx			; did it overflow?
	or	dx,cx			; if so, DX = FFFFh

	mov	ds,ax			; DS = PSP segment
	add	ax,10h			; AX = EXE base segment (again)
	pop	ds:[PSP_STACK]._OFF
	pop	ds:[PSP_STACK]._SEG
	add	ds:[PSP_STACK]._SEG,ax
	pop	ds:[PSP_START]._OFF
	pop	ds:[PSP_START]._SEG
	add	ds:[PSP_START]._SEG,ax

	IFDEF	MAXDEBUG
	DPRINTF	<"New PSP %04x, %04x paras, min,max=%04x,%04x\r\n">,ds,dx,si,di
	ENDIF

	mov	bx,dx			; BX = realloc size (in paras)
	sub	dx,dx			; no heap
	jmp	lp8			; realloc the PSP segment
lpf2:	jmp	lpf
lpc3:	jmp	lpc
;
; Load the COM file.  All we have to do is finish reading it.
;
; NOTE: DEBUG.COM from PC DOS 2.00 has a file size of 11904 bytes (image size
; 2F80h) and resets its stack pointer to 2AE2h, which is an area that's too
; small to safely run in BASIC-DOS:
;
;	083B:011C BCE22A           MOV      SP,2AE2
;	...
;	083B:0211 BCE22A           MOV      SP,2AE2
;
; If we want to run such apps (which we don't), we'll have to detect them and
; implement stack switching (which we won't).
;
; DEBUG.COM from PC DOS 1.00 has a file size of 6049 bytes (image size 18A1h)
; and resets its stack pointer to 17F8h, but it's less susceptible to problems
; since copyright and error message strings are located below the stack.
;
lp7:	add	dx,ax
	cmp	ax,cx
	jb	lp7a			; we must have already finished
	mov	cx,[bp].TMP_CX
	sub	cx,200h			; CX = # bytes left to read
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lpc3
	add	dx,ax			; DX -> end of program image
	cmp	word ptr [bp].TMP_AX,0	; did we load only the core (see lpmc)?
	je	lp7a			; no
	mov	word ptr [bp].TMP_CX,0	; yes, so this image can't be cached
lp7a:	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the file
	jc	lpf2
	mov	ds:[PSP_START]._OFF,100h
	mov	ds:[PSP_START]._SEG,ds
	mov	di,dx			; DI -> uninitialized heap space
	mov	dx,MINHEAP SHR 4	; DX = additional space (1Kb in paras)
;
; Check the word at [DI-2]: if it contains SIG_BASICDOS ("BD"), then the
; image ends with COMDATA, where the preceding word (CD_HEAPSIZE) specifies
; the program's desired additional memory (in paras).
;
	cmp	word ptr [di - 2],SIG_BASICDOS
	jne	lp7e
	mov	ax,[di - size COMDATA].CD_HEAPSIZE; AX = heap size, in paras
	cmp	ax,dx			; larger than our minimum?
	jbe	lp7c			; no
	xchg	dx,ax			; yes, set DX to the larger value
;
; Since there's a COMDATA structure, fill in the relevant PSP fields.
; In addition, if a code size is specified, checksum the code (skipping any
; heap inside the image), and then see if there's another block with the same
; code.
;
lp7c:	lea	si,[di - size COMDATA]
	call	psp_heaprange		; (for psp_calcsum)
	mov	cx,[si].CD_CODESIZE
	mov	ds:[PSP_CODESIZE],cx	; record end of code
	call	psp_calcsum		; calc checksum for code
	mov	ds:[PSP_CHECKSUM],ax	; record checksum (zero if unspecified)
	mov	ds:[PSP_HEAPSIZE],dx	; record heap size
	mov	ax,ds:[PSP_CODESIZE]	; heap starts at the end of the code
	test	ax,ax			; if a code size was specified
	jnz	lp7d
	mov	ax,di			; and otherwise after COMDATA
lp7d:	mov	ds:[PSP_HEAP],ax
	jcxz	lp7g			; no other copy of the code
;
; We found another copy of the code segment (CX), so we can move everything
; from PSP_CODESIZE to DI down to 100h, and then set DI to the new program end.
;
; The bytes, if any, between PSP_CODESIZE and the end of the COMDATA structure
; (which is where DI is now pointing) represent statically initialized data
; that is also considered part of the program's "heap".
;
	mov	ds:[PSP_START]._SEG,cx
	mov	si,ds:[PSP_CODESIZE]
	mov	cx,di
	sub	cx,si
	mov	di,100h
	mov	ds:[PSP_HEAP],di	; record the new heap offset
	rep	movsb			; DI -> uninitialized heap space
	mov	[bp].TMP_CX,cx		; this program image can't be cached
	jmp	short lp7e
;
; If the program has a heap inside its image (and this isn't a copy of
; another program's code), it needs no memory beyond its image, and its stack
; starts at the top of that heap.
;
lp7g:	mov	ax,[di - size COMDATA].CD_HEAPOFF
	test	ax,ax			; heap inside the image?
	jz	lp7e			; no
	mov	ds:[PSP_HEAP],ax
	mov	cx,[di - size COMDATA].CD_HEAPSIZE
	mov	ds:[PSP_HEAPSIZE],cx
	push	ax
	xchg	ax,cx
	mov	cl,4
	shl	ax,cl
	pop	cx
	add	ax,cx			; DS:AX -> top of the heap
	mov	ds:[PSP_STACK]._OFF,ax
	mov	ds:[PSP_STACK]._SEG,ds
	mov	bx,di
	add	bx,15
	mov	cl,4
	shr	bx,cl			; BX = size of program (in paras)
	sub	dx,dx			; DX = additional space (none)
	jmp	short lp8

lp7e:	mov	bx,di			; BX = size of program image
	add	bx,15
	mov	cl,4
	shr	bx,cl			; BX = size of program (in paras)
	add	bx,dx			; add additional space (in paras)
;
; A COM file without COMDATA (ie, not a BASIC-DOS program) may size its
; workspace from PSP_PARAS (eg, Turbo Pascal 2.00 fails with "File too big"
; otherwise), so give it at least half of the available memory.  Only the
; usual MINHEAP is zeroed, since PC DOS doesn't zero memory either.
;
	cmp	word ptr [di - 2],SIG_BASICDOS
	je	lp7h			; BASIC-DOS program
	mov	ax,[bp].TMP_DX
	shr	ax,1			; AX = half of available paras
	cmp	bx,ax			; is BX already at least that?
	jae	lp7h			; yes
	xchg	bx,ax			; no, so use AX instead
lp7h:	mov	ax,bx
	cmp	ax,1000h
	jb	lp7f
	mov	ax,1000h
lp7f:	shl	ax,cl			; DS:AX -> top of the segment
	mov	ds:[PSP_STACK]._OFF,ax
	mov	ds:[PSP_STACK]._SEG,ds

	IFDEF	MAXDEBUG
	DPRINTF	<"New PSP %04x, %04x paras, stack @%08lx\r\n">,ds,bx,ax,ds
	ENDIF

	DEFLBL	load_done,near
lp8:	mov	ah,DOS_MEM_REALLOC	; resize ES memory block to BX paras
	int	21h
	jnc	lp8a
	jmp	lpf
;
; Zero any additional heap paragraphs (DX) starting at ES:DI.  Note that
; although heap size is specified in paragraphs, it's not required to start
; on a paragraph boundary, so there may be some unused (and uninitialized)
; bytes at the end of the heap.
;
lp8a:	test	dx,dx			; additional heap?
	jz	lp8b			; no
	mov	cl,3
	shl	dx,cl			; convert # paras to # words
	mov	cx,dx
	sub	ax,ax
	rep	stosw			; zero the words

lp8b:	mov	dx,es
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	call	psp_setmem		; DX = PSP segment, BX = PSP paras
	mov	si,[scb_active]
	add	si,SCB_FILENAME + 1	; DS:SI -> the program's name
	call	mcb_setname		; DX = PSP segment
;
; Since we're past the point of no return now, let's take care of some
; initialization outside of the program segment; namely, resetting the CTRLC
; and ERROR handlers to their default values.  And as always, we set these
; handlers inside the SCB rather than the IVT (exactly as DOS_MSC_SETVEC does).
;
	mov	bx,[scb_active]
	mov	[bx].SCB_CTRLC._OFF,offset dos_ctrlc
	mov	[bx].SCB_CTRLC._SEG,cs
	mov	[bx].SCB_ERROR._OFF,offset dos_error
	mov	[bx].SCB_ERROR._SEG,cs
;
; Initialize the DTA to its default (PSP:80h), while simultaneously preserving
; the previous DTA in the new PSP.
;
	mov	ax,80h
	xchg	[bx].SCB_DTA._OFF,ax
	mov	es:[PSP_DTAPREV]._OFF,ax
	mov	ax,es
	xchg	[bx].SCB_DTA._SEG,ax
	mov	es:[PSP_DTAPREV]._SEG,ax
;
; Create an initial REG_FRAME at the top of the stack segment.  A program
; whose code is in its PSP's segment starts with a code alias of its block
; instead (see mem_alias), since in protected mode, that's a data selector.
;
; TODO: Verify that we're setting proper initial values for all the registers.
;
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	mov	ax,ds
	cmp	ds:[PSP_START]._SEG,ax	; is the code in the PSP's segment?
	jne	lpx2			; no (eg, another copy's, or an EXE's)
	call	mem_alias		; AX = code alias
	jnc	lpx1			; (it can fail only in protected mode)
	jmp	lpf
lpx1:	mov	ds:[PSP_START]._SEG,ax
lpx2:	les	di,ds:[PSP_STACK]	; ES:DI -> stack (NOT PSP)
	dec	di
	dec	di
	std
	mov	dx,ds:[PSP_START]._OFF	; CX:DX = start address
	mov	cx,ds:[PSP_START]._SEG
;
; NOTE: Pushing a zero on the top of the program's stack is expected by
; COM files, but what about EXE files?  Do they have the same expectation
; or are we just wasting a word (or worse, confusing them)?
;
	sub	ax,ax
	stosw				; store a zero at the top of the stack

	mov	ax,FL_DEFAULT
	stosw				; REG_FL (with interrupts enabled)
	xchg	ax,cx
	stosw				; REG_CS
	xchg	ax,dx
	stosw				; REG_IP
	sub	ax,ax
	REPT (size WS_TEMP) SHR 1
	stosw				; REG_WS
	ENDM
;
; TODO: Set AL to 0FFh if the 1st filespec drive is invalid; ditto for AH
; if the 2nd filespec drive is invalid.  I don't believe any of the other
; general-purpose registers have any special predefined values, so zero is OK.
;
	stosw				; REG_AX
	stosw				; REG_BX
	stosw				; REG_CX
	stosw				; REG_DX
	mov	ax,ds			; DS = PSP segment
	stosw				; REG_DS
	sub	ax,ax
	stosw				; REG_SI
	mov	ax,ds			; DS = PSP segment
	stosw				; REG_ES
	sub	ax,ax
	stosw				; REG_DI
	stosw				; REG_BP
	IF REG_CHECK
	mov	ax,offset dos_check
	stosw
	ENDIF
	inc	di
	inc	di			; ES:DI -> REG_BP
	cld
	add	sp,2			; discard original PSP
	jmp	short lp9
;
; Error paths (eg, close the file handle, free the memory for the new PSP)
;
	DEFLBL	load_fail,near
lpc:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax

lpf:	push	ax
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	call	psp_close
	call	get_psp
	push	ds
	pop	es			; (ES can't hold a selector we free)
	call	mcb_free_all		; free its block (and any NE segments)
	pop	ax
	pop	dx			; DX = original PSP
	xchg	ax,dx			; AX = original PSP, DX = error code
	call	set_psp			; update PSP
	xchg	ax,dx			; AX = error code
	stc

lp9:	UNLOCK_SCB_RET

;
; There's not enough memory to read the entire file, but if it's an EXE file,
; its image may be all that we need to load (see lp6a).
;
lpm:	push	ds
	pop	es			; DS = ES = PSP segment
	cmp	word ptr [bp].TMP_DX,30h; room for PSP + 512-byte buffer?
	jb	lpm9			; no
	sub	cx,cx
	sub	dx,dx
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_BEG
	int	21h
	jc	lpm8
	mov	dx,100h			; DS:DX -> buffer
	mov	cx,EXE_NBLOCKS + 2
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lpm8
	mov	si,dx
	cmp	[si].EXE_SIG,SIG_EXE
	jne	lpm0
	mov	si,[si].EXE_NBLOCKS
	mov	cl,5
	shl	si,cl			; SI = # paras in those blocks
	lea	ax,[si+50h]		; AX = min paras (see lp3)
	cmp	ax,[bp].TMP_DX		; can the segment accommodate that?
	ja	lpm9			; no
	jmp	lp3a			; yes
lpm6:	mov	ax,ERR_BADFORMAT
lpm7:	pop	si
lpm8:	jmp	lpc
lpm9:	jmp	lpc2
;
; Or if it's a COM file whose shared code (see COMHEAP) is already in memory,
; we only need memory for the rest of the file.  So we read its COMDATA,
; checksum its code in 512-byte chunks, and if a matching copy exists, read the
; rest of the file at 100h (the same result as lp7d, which moves the rest of
; the file down after the fact).
;
lpm0:	mov	cx,-1
	mov	dx,-(size COMDATA)	; CX:DX = -(size COMDATA)
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_END
	int	21h
	jc	lpm8
	mov	dx,100h			; DS:DX -> buffer
	mov	cx,size COMDATA
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lpm8
	mov	si,dx
	cmp	[si].CD_SIG,SIG_BASICDOS
	jne	lpm9
	mov	ax,[si].CD_CORESIZE
	mov	[bp].TMP_AX,ax		; TMP_AX = end of the core (see lpmc)
	call	psp_heaprange		; (for psp_addsum)
	mov	si,[si].CD_CODESIZE
	sub	si,100h			; SI = # bytes of shared code
	jbe	lpm9			; none
;
; The checksum pass reads all the shared code, so skip it unless some
; program in memory has code of the same size (eg, never for the first SHELL).
;
	lea	ax,[si+100h]		; AX = end of code
	call	mcb_findsize		; CX = candidate segment, if any
	jcxz	lpm4a			; none, but maybe the core fits
	push	si
	sub	cx,cx
	sub	dx,dx
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_BEG
	int	21h
	jc	lpm7
	sub	di,di			; DI = checksum
lpm1:	mov	cx,200h
	cmp	cx,si
	jbe	lpm2
	mov	cx,si			; CX = # bytes to read
lpm2:	jcxz	lpm4
	mov	dx,100h
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lpm7
	cmp	ax,cx
	jne	lpm6			; file is too short
	pop	ax
	push	ax			; AX = # bytes of shared code
	sub	ax,si
	add	ax,dx			; AX = image offset of these bytes
	sub	si,cx
	push	si
	mov	si,dx			; DS:SI -> bytes (CX)
	xchg	dx,di			; DX = checksum so far
	call	psp_addsum		; (as in psp_calcsum)
	xchg	dx,di			; DI = checksum, DX = 100h
	pop	si
	jmp	lpm1
lpm4:	pop	ax
	add	ax,100h			; AX = end of code
	mov	dx,di			; DX = checksum
	push	ax
	push	dx
	call	psp_findsum		; CX = matching segment, if any
	pop	dx
	pop	ax
	test	cx,cx			; any match?
	jnz	$+5			; yes
lpm4a:	jmp	lpmc			; no, but maybe the core fits
	mov	ds:[PSP_START]._OFF,100h
	mov	ds:[PSP_START]._SEG,cx
	mov	ds:[PSP_CODESIZE],ax
	mov	ds:[PSP_CHECKSUM],dx
	mov	ds:[PSP_HEAP],100h
	mov	word ptr [bp].TMP_CX,0	; this image can't be cached
	mov	ax,[bp].TMP_DX
	sub	ax,10h			; AX = paras available after PSP
	cmp	ax,0FF0h
	jb	lpm5
	mov	ax,0FF0h
lpm5:	mov	cl,4
	shl	ax,cl
	xchg	cx,ax			; CX = max bytes to read
	mov	dx,100h
	mov	ah,DOS_HDL_READ
	int	21h			; read the rest of the file at 100h
	jnc	lpm5b
	jmp	lpc
lpm5b:	add	ax,dx
	xchg	di,ax			; DI -> end of program image
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jnc	lpm5c
	jmp	lpf
lpm5c:	mov	dx,MINHEAP SHR 4	; DX = additional space (1Kb in paras)
	mov	ax,[di - size COMDATA].CD_HEAPSIZE
	cmp	ax,dx			; larger than our minimum?
	jbe	lpm5a			; no
	xchg	dx,ax			; yes, set DX to the larger value
lpm5a:	mov	ds:[PSP_HEAPSIZE],dx
	jmp	lp7e
;
; There's no copy of the shared code, but if the program has a core (see
; CD_CORESIZE in the COMDATA we read above, and COMHEAP in dosapi.inc) that
; fits, load that instead, by going back to lp3a with the core's size as the
; file size: the core ends with a COMDATA of its own, so the rest of the load
; proceeds as usual, except that the image can't be cached (see lp7).  The
; program can tell that only its core was loaded from PSP_CODESIZE.
;
; Unlike lp3, we don't require MINHEAP beyond the PSP and the core, since a
; core's heap is inside its image (eg, COMMAND.COM's RES_HEAP), so it needs
; no memory beyond its image (see lp7g).
;
lpmc:	mov	ax,[bp].TMP_AX		; AX = end of the core (0 if none)
	sub	ax,100h			; AX = size of the core
	jbe	lpmc9			; there isn't one
	mov	[bp].TMP_CX,ax		; TMP_CX = file size (now the core's)
	add	ax,15
	mov	cl,4
	shr	ax,cl
	add	ax,10h			; AX = paras the core needs (with PSP)
	cmp	ax,[bp].TMP_DX		; does it fit?
	ja	lpmc9			; no
	jmp	lp3a
lpmc9:	jmp	lpm9
ENDPROC	load_program

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_heaprange
;
; Records the range of the heap inside the image, if any (see COMHEAP), in
; the new PSP's PSP_HEAP and PSP_HEAPSIZE fields, for psp_addsum (which skips
; that range); the caller sets their final values afterward.
;
; Inputs:
;	DS:SI -> COMDATA
;
; Outputs:
;	PSP_HEAP = start of heap, PSP_HEAPSIZE = end of heap (zero if none)
;
; Modifies:
;	None
;
; Called by:
;	load_program
;
DEFPROC	psp_heaprange
	ASSUME	DS:NOTHING, ES:NOTHING
	push	ax
	push	cx
	mov	ax,[si].CD_HEAPOFF
	mov	ds:[PSP_HEAP],ax
	test	ax,ax			; heap inside the image?
	jz	phr9			; no
	mov	ax,[si].CD_HEAPSIZE
	mov	cl,4
	shl	ax,cl
	add	ax,[si].CD_HEAPOFF	; AX = end of heap
phr9:	mov	ds:[PSP_HEAPSIZE],ax
	pop	cx
	pop	ax
	ret
ENDPROC	psp_heaprange

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_addsum
;
; Adds the words of a portion of a program image to a checksum, skipping any
; that are inside the image's heap (see psp_heaprange), since the heap's
; contents change (and a copy of the image may be read from memory).
;
; Inputs:
;	DS:SI -> bytes (CX = # bytes, which must be even)
;	AX = offset of those bytes in the image
;	DX = checksum
;	PSP_HEAP and PSP_HEAPSIZE set by psp_heaprange
;
; Outputs:
;	DX = updated checksum
;
; Modifies:
;	DX
;
; Notes:
;	Rather than checking every word against the heap, we sum (or skip)
;	runs of words: those before the heap, those inside it, and the rest.
;
; Called by:
;	load_program, psp_calcsum
;
DEFPROC	psp_addsum
	ASSUME	DS:NOTHING, ES:NOTHING
	push	ax
	push	bx
	push	cx
	push	si
	mov	bx,ax			; BX = offset of next word in the image
	add	cx,ax			; CX = offset of the end
pas1:	cmp	bx,cx			; any words left?
	jae	pas9			; no
	mov	ax,ds:[PSP_HEAP]
	cmp	bx,ax			; is the next word before the heap?
	jb	pas2			; yes, so sum the words before it
	mov	ax,ds:[PSP_HEAPSIZE]
	cmp	bx,ax			; is it inside the heap?
	jb	pas4			; yes, so skip the words inside it
	mov	ax,cx			; no, so sum the rest
pas2:	cmp	ax,cx			; does the run extend past the end?
	jbe	pas3			; no
	mov	ax,cx
pas3:	push	cx
	call	pas8			; CX = # words in the run
pas3a:	lodsw
	add	dx,ax
	loop	pas3a
	pop	cx
	jmp	pas1
pas4:	push	cx
	call	pas8			; CX = # words in the run
	add	si,cx
	add	si,cx			; skip them
	pop	cx
	jmp	pas1
;
; Convert the run from BX to AX into a word count in CX, and advance BX
; past the run (any word that begins before AX belongs to the run).
;
pas8:	sub	ax,bx
	inc	ax
	shr	ax,1
	xchg	cx,ax			; CX = # words
	add	bx,cx
	add	bx,cx
	ret
pas9:	pop	si
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	psp_addsum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_calcsum
;
; Checksums the program's code and looks for a PSP block with the same code
; (see mcb_findpsp), whose code the program can share (at ring 3, a code block;
; see r3_share).  Its psp_findsum entry takes the checksum in DX of code that
; isn't in memory (ending at AX).
;
; Inputs:
;	DS:100h -> bytes to checksum
;	CX = end of region to checksum
;	PSP_HEAP and PSP_HEAPSIZE set by psp_heaprange
;
; Outputs:
;	AX = 16-bit checksum
;	CX = segment with matching checksum (zero if none)
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	load_program (also via psp_findsum)
;
DEFPROC	psp_calcsum
	ASSUME	DS:NOTHING, ES:NOTHING

	push	dx
	sub	dx,dx
	jcxz	crc8
	push	cx
	mov	si,100h			; SI -> 1st byte to sum
	sub	cx,si			; CX = # bytes to checksum
	mov	ax,si			; AX = offset of 1st byte in the image
	call	psp_addsum		; DX = checksum
	pop	ax
;
; Look for a PSP block with the same code (see mcb_findpsp).
;
crc1a:	call	mcb_findpsp		; CX = matching segment (zero if none)
;
; A ring 3 program can't run another program's code, so what matches is a
; code block, and CX becomes the program's own alias of it (see r3_share).
;
	cmp	cs:[prog_user],0	; ring 3 programs?
	je	crc8			; no
	call	r3_share

crc8:	xchg	ax,dx			; AX = checksum
	pop	dx
	ret
;
; psp_findsum is the same as psp_calcsum, but with the checksum (DX) of the
; code (ending at AX) already calculated, and the code not in memory (for
; psp_calcsum, SI is still 100h, where the code is; see r3_share).
;
	DEFLBL	psp_findsum,near
	push	dx
	sub	si,si			; SI = 0 (the code isn't in memory)
	jmp	crc1a
ENDPROC	psp_calcsum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_close
;
; Closes all of the current process's file handles.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	load_program, psp_term
;
DEFPROC	psp_close,DOS
	push	bx
	call	get_psp
	jz	cp0
	call	psp_stdfix		; restore COMMAND's STD handles, if any
cp0:	mov	cx,size PSP_PFT
	sub	bx,bx			; BX = handle (PFH)
cp1:	call	pfh_close		; close process file handle
	inc	bx
	loop	cp1
;
; FCB associations are outside the PFT.  Retire only this PSP's associations
; before its memory is released, preserving other processes' device refs.
;
	push	si
	push	di
	push	es
	call	get_psp
	call	ldt_tag
	xchg	cx,ax			; CX = SFB_OWNER to find
	mov	bx,[sfb_table]._OFF
	mov	si,-1			; no PFT entry for an FCB
cp2:	test	[bx].SFB_FLAGS,SFBF_FCB
	jz	cp3
	cmp	[bx].SFB_OWNER,cx	; owned by the process being closed?
	jne	cp3
	and	[bx].SFB_FLAGS,NOT SFBF_FCB
	call	sfb_close
cp3:	add	bx,size SFB
	cmp	bx,[sfb_table]._SEG	; checked every SFB?
	jb	cp2
	pop	es
	pop	di
	pop	si
	pop	bx
	ret
ENDPROC	psp_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_stdfix
;
; COMMAND changes its STDIN and STDOUT handles by writing other SFHs over them
; (eg, PRN's, while LPRINT runs), which it restores when it's done, so it
; records the originals in its PSP_HDLFREE (complemented, since zero means
; none; the kernel's PSPs have no handle count there).  A program ended in
; the meantime (eg, by KILL) gets them back before its handles are closed, so
; that each SFB is closed once for each reference (otherwise, a console's SFB
; would stay open, along with its console).  The field is zeroed, so that only
; the first call (in ring 3, before r3_pftfix checks the handles) restores
; them.
;
; Inputs:
;	AX = PSP
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	psp_close, r3_chkterm
;
DEFPROC	psp_stdfix,DOS
	ASSUME	DS:NOTHING
	push	ds
	push	ax
	mov	ds,ax
	sub	ax,ax
	xchg	ax,ds:[PSP_HDLFREE]	; AX = original STD SFHs, complemented
	test	ax,ax			; did COMMAND record them?
	jz	psf9			; no
	not	ax
	mov	word ptr ds:[PSP_PFT][STDIN],ax
psf9:	pop	ax
	pop	ds
	ret
ENDPROC	psp_stdfix

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_init
;
; Helper for psp_copy and psp_create APIs.  PSP fields up to (but not
; including) PSP_PARENT are initialized.
;
; Inputs:
;	BX = PSP paras (default)
;	REG_DX = segment of new PSP
;
; Outputs:
;	AX = active PSP
;	BX -> active SCB
;	ES:DI -> PSP_PARENT of new PSP
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	psp_copy, psp_create
;
DEFPROC	psp_init,DOS
	mov	dx,[bp].REG_DX
	call	psp_setmem		; DX = PSP segment, BX = PSP paras
	ASSUME	ES:NOTHING
;
; On return from psp_setmem, ES = PSP segment and DI -> PSP_EXIT.
;
; Copy current INT 22h (EXIT), INT 23h (CTRLC), and INT 24h (ERROR) vectors,
; but copy them from the SCB, not the IVT.
;
	mov	bx,[scb_active]		; BX = active SCB
	lea	si,[bx].SCB_EXIT
	mov	cx,6
	rep	movsw
	call	get_psp			; AX = active PSP
	ret
ENDPROC	psp_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_restvec
;
; Some programs hook vectors 00h, 01h, 03h, 04h, 08h, 09h, 1Bh, or 1Ch
; directly (eg, DEBUG hooks 00h, 01h, and 03h, COMMAND hooks 00h and 04h,
; MSBASIC hooks 1Bh and 1Ch, and C and Pascal runtimes hook 00h), and restore
; them only when they exit normally; if one is terminated some other way (eg,
; CTRL-ALT-DEL, or G in DEBUG without a program), any vector it left pointing
; into its memory is restored to the value that sysinit saved in ivt_save.
; MSDOS.COM's INT 21h and 2Fh hooks (21h and 2Fh are in the list, too) are
; always restored here.  A vector points into the memory if its segment's
; address does (in protected mode, segments are selectors, whose numbers say
; nothing about where they are; eg, the RVEC that a ring 3 parent's INT 21h
; hook is in; see seg_addr).
;
; Inputs:
;	ES = PSP of the terminating program
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	psp_term
;
DEFPROC	psp_restvec,DOS
	ASSUME	ES:NOTHING
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	mov	dx,es			; DX = the program's PSP
	call	mcb_getsize		; AX = size, in paragraphs
	jc	prv9
	xchg	bp,ax			; BP = size
	call	seg_addr		; DX:CX = the program's address
	jc	prv9
	mov	di,cx
	mov	bx,dx			; BX:DI = the program's address
	mov	si,offset ivt_save	; SI -> vector #s and saved vectors
prv1:	lodsb				; AL = vector #
	test	al,al			; end of the list (-1)?
	js	prv9			; yes
	call	far ptr DDINT_GETVEC	; DX:CX = vector
	call	seg_addr		; DX:CX = its segment's address
	jc	prv2
	sub	cx,di
	sbb	dx,bx			; DX:CX = its offset in the program
	cmp	dx,16			; less than 1Mb (and not negative)?
	jae	prv2			; no
	mov	ah,4
prv1a:	shr	dx,1
	rcr	cx,1
	dec	ah
	jnz	prv1a			; CX = its offset, in paragraphs
	cmp	cx,bp			; does it point into the program?
	jae	prv2			; no
	mov	cx,[si]._OFF
	mov	dx,[si]._SEG
	call	far ptr DDINT_SETVEC	; yes, so restore the saved vector
prv2:	add	si,4
	jmp	prv1
prv9:	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	psp_restvec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_setmem
;
; This is called by psp_copy and psp_create to initialize the first 10 bytes
; of the PSP, as well as by load_program after a program has been loaded and
; the PSP has been resized, requiring many of those bytes to be updated again.
;
; Inputs:
;	BX = PSP paras (default; ignored if PSP segment has size)
;	DX = PSP segment
;
; Outputs:
;	ES = PSP segment
;	DI -> PSP_EXIT of PSP
;
; Modifies:
;	AX, BX, CX, DI, ES
;
; Called by:
;	load_program, psp_init
;
DEFPROC	psp_setmem,DOS
	ASSUME	ES:NOTHING
	call	mcb_getsize		; if PSP segment has size, get it
	jc	ps1			; otherwise, use PSP paras in BX
	mov	bx,dx
	add	bx,ax			; BX = actual memory limit
	ASSERT	NZ,<test cx,cx>
	jcxz	ps1			; jump if segment unowned (unusual)
	push	si
	sub	si,si			; (no name yet)
	call	mcb_setname		; the PSP owns its block
	pop	si
ps1:	mov	es,dx
	sub	di,di			; start building the new PSP at ES:0
	mov	ax,OP_INT20
	stosw				; 00h: PSP_EXIT
	xchg	ax,bx
	stosw				; 02h: PSP_PARAS (ie, memory limit)
	xchg	bx,ax			; save PSP_PARAS in BX
	call	scb_getnum		; 04h: SCB #
	mov	ah,OP_CALLF		; 05h: PSP_CALL5 far call opcode (9Ah)
	stosw
	sub	bx,dx			; BX = PSP_PARAS - PSP segment
	sub	ax,ax			; default to 64K
	mov	cl,4
	cmp	bx,1000h		; 64K or more available?
	jae	ps3			; yes
	shl	bx,cl			; BX = number of bytes available
	xchg	ax,bx
ps3:	sub	ax,256			; AX = max available bytes this segment
	stosw				; 06h: PSP_SIZE
;
; Compute the code segment which, when shifted left 4 and added to AX, yields
; wrap-around linear address 000C0h, aka INT_DOSCALL5 * 4.
;
	xchg	bx,ax
	shr	bx,cl
	mov	ax,(INT_DOSCALL5 * 4) SHR 4
	sub	ax,bx			; basically, compute 000Ch - (BX SHR 4)
;
; In protected mode, that segment isn't a selector, so we use the CALL 5
; call gate instead (see SEL_CALL5), which ignores the offset.
;
	mov	bx,cs:[call5_gate]
	test	bx,bx			; protected mode?
	jz	ps4			; no
	xchg	ax,bx
ps4:	stosw				; 08h: PSP_FCSEG
	ret
ENDPROC	psp_setmem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_psp
;
; In BASIC-DOS, this replaces all references to (the now obsolete) psp_active.
;
; Inputs:
;	None
;
; Outputs:
;	AX = segment of current PSP (zero if none; ZF set as well)
;
; Modifies:
;	AX
;
; Called by:
;	chk_devname, dos_fault, fcb_open, hdl_ioctl, load_args, load_program,
;	mem_alloc, mem_query, msc_setvec, pfh_alloc, psp_close, psp_copy,
;	psp_exec, psp_get, psp_init, psp_retcode, psp_setsigs, psp_term,
;	r3_chkblk, r3_exec, r3_open, r3_pfhok, r3_pspcopy, r3_who, sfb_close,
;	sfb_get, utl_mapseg
;
DEFPROC	get_psp,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	sub	ax,ax
	mov	bx,[scb_active]
	ASSERT	STRUCT,cs:[bx],SCB
	mov	ax,cs:[bx].SCB_PSP
	test	ax,ax
	pop	bx
	ret
ENDPROC	get_psp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ldt_tag
;
; Adds the current session's LDT # to a selector, since programs at ring 3 in
; different sessions can have the same selectors (eg, for their PSPs).  The
; LDT # (less than MAX_SESSIONS) goes in bits 11-15, which an LDT selector
; never uses (an LDT has at most 256 descriptors).  Without ring 3 programs,
; every session's LDT # is zero, so AX doesn't change (see init_scb).
;
; Inputs:
;	AX = segment or selector
;
; Outputs:
;	AX = tagged selector (only for comparisons)
;
; Modifies:
;	AX
;
; Called by:
;	fcb_open, get_fcb, psp_close
;
DEFPROC	ldt_tag,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	ASSERT	MAX_SESSIONS,LE,32
	push	bx
	mov	bx,[scb_active]
	mov	bh,[bx].SCB_LDT
	shl	bh,1
	shl	bh,1
	shl	bh,1
	add	ah,bh
	pop	bx
	ret
ENDPROC	ldt_tag

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_setsigs (REG_AH = 33h, REG_AL = CTRLC_SETSIGS)
;
; Sets whether the current program gets exception signals (see dos_dverr):
; each program starts without them.
;
; Inputs:
;	REG_DL = 1 for exception signals, 0 for none
;
; Outputs:
;	Carry clear if successful
;
; Modifies:
;	AX, ES
;
; Called by:
;	msc_setctrlc
;
DEFPROC	psp_setsigs,DOS
	call	get_psp			; AX = current PSP (and carry clear)
	jz	pss9			; there isn't one
	mov	es,ax
	ASSUME	ES:NOTHING
	mov	al,[bp].REG_DL
	mov	es:[PSP_SIGNALS],al
	ret
pss9:	stc
	ret
ENDPROC	psp_setsigs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_psp
;
; In BASIC-DOS, this replaces all references to (the now obsolete) psp_active.
;
; Inputs:
;	AX = segment of new PSP
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	load_program, psp_set, psp_term
;
DEFPROC	set_psp,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	mov	[bx].SCB_PSP,ax
	pop	ds
	ASSUME	DS:NOTHING
	pop	bx
	ret
ENDPROC	set_psp

DOS	ends

	end
