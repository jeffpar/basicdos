;
; BASIC-DOS Miscellaneous Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFUNC equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc
	include	cpu.inc
	include	version.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTNEAR	<dos_check,dos_restart,dev_request,write_handle>
	EXTNEAR	<sfb_get,flush_console,err_jump,get_psp,mem_alias>
	EXTNEAR	<r3_ctrlc,r3_cbabort,r3_getvec,r3_setvec>
	EXTNEAR	<psp_setsigs>
	EXTBYTE	<err_active,prog_user,def_drive>
	EXTWORD	<r3_cbsp>
	EXTLONG	<err_stack>
	EXTSTR	<STR_CTRLC>

	EXTWORD	<mcb_head>
	EXTLONG	<clk_ptr>
	EXTWORD	<scb_active>

	EXTBYTE	<MONTH_DAYS>
	EXTWORD	<MONTHS,DAYS>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_setvec (REG_AH = 25h)
;
; Sets an interrupt vector: vectors that the SCB shadows (INT 22h through INT
; 24h) are set in the active SCB, and the rest in the IVT (DDINT_SETVEC).
;
; Inputs:
;	REG_AL = vector #
;	REG_DS:REG_DX = address for vector
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, DI
;
; Notes:
; 	Too bad this function wasn't defined to also return the original vector.
;
;	Vectors ERR_VECTORS (80h) and up can't be set: in real mode, their
;	half of the vector table is the hard error stack (see ERR_STACK_TOP).
;
;	A program's handler is often in the block that DS addresses (eg, a
;	COM program's PSP block), but in protected mode, DS is the block's data
;	selector, which can't be executed, so the vector gets the block's code
;	alias instead (see mem_alias), which in real mode is the same segment.
;
; Called by:
;	FUNCTBL
;
DEFPROC	msc_setvec,DOS
;
; Ignore vectors that the hard error stack replaced (see ERR_STACK_TOP).
;
	cmp	al,ERR_VECTORS
	jae	msv9
	mov	cx,[bp].REG_DX
	mov	dx,[bp].REG_DS		; DX:CX = new vector
	push	ax
	call	get_psp			; AX = current PSP (ZF set if none)
	jz	msv0
	cmp	ax,dx			; is DS the program's PSP block?
	jne	msv0			; no
	call	mem_alias		; AX = its code alias
	jc	msv0
	xchg	dx,ax			; DX:CX = new vector
msv0:	pop	ax
	push	ax
	call	get_vecoff		; AX = vector offset
	xchg	di,ax			; DI -> vector, if it's in the SCB
	pop	ax
	jnc	msv1
	cmp	[prog_user],0		; ring 3 programs?
	je	msv0a			; no
	test	byte ptr [bp].REG_CS,3	; and a ring 3 caller?
	jz	msv0a			; no
	jmp	r3_setvec		; yes (see RVEC)
msv0a:	call	far ptr DDINT_SETVEC	; it's in the IVT
	jmp	short msv9
msv1:	cli
	mov	[di]._OFF,cx
	mov	[di]._SEG,dx
	sti
msv9:	clc
	ret
ENDPROC	msc_setvec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_getdate (REG_AH = 2Ah)
;
; Gets the date from the CLOCK driver (IOCTL_GETDATE).
;
; Inputs:
;	None
;
; Outputs:
;	AX = date in "packed" format
;	REG_CX = year (1980-2099)
;	REG_DH = month (1-12)
;	REG_DL = day (1-31)
;	REG_AL = day of week (0-6 for Sun-Sat)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	FUNCTBL, utl_getdate
;
DEFPROC	msc_getdate,DOS
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_GETDATE
	les	di,[clk_ptr]
	call	dev_request		; call the driver
