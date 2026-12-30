;
; BASIC-DOS Utility Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dos.inc

DOS	segment word public 'CODE'

	EXTNEAR	<chk_devname,dev_request>
	EXTNEAR	<scb_load,scb_start,scb_stop,scb_end,scb_waitend,scb_abort>
	EXTNEAR	<scb_yield,scb_release,scb_wait,scb_endwait,scb_intwait>
	EXTNEAR	<scb_query,mem_query,mem_pmode,msc_getdate,msc_gettime>
	EXTNEAR	<psp_termcode,item_query>
	EXTNEAR	<add_date,read_line,flush_buffers,get_ticks>

	EXTBYTE	<scb_locked>
	EXTWORD	<scb_active>
	EXTLONG	<scb_table,clk_ptr,ivt_brk,dev_head>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_getdev (AH = 10h)
;
; Returns the DDH (Device Driver Header) in ES:DI for device name at DS:DX.
;
; Inputs:
;	DS:DX -> device name
;
; Outputs:
;	ES:DI -> DDH if success; carry set if not found
;
; Modifies:
;	CX, DX, DI, ES (ie, whatever chk_devname modifies)
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_getdev,DOS
	sti
	mov	ds,[bp].REG_DS
	ASSUME	DS:NOTHING
	and	[bp].REG_FL,NOT FL_CARRY
	mov	si,dx
	mov	ah,0			; the name isn't an FCB (see chk_devname)
	call	chk_devname		; DS:SI -> device name
	jc	gd9
	add	cx,1			; carry set if CX is -1 (ie, the session
	jc	gd9			; has no such device; see chk_devname)
	mov	[bp].REG_DI,di
	mov	[bp].REG_ES,es
gd9:	ret
ENDPROC	utl_getdev

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_getcsn (AH = 11h)
;
; Returns the current session #.
;
; Inputs:
;	None
;
; Outputs:
;	REG_CL = current session #, carry clear
;
; Modifies:
;	AX, BX
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_getcsn,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	mov	bx,[scb_active]
	mov	al,[bx].SCB_NUM
	mov	[bp].REG_CL,al
	ret
