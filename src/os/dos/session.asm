;
; BASIC-DOS Session Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Loading a program into a session is in sessload.asm.
;
	DOSFUNC equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	dos.inc
	include	dosapi.inc
	include	cpu.inc
	include	fpu.inc

	.8087

DOS	segment word public 'CODE'

;
; Global SCB status variables:
;
; scb_locked is -1 if the current SCB is unlocked, >= 0 if it's locked;
; locked means that SCB switching is disabled.
;
; scb_stoked normally points to scb_return (ie, a RET) but if a yield
; operation notices that another SCB is ready to run BUT the current SCB is
; locked, then scb_stoked will be set to scb_stoke instead, triggering a yield
; on the next unlock.
;
; That is, thus far, the extent of our extremely simple scheduler.
;
	EXTWORD	<dos_data,fpu_seg>
	EXTBYTE	<scb_locked,prog_user>
	EXTWORD	<scb_active,scb_stoked,mem_size,cfg_counts>
	EXTLONG	<scb_table,sfb_table>
	EXTNEAR	<dos_leave,r3_sp0,r3_setldt,sfh_close>
	EXTNEAR	<sfb_from_sfh,sfb_read,sfb_write,mem_session>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_getnum
;
; Returns the active session's SCB #.
;
; Inputs:
;	None
;
; Outputs:
;	AL = SCB # of scb_active
;
; Modifies:
;	AX
;
; Called by:
;	psp_setmem
;
DEFPROC	scb_getnum,DOS
	ASSUME	ES:NOTHING
	push	bx
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	mov	al,[bx].SCB_NUM
gsn9:	pop	bx
	ret
ENDPROC	scb_getnum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_retax
;
; Handler invoked via UNLOCK_SCB_RET AX to return the error code of a DOS
; function that failed, and then unlock the SCB.
;
; Inputs:
;	Carry set if the function failed, with AX = error code
;
; Outputs:
;	If carry is set, REG_AX = error code (carry is unchanged)
;
; Modifies:
;	None
;
; Called by:
;	dsk_attr, dsk_chdir, dsk_delete, dsk_ffirst, dsk_fnext, dsk_getcwd,
;	dsk_mkdir, dsk_rename, dsk_rmdir, fsd_mkdir
;
DEFPROC	scb_retax,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	jnc	scb_release
	mov	[bp].REG_AX,ax
ENDPROC	scb_retax
;
; Falls into scb_release.
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_release
;
; Handler invoked via UNLOCK_SCB_RET to unlock the SCB and check for a
; deferred yield request if we're completely unlocked.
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
; Notes:
;	The caller's DS stays on the stack until scb_return pops it, so
;	scb_stoke can write through DS = DOS, too.
;
; Called by:
;	dev_error, dsk_getinfo, fcb_delete, fcb_fnext, fcb_open, fcb_size,
;	int_util, load_program, mcb_getsize, mem_query, mem_session,
;	resize_file, scb_retax, sfb_close, sfb_create, sfb_open, sfb_read,
;	utl_alias, utl_unlock, write_file
;
DEFPROC	scb_release,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	dec	[scb_locked]
	jge	scb_return
	ASSERT	Z,<cmp [scb_locked],-1>
	jmp	[scb_stoked]
ENDPROC	scb_release

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_stoke
;
; Handler invoked via scb_release to perform a deferred yield request.  Its
; scb_return entry pops the caller's DS (see scb_release) and returns.
;
; Inputs:
;	DS = DOS, caller's DS on the stack
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	scb_release (via scb_return), scb_stoked (its default is scb_return),
;	scb_yield (stores it in scb_stoked)
;
DEFPROC	scb_stoke,DOS
	ASSUME	DS:DOS, ES:NOTHING
	mov	[scb_stoked],offset scb_return
	push	ax
	DOSUTIL	YIELD
	pop	ax
	DEFLBL	scb_return,near
	pop	ds
	ASSUME	DS:NOTHING
	ret
