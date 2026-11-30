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
; for programs that insist on one (as MS-DOS's SETVER did).  In real mode,
; or in a V86 machine, we hook INT 21h to provide them (on a stack of our own
; for DOS_PSP_EXEC3, since a caller's stack can be small), and BASIC-DOS (or
; V86.COM) unhooks us when we end, however we end (see psp_restvec, or
; V86.COM's vec_rest).  Protected mode can't run real-mode
; programs, so on an 80386, we run "START V86 MSDOS program arguments", which
; runs us in a V86 machine of our own, on a console of its own (and the
; machine ends when we do); otherwise, real mode is required.
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc

OVL_STACK	equ	512		; the INT 21h hook's stack
OVL_RELOCS	equ	64		; relocations read at a time
DOS_STACK	equ	1024		; our own stack (with EXEC's frames)
TAIL_LEN	equ	size PSP - PSP_CMDTAIL	; a command tail's buffer
HEAP_LEN	equ	size EPB + TAIL_LEN + size EXEHDR + OVL_RELOCS*4 + \
			OVL_STACK + DOS_STACK

CODE    SEGMENT

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; MSDOS's entry point: builds COMMAND's command tail from ours, hooks INT 21h
; (in real or V86 mode), runs COMMAND (from the system drive's root, where
; it always is), and exits with its exit code.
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
; In real or V86 mode, hook INT 21h.
;
	cmp	bp,3			; protected mode?
	jne	m5			; yes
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
; DOS_MSC_GETVER returns the version we were given, if any (see get_ver),
; with BASIC-DOS's other results; and every other function goes to
; BASIC-DOS.
;
; Inputs:
;	AX = DOS function (and any other registers it takes)
;
; Outputs:
;	For DOS_PSP_EXEC3, carry set if error (AX = error code); for
;	DOS_MSC_GETVER, AL = major and AH = minor version (if one was given)
;
; Modifies:
;	AX (for DOS_PSP_EXEC3 and DOS_MSC_GETVER)
;
; Called by:
;	main (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	int21,far
	cmp	ax,DOS_PSP_EXEC3	; load an overlay?
	je	i3			; yes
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
ENDPROC	int21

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

	DEFLONG	old21,0			; the INT 21h vector we hooked
	DEFWORD	dos_ver,0		; the DOS version we were given
	DEFWORD	ovl_ss,0		; the caller's stack, while a load
	DEFWORD	ovl_sp,0		; uses ours (zero if none is)
	DEFWORD	ovl_seg,0		; its load segment
	DEFWORD	ovl_fix,0		; and relocation factor
	DEFLONG	ovl_rem,0		; bytes of its image left to read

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

CODE	ENDS

	end	main
