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
; programs' argv[0]), and if there's a CD-ROM drive, the MSCDEX functions
; that CD-ROM programs use to find it, check its version, and send it device
; requests (eg, for its audio, which BASIC-DOS doesn't play).  In real mode,
; or in a V86 machine, we hook INT 21h and 2Fh to provide them (on a stack of
; our own for DOS_PSP_EXEC3, since a caller's stack can be small), and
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
;
	DOSPSP equ 1
	DOSFUNC equ 1
	DOSFFB equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	parser.inc
	include	dev.inc
	include	cpu.inc

OVL_STACK	equ	512		; the INT 21h hook's stack
OVL_RELOCS	equ	64		; relocations read at a time
DOS_STACK	equ	1024		; our own stack (with EXEC's frames)
TAIL_LEN	equ	size PSP - PSP_CMDTAIL	; a command tail's buffer
EX_NAMELEN	equ	160		; room for a program's full name
BAT_MAX		equ	6		; batch files that CALL can nest
BAT_LEN	equ	128		; a batch file line (DOS allows 127)
BAT_NAMELEN	equ	96		; room for a batch file's full name
BAT_PFXLEN	equ	64		; room for a FOR item's file spec
ENV_MAX		equ	1024		; the master environment's size
HEAP_LEN	equ	size EPB + TAIL_LEN + size EXEHDR + OVL_RELOCS*4 + \
			OVL_STACK + DOS_STACK + BAT_MAX*size BATCTX + \
			BAT_LEN+1 + BAT_LEN*6 + size FFB + ENV_MAX

BATCTX		struc			; a running batch file (see bat_start)
BC_PSP		dw	?		; COMMAND's PSP (which runs it)
BC_POS		dd	?		; the position of its next line
BC_SHIFT	db	?		; SHIFTs so far
BC_FORVAR	db	?		; FOR's variable (0 if no FOR)
BC_FIND		db	?		; FOR: 1 while finding an item's files
BC_PFXLEN	db	?		; FOR: length of the item's path
BC_FORPTR	dw	?		; FOR: the next item (in BC_FOR)
BC_FORCMD	dw	?		; FOR: the command (in BC_FOR)
BC_DTA		db	size FFB dup (?); FOR: the item's FFB (see for_next)
BC_PFX		db	BAT_PFXLEN dup (?); FOR: the item (a file spec)
BC_FOR		db	BAT_LEN dup (?); FOR: its items and its command
BC_NAME		db	BAT_NAMELEN dup (?); the file's full name
BC_ARGS		db	BAT_LEN dup (?); its command line (%0 first)
BATCTX		ends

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

CODE    SEGMENT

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
; In real or V86 mode, hook INT 21h and 2Fh (for MSCDEX's functions, if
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
m4:	DOSUTIL	GETCSN			; CL = our session
	mov	[bat_sess],cl
	call	env_init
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
; that EXEC builds from it (EPB_FCB1 offset -1).  It's in the root of the
; system drive (as COMMAND's own COMSPEC says), which we use rather than
; COMSPEC, since a V86 machine that START runs has no environment.
;
m5:	mov	ax,DOS_MSC_GETPCH
	int	21h			; DL = path char, DH = system drive
	mov	bx,offset CMD_PATH
	mov	[bx],dh
	mov	[bx+2],dl
	xchg	dx,bx			; DS:DX -> COMMAND's name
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
; DOS_PSP_RETCODE notes a program that CTRL-C ended (see bat_next); and every
; other function goes to BASIC-DOS.
;
; Inputs:
;	AX = DOS function (and any other registers it takes)
;
; Outputs:
;	For DOS_PSP_EXEC, EXEC1, EXEC3, and EXEC6, carry set if error (AX =
;	error code); for DOS_MSC_GETVER, AL = major and AH = minor version (if
;	one was given); for DOS_PSP_RETCODE, AL = exit code and AH = exit type
;
; Modifies:
;	AX (for DOS_PSP_EXEC, EXEC1, EXEC3, EXEC6, DOS_MSC_GETVER, and
;	DOS_PSP_RETCODE)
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
	cmp	ah,DOS_MSC_GETVER	; get the version?
	jne	i1			; no
	cmp	cs:[dos_ver],0		; were we given one?
	jne	i2			; yes
i1:	jmp	cs:[old21]		; no, so BASIC-DOS does it
i2:	pushf
	call	cs:[old21]		; BX and CX as BASIC-DOS returns them
	mov	ax,cs:[dos_ver]		; AL = major, AH = minor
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

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_func
;
; Does a batch file function for COMMAND (see MSBAT_START and MSBAT_NEXT in
; devapi.inc), if it's in our session (in real mode, our vectors are every
; session's), after dropping the batch files of any COMMAND that has ended
; (see bat_drop).
;
; Inputs:
;	AL = 0 (MSBAT_START) or 1 (MSBAT_NEXT), and the function's registers
;
; Outputs:
;	As the function says, or carry set if we don't do it
;
; Modifies:
;	AX
;
; Called by:
;	int2f
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	bat_func
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	push	ds
	push	es
	push	ax
	push	cx
	DOSUTIL	GETCSN			; CL = current session
	cmp	cl,cs:[bat_sess]	; ours?
	pop	cx
	pop	ax
	stc
	jne	bf9			; no
	mov	bp,ds			; BP = the caller's DS
	push	cs
	pop	ds
	ASSUME	DS:CODE
	push	ax
	mov	ah,DOS_PSP_GET
	int	21h			; BX = the caller's (COMMAND's) PSP
	mov	[bat_psp],bx
	push	cx
	push	dx
	push	si
	call	bat_drop		; drop any ended COMMAND's batch files
	pop	si
	pop	dx
	pop	cx
	pop	ax
	test	al,al			; MSBAT_START?
	jnz	bf1			; no
	call	bat_start
	jmp	short bf9
bf1:	cmp	al,MSBAT_NEXT AND 0FFh
	stc
	jne	bf9
	call	bat_next
bf9:	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	bat_func

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_drop
;
; Drops every newest batch file whose COMMAND is neither the caller nor one
; of its parents (eg, a COMMAND that a batch file's program ran, which ended
; while running a batch file of its own), since that COMMAND has ended.
;
; Inputs:
;	bat_psp = the caller's PSP
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	bat_func, bat_next
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	bat_drop
	push	es
bd1:	mov	si,[bat_top]
	test	si,si			; any batch file?
	jz	bd9			; no
	mov	ax,[si].BC_PSP		; AX = its COMMAND's PSP
	mov	dx,[bat_psp]
	mov	cx,16			; (parents to check, at most)
bd2:	cmp	dx,ax			; is it the caller or a parent?
	je	bd9			; yes
	test	dx,dx
	jz	bd3
	mov	es,dx
	mov	dx,es:[PSP_PARENT]	; DX = the next parent
	loop	bd2
bd3:	call	bat_pop			; no
	jmp	bd1
bd9:	pop	es
	ret
ENDPROC	bat_drop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_end
;
; Ends the caller's batch processing (eg, after CTRL-C, or a GOTO with no
; such label): each of its batch files ends (see bat_pop).
;
; Inputs:
;	bat_psp = the caller's PSP
;
; Outputs:
;	Carry set (so that bat_next has no command)
;
; Modifies:
;	AX, SI
;
; Called by:
;	bat_ask, bat_next, dispatch
;
DEFPROC	bat_end
	mov	ax,[bat_psp]
be1:	mov	si,[bat_top]
	test	si,si			; any batch file?
	jz	be9			; no
	cmp	[si].BC_PSP,ax		; the caller's?
	jne	be9			; no
	call	bat_pop
	jmp	be1
be9:	stc
	ret
ENDPROC	bat_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_pop
;
; Ends the newest batch file (eg, at its end), so the batch file that CALLed
; it, if any, continues; once none is left, ECHO is on again, as in DOS.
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
;	bat_drop, bat_end, bat_next
;
DEFPROC	bat_pop
	sub	[bat_top],size BATCTX
	dec	[bat_cnt]		; any left?
	jnz	bp9			; yes
	mov	[bat_top],0		; no
	mov	[bat_echo],1
	mov	[bat_pend],0
bp9:	ret
ENDPROC	bat_pop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_start (REG_AX = 0BD00h)
;
; Starts a batch file for COMMAND (MSBAT_START): if the caller is running a
; batch file, and its last command wasn't CALL, the new one replaces it (as
; DOS chains to it); otherwise, it's a new batch file, which ends before any
; batch file that CALLed it (or ran the program that ran COMMAND) continues.
;
; Inputs:
;	BX = COMMAND's PSP
;	BP:SI -> the batch file's full name
;	BP:DX -> the command line (from the file's name, as typed, to a CR or
;	a null)
;
; Outputs:
;	Carry clear if successful, set if not (eg, too many CALLs)
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	bat_func
;
DEFPROC	bat_start
	mov	al,0
	mov	[bat_brk],al
	xchg	al,[bat_call]		; AL = 1 if it's a CALL
	mov	di,[bat_top]
	test	di,di			; is a batch file running?
	jz	bs1			; no
	cmp	[di].BC_PSP,bx		; the caller's?
	jne	bs1a			; no
	test	al,al			; is it CALLing this one?
	jz	bs2			; no, so this one replaces it
	jmp	short bs1a
bs1:	mov	di,offset bat_ctxs - size BATCTX
bs1a:	cmp	[bat_cnt],BAT_MAX	; room for another?
	cmc
	jc	bs9			; no
	inc	[bat_cnt]
	add	di,size BATCTX		; DI -> its BATCTX
bs2:	mov	[bat_top],di
	push	cs
	pop	es			; ES:DI -> BATCTX
	mov	[di].BC_PSP,bx
	sub	ax,ax
	mov	word ptr [di].BC_POS,ax
	mov	word ptr [di].BC_POS+2,ax
	mov	[di].BC_SHIFT,al
	mov	[di].BC_FORVAR,al
	push	di
	push	dx
	push	ds
	mov	ds,bp
	ASSUME	DS:NOTHING
	lea	di,[di].BC_NAME
	call	qual_name		; its full name (so CD can't lose it)
	pop	ds
	ASSUME	DS:CODE
	pop	dx
	pop	di
	lea	di,[di].BC_ARGS
	mov	si,dx			; BP:SI -> command line
	mov	cx,BAT_LEN - 1
	push	ds
	mov	ds,bp
	ASSUME	DS:NOTHING
bs4:	lodsb				; copy the command line
	cmp	al,CHR_RETURN
	je	bs5
	test	al,al
	jz	bs5
	stosb
	loop	bs4
bs5:	mov	al,0
	stosb				; (carry clear)
	pop	ds
	ASSUME	DS:CODE
bs9:	ret
ENDPROC	bat_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_next (REG_AX = 0BD01h)
;
; Gets the next command of the newest batch file for COMMAND (MSBAT_NEXT):
; reads its lines (or makes its FOR's next command; see for_next), replacing
; %0-%9 and %name% (see expand), skipping labels, and running batch commands
; itself (see dispatch), until there's a command for COMMAND to run, which is
; also displayed with the prompt first, unless ECHO is off (or the line
; starts with "@").  Since we run a batch command once it's been displayed,
; such a line returns MSBAT_ECHO alone, and is run on the next call
; (bat_pend).  At the end of a batch file, the one that CALLed it continues.
;
; If CTRL-C ended the last command (or a program; see int21), we ask whether
; to end batch processing, as DOS does.
;
; Inputs:
;	CL = ERRORLEVEL
;	CH = 1 if CTRL-C ended the last command, or 0
;	ES:DI -> INPBUF for the command
;
; Outputs:
;	If carry clear, the command is in the INPBUF, and AL = MSBAT_ECHO,
;	MSBAT_RUN, or both; if carry set, there's no command
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	bat_func
;
DEFPROC	bat_next
	mov	[bat_inp]._OFF,di
	mov	[bat_inp]._SEG,es
	push	cs
	pop	es
	ASSUME	ES:CODE
	mov	bx,[bat_top]
	test	bx,bx			; is a batch file running?
	jz	bn0			; no
	mov	ax,[bat_psp]
	cmp	[bx].BC_PSP,ax		; the caller's?
	je	bn0a			; yes
bn0:	stc				; no (eg, a parent's)
	ret
bn0a:	mov	[bat_err],cl
	mov	al,0
	mov	[bat_call],al
	xchg	al,[bat_brk]
	or	al,ch			; did CTRL-C end the last command?
	jz	bn1			; no
	call	bat_ask			; end batch processing?
	jnc	bn1			; no
	ret
bn1:	mov	si,offset bat_line
	mov	al,0
	xchg	al,[bat_pend]		; was the line displayed?
	test	al,al
	jnz	bn6			; yes, so run it
bn2:	mov	bx,[bat_top]
	test	bx,bx			; is a batch file still running?
	jz	bn0			; no
	mov	ax,[bat_psp]
	cmp	[bx].BC_PSP,ax		; the caller's?
	jne	bn0			; no (eg, a parent's)
	cmp	[bx].BC_FORVAR,0	; is it running a FOR?
	je	bn3			; no
	call	for_next		; bat_line = its next command
	jnc	bn5
	jmp	bn2			; (the FOR is done)
bn3:	call	read_line		; SI -> its next line
	jnc	bn4
	test	al,al			; the end of the file?
	jz	bn3a			; yes
	jmp	bn7			; no, an error
bn3a:	call	bat_pop
	call	bat_drop		; (and any left by ended COMMANDs)
	jmp	bn2
bn4:	call	skip_sp
	cmp	byte ptr [si],':'	; a label?
	je	bn2			; yes
	cmp	byte ptr [si],0		; an empty line?
	je	bn2			; yes
	call	expand			; bat_line = the line, with %s replaced
bn5:	mov	si,offset bat_line
	mov	al,[bat_echo]
	cmp	byte ptr [si],'@'	; displayed?
	jne	bn5a			; yes, unless ECHO is off
	inc	si
	mov	al,0			; no
bn5a:	test	al,al
	jz	bn6
	call	set_inp			; display it first
	mov	[bat_pend],1		; and run it next time
	mov	al,MSBAT_ECHO
	clc
	ret
bn6:	call	dispatch		; run it (or have COMMAND run it)
	jc	bn9			; batch processing ended
	test	al,al			; a command for COMMAND?
	jz	bn2			; no
	clc
bn9:	ret
bn7:	PRINTF	<"Batch file missing",13,10>
	jmp	bat_end
ENDPROC	bat_next

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_ask
;
; Asks whether to end batch processing (after CTRL-C), as DOS does.
;
; Inputs:
;	None
;
; Outputs:
;	Carry set if batch processing ended, clear if not
;
; Modifies:
;	AX, DX
;
; Called by:
;	bat_next
;
DEFPROC	bat_ask
	PRINTF	<"Terminate batch job (Y/N)? ">
ba2:	mov	ah,DOS_TTY_IN
	int	21h			; AL = key
	and	al,NOT 20h		; (upper-case)
	cmp	al,'Y'
	je	ba3
	cmp	al,'N'
	jne	ba2
ba3:	push	ax
	PRINTF	<"%c",13,10>,ax
	pop	ax
	cmp	al,'Y'			; end it?
	jne	ba9			; no (carry clear)
	jmp	bat_end			; yes
ba9:	ret
ENDPROC	bat_ask

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_line
;
; Reads a batch file's next line (as DOS does, opening the file, reading
; from where the last line ended, and closing it again, so the file can
; change while it runs), up to a CR, LF, or CTRL-Z (or BAT_LEN characters).
;
; Inputs:
;	BX -> BATCTX
;
; Outputs:
;	If carry clear, SI -> the line (null-terminated, in bat_raw); if
;	carry set, AL = 0 at the end of the file, or 1 if it can't be read
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	bat_next, find_label
;
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:NOTHING
DEFPROC	read_line
	push	bx
	push	bx
	lea	dx,[bx].BC_NAME
	mov	ax,DOS_HDL_OPENRO
	int	21h			; open the file
	pop	si			; SI -> BATCTX
	jc	rl8
	xchg	bx,ax			; BX = handle
	mov	dx,word ptr [si].BC_POS
	mov	cx,word ptr [si].BC_POS+2
	mov	ax,DOS_HDL_SEEKBEG
	int	21h			; seek to the line
	jc	rl7
	mov	dx,offset bat_raw
	mov	cx,BAT_LEN
	mov	ah,DOS_HDL_READ
	int	21h			; AX = bytes read
	jc	rl7
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	cx			; CX = bytes read
	xchg	bx,si			; BX -> BATCTX
	mov	si,offset bat_raw	; SI -> the line
	mov	di,si			; DI -> its next character
	mov	al,0			; AL = 0 (the end of the file)
	jcxz	rl9			; nothing left
	cmp	byte ptr [si],CHR_CTRLZ	; DOS's end of file?
	je	rl9			; yes
rl2:	mov	al,[di]
	cmp	al,CHR_RETURN
	je	rl3
	cmp	al,CHR_LINEFEED
	je	rl3
	cmp	al,CHR_CTRLZ		; (the line ends, but not the file)
	je	rl4
	inc	di
	loop	rl2
	jmp	short rl4		; (no end in BAT_LEN characters)
rl3:	mov	byte ptr [di],0		; end the line
	inc	di			; (and use the CR or LF)
	cmp	al,CHR_RETURN		; a CR?
	jne	rl5			; no
	dec	cx			; yes, so is an LF after it?
	jz	rl5			; no
	cmp	byte ptr [di],CHR_LINEFEED
	jne	rl5			; no
	inc	di			; yes (so use it too)
	jmp	short rl5
rl4:	mov	byte ptr [di],0		; end the line (bat_raw has room)
rl5:	mov	cx,di
	sub	cx,si			; CX = characters used
	add	word ptr [bx].BC_POS,cx
	adc	word ptr [bx].BC_POS+2,0
	clc
	pop	bx
	ret
rl7:	mov	ah,DOS_HDL_CLOSE
	int	21h
rl8:	mov	al,1			; AL = 1 (it can't be read)
rl9:	stc
	pop	bx
	ret
ENDPROC	read_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; expand
;
; Copies a batch file line to bat_line with its batch file arguments (%0-%9,
; after any SHIFTs) and environment variables (%name%, from the master
; environment) replaced, "%%" as "%", and any other "%" dropped, as DOS does.
;
; Inputs:
;	SI -> the line (null-terminated)
;
; Outputs:
;	bat_line = the expanded line (null-terminated)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	bat_next
;
DEFPROC	expand
	mov	di,offset bat_line
ex1:	mov	dx,offset bat_line + BAT_LEN*2 - 1
	cmp	di,dx			; any room left?
	jae	ex9			; no
	lodsb
	test	al,al			; the end of the line?
	jz	ex9			; yes
	cmp	al,'%'
	jne	ex8
	lodsb
	cmp	al,'%'			; "%%"?
	je	ex8			; yes (so a "%")
	mov	ah,al
	sub	ah,'0'
	cmp	ah,9			; "%0" through "%9"?
	ja	ex3			; no
	call	get_arg			; yes (DX = the end of the room)
	jmp	ex1
ex3:	dec	si			; SI -> the variable's name
	mov	bx,si
ex4:	lodsb
	test	al,al			; a "%" after it?
	jz	ex7			; no (so the "%" is dropped)
	cmp	al,'%'
	jne	ex4
	mov	cx,si
	dec	cx
	sub	cx,bx			; CX = the name's length
	push	dx
	call	env_find		; DX -> "name=value"
	mov	ax,dx
	pop	dx
	jc	ex1			; no such variable (so nothing)
	push	si
	xchg	si,ax
	add	si,cx
	inc	si			; SI -> its value
	call	str_copy
	pop	si
	jmp	ex1
ex7:	mov	si,bx			; (continue after the "%")
	jmp	ex1
ex8:	stosb
	jmp	ex1
ex9:	mov	byte ptr [di],0
	ret
ENDPROC	expand

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_arg
;
; Copies a batch file argument (a word of its command line, which starts with
; its name, as typed, and whose words are separated by DOS's delimiters; see
; chk_delim), after any SHIFTs; there's nothing for an argument past the end.
;
; Inputs:
;	AH = argument # (0-9)
;	DI -> where it goes
;	DX -> the end of the room for it
;
; Outputs:
;	DI -> the end of the copy
;
; Modifies:
;	AX, BX, DI
;
; Called by:
;	expand
;
DEFPROC	get_arg
	push	si
	mov	bx,[bat_top]
	add	ah,[bx].BC_SHIFT	; AH = argument # after SHIFTs
	jc	ga9			; (too many SHIFTs)
	lea	si,[bx].BC_ARGS
ga1:	lodsb				; skip any delimiters
	test	al,al			; any more words?
	jz	ga9			; no
	call	chk_delim
	je	ga1
	dec	si			; SI -> the next word
	test	ah,ah			; is it this one?
	jz	ga3			; yes
ga2:	lodsb				; no, so skip it
	test	al,al
	jz	ga9
	call	chk_delim
	jne	ga2
	dec	ah
	jmp	ga1
ga3:	lodsb				; copy it
	call	chk_delim		; (which includes a null)
	je	ga9
	cmp	di,dx			; any room left?
	jae	ga9			; no
	stosb
	jmp	ga3
ga9:	pop	si
	ret
ENDPROC	get_arg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_delim
;
; Checks for one of DOS's delimiters between a batch file's words: a space,
; a tab, a comma, a semicolon, or an equal sign (or a null, which ends the
; line).
;
; Inputs:
;	AL = character
;
; Outputs:
;	ZF set if it's a delimiter
;
; Modifies:
;	None
;
; Called by:
;	find_label, for_next, get_arg, match_word
;
DEFPROC	chk_delim
	push	cx
	push	di
	mov	di,offset DELIMS
	mov	cx,DELIMS_LEN
	repne	scasb
	pop	di
	pop	cx
	ret
ENDPROC	chk_delim

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; skip_sp
;
; Skips spaces and tabs.
;
; Inputs:
;	SI -> text
;
; Outputs:
;	SI -> the first other character
;
; Modifies:
;	SI
;
; Called by:
;	bat_next, dispatch, do_echo, do_for, do_if, do_path, do_set,
;	find_label
;
DEFPROC	skip_sp
sp1:	cmp	byte ptr [si],CHR_SPACE
	je	sp2
	cmp	byte ptr [si],CHR_TAB
	jne	sp9
sp2:	inc	si
	jmp	sp1
sp9:	ret
ENDPROC	skip_sp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; match_word
;
; Checks whether text starts with a word (in any case), followed by a
; delimiter (see chk_delim), a period, or a slash (eg, "ECHO." or "CD\").
;
; Inputs:
;	SI -> text
;	DI -> the word (its length, and then its upper-case characters)
;
; Outputs:
;	ZF set (and SI -> what follows it) if it matches; otherwise, ZF
;	clear (and SI unchanged)
;
; Modifies:
;	AX, SI
;
; Called by:
;	dispatch, do_echo, do_for, do_if
;
DEFPROC	match_word
	push	cx
	push	di
	push	si
	mov	cl,[di]
	mov	ch,0			; CX = its length
	inc	di
mw1:	lodsb
	call	to_upper
	cmp	al,[di]
	jne	mw8
	inc	di
	loop	mw1
	mov	al,[si]
	cmp	al,'.'
	je	mw7
	cmp	al,'/'
	je	mw7
	call	chk_delim		; a delimiter after it?
	jne	mw8			; no
mw7:	pop	ax			; (discard the original SI)
	cmp	al,al			; ZF set
	jmp	short mw9
mw8:	pop	si			; ZF clear
mw9:	pop	di
	pop	cx
	ret
ENDPROC	match_word

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; to_upper
;
; Converts a lower-case letter to upper case.
;
; Inputs:
;	AL = character
;
; Outputs:
;	AL = character (upper case, if it's a letter)
;
; Modifies:
;	AL
;
; Called by:
;	env_find, env_set, find_label, match_word
;
DEFPROC	to_upper
	cmp	al,'a'
	jb	tu9
	cmp	al,'z'
	ja	tu9
	sub	al,20h
tu9:	ret
ENDPROC	to_upper

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; str_copy
;
; Copies a null-terminated string (without its null), as far as there's room.
;
; Inputs:
;	SI -> string
;	DI -> where it goes
;	DX -> the end of the room for it
;
; Outputs:
;	DI -> the end of the copy
;
; Modifies:
;	AL, SI, DI
;
; Called by:
;	dispatch, do_echo, expand, for_next, set_path
;
DEFPROC	str_copy
sc1:	cmp	di,dx			; any room left?
	jae	sc9			; no
	lodsb
	test	al,al
	jz	sc9
	stosb
	jmp	sc1
sc9:	ret
ENDPROC	str_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; env_find
;
; Finds a variable (by name, in any case) in the master environment.
;
; Inputs:
;	BX -> its name
;	CX = the name's length
;
; Outputs:
;	If carry clear, DX -> the variable ("name=value"); otherwise, there's
;	no such variable
;
; Modifies:
;	AX, DX
;
; Called by:
;	do_path, env_set, expand
;
DEFPROC	env_find
	push	cx
	push	si
	push	di
	mov	di,offset env_buf
	jcxz	ef8			; (no name)
ef1:	cmp	byte ptr [di],0		; the end of the environment?
	je	ef8			; yes
	mov	dx,di
	mov	si,bx
	push	cx
ef2:	lodsb
	call	to_upper
	cmp	al,[di]
	jne	ef3
	inc	di
	loop	ef2
	cmp	byte ptr [di],'='	; the end of the variable's name?
ef3:	pop	cx
	je	ef9			; yes (carry clear)
	mov	di,dx
	mov	al,0
	push	cx
	mov	cx,ENV_MAX
	repne	scasb			; skip the variable
	pop	cx
	jmp	ef1
ef8:	stc
ef9:	pop	di
	pop	si
	pop	cx
	ret
ENDPROC	env_find

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; env_set
;
; Sets a variable in the master environment (SET), whose name is converted to
; upper case, replacing any it had, or removing it, if the value is empty.
;
; Inputs:
;	BX -> its name (which is converted to upper case)
;	CX = the name's length
;	SI -> its value (null-terminated)
;
; Outputs:
;	Carry set if there's no room for it (which is reported)
;
; Modifies:
;	AX, DX, DI
;
; Called by:
;	do_path, do_set
;
DEFPROC	env_set
	push	cx
	push	si
	mov	di,bx
es1:	mov	al,[di]			; the name in upper case
	call	to_upper
	stosb
	loop	es1
	pop	si
	pop	cx
	call	env_find		; DX -> the variable, if any
	jc	es3
	push	cx
	push	si
	mov	si,dx
	mov	di,dx
es2:	lodsb				; SI -> what follows the variable
	test	al,al
	jnz	es2
	mov	cx,offset env_buf + 1
	add	cx,[env_len]
	sub	cx,si			; CX = what follows it (with the null)
	mov	ax,si
	sub	ax,di
	sub	[env_len],ax
	rep	movsb			; remove the variable
	pop	si
	pop	cx
es3:	cmp	byte ptr [si],0		; an empty value?
	je	es9			; yes (carry clear)
	mov	di,si
	mov	al,0
	push	cx
	mov	cx,ENV_MAX
	repne	scasb
	pop	cx
	sub	di,si			; DI = the value's length + 1
	add	di,cx
	add	di,[env_len]
	cmp	di,ENV_MAX - 2		; room for "name=value", and the end?
	jbe	es4			; yes
	PRINTF	<"Out of environment space",13,10>
	stc
	ret
es4:	push	cx
	push	si
	mov	di,offset env_buf
	add	di,[env_len]
	mov	si,bx
	rep	movsb			; name
	mov	al,'='
	stosb
	pop	si
	push	si
es5:	lodsb				; value
	stosb
	test	al,al
	jnz	es5
	stosb				; the environment's final null
	dec	di
	sub	di,offset env_buf
	mov	[env_len],di		; (carry clear)
	pop	si
	pop	cx
es9:	ret
ENDPROC	env_set

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_inp
;
; Stores a command in COMMAND's INPBUF (see bat_next), as DOS_TTY_INPUT
; would, as far as there's room.
;
; Inputs:
;	SI -> the command (null-terminated)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	bat_next, dispatch, do_echo, set_path
;
DEFPROC	set_inp
	push	es
	les	di,[bat_inp]		; ES:DI -> INPBUF
	mov	cl,es:[di].INP_MAX
	mov	ch,0
	dec	cx			; (room for the CR)
	push	di
	lea	di,[di].INP_DATA
	mov	dx,di
si1:	lodsb
	test	al,al
	jz	si2
	stosb
	loop	si1
si2:	mov	byte ptr es:[di],CHR_RETURN
	sub	di,dx
	xchg	ax,di			; AL = its length
	pop	di
	mov	es:[di].INP_CNT,al
	pop	es
	ret
ENDPROC	set_inp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_dta
;
; Finds a file (DOS_DSK_FFIRST, for a normal file) or the next one
; (DOS_DSK_FNEXT), with an FFB of our own as the DTA, keeping the caller's.
;
; Inputs:
;	AH = DOS_DSK_FFIRST (DX -> file spec) or DOS_DSK_FNEXT
;	DI -> FFB
;
; Outputs:
;	Carry clear if a file was found (in the FFB), set if not
;
; Modifies:
;	AX
;
; Called by:
;	do_if, for_next
;
DEFPROC	find_dta
	push	bx
	push	cx
	push	dx
	push	es
	push	ax
	push	dx
	mov	ah,DOS_DSK_GETDTA
	int	21h			; ES:BX = the caller's DTA
	mov	dx,di
	mov	ah,DOS_DSK_SETDTA
	int	21h			; DTA = our FFB
	pop	dx
	pop	ax
	sub	cx,cx			; CX = 0 (normal files)
	int	21h			; find the file
	pushf
	push	ds
	push	es
	pop	ds
	mov	dx,bx
	mov	ah,DOS_DSK_SETDTA
	int	21h			; restore the caller's DTA
	pop	ds
	popf
	pop	es
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	find_dta

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_label
;
; Finds the line after a batch file's label (GOTO), comparing up to eight
; characters in any case, as DOS does, so that its next line follows it, and
; ends any FOR.
;
; Inputs:
;	SI -> the label (without its ":")
;
; Outputs:
;	Carry clear if found, set if not
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	dispatch
;
DEFPROC	find_label
	mov	bx,[bat_top]
	sub	ax,ax
	mov	[bx].BC_FORVAR,al
	mov	word ptr [bx].BC_POS,ax
	mov	word ptr [bx].BC_POS+2,ax
	mov	di,si			; DI -> the label
fl1:	push	di
	call	read_line		; SI -> the next line
	pop	di
	jc	fl9			; no more (or it can't be read)
	call	skip_sp
	cmp	byte ptr [si],':'	; a label?
	jne	fl1			; no
	inc	si
	mov	dx,di
	mov	cx,8			; (the characters that count)
fl2:	mov	al,[di]
	call	to_upper
	mov	ah,al
	lodsb
	call	to_upper
	call	chk_delim		; the end of the line's label?
	je	fl3			; yes
	cmp	al,ah			; no, so the same character?
	jne	fl4			; no
	inc	di
	loop	fl2
	jmp	short fl8		; the same 8 characters
fl3:	mov	al,ah
	call	chk_delim		; the end of the label too?
	je	fl8			; yes
fl4:	mov	di,dx
	jmp	fl1
fl8:	clc
fl9:	ret
ENDPROC	find_label

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dispatch
;
; Runs a batch file's command: a batch command (see BAT_CMDS) runs here (eg,
; SHIFT, CALL, GOTO, and PAUSE, and do_echo, do_for, do_if, do_path, and
; do_set), and so do BREAK, CTTY, PROMPT, and VERIFY, which do nothing; DOS's
; names for some of COMMAND's commands (CHDIR, MKDIR, RMDIR, RENAME, and
; ERASE) become COMMAND's (CD, MD, RD, REN, and DEL); and COMMAND runs any
; other command, as typed.
;
; Inputs:
;	SI -> the command (null-terminated)
;
; Outputs:
;	Carry set if batch processing ended; otherwise, AL = MSBAT_RUN if the
;	command (in COMMAND's INPBUF) is COMMAND's to run, or 0 if it ran here
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS (via dp3, via dp4, via dp5, via dp6, via dp7, via dp7a, via
;	dp7b, via dp7c, via dp7d, via dp9), bat_next, do_if
;
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:NOTHING
DEFPROC	dispatch
	call	skip_sp
	mov	di,offset BAT_CMDS
dp1:	mov	al,[di]
	test	al,al			; the end of the table?
	jnz	dp1a			; no
	jmp	dp8			; yes, so COMMAND runs it
dp1a:	call	match_word		; is it this batch command?
	je	dp2			; yes
	mov	al,[di]
	cbw
	add	di,ax
	add	di,3			; DI -> the next one
	jmp	dp1
dp2:	mov	al,[di]
	cbw
	add	di,ax
	jmp	word ptr [di+1]		; (SI -> what follows its name)
dp3:	mov	bx,[bat_top]		; SHIFT
	inc	[bx].BC_SHIFT
	jmp	dp9
dp4:	call	skip_sp			; CALL
	cmp	byte ptr [si],0		; anything to call?
	jne	dp4a			; yes
	jmp	dp9
dp4a:	mov	[bat_call],1		; (see bat_start)
	jmp	dp8
dp5:	call	skip_sp			; GOTO
	cmp	byte ptr [si],':'
	jne	dp5a
	inc	si
dp5a:	call	find_label
	jnc	dp9
	PRINTF	<"Label not found",13,10>
	jmp	bat_end
dp6:	PRINTF	<"Press any key to continue . . . ">	; PAUSE
	mov	ah,DOS_TTY_READ
	int	21h
	PRINTF	<13,10>
	jmp	short dp9
dp7:	mov	dx,offset STR_CD	; CHDIR
	jmp	short dp7e
dp7a:	mov	dx,offset STR_MD	; MKDIR
	jmp	short dp7e
dp7b:	mov	dx,offset STR_RD	; RMDIR
	jmp	short dp7e
dp7c:	mov	dx,offset STR_REN	; RENAME
	jmp	short dp7e
dp7d:	mov	dx,offset STR_DEL	; ERASE
dp7e:	mov	di,offset bat_out
	push	si
	mov	si,dx
	mov	dx,offset bat_out + BAT_LEN*4 - 1
	call	str_copy		; COMMAND's name
	pop	si
	call	str_copy		; and the rest of the command
	mov	byte ptr [di],0
	mov	si,offset bat_out
dp8:	call	set_inp			; for COMMAND to run
	mov	al,MSBAT_RUN
	clc
	ret
dp9:	mov	al,0			; (BREAK, CTTY, PROMPT, REM, VERIFY)
	clc
	ret
ENDPROC	dispatch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_echo
;
; Runs ECHO: alone, it displays whether ECHO is on, ECHO ON and ECHO OFF turn
; it on and off, and with any other text, COMMAND displays the text with
; PRINT (eg, PRINT "text"), including any redirection (eg, ECHO text >> FILE
; becomes PRINT "text" :>> FILE) or pipe, and "ECHO." displays a blank line.
;
; Inputs:
;	SI -> what follows ECHO
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_echo
	mov	al,[si]
	cmp	al,'.'			; "ECHO." (a blank line)?
	jne	ec0			; no
	jmp	ec8
ec0:	cmp	al,CHR_SPACE		; skip one delimiter, as DOS does
	je	ec1
	cmp	al,CHR_TAB
	jne	ec2
ec1:	inc	si
ec2:	mov	bx,si			; BX -> the text
	call	skip_sp
	cmp	byte ptr [si],0		; any text?
	jne	ec3			; yes
	mov	ax,offset STR_ON
	cmp	[bat_echo],0
	jne	ec2a
	mov	ax,offset STR_OFF
ec2a:	PRINTF	<"ECHO is %s",13,10>,ax
	jmp	ec9
ec3:	mov	dl,1
	mov	di,offset KW_ON
	call	match_word		; "ON"?
	je	ec4			; yes
	dec	dx
	mov	di,offset KW_OFF
	call	match_word		; "OFF"?
	jne	ec5			; no
ec4:	call	skip_sp
	cmp	byte ptr [si],0		; and nothing else?
	jne	ec5			; no (so it's text)
	mov	[bat_echo],dl
	jmp	short ec9
ec5:	mov	di,offset bat_out
	mov	dx,offset bat_out + BAT_LEN*4 - 16
	mov	si,offset STR_PRINTQ
	call	str_copy		; 'PRINT "'
	mov	si,bx			; SI -> the text
ec6:	cmp	di,dx			; any room left?
	jae	ec7			; no
	lodsb
	test	al,al			; the end of the text?
	jz	ec7			; yes
	cmp	al,'>'			; output redirection?
	je	ec6b			; yes
	cmp	al,'|'			; a pipe?
	je	ec6c			; yes
	cmp	al,'<'			; input redirection?
	je	ec7			; yes (which ECHO ignores)
	cmp	al,'"'			; a quotation mark?
	jne	ec6a			; no
	push	si
	mov	si,offset STR_QUOTE
	call	str_copy		; '"+CHR$(34)+"'
	pop	si
	jmp	ec6
ec6a:	stosb
	jmp	ec6
ec6b:	mov	al,'"'
	stosb
	mov	ax,(':' SHL 8) OR CHR_SPACE
	stosw				; '" :' (for ">" or ">>")
	jmp	short ec6d
ec6c:	mov	ax,(CHR_SPACE SHL 8) OR '"'
	stosw				; '" ' (for "|")
ec6d:	dec	si			; SI -> the symbol
	mov	dx,offset bat_out + BAT_LEN*4 - 1
	call	str_copy		; and the rest
	jmp	short ec7a
ec7:	mov	al,'"'
	stosb
ec7a:	mov	byte ptr [di],0
	mov	si,offset bat_out
	jmp	short ec8a
ec8:	mov	si,offset STR_PRINT	; "PRINT"
ec8a:	call	set_inp			; for COMMAND to run
	mov	al,MSBAT_RUN
	clc
	ret
ec9:	mov	al,0
	clc
	ret
ENDPROC	do_echo

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_set
;
; Runs SET: alone, it displays the master environment, and SET name=value
; sets a variable in it (see env_set); for PATH, COMMAND also sets PATH$
; (see set_path).
;
; Inputs:
;	SI -> what follows SET
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_set
	call	skip_sp
	cmp	byte ptr [si],0		; anything?
	jne	se2			; yes
	mov	si,offset env_buf	; no, so display the environment
se1:	cmp	byte ptr [si],0		; its end?
	je	se9			; yes
	push	si
	PRINTF	<"%s",13,10>,si
	pop	si
se1a:	lodsb
	test	al,al
	jnz	se1a
	jmp	se1
se2:	mov	bx,si			; BX -> the name
se3:	lodsb
	test	al,al			; an "="?
	jz	se8			; no
	cmp	al,'='
	jne	se3
	mov	cx,si
	dec	cx
	sub	cx,bx			; CX = the name's length
	jcxz	se8			; (no name)
	call	env_set			; set it (SI -> its value)
	jc	se9
	cmp	cx,4			; PATH?
	jne	se9
	cmp	word ptr [bx],'AP'
	jne	se9
	cmp	word ptr [bx+2],'HT'
	jne	se9
	jmp	set_path		; yes
se8:	PRINTF	<"Syntax error",13,10>
se9:	mov	al,0
	clc
	ret
ENDPROC	do_set

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_path
;
; Runs PATH: alone, it displays the master environment's PATH, and PATH path
; (or PATH=path, or PATH ; for none) sets it, as SET PATH=path does.
;
; Inputs:
;	SI -> what follows PATH
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_path
	call	skip_sp
	cmp	byte ptr [si],'='
	jne	pa1
	inc	si
	call	skip_sp
pa1:	mov	bx,offset STR_PATH
	mov	cx,4			; BX -> "PATH" (CX = its length)
	cmp	byte ptr [si],0		; anything?
	jne	pa2			; yes
	call	env_find		; DX -> "PATH=path"
	mov	ax,offset STR_NOPATH
	jc	pa1a
	xchg	ax,dx
pa1a:	PRINTF	<"%s",13,10>,ax
	jmp	short pa9
pa2:	cmp	word ptr [si],';'	; ";" alone?
	jne	pa3			; no
	inc	si			; yes (so no path)
pa3:	call	env_set
	jc	pa9
	jmp	set_path
pa9:	mov	al,0
	clc
	ret
ENDPROC	do_path

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_path
;
; Has COMMAND set PATH$ (PATH$="path"), so that it finds programs as the new
; PATH says.
;
; Inputs:
;	SI -> the path (null-terminated)
;
; Outputs:
;	As for dispatch (AL = MSBAT_RUN)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	do_path, do_set
;
DEFPROC	set_path
	mov	di,offset bat_out
	mov	dx,offset bat_out + BAT_LEN*4 - 2
	push	si
	mov	si,offset STR_PATHQ
	call	str_copy		; 'PATH$="'
	pop	si
	call	str_copy		; the path
	mov	ax,'"'
	stosw				; '"' (and a null)
	mov	si,offset bat_out
	call	set_inp			; for COMMAND to run
	mov	al,MSBAT_RUN
	clc
	ret
ENDPROC	set_path

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_if
;
; Runs IF [NOT] condition command, where the condition is ERRORLEVEL n (true
; if ERRORLEVEL is n or more), EXIST filespec (true if a file matches), or
; string1==string2 (true if they're the same, in the same case): if it's true
; (or false, with NOT), the command runs (see dispatch).
;
; Inputs:
;	SI -> what follows IF
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_if
	call	skip_sp
	sub	cx,cx			; CL = 1 for NOT, CH = 1 if true
	mov	di,offset KW_NOT
	call	match_word		; NOT?
	jne	cn1			; no
	inc	cx
	call	skip_sp
cn1:	mov	di,offset KW_ERRLVL
	call	match_word		; ERRORLEVEL?
	jne	cn3			; no
	call	skip_sp
	mov	bx,si
	sub	ax,ax			; AX = n
cn2:	mov	dl,[si]
	sub	dl,'0'
	cmp	dl,9			; a digit?
	ja	cn2a			; no
	inc	si
	test	ah,ah			; (already more than 255?)
	jnz	cn2			; yes
	mov	dh,10
	mul	dh
	add	al,dl
	adc	ah,0
	jmp	cn2
cn2a:	cmp	si,bx			; any digits?
	je	cn8			; no
	test	ah,ah			; more than 255?
	jnz	cn6			; yes (so false)
	cmp	[bat_err],al		; ERRORLEVEL n or more?
	jb	cn6			; no
	jmp	short cn5		; yes
cn3:	mov	di,offset KW_EXIST
	call	match_word		; EXIST?
	jne	cn4			; no
	call	skip_sp
	mov	dx,si			; DX -> the file spec
cn3a:	lodsb
	cmp	al,CHR_SPACE
	ja	cn3a
	dec	si			; SI -> what follows it
	cmp	si,dx			; anything?
	je	cn8			; no
	mov	bl,[si]
	mov	byte ptr [si],0
	mov	di,offset bat_dta
	mov	ah,DOS_DSK_FFIRST
	call	find_dta		; does a file match?
	mov	[si],bl
	jc	cn6			; no
	jmp	short cn5		; yes
cn4:	mov	bx,si			; BX -> the first string
cn4a:	lodsb
	cmp	al,'='
	je	cn4b
	cmp	al,CHR_SPACE
	ja	cn4a
cn4b:	dec	si
	mov	dx,si
	sub	dx,bx			; DX = its length
	call	skip_sp
	cmp	word ptr [si],'=='
	jne	cn8
	inc	si
	inc	si
	call	skip_sp
	mov	di,si			; DI -> the second string
cn4c:	lodsb
	cmp	al,CHR_SPACE
	ja	cn4c
	dec	si			; SI -> what follows it
	mov	ax,si
	sub	ax,di			; AX = its length
	cmp	ax,dx			; the same lengths?
	jne	cn6			; no
	push	cx
	push	si
	xchg	cx,ax
	mov	si,bx
	repe	cmpsb			; the same characters?
	pop	si
	pop	cx
	jne	cn6			; no
cn5:	inc	ch			; true
cn6:	xor	ch,cl			; (or false, with NOT)
	call	skip_sp
	test	ch,ch			; run the command?
	jz	cn9			; no
	jmp	dispatch		; yes
cn8:	PRINTF	<"Syntax error",13,10>
cn9:	mov	al,0
	clc
	ret
ENDPROC	do_if

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_for
;
; Runs FOR %v IN (set) DO command (written FOR %%v in a batch file): it
; records the set's items and the command, for for_next, which then makes
; the command for each item in turn (with %v replaced by the item).
;
; Inputs:
;	SI -> what follows FOR
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_for
	call	skip_sp
	lodsb
	cmp	al,'%'
	jne	fo8
	lodsb
	mov	dl,al			; DL = the variable
	cmp	al,CHR_SPACE
	jbe	fo8
	call	skip_sp
	mov	di,offset KW_IN
	call	match_word		; IN?
	jne	fo8			; no
	call	skip_sp
	lodsb
	cmp	al,'('
	jne	fo8
	mov	bx,[bat_top]
	lea	di,[bx].BC_FOR
	mov	[bx].BC_FORPTR,di
	mov	cx,BAT_LEN - 1
fo1:	lodsb				; copy the set
	test	al,al
	jz	fo8
	cmp	al,')'
	je	fo2
	stosb
	loop	fo1
	jmp	short fo8
fo2:	mov	al,0
	stosb
	call	skip_sp
	push	di
	mov	di,offset KW_DO
	call	match_word		; DO?
	pop	di
	jne	fo8			; no
	call	skip_sp
	mov	[bx].BC_FORCMD,di
fo3:	lodsb				; copy the command
	stosb
	test	al,al
	loopnz	fo3
	jnz	fo8			; (no room for all of it)
	mov	[bx].BC_FORVAR,dl
	mov	[bx].BC_FIND,0
	jmp	short fo9
fo8:	PRINTF	<"Syntax error",13,10>
fo9:	mov	al,0
	clc
	ret
ENDPROC	do_for

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; for_next
;
; Makes a FOR's command for its next item (see do_for): an item with a "*"
; or "?" is each file that it matches (with the item's drive and path, if
; any), and any other item is itself.
;
; Inputs:
;	BX -> BATCTX
;
; Outputs:
;	If carry clear, bat_line = the command; if carry set, the FOR is done
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	bat_next
;
DEFPROC	for_next
	cmp	[bx].BC_FIND,0		; finding an item's files?
	je	fn2			; no
	lea	di,[bx].BC_DTA
	mov	ah,DOS_DSK_FNEXT
	call	find_dta		; its next file?
	jnc	fn5			; yes
	mov	[bx].BC_FIND,0		; no
fn2:	mov	si,[bx].BC_FORPTR
fn2a:	lodsb				; skip any delimiters
	test	al,al			; any more items?
	jnz	fn2b			; yes
	jmp	fn8
fn2b:	call	chk_delim
	je	fn2a
	dec	si			; SI -> the next item
	lea	di,[bx].BC_PFX
	mov	dx,di			; DX -> after its path (none yet)
	mov	cx,BAT_PFXLEN - 1
	mov	ah,0			; AH = 1 if it has "*" or "?"
fn3:	lodsb
	call	chk_delim		; the end of the item?
	je	fn4			; yes
	jcxz	fn3			; (no room for the rest)
	stosb
	dec	cx
	cmp	al,'*'
	je	fn3a
	cmp	al,'?'
	jne	fn3b
fn3a:	mov	ah,1
fn3b:	cmp	al,CHR_BSLASH
	je	fn3c
	cmp	al,'/'
	je	fn3c
	cmp	al,':'
	jne	fn3
fn3c:	mov	dx,di			; (after the path so far)
	jmp	fn3
fn4:	dec	si
	mov	[bx].BC_FORPTR,si
	mov	byte ptr [di],0
	test	ah,ah			; a file spec?
	jz	fn6			; no (so the item is itself)
	lea	di,[bx].BC_PFX
	sub	dx,di
	mov	[bx].BC_PFXLEN,dl	; its path's length
	mov	dx,di			; DX -> the file spec
	lea	di,[bx].BC_DTA
	mov	ah,DOS_DSK_FFIRST
	call	find_dta		; its first file?
	jc	fn2			; none (so on to the next item)
	mov	[bx].BC_FIND,1
fn5:	lea	di,[bx].BC_PFX		; the item is the file (and path)
	mov	al,[bx].BC_PFXLEN
	cbw
	add	di,ax
	lea	si,[bx+BC_DTA+FFB_NAME]
fn5a:	lodsb
	stosb
	test	al,al
	jnz	fn5a
fn6:	mov	si,[bx].BC_FORCMD	; the command, with the item
	mov	di,offset bat_line
	mov	dx,offset bat_line + BAT_LEN*2 - 1
fn7:	cmp	di,dx			; any room left?
	jae	fn7c			; no
	lodsb
	test	al,al
	jz	fn7c
	cmp	al,'%'			; the variable?
	jne	fn7b			; no
	mov	ah,[si]
	cmp	ah,[bx].BC_FORVAR
	jne	fn7b			; no
	inc	si			; yes, so the item instead
	push	si
	lea	si,[bx].BC_PFX
	call	str_copy
	pop	si
	jmp	fn7
fn7b:	stosb
	jmp	fn7
fn7c:	mov	byte ptr [di],0		; (carry clear)
	ret
fn8:	mov	[bx].BC_FORVAR,0	; the FOR is done
	stc
	ret
ENDPROC	for_next

;
; Batch commands (see dispatch): each name's length and characters, and
; the address that runs it.
;
	DEFLBL	BAT_CMDS,byte
	db	4,"ECHO"
	dw	offset do_echo
	db	3,"SET"
	dw	offset do_set
	db	2,"IF"
	dw	offset do_if
	db	4,"GOTO"
	dw	offset dp5
	db	3,"REM"
	dw	offset dp9
	db	5,"SHIFT"
	dw	offset dp3
	db	4,"CALL"
	dw	offset dp4
	db	3,"FOR"
	dw	offset do_for
	db	5,"PAUSE"
	dw	offset dp6
	db	4,"PATH"
	dw	offset do_path
	db	5,"CHDIR"
	dw	offset dp7
	db	5,"MKDIR"
	dw	offset dp7a
	db	5,"RMDIR"
	dw	offset dp7b
	db	6,"RENAME"
	dw	offset dp7c
	db	5,"ERASE"
	dw	offset dp7d
	db	6,"PROMPT"
	dw	offset dp9
	db	5,"BREAK"
	dw	offset dp9
	db	6,"VERIFY"
	dw	offset dp9
	db	4,"CTTY"
	dw	offset dp9
	db	0

	DEFLBL	DELIMS,byte		; (see chk_delim)
	db	0,CHR_SPACE,CHR_TAB,',',';','='
DELIMS_LEN	equ	$ - DELIMS

KW_NOT		db	3,"NOT"
KW_ERRLVL	db	10,"ERRORLEVEL"
KW_EXIST	db	5,"EXIST"
KW_IN		db	2,"IN"
KW_DO		db	2,"DO"
KW_ON		db	2,"ON"
KW_OFF		db	3,"OFF"

	DEFSTR	STR_CD,<"CD",0>
	DEFSTR	STR_MD,<"MD",0>
	DEFSTR	STR_RD,<"RD",0>
	DEFSTR	STR_REN,<"REN",0>
	DEFSTR	STR_DEL,<"DEL",0>
	DEFSTR	STR_ON,<"on",0>
	DEFSTR	STR_OFF,<"off",0>
	DEFSTR	STR_PRINTQ,<"PRINT ",'"',0>
	DEFSTR	STR_PRINT,<"PRINT",0>
	DEFSTR	STR_QUOTE,<'"+CHR$(34)+"',0>
	DEFSTR	STR_PATHQ,<"PATH$=",'"',0>
	DEFSTR	STR_PATH,<"PATH">
	DEFSTR	STR_NOPATH,<"No Path",0>

	DEFLONG	old21,0			; the INT 21h vector we hooked
	DEFLONG	old2f,0			; and the INT 2Fh vector
	DEFWORD	cd_drv,-1		; the CD-ROM drive (0 = A:), or -1
	DEFWORD	dos_ver,0		; the DOS version we were given
	DEFWORD	ovl_ss,0		; the caller's stack, while a load
	DEFWORD	ovl_sp,0		; uses ours (zero if none is)
	DEFWORD	ovl_seg,0		; its load segment
	DEFWORD	ovl_fix,0		; and relocation factor
	DEFLONG	ovl_rem,0		; bytes of its image left to read
	DEFWORD	bat_top,0		; the newest batch file (0 if none)
	DEFWORD	bat_psp,0		; the PSP of the COMMAND calling us
	DEFLONG	bat_inp,0		; that COMMAND's INPBUF (see bat_next)
	DEFWORD	env_len,0		; the master environment's length
	DEFBYTE	bat_cnt,0		; batch files running (see bat_start)
	DEFBYTE	bat_echo,1		; 1 if ECHO is on
	DEFBYTE	bat_call,0		; 1 if the last command was CALL
	DEFBYTE	bat_brk,0		; 1 if CTRL-C ended a program
	DEFBYTE	bat_pend,0		; 1 if bat_line is to run next
	DEFBYTE	bat_err,0		; ERRORLEVEL (see bat_next)
	DEFBYTE	bat_sess,0		; our session (see main)

	DEFSTR	V86_TAIL,<"/C START V86 MSDOS ">
V86_TAIL_LEN	equ	$ - V86_TAIL
	DEFSTR	CMD_PATH,<"?:\COMMAND.COM",0>
	DEFSTR	VERB_FIND,<"find",0>
	DEFSTR	VERB_LOAD,<"load",0>

	COMHEAP	<HEAP_LEN>	; COMHEAP (heap size) must be the last item

dos_epb		equ	$			; COMMAND's EPB
dos_tail	equ	dos_epb + size EPB	; and its command tail
ovl_hdr		equ	dos_tail + TAIL_LEN	; an overlay's header
ovl_buf		equ	ovl_hdr + size EXEHDR	; and its relocations
ovl_top		equ	ovl_buf + OVL_RELOCS*4 + OVL_STACK	; (its stack)
bat_ctxs	equ	ovl_top			; batch files (see BATCTX)
bat_raw		equ	bat_ctxs + BAT_MAX*size BATCTX	; a batch file's line
bat_line	equ	bat_raw + BAT_LEN + 1	; the line, expanded
bat_out		equ	bat_line + BAT_LEN*2	; a command for COMMAND
bat_dta		equ	bat_out + BAT_LEN*4	; IF EXIST's FFB
env_buf		equ	bat_dta + size FFB	; the master environment

CODE	ENDS

	end	main