ENDPROC	scb_stoke

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_start
;
; Start the specified session (actual starting will handled by scb_switch).
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	Carry clear on success, BX -> SCB
;	Carry set on error (eg, invalid SCB #), AX = error code
;
; Modifies:
;	AX, BX
;
; Called by:
;	utl_start
;
DEFPROC	scb_start,DOS
	call	get_lscb
	jc	ss9
	or	[bx].SCB_STATUS,SCSTAT_START
ss9:	ret
ENDPROC	scb_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_stop
;
; TODO: Stop (ie, suspend) the specified session.
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	Carry clear on success
;	Carry set on error (eg, invalid SCB #)
;
; Modifies:
;	None
;
; Called by:
;	utl_stop
;
DEFPROC	scb_stop,DOS
	DBGBRK
	ret
ENDPROC	scb_stop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_close
;
; Close the specified session.
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	Carry clear on success (AX = 0)
;	Carry set on error (eg, invalid SCB #), AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	psp_term
;
DEFPROC	scb_close,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	call	get_scb
 	jc	sud9
	call	scb_endio		; AX = 0
	and	[bx].SCB_STATUS,NOT SCSTAT_PROG
;
; In case another session was waiting for this session to close, call endwait.
;
	mov	di,bx
	mov	dx,ds			; DX:DI = SCB address (the wait ID)
	call	scb_endwait
	clc
sud9:	ret
ENDPROC	scb_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_endio
;
; If the session's input is a character device, read zero bytes from it,
; which tells a pipe that its reader is done, so that the command writing to
; it fails instead of waiting forever for room (eg, in "TYPE FILE | FIND"
; when FIND can't open its file).  And if the session's output is a character
; device, write zero bytes to it, which tells a pipe that its input has ended,
; just as COMMAND does after the first command of a pipeline (otherwise, in
; "TYPE FILE | SORT | MORE", MORE would wait forever).  Other character
; devices ignore both.  Then close the session's system handles.
;
; Since this I/O can switch sessions, psp_term calls this before it frees the
; memory (and stack) of a session's last program; when scb_close calls it
; again, the handles are already closed, so it does nothing.  scb_closeh only
; closes the handles (see scb_load).
;
; Inputs:
;	BX -> SCB
;
; Outputs:
;	AX = 0
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	psp_term, scb_close, scb_load (via scb_closeh)
;
DEFPROC	scb_endio,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	bx
	mov	dx,offset sfb_read
	mov	bl,[bx].SCB_SFHIN
	call	end_io
	pop	bx
	push	bx
	mov	dx,offset sfb_write
	mov	bl,[bx].SCB_SFHOUT
	call	end_io
	pop	bx
	DEFLBL	scb_closeh,near
	mov	cx,5			; close this session's system handles
	push	bx
	lea	si,[bx].SCB_SFHIN
sei1:	mov	bl,SFH_NONE
	xchg	bl,[si]
	call	sfh_close
	inc	si
	loop	sei1
	pop	bx
	xchg	ax,cx			; make sure AX is zero
	ret
ENDPROC	scb_endio

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; end_io
;
; Issue a zero-length read or write to a character device (see scb_close).
;
; Inputs:
;	BL = SFH
;	DX -> sfb_read or sfb_write
;
; Outputs:
;	See sfb_read and sfb_write
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	scb_endio
;
DEFPROC	end_io,DOS
	call	sfb_from_sfh		; BX -> SFB
	jc	ei9
	cmp	[bx].SFB_DRIVE,0	; character device?
	jge	ei9			; no
	sub	cx,cx
	mov	al,IO_RAW
	jmp	dx
ei9:	ret
ENDPROC	end_io

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_end
;
; End the current program in the specified session, by aborting it (see
; scb_abort); the abort takes effect the next time the session leaves DOS,
; so use scb_waitend to wait for it.  With REG_AL = 1, end the session instead:
; psp_term aborts each of its programs in turn, including its last one, which
; an abort otherwise leaves running, and then closes the session.
;
; Inputs:
;	CL = SCB #
;	REG_AL = 0 to end the program, 1 to end the session
;
; Outputs:
;	Carry clear on success
;	Carry set on error (eg, invalid SCB #, or no program in the session)
;
; Modifies:
;	AX, BX
;
; Called by:
;	scb_waitend (via sc9), utl_end
;
DEFPROC	scb_end,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	call	get_lscb
	jc	sc9			; (or no program loaded)
	cmp	byte ptr [bp].REG_AL,1	; end the session?
	jne	sc7			; no
	or	[bx].SCB_STATUS,SCSTAT_KILL
sc7:	call	scb_abort
	clc
sc9:	ret
ENDPROC	scb_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_waitend
;
; Wait for all programs in the specified session to end.
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	Carry clear on success, set on error
;
; Modifies:
;	AX, BX, DX, DI
;
; Called by:
;	utl_waitend
;
DEFPROC	scb_waitend,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	call	get_scb
	jc	sc9
	test	[bx].SCB_STATUS,SCSTAT_LOAD
	jz	sc9
;
; Turn this call into a standard scb_wait call, where the wait ID in DX:DI
; is the target SCB address (instead of the usual driver packet address).
;
	mov	di,bx
	mov	dx,ds
	jmp	scb_wait
ENDPROC	scb_waitend

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_query
;
; Returns info about a session (see utl_qryscb), such as its program's PSP
; and name, and how much memory it's using, so that commands (eg, START)
; don't need the kernel's internal structures.  Unlike get_scb, this accepts
; any SCB in the table, so that a caller can step past unused sessions (no
; program) to the end of the table.
;
; With CL = -1, it fills a SYSINFO structure instead, with facts about the
; system (see dosapi.inc), and returns no registers.
;
; Inputs:
;	CL = SCB #, or -1 for the system
;	REG_AL = 0 for an 8-byte buffer, or 1 for 16 bytes (see utl_qryscb)
;	REG_ES:REG_DI -> buffer (or SYSINFO, if CL is -1)
;
; Outputs:
;	On success, carry clear:
;		REG_AX = PSP of the session's program (zero if none)
;		REG_SI:REG_DX = the session's memory (in bytes)
;		REG_ES:REG_DI buffer: the name of its program (zero-filled
;		if there's none, or it's unknown), and with REG_AL = 1, the
;		name of the BASIC program it's running (zeros if none)
;	On failure, carry set (ie, invalid SCB #)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	utl_qryscb
;
DEFPROC	scb_query,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	inc	cl			; the system (CL = -1)?
	jz	sq2			; yes
	dec	cl
	mov	al,size SCB
	mul	cl
	add	ax,[scb_table]._OFF
	xchg	bx,ax			; BX -> SCB
	mov	ax,ERR_BADSESSION
	cmp	bx,[scb_table]._SEG	; is the SCB # valid?
	cmc
	jc	sq9			; no (carry set, AX = error)
	sub	ax,ax
	test	[bx].SCB_STATUS,SCSTAT_LOAD
	jz	sq1			; no program loaded
	mov	ax,[bx].SCB_PSP
sq1:	push	ax
	mov	dh,[bx].SCB_LDT
	call	mem_session		; its program's name, and its memory
	pop	[bp].REG_AX		; (after mem_session reads REG_AL)
	clc
	ret
;
; Fill the caller's SYSINFO, calling CPU first, since it may change ES.
;
sq2:	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU	; AL = CPU type, AH = CPUF_* flags
	xchg	dx,ax			; DX = same
	les	di,dword ptr [bp].REG_DI; ES:DI -> the caller's SYSINFO
	ASSUME	ES:NOTHING
	mov	ax,[mem_size]
	stosw				; SI_MEMSIZE
	mov	si,offset cfg_counts
	ASSERT	<SI_BUFFERS + 2>,EQ,<SI_FILES>
	ASSERT	<SI_FILES + 2>,EQ,<SI_SESSIONS>
	movsw				; SI_BUFFERS
	movsw				; SI_FILES
	movsw				; SI_SESSIONS
	xchg	ax,dx
	ASSERT	<SI_CPUTYPE + 1>,EQ,<SI_CPUFLAGS>
	stosw				; SI_CPUTYPE and SI_CPUFLAGS
	push	ds
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	mov	al,[HOT_KEY]
	mov	ah,[CDD_UNITS]
	test	ah,ah			; any CD-ROM drives?
	jz	sq2a			; no (AH = 0)
	mov	ah,[FDD_UNITS]		; (including reserved drives A: and B:)
	add	ah,[HDD_UNITS]
	inc	ah			; AH = 1st CD-ROM drive (1 = A:)
sq2a:	pop	ds
	ASSUME	DS:DOS
	stosw				; SI_HOTKEY and the 1st CD-ROM drive
	ASSERT	<SI_HOTKEY + 2>,EQ,<SI_SFBREFS>
	sub	ax,ax
	mov	bx,[sfb_table]._OFF
sq3:	add	al,[bx].SFB_REFS
	adc	ah,0
	add	bx,size SFB
	cmp	bx,[sfb_table]._SEG	; every SFB in the table?
	jb	sq3			; not yet (carry clear when done)
	stosw				; SI_SFBREFS
	mov	ax,size BUFHDR + 512
	stosw				; the size of a buffer
	mov	ax,size SFB
	stosw				; and of an SFB
sq9:	ret
ENDPROC	scb_query

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_yield
;
; Asynchronous interface to decide which session should run next.
;
; There are currently two conditions to consider:
;
;	1) A DOSUTIL YIELD request
;	2) The active session can't continue (eg, psp_term closed it)
;
; In the first case, we want to return if no other SCB is ready; this is
; important when we're called from an interrupt handler.
;
; In the second case, we never return; we will simply switch to the first
; SCB we find whose wait condition is satisfied.
;
; NOTE: DOSUTIL WAIT requests used to be the second case, but scb_wait now
; loops on DOSUTIL YIELD instead, so that it can return the wait's outcome.
;
; It doesn't report a pending ABORT, since it can be called from int_leave,
; whose YIELD would pass carry on to the interrupted code's FLAGS.
;
; Inputs:
;	AX = active SCB when called from DOSUTIL YIELD, zero otherwise
;
; Outputs:
;	Carry clear if it returns
;
; Modifies:
;	BX, DX
;
; Called by:
;	psp_term, scb_switch (via scb_stay), utl_yield
;
DEFPROC	scb_yield,DOS
	mov	bx,ax
	test	ax,ax			; is this yield due to a WAIT?
	jnz	sy1			; no
	mov	bx,[scb_active]		; yes, spin until we find an SCB
;
; Interrupts are enabled between SCBs, but not from testing an SCB until we
; switch to it; otherwise, an interrupt could reschedule in between, and when
; this session resumed, it would switch to the SCB without testing it again
; (eg, after its session had ended).
;
sy1:	sti
	add	bx,size SCB
	cmp	bx,[scb_table]._SEG
	jb	sy2
	mov	bx,[scb_table]._OFF
sy2:	ASSERT	STRUCT,[bx],SCB
	cmp	bx,ax			; have we returned to active SCB?
	je	scb_stay		; yes
	cli
	test	[bx].SCB_STATUS,SCSTAT_START
	jz	sy1			; ignore this SCB, hasn't started
	mov	dx,[bx].SCB_WAITID._OFF
	or	dx,[bx].SCB_WAITID._SEG
	jnz	sy1			; ignore this SCB, it's still waiting
	inc	[scb_locked]
	jz	scb_switch		; we were not already locked, so switch
	test	ax,ax			; yield?
	jz	sy8			; no
	mov	[scb_stoked],offset scb_stoke
sy8:	dec	[scb_locked]
;
; scb_yield and scb_switch both end here when the session (BX) is already the
; active one (here, rather than after scb_switch, so that both can reach it
; with short jumps).
;
	DEFLBL	scb_stay,near
	sti
	ASSERT	NC
	ret
ENDPROC	scb_yield

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_switch
;
; Switch to the specified session.  SCB locking is used to prevent switches
; whenever global data structures are being modified (eg, disk buffers), but
; all per-session data should be stored in the SCB, so that no global state
; needs to be copied in or out.
;
; The kinds of apps we ultimately want to support in BASIC-DOS sessions will
; determine whether we need to adopt additional measures, such as "swapping"
; global (eg, BIOS) data in or out of the SCB.
;
; Our CONSOLE driver is a good example.  It already performs some BIOS updates
; on INT 10h operations, but if that proves to be insufficient, we may need to
; provide session-switch notifications to the drivers, so that they can do
; their own "state swapping" every time we're about to switch to a new session.
;
; The incentives for avoiding that are high, because these switches will become
; very expensive, and IBM PCs are not all that fast.
;
; Inputs:
;	BX -> SCB
;
; Outputs:
;	None (it leaves through dos_leave, unless BX is active)
;
; Modifies:
;	Any (none if BX is active)
;
; Called by:
;	scb_yield
;
DEFPROC	scb_switch,DOS
	cli
	dec	[scb_locked]
	cmp	bx,[scb_active]		; is this SCB already active?
	je	scb_stay		; yes
;
; With an FPU, save the previous session's FPU state and restore this one's
; (see init_fpu), since FPU's functions don't disable interrupts.
;
; We do this on every switch, even if neither session is using the FPU, since
; it costs little (roughly 750 clocks on an 8088, or about 0.3% of its time at
; one switch per tick), and being lazy about it isn't worth the extra code: an
; 8088 has no TS bit to tell us when a session next uses the FPU, and a lock
; (or an open FPU device) would make sessions wait for each other, and wouldn't
; cover programs that use the FPU directly.  If it ever matters, use FSTENV to
; check for an empty FPU stack (which is how FPU's functions always leave it),
; and save and restore only the 14-byte environment when it is.
;
	mov	cx,[fpu_seg]
	jcxz	sw1			; no FPU
	mov	es,cx
	mov	di,[scb_active]
	mov	al,FPU_STATE
	mul	[di].SCB_NUM
	xchg	di,ax			; ES:DI -> previous session's FPU state
	fsave	es:[di]
	mov	al,FPU_STATE
	mul	[bx].SCB_NUM
	xchg	di,ax			; ES:DI -> this session's FPU state
	frstor	es:[di]
sw1:	cmp	[prog_user],0		; ring 3 programs?
	je	sw2			; no
	call	r3_setldt		; this session's LDT
	call	r3_sp0			; and its ring 0 stack
sw2:	mov	ax,bx
	xchg	bx,[scb_active]		; BX -> previous SCB
	ASSERT	STRUCT,[bx],SCB
	add	sp,2			; toss 1 near-call return address
	mov	[bx].SCB_STACK._SEG,ss
	mov	[bx].SCB_STACK._OFF,sp
	xchg	bx,ax			; BX -> current SCB, AX -> previous SCB
	ASSERT	STRUCT,[bx],SCB
	mov	ss,[bx].SCB_STACK._SEG
	mov	sp,[bx].SCB_STACK._OFF
	ASSERT	NC
	jmp	dos_leave		; we let dos_leave turn interrupts on
ENDPROC	scb_switch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_wait
;
; Synchronous interface to mark current SCB as waiting for the specified ID.
;
; All waits are interruptible: an ABORT (CTRL-ALT-DEL) or CTRLC signal ends
; the wait early (see scb_intwait), in which case we return carry set, and the
; caller (typically a driver) must clean up whatever it was waiting on (eg,
; remove its request packet from any list that its interrupt handler uses).
;
; Rather than switching directly to another session (which would resume this
; session with the stack frame of whatever call switched it out, which isn't
; necessarily this one), we loop on DOSUTIL YIELD until the wait ID has been
; cleared, and then check whether an ABORT or CTRLC signal is pending.
;
; Since neither signal can be cleared while we're waiting (ABORT is processed
; only when SCB_INDOS returns to zero, and CTRLC only when this session calls
; msc_sigctrlc), a pending signal means the wait was either interrupted or will
; be shortly; in the latter case, the wait may also have ended normally, so a
; caller that waits on a request packet must treat a packet that's no longer
; waiting as satisfied (see remove_packet in the drivers).
;
; Inputs:
;	DX:DI == wait ID
;
; Outputs:
;	Carry clear if the wait ended normally (ie, via scb_endwait);
;	carry set if the wait failed or was interrupted (eg, ABORT or CTRLC)
;
; Modifies:
;	AX, BX
;
; Called by:
;	int_util, scb_waitend, sel_wait, utl_wait
;
DEFPROC	scb_wait,DOS
	cli
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	ASSERT	Z,<cmp [bx].SCB_WAITID._SEG,0>
	test	[bx].SCB_STATUS,SCSTAT_ABORT
	jnz	swt8			; fail the wait if ABORT is set
	cmp	[bx].SCB_CTRLC_ACT,0	; or if CTRLC is pending
	jne	swt8
	mov	[bx].SCB_WAITID._OFF,di
	mov	[bx].SCB_WAITID._SEG,dx
swt1:	sti
	DOSUTIL	YIELD			; let other sessions run
	cli
	mov	ax,[bx].SCB_WAITID._OFF
	or	ax,[bx].SCB_WAITID._SEG	; has the wait ended yet?
	jnz	swt1			; no
	test	[bx].SCB_STATUS,SCSTAT_ABORT
	jnz	swt8			; the wait was interrupted by ABORT
	cmp	[bx].SCB_CTRLC_ACT,0	; or by CTRLC?
	je	swt9			; no (carry clear)
swt8:	stc
swt9:	sti
	ret
ENDPROC	scb_wait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_endwait
;
; Asynchronous interface to examine all SCBs for the specified ID and clear it.
;
; Inputs:
;	DX:DI == wait ID
;
; Outputs:
;	Carry clear if found, set if not
;
; Modifies:
;	BX
;
; Called by:
;	int_util, scb_close, utl_endwait
;
DEFPROC	scb_endwait,DOS
	cli
	mov	bx,[scb_table]._OFF
se1:	ASSERT	STRUCT,[bx],SCB
	cmp	[bx].SCB_WAITID._OFF,di
	jne	se2
	cmp	[bx].SCB_WAITID._SEG,dx
	jne	se2
	mov	[bx].SCB_WAITID._OFF,0
	mov	[bx].SCB_WAITID._SEG,0
	jmp	short se9
se2:	add	bx,size SCB
	cmp	bx,[scb_table]._SEG
	cmc
	jnc	se1
se9:	sti
	ret
ENDPROC	scb_endwait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_abort
;
; Sets the SCB's ABORT bit and interrupts any WAIT condition.  Called on ABORT
; "hot key" notifications.
;
; Inputs:
;	BX -> SCB
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	psp_term, scb_end, utl_hotkey
;
DEFPROC	scb_abort,DOS
	pushf
	cli
	or	[bx].SCB_STATUS,SCSTAT_ABORT
	mov	[bx].SCB_ABTYPE,EXTYPE_ABORT
	call	scb_intwait
	popf
	ret
ENDPROC	scb_abort

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; scb_intwait
;
; Interrupts the SCB's WAIT condition, if any, by clearing its wait ID.  Called
; on ABORT and CTRLC "hot key" notifications, after the SCB has been marked with
; the pending signal, which is how scb_wait knows to return carry set.
;
; Inputs:
;	BX -> SCB
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	scb_abort, utl_hotkey
;
DEFPROC	scb_intwait,DOS
;
; We may be called with interrupts enabled (eg, from utl_hotkey), so an
; interrupt could arrive between the two stores below.  We zero the SEG word
; first because no valid wait ID has a zero segment (and a zero SEG is how
; scb_wait determines that a session isn't waiting), so the intermediate ID
; (0:OFF) can never match an ENDWAIT for this or any other session's wait.
; Zeroing OFF first would leave SEG:0, which is the form of a pipe's wait ID.
;
	mov	[bx].SCB_WAITID._SEG,0
	mov	[bx].SCB_WAITID._OFF,0
	ret
ENDPROC	scb_intwait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_lscb
;
; Returns the specified SCB if it has a program loaded.
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	On success, carry clear, BX -> SCB
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, BX
;
; Called by:
;	scb_end, scb_start
;
DEFPROC	get_lscb,DOS
	call	get_scb
	jc	gs9
	test	[bx].SCB_STATUS,SCSTAT_LOAD
	jz	gs8
	ret
ENDPROC	get_lscb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_scb
;
; Returns the specified SCB.
;
; Inputs:
;	CL = SCB # (-1 for first free SCB)
;
; Outputs:
;	On success, carry clear, BX -> SCB
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, BX
;
; Called by:
;	get_lscb, psp_term, scb_close, scb_lock, scb_waitend, ses_con
;
DEFPROC	get_scb,DOS
	cmp	cl,-1
	je	get_free_scb
	mov	al,size SCB
	mul	cl
	add	ax,[scb_table]._OFF
	cmp	ax,[scb_table]._SEG
	jae	gs8
	xchg	bx,ax
	test	[bx].SCB_STATUS,SCSTAT_INIT
	jnz	gs9
gs8:	mov	ax,ERR_BADSESSION
	stc
gs9:	ret
ENDPROC	get_scb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_free_scb
;
; Returns the first free (unloaded) SCB.
;
; Inputs:
;	None
;
; Outputs:
;	On success, carry clear, BX -> SCB
;	On failure, carry set (SCB unavailable), AX = ERR_NOSESSION
;
; Modifies:
;	BX
;
; Called by:
;	get_scb
;
DEFPROC	get_free_scb,DOS
	mov	bx,[scb_table]._OFF
fs1:	test	[bx].SCB_STATUS,SCSTAT_LOAD
	jz	fs9
	add	bx,size SCB
	cmp	bx,[scb_table]._SEG
	jb	fs1
	mov	ax,ERR_NOSESSION
	stc
fs9:	ret
ENDPROC	get_free_scb

DOS	ends

	end