;
; The GETDATE request returns DX with the date in "packed" format:
;
;	 Y  Y  Y  Y  Y  Y  Y  M  M  M  M  D  D  D  D  D
;	15 14 13 12 11 10 09 08 07 06 05 04 03 02 01 00
;
; where Y = year-1980 (0-119), m = month (1-12), and D = day (1-31)
;
	mov	ax,dx
	call	day_of_week		; AX = day of week (0-6)
	mov	[bp].REG_AL,al
	mov	ax,dx
	mov	cl,9
	shr	ax,cl
	add	ax,1980			; AX = year
	mov	[bp].REG_CX,ax
	mov	ax,dx
	mov	cl,5
	shr	ax,cl
	and	al,0Fh			; AL = month
	mov	[bp].REG_DH,al
	mov	ax,dx			; AX = "packed" date
	and	dl,1Fh			; DL = day
	mov	[bp].REG_DL,dl
	ret
ENDPROC	msc_getdate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_setdate (REG_AH = 2Bh)
;
; Sets the date with the CLOCK driver (IOCTL_SETDATE), if it's valid.
;
; Inputs:
;	REG_CX = year (1980-2099)
;	REG_DH = month (1-12)
;	REG_DL = day (1-31)
;
; Outputs:
;	REG_AL = 0 if date valid, 0FFh if invalid
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	msc_setdate,DOS
	mov	byte ptr [bp].REG_AL,-1
	sub	cx,1980			; CL = year (0-127)
	jb	msd9
	cmp	cx,120			; original year <= 2099?
	jae	msd9			; no

	mov	bl,dh
	mov	bh,0
	dec	bx
	cmp	bl,12
	jae	msd9

	cmp	dl,1
	jb	msd9
	cmp	dl,MONTH_DAYS[bx]	; day within the ordinary month's length?
	jbe	msd1			; yes
;
; As in add_date, if the month index is 1 (Feb) and the year is a leap year,
; then recheck the extra day.  As noted in day_of_week, the leap year check
; is simplified by our limited year range (1980-2099).
;
	cmp	bl,1			; Feb?
	jne	msd9			; no
	test	cl,3			; leap year?
	jnz	msd9			; no
	cmp	dl,29			; day within the longer month?
	ja	msd9			; no

msd1:	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_SETDATE
	les	di,[clk_ptr]
	mov	bx,dx			; BX = REG_DX, CX = REG_CX
	call	dev_request		; call the driver
	mov	byte ptr [bp].REG_AL,0
msd9:	clc				; carry is not used for this call
	ret
ENDPROC	msc_setdate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_gettime (REG_AH = 2Ch)
;
; Gets the time from the CLOCK driver (IOCTL_GETTIME).
;
; Inputs:
;	None
;
; Outputs:
;	AX = time in "packed" format
;	REG_CH = hours (0-23)
;	REG_CL = minutes (0-59)
;	REG_DH = seconds (0-59)
;	REG_DL = hundredths
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	FUNCTBL, utl_gettime
;
DEFPROC	msc_gettime,DOS
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_GETTIME
	les	di,[clk_ptr]
	call	dev_request		; call the driver
;
; The GETTIME request returns DX with the time in "packed" format:
;
;	 H  H  H  H  H  M  M  M  M  M  M  S  S  S  S  S
;	15 14 13 12 11 10 09 08 07 06 05 04 03 02 01 00
;
; where H = hours (0-23), m = minutes (0-59), and S = seconds / 2 (0-29);
; additionally, AX contains hundredths (< 200), which the driver returns as
; the request's byte count.
;
	mov	bx,dx
	mov	cl,11
	shr	bx,cl
	mov	[bp].REG_CH,bl		; BL = hours
	mov	bx,dx
	mov	cl,5
	shr	bx,cl
	and	bl,3Fh
	mov	[bp].REG_CL,bl		; BL = minutes
	xchg	ax,dx			; AX = "packed" time
	mov	dh,al
	and	dh,1Fh			; DH = seconds / 2
	cmp	dl,100			; hundredths >= 100?
	jb	mgt9			; no (carry set)
	sub	dl,100			; yes (carry clear, since DL < 200)
mgt9:	cmc				; carry is the odd second, if any
	rcl	dh,1			; DH = seconds (and carry is clear)
	mov	[bp].REG_DH,dh
	mov	[bp].REG_DL,dl		; DL = hundredths
	ret