ENDPROC	utl_getcsn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_load (AH = 13h)
;
; Loads a program into a session (see scb_load).
;
; Inputs:
;	REG_ES:REG_BX -> SPB (Session Parameter Block)
;
; Outputs:
;	Carry clear if successful
;	Carry set if error, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, DI, DS, ES
;
; Called by:
;	r3_uload, UTILTBL
;
DEFPROC	utl_load,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	jmp	scb_load
ENDPROC	utl_load

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_start (AH = 14h)
;
; "Start" the specified session.  Currently, all this does is mark the session
; startable; actual starting will handled by scb_switch.
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	Carry clear if successful, BX -> SCB
;	Carry set if error (eg, invalid SCB #)
;
; Modifies:
;	AX, BX
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_start,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
 	jmp	scb_start
ENDPROC	utl_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_stop (AH = 15h)
;
; "Stop" the specified session.
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	Carry clear if successful
;	Carry set if error (eg, invalid SCB #)
;
; Modifies:
;	None
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_stop,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	jmp	scb_stop
ENDPROC	utl_stop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_end (AH = 16h)
;
; End the current program in the specified session, or the session itself.
;
; Inputs:
;	CL = SCB #
;	REG_AL = 0 to end the program, 1 to end the session (see scb_end)
;
; Outputs:
;	Carry clear if successful
;	Carry set if error (eg, invalid SCB #)
;
; Modifies:
;	AX, BX
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_end,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	jmp	scb_end
ENDPROC	utl_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_waitend (AH = 17h)
;
; Wait for all programs in the specified session to end.
;
; Inputs:
;	CL = SCB #
;
; Outputs:
;	Carry clear if successful
;	Carry set if error (eg, invalid SCB #)
;
; Modifies:
;	AX, BX, DX, DI
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_waitend,DOS
	and	[bp].REG_FL,NOT FL_CARRY
	jmp	scb_waitend
ENDPROC	utl_waitend

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_yield (AH = 18h)
;
; Asynchronous interface to decide which SCB should run next.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_yield,DOS
	sti
	mov	ax,[scb_active]
	jmp	scb_yield
ENDPROC	utl_yield

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_sleep (AH = 19h)
;
; Waits for the specified number of milliseconds (with the CLOCK driver's
; IOCTL_WAIT).
;
; Inputs:
;	REG_CX:REG_DX = # of milliseconds to sleep
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_sleep,DOS
	sti				; CX:DX = # ms
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_WAIT
	les	di,[clk_ptr]
	mov	bx,dx			; BX = REG_DX, CX = REG_CX
	jmp	dev_request		; call the driver
ENDPROC	utl_sleep

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_sound (AH = 26h)
;
; Starts a sound that the CLOCK driver turns off after the specified number
; of ticks (see IOCTL_SOUND); unlike utl_sleep, this returns immediately.
; The request's context is the session's console, which owns the sound, so
; that the console driver can stop it when the console closes, and only it
; can turn the sound off, unless REG_AL is 1 (eg, for MODE SOUND OFF), whose
; context is -1 (any).
;
; Inputs:
;	REG_AL = 0, or 1 to turn off any session's sound
;	REG_CX = # of ticks
;	REG_DX = PIT divisor for the frequency (0 to turn the sound off)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_sound,DOS
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_SOUND
	les	di,[clk_ptr]
	mov	bx,[scb_active]
	mov	bx,[bx].SCB_CONTEXT
	cmp	byte ptr [bp].REG_AL,1	; turn off any session's sound?
	jne	us1			; no
	mov	bx,-1			; yes, so the context is -1 (any)
us1:	xchg	bx,dx			; BX = REG_DX, DX = context, CX = REG_CX
	jmp	dev_request		; call the driver
ENDPROC	utl_sound

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_wait (AH = 1Ah)
;
; Synchronous interface to mark current SCB as waiting for the specified ID.
;
; Inputs:
;	REG_DX:REG_DI == wait ID
;
; Outputs:
;	Carry clear UNLESS the wait was interrupted (eg, by ABORT or CTRLC);
;	if interrupted, the caller must clean up whatever it was waiting on
;
; Modifies:
;	AX, BX
;
; Called by:
;	r3_ulock, UTILTBL
;
DEFPROC	utl_wait,DOS
	and	[bp].REG_FL,NOT FL_CARRY
	jmp	scb_wait
ENDPROC	utl_wait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_endwait (AH = 1Bh)
;
; Asynchronous interface to examine all SCBs for the specified ID and clear it.
;
; Inputs:
;	REG_DX:REG_DI == wait ID
;
; Outputs:
;	Carry clear if found, set if not
;
; Modifies:
;	BX
;
; Called by:
;	r3_ulock, UTILTBL
;
DEFPROC	utl_endwait,DOS
	and	[bp].REG_FL,NOT FL_CARRY
	jmp	scb_endwait
ENDPROC	utl_endwait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_hotkey (AH = 1Ch)
;
; Delivers a hotkey (CTRLC, CTRLP, or CTRLD) to every started session whose
; CONSOLE context matches (for its scb_hotkey entry, see Notes).
;
; CTRL-BREAK (char code zero) is a CTRLD (ABORT), unless a program has hooked
; INT 1Bh (ie, the vector no longer has its value at the end of sysinit; see
; ivt_brk), in which case the program handles it, since the BIOS's INT 09h
; has already called its INT 1Bh handler, as on PC DOS.  Because the vector
; is shared, that's true for every session's CTRL-BREAK until the program
; ends (or restores the vector).
;
; Inputs:
;	REG_CX = CONSOLE context
;	REG_DL = char code, REG_DH = scan code
;
; Outputs:
;	Carry clear if successful, set if unprocessed (including a CTRL-BREAK
;	that a program's INT 1Bh handles)
;
; Modifies:
;	AX, BX, CX, DX
;
; Notes:
;	scb_hotkey is a REG_FRAME-free entry point (see int_util), which
;	takes its inputs in CX and DX instead of REG_CX and REG_DX.
;
; Called by:
;	int_util (via scb_hotkey), r3_ulock, UTILTBL
;
DEFPROC	utl_hotkey,DOS
	and	[bp].REG_FL,NOT FL_CARRY
	DEFLBL	scb_hotkey,near
	sti
	xchg	ax,dx			; AL = char, AH = scan code
	test	al,al			; CTRL-BREAK?
	jnz	hk0			; no
	push	cx
	mov	al,INT_BREAK
	call	far ptr DDINT_GETVEC	; DX:CX = vector 1Bh
	sub	cx,[ivt_brk]._OFF
	sub	dx,[ivt_brk]._SEG
	or	cx,dx			; is it still the saved vector?
	pop	cx
	stc
	jnz	hk9			; no, so a program handles it
	mov	al,CHR_CTRLD		; yes, so it's an ABORT
;
; Find all SCBs with a matching context; all matching SCBs are presumed
; running inside the console that currently has focus.
;
; TODO: Decide if we need to deliver hotkey signals with greater precision
; (ie, to exactly one SCB), and if so, which SCB that should be.
;
hk0:	sub	dx,dx			; DX = matching SCB count
	mov	bx,[scb_table]._OFF
hk1:	test	[bx].SCB_STATUS,SCSTAT_START
	jz	hk8			; unstarted sessions are ignored
	cmp	[bx].SCB_CONTEXT,cx
	jne	hk8
	inc	dx			; match
hk2:	cmp	al,CHR_CTRLC
	jne	hk3
	or	[bx].SCB_CTRLC_ACT,1
;
; If the session is waiting (eg, on a pipe), interrupt the wait, so that the
; session can notice the CTRLC; scb_wait will also fail any new waits until
; the CTRLC has been processed.
;
	call	scb_intwait
hk3:	cmp	al,CHR_CTRLP
	jne	hk4
	xor	[bx].SCB_CTRLP_ACT,1
hk4:	cmp	al,CHR_CTRLD
	jne	hk8
	call	scb_abort
hk8:	add	bx,size SCB		; advance to the next SCB
	cmp	bx,[scb_table]._SEG
	jb	hk1
	cmp	dx,1			; set carry if DX is zero (no SCBs)
hk9:	ret
ENDPROC	utl_hotkey

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_lock (AH = 1Dh)
;
; Asynchronous interface to lock the current SCB
;
; Inputs:
;	None
;
; Outputs:
;	REG_AX = CONSOLE context for the active SCB, zero if none (yet)
;
; Modifies:
;	AX, BX
;
; Called by:
;	r3_ulock, UTILTBL
;
DEFPROC	utl_lock,DOS
	LOCK_SCB
	mov	bx,[scb_active]
	mov	ax,[bx].SCB_CONTEXT
	mov	[bp].REG_AX,ax
	ret
ENDPROC	utl_lock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_unlock (AH = 1Eh)
;
; Asynchronous interface to unlock the current SCB
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	r3_ulock, UTILTBL
;
DEFPROC	utl_unlock,DOS
	UNLOCK_SCB_RET
ENDPROC	utl_unlock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_qrymem (AH = 1Fh)
;
; Query info about memory blocks.
;
; Inputs:
;	REG_CX = memory block # (0-based)
;	REG_DL = memory block type (0 for any, 1 for free, 2 for used), or 4
;	to copy the block's PMB to REG_ES:REG_DI (see mem_query)
;
; Outputs:
;	On success, carry clear:
;		REG_BX = segment
;		REG_AX = owner ID (eg, PSP)
;		REG_SI:REG_DX = size (in bytes)
;		REG_ES:REG_DI -> name of process or type, if any
;	On failure, carry set (ie, no more blocks of the requested type)
;
; Modifies:
;	AX, BX, CX, DS, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_qrymem,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	jmp	mem_query
ENDPROC	utl_qrymem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_qryscb (AH = 12h)
;
; Query info about a session (see scb_query), one of its programs, an open
; file, or a library (see item_query and multi.asm).
;
; Inputs:
;	REG_AL = 0 for an 8-byte buffer, or 1 for a 16-byte buffer
;	REG_CL = session (SCB) #
;	REG_ES:REG_DI -> buffer
;
;	With REG_AL = 2, REG_CH is the number of one of the session's programs
;	(0 for the one that's running, 1 for the one that ran it, and so on),
;	and the buffer is a PROGINFO
;
;	With REG_AL = 3 or 4, REG_CL is the number of a file (SFH) or library
;	instead, and the buffer is a FILEINFO or an NEMOD (NM_SIZE bytes);
;	with REG_AL = 5 or 6, it's the number of a driver or drive, and the
;	buffer gets the driver's name (see item_query)
;
;	With REG_CL = -1, REG_AL isn't used, and the buffer is a SYSINFO
;
; Outputs:
;	On success, carry clear:
;		REG_AX = PSP of the session's program (zero if none)
;		REG_SI:REG_DX = the session's memory (in bytes)
;		REG_ES:REG_DI buffer filled with the name of the session's
;		program (zeros if none, or unknown), which can't be found
;		through its PSP: the PSP may be in another session's LDT;
;		with REG_AL = 1, followed by the name of the BAS or BAT file
;		it's running (zeros if none), which COMMAND.COM records in
;		its PSP_FCB1 while PSP_BASIC is set
;		REG_BX, with REG_AL = 1, = the number (from 1) of the session
;		whose console it uses (its own, unless it's a session, like a
;		pipeline's, that uses the one its parent does), and
;		REG_CH = nonzero if the session is waiting (1 if it can't
;		change its console's mode until another session's program
;		gives up the screen, or 0FFh, eg, for a key, or for time to
;		pass), or zero if it can run; or with
;		REG_AL = 2, the program's ID (see NM_USERS), or zero if the
;		session has no such program
;	On failure, carry set (ie, invalid session, file, or library #)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_qryscb,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	jmp	item_query
	DEFLBL	qry_ses,near		; (see set_fault)
	jmp	scb_query
ENDPROC	utl_qryscb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_term (AH = 20h)
;
; Ends the current program with the exit code and type (see psp_termcode).
;
; Inputs:
;	REG_DL = exit code
;	REG_DH = exit type
;
; Outputs:
;	None
;
; Modifies:
;	Any (it doesn't return)
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_term,DOS
	xchg	ax,dx			; AL = exit code, AH = exit type
	jmp	psp_termcode
ENDPROC	utl_term

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_restart (AH = 21h)
;
; Any modified disk buffers are written before restarting, and then every
; driver is sent DDC_SHUTDOWN (with no context), so that it can finish what
; it's doing: the COM driver returns only after sending the output it has
; buffered (eg, the CR and LF after EXIT /R's "Y"), and a driver with nothing
; to do simply fails the request, which isn't a critical error, even from a
; block driver (see dev_request, which gives one the BPB of the drive in AL).
;
; RESET_FLAG is set so that the ROM performs a warm boot, as it does for
; CTRL-ALT-DEL (which BASIC-DOS otherwise keeps for itself).  In protected
; mode, we can't jump to the ROM's reset vector (FFFFh isn't a selector), so
; we have the 8042 pulse the reset line instead, as CPU does to leave
; protected mode.  CPU clears the CMOS shutdown code afterward, so the ROM
; restarts normally.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_restart,DOS
	mov	al,-1
	call	flush_buffers		; write all modified buffers
	les	di,[dev_head]		; ES:DI -> 1st driver
ur1:	cmp	di,-1			; end of the list?
	je	ur2			; yes
	mov	ax,DDC_SHUTDOWN SHL 8	; (AL = 0, a drive that always exists)
	cwd				; (no context)
	call	dev_request
	les	di,es:[di]		; on to the next one
	jmp	ur1
ur2:	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	mov	[RESET_FLAG],RESET_WARM
	ASSUME	ES:NOTHING
	call	mem_pmode		; protected mode?
	cli
	jnc	ur8			; no
ur3:	in	al,64h
	test	al,02h			; is the 8042's input buffer full?
	jnz	ur3			; yes
	mov	al,0FEh			; 8042 command: pulse reset
	out	64h,al
	jmp	$
ur8:	db	OP_JMPF
	dw	00000h,0FFFFh
ENDPROC	utl_restart

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_getdate (AH = 22h)
;
; Identical to msc_getdate, but also returns the "packed" date in AX
; and does not modify carry; or with REG_AL = 1, returns whether the date
; came from a real-time clock instead (see IOCTL_CLOCK).
;
; Inputs:
;	REG_AL = 0 for the date, or 1 for its source
;
; Outputs:
;	REG_AX = date in "packed" format:
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
;	 Y  Y  Y  Y  Y  Y  Y  M  M  M  M  D  D  D  D  D
;	15 14 13 12 11 10 09 08 07 06 05 04 03 02 01 00
;
;	where Y = year-1980 (0-119), M = month (1-12), and D = day (1-31)
;
;	REG_CX = year (1980-2099)
;	REG_DH = month (1-12)
;	REG_DL = day (1-31)
;	REG_AL = day of week (0-6 for Sun-Sat)
;
;	or with REG_AL = 1, REG_AX = 1 if the date came from a real-time clock,
;	or 0 if not (eg, on a PC or XT)
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_getdate,DOS
	sti
	cmp	byte ptr [bp].REG_AL,1	; the date's source instead?
	jne	gdt1			; no
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_CLOCK
	les	di,[clk_ptr]
	call	dev_request		; DX = 1 if from a real-time clock
	xchg	ax,dx
	jmp	short gdt2
gdt1:	call	msc_getdate
gdt2:	mov	[bp].REG_AX,ax
	clc
	ret
ENDPROC	utl_getdate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_gettime (AH = 23h)
;
; Identical to msc_gettime, but also returns the "packed" time in AX
; and does not modify carry; or with REG_AL = 1, returns the BIOS tick
; count instead (see get_ticks).
;
; Inputs:
;	REG_AL = 0 for the time, or 1 for the BIOS tick count
;
; Outputs:
;	REG_AX = time in "packed" format:
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
;	 H  H  H  H  H  M  M  M  M  M  M  S  S  S  S  S
;	15 14 13 12 11 10 09 08 07 06 05 04 03 02 01 00
;
;	where H = hours, M = minutes, and S = seconds / 2 (0-29)
;
;	REG_CH = hours (0-23)
;	REG_CL = minutes (0-59)
;	REG_DH = seconds (0-59)
;	REG_DL = hundredths
;
;	or with REG_AL = 1, REG_DX:REG_AX = BIOS tick count
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_gettime,DOS
	sti
	cmp	byte ptr [bp].REG_AL,1; the BIOS tick count instead?
	jne	gt1			; no
	jmp	get_ticks
gt1:	call	msc_gettime
	jmp	gdt2			; return AX (see utl_getdate)
ENDPROC	utl_gettime

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_incdate (AH = 24h)
;
; Advances a date by one day (see add_date).
;
; Inputs:
;	REG_CX = year (1980-2099)
;	REG_DH = month
;	REG_DL = day
;
; Outputs:
;	Date value(s) advanced by 1 day.
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_incdate,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	mov	ax,1			; add 1 day to the date values
	call	add_date
	mov	[bp].REG_CX,cx		; update all the inputs
	mov	[bp].REG_DX,dx		; since any or all may have changed
	ret
ENDPROC	utl_incdate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_editln (AH = 25h)
;
; Similar to DOS function tty_input (REG_AH = 0Ah), with options to return
; editing notifications for selected keys (eg, UP and DOWN keys), and to
; display the buffer's existing characters for editing.
;
; Inputs:
;	REG_AL = editing options (see read_line)
;	REG_DS:REG_DX -> INPBUF with INP_MAX preset to max chars
;
; Outputs:
;	AX = last editing action (unchanged for RETURN)
;	Characters are stored in INPBUF.INP_DATA (including the CHR_RETURN);
;	INP_CNT is set to the number of characters (excluding the CHR_RETURN);
;	for an editing notification, the line has been erased (except for
;	TAB; see read_line), and INP_CNT is the number of characters it had
;	(with no CHR_RETURN)
;
; Modifies:
;	Any
;
; Called by:
;	UTILTBL
;
DEFPROC	utl_editln,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	mov	al,[bp].REG_AL
	mov	[bp].TMP_AH,al		; TMP_AH = editing options
	jmp	read_line
ENDPROC	utl_editln

DOS	ends

	end
