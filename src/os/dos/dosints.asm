;
; BASIC-DOS Driver/Application Interface Entry Points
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
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTWORD	<FUNCTBL>
	EXTABS	<FUNCTBL_SIZE,UTILTBL_SIZE>
	EXTWORD	<scb_active>
	EXTBYTE	<scb_locked,int_level,prog_user>
	EXTNEAR	<msc_readctrlc,scb_wait,scb_endwait>
	EXTNEAR	<scb_hotkey,scb_release,r3_call5,r3_cbret,r3_signal>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_dverr (INT 00h)
;
; A divide error (eg, a DIV by zero, or FPU's division by zero) or an
; overflow (INTO, or FPU's overflow or invalid result; see dos_oferr) is a
; signal to the program's CTRLC handler, if it asked for exception signals
; (see psp_setsigs), with AH = CTRLC_SIGNAL, AL = EXTYPE_DVERR or
; EXTYPE_OVERR, and its other registers as they were; on its stack (as the
; exception left it), we push its AX and the handler's return address
; (dos_sigdv or dos_sigof, or at ring 3, r3_sigdv or r3_sigof; see
; r3_signal).  Otherwise, or while DOS or an interrupt handler is running (or
; at ring 0, with ring 3 programs), dos_dvdef or dos_ofdef reports it and
; ends the program.
;
; Inputs:
;	None
;
; Outputs:
;	None (the CTRLC handler is entered, or the program ends)
;
; Modifies:
;	AX (for the CTRLC handler)
;
; Called by:
;	INT_TABLES
;
DEFPROC	dos_dverr,DOSFAR
	push	ax
	mov	ax,(CTRLC_SIGNAL SHL 8) OR EXTYPE_DVERR
	jmp	short de1
ENDPROC	dos_dverr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_oferr (INT 04h)
;
; Signals an overflow to the program's CTRLC handler, or reports it and ends
; the program, as described for dos_dverr, which enters at de1.  Its dos_xdef
; entry (used by r3_signal) is the path for an exception that isn't
; signaled, and its dos_dvdef and dos_ofdef entries report a divide error or
; overflow and end the program (with dos_abort).
;
; Inputs:
;	None
;
; Outputs:
;	None (the CTRLC handler is entered, or the program ends)
;
; Modifies:
;	AX (for the CTRLC handler)
;
; Called by:
;	dos_dverr (via de1), dos_sigdv (via dos_dvdef, via dos_ofdef),
;	INT_TABLES, r3_cbret (via dos_dvdef, via dos_ofdef),
;	r3_signal (via dos_xdef)
;
DEFPROC	dos_oferr,DOSFAR
	push	ax
	mov	ax,(CTRLC_SIGNAL SHL 8) OR EXTYPE_OVERR
de1:	push	ax			; (room for the handler's return
	push	ax			; address and FLAGS, and for the
	push	ax			; handler's address)
	push	ax
	push	ax
	push	ds
	push	bx
	push	bp
	mov	bp,sp			; BP+16 -> AX, then IP, CS, and FLAGS
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	cmp	word ptr [scb_locked],-1; unlocked, and no interrupt?
	jne	de8			; no
	mov	bx,[scb_active]
	cmp	[bx].SCB_INDOS,0	; and no DOS call?
	jne	de8			; no
	mov	bx,[bx].SCB_PSP
	test	bx,bx			; is there a program?
	jz	de8			; no
	push	ds
	mov	ds,bx
	cmp	ds:[PSP_SIGNALS],0	; did it ask for exception signals?
	pop	ds
	je	de8			; no
	mov	bx,[scb_active]
	cmp	[prog_user],0		; ring 3 programs?
	je	de4			; no
	test	byte ptr [bp+20],1	; from ring 3 (not 0 or 2; see ne_sel)?
	jz	de8			; no
	jmp	r3_signal
de4:	push	word ptr [bx].SCB_CTRLC._OFF
	pop	word ptr [bp+6]
	push	word ptr [bx].SCB_CTRLC._SEG
	pop	word ptr [bp+8]		; [BP+6] -> the CTRLC handler
	mov	word ptr [bp+10],offset dos_sigdv
	cmp	al,EXTYPE_DVERR
	je	de5
	mov	word ptr [bp+10],offset dos_sigof
de5:	mov	[bp+12],cs
	mov	bx,[bp+22]
	and	bl,NOT FL_CARRY
	mov	[bp+14],bx		; (the exception's FLAGS, less carry)
	pop	bp
	pop	bx
	pop	ds
	ASSUME	DS:NOTHING
	sti
	ret				; enter the handler
	DEFLBL	dos_xdef,near		; (see r3_signal)
de8:	pop	bp
	pop	bx
	pop	ds
	cmp	al,EXTYPE_DVERR
	pop	ax
	pop	ax
	pop	ax
	pop	ax
	pop	ax
	pop	ax			; AX = the program's AX
	jne	dos_ofdef
;
; dos_dvdef and dos_ofdef report the error and end the program, in every
; build, as MS-DOS does (for a divide error, resuming would run the DIV again
; on an 80286 or later, which report the address of the DIV, not of the
; instruction after it).  The exit type isn't EXTYPE_CTRLC, so the parent
; isn't aborted, too (see psp_retcode), unless the program is its session's
; last (see psp_term).
;
	DEFLBL	dos_dvdef,near
	mov	si,EXTYPE_DVERR SHL 8
	mov	di,offset DV_NAME
	jmp	short de9
	DEFLBL	dos_ofdef,near
	mov	si,EXTYPE_OVERR SHL 8
	mov	di,offset OV_NAME
de9:
	IFDEF MAXDEBUG
	DBGBRK
	ENDIF
	IFDEF	DEBUG
;
; Push a copy of the return address on the stack, with its segment first, for
; HPRINTF (which doesn't have to pop it, since we're ending the program).  The
; original must stay as it is, because r3_term checks its segment to see if
; the program that's ending is at ring 3.
;
	pop	ax
	pop	dx
	push	dx
	push	ax
	push	ax
	push	dx
	ENDIF
	push	cs
	push	di			; CS:DI -> the error's name
	call	get_sfhout		; BL = the session's console SFH
	IFNDEF	DEBUG
	CCALL	DOS_UTL_HPRINTF,<"%ls error",13,10>
	ELSE
	CCALL	DOS_UTL_HPRINTF,<"%ls error at %04x:%04x",13,10>
	ENDIF
	xchg	ax,si			; AH = exit type
	jmp	dos_abort
ENDPROC	dos_oferr

DV_NAME		db	"Division",0
OV_NAME		db	"Overflow",0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_sfhout
;
; Gets the SFH of the session's console, for DOS_UTL_HPRINTF, to report an
; error that ends the program: its STDOUT could be redirected, or if its PSP
; was overwritten, it could be anything (an SFH of 0 is AUX's).
;
; Inputs:
;	None
;
; Outputs:
;	DS = DOS, BL = SFH
;
; Modifies:
;	BX, DS
;
; Called by:
;	dos_brkpt, dos_fault, dos_oferr
;
DEFPROC	get_sfhout,DOS
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	bx,[scb_active]
	mov	bl,[bx].SCB_SFHOUT
	ret
	ASSUME	DS:NOTHING
ENDPROC	get_sfhout

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_sigdv
;
; Where a CTRLC handler returns from an exception signal (see dos_dverr): an
; IRET from an overflow (see dos_sigof) resumes the program after its INT 04h
; (or INTO), with its own AX; a RETF with carry set (which leaves the FLAGS on
; the stack), or any return from a divide error, reports it and ends the
; program.  Its dos_sigof entry is the return address for an overflow.
;
; Inputs:
;	Carry set if the handler returned with RETF
;	SS:SP -> the program's AX (after the FLAGS, for a RETF)
;
; Outputs:
;	None (the program resumes, for an IRET from an overflow, or ends)
;
; Modifies:
;	None (the program's AX is restored)
;
; Called by:
;	dos_oferr (stores it, or dos_sigof, as the handler's return address)
;
DEFPROC	dos_sigdv,DOSFAR
	jnc	sd1			; (an IRET, which popped its FLAGS)
	add	sp,2
sd1:	pop	ax			; AX = the program's AX
	jmp	dos_dvdef
	DEFLBL	dos_sigof,near
	jnc	sd2			; an IRET, so resume the program
	add	sp,2
	pop	ax
	jmp	dos_ofdef
sd2:	pop	ax
	iret
ENDPROC	dos_sigdv

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_sstep (INT 01h)
;
; If a trace interrupt (or an explicit INT 10h) occurs, and no debugger
; is currently running, we catch it here and ignore it.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	INT_TABLES
;
DEFPROC	dos_sstep,DOSFAR
	iret
ENDPROC	dos_sstep

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_brkpt (INT 03h)
;
; If a breakpoint interrupt occurs, and no debugger is currently running,
; we catch it here and ignore it.  In DEBUG builds, an INT 3 preceded by a NOP
; is an assertion failure (see ASSERT), so we report it and end the current
; program, as dos_dverr does, unless the session is locked (eg, by sysinit)
; or a driver is handling a hardware interrupt, which can't be abandoned, so
; we halt instead.  To stop at every assertion, load DEBUG.COM as a driver.
;
; The address that we report is the one that DEBUG.COM displays (after the
; INT 3).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None (an assertion failure doesn't return)
;
; Called by:
;	INT_TABLES
;
DEFPROC	dos_brkpt,DOSFAR
	IFDEF	DEBUG
	push	bp
	mov	bp,sp
	push	si
	push	ds
	lds	si,dword ptr [bp+2]	; DS:SI -> byte after the INT 3
	cmp	byte ptr [si-2],OP_NOP	; an ASSERT?
	jne	bk9			; no
	push	si			; (we don't return, so as in dos_dvdef,
	push	ds			; these stay on the stack)
	call	get_sfhout		; BL = the session's console SFH
	ASSUME	DS:DOS
	CCALL	DOS_UTL_HPRINTF,<"Assertion failure at %04x:%04x",13,10>
	cmp	word ptr [scb_locked],-1; unlocked and no interrupt?
	jne	bk8			; no
	mov	ah,EXTYPE_FAULT
	jmp	short dos_abort
;
; Lock the session, so that no other session runs, but leave interrupts on,
; so that a COM console can finish (as sysinit's fatal_error does).
;
bk8:	LOCK_SCB
	sti
	jmp	$			; "halt"
	ASSUME	DS:NOTHING
bk9:	pop	ds
	pop	si
	pop	bp
	ENDIF
	iret
ENDPROC	dos_brkpt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_term (INT 20h)
;
; Ends the program with DOS_PSP_TERM.
;
; NOTE: In PC DOS, this interrupt, as well as INT 21h AH=00h, apparently
; requires the call to be made from the segment containing the PSP (CS == PSP).
; We do not.  Also, the underlying function here (DOS_PSP_TERM) sets a default
; exit code (we use zero), whereas DOS_PSP_RETURN (4Ch) allows any exit code
; to be returned.
;
; Inputs:
;	None
;
; Outputs:
;	None (it doesn't return)
;
; Modifies:
;	AH
;
; Called by:
;	dos_exit, INT_TABLES
;
DEFPROC	dos_term,DOSFAR
	mov	ah,DOS_PSP_TERM
	int	21h
	iret
ENDPROC	dos_term

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_restart
;
; Default CTRLC response handler; if carry is set, call DOS_PSP_RETURN with
; (arbitrary) exit code -1.  Otherwise, it restarts the DOS call (in
; dos_func).  Its dos_abort entry ends the program (with DOSUTIL TERM) with
; the exit type in AH and exit code 0FFh.
;
; Inputs:
;	Carry determines whether we exit the process or restart the DOS call
;
; Outputs:
;	None
;
; Modifies:
;	Any (as for the restarted DOS call; ending the program doesn't return)
;
; Called by:
;	dos_brkpt (via dos_abort), dos_fault (via dos_abort),
;	dos_oferr (via dos_abort), msc_sigctrlc, r3_cbret (via dos_abort)
;
DEFPROC	dos_restart,DOSFAR
	jnc	dos_func
	mov	ah,EXTYPE_CTRLC
	DEFLBL	dos_abort,near
	mov	al,0FFh			; AL = exit code
	xchg	dx,ax			; DL = exit code, DH = exit type
	DOSUTIL	TERM
	ASSERT	NEVER			; assert that we never get here
ENDPROC	dos_restart

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_func (INT 21h)
;
; Builds a REG_FRAME and calls the DOS function in AH (or, for an INT 2Bh
; utility function from dos_util, AH = 80h plus the function) through
; FUNCTBL, with BP -> REG_FRAME; the function's carry is returned in
; REG_FL.  Its dos_enter entry (used by int_leave, which pushes AX through DS
; itself) finishes the frame, dos_check is the REG_CHECK marker, dos_leave
; returns from a function (ending the program if an ABORT is pending), and
; dos_leave2 restores the caller's registers and returns with IRET.
;
; Inputs:
;	AH = DOS function
;	Other registers vary
;
; Outputs:
;	Varies
;
; Modifies:
;	Varies (the function's outputs)
;
; Called by:
;	dos_call5, dos_restart, dos_util, int_leave (via dos_enter),
;	INT_TABLES, load_program (via dos_check), psp_exec (via dos_leave),
;	psp_term (via dos_leave2), r3_call5, r3_cbret, r3_start (via
;	dos_leave), r3_term, scb_switch (via dos_leave), sel_wait (via
;	dos_check, via dos_leave), sysinit_tail (via dos_leave)
;
DEFPROC	dos_func,DOSFAR
	cld				; we assume CLD everywhere
	sub	sp,size WS_TEMP
	push	ax			; order of pushes must match REG_FRAME
	push	bx
	push	cx
	push	dx
	push	ds
	DEFLBL	dos_enter,near		; (int_leave pushes DS itself)
	push	si
	push	es
	push	di
	push	bp
	mov	bp,sp
	IFDEF	DOS32
	SAVE32
	ENDIF

dc0:	IF REG_CHECK			; in DEBUG builds, use CALL to push
	call	dos_check		; a marker ("dos_check") onto the stack
	ENDIF				; which REG_CHECK checks will verify
	DEFLBL	dos_check,near
;
; While we assign DS and ES to the DOS segment on DOS function entry, we
; do NOT assume they will still be set that way when the FUNCTBL call returns.
;
	mov	bx,cs:[dos_data]
	mov	ds,bx
	ASSUME	DS:DOS
	mov	es,bx
	ASSUME	ES:DOS

	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	inc	[bx].SCB_INDOS
;
; Utility functions don't automatically re-enable interrupts, clear carry,
; or check for CTRLC, since some of them are called from interrupt handlers.
;
	cmp	ah,80h			; utility function?
	jb	dc1			; no
	cmp	ah,80h+UTILTBL_SIZE	; utility function within range?
	jae	dc1			; no (so dc1 reports it as unsupported)
	sub	ah,80h
	mov	bl,ah
	add	bl,FUNCTBL_SIZE		; the utility function table
	jmp	short dc2		; follows the DOS function table

dc1:	sti
	and	[bp].REG_FL,NOT FL_CARRY
	cmp	ah,FUNCTBL_SIZE		; DOS function within range?
	jae	dc5			; no

	IFDEF	MAXDEBUG
	push	ax
	push	dx
	mov	al,ah
	mov	dx,[bp].REG_IP
	dec	dx
	dec	dx			; DX -> the caller's INT
	DPRINTF	<"%04x:%04x: DOS function %02bxh\r\n">,[bp].REG_CS,dx,ax
	pop	dx
	pop	ax
	ENDIF	; MAXDEBUG
;
; If CTRLC checking is enabled for all (non-utility) functions and a CTRLC
; was detected (two conditions that we check with a single compare), signal it.
;
	cmp	word ptr [bx].SCB_CTRLC_ALL,0101h
	je	dc4			; signal CTRLC
	mov	bl,ah
dc2:	mov	bh,0			; BX = function #
	add	bx,bx			; convert function # to word offset
;
; For convenience, general-purpose registers AX, CX, DX, SI, DI, and SS
; contain their original values.
;
	call	FUNCTBL[bx]
	ASSUME	DS:NOTHING, ES:NOTHING
;
; We'd just as soon IRET to the caller (which also restores their D flag),
; so we now update FL_CARRY on the stack (which we already cleared on entry).
;
dc3:	adc	[bp].REG_FL,0

	DEFLBL	dos_leave,near
	IF REG_CHECK			; in DEBUG builds, check the "marker"
	pop	bx			; that we pushed on entry
	ASSERT	Z,<cmp bx,offset dos_check>
	ENDIF
;
; Whenever the session's INDOS count returns to zero, check for a pending
; SCSTAT_ABORT; if set AND we're not in the middle of a hardware interrupt,
; clear the ABORT condition and simulate a DOSUTIL TERM of the type in
; SCB_ABTYPE (EXTYPE_ABORT, or EXTYPE_ERROR for a critical error ABORT).
;
	mov	ds,cs:[dos_data]	; (dos_leave2 restores DS)
	ASSUME	DS:DOS
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	dec	[bx].SCB_INDOS
	ASSERT	GE
	jnz	dos_leave2
	test	[bx].SCB_STATUS,SCSTAT_ABORT
	jz	dos_leave2
	cmp	word ptr [scb_locked],-1; do NOT abort if session or driver
	jne	dos_leave2		; lock levels are >= 0
	and	[bx].SCB_STATUS,NOT SCSTAT_ABORT
;
; WARNING: This simulation of DOSUTIL TERM takes a shortcut by not updating
; REG_AH or REG_DX in REG_FRAME, but neither utl_term nor psp_termcode rely
; on REG_FRAME for their inputs, so while this is not completely kosher, we'll
; be fine.  The same is true for the termination code in int_leave.
;
; BP must point to REG_FRAME again (eg, for msc_sigctrlc), but if the function
; switched sessions (eg, DOSUTIL YIELD), it holds another session's BP, and
; SP is at REG_FRAME now.
;
	mov	dh,[bx].SCB_ABTYPE	; DH = exit type
	mov	dl,0FFh			; DL = exit code
	mov	ah,DOS_UTL_TERM + 80h
	mov	bp,sp
	jmp	dc0

dc4:	jmp	msc_readctrlc

dc5:	call	func_none		; report an unsupported function
	jmp	dc3

	DEFLBL	dos_leave2,near
	IFDEF	DOS32
	mov	bp,sp
	LOAD32
	ENDIF
	pop	bp
	pop	di
	pop	es
	ASSUME	ES:NOTHING
	pop	si
	pop	ds
	ASSUME	DS:NOTHING
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	add	sp,size WS_TEMP
	iret
ENDPROC	dos_func

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_exit (INT 22h)
;
; The INT 22h handler: with ring 3 programs, a program's termination address
; that returns to ring 0 (see r3_stub and r3_cbret); otherwise, it's never
; used (and asserts), so it ends the program with dos_term.
;
; Inputs:
;	None
;
; Outputs:
;	None (it doesn't return)
;
; Modifies:
;	None
;
; Called by:
;	INT_TABLES
;
DEFPROC	dos_exit,DOSFAR
	cmp	cs:[prog_user],0	; ring 3 programs?
	je	dx9			; no
	jmp	r3_cbret		; yes (see r3_stub)
dx9:	ASSERT	NEVER			; assert that we never get here
	jmp	near ptr dos_term
ENDPROC	dos_exit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_ctrlc (INT 23h)
;
; The default CTRLC handler: resets the disks (DOS_DSK_RESET) and returns
; with carry set (and a RETF), so that the program ends (see dos_restart).
;
; Inputs:
;	None
;
; Outputs:
;	Carry set
;
; Modifies:
;	None
;
; Called by:
;	INT_TABLES, load_program (sets SCB_CTRLC), r3_ctrlc (returns to it)
;
DEFPROC	dos_ctrlc,DOSFAR
	push	ax
	mov	ah,DOS_DSK_RESET
	int	21h
	pop	ax
	stc				; set carry to indicate termination
	ret
ENDPROC	dos_ctrlc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_default
;
; Ignores an interrupt (currently used for INT 28h, INT 2Ah, and INT
; 2Ch-2Fh).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	INT_TABLES, sysinit (installs it)
;
DEFPROC	dos_default,DOSFAR
	iret
ENDPROC	dos_default

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; disk_read (INT 25h)
;
; Not supported; a program can open the volume as a file (eg, "C:") instead.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	INT_TABLES
;
DEFPROC	disk_read,DOSFAR
	iret
ENDPROC	disk_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; disk_write (INT 26h)
;
; Not supported; a program can open the volume as a file (eg, "C:") instead.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	INT_TABLES
;
DEFPROC	disk_write,DOSFAR
	iret
ENDPROC	disk_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_tsr (INT 27h)
;
; Not supported.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	INT_TABLES
;
DEFPROC	dos_tsr,DOSFAR
	iret
ENDPROC	dos_tsr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_call5 (INT 30h)
;
; We typically arrive here via NEAR CALL 0005h to FAR CALL to FAR JMP in
; vector 30h.  We should be able to transform that into an INT 21h by "simply"
; moving the NEAR CALL return address into the FAR CALL return address, then
; replacing the NEAR CALL return address with the current flags, and finally
; moving the DOS function # from CL to AH.
;
; Not being familiar with the CALL 0005h interface, whether that's actually
; sufficient remains to be seen.
;
; Inputs:
;	CL = DOS function
;	Other registers as for the function
;
; Outputs:
;	Varies (as for dos_func)
;
; Modifies:
;	AH, and the function's outputs
;
; Called by:
;	set_call5 (stores a far jump to it at INT_DOSCALL5 * 4)
;
DEFPROC	dos_call5,DOSFAR
	push	bp
	mov	bp,sp
	cmp	cs:[prog_user],0	; ring 3 programs?
	je	dcf1			; no
	test	byte ptr [bp+4],3	; and is the caller one?
	jz	dcf1			; no
	jmp	r3_call5		; yes (the call gate switched stacks)
dcf1:	mov	ax,[bp+6]
	mov	[bp+2],ax
	pushf				; since we didn't arrive here via INT,
	pop	[bp+6]			; these flags should have interrupts on
	pop	bp
	mov	ah,cl
	jmp	near ptr dos_func
ENDPROC	dos_call5

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_util (INT 2Bh)
;
; Calls a DOSUTIL function (see UTILTBL) through dos_func.
;
; We could jump straight to dos_func after adjusting the function number,
; but if a breakpoint has been set on dos_func, we'd rather not have dos_util
; calls triggering it as well; hence the redundant CLD and jmp + 1.
;
; Inputs:
;	AH = DOSUTIL function (eg, DOS_UTL_YIELD)
;	Other registers vary
;
; Outputs:
;	Varies
;
; Modifies:
;	Varies (the function's outputs)
;
; Called by:
;	INT_TABLES
;
DEFPROC	dos_util,DOSFAR
	cld
	add	ah,80h
	jmp	near ptr dos_func + 1	; avoid same entry point as INT 21h
ENDPROC	dos_util

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int_enter
;
; DDINT_ENTER is "revectored" here by sysinit.  It counts a driver's entry
; into a hardware interrupt handler (int_level).
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear (DOS interrupt processing enabled)
;
; Modifies:
;	None
;
; Called by:
;	sysinit_tail (revectors DDINT_ENTER)
;
DEFPROC	int_enter,DOSFAR
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	inc	[int_level]
	pop	ds
	ASSUME	DS:NOTHING
	clc
	ret
ENDPROC	int_enter

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int_leave
;
; DDINT_LEAVE is "revectored" here by sysinit.  It counts a driver's exit
; from a hardware interrupt handler, and when int_level drops below zero with
; carry set, it enters DOS (at dos_enter) to reschedule (DOSUTIL YIELD), or to
; end the program if an ABORT is pending; it returns with IRET.
;
; Inputs:
;	Carry set to reschedule, assuming int_level has dropped below zero
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	sysinit_tail (revectors DDINT_LEAVE)
;
DEFPROC	int_leave,DOSFAR
	cli
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	dec	[int_level]
	pop	ds
	ASSUME	DS:NOTHING
	jge	ddl9
	jnc	ddl9
;
; Enter DOS to perform a reschedule.
;
; However, we first take a peek at the current SCB's INDOS count and
; ABORT flag; if the count is zero and the flag is set, force termination,
; unless the session is locked (eg, by the CONSOLE driver's INT 10h hook,
; around a program's BIOS call), in which case the ABORT stays pending until
; dos_leave or int_leave sees it unlocked.
;
	cld
	sub	sp,size WS_TEMP
	push	ax
	push	bx
	push	cx
	push	dx
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	ah,DOS_UTL_YIELD + 80h
	mov	bx,[scb_active]
	cmp	[bx].SCB_INDOS,0
	jne	ddl8
	cmp	[scb_locked],-1		; is the session locked?
	jne	ddl8			; yes
	test	[bx].SCB_STATUS,SCSTAT_ABORT
	jz	ddl8
	and	[bx].SCB_STATUS,NOT SCSTAT_ABORT
	mov	dh,[bx].SCB_ABTYPE	; DH = exit type
	mov	dl,0FFh			; DL = exit code
	mov	ah,DOS_UTL_TERM + 80h
ddl8:	jmp	dos_enter
	ASSUME	DS:NOTHING
ddl9:	iret
ENDPROC	int_leave

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int_util
;
; DDINT_UTIL is "revectored" here by sysinit.
;
; This gives drivers a far-call alternative to a few DOSUTIL functions (WAIT,
; ENDWAIT, HOTKEY, LOCK, and UNLOCK), which avoids the overhead (and stack
; usage) of a complete REG_FRAME; those calls are typically made from within
; other DOS calls (eg, a READ request), from hardware interrupt handlers, or
; from BIOS hooks (eg, VKD's INT 10h handler), when the caller's stack may not
; have much to spare.
;
; Only these functions are supported, because they take their inputs in
; registers and return only carry (or, for LOCK, AX); most other utility
; functions rely on the REG_FRAME that INT 2Bh creates (eg, to return values
; in REG_AX or to access arguments on the caller's stack), and int_util
; deliberately creates none.  Drivers may still use INT 2Bh (ie, DOSUTIL) for
; any utility function, including these.
;
; Inputs:
;	AH = DOS_UTL_WAIT, DOS_UTL_ENDWAIT, DOS_UTL_HOTKEY, DOS_UTL_LOCK,
;	     or DOS_UTL_UNLOCK
;	Other inputs are the same as the corresponding DOSUTIL function
;	(eg, DX:DI == wait ID for WAIT and ENDWAIT)
;
; Outputs:
;	AX = CONSOLE context for the active SCB (LOCK only)
;	Carry clear if successful, set if not (or if AH is not one of the
;	supported functions); all other flags (eg, the interrupt flag) are
;	preserved, as with INT 2Bh
;
; Modifies:
;	AX (LOCK only)
;
; Called by:
;	sysinit (revectors DDINT_UTIL)
;
DEFPROC	int_util,DOSFAR
	pushf
	push	ax
	push	bx
	push	cx
	push	dx
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	cld
	cmp	ah,DOS_UTL_WAIT		; function 1Ah?
	jne	iu1			; no
	call	scb_wait
	jmp	short iu8
iu1:	cmp	ah,DOS_UTL_ENDWAIT	; function 1Bh?
	jne	iu2			; no
	call	scb_endwait
	jmp	short iu8
iu2:	cmp	ah,DOS_UTL_HOTKEY	; function 1Ch?
	jne	iu3			; no
	call	scb_hotkey
	jmp	short iu8
iu3:	cmp	ah,DOS_UTL_LOCK		; function 1Dh?
	jne	iu4			; no
;
; LOCK is the only function that returns a value (in AX), so it has its own
; exit path, which discards the caller's AX instead of restoring it.
;
	LOCK_SCB			; lock the current session
	mov	bx,[scb_active]
	mov	ax,[bx].SCB_CONTEXT	; AX = CONSOLE context
	pop	ds
	ASSUME	DS:NOTHING
	pop	dx
	pop	cx
	pop	bx
	inc	sp			; discard the caller's AX
	inc	sp
iuc:	popf				; restore the caller's flags
	clc				; and return carry clear
	ret
iu4:	cmp	ah,DOS_UTL_UNLOCK	; function 1Eh?
	stc
	jne	iu8			; no, unsupported function
	call	scb_release		; unlock the current session
	clc
iu8:	pop	ds
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	jnc	iuc
	popf				; restore the caller's flags
	stc				; and return carry set
	ret
ENDPROC	int_util

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; func_none
;
; The handler for unimplemented DOS functions: returns ERR_INVALID (in DEBUG
; builds, it also prints the caller's address).
;
; Inputs:
;	Varies
;
; Outputs:
;	REG_AX = ERR_INVALID, carry set
;
; Modifies:
;	AX, DX, ES
;
; Called by:
;	dos_func, FUNCTBL, set_fault (stores it in FUNCTBL)
;
DEFPROC	func_none,DOS
	IFDEF	DEBUG
	mov	al,ah
	les	dx,dword ptr [bp].REG_IP
	dec	dx
	dec	dx			; ES:DX -> the caller's INT
	DPRINTF	<"%04x:%04x unsupported DOS function %02bxh\r\n">,es,dx,ax
	ENDIF	; DEBUG
	mov	[bp].REG_AX,ERR_INVALID
	stc
	ret
ENDPROC	func_none

DOS	ends

	end