ENDPROC	msc_gettime

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_ticks
;
; utl_gettime comes here when REG_AL is 1, for the BIOS tick count, which a
; program can't always read for itself (a ring 3 program can't address the
; BIOS segment; see r3supp.asm).
;
; Inputs:
;	None
;
; Outputs:
;	REG_DX:REG_AX = BIOS tick count
;
; Modifies:
;	AX, DX, ES
;
; Called by:
;	utl_gettime
;
DEFPROC	get_ticks,DOS
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	cli
	mov	ax,[TIMER_LOW]
	mov	dx,[TIMER_HIGH]
	sti
	ASSUME	ES:NOTHING
	mov	[bp].REG_AX,ax
	mov	[bp].REG_DX,dx
	clc
	ret
ENDPROC	get_ticks

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_settime (REG_AH = 2Dh)
;
; Sets the time with the CLOCK driver (IOCTL_SETTIME), if it's valid.
;
; Inputs:
;	REG_CH = hours (0-23)
;	REG_CL = minutes (0-59)
;	REG_DH = seconds (0-59)
;	REG_DL = hundredths
;
; Outputs:
;	REG_AL = 0 if time valid, 0FFh if invalid
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	msc_settime,DOS
	mov	byte ptr [bp].REG_AL,-1
	cmp	ch,24
	jae	mst9
	cmp	cl,60
	jae	mst9
	cmp	dh,60
	jae	mst9
	cmp	dl,100
	jae	mst9
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_SETTIME
	les	di,[clk_ptr]
	mov	bx,dx			; BX = REG_DX, CX = REG_CX
	call	dev_request		; call the driver
	mov	byte ptr [bp].REG_AL,0
mst9:	ret
ENDPROC	msc_settime

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_getver (REG_AH = 30h)
;
; Returns the BASIC-DOS version (or the version that the caller compares
; against; see below).
;
; Inputs:
;	None
;
; Outputs:
;	REG_AL = major version #
;	REG_AH = minor version #
;	REG_BX = SIG_BASICDOS
;	REG_CH = revision letter ('A'-'Z'), or 0 if none
;	REG_CL = the processor's type in bits 6-7 (see CPUF_HWTYPE),
;		 bit 0 set if DEBUG build, and bit 1 set if BDOS32
;
; Modifies:
;	AX, CX, DX, SI, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	msc_getver,DOS
;
; CPU is called first, since it may change ES.
;
	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU	; AH = CPUF_* flags
	and	ah,CPUF_HWTYPE		; AH = the processor's type
	IFDEF DEBUG
	inc	ah			; (and bit 0, in a DEBUG build)
	ENDIF
	IFDEF DOS32
	or	ah,2			; (and bit 1, in BDOS32)
	ENDIF
	mov	[bp].REG_CL,ah
	mov	byte ptr [bp].REG_CH,VERSION_LTR
	mov	ax,(VERSION_MINOR SHL 8) OR VERSION_MAJOR
;
; Some programs demand one exact version; EXE2BIN 3.20, for example, follows
; its INT 21h with "XCHG AH,AL" and "CMP AX,0314h".  If the caller's code has
; such a CMP (3Dh at CS:IP+2), return the version it's comparing against,
; with the bytes swapped, since the caller will swap them back.
;
	les	si,dword ptr [bp].REG_IP
	cmp	byte ptr es:[si+2],OP_CMP_AX	; CMP AX,imm16 at CS:IP+2?
	jne	gvr1			; no
	mov	ax,es:[si+3]		; yes, AX = the version it wants
	xchg	al,ah
gvr1:	mov	[bp].REG_AX,ax
	mov	[bp].REG_BX,SIG_BASICDOS	; BX = "BD" (identifies BASIC-DOS)
	ret
