;
; BASIC-DOS Compatibility Utility
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: MSDOS [version] [program [arguments]]
;
; Runs a command (as "COMMAND /C program arguments", so it can be any
; command, including a BAT file), or a COMMAND shell if none is given, with
; DOS services that BASIC-DOS itself doesn't provide: so far, DOS_PSP_EXEC3
; (Load Overlay), which Borland C's exec functions use to replace a program
; with another, and a DOS version (eg, 3.30) for DOS_MSC_GETVER to report,
; for programs that insist on one (as MS-DOS's SETVER did), and environments
; that end with the program's full name (as DOS 3.0 and up provide, for C
; programs' argv[0]), and DOS's undocumented "list of lists" (for programs that
; look for its memory blocks and drivers), and if there's a CD-ROM drive, the
; MSCDEX functions that CD-ROM programs use to find it, check its version,
; and send it device requests (eg, for its audio, which BASIC-DOS doesn't
; play), and an INT 12h memory size that ends where the program's memory does
; (for programs that use everything below it; eg, NetWare 386's SERVER).  In
; real mode, or in a V86 machine, we hook INT 12h, 21h, and 2Fh to provide
; them (on a stack of our own for DOS_PSP_EXEC3, since a caller's stack can be
; small), and
; BASIC-DOS (or V86.COM) unhooks us when we end, however we end (see
; psp_restvec, or V86.COM's vec_rest).  Protected mode can't run real-mode
; programs, so on an 80386, we run "START V86 MSDOS program arguments", which
; runs us in a V86 machine of our own, on a console of its own (and the
; machine ends when we do); otherwise, real mode is required.
;
; We also run BAT files the way DOS's COMMAND does, for COMMAND (see
; MSBAT_START in devapi.inc): it gives us each BAT file it's asked to run
; (other than one that a BAS or BAT program runs), and then asks us for its
; commands one at a time (see bat_next), which it runs as if they'd been
; typed, while we run the batch commands ourselves: SET (in a master
; environment of our own, which every program gets; see exec_env), IF, GOTO,
; SHIFT, CALL, FOR, ECHO, PAUSE, and REM, along with DOS's names for some of
; COMMAND's commands (eg, CHDIR for CD), with %0-%9 and %name% replaced.
; That code, along with our INT 12h hook, our data, and the COMHEAP that ends
; the image, is in batch.asm, which is linked after this module, and is
; separate only because this module has no symbol space for it.
;
	DOSPSP equ 1
	DOSFUNC equ 1
	DOSFFB equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	dev.inc
	include	cpu.inc
	include	msdos.inc

EXFRAME		struc			; exec_env's stack frame
EX_FUNC		dw	?		; the EXEC subfunction
EX_EPB		db	size EPB dup (?)	; our EPB
EX_BP		dw	?
EX_ES		dw	?
EX_DS		dw	?
EX_DI		dw	?
EX_SI		dw	?
EX_DX		dw	?
EX_CX		dw	?
EX_BX		dw	?
EXFRAME		ends

CODE    SEGMENT word public 'CODE'

	EXTNEAR	<bat_func,mem_init>
	EXTBYTE	<CMD_PATH,V86_TAIL,VERB_FIND,VERB_LOAD,bat_brk,bat_sess>
	EXTBYTE	<dos_epb,dos_tail,ovl_hdr,ovl_buf,ovl_top,env_buf>
	EXTWORD	<lol_drvs,lol_mcb>
	EXTBYTE	<dos_lol>
	EXTWORD	<cd_drv,dos_ver,env_len,ovl_fix,ovl_seg,ovl_sp,ovl_ss>
	EXTLONG	<old21,old2f,ovl_rem>
	EXTABS	<V86_TAIL_LEN>

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; MSDOS's entry point: builds COMMAND's command tail from ours, hooks INT 21h
; and 2Fh (in real or V86 mode), runs COMMAND (from the system drive's root,
; where it always is), and exits with its exit code.
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (runs the program)
;
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	include	chkdos.inc
;
; COMMAND's command tail starts with "/C " (see below), or in protected mode,
; with "/C START V86 MSDOS ", which needs an 80386 (for V86 mode).
;
	mov	si,PSP_CMDTAIL + 1
	mov	bp,3			; BP = length of "/C "
	cmp	byte ptr ds:[PSP_MODE],PSPMODE_PROT
	jne	m1			; real or V86 mode
	sub	sp,size SYSINFO
	mov	di,sp			; ES:DI -> SYSINFO (on the stack)
	mov	cl,-1
	DOSUTIL	QRYSCB			; get the system's SYSINFO
	mov	al,[di].SI_CPUTYPE
	add	sp,size SYSINFO
	mov	bp,V86_TAIL_LEN		; BP = length of "/C START V86 MSDOS "
	cmp	al,CPUTYPE_80386	; 80386 features (so V86 mode)?
	jae	m1			; yes
	PRINTF	<"Real mode required",13,10>
	jmp	m8
m1:	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch character
m1a:	lodsb
	cmp	al,' '			; skip leading whitespace
	je	m1a
	cmp	al,9
	je	m1a
	cmp	al,dl			; a switch (we have none)?
	jne	m2			; no
;
; A usage error ends with exit code ERR_USAGE, so that COMMAND displays our
; usage, unless we have no parent, so we report it ourselves.
;
m1e:	cmp	word ptr ds:[PSP_PARENT],0	; do we have a parent?
	jne	m1f			; yes
	PRINTF	<"Usage error",13,10>
m1f:	mov	al,ERR_USAGE
	jmp	m9
;
; COMMAND's command tail is "/C" and our arguments, if there are any;
; otherwise, it's empty (so COMMAND is a shell, until EXIT), except in
; protected mode, where it's always "/C START V86 MSDOS" and our arguments.
;
m2:	dec	si			; SI -> the command, if any
	call	get_ver			; a DOS version first?
	jc	m1e			; yes, but an invalid one
	je	m1			; yes (so on to the next argument)
	mov	di,offset dos_tail + 1
	cmp	al,CHR_RETURN		; no command?
	jne	m2a			; no
	cmp	bp,3			; protected mode?
	je	m3a			; no
m2a:	mov	cx,bp
	push	si
	mov	si,offset V86_TAIL
	rep	movsb			; "/C " (or "/C START V86 MSDOS ")
	pop	si
m3:	lodsb
	stosb
	cmp	al,CHR_RETURN		; the end of our arguments?
	jne	m3			; no
	dec	di			; DI -> its CHR_RETURN
m3a:	mov	byte ptr [di],CHR_RETURN
	xchg	ax,di
	sub	ax,offset dos_tail + 1	; AX = the tail's length
	cmp	ax,TAIL_LEN - 2		; too long for a command tail?
	ja	m1e			; yes
	mov	byte ptr [dos_tail],al
;
; In real or V86 mode, hook INT 12h, 21h, and 2Fh (for MSCDEX's functions, if
; there's a CD-ROM drive, whose drive # SYSINFO has after SI_HOTKEY, and for
; COMMAND's batch file functions, which only our own session's COMMANDs get),
; and start the master environment (see env_init).
;
	cmp	bp,3			; protected mode?
	jne	m5			; yes
	sub	sp,size SYSINFO
	mov	di,sp			; ES:DI -> SYSINFO (on the stack)
	mov	cl,-1
	DOSUTIL	QRYSCB			; get the system's SYSINFO
	mov	al,[di].SI_HOTKEY+1	; AL = 1st CD-ROM drive (1 = A:), or 0
	add	sp,size SYSINFO
	sub	al,1			; is there one?
	jb	m4			; no (so cd_drv stays -1)
	cbw
	mov	[cd_drv],ax		; yes (0 = A:)
m4:	sub	cx,cx
	mov	dl,cl
	DOSUTIL	QRYMEM			; BX = first memory block
	dec	bx
	mov	[lol_mcb],bx		; (its MCB)
	mov	dl,-1
	mov	ah,DOS_DSK_SETDRV
	int	21h			; AL = # of drives (-1 isn't one)
	mov	ah,al
	mov	[lol_drvs],ax
	DOSUTIL	GETCSN			; CL = our session
	mov	[bat_sess],cl
	call	env_init
	call	mem_init
	mov	ax,(DOS_MSC_GETVEC SHL 8) OR INT_DOSMULTI
	int	21h			; ES:BX = INT 2Fh vector
	mov	[old2f]._OFF,bx
	mov	[old2f]._SEG,es
	mov	dx,offset int2f
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSMULTI
	int	21h
	mov	ax,(DOS_MSC_GETVEC SHL 8) OR INT_DOSFUNC
	int	21h			; ES:BX = INT 21h vector
	mov	[old21]._OFF,bx
	mov	[old21]._SEG,es
	mov	dx,offset int21
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSFUNC
	int	21h
;
; Run COMMAND, with a copy of our environment, the command tail, and FCBs
; that EXEC builds from it (EPB_FCB1 offset -1).  It's in the BD\BIN folder
; of the system drive (as COMMAND's own COMSPEC says), which we use rather
; than COMSPEC, since a V86 machine that START runs has no environment.
;
; BREAK is the session's, and only we have a command for it (see do_break), so
; when COMMAND ends, it's set to what it was.
;
m5:	mov	ax,DOS_MSC_CTRLC SHL 8
	int	21h
	push	dx			; DL = what BREAK is
	mov	ax,DOS_MSC_GETPCH
	int	21h			; DL = path char, DH = system drive
	mov	bx,offset CMD_PATH
	mov	[bx],dh
m5a:	inc	bx
	cmp	byte ptr [bx],CHR_BSLASH	; a path separator?
	jne	m5b				; no
	mov	[bx],dl				; yes, so use the path char
m5b:	cmp	byte ptr [bx],0
	jne	m5a
	mov	dx,offset CMD_PATH	; DS:DX -> COMMAND's name
	mov	bx,offset dos_epb	; ES:BX -> EPB
	push	ds
	pop	es
	sub	ax,ax
	mov	[bx].EPB_ENVSEG,ax	; (0: a copy of ours)
	mov	[bx].EPB_CMDTAIL._OFF,offset dos_tail
	mov	[bx].EPB_CMDTAIL._SEG,ds
	mov	[bx].EPB_FCB1._OFF,-1
	mov	ax,DOS_PSP_EXEC
	int	21h			; run it
	jc	m7
	pop	dx
	mov	ax,(DOS_MSC_CTRLC SHL 8) OR 1
	int	21h			; restore BREAK
	mov	ah,DOS_PSP_RETCODE
	int	21h			; AL = its exit code
	jmp	short m9
m7:	cmp	ax,ERR_NOMEMORY		; not enough memory?
	jne	m7a			; no
	EPRINTF	<"Not enough memory">,<13,10>,ax
	jmp	short m8
m7a:	mov	cx,offset VERB_FIND
	cmp	ax,ERR_NOFILE		; file not found?
	je	m7g			; yes
	cmp	ax,ERR_NOPATH		; path not found?
	je	m7g			; yes
	mov	cx,offset VERB_LOAD
m7g:	EPRINTF	<"Unable to %s %s">,<13,10>,ax,cx,dx
m8:	mov	al,1
m9:	mov	ah,DOS_PSP_RETURN
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_ver
;
; Checks whether an argument is a DOS version: a number, optionally followed
; by a decimal point and one or two digits (eg, 5, 3.3, or 3.30, where 3.3
; is 3.30, as in MS-DOS's SETVER), and if so, sets dos_ver to it (AL =
; major, AH = minor).  It's ours (we consume it), except in protected mode,
; where we only check it, and the MSDOS in the V86 machine gets it.
;
; Inputs:
;	DS:SI -> the argument, AL = its first character
;	BP = 3 (except in protected mode)
;
; Outputs:
;	Carry set if it's an invalid version (eg, a major version over 255, or
;	more than two digits after the decimal point); otherwise, ZF set if it
;	was a version that we consumed (SI -> what follows it), or clear if
;	not (SI and AL unchanged if it isn't a number)
;
; Modifies:
;	AX, BX, CX, DX, DI (SI)
;
; Called by:
;	main
;
DEFPROC	get_ver
	mov	ah,al
	sub	ah,'0'
	cmp	ah,9			; a digit?
	ja	gv9			; no (carry and ZF clear)
	push	si			; (the argument)
	DOSUTIL	ATOI32D			; DX:AX = major, SI -> what follows
	or	dl,dh
	or	dl,ah			; DL = 0 if it's a byte
	xchg	cx,ax			; CL = major (CH = 0 if it is)
	cmp	byte ptr [si],'.'	; a minor version?
	jne	gv2			; no
	inc	si
	mov	di,si
	push	dx
	DOSUTIL	ATOI32D			; AX = minor
	pop	dx
	jc	gv7			; no digits, so not a version
	sub	di,si			; DI = -(its digits)
	inc	di			; one digit?
	jnz	gv1			; no
	mov	ah,10
	mul	ah			; (3.3 is 3.30)
gv1:	inc	di
	cmp	di,1			; one or two digits (DI is 1 or 0)?
	jbe	gv1a			; yes
	or	dl,1			; no, so it's invalid
gv1a:	mov	ch,al			; CH = minor
gv2:	cmp	byte ptr [si],' '	; whitespace (or a CR) after it?
	ja	gv7			; no, so not a version
	pop	ax			; AX -> the argument
	test	dl,dl			; a valid version?
	stc
	jnz	gv9			; no
	mov	[dos_ver],cx
	cmp	bp,3			; protected mode (ZF clear)?
	je	gv9			; no (ZF set, carry clear)
	xchg	si,ax			; yes (the V86 machine's MSDOS gets it)
	ret
gv7:	pop	si			; not a version
	or	si,si			; (carry and ZF clear)
gv9:	ret
ENDPROC	get_ver

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int21
;
; Our INT 21h hook: DOS_PSP_EXEC3 (see load_ovl) runs on our own stack (a
; caller like Borland C's exec has little more than 100 bytes, and DOS calls
; run on the caller's stack), unless another load is using it;
; DOS_PSP_EXEC, EXEC1, and EXEC6 give the program an environment that ends
; with its name (see exec_env); DOS_MSC_GETVER returns the version we were
; given, if any (see get_ver), with BASIC-DOS's other results;
; DOS_MSC_GETVARS returns DOS's list of lists (see dos_lol), except for our
; own programs and drivers (eg, DEBUG and VDISK), which want BASIC-DOS's
; variables, and say so with DX = SIG_BASICDOS;
; DOS_DSK_GETDPB and DOS_DSK_GETDEF fail as DOS's do for an invalid drive,
; since we have no DPBs (BASIC-DOS's error, AL = ERR_INVALID, looks like
; success to a program that checks only for 0FFh);
; DOS_PSP_RETCODE notes a program that CTRL-C ended (see bat_next); and every
; other function goes to BASIC-DOS.
;
; Inputs:
;	AX = DOS function (and any other registers it takes)
;
; Outputs:
;	For DOS_PSP_EXEC, EXEC1, EXEC3, and EXEC6, carry set if error (AX =
;	error code); for DOS_MSC_GETVER, AL = major and AH = minor version (if
;	one was given); for DOS_PSP_RETCODE, AL = exit code and AH = exit type;
;	for DOS_MSC_GETVARS, ES:BX -> dos_lol; for DOS_DSK_GETDPB and
;	DOS_DSK_GETDEF, AL = 0FFh
;
; Modifies:
;	AX (for DOS_PSP_EXEC, EXEC1, EXEC3, EXEC6, DOS_MSC_GETVER,
;	DOS_PSP_RETCODE, DOS_DSK_GETDPB, and DOS_DSK_GETDEF), and BX and ES
;	(for DOS_MSC_GETVARS)
;
; Called by:
;	main (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	int21,far
	cmp	ax,DOS_PSP_EXEC3	; load an overlay?
	je	i3			; yes
	cmp	ah,DOS_PSP_EXEC SHR 8	; another EXEC subfunction?
	je	i4			; yes
	cmp	ah,DOS_PSP_RETCODE	; get the exit code?
	je	i6			; yes
	cmp	ah,DOS_MSC_GETVARS	; get the list of lists?
	je	i7			; yes
	cmp	ah,DOS_DSK_GETDPB	; get a drive's DPB?
	je	i2a			; yes
	cmp	ah,DOS_DSK_GETDEF	; or the default drive's?
	je	i2a			; yes
	cmp	ah,DOS_MSC_GETVER	; get the version?
	jne	i1			; no
	cmp	cs:[dos_ver],0		; were we given one?
	jne	i2			; yes
i1:	jmp	cs:[old21]		; no, so BASIC-DOS does it
i2:	pushf
	call	cs:[old21]		; BX and CX as BASIC-DOS returns them
	mov	ax,cs:[dos_ver]		; AL = major, AH = minor
	iret
i2a:	mov	al,0FFh			; no such drive
	iret
i4:	cmp	al,DOS_PSP_EXEC1 AND 0FFh	; EXEC or EXEC1?
	jbe	i5			; yes
	cmp	al,DOS_PSP_EXEC6 AND 0FFh	; EXEC6?
	jne	i1			; no (eg, EXEC2)
i5:	sti
	call	exec_env
	ret	2			; return with exec_env's carry
i6:	pushf
	call	cs:[old21]		; AL = exit code, AH = exit type
	cmp	ah,EXTYPE_CTRLC		; did CTRL-C end the program?
	jne	i6a			; no
	mov	cs:[bat_brk],1		; yes (so bat_next asks what to do)
i6a:	iret
i7:	cmp	dx,SIG_BASICDOS		; BASIC-DOS's variables?
	je	i1			; yes
	push	cs
	pop	es
	mov	bx,offset dos_lol
	iret
i3:	cmp	cs:[ovl_sp],0		; is another load using our stack?
	jne	i1			; yes (so BASIC-DOS reports it)
	mov	cs:[ovl_ss],ss		; (interrupts are off)
	mov	cs:[ovl_sp],sp
	push	cs
	pop	ss
	mov	sp,offset ovl_top
	sti
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	call	load_ovl
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	cli
	mov	ss,cs:[ovl_ss]
	mov	sp,cs:[ovl_sp]
	mov	cs:[ovl_sp],0
	sti
	ret	2			; return with load_ovl's carry
ENDPROC	int21

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int2f
;
; Our INT 2Fh hook: COMMAND's batch file functions (AH = 0BDh; see bat_func),
; and if there's a CD-ROM drive, the MSCDEX functions (AH = 15h) that CD-ROM
; programs use to find the drive (MSCDEX_CHECK, DRVCHK, and DRIVES), check
; MSCDEX's version (2.10), and send device requests to it (MSCDEX_REQUEST;
; see cd_req); any other MSCDEX function is invalid, and every other INT 2Fh
; goes to the previous handler.
;
; Inputs:
;	AX = function (and any other registers it takes)
;
; Outputs:
;	As the function says (eg, for MSCDEX_CHECK, BX = 1 and CX = the drive)
;
; Modifies:
;	As the function says
;
; Called by:
;	main (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	int2f,far
	cmp	ah,MSBAT_START SHR 8	; a batch file function?
	je	f0a			; yes
	cmp	ah,MSCDEX_CHECK SHR 8	; an MSCDEX function?
	jne	f0			; no
	cmp	cs:[cd_drv],-1		; is there a CD-ROM drive?
	jne	f1			; yes
f0:	jmp	cs:[old2f]		; no
f0a:	sti
	call	bat_func
	ret	2			; return with bat_func's carry
f1:	cmp	al,MSCDEX_CHECK AND 0FFh
	jne	f2
	mov	bx,1			; BX = 1 CD-ROM drive
	mov	cx,cs:[cd_drv]		; CX = the drive (0 = A:)
	iret
f2:	cmp	al,MSCDEX_DRVCHK AND 0FFh
	jne	f3
	mov	bx,MSCDEX_SIG
	sub	ax,ax			; AX = 0 (not a CD-ROM drive)
	cmp	cx,cs:[cd_drv]		; is drive CX ours?
	jne	f2a			; no
	dec	ax			; yes (AX = FFFFh)
f2a:	iret
f3:	cmp	al,MSCDEX_VERSION AND 0FFh
	jne	f4
	mov	bx,MSCDEX_VER
	iret
f4:	cmp	al,MSCDEX_DRIVES AND 0FFh
	jne	f5
	push	ax
	mov	al,byte ptr cs:[cd_drv]
	mov	es:[bx],al		; our one drive
	pop	ax
	iret
f5:	cmp	al,MSCDEX_REQUEST AND 0FFh
	jne	f8			; not a function we have
	cmp	cx,cs:[cd_drv]		; is drive CX ours?
	jne	f7			; no
	call	cd_req
	iret
f7:	mov	ax,ERR_BADDRIVE
	jmp	short f9
f8:	mov	ax,ERR_INVALID
f9:	sti
	stc
	ret	2			; return with carry set (AX = error)
ENDPROC	int2f

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cd_req (REG_AX = 1510h)
;
; Does a device request (CDREQ) that an MSCDEX_REQUEST sent to our CD-ROM
; drive, as a drive with a data disc and no audio would: IOCTL input fills
; the request's control block (after its code byte) with zeros, other than
; the sector size (CDIOC_SECSIZE: 2048), media changed (CDIOC_MEDIACHG: no),
; and audio disk and track info (CDIOC_DISKINFO and CDIOC_TRACKINFO: one
; track, a data track at 00:02:00), so that the audio status (eg, for The
; Manhole, which waits for it) is stopped; a raw read (DDC_READLONG) is an
; unknown command; and the rest (eg, play, stop, and resume audio) do
; nothing, successfully.
;
; Inputs:
;	ES:BX -> request
;
; Outputs:
;	The request's DDP_STATUS (and control block, for IOCTL input)
;
; Modifies:
;	None
;
; Called by:
;	int2f
;
DEFPROC	cd_req
	push	ax
	push	cx
	push	dx
	push	di
	push	es
	mov	dx,DDSTAT_DONE
	mov	al,es:[bx].DDP_CMD
	cmp	al,DDC_IOCTLIN		; IOCTL input?
	je	cr1			; yes
	cmp	al,DDC_READLONG		; a raw read (which we can't do)?
	jne	cr8			; no
	mov	dx,DDSTAT_DONE OR DDSTAT_ERROR OR CDERR_UNKCMD
	jmp	short cr8
cr1:	push	es
	mov	cx,es:[bx].CDREQ_COUNT
	les	di,es:[bx].CDREQ_ADDR	; ES:DI -> control block
	mov	al,es:[di]		; AL = its code
	push	di
	inc	di
	dec	cx			; CX = bytes after the code
	jle	cr7			; none
	cmp	al,CDIOC_TRACKINFO	; (which has a track # first)?
	jne	cr2			; no
	inc	di			; yes, so skip it
	dec	cx
cr2:	push	ax
	mov	al,0
	rep	stosb			; zero the rest
	pop	ax
	pop	di
	push	di
	cmp	al,CDIOC_SECSIZE
	jne	cr3
	mov	byte ptr es:[di+3],08h	; (cooked) 2048 bytes (0800h)
cr3:	cmp	al,CDIOC_MEDIACHG
	jne	cr4
	mov	byte ptr es:[di+1],1	; not changed
cr4:	cmp	al,CDIOC_DISKINFO
	jne	cr5
	mov	word ptr es:[di+1],0101h; first and last tracks: 1
cr5:	cmp	al,CDIOC_TRACKINFO
	jne	cr7
	mov	byte ptr es:[di+3],2	; starting at 00:02:00
	mov	byte ptr es:[di+6],40h	; a data track
cr7:	pop	di
	pop	es
cr8:	mov	es:[bx].DDP_STATUS,dx
	pop	es
	pop	di
	pop	dx
	pop	cx
	pop	ax
	ret
ENDPROC	cd_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; exec_env (REG_AX = 4B00h, 4B01h, or 4B06h)
;
; Loads a program with DOS_PSP_EXEC1 (or EXEC6), and gives it a copy of its
; environment, with any variables of the master environment (eg, from SET in
; a batch file; see env_add) that it doesn't have, which ends, as DOS 3.0 and
; up do, with a count (1) and the program's full name, which a C program uses
; for argv[0] if the DOS version is 3.0 or up (eg, Microsoft Programmer's
; Library's SETUP needs a drive in it).  The program owns the copy, which
; replaces the one that EXEC made (in a V86 machine, EXEC uses ours).  For
; DOS_PSP_EXEC, we then start the program with DOS_PSP_EXEC2, which returns
; when it ends.
;
; Inputs:
;	AL = EXEC subfunction (0, 1, or 6)
;	DS:DX -> name of program
;	ES:BX -> EPB
;	CH = programs that will follow (for EXEC6)
;
; Outputs:
;	Carry set if error (AX = error code)
;
; Modifies:
;	AX
;
; Called by:
;	int21
;
DEFPROC	exec_env
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	push	bp
	sub	sp,size EPB
	mov	di,sp			; SS:DI -> our EPB
	push	ax			; EX_FUNC = the subfunction
	mov	bp,sp			; SS:BP -> EXFRAME
	push	ds
	push	es
	pop	ds
	mov	si,bx			; DS:SI -> the caller's EPB
	push	ss
	pop	es
	mov	cx,EPB_INIT_SP / 2
	rep	movsw			; (all but its outputs)
	pop	ds
;
; Find the length (DI) of the environment that EXEC would copy: the EPB's,
; or if that's zero, the caller's (which may be zero, too).
;
	mov	ax,[bp].EX_EPB.EPB_ENVSEG
	test	ax,ax			; is there one in the EPB?
	jnz	ee1			; yes
	mov	ah,DOS_PSP_GET
	int	21h			; BX = the caller's PSP
	mov	es,bx
	mov	ax,es:[PSP_ENVSEG]
ee1:	mov	es,ax			; ES:DI -> environment
	sub	di,di
	test	ax,ax			; is there one?
	jz	ee3			; no (DI = 0)
	mov	cx,8000h		; (an environment can be up to 32K)
	mov	al,0
ee2:	scasb				; the empty string (its end)?
	je	ee3			; yes, so DI = its length
	repne	scasb			; no, so skip the rest of the string
	je	ee2
	mov	ax,ERR_BADFORMAT	; there's no end within 32K
	stc
ee2a:	jmp	ee12
;
; Copy it to a block of our own, with room for the master environment and the
; program's full name.
;
ee3:	push	es
	push	di
	lea	bx,[di + 2 + EX_NAMELEN + 15]
	add	bx,cs:[env_len]
	mov	cl,4
	shr	bx,cl			; BX = paras
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_EBLK OR MCBTYPE_HIGH
	int	21h			; AX = segment for the copy
	pop	cx			; CX = length
	pop	ds			; DS:SI -> environment
	jc	ee2a
	mov	[bp].EX_EPB.EPB_ENVSEG,ax
	mov	es,ax
	sub	si,si
	sub	di,di			; ES:DI -> copy
	rep	movsb
	call	env_add			; add the master environment's
	sub	ax,ax
	cmp	di,1			; an empty environment (or none)?
	ja	ee4			; no
	stosw				; yes (its end is two nulls)
	mov	di,2
ee4:	inc	ax
	stosw				; a count of 1 (the program's name)
;
; The name is the program's full name (see qual_name).
;
	mov	ds,[bp].EX_DS
	mov	si,[bp].EX_DX		; DS:SI -> the program's name
	call	qual_name
	mov	bx,di
	add	bx,15
	mov	cl,4
	shr	bx,cl			; BX = paras that the copy uses
	mov	ah,DOS_MEM_REALLOC
	int	21h			; (so free the rest)
;
; Load the program with the copy as its environment (EXEC6 for EXEC6, or
; else EXEC1), and if successful, the program has it, and owns it.
;
	mov	ax,[bp].EX_FUNC
	mov	ah,DOS_PSP_EXEC SHR 8
	cmp	al,DOS_PSP_EXEC6 AND 0FFh	; EXEC6?
	je	ee8c			; yes
	mov	al,DOS_PSP_EXEC1 AND 0FFh
ee8c:	mov	cx,[bp].EX_CX
	mov	dx,[bp].EX_DX		; DS:DX -> the program's name
	push	ss
	pop	es
	lea	bx,[bp].EX_EPB		; ES:BX -> our EPB
	pushf
	call	cs:[old21]		; load it
	jnc	ee10
	push	ax
	mov	es,[bp].EX_EPB.EPB_ENVSEG
	mov	ah,DOS_MEM_FREE
	int	21h			; free our copy
	pop	ax
	stc
	jmp	short ee12
ee10:	mov	ah,DOS_PSP_GET
	int	21h			; BX = the program's PSP
	mov	es,bx
	mov	ax,[bp].EX_EPB.EPB_ENVSEG
	xchg	ax,es:[PSP_ENVSEG]	; AX = the environment EXEC gave it
	cmp	ax,es:[PSP_ENVSEG]	; was it ours (in a V86 machine)?
	je	ee10a			; yes
	mov	es,ax
	mov	ah,DOS_MEM_FREE
	int	21h			; no, so free EXEC's copy
ee10a:	mov	ax,[bp].EX_EPB.EPB_ENVSEG
	dec	ax
	mov	es,ax			; ES -> our copy's MCB
	mov	es:[MCB_OWNER],bx	; which the program now owns
;
; For EXEC, start the program, and for EXEC1 or EXEC6, return its registers
; in the caller's EPB.
;
	cmp	byte ptr [bp].EX_FUNC,0	; EXEC?
	jne	ee11			; no
	sub	dx,dx			; DX = 0 (not a debugger single-step)
	push	ss
	pop	es
	lea	bx,[bp].EX_EPB		; ES:BX -> our EPB
	mov	ax,DOS_PSP_EXEC2
	pushf
	call	cs:[old21]		; start it (it returns when it ends)
	jmp	short ee12
ee11:	push	ss
	pop	ds
	lea	si,[bp].EX_EPB.EPB_INIT_SP
	mov	es,[bp].EX_ES
	mov	di,[bp].EX_BX
	add	di,EPB_INIT_SP		; ES:DI -> the caller's EPB outputs
	mov	cx,(size EPB - EPB_INIT_SP) / 2
	rep	movsw			; (carry clear)
ee12:	lea	sp,[bp].EX_BP
	pop	bp
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	exec_env

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; qual_name
;
; Copies a file's name as DOS 3.0 and up give a program's (after its
; environment): with its drive, and its path from the root (as
; DOS_DSK_GETCWD gives it), if it has none, in upper case, with DOS's path
; separator.
;
; Inputs:
;	DS:SI -> the name
;	ES:DI -> where it goes
;
; Outputs:
;	ES:DI -> after its null
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	bat_start, exec_env
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	qual_name
	cmp	byte ptr [si+1],':'	; does it start with a drive?
	jne	qn1			; no
	lodsw
	and	al,NOT 20h		; AL = its drive letter (upper-case)
	jmp	short qn2
qn1:	mov	ah,DOS_DSK_GETDRV
	int	21h			; AL = current drive (0 = A:)
	add	al,'A'
qn2:	mov	ah,':'
	stosw
	mov	dl,al
	sub	dl,'A' - 1		; DL = drive number (1 = A:)
	mov	al,[si]
	cmp	al,CHR_BSLASH		; does its path start at the root?
	je	qn3			; yes
	cmp	al,'/'
	je	qn3			; yes
	mov	al,CHR_BSLASH
	stosb
	mov	byte ptr es:[di],0	; (in case the drive is invalid)
	push	ds
	push	si
	push	es
	pop	ds
	mov	si,di			; DS:SI -> where the path goes
	mov	ah,DOS_DSK_GETCWD
	int	21h
	pop	si
	pop	ds
	mov	al,0
	mov	cx,256
	repne	scasb
	dec	di			; ES:DI -> the path's null
	cmp	byte ptr es:[di-1],CHR_BSLASH; the root?
	je	qn3			; yes
	mov	al,CHR_BSLASH
	stosb
qn3:	lodsb
	cmp	al,'/'			; a path separator?
	jne	qn3a			; no
	mov	al,CHR_BSLASH		; yes (DOS's)
qn3a:	cmp	al,'a'			; a lower-case letter?
	jb	qn3b			; no
	cmp	al,'z'
	ja	qn3b			; no
	sub	al,20h			; yes (DOS's names are upper-case)
qn3b:	stosb
	test	al,al
	jnz	qn3
	ret
ENDPROC	qual_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_ovl (REG_AX = 4B03h)
;
; Loads a program (a COM or EXE file) as an overlay, as DOS_PSP_EXEC3 does:
; its image (an EXE's without its header) at the load segment, with an EXE's
; relocations adjusted by the relocation factor; there's no PSP, and no
; memory is allocated (eg, Borland C's exec loads a program over its own).
;
; Inputs:
;	DS:DX -> name of program
;	ES:BX -> parameter block (load segment, relocation factor)
;
; Outputs:
;	Carry set if error (AX = error code)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	int21
;
DEFPROC	load_ovl
	mov	ax,es:[bx]
	mov	cs:[ovl_seg],ax		; the load segment
	mov	ax,es:[bx+2]
	mov	cs:[ovl_fix],ax		; and the relocation factor
	mov	ax,DOS_HDL_OPENRO
	int	21h			; open the file
	jnc	lo1
	ret
lo1:	xchg	bx,ax			; BX = handle
	push	cs
	pop	ds
	ASSUME	DS:CODE
	mov	si,offset ovl_hdr	; DS:SI -> what an EXE header would be
	mov	dx,si
	mov	cx,size EXEHDR
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lo2e
	sub	di,di			; DI = 0 (no header)
	cmp	ax,cx			; too short for an EXE?
	jb	lo3			; yes
	cmp	[si].EXE_SIG,SIG_EXE	; an EXE?
	jne	lo3			; no
	mov	ax,[si].EXE_NBLOCKS
	mov	cx,[si].EXE_NBLAST
	jcxz	lo2			; the last block is full
	dec	ax
lo2:	mov	dx,512
	mul	dx
	add	ax,cx
	adc	dx,0			; DX:AX = the file's length
	mov	di,[si].EXE_PARASHDR
	mov	cl,4
	shl	di,cl			; DI = the header's length
	sub	ax,di
	sbb	dx,0			; DX:AX = the image's length
	jmp	short lo4
lo2e:	jmp	lo11
lo3:	sub	ax,ax
	mov	[si].EXE_NRELOCS,ax	; (no relocations)
	dec	ax
	cwd				; DX:AX = -1 (all of a COM file)
lo4:	mov	[ovl_rem].LW,ax
	mov	[ovl_rem].HW,dx
	mov	dx,di
	sub	cx,cx			; CX:DX = the image's offset
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	lo2e
	mov	ds,[ovl_seg]
	ASSUME	DS:NOTHING
lo5:	mov	cx,8000h		; read 32K at a time
	cmp	cs:[ovl_rem].HW,0
	jne	lo6
	cmp	cs:[ovl_rem].LW,cx
	jae	lo6
	mov	cx,cs:[ovl_rem].LW	; or whatever's left
	jcxz	lo7
lo6:	sub	dx,dx			; DS:DX -> next read location
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lo2e
	sub	cs:[ovl_rem].LW,ax
	sbb	cs:[ovl_rem].HW,0
	cmp	ax,cx			; the end of the file?
	jb	lo7			; yes
	mov	ax,ds
	add	ax,800h			; add 32K of paras to segment
	mov	ds,ax
	jmp	lo5
;
; Add the relocation factor to each word that a relocation names (at the
; load segment plus the relocation's segment).
;
lo7:	push	cs
	pop	ds
	ASSUME	DS:CODE
	mov	di,[si].EXE_NRELOCS	; DI = relocations
	test	di,di			; any?
	jz	lo11			; no (carry clear)
	mov	dx,[si].EXE_OFFRELOC
	sub	cx,cx			; CX:DX = the relocations' offset
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	lo11
lo8:	mov	cx,di
	cmp	cx,OVL_RELOCS
	jbe	lo9
	mov	cx,OVL_RELOCS
lo9:	sub	di,cx
	push	cx
	shl	cx,1
	shl	cx,1			; CX = their length
	mov	dx,offset ovl_buf
	mov	ah,DOS_HDL_READ
	int	21h
	pop	cx
	jc	lo11
	shr	ax,1
	shr	ax,1			; AX = relocations read
	cmp	ax,cx			; all of them?
	mov	ax,ERR_BADFORMAT
	jb	lo11			; no
	push	bx
	mov	bx,dx			; DS:BX -> relocations
lo10:	mov	si,[bx]._SEG
	add	si,[ovl_seg]
	mov	es,si
	mov	si,[bx]._OFF		; ES:SI -> word to relocate
	mov	ax,[ovl_fix]
	add	es:[si],ax
	add	bx,4
	loop	lo10
	pop	bx
	test	di,di			; any more?
	jnz	lo8			; yes (otherwise, carry clear)
lo11:	pushf
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the file
	pop	ax
	popf
	ret
ENDPROC	load_ovl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; env_init
;
; Starts the master environment (env_buf), which SET changes (see env_set)
; and every program gets (see env_add), with a copy of our own environment
; (eg, COMMAND's PATH), or with nothing if ours is too large.
;
; Inputs:
;	DS = CS = PSP
;
; Outputs:
;	ES = CS
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	main
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	env_init
	push	cs
	pop	es
	mov	di,offset env_buf	; ES:DI -> master environment
	mov	ax,ds:[PSP_ENVSEG]
	test	ax,ax			; do we have an environment?
	jz	ei3			; no
	push	ds
	mov	ds,ax
	sub	si,si			; DS:SI -> our environment
ei1:	cmp	byte ptr [si],0		; its end?
	je	ei2			; yes
ei1a:	lodsb				; no, so copy a string
	stosb
	cmp	di,offset env_buf + ENV_MAX - 1
	jae	ei1b			; it's too large
	test	al,al
	jnz	ei1a
	jmp	ei1
ei1b:	mov	di,offset env_buf	; (so none of it)
ei2:	pop	ds
ei3:	mov	byte ptr [di],0		; the final null
	sub	di,offset env_buf
	mov	[env_len],di		; (without the final null)
	ret
ENDPROC	env_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; env_add
;
; Adds the variables of the master environment (see env_set) to a copy of a
; program's environment, except any that it already has (eg, the PATH that
; COMMAND gives every program).
;
; Inputs:
;	ES:DI -> the end of the copy (after its final null, or 0 if it's empty)
;
; Outputs:
;	DI -> the end of the copy (after its final null)
;
; Modifies:
;	AX, DI
;
; Called by:
;	exec_env
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	env_add
	cmp	cs:[env_len],0		; anything to add?
	je	ea9			; no
	push	si
	push	ds
	push	cs
	pop	ds
	ASSUME	DS:CODE
	test	di,di			; anything in the copy?
	jz	ea1			; no
	dec	di			; ES:DI -> its final null
ea1:	mov	si,offset env_buf	; DS:SI -> master environment
ea2:	cmp	byte ptr [si],0		; its end?
	je	ea8			; yes
	call	env_has			; does the copy have this variable?
	jnc	ea4			; yes, so skip it
ea3:	lodsb				; no, so add it
	stosb
	test	al,al
	jnz	ea3
	jmp	ea2
ea4:	lodsb
	test	al,al
	jnz	ea4
	jmp	ea2
ea8:	stosb				; the final null (AL = 0)
	pop	ds
	ASSUME	DS:NOTHING
	pop	si
ea9:	ret
ENDPROC	env_add

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; env_has
;
; Checks a copy of an environment for a variable (by name).
;
; Inputs:
;	DS:SI -> the variable ("name=value")
;	ES:DI -> the end of the copy (which starts at 0)
;
; Outputs:
;	Carry clear if the copy has the variable, set if not
;
; Modifies:
;	AX
;
; Called by:
;	env_add
;
DEFPROC	env_has
	push	bx
	push	cx
	push	dx
	push	di
	mov	dx,di			; DX = the end of the copy
	sub	bx,bx			; ES:BX -> its first variable
eh1:	cmp	bx,dx			; any more?
	jae	eh8			; no
	push	si
	mov	di,bx
eh2:	lodsb				; compare the names (through "=")
	cmp	al,es:[di]
	jne	eh3
	test	al,al
	jz	eh3
	inc	di
	cmp	al,'='
	jne	eh2
	pop	si			; the same (carry clear)
	jmp	short eh9
eh3:	pop	si
	mov	di,bx
	mov	cx,dx
	sub	cx,di
	mov	al,0
	repne	scasb			; skip the copy's variable
	mov	bx,di
	jmp	eh1
eh8:	stc
eh9:	pop	di
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	env_has

CODE	ENDS

	end	main
