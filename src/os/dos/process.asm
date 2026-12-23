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

	EXTBYTE	<scb_locked,prog_user,load_user>
	EXTWORD	<dos_data,call5_gate,mcb_limit,scb_active,load_reserve>
	EXTWORD	<end_hook,ivt_save>
	EXTLONG	<scb_table,sfb_table>
	EXTNEAR	<sfh_add_ref,pfh_close,sfb_close,reset_keys,mcb_getsize>
	EXTNEAR	<mcb_free_all,scb_endio,mem_pmode,r3_start,r3_resume,seg_addr>
	EXTNEAR	<r3_setldt,get_scb,dos_leave,dos_leave2,mcb_setname>
	EXTNEAR	<scb_getnum,scb_close,msc_sigctrlc,msc_retctrlc,scb_abort>
	EXTNEAR	<scb_yield,load_args,load_program>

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
	cmp	es:[PSP_RAWKEYS],0	; did the program leave raw keys on?
	je	pt1a			; no
	call	reset_keys		; yes, so turn them off (and any use of
					; its libraries; see ddcon_focus)
pt1a:	call	[end_hook]		; (in protected mode, ne_end)
	call	psp_close		; close all the process file handles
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