ENDPROC	msc_getver

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_setctrlc (REG_AH = 33h)
;
; Gets or sets the session's CTRLC checking state (SCB_CTRLC_ALL), or sets
; whether the program gets exception signals.
;
; Inputs:
;	REG_AL = 0 to get current CTRLC state in REG_DL
;	REG_AL = 1 to set current CTRLC state in REG_DL
;	REG_AL = CTRLC_SETSIGS (2) to set whether the current program gets
;	exception signals (REG_DL = 1) or not (0; see psp_setsigs)
;
; Outputs:
;	REG_DL = current state if REG_AL = 0, or REG_AL = 0FFh (and carry set)
;	if REG_AL isn't 0, 1, or 2
;
; Modifies:
;	AX, BX, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	msc_setctrlc,DOS
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	sub	al,1
	jae	msc1
	mov	al,[bx].SCB_CTRLC_ALL	; AL was 0
	mov	[bp].REG_DL,al		; so return CTRLC_ALL in REG_DL
	clc
	jmp	short msc9
msc1:	jnz	msc2			; jump if AL was neither 0 nor 1
	mov	al,[bp].REG_DL		; AL was 1
	sub	al,1			; so convert REG_DL to 0 or 1
	sbb	al,al
	inc	ax
	mov	[bx].SCB_CTRLC_ALL,al
	clc
	jmp	short msc9
msc2:	cmp	al,CTRLC_SETSIGS - 1	; AL was CTRLC_SETSIGS?
	jne	msc8			; no
	jmp	psp_setsigs
msc8:	mov	al,0FFh
	stc
msc9:	ret
ENDPROC	msc_setctrlc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_sigctrlc
;
; Signals a CTRLC: it discards the console's type-ahead, echoes the CTRLC to
; STDERR, and leaves the DOS function for the session's CTRLC handler (see
; SCB_CTRLC), which returns to dos_restart; a CTRLC inside an ERROR handler
; ends the handler with an ABORT response instead.  Its msc_retctrlc entry
; (used by psp_retcode) signals a child's CTRLC to its parent without echoing
; it or flushing the console, and its msc_readctrlc entry (with BX -> active
; SCB) flushes the console only if SCB_CTRLC_ACT is set.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	Any; this function does not return directly to the caller
;
; Called by:
;	dos_func (via msc_readctrlc), psp_retcode (via msc_retctrlc),
;	psp_term (also via msc_retctrlc), sfb_read,
;	sfb_write (via msc_readctrlc), tty_status (also via msc_readctrlc)
;
DEFPROC	msc_sigctrlc,DOSFAR
	ASSUME	DS:NOTHING, ES:NOTHING
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	jmp	short msg0
;
; psp_retcode signals a child's CTRLC to its parent here, without echoing it
; or flushing the console again.
;
	DEFLBL	msc_retctrlc,near
	mov	ds,cs:[dos_data]
	mov	di,-1			; DI = -1 (don't echo the CTRLC)
	jmp	short msg1

	DEFLBL	msc_readctrlc,near
	ASSERT	STRUCT,[bx],SCB
	sub	di,di			; DI = 0 (echo the CTRLC)
	ASSERT	<SCB_CTRLC_ACT>,EQ,<DDSCB_CTRLC>
	cmp	[bx].SCB_CTRLC_ACT,0
	je	msg1
msg0:	mov	[bx].SCB_CTRLC_ACT,0
;
; Have the session's console discard its type-ahead (including the CTRLC,
; which console drivers leave in the input) and end any pause (see
; flush_console), rather than reading the CTRLC from STDIN, which may be
; redirected (eg, the second command in "DIR | SORT").  Every session using
; the console receives the CTRLC (eg, every command in a pipeline), but only
; a session whose input is the console flushes the console and echoes it.
;
	call	flush_console		; carry set if input isn't the console
	sbb	di,di			; DI = -1 if so (don't echo the CTRLC)
;
; Make sure that whatever function we're interrupting has not violated
; our BP convention; some functions prefer to use BP as an extra register,
; and that's OK as long as 1) they're not an interruptable function and 2)
; they restore BP when they're done.
;
msg1:	cmp	[err_active],0		; inside a hard error handler?
	je	msg1a			; no
