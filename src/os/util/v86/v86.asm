;
; BASIC-DOS V86 Utility
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: V86 [PATH$="path"[:]] [/M:size] [program [arguments]]
;
; Runs a real-mode program (COMMAND.COM if none is given; a name without a
; drive or directory is also looked for in each directory of the PATH$ given
; before it, as START gives one, or else of our environment's PATH) in a V86
; machine (see v86.inc) with size K of memory (640 if none is given),
; which needs an 80386 in protected mode (CPU_TYPE 3),
; and provides the DOS services that its programs ask for: the ones that
; involve the machine itself (eg, its vectors, its PSPs, its memory, and
; running programs) here, and the rest by passing them on to BASIC-DOS (with
; selectors for the machine's DS and ES).  See v86host.inc for the machine's
; memory, and V86BIOS.ASM, V86DOS.ASM, V86HW.ASM, V86PROC.ASM, and
; V86UTIL.ASM for the rest.
;
	include	v86host.inc

CODE    SEGMENT word public 'CODE'

	EXTBYTE	<VARS>
	EXTNEAR	<int21,int2b,load_prog,start_prog,mem_init,mem_alloc>
	EXTNEAR	<term_prog,pft_save,dd_cpu,dd_vec,int10,int16,int17,set_keys>
	EXTNEAR	<tick,do_io,con_ioctl,con_write,int15,int1a,virq_ret,snd_lend>
	EXTNEAR	<int33,vid_frame,virq>
	EXTBYTE	<kbd_sent,key_have,mou_used>
	EXTWORD	<pit_owed>
	EXTNEAR	<i21keep,pft_load>
;
; Only the CPU check (and its message) must run on an 8086; everything after
; it runs on an 80386.
;
	.286c

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; Checks for an 80386 in protected mode, parses our command line (see Usage,
; above), finds and opens the program, creates the machine (see init_mem),
; loads the program into it, and runs it until its first program ends.
; Its run entry runs the machine (DOSUTIL MAPSEG with AL = 3), after giving
; it any ticks that it's still owed, if its interrupts are on (see virq), and
; refreshing its copy of the mouse's state (see mou_copy), and handles its
; exit: memory for a page that it touched (see mem_lin), an IN or
; OUT (see do_io), a timer tick (see tick), an INT (see do_int), or a HLT of
; ours (eg, a default handler's); anything else goes to its fault entry,
; which reports it and ends the program (or us, for the first one).  Its
; reset entry ends every program in the machine (see term_prog), and its
; do_exit entry ends us, with exit code AL.
;
; Inputs:
;	None (our PSP's command tail)
;
; Outputs:
;	None (it ends with DOS_PSP_RETURN)
;
; Modifies:
;	Any
;
; Called by:
;	dd_cpu (via run), do_io (via fault, via run), i21exec (via run), idle
;	(via do_int), int10 (via run), int16 (via run), int17 (via run), int1a
;	(via run), int21 (via run), int33 (via run), io_kbd (via reset),
;	term_prog (via do_exit, via run), tick (via run), v86_ctrlc (via
;	ctrlc_end, via run), virq_ret (via run)
;
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	include	chkdos.inc
	sub	sp,size SYSINFO
	mov	di,sp			; ES:DI -> SYSINFO (on the stack)
	mov	cl,-1
	DOSUTIL	QRYSCB			; get the system's SYSINFO
	ASSERT	<SI_CPUTYPE + 1>,EQ,<SI_CPUFLAGS>
	mov	ax,word ptr [di].SI_CPUTYPE
	add	sp,size SYSINFO
	and	ah,CPUF_PM		; AH = CPUF_PM (or 0), AL = CPU type
	cmp	ax,(CPUF_PM SHL 8) OR CPUTYPE_80386
	je	m1			; protected mode with 80386 features
	PRINTF	<"V86 mode not available",13,10>
	jmp	m8a
;
; Get the program's name, and its arguments, which follow it; the only switch
; we accept before the name is /M:size (the machine's memory, in K).  A
; PATH$="..." before the name (as START gives us, with a colon after it, as
; a SHELL line's has) is the path to search, whose ending quote becomes a
; null; otherwise, our environment's PATH (if any) is.
;
m1:	mov	[our_ds],ds		; (for v86_ctrlc)
	mov	si,PSP_CMDTAIL + 1
m1a:	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch character
m1f:	lodsb
	cmp	al,' '			; skip leading whitespace
	je	m1f
	cmp	al,9
	je	m1f
	dec	si
	mov	bx,si
	cmp	al,dl			; a switch?
	jne	m1g			; no
	inc	si
	lodsw
	and	al,NOT 20h		; (upper-case)
	cmp	ax,(':' SHL 8) OR 'M'
	jne	m1e
	DOSUTIL	ATOI32D			; DX:AX = size, SI -> what follows it
	jc	m1e			; no digits
	cmp	byte ptr [si],' '	; whitespace (or a CR) after it?
	ja	m1e			; no
;
; The size must be at least V86_MINK (so that there's an arena, which
; mem_init assumes) and at most V86_MAXK (the most that a machine can have).
;
	sub	ax,V86_MINK
	sbb	dx,0
	jnz	m1e			; too small (or much too large)
	cmp	ax,V86_MAXK - V86_MINK
	ja	m1e			; too large
	add	ax,V86_MINK
	shl	ax,6			; AX = size in paragraphs
	mov	[mach_paras],ax
	mov	dx,ax
	shl	ax,4
	shr	dx,12			; DX:AX = size in bytes
	mov	[mach_top]._OFF,ax
	mov	[mach_top]._SEG,dx
	jmp	m1a
m1g:
	mov	di,offset PATH_STR
	mov	cx,PATH_STR_LEN
	repe	cmpsb			; a PATH$?
	jne	m1c			; no
	mov	[path_arg],si
m1b:	lodsb
	cmp	al,CHR_RETURN
	je	m1e			; it has no ending quote
	cmp	al,'"'
	jne	m1b
	mov	byte ptr [si-1],0
	cmp	byte ptr [si],':'	; a colon after it?
	jne	m1a			; no
	inc	si
	jmp	m1a
;
; A usage error ends with exit code ERR_USAGE, so that COMMAND displays
; our usage, unless we have no parent (eg, START V86 /M), so we report it
; ourselves.
;
m1e:	mov	al,ERR_USAGE
	cmp	word ptr ds:[PSP_PARENT],0	; do we have a parent?
	jne	m1h			; yes
	PRINTF	<"Usage error",13,10>
	jmp	m8a
m1h:	jmp	do_exit
m1c:	mov	si,bx
	mov	di,offset VARS + V_NAME
	cmp	al,CHR_RETURN		; no program?
	jne	m2			; no
	push	si
	mov	si,offset COMMAND_COM
	call	copy_name
	pop	si
	jmp	short m3
m2:	call	copy_name		; DI -> the null after the name
	mov	[com_added],ah		; (zero if it added ".COM")
m3:	mov	[args],si		; SI -> the arguments
;
; Only a name without a drive or directory is searched for.
;
	mov	cx,di
	mov	di,offset VARS + V_NAME
	sub	cx,di			; CX = the name's length
	mov	al,'\'
	repne	scasb			; a directory?
	je	m3d			; yes
	cmp	byte ptr [VARS + V_NAME + 1],':'
	je	m3d			; a drive
	mov	ax,[path_arg]
	test	ax,ax			; were we given a PATH$?
	jz	m3a			; no
	mov	[path]._OFF,ax
	mov	[path]._SEG,ds
	jmp	short m3d
m3a:	mov	cx,ds:[PSP_ENVSEG]
	jcxz	m3d			; we have no environment
	mov	es,cx
	sub	di,di			; ES:DI -> our environment
m3b:	cmp	byte ptr es:[di],0	; the end of it?
	je	m3d			; yes
	mov	si,offset PATH_STR
	mov	cx,4
	repe	cmpsb			; "PATH"?
	jne	m3c			; no
	cmp	byte ptr es:[di],'='	; "PATH="?
	jne	m3c			; no
	inc	di
	mov	[path]._OFF,di
	mov	[path]._SEG,es
	jmp	short m3d
m3c:	dec	di			; (in case the mismatch was its null)
	mov	al,0
	mov	ch,4			; (CX >= 400h)
	repne	scasb			; skip to the next variable
	jmp	m3b
m3d:	push	ds
	pop	es
;
; Open the program, as named, and then in each directory of the path.
;
	mov	di,offset VARS + V_PATH
m3e:	call	try_open
	jnc	m4
	mov	cx,[path]._SEG
	jcxz	m3j			; no more directories
	push	ds
	lds	si,[path]
	mov	di,offset VARS + V_PATH
m3f:	lodsb
	cmp	al,';'			; the end of a directory?
	je	m3h			; yes
	test	al,al			; the end of the path?
	jnz	m3g			; no
	sub	cx,cx			; yes, so this is the last directory
	jmp	short m3h
m3g:	stosb
	jmp	m3f
m3h:	pop	ds
	mov	[path]._OFF,si
	mov	[path]._SEG,cx
	cmp	byte ptr [di-1],'\'	; does the directory end with one?
	je	m3e			; yes
	mov	al,'\'
	stosb
	jmp	m3e
m3j:	mov	dx,offset VARS + V_NAME
	EPRINTF	<"Unable to find %s">,<13,10>,ax,dx
	jmp	m8a
;
; Create a machine, with our console's video memory (if it has any; see
; i21ioctl), fill in its memory, and load the program into it.
;
m4:	push	ax			; save the program's handle
	mov	cl,1
	mov	al,IOCTL_GETMODE
	call	con_ioctl		; DX = our console's video memory
	jnc	m4a
	sub	dx,dx			; (none, eg, on a terminal)
m4a:	mov	[vid_sel],dx
	push	dx
	call	vid_frame		; CL = its frame's first page
	pop	dx
	mov	bx,[mach_paras]
	DOSUTIL	MAPSEG,2		; AX = machine, DX = its video memory
	jc	m4e
	mov	[machine],ax
	mov	[vid_seg],dx
	call	init_mem		; AX = the program's environment
	jc	m4e
	push	ax
	mov	cl,2
	call	set_keys		; the console updates its BIOS data
	call	snd_lend		; (and lend it any sound card)
	pop	ax
	xchg	dx,ax			; DX = the environment
;
; Its command tail is our arguments.
;
	push	ds
	pop	es
	mov	si,[args]
	mov	di,offset VARS + V_TAIL + 1
	sub	cx,cx
m4b:	lodsb
	stosb
	cmp	al,CHR_RETURN
	je	m4c
	inc	cx
	jmp	m4b
m4c:	mov	[VARS + V_TAIL],cl
	pop	bx			; BX = handle
	sub	cx,cx			; CX = 0 (no parent)
	mov	word ptr [VARS + V_EPB + EPB_FCB1],-1	; (build its FCBs)
	mov	ax,dx
	push	ax
	call	load_prog		; AX = its PSP
	pop	dx			; DX = the environment
	jc	m4f
	mov	[root_psp],ax
	mov	[cur_psp],ax
	xchg	ax,dx
	dec	ax
	mov	di,MCB_OWNER
	call	put_word		; its program owns the environment
	call	start_prog
	jmp	short m5
m4e:	pop	bx
m4f:	mov	dx,offset VARS + V_PATH
	EPRINTF	<"Unable to load %s">,<13,10>,ax,dx
	jmp	m8a
;
; Have CTRLC signals come to us (see v86_ctrlc), and run the machine until
; its first program ends (see term_prog).
;
m5:	push	ds
	push	cs
	pop	ds
	mov	dx,offset v86_ctrlc
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSCTRLC
	int	21h
	pop	ds

	DEFLBL	run,near
;
; Owed ticks go to the machine whenever it runs with its interrupts on, not
; just after the system's interrupts, which it sees less often the more it
; exits (eg, to poll the mouse); their handlers run with interrupts off, so
; this doesn't repeat until they're done.
;
	cmp	[pit_owed],0
	je	run0
	test	byte ptr [VARS+VR_EFL+1],FL_INTS SHR 8
	jz	run0
	mov	bl,1			; (the first interrupt)
	jmp	virq
run0:	cmp	[mou_used],0		; has it used the mouse?
	je	run0a			; no
	call	mou_copy
run0a:	mov	[run_sp],sp		; (see v86_ctrlc)
	mov	bx,[machine]
	mov	di,offset VARS
	push	ds
	pop	es
	DOSUTIL	MAPSEG,3		; AL = V86X_*
	jnc	run1
	jmp	m8
run1:	cmp	al,V86X_NOMEM		; no memory for a page it touched?
	jne	run1b			; no
	mov	ax,word ptr [VARS+VR_ERR]
	mov	dx,word ptr [VARS+VR_ERR+2]
	mov	cx,1
	call	mem_lin			; wait until the page has some
	jmp	run
run1b:	cmp	al,V86X_IO
	jne	run1h
	jmp	do_io			; an IN or OUT
run1h:	cmp	al,V86X_INT
	jae	run1i
	jmp	tick			; a timer tick
run1i:	mov	ax,word ptr [VARS+VR_VEC]
	je	do_int			; an INT
	cmp	al,INT_GP		; a general protection fault?
	jne	run1f			; no
;
; A HLT at STUB_SEG:vector is a jump (or call) to a default handler, by a
; handler that came before it (eg, a program's hook), which left an interrupt
; frame on the stack, so return to that first (as the default handler would).
;
	mov	ax,word ptr [VARS+VR_EIP]
	mov	cx,word ptr [VARS+VR_CS]
	cmp	cx,DDINT		; one of DDINT's entry points?
	je	run1d			; yes
	cmp	cx,STUB_SEG
	jne	run1f
	cmp	ax,STUB_CTRLC		; a CTRLC handler's return?
	jb	run2			; no, one of the HLTs
	je	run1a			; yes
	cmp	ax,STUB_VIRQ		; the return from an interrupt of ours?
	jne	run1c			; no
	jmp	virq_ret
run1c:	cmp	ax,STUB_IDLE		; the return from an idle interrupt?
	jne	run1f			; no
	jmp	idle_ret
run1f:	mov	ax,word ptr [VARS+VR_VEC]	; no, not one of ours
	jmp	fault			; (AX may be VR_EIP by now)
run1a:	jmp	ctrlc_ret
;
; DDINT's entry points (see bios.inc) are HLTs, too (see init_mem): a far
; call to one of the three that a program can use (eg, DEBUG's calls to CPU)
; left only a return address on the stack.
;
run1d:	call	pop_ret
	cmp	ax,offset DDINT_CPU
	jne	run1e
	jmp	dd_cpu
run1e:	cmp	ax,offset DDINT_GETVEC
	je	run1g
	cmp	ax,offset DDINT_SETVEC
	jne	run1f
run1g:	jmp	dd_vec
run2:	call	pop_ret
	push	ax
	call	pop_word
	mov	word ptr [VARS+VR_EFL],ax
	pop	ax			; AL = vector
;
; An INT to a default vector: the DOS ones are ours, as are the BIOS's video,
; keyboard, printer, system (INT 15h, which has none we support), and time
; functions (see V86BIOS.ASM), and the mouse's (INT 33h, which the system's
; driver does), and its equipment and memory size, and a few others (that
; only check whether something is installed, and INT 42h, where an EGA's or
; VGA's ROM sends the functions it doesn't have) do nothing; INT 27h keeps
; the program's memory, as 31h does; any other ends the program, as a fault
; does.
;
do_int:	cmp	al,INT_DOSFUNC
	jne	di1
	jmp	int21
di1:	cmp	al,INT_DOSUTIL
	jne	di2
	jmp	int2b
di2:	cmp	al,INT_DOSTERM
	jne	di2a
	sub	ax,ax			; exit code 0
	jmp	term_prog
di2a:	cmp	al,INT_DOSTSR		; terminate and stay resident?
	jne	di3			; no
	mov	ax,word ptr [VARS+VR_EDX]
	add	ax,15
	rcr	ax,1			; (with the carry, for DX over FFF0h)
	mov	cl,3
	shr	ax,cl
	mov	word ptr [VARS+VR_EDX],ax	; DX = paras to keep, as 31h's
	sub	ax,ax			; exit code 0
	jmp	i21keep
di3:	cmp	al,INT_DOSCTRLC
	jne	di4
	jmp	ctrlc_end
di4:	cmp	al,INT_VIDEO
	jne	di5
	jmp	int10
di5:	cmp	al,INT_KBD
	jne	di6
	jmp	int16
di6:	cmp	al,INT_LPT
	jne	di6a
	jmp	int17
di6a:	cmp	al,INT_CASSETTE
	jne	di7
	jmp	int15
di7:	cmp	al,INT_TIME
	jne	di7a
	jmp	int1a
;
; The equipment (INT 11h) and memory size (INT 12h) are the words in the
; machine's BIOS data.
;
di7a:	mov	di,BIOS_DATA + offset EQUIP_FLAG
	cmp	al,INT_EQUIP
	je	di7b
	cmp	al,INT_MEMORY
	jne	di7c
	mov	di,BIOS_DATA + offset MEMORY_SIZE
di7b:	sub	ax,ax
	call	seg_ptr			; ES:DI -> the word
	mov	ax,es:[di]
	mov	word ptr [VARS+VR_EAX],ax
	jmp	short di9
;
; A keyboard interrupt that the program's handler passed on needs nothing
; (the system's handler has seen it), but the keys are the program's to read
; (see tick).
;
di7c:	cmp	al,INT_MOUSE		; (whose default goes to its HLT only
	jne	di8			; with a mouse driver; see MOU_STUB)
	jmp	int33
di8:	cmp	al,INT_HW_KBD
	jne	di8a
	mov	[kbd_sent],0
di8a:	mov	di,offset NOP_INTS
	mov	cx,NOP_INTS_LEN
	push	ds
	pop	es
	repne	scasb			; does nothing?
	je	di9			; right
	cmp	al,INT_REBOOT
	je	reset
;
; An INT 06h instruction does nothing, either (in real mode, its default
; handler just returns), but an invalid opcode, which exits the same way
; (with VR_EIP at the opcode, not after an INT), ends the program.
;
	cmp	al,INT_UD
	jne	fault
	push	ax
	mov	ax,word ptr [VARS+VR_CS]
	mov	di,word ptr [VARS+VR_EIP]
	dec	di
	dec	di
	call	get_word		; AX = the two bytes before VR_EIP
	cmp	ax,(INT_UD SHL 8) OR OP_INT
	pop	ax
	jne	fault
di9:	jmp	run
;
; A program that resets the machine (with INT 19h, the keyboard controller's
; reset command, or a jump to the ROM's reset code; see io_kbd and fault)
; ends, and so does every program that ran it, with exit code 0, as if
; CTRL-ALT-DEL had ended the session (EXTYPE_ABORT; see term_prog).
;
	DEFLBL	reset,near
	mov	sp,[run_sp]
	mov	ax,EXTYPE_ABORT SHL 8
	jmp	term_prog
;
; Report a fault (or an interrupt that we can't do) and end the program; if
; it's the first, we end, too.  A fault in the ROM's reset code (within 32
; bytes of where the reset vector at F000:FFF0 jumps, as a COMPAQ ROM's first
; LMSW is) is a reset, since a program can jump there (eg, to FFFF:0000)
; without exiting the machine.
;
	DEFLBL	fault,near
	push	ax
	mov	ax,0F000h
	mov	di,0FFF1h
	call	get_word		; AX = the reset vector's offset
	neg	ax
	add	ax,word ptr [VARS+VR_EIP]
	cmp	ax,32			; is the fault within 32 bytes of it?
	jae	ft1			; no
	mov	ax,0F000h
	mov	di,0FFF3h
	call	get_word		; AX = the reset vector's segment
	cmp	ax,word ptr [VARS+VR_CS]
	je	reset			; it's a reset
ft1:	pop	ax
	mov	cx,word ptr [VARS+VR_CS]
	mov	dx,word ptr [VARS+VR_EIP]
	PRINTF	<"CPU fault %02x at %04x:%04x",13,10>,ax,cx,dx
	mov	ax,(EXTYPE_FAULT SHL 8) OR 1
	mov	bx,[cur_psp]
	cmp	bx,[root_psp]		; the first program?
	je	m8			; yes
	jmp	term_prog
m8:	mov	dx,offset VARS + V_PATH
	PRINTF	<"Unable to run %s",13,10>,dx
m8a:	mov	al,1
	DEFLBL	do_exit,near
	push	ax
	mov	cl,0
	call	set_keys		; (the machine's BIOS data is going)
	cmp	[mou_used],0		; did the machine use the mouse?
	je	m8b			; no
	mov	ax,MOUSE_DISABLE
	int	INT_MOUSE		; yes, so power it off again
m8b:	pop	ax
;
; If we're the first program of our session (eg, START V86), its console
; closes as we end, so wait for a key, so that the last screen can be read.
;
	cmp	word ptr ds:[PSP_PARENT],0	; are we the first program?
	jne	m9			; no
	push	ax
	PRINTF	<"Press any key to close this session">
	mov	ah,DOS_TTY_IN
	int	21h			; wait for a key
	pop	ax
m9:	mov	ah,DOS_PSP_RETURN
	int	21h
;
; A program's INT 23h to the default vector ends it, as CTRLC does.
;
ctrlc_end:
	mov	ax,EXTYPE_CTRLC SHL 8
	jmp	term_prog
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; v86_ctrlc
;
; Our CTRLC handler, which DOS calls when it sees a CTRLC during a call that
; we passed on for the machine's program (see in_call), or one of our own:
; the program gets the CTRLC instead (see do_ctrlc), and its call is
; restarted when its handler returns (as DOS would).  Its do_ctrlc entry
; gives the program a CTRLC (simulating an INT 23h, unless its vector is the
; default, which ends it), and its ctrlc_ret entry is where the program's
; handler returns (to STUB_CTRLC).  Its sim_int entry simulates an INT to the
; machine's handler at DX:CX, which returns to AX at STUB_SEG, and its
; sim_far entry, one that returns to BX:AX.
;
; Inputs:
;	None
;
; Outputs:
;	None (the machine runs again, or the program ends)
;
; Modifies:
;	Any
;
; Called by:
;	i21retcode (via do_ctrlc), idle (via sim_int), int10 (via sim_far),
;	main (also via ctrlc_ret), DOS (INT 23h, which main sets)
;
DEFPROC	v86_ctrlc,far
	mov	ds,cs:[our_ds]
	mov	sp,[run_sp]		; (SS is still ours)
	call	pop_off			; (if we were waiting; see mem_need)
	DEFLBL	do_ctrlc,near
	cmp	[in_call],0		; were we doing a call for the program?
	je	dc1			; no
	mov	[in_call],0
	call	pft_save		; (in case the call changed it)
	sub	word ptr [VARS+VR_EIP],2; the program's INT, to restart it
;
; Unless its CTRLC vector is the default (which ends it), simulate an INT 23h
; that returns to STUB_CTRLC (see ctrlc_ret), so that we know how it returned.
;
dc1:	sub	ax,ax
	mov	di,INT_DOSCTRLC * 4
	call	seg_ptr			; ES:DI -> its CTRLC vector
	mov	cx,es:[di]._OFF
	mov	dx,es:[di]._SEG
	cmp	cx,INT_DOSCTRLC
	jne	dc2
	cmp	dx,STUB_SEG		; the default?
	je	ctrlc_end		; yes
dc2:	mov	ax,word ptr [VARS+VR_EIP]
	mov	[ctrlc_ip],ax
	mov	ax,word ptr [VARS+VR_CS]
	mov	[ctrlc_cs],ax
	mov	ax,word ptr [VARS+VR_ESP]
	sub	ax,6
	mov	[ctrlc_sp],ax		; (its SP after sim_int's frame)
	mov	ax,STUB_CTRLC
	DEFLBL	sim_int,near		; AX = the return, at STUB_SEG
	mov	bx,STUB_SEG
	DEFLBL	sim_far,near		; BX:AX = the return
	push	ax
	mov	ax,word ptr [VARS+VR_EFL]
	call	push_word
	xchg	ax,bx
	call	push_word
	pop	ax
	call	push_word
	mov	word ptr [VARS+VR_EIP],cx
	mov	word ptr [VARS+VR_CS],dx
	and	word ptr [VARS+VR_EFL],NOT (FL_INTS OR FL_TRAP)
	jmp	run
;
; The handler returned: with IRET (or RETF 2), the program continues; with
; RETF, its flags are still on the stack, and carry set means it ends.
;
	DEFLBL	ctrlc_ret,near
	mov	ax,word ptr [VARS+VR_ESP]
	sub	ax,[ctrlc_sp]
	cmp	ax,4			; a RETF?
	jne	cr1			; no
	test	byte ptr [VARS+VR_EFL],FL_CARRY
	jz	cr0
	jmp	ctrlc_end		; carry, so it ends
cr0:
	call	pop_word
	mov	word ptr [VARS+VR_EFL],ax
cr1:	mov	ax,[ctrlc_ip]
	mov	word ptr [VARS+VR_EIP],ax
	mov	ax,[ctrlc_cs]
	mov	word ptr [VARS+VR_CS],ax
	jmp	run
ENDPROC	v86_ctrlc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; idle
;
; Gives the machine DOS idle interrupts (INT 28h) while its program's call
; waits for a key, as DOS does, if a program has hooked INT 28h (eg, a TSR
; that pops up then, like MS Library's MSL): if no key is waiting, we sleep a
; little (so that waiting doesn't use all the CPU), save the machine's
; registers, and run its INT 28h handler, which returns to STUB_IDLE, where
; the idle_ret entry restores the registers and does the call again (see
; do_int).  The calls that its handler makes (eg, a popup's) wait as usual.
;
; Inputs:
;	AL = the call's vector (INT_DOSFUNC or INT_DOSUTIL), AH = its function
;
; Outputs:
;	None (it returns if the call should go on)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	int21, int2b, main (via idle_ret)
;
DEFPROC	idle
	cmp	[idle_vec],0		; in an idle interrupt already?
	jne	id9			; yes
	cmp	al,INT_DOSUTIL		; a DOSUTIL call?
	jne	id1			; no
	cmp	ah,DOS_UTL_EDITLN	; editing a line?
	jne	id9			; no
	jmp	short id2
id1:	cmp	ah,DOS_TTY_FLUSH	; flush, and then AL's function?
	jne	id1a			; no
	mov	ah,byte ptr [VARS+VR_EAX]
id1a:	cmp	ah,DOS_TTY_INPUT	; a console function?
	ja	id9			; no
	mov	cl,ah
	mov	bx,1
	shl	bx,cl
	test	bx,IDLE_FUNCS		; one that waits for a key?
	jz	id9			; no
id2:	xchg	bp,ax			; BP = vector and function
	sub	ax,ax
	mov	di,INT_DOSIDLE * 4
	call	seg_ptr
	mov	bx,es:[di]._OFF
	mov	dx,es:[di]._SEG		; DX:BX = the INT 28h vector
	cmp	dx,STUB_SEG		; the default (nothing to run)?
	je	id9			; yes
	cmp	[key_have],0		; is INT 16h holding a key?
	jne	id9			; yes
	push	bx
	push	dx
	call	pft_load
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_INSTATUS
	sub	bx,bx			; BX = STDIN
	int	21h			; DX = nonzero if a key is waiting
	jc	id8			; (or STDIN can't tell)
	test	dx,dx
	jnz	id8			; one is
	sub	cx,cx
	mov	dx,IDLE_MS
	DOSUTIL	SLEEP
	pop	dx
	pop	cx			; DX:CX = the INT 28h vector
	xchg	ax,bp
	mov	[idle_vec],al
	push	ds
	pop	es
	mov	si,offset VARS
	mov	di,offset VARS + V_IDLE
	push	cx
	mov	cx,size V86REGS
	rep	movsb			; save the machine's registers
	pop	cx
	inc	sp
	inc	sp			; (we don't return to our caller)
	mov	ax,STUB_IDLE
	jmp	sim_int			; and run its INT 28h handler
id8:	pop	dx
	pop	bx
id9:	ret
;
; The INT 28h handler returned (to STUB_IDLE), so do the call again.
;
	DEFLBL	idle_ret,near
	push	ds
	pop	es
	mov	si,offset VARS + V_IDLE
	mov	di,offset VARS
	mov	cx,size V86REGS
	rep	movsb			; restore the machine's registers
	mov	al,0
	xchg	al,[idle_vec]		; AL = the call's vector
	jmp	do_int
ENDPROC	idle

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; init_mem
;
; Fills in the machine's vectors, BIOS data (a copy, with the machine's
; MEMORY_SIZE, CPU_TYPE zero, as in real mode, and page 0 active), and HLTs,
; and gets the system's INT 10h vector (rom_vid), if its handler is in an
; adapter's ROM (eg, an EGA's or VGA's, not the system ROM's), and
; any other vector into that ROM, for the ROM's own use (eg, the INT 6Dh that
; a VGA's calls itself with, and its fonts), starts its memory blocks (see
; mem_init), and makes
; the first program's environment: the PATH$ we were given (if any), as PATH,
; and a copy of ours, followed by a count (1) and the program's name, as DOS
; 3.0 and up provide.
;
; Inputs:
;	mach_paras = the machine's memory, path_arg = the PATH$ (if any),
;	V_PATH = the program's name
;
; Outputs:
;	Carry clear if successful, AX = the environment's segment, and
;	rom_vid set (if there's a ROM handler)
;	Carry set if error, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	main
;
DEFPROC	init_mem
;
; If the system has a mouse driver, the machine's default INT 33h handler is
; MOU_STUB (see mou_copy), so that its programs see one; otherwise, it's the
; IRET at STUB_TICK+3, so that they see none (see mou_vec).
;
	mov	dx,offset MOUSE_DEV
	mov	ax,DOS_HDL_OPEN SHL 8	; AL = 0 (read)
	int	21h
	jc	im0			; no mouse driver
	xchg	bx,ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	mov	[mou_vec],STUB_MOUSE
im0:	push	ds
	sub	bx,bx
	DOSUTIL	MAPSEG,0		; AX = selector for low memory
	push	ax
	sub	ax,ax
	cwd				; DX:AX = 0
	call	v86_ptr			; ES:DI -> the machine's vectors
	pop	ds			; DS:0 -> the system's
	sub	si,si
	sub	cx,cx
	mov	bx,ds:[INT_VIDEO * 4]._SEG	; BX = INT 10h segment
;
; An adapter's ROM is at C0000h-EFFFFh; MDA and CGA have none, so INT 10h
; is the system ROM's (at F0000h), and its other vectors aren't for video.
;
	mov	al,bh
	add	al,40h			; AL = 00h-2Fh if C000h-EFFFh
	cmp	al,30h			; in an adapter's ROM?
	jb	im1			; yes
	mov	bx,-1			; no (so no vector is the ROM's)
im1:	lodsw
	xchg	dx,ax			; DX = offset
	lodsw				; AX = segment
	cmp	ax,bx			; is the handler in the video ROM?
	jne	im1a			; no
	cmp	cl,INT_VIDEO		; yes, but is it INT 10h (ours)?
	jne	im1b			; no, so it's the ROM's
im1a:	mov	dx,cx			; offset = vector
	mov	ax,STUB_SEG
im1b:	xchg	ax,dx
	stosw
	xchg	ax,dx
	stosw
	inc	cx
	cmp	ch,1
	jb	im1
	mov	cx,100h / 2
	rep	movsw			; a copy of the BIOS data
	mov	dx,ds:[INT_VIDEO * 4]._OFF
	pop	ds
	inc	bx			; was the handler in a ROM?
	jz	im1c			; no
	dec	bx
	mov	word ptr [rom_vid],dx
	mov	word ptr [rom_vid+2],bx
im1c:	mov	bx,BIOS_DATA + offset CPU_TYPE
	mov	byte ptr es:[bx],0	; (in real mode, CPU_TYPE is 0)
	mov	ax,[mach_paras]
	shr	ax,6			; AX = the machine's memory, in K
	mov	es:[bx + offset MEMORY_SIZE - offset CPU_TYPE],ax
;
; The console's text page is the machine's page 0 (at B8000h), whichever page
; it is on the adapter, so programs that find it in the BIOS data (eg, MS
; Library's popup) use that page.
;
	sub	ax,ax
	mov	es:[bx + offset CRT_START - offset CPU_TYPE],ax
	mov	es:[bx + offset ACTIVE_PAGE - offset CPU_TYPE],al
;
; The memory at 500h is zeros (as it is when DOS starts a program), other
; than DDINT's entry points, which are HLTs, too (see run1d).
;
	mov	al,0
	mov	cx,offset DDINT_CPU
	rep	stosb
	mov	al,OP_HLT
	mov	cl,DDINT_LEN
	rep	stosb
	mov	al,0
	mov	cx,(STUB_SEG SHL 4) - 550h	; (DDINT ends at 550h)
	rep	stosb
	mov	al,OP_HLT
	mov	cx,100h + 16
	rep	stosb			; the HLTs (and STUB_CTRLC)
	mov	di,(STUB_SEG SHL 4) + STUB_MOUSE
	mov	si,offset MOU_STUB
	mov	cx,MOU_LEN
	rep	movsb
;
; The default INT 08h handler (at STUB_TICK) does what the ROM's would, other
; than the tick count (see tick): an INT 1Ch, whose default handler is the
; IRET after it.
;
	mov	bx,(STUB_SEG SHL 4) + STUB_TICK
	mov	word ptr es:[bx],(INT_TICK SHL 8) OR OP_INT
	mov	word ptr es:[bx+2],(OP_IRET SHL 8) OR OP_IRET
	mov	word ptr es:[INT_HW_TMR * 4],STUB_TICK
	mov	word ptr es:[INT_TICK * 4],STUB_TICK + 3
	mov	ax,[mou_vec]
	mov	word ptr es:[INT_MOUSE * 4],ax
	call	mem_init
	mov	bx,ENV_PARAS
	mov	al,MCBTYPE_EBLK
	mov	dx,MCBOWNER_SYSTEM	; (until its program is loaded)
	call	mem_alloc		; AX = the environment's segment
	jc	im9
	push	ax
	sub	di,di
	call	seg_ptr			; ES:DI -> the environment
	push	ds
	mov	si,[path_arg]
	test	si,si			; were we given a PATH$?
	jz	im2b			; no
	push	si
	mov	si,offset PATH_STR
	movsw
	movsw				; "PATH"
	pop	si
	mov	al,'='
	stosb
im1d:	lodsb				; and the path (and its null)
	stosb
	test	al,al
	jnz	im1d
im2b:	mov	cx,ds:[PSP_ENVSEG]
	jcxz	im2a			; we have none
	mov	ds,cx
	sub	si,si
	mov	cx,ENV_PARAS * 16 - NAME_LEN * 2 - 16
im2:	lodsb
	stosb
	or	al,[si]			; two nulls?
	loopnz	im2			; no
im2a:	mov	al,0
	stosb
	pop	ds
	mov	ax,1
	stosw
	mov	si,offset VARS + V_PATH
	call	copy_name
	pop	ax			; AX = the environment's segment
	clc
im9:	ret
ENDPROC	init_mem

;
; MOU_STUB is the machine's default INT 33h handler (at STUB_SEG:STUB_MOUSE,
; if the system has a mouse driver; see init_mem), whose JE and MOV operands
; mou_copy sets; any function but MOUSE_GETPOS goes to its HLT (see int33).
;
	DEFLBL	MOU_STUB,byte
	db	3Dh			; CMP AX,MOUSE_GETPOS
	dw	MOUSE_GETPOS
	db	74h			; JE MS_GET
MS_JE	equ	$ - MOU_STUB
	db	0			; (until mou_copy)
MS_JMP	equ	$ - MOU_STUB
	db	0E9h			; JMP INT_MOUSE (its HLT)
	dw	INT_MOUSE - (STUB_MOUSE + MS_JMP + 3)
MS_GET	equ	$ - MOU_STUB
	db	0BBh			; MOV BX,buttons
MS_BX	equ	$ - MOU_STUB
	dw	0
	db	0B9h			; MOV CX,x
MS_CX	equ	$ - MOU_STUB
	dw	0
	db	0BAh			; MOV DX,y
MS_DX	equ	$ - MOU_STUB
	dw	0
	db	OP_IRET
MOU_LEN	equ	$ - MOU_STUB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mou_copy
;
; Copies the mouse's buttons and position (the system driver's MOUSE_GETPOS)
; into the machine's default INT 33h handler (see MOU_STUB), which returns
; them itself for that function, so that a program that polls the mouse
; doesn't exit every time.  The copy is never stale while the machine runs:
; the driver changes them only when the mouse interrupts, which makes the
; machine exit if it was running, and run calls this before it runs again.
; Until the machine's first INT 33h (see int33), which powers the mouse on,
; the handler's JE goes nowhere, so that function goes to the HLT, too.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	main (via run)
;
DEFPROC	mou_copy
	mov	ax,MOUSE_GETPOS
	int	INT_MOUSE		; BX = buttons, CX, DX = position
	mov	ax,STUB_SEG
	mov	di,STUB_MOUSE + MS_JE
	call	seg_ptr			; ES:DI -> the JE's operand
	mov	byte ptr es:[di],MS_GET - MS_JMP
	mov	es:[di + MS_BX - MS_JE],bx
	mov	es:[di + MS_CX - MS_JE],cx
	mov	es:[di + MS_DX - MS_JE],dx
	ret
ENDPROC	mou_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; try_open
;
; Appends the program's name to a directory (if any) in V_PATH, and opens it
; (or if copy_name added ".COM", and there's no such file, with ".EXE").
;
; Inputs:
;	DI -> the end of the directory in V_PATH
;
; Outputs:
;	If carry clear, AX = handle; otherwise, AX = error
;
; Modifies:
;	AX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	try_open
	mov	si,offset VARS + V_NAME
to1:	lodsb
	stosb
	test	al,al
	jnz	to1
	mov	dx,offset VARS + V_PATH
	mov	ax,DOS_HDL_OPEN SHL 8	; AL = 0 (read)
	int	21h
	jnc	to9
	cmp	[com_added],0		; did we add ".COM"?
	stc
	jne	to9			; no
	mov	word ptr [di-4],'XE'
	mov	byte ptr [di-2],'E'	; ".EXE" instead
	mov	ax,DOS_HDL_OPEN SHL 8
	int	21h
to9:	ret
ENDPROC	try_open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copy_name
;
; Copies a name (up to whitespace, a CR, or a null) to DI, and adds ".COM"
; if it has no extension (there's room for one in NAME_LEN, since a command
; line has at most 127 characters).
;
; Inputs:
;	DS:SI -> name, ES:DI -> buffer
;
; Outputs:
;	DS:SI -> what follows the name, ES:DI -> the null after the copy
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	init_mem, main
;
DEFPROC	copy_name
	mov	ah,0			; AH = 0 (no period yet)
cn1:	lodsb
	cmp	al,' '
	jbe	cn2			; whitespace, a CR, or a null
	cmp	al,'.'
	jne	cn1a
	mov	ah,al
cn1a:	cmp	al,'\'			; a new part of a path?
	jne	cn1b
	mov	ah,0			; yes, so no period yet
cn1b:	stosb
	jmp	cn1
cn2:	dec	si
	test	ah,ah			; did it have an extension?
	jnz	cn3			; yes
	push	si
	mov	si,offset COMMAND_COM + 7	; (".COM")
	movsw
	movsw
	pop	si
cn3:	mov	byte ptr es:[di],0
	ret
ENDPROC	copy_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; seg_ptr
;
; Returns a pointer to the machine's memory at a segment and offset (see
; v86_ptr).
;
; Inputs:
;	AX:DI = segment:offset
;
; Outputs:
;	ES:DI -> the address
;
; Modifies:
;	DI, ES
;
; Called by:
;	dd_cpu, fpu_copy, get_word, idle, init_mem, int10, int16, ld_read,
;	load_prog, main, mcb_ptr, mcb_split, mem_init, pf_far, psp_build,
;	put_word, start_prog, stk_ptr, tick, uload, uqryscb, v86_ctrlc,
;	v86_get, v86_put, vec_ptr, vec_rest, virq_ret
;
DEFPROC	seg_ptr
	push	ax
	push	dx
	mov	dx,ax
	shl	ax,4
	shr	dx,12
	add	ax,di
	adc	dx,0			; DX:AX = linear address
	call	v86_ptr
	pop	dx
	pop	ax
	ret
ENDPROC	seg_ptr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; v86_ptr
;
; Returns a pointer to the machine's memory at a linear address, through the
; machine's selectors (one for every 32K, each covering 64K), so that
; anything smaller than 32K is in reach; above its memory (mach_top),
; everything below 1Mb (eg, the ROMs and video memory) is the system's, and
; the 64K above 1Mb wraps to the first 64K, as on an 8086.
;
; Inputs:
;	DX:AX = linear address
;
; Outputs:
;	ES:DI -> the address
;
; Modifies:
;	DI, ES
;
; Called by:
;	init_mem, seg_ptr
;
DEFPROC	v86_ptr
	cmp	dx,10h			; below 1Mb?
	jb	vp0			; yes
	sub	dx,10h			; no, the 64K above 1Mb, which wraps
	call	v86_ptr			; to the first 64K
	add	dx,10h
	ret
vp0:	cmp	dx,[mach_top]._SEG	; in the machine's memory?
	jb	vp1			; yes
	ja	vp2			; no
	cmp	ax,[mach_top]._OFF
	jb	vp1			; yes
;
; Everything above the machine's memory (eg, the ROMs) is the system's, so we
; get a selector for that real segment (and DI is the offset in its first
; paragraph).
;
vp2:	push	ax
	push	bx
	push	dx
	mov	di,ax
	and	di,0Fh
	push	di
	shr	ax,4
	shl	dx,12
	or	ax,dx
	xchg	bx,ax			; BX = segment
	DOSUTIL	MAPSEG,0		; AX = its selector
	mov	es,ax
	pop	di
	pop	dx
	pop	bx
	pop	ax
	ret
vp1:	push	ax
	push	dx
	shl	ax,1
	rcl	dx,1			; DX = which 32K
	shl	dx,3
	add	dx,[machine]
	mov	es,dx
	pop	dx
	pop	ax
	mov	di,ax
	and	di,7FFFh
	ret
ENDPROC	v86_ptr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; v86_get
;
; Copies CX bytes (less than 32K) from the machine's memory at AX:SI to our
; DI.
;
; Inputs:
;	AX:SI -> the machine's memory, DI -> ours, CX = bytes
;
; Outputs:
;	DI -> after the copy
;
; Modifies:
;	CX, SI, DI, ES
;
; Called by:
;	i21exec, i21sv, load_prog, pft_load, psp_build, term_prog, uload,
;	uprintf, ustrstr, utokid
;
DEFPROC	v86_get
	push	ds
	push	di
	mov	di,si
	call	seg_ptr			; ES:DI -> the machine's memory
	mov	si,di
	pop	di
	push	es
	push	ds
	pop	es			; ES:DI -> ours
	pop	ds			; DS:SI -> the machine's
	rep	movsb
	pop	ds
	ret
ENDPROC	v86_get

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; v86_put
;
; Copies CX bytes (less than 32K) from our SI to the machine's memory at
; AX:DI, once that memory has its pages (see mem_need).
;
; Inputs:
;	SI -> ours, AX:DI -> the machine's memory, CX = bytes
;
; Outputs:
;	SI -> after the bytes copied
;
; Modifies:
;	CX, SI, DI, ES
;
; Called by:
;	call_dos, i21sv, psp_build, term_prog, uparsesw
;
DEFPROC	v86_put
	call	mem_need
	call	seg_ptr			; ES:DI -> the machine's memory
	rep	movsb
	ret
ENDPROC	v86_put

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mem_need
;
; A machine's memory gets its pages as they're touched (see v86.inc), and a
; page that DOS or a driver touches can't wait for one, so before we have
; DOS fill part of it (or fill it ourselves), we give the CX bytes at the
; machine's AX:DI (mem_need), or at its linear address DX:AX (its mem_lin
; entry), their pages (CPU_V86 with AL = 9).  When there's no memory for
; them, we say so (see pop_on), and try again every half second, until
; another session has freed some, or a CTRLC ends the wait (see v86_ctrlc),
; which DOS looks for only when it reads or writes a console, so we write
; nothing to ours.
;
; Inputs:
;	CX = bytes, AX:DI = address (or DX:AX = linear address, for mem_lin)
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	int21, ld_read, main (via mem_lin), v86_put
;
DEFPROC	mem_need
	pusha
	mov	dx,ax
	shl	ax,4
	shr	dx,12
	add	ax,di
	adc	dx,0			; DX:AX = linear address
	jmp	short mn1
	DEFLBL	mem_lin,near
	pusha
mn1:	mov	di,cx
	sub	si,si			; SI:DI = # of bytes
	xchg	cx,ax			; DX:CX = address
mn2:	mov	bx,[machine]
	DOSUTIL	MAPSEG,6
	jnc	mn9
	cmp	ax,ERR_NOMEMORY
	jne	mn9			; (they aren't its memory's)
	call	pop_on
	push	cx
	push	dx
	sub	cx,cx
	call	con_write		; (so that DOS sees a CTRLC)
	sub	cx,cx
	mov	dx,500			; CX:DX = 500ms
	DOSUTIL	SLEEP
	pop	dx
	pop	cx
	jmp	mn2
mn9:	call	pop_off
	popa
	ret
ENDPROC	mem_need

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pop_on
;
; Tells the user that the machine is waiting for memory: on a console with
; video memory in a text mode, with a popup in the middle of the screen,
; which is stored in that memory (so it's seen whenever the console is), in
; exchange for what it covers (see pop_off); in a graphics mode, with a beep;
; and on any other console (eg, a terminal), with a message.
;
; Inputs:
;	None
;
; Outputs:
;	None (pop_up = 1, or 2 with a popup)
;
; Modifies:
;	None
;
; Called by:
;	mem_need
;
DEFPROC	pop_on
	cmp	[pop_up],0		; have we said so already?
	jne	pn9			; yes
	pusha
	push	es
	inc	[pop_up]
	mov	bx,offset POP_TEXT + 1
	mov	cx,POP_W - 2		; (the message, and its CR and LF)
	cmp	[vid_sel],0		; does our console have video memory?
	je	pn7			; no
	mov	cl,0
	mov	al,IOCTL_GETMODE
	call	con_ioctl		; DL = its video mode
	mov	ax,80			; AX = columns
	cmp	dl,7			; monochrome text?
	je	pn1			; yes
	mov	bx,offset POP_BEL
	mov	cx,1
	cmp	dl,3			; a graphics mode?
	ja	pn7			; yes
	cmp	dl,2
	jae	pn1
	mov	al,40
pn1:	mov	bx,ax
	shl	bx,1
	mov	[pop_pitch],bx
	mov	cl,23
	mul	cl
	sub	ax,POP_W		; AX = the middle of rows 11-13
	mov	[pop_pos],ax
	push	ds
	pop	es
	mov	di,offset VARS + V_POP
	mov	ax,70DAh		; (reverse video)
	mov	bx,0BFC4h
	call	pn_row			; the top of its box
	mov	al,0B3h
	stosw
	mov	si,offset POP_TEXT
	mov	cx,POP_W - 3
pn2:	lodsb
	stosw
	loop	pn2
	mov	al,' '
	stosw
	mov	al,0B3h
	stosw
	mov	al,0C0h
	mov	bh,0D9h
	call	pn_row			; and the bottom
	inc	[pop_up]
	call	pop_swap
	jmp	short pn8
pn7:	mov	dx,bx
	call	con_write
pn8:	pop	es
	popa
pn9:	ret
;
; pn_row stores a row of the box: AL, then BL (POP_W - 2 times), then BH.
;
pn_row:	stosw
	mov	al,bl
	mov	cx,POP_W - 2
	rep	stosw
	mov	al,bh
	stosw
	ret
ENDPROC	pop_on

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pop_off
;
; Removes pop_on's popup (if any), by exchanging it and what it covered
; again, and clears pop_up.  Its pop_swap entry exchanges them (for pop_on).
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
;	mem_need, pop_on (via pop_swap), v86_ctrlc
;
DEFPROC	pop_off
	cmp	[pop_up],2		; is a popup there?
	mov	[pop_up],0
	jne	ps9			; no
	DEFLBL	pop_swap,near
	pusha
	push	es
	mov	es,[vid_sel]
	mov	di,[pop_pos]
	mov	si,offset VARS + V_POP
	mov	dx,3			; DX = rows
ps1:	mov	cx,POP_W
ps2:	mov	ax,es:[di]
	xchg	ax,[si]
	stosw
	inc	si
	inc	si
	loop	ps2
	add	di,[pop_pitch]
	sub	di,POP_W * 2
	dec	dx
	jnz	ps1
	pop	es
	popa
ps9:	ret
ENDPROC	pop_off

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_word
;
; Gets the word at the machine's AX:DI.
;
; Inputs:
;	AX:DI = segment:offset
;
; Outputs:
;	AX = the word
;
; Modifies:
;	AX, DI, ES
;
; Called by:
;	i21exec, i21ioctl, i21retcode, load_prog, main, pf_getw, pft_load,
;	psp_build, term_prog, uterm, utokid
;
DEFPROC	get_word
	call	seg_ptr
	mov	ax,es:[di]
	ret
ENDPROC	get_word

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_word
;
; Puts DX at the machine's AX:DI.
;
; Inputs:
;	AX:DI = segment:offset, DX = the word
;
; Outputs:
;	None
;
; Modifies:
;	DI, ES
;
; Called by:
;	fpu_copy, i21exec, i21ioctl, i21retcode, ld_alloc, load_prog, main,
;	psp_build, save_regs, term_prog
;
DEFPROC	put_word
	call	seg_ptr
	mov	es:[di],dx
	ret
ENDPROC	put_word

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; push_word
;
; Pushes AX onto the machine's stack.
;
; Inputs:
;	AX = the word
;
; Outputs:
;	None (the machine's SP is 2 lower)
;
; Modifies:
;	DI, ES
;
; Called by:
;	save_regs, v86_ctrlc, virq_ret
;
DEFPROC	push_word
	sub	word ptr [VARS+VR_ESP],2
	push	dx
	xchg	dx,ax
	call	stk_ptr
	mov	es:[di],dx
	xchg	ax,dx
	pop	dx
	ret
ENDPROC	push_word

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pop_word
;
; Pops AX from the machine's stack.
;
; Inputs:
;	None
;
; Outputs:
;	AX = the word (and the machine's SP is 2 higher)
;
; Modifies:
;	AX, DI, ES
;
; Called by:
;	i21exec, main, pop_ret, term_prog, v86_ctrlc, virq_ret
;
DEFPROC	pop_word
	call	stk_ptr
	mov	ax,es:[di]
	add	word ptr [VARS+VR_ESP],2
	ret
ENDPROC	pop_word

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pop_ret
;
; Pops a far return address from the machine's stack into its CS:IP.
;
; Inputs:
;	None
;
; Outputs:
;	The machine's CS:IP (and SP) updated
;
; Modifies:
;	DI, ES
;
; Called by:
;	main, virq_ret
;
DEFPROC	pop_ret
	push	ax
	call	pop_word
	mov	word ptr [VARS+VR_EIP],ax
	call	pop_word
	mov	word ptr [VARS+VR_CS],ax
	pop	ax
	ret
ENDPROC	pop_ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; stk_ptr
;
; Returns a pointer to the top of the machine's stack (its SS:SP).
;
; Inputs:
;	None
;
; Outputs:
;	ES:DI -> the top of the stack
;
; Modifies:
;	DI, ES
;
; Called by:
;	pop_word, push_word
;
DEFPROC	stk_ptr
	push	ax
	mov	ax,word ptr [VARS+VR_SS]
	mov	di,word ptr [VARS+VR_ESP]
	call	seg_ptr
	pop	ax
	ret
ENDPROC	stk_ptr

	DEFSTR	COMMAND_COM,<"COMMAND.COM",0>
	DEFSTR	MOUSE_DEV,<"MOUSE:",0>
	DEFSTR	PATH_STR,<"PATH$=",22h>
;
; The vectors whose INTs (to a default vector) do nothing (eg, a breakpoint
; with no debugger, or an EGA's or VGA's call to the INT 10h before theirs).
;
	DEFLBL	NOP_INTS,byte
	db	INT_BP,INT_HW_KBD,INT_DOSIDLE,INT_DOSNET,INT_DOSMULTI
	db	INT_OLDVIDEO
NOP_INTS_LEN	equ	$ - NOP_INTS

	DEFWORD	our_ds,0		; our DS (for v86_ctrlc)
	DEFWORD	machine,0		; the machine's first selector
	DEFWORD	vid_sel,0		; our console's video memory selector
	DEFWORD	vid_seg,0		; and its segment in the machine
	DEFWORD	mou_vec,<STUB_TICK + 3>	; the machine's INT 33h default
	DEFLONG	rom_vid,0		; the ROM's video handler (see int10)
	DEFWORD	mach_paras,V86_PARAS	; its memory, in paragraphs
	DEFWORD	mach_top,<0,V86_PARAS SHR 12>	; and in bytes (a long)
	DEFWORD	root_psp,0		; the PSP of its first program
	DEFWORD	cur_psp,0		; and its current PSP
	DEFLONG	dta,0			; and the DTA
	DEFWORD	args,0			; our arguments (after the name)
	DEFLONG	path,0			; the next directory to search, if any
	DEFWORD	path_arg,0		; the PATH$ we were given, if any
	DEFBYTE	com_added,1		; zero if copy_name added ".COM"
	DEFWORD	run_sp,0		; our SP while the machine runs
	DEFBYTE	in_call,0		; nonzero during a call for a program
	DEFBYTE	idle_vec,0		; nonzero during an idle INT 28h
	DEFWORD	ctrlc_ip,0		; where a CTRLC interrupted it
	DEFWORD	ctrlc_cs,0
	DEFWORD	ctrlc_sp,0		; its SP in its CTRLC handler
	DEFBYTE	pop_up,0		; 1 if we've said we're waiting, 2 if
					; with a popup (see pop_on)
	DEFWORD	pop_pos,0		; the popup's offset in video memory
	DEFWORD	pop_pitch,0		; and the length of a row there
;
; The popup's text (after a space, and with one more), which is also the
; message for a console that can't have a popup.
;
	DEFLBL	POP_TEXT,byte
	db	" Not enough memory: waiting",13,10
	DEFLBL	POP_BEL,byte
	db	CHR_CTRLG		; (a beep)

CODE	ENDS

	end	main