;
; A CTRLC inside the session's ERROR handler ends the handler with an ABORT
; response: discard everything on the hard error stack above dev_error's
; frame and resume there (see err_jump).
;
	mov	al,CRERR_ABORT
	cmp	[r3_cbsp],0		; a ring 3 ERROR handler?
	je	msg1b			; no
	jmp	r3_cbabort		; yes (see r3_error)
msg1b:	mov	ss,[err_stack]._SEG
	mov	sp,[err_stack]._OFF
	sub	sp,ERR_FRAME
	jmp	err_jump

msg1a:	IF REG_CHECK
	ASSERT	Z,<cmp word ptr [bp-2],offset dos_check>
	ENDIF

;
; Echo CTRLC to STDERR rather than STDOUT, since STDOUT may be redirected
; (eg, to a pipe that's full, in which case the write would never complete).
;
	test	di,di			; echo the CTRLC?
	jnz	msg2			; no
	mov	cx,STR_CTRLC_LEN
	mov	si,offset STR_CTRLC
	mov	bx,STDERR
	call	write_handle
msg2:
;
; Use the REG_WS workspace on the stack to create two "call frames",
; allowing us to RETF to the CTRLC handler, and allowing the CTRLC handler
; to IRET back to us.
;
	mov	ax,[bp].REG_FL		; FL_CARRY is clear in REG_FL
	mov	[bp].REG_WS.RET_FL,ax
	mov	[bp].REG_WS.RET_CS,cs
	mov	[bp].REG_WS.RET_IP,offset dos_restart
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	dec	[bx].SCB_INDOS
	; ASSERT	GE
;
; At this point, we're effectively issuing an INT 23h (INT_DOSCTRLC), but it
; has to be simulated, because we're using the SCB CTRLC address rather than
; the IVT CTRLC address; they should be the same thing, as long as everyone
; uses DOS_MSC_SETVEC to set vector addresses.
;
; As explained in the SCB definition, we do this only because we'd rather not
; swap IVT vectors on every SCB switch, hence the use of "shadow" vectors
; inside the SCB.
;
	mov	ax,[bx].SCB_CTRLC._SEG
	mov	[bp].REG_WS.JMP_CS,ax
	mov	ax,[bx].SCB_CTRLC._OFF
	mov	[bp].REG_WS.JMP_IP,ax
	cmp	[prog_user],0		; ring 3 programs?
	je	msg3			; no
	call	r3_ctrlc		; yes (see r3_ctrlc)
msg3:	mov	sp,bp
	IFDEF	DOS32
	LOAD32
	ENDIF
	pop	bp
	pop	di
	pop	es
	pop	si
	pop	ds
	ASSUME	DS:NOTHING
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	IFDEF	DOS32
	add	sp,WS_SIZE32		; skip WS_EAX through WS_EDI
	ENDIF
	ret
ENDPROC	msc_sigctrlc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; flush_stdin
;
; Discards any type-ahead, by sending DDC_INFLUSH to STDIN, if it's a
; character device (see tty_flush).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	BX, ES (all other registers preserved)
;
; Called by:
;	tty_flush
;
DEFPROC	flush_stdin,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	ax
	push	cx
	push	dx
	push	di
	mov	ah,DDC_INFLUSH
	call	stdin_req
	pop	di
	pop	dx
	pop	cx
	pop	ax
	ret
ENDPROC	flush_stdin

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; stdin_status
;
; Returns whether a character is waiting to be read from STDIN (see
; tty_status): from a character device, whether its driver reports one
; (IOCTL_INSTATUS), and from a file, always (as in PC DOS).
;
; Inputs:
;	None
;
; Outputs:
;	AL = 0FFh if a character is waiting, 0 if not
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	tty_status
;
DEFPROC	stdin_status,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_INSTATUS
	call	stdin_req		; DX = nonzero if one is waiting
	mov	al,0
	jc	sx9			; (or the driver can't tell)
	neg	dx			; carry set if DX is nonzero
	sbb	al,al			; AL = 0FFh if so
sx9:	ret
ENDPROC	stdin_status

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; stdin_req
;
; Sends a request to STDIN's driver, if it's a character device.
;
; Inputs:
;	AH = device driver command (DDC), AL = IOCTL code (for DDC_IOCTLIN)
;
; Outputs:
;	Carry clear if successful, DX = the driver's result (or -1 if STDIN
;	is a file); carry set if not (eg, no STDIN, or an IOCTL error)
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	flush_stdin, stdin_status
;
DEFPROC	stdin_req,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	ax
	mov	bx,STDIN
	call	sfb_get			; BX -> SFB
	pop	ax
	jc	sr9			; no STDIN
	mov	dx,-1
	les	di,[bx].SFB_DEVICE
	test	es:[di].DDH_ATTR,DDATTR_CHAR
	jz	sr9			; not a character device (carry clear)
	mov	dx,[bx].SFB_CONTEXT
	sub	cx,cx			; no data
	jmp	dev_request
sr9:	ret
ENDPROC	stdin_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_getvec (REG_AH = 35h)
;
; Gets an interrupt vector: vectors that the SCB shadows (see get_vecoff) come
; from the active SCB, and the rest from the IVT (DDINT_GETVEC).
;
; Inputs:
;	REG_AL = vector #
;
; Outputs:
;	REG_ES:REG_BX = address from vector (0:0 for vectors ERR_VECTORS and
;	up, which can't be set; see msc_setvec)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	FUNCTBL
;
DEFPROC	msc_getvec,DOS
;
; Return 0:0 for vectors that the hard error stack replaced (see
; ERR_STACK_TOP).
;
	sub	cx,cx
	sub	dx,dx
	cmp	al,ERR_VECTORS
	jae	mgv2
	push	ax
	call	get_vecoff		; AX = vector offset
	xchg	si,ax			; SI -> vector, if it's in the SCB
	pop	ax
	jnc	mgv1
	cmp	[prog_user],0		; ring 3 programs?
	je	mgv0			; no
	test	byte ptr [bp].REG_CS,3	; and a ring 3 caller?
	jz	mgv0			; no
	call	r3_getvec		; yes (see RVEC)
	jmp	short mgv2
mgv0:	call	far ptr DDINT_GETVEC	; it's in the IVT
	jmp	short mgv2
mgv1:	mov	cx,[si]._OFF
	mov	dx,[si]._SEG
mgv2:	mov	[bp].REG_BX,cx
	mov	[bp].REG_ES,dx
	clc
	ret
ENDPROC	msc_getvec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_getswc (REG_AH = 37h)
;
; Get the switch character or the path character.  Both are chosen at boot
; (by BDSYS's PATHCHAR and SWITCHAR settings; see sysinit) and can't be
; changed, so programs need to get them only once.
;
; Inputs:
;	If REG_AL = 0, returns the switch character in REG_DL
;	If REG_AL = 4, returns the path character in REG_DL, and the system
;	drive's letter in REG_DH (the last SHELL's drive, or the boot drive;
;	see def_drive), where COMMAND.COM is (eg, for COMSPEC)
;	Otherwise, set REG_AL to 0FFh to indicate unsupported subfunction
;	(PC DOS uses 1 to set the switch character, and 2 and 3 for the
;	obsolete "AVAILDEV" setting)
;
; Outputs:
;	See above
;
; Modifies:
;	AX
;
; Called by:
;	FUNCTBL
;
DEFPROC	msc_getswc,DOS
	mov	bx,[scb_active]
	ASSERT	STRUCT,[bx],SCB
	cmp	al,4			; get path char subfunction?
	jne	gsw0			; no
	mov	al,[def_drive]
	add	al,'A'
	mov	[bp].REG_DH,al		; DH = system drive
	mov	al,0			; and treat it like get switch char
	ASSERT	<SCB_SWCHAR + 1>,EQ,<SCB_PATHCHAR>
	inc	bx			; (but for SCB_PATHCHAR)
gsw0:	test	al,al
	jnz	gsw2
	mov	al,[bx].SCB_SWCHAR
	mov	[bp].REG_DL,al		; DL = switch char
	ret
gsw2:	mov	byte ptr [bp].REG_AL,0FFh; (unsupported subfunction)
	ret
ENDPROC	msc_getswc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; msc_getvars (REG_AH = 52h)
;
; Get address of BASIC-DOS variables in REG_ES:REG_BX.
;
; NOTE: The only variable located at the same offset as PC DOS is mcb_head
; (REG_BX-2), which is zero (see dosdata.asm).  Attempting to support most
; other variables would be pointless, because we don't have a Drive Parameter
; Table (just BPBs), the SFBs in our System File Table are completely
; different, etc.  MSDOS.COM returns a list like PC DOS's instead, unless the
; caller sets DX (see int21 in msdos.asm).
;
; Inputs:
;	REG_DX = SIG_BASICDOS (for MSDOS.COM; it isn't checked here)
;
; Outputs:
;	REG_ES:REG_BX-2 -> mcb_head
;	REG_DX = offset (in REG_ES) of scb_active, the active SCB's offset (or
;	zero), for a debugger (eg, DEBUG's prompt shows the session #), and
;	SCB_LOCKOFF bytes after it, scb_locked and int_level (see dump_sec)
;
; A program that wants facts about the system (eg, the total memory, or the
; number of files) gets them from DOS_UTL_QRYSCB with CL = -1 (see SYSINFO),
; which a ring 3 program can use, too.
;
; Modifies:
;	None
;
; Called by:
;	FUNCTBL
;
DEFPROC	msc_getvars,DOS
	mov	[bp].REG_ES,ds
	mov	[bp].REG_BX,offset mcb_head + 2
	mov	[bp].REG_DX,offset scb_active
	ret
ENDPROC	msc_getvars

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_vecoff
;
; Returns the offset of a vector: in the active SCB for the vectors that it
; shadows (INT_DOSEXIT through INT_DOSERROR), or else in the IVT.
;
; Inputs:
;	AL = vector #
;
; Outputs:
;	AX = vector offset (carry set if IVT, clear if SCB)
;
; Modifies:
;	AX
;
; Called by:
;	msc_getvec, msc_setvec
;
DEFPROC	get_vecoff,DOS
	mov	ah,0			; AX = vector #
	add	ax,ax
	add	ax,ax			; AX = vector # * 4
	cmp	ax,INT_DOSEXIT * 4
	jb	gv9			; use IVT (carry set)
	cmp	ax,INT_DOSERROR * 4 + 4
	cmc
	jb	gv9			; use IVT (carry set)
	sub	ax,(INT_DOSEXIT * 4) - offset SCB_EXIT
	add	ax,[scb_active]		; AX = vector offset in current SCB
	ASSERT	NC
gv9:	ret
ENDPROC	get_vecoff

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; add_date
;
; TODO: While it would be nice to make this a general-purpose function,
; we only need to increment a date by 1 day, so that's all we do.  In the
; future, consider factoring day_of_week into multiple functions:
;
;	date_to_days (convert a date to a day count)
;	day_of_week (call date_to_days and calculate mod 7)
;	days_to_date (convert a day count back to a date)
;
; Support for 32-bit day counts would be nice too, so that despite the 128
; year limitation of DOS file dates, a wider range of dates could be supported.
;
; Inputs:
;	AX = +/- days
;	CX = year (1980-2099)
;	DH = month
;	DL = day
;
; Outputs:
;	Date value(s) updated
;
; Modifies:
;	BX, CX, DX
;
; Called by:
;	utl_incdate
;
DEFPROC	add_date,DOS
	ASSERT	Z,<cmp ax,1>
	mov	bl,dh
	mov	bh,0
	dec	bx			; BX = month index
	add	dl,al			; advance day
	cmp	dl,MONTH_DAYS[bx]	; exceeded the month's days?
	jbe	ad9			; no
;
; If the month index is 1 (Feb) and the year is a leap year, then recheck
; the day.  As noted in day_of_week, the leap year check is simplified by our
; limited year range (1980-2099).
;
	cmp	bl,1			; Feb?
	jne	ad1			; no
	test	cl,3			; leap year?
	jnz	ad1			; no
	cmp	dl,29			; day within the longer month?
	jbe	ad9			; yes

ad1:	mov	dl,1
	inc	dh
	cmp	dh,12
	jbe	ad9
	mov	dh,1
	inc	cx
ad9:	ret
ENDPROC	add_date

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; day_of_week
;
; For the given DATE, calculate the day of the week.  Given that Jan 1 1980
; (DATE "one") was a TUESDAY (day-of-week 2, since SUNDAY is day-of-week 0),
; we calculate how many days have elapsed, add 1, and compute days mod 7.
;
; Since 2000 was an every-400-years leap year, the number of elapsed leap
; days is a simple calculation as well.
;
; Note that since a DATE's year cannot be larger than 127, the number of days
; for all elapsed years cannot exceed 128 * 365 + (128 / 4) or 46752, which is
; happily a 16-bit quantity.
;
; TODO: This will need to special-case the year 2100 (which will NOT be a leap
; year -- unless, of course, someone changes the rules before then), but only
; if years > 2099 are actually allowed.  Years through 2107 can be encoded, but
; PC DOS constrained user input such that only years <= 2099 were allowed.
;
; Inputs:
;	AX = DATE in "packed" format:
;
;	 Y  Y  Y  Y  Y  Y  Y  m  m  m  m  D  D  D  D  D
;	15 14 13 12 11 10 09 08 07 06 05 04 03 02 01 00
;
; 	where Y = year-1980 (0-127), m = month (1-12), and D = day (1-31)
;
; Outputs:
;	CS:SI -> DAY string
;	AX = day of week (0-6)
;
; Modifies:
;	AX, SI
;
; Called by:
;	msc_getdate, sprintf
;
DEFPROC	day_of_week,DOS
	ASSUME	ES:NOTHING
	push	bx
	push	cx
	push	dx
	push	di
	sub	di,di			; DI = day accumulator
	mov	bx,ax			; save the original date in BX
	mov	cl,9
	shr	ax,cl			; AX = # of full years elapsed
	push	ax
	shr	ax,1			; divide full years by 4
	shr	ax,1			; to get number of leap days
	add	di,ax			; add to DI
	pop	ax
	mov	si,ax			; save full years in SI

	mov	dx,365
	mul	dx			; AX = total days for full years
	add	di,ax			; add to DI
	mov	ax,bx			; AX = original date again
	mov	cl,5
	shr	ax,cl
	and	ax,0Fh
	dec	ax			; AX = # of full months elapsed
	xchg	si,ax			; SI = # of full months
;
; The leap days calculation above did not account for the leap day in the
; first year, which must be added ONLY if the number of months spans February.
;
	test	ax,ax			; year zero?
	jnz	dow0			; no
	cmp	si,2			; yes, does the date span Feb?
	jb	dow1			; no
dow0:	inc	di			; yes, so add one more leap day

dow1:	dec	si
	jl	dow2
	mov	dl,[MONTH_DAYS][si]
	mov	dh,0
	add	di,dx			; add # of days in month to DI
	jmp	dow1
dow2:	mov	ax,bx			; AX = original date again
	and	ax,1Fh			; AX = day of the current month
	add	di,ax
	xchg	ax,di
	inc	ax			; add 1 day (1st date was a Tues)
	sub	dx,dx			; DX:AX = total days
	mov	cx,7			; divide by length of week
	div	cx
	mov	si,dx			; SI = remainder from DX (0-6)
	add	si,si			; convert day-of-week index to offset
	mov	ax,[DAYS][si]		; AX -> day-of-week string
	xchg	ax,si			; SI -> string
	shr	ax,1			; AX = day of week (0-6)
	pop	di
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	day_of_week

DOS	ends

	end
