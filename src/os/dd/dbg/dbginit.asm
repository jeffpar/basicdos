;
; BASIC-DOS Loadable Serial Debugger (Initialization and Program Mode)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This is the part of DEBUG.COM that a driver doesn't keep (see dbgdev.asm):
; INIT, which opens the COM port and installs the hooks, and program mode.
; LINK puts it after the resident code, at resident_end, and it's the only
; part that calls DOS (so dbgdev.asm can omit DOSFUNC).  Since the resident
; code is in another module, the jumps that we patch there are computed at
; run time (see set_jmp).
;
; A driver does keep the first DSEC_AREA bytes, as the DS command's sector
; buffer, request packet, and stack (see dump_sec), so program mode's code
; comes first: a command that INIT performs (see sw_get) can then use them,
; while INIT's own code is still needed.
;
	DOSFUNC equ 1
	DOSHEAP equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	uart.inc
	include	sym.inc
	include	symapi.inc
	include	version.inc

CODE	segment word public 'CODE'

	EXTNEAR	<arm,cg1,cpu_call,ct1v,ct2a,dbg_brk,dbg_fault,dbgdev_com>
	EXTNEAR	<cmd_help,cmd_l,disarm,ip_mem,peek_b,resume,skip_space,step>
	EXTNEAR	<hw_off>
	EXTNEAR	<chk_over,end_command,parse_addr,parse_hex,poke_b>
	EXTNEAR	<get_char,get_line,gl1,hex_digit,mon3b,mon4,mon4a,mon_sp>
	EXTNEAR	<cmd_reset,newline,put_char,put_cmd,put_raw,put_string>
	EXTNEAR	<dc_0f,dc_386,op_sreg,parse_sec,rsc5,rsc6,rsc7>
	EXTNEAR	<help_line,help_tail>
	EXTNEAR	<sym_int,sym_load,sym_ext,sym_prog>
	EXTBYTE	<sym_buf,sym_pmode>
	EXTBYTE	<CMD_LN,CMD_Q,CMD_VEC,HELP_MSG,OPTAB,bp_tab,com_flow,command>
	EXTBYTE	<HELP_END,brk_skip,cpu_flags,mute,notstart,sess_num,CMD_IO>
	EXTBYTE	<tracing,DRIVE_MSG,READ_MSG,UNABLE_MSG>
	EXTWORD	<VEC_DRV,dump_base,dump_seg,prog_chars,start_hook>
	EXTWORD	<com_port,dos_scb,dos_seg,dos_vars,mem_seg,vec_save>
	EXTLONG	<old_com,old_fault>
	EXTABS	<BP_SET,BP_GO,CMD_MAX>

CMD_TAIL	equ	80h	; PSP_CMDTAIL (see com_main)
CMD_MODE	equ	55h	; PSP_MODE (see com_main)
SEC_BYTES	equ	512	; bytes per sector (see com_rd)
DSEC_STACK	equ	512	; DS's stack (see dump_sec)
DSEC_AREA	equ	SEC_BYTES + DDP_MAXSIZE + DSEC_STACK
	public	SEC_BYTES
INP_BYTES	equ	128	; bytes per line buffer (see com_line)
NOPROG_PARAS	equ	800h	; memory without a program (see com_mem)

	DEFLBL	resident_end
;
; The driver's sector buffer, request packet, and stack overlay what follows.
;
	DEFLBL	dsec_buf,byte
	org	$ + SEC_BYTES
	DEFLBL	dsec_pkt,byte
	org	$ + DDP_MAXSIZE + DSEC_STACK
	DEFLBL	dsec_end
	org	resident_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_main
;
; Program entry (via the DDH and in_buf).  Rebase CS so that offset 0 is the
; start of the file, as it is for the driver (see com_sels), and DDH_DATA is
; a data segment (or selector) for the same memory,
; then patch put_char and get_line to use DOS console I/O, enable Q, hook
; INT 00h, 01h, and 03h (unless there's a switch), and run the monitor on our
; own stack (just below the frame) rather than its small one (DOS calls run
; on the caller's stack).
;
; If the command tail names a program, copy the name to command (as a string)
; and load the program with DOS_PSP_EXEC1, which returns its initial SS:SP
; (with AX on top) and CS:IP in the EPB, and leaves its PSP current; the rest
; of the tail (from the space after the name) becomes the program's command
; tail, with its length stored in the name's last byte.  We then enter the
; monitor as if the program's first instruction had been interrupted.  When
; the program terminates (or Q terminates it), DOS returns here as well, to
; the instruction after the EXEC1 call (see PSP_EXIT), with our stack as it
; was and the other registers unknown, so com_runs tells the two apart.
;
; Without a program, we enter the monitor as if offset 0100h of a block of
; memory (see com_mem) had been interrupted, after storing a RET there, so G
; pops the zero that DOS pushed on our stack and runs the INT 20h at offset 0
; (psp_restvec then restores INT 00h, 01h, and 03h); for a switch, that's our
; PSP instead (over the DDH's JMP, which is done), so that /DM doesn't list
; the block.  That "program" shares our stack, so the monitor's stack leaves
; it 200h bytes (beyond the frame), enough for a stop inside a DOS call (and
; for resume's copy of the registers below it).
;
; A /H switch is skipped, since we halt at the prompt anyway (as a driver
; does only with /H; see dbgdev_init).  A tail that starts with any other
; switch (eg, /DB 40:0) is instead a command, which the monitor performs in
; place of displaying the registers, and then exits;
; INT 00h, 01h, and 03h aren't hooked, so that a dump shows their vectors as
; they are.
;
; We load a program with DOS_PSP_EXEC1 (load without starting), which fills
; in its initial SS:SP and CS:IP and leaves its PSP current, and enter the
; monitor as if the program's first instruction had been interrupted, so no
; breakpoint is needed to stop it there.
;
; The L command loads one that way after we've started (see com_l), which
; re-enters at cm1t to parse the new command tail, and ? lists our commands
; with the monitor's (see com_help).  At ring 3 (see com_sels), we change
; some JMPs (see COM_JMPS): CPU calls go to r3_cpu, T steps over an INT n
; (see ct1v), and we don't disable interrupts (which ring 3 can't); and GT,
; I, LN, O, VC, VL, and VT are invalid, as ? shows.  DG, DI, and DL are
; invalid in program mode in any ring (see dump_tbl).
;
; Inputs:
;	CS = DS = ES = our PSP (as DOS starts a COM program)
;
; Outputs:
;	None (it exits with DOS_PSP_RETURN)
;
; Modifies:
;	Any
;
; Called by:
;	com_exec2 (via cm8), COM_JMPS (patches cm5c),
;	com_l (via cm1t, via cm5b), com_quit (via cm9),
;	in_buf (its JMP, which the DDH's COM_JMP reaches), DOS (program entry)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	com_main,far
	include	chkdos.inc
	mov	bp,cs			; BP = our PSP's code segment
	call	com_sels		; AX = code, DX = data (PSP:0100h)
	push	ax
	mov	ax,offset cm1
	push	ax
	ret				; (RETF, since this is a FAR proc)
cm1:	mov	ds,dx
	ASSUME	DS:CODE
	mov	ds:[0].DDH_DATA,dx
	mov	[com_sp],sp		; com_main's stack (see com_exec2)
	mov	[com_ss],ss
	mov	[com_cs],bp
	inc	[com_runs]
	mov	[CMD_Q],'Q'
	mov	word ptr [com_last],CMD_MAX+1	; (INP_MAX; no line yet)
	mov	bl,es:[CMD_MODE]
	mov	bh,0
	add	bx,bx
	mov	ax,word ptr MODE_CHARS[bx]
	mov	[prog_chars],ax		; (see put_prompt)
	DOSUTIL	GETCSN			; CL = our session # (from 0)
	inc	cx
	mov	[sess_num],cl
	mov	[VEC_DRV],-1		; (we hook only INT 00h; see VEC_TAB)
	mov	[start_hook],offset com_exec2
	mov	word ptr [CMD_LN+1],offset com_l
	mov	si,offset COM_JMPS
	mov	cx,COM_NJMPS
	cmp	[com_r3],0		; at ring 3?
	jne	cm1a			; yes
	call	set_dos			; (which calls CPU)
	jmp	short cm1r
;
; At ring 3, DOS gives us CPU's flags (see SYSINFO).
;
cm1a:	push	es
	push	ds
	pop	es
	mov	di,offset command	; ES:DI -> SYSINFO (in command)
	mov	cl,-1
	DOSUTIL	QRYSCB			; get the system's SYSINFO
	pop	es
	mov	ah,[di].SI_CPUFLAGS	; AH = CPUF_* flags
	call	set_cpux
	mov	cl,COM_NJMPS + R3_NJMPS
	mov	word ptr [CMD_VEC+1],offset rc8	; (VC, VL, and VT fail)
	mov	word ptr [CMD_IO+1],offset rc8	; (and I and O, which fault)
	mov	word ptr [CMD_IO+4],offset rc8
cm1r:	lodsw
	xchg	bx,ax			; BX -> instruction
	lodsw				; AX = its new target
	call	set_jmp
	loop	cm1r
	mov	ax,sp
	sub	ax,330h			; leave the program room, and rebase
	mov	word ptr [mon_sp+1],ax
	push	ds
	push	cs
	pop	ds
	mov	dx,offset com_ctrlc	; DS:DX -> our CTRL-C handler
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSCTRLC
	int	21h
	pop	ds
	DEFLBL	cm1t,near		; (com_l re-enters here; see com_l)
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	si,CMD_TAIL+1		; ES:SI -> command tail (ES = PSP)
	mov	di,offset command
cm2:	mov	al,es:[si]
	inc	si
	cmp	al,' '			; skip leading spaces
	je	cm2
	cmp	al,dl			; a switch?
	jne	cm3			; no
	mov	al,es:[si]
	and	al,NOT 20h		; (upper-case the switch letter)
	cmp	al,'H'			; /H?
	jne	cm6			; no, so it's a command
	cmp	byte ptr es:[si+1],' '	; just /H (and not, eg, /HELP)?
	ja	cm6			; no
	inc	si			; yes, so skip it (we halt anyway)
	jmp	cm2
cm3:	cmp	al,' '			; space or CHR_RETURN ends the name
	jbe	cm4
	mov	[di],al
	inc	di
	mov	al,es:[si]
	inc	si
	jmp	cm3
;
; Copy the switch's command to command, in upper case (a long one spills
; into mon_stack, which program mode doesn't use), and change the monitor to
; perform it in place of displaying the registers (at mon3b), and to exit in
; place of prompting for another command (at mon4).  INT 00h, 01h, and 03h
; are never hooked, so the exit (at cm9c) skips swap_vecs.
;
cm6:	mov	al,es:[si]
	inc	si
	cmp	al,'a'
	jb	cm6a
	cmp	al,'z'
	ja	cm6a
	sub	al,'a'-'A'
cm6a:	cmp	al,CHR_RETURN		; end of the tail?
	je	cm6b			; yes
	mov	[di],al
	inc	di
	jmp	cm6
cm6b:	mov	byte ptr [di],0
	mov	bx,offset mon3b
	mov	ax,offset mon4a
	call	set_jmp
	mov	bx,offset mon4
	mov	ax,offset cm9c
	call	set_jmp
	jmp	cm5a
cm4:	mov	byte ptr [di],0
	cmp	di,offset command	; was there a name?
	je	cm5			; no
	dec	si			; ES:SI -> the rest of the tail
	mov	cx,si
	mov	al,es:[CMD_TAIL]
	add	al,CMD_TAIL+1
	sub	al,cl			; AL = its length (tail length - name)
	dec	si
	mov	es:[si],al		; stored just before it
	mov	[epb_tail]._OFF,si
	mov	[epb_tail]._SEG,es
	mov	[epb_fcb1]._OFF,-1	; let DOS build the FCBs from the tail
	call	hook_vecs
	push	ds
	pop	es
	mov	bx,offset epb		; ES:BX -> EPB
	mov	dx,offset command	; DS:DX -> program name
	mov	ax,DOS_PSP_EXEC1
	int	21h			; load it (termination returns here)
	mov	ds,cs:[0].DDH_DATA
	jc	cm7			; it couldn't be loaded
	cmp	[com_runs],1		; did we just load it (0 for L)?
	jbe	cm4c			; yes
	jmp	cm8			; no, it terminated
cm4c:	mov	[com_runs],2
	mov	[notstart],1		; stop at the entry; start it on resume
	call	com_sym
	mov	ah,DOS_PSP_GET
	int	21h			; BX = the program's PSP
	pushf
	pop	cx			; CX = flags (with interrupts enabled)
	cmp	[com_r3],0		; at ring 3 (where we can't CLI)?
	jne	cm4t			; yes (and interrupts land on SP0)
	cli
cm4t:	mov	ss,[epb_sp]._SEG	; (MOV SS holds interrupts for MOV SP)
	mov	sp,[epb_sp]._OFF
	pop	ax			; AX = the program's initial AX
	push	cx
	push	[epb_ip]._SEG
	push	[epb_ip]._OFF		; its CS:IP (as if interrupted there)
	mov	ds,bx
	mov	es,bx			; DS = ES = PSP, and the rest are zero
	sub	bx,bx
	mov	cx,bx
	mov	dx,bx
	mov	si,bx
	mov	di,bx
	mov	bp,bx
	jmp	short cm5c
	ASSUME	DS:CODE
cm5:	call	hook_vecs
cm5b:	call	com_mem			; AX = code segment, ES = its data segment
	jmp	short cm5f
cm5a:	mov	ax,[com_cs]		; (our PSP's code segment)
cm5f:	mov	byte ptr es:[100h],0C3h	; RET
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	pushf
	push	ax
	mov	ax,100h
	push	ax
	sub	ax,ax			; (AX = 0 in the frame)
cm5c:	cli				; (a JMP to dbg_brk at ring 3)
	jmp	dbg_brk
	ASSUME	DS:CODE
cm7:	mov	si,offset FIND_MSG
	cmp	al,ERR_NOFILE		; file not found?
	je	cm7b			; yes
	cmp	al,ERR_NOPATH		; path not found?
	je	cm7b			; yes
	mov	si,offset LOAD_MSG
cm7b:	mov	bx,offset command	; BX -> the program name
	call	put_err
	jmp	short cm9r
cm8:	call	hw_off			; (ended with our breakpoints enabled)
	cmp	[com_runs],2		; did the program terminate itself?
	jne	cm9b			; no, Q did
	mov	ah,DOS_PSP_RETCODE
	int	21h			; AH = exit type
	test	ah,ah			; EXTYPE_NORMAL?
	jnz	cm9b			; no (eg, a divide error DOS reported)
	mov	si,offset TERM_MSG
	call	put_string
cm9a:	call	newline
cm9r:	cmp	[com_runs],1		; did an L command fail to load one?
	jae	cm9b			; no
	jmp	com_lf			; yes, so we keep running

;
; Exit (Q, or at cm9c, the end of a switch's command).  If a program is
; loaded, terminate it first, which brings us back to cm8, and then exit with
; its exit code.
;
cm9:	call	disarm
	cmp	[com_runs],2		; is a program loaded?
	jne	cm9b			; no
	inc	[com_runs]		; yes (and Q is terminating it)
;
; ES may still be the program's (as it is if Q is the first command), which
; DOS would reload on the way back here, after freeing it.
;
	push	ds
	pop	es
	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
cm9b:	call	swap_vecs
cm9c:	mov	ah,DOS_PSP_GET
	int	21h			; BX = our PSP
	mov	ah,DOS_PSP_RETCODE
	int	21h			; AL = the program's exit code (or 0)
	cmp	[com_r3],0		; at ring 3?
	jne	cm9e			; yes (DOS frees our copy)
;
; Free the segments (or selectors) from com_sels, after switching SS, DS,
; and ES to our PSP, and CS to the PSP's code segment, since reloading a
; freed selector would fault.  We may be on the monitor's stack (eg, for Q)
; or already on com_main's (if the program ended), so we start the latter over.
;
	mov	dx,cs
	mov	cx,cs:[0].DDH_DATA	; DX and CX to free
	cli
	mov	ss,bx
	mov	sp,[com_sp]
	sti
	mov	ds,bx
	mov	es,bx
	push	cs:[com_cs]
	mov	bx,offset cm9d + 100h
	push	bx
	ret				; (RETF to PSP:cm9d)
cm9d:	push	ax
	mov	bx,dx
	call	com_free
	mov	bx,cx
	call	com_free
	pop	ax
cm9e:	mov	ah,DOS_PSP_RETURN
	int	21h
ENDPROC	com_main

MODE_CHARS	db	"<>[]()"	; for PSPMODE_REAL, PROT, and V86

	DEFLBL	LOAD_MSG,byte
	db	"load ",0
	DEFLBL	FIND_MSG,byte
	db	"find ",0
	IFDEF DEBUG
	DEFLBL	ERRNUM_MSG,byte
	db	" (",0
	ENDIF
	DEFLBL	TERM_MSG,byte
	db	"Program terminated normally",0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_mem
;
; Allocates memory for the registers to point to when there's no program, so
; that commands whose addresses default to DS or CS (eg, A, E, and LS) don't
; overwrite our own, and copies our PSP to it (for the INT 20h at offset 0).
;
; Inputs:
;	DS = our data, ES = our PSP
;
; Outputs:
;	AX = code segment, ES = data segment (our PSP's, if there's no memory)
;
; Modifies:
;	AX, BX, CX, SI, DI, ES
;
; Called by:
;	com_main
;
DEFPROC	com_mem
	mov	bx,NOPROG_PARAS
	mov	cx,2
cmm1:	mov	ax,DOS_MEM_ALLOC SHL 8
	int	21h			; AX = segment
	jnc	cmm2
	cmp	bx,20h			; is enough available?
	jb	cmm8			; no
	loop	cmm1			; yes, so try that (once)
	jmp	short cmm8
cmm2:	mov	[com_blk],ax		; (see com_l)
	xchg	bx,ax			; BX = the block
	DOSUTIL	ALIAS,0			; AX = its code segment
	jc	cmm8
	push	ds
	push	es
	pop	ds			; DS = our PSP
	mov	es,bx
	sub	si,si
	sub	di,di
	mov	cx,80h
	rep	movsw			; copy our PSP to the block
	pop	ds
	ret
cmm8:	mov	ax,[com_cs]
	ret
ENDPROC	com_mem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_sym
;
; Loads the symbol file of the program that we just loaded, if it has one
; (see sym_load), and records where its segments are (see sym_prog).
;
; Inputs:
;	command (the program's name), epb_ip (its CS:IP)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	com_main
;
DEFPROC	com_sym
;
; The monitor hasn't run yet, so cpu_mode isn't set: ask CPU for the mode, as
; the monitor does (at ring 3, where we can't, selectors are our segments).
; The flags are preserved because the program starts with them (see cm4c).
;
	pushf
	push	ds
	pop	es
	mov	di,offset sym_buf	; ES:DI -> buffer (for GDTR and IDTR)
	mov	ah,CPU_SYSREGS
	call	cpu_call		; AX = MSW
	mov	cl,0
	jc	csy1
	and	al,ADDR_SEL		; (the MSW's PE bit)
	mov	cl,al
csy1:	mov	si,offset command
	push	cx
	call	sym_ext
	pop	cx
	jc	csy9
	call	sym_load
	jc	csy9
	mov	ah,DOS_PSP_GET
	int	21h			; BX = the program's PSP
	mov	ax,[epb_ip]._SEG	; AX = the program's CS
;
; A 32-bit (LE) program's file has nothing that says it's one, but its stack
; is in its PSP, and it doesn't start at 100h (see load_le), which is true of
; no other program.  Its objects are in a flat machine that we can't reach,
; so they aren't placed: as 16-bit segments, their symbols would be wrong.
;
	cmp	bx,[epb_sp]._SEG	; is its stack in its PSP?
	jne	csy2			; no
	cmp	[epb_ip]._OFF,100h	; and does it start as a COM does?
	jne	csy9			; no
csy2:	mov	cl,[sym_pmode]
	mov	ch,cl
	or	ch,[com_r3]		; (at ring 3, selectors are segments)
	call	sym_prog
csy9:	popf
	ret
ENDPROC	com_sym

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_quit
;
; Program mode's Q command.
;
; Inputs:
;	SI -> command text after the Q
;
; Outputs:
;	Carry set if the command was invalid (otherwise, we exit)
;
; Modifies:
;	Any
;
; Called by:
;	CMD_Q (its CMD_TABLE entry, which com_main enables)
;
DEFPROC	com_quit
	call	end_command
	jc	cq9
	jmp	cm9
cq9:	ret
ENDPROC	com_quit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_exec2
;
; The monitor's first resume (G, T, or P) of a just-loaded program comes here
; (see resume and notstart in dbgdev.asm), to start the program, rather than
; IRET to it: we start it with DOS_PSP_EXEC2, which, unlike an IRET, blocks us
; as its parent, so that when it terminates, DOS returns here, and we go to
; cm8 (exactly as a program loaded on our command line does).  Breakpoints and
; single-steps stop it meanwhile (nested, as usual), and resume with an IRET.
;
; We run on com_main's stack (see cm1), not the monitor's small one, since the
; EXEC2 call (and, in real mode, the program it runs) needs the room; and if
; the monitor was tracing (T or P), we start the program single-stepping (its
; trap flag), which psp_exec keeps, so no breakpoint is written (eg, in an NE
; program's code).  A register the user changed before this first resume isn't
; applied (the program starts at its loaded entry).
;
; Inputs:
;	DS = our data, and epb set by DOS_PSP_EXEC1 (see com_main)
;
; Outputs:
;	None (it continues at com_main's cm8)
;
; Modifies:
;	Any
;
; Called by:
;	com_main (sets start_hook, which resume jumps to)
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	com_exec2
	cmp	[com_r3],0		; at ring 3 (where we can't CLI)?
	jne	cx1			; yes
	cli
cx1:	mov	ss,[com_ss]		; (MOV SS holds interrupts for MOV SP)
	mov	sp,[com_sp]		; com_main's stack (see cm1)
	cmp	[com_r3],0
	jne	cx2			; (ring 3 keeps interrupts on)
	sti
cx2:	sub	dx,dx			; DX = 0 (no trap flag)
	cmp	[tracing],0		; a T or P (single-step the first)?
	jz	cx3			; no
	mov	dx,0100h		; yes, so ask psp_exec to set FL_TRAP
cx3:	push	ds
	pop	es
	mov	bx,offset epb		; ES:BX -> EPB
	mov	ax,DOS_PSP_EXEC2
	int	21h			; start it (termination returns here)
	mov	ds,cs:[0].DDH_DATA
	jmp	cm8
ENDPROC	com_exec2

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_l
;
; Program mode's L command (in place of cmd_l): L file [arguments] loads a
; program, if none is loaded, as if our command line had named it.  The rest
; of the line becomes our PSP's command tail, and with the vectors unhooked
; (since com_main hooks them again), com_main parses it on its original
; stack; if the program can't be loaded, com_main comes back to com_lf, which
; stops again, as it does with no program.  LM and LN are still cmd_l's (but
; not LN at ring 3, where it needs CPU), and LS reads sectors (see com_rd),
; whether or not a program is loaded.
;
; Inputs:
;	SI -> command text after the L
;	DS = our data
;
; Outputs:
;	Carry set if the command was invalid (a program load doesn't return)
;
; Modifies:
;	Any
;
; Called by:
;	com_main (sets CMD_LN's entry; also via com_lf), com_rd (via ld9)
;
DEFPROC	com_l
	mov	al,[si]
	cmp	al,'M'			; LM?
	je	ld0			; yes
	cmp	al,'N'			; LN?
	jne	ld1			; no
	cmp	[com_r3],0		; at ring 3?
	jne	ld9			; yes (no LN)
ld0:	jmp	cmd_l
ld1:	cmp	al,'S'			; LS?
	je	com_rd			; yes
	call	skip_space
	cmp	[com_runs],1		; is a program loaded?
	jne	ld9			; yes
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	al,[si]
	cmp	al,dl			; a switch?
	je	ld9			; yes (L takes only a program)
	cmp	al,1			; no program at all?
	jb	ld9			; no
	mov	ah,DOS_PSP_GET
	int	21h			; BX = our PSP
	mov	es,bx
	mov	di,CMD_TAIL+1
ld2:	lodsb
	stosb				; copy the rest of the line
	test	al,al
	jnz	ld2
	mov	byte ptr es:[di-1],CHR_RETURN
	xchg	ax,di
	sub	al,CMD_TAIL+2
	mov	es:[CMD_TAIL],al	; AL = its length
	call	swap_vecs		; (cm4 hooks them again)
	sub	ax,ax
	mov	[com_runs],al		; (an L command is loading it)
	xchg	ax,[com_blk]
	test	ax,ax			; did we allocate a block (see com_mem)?
	jz	ld2a			; no
	push	es
	mov	es,ax
	mov	ah,DOS_MEM_FREE		; yes, so the program can have it
	int	21h
	pop	es
ld2a:
;
; Re-enter com_main's command parsing (cm2) to load the program as if we were
; invoked with it, on com_main's stack rather than the monitor's small one
; (see cm1 and com_exec2), with interrupts on, as com_main has them.
;
	cmp	[com_r3],0		; at ring 3 (where we can't CLI)?
	jne	ld3			; yes
	cli
ld3:	mov	ss,[com_ss]		; (MOV SS holds interrupts for MOV SP)
	mov	sp,[com_sp]		; com_main's stack (see cm1)
	cmp	[com_r3],0
	jne	ld4			; (ring 3 keeps interrupts on)
	sti
ld4:	jmp	cm1t
ld9:	stc
	ret
;
; com_lf
;
; com_main comes here when an L command's program couldn't be loaded, to stop
; with no program, as at cm5b (where the vectors are hooked).
;
	DEFLBL	com_lf,near
	inc	[com_runs]		; (running, with no program)
	mov	ah,DOS_PSP_GET
	int	21h			; BX = our PSP
	mov	es,bx
	jmp	cm5b
ENDPROC	com_l

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_rd
;
; LS drive: sector count address reads sectors to memory, opening the drive as
; a volume (a filename that's only a drive), whose file offsets are sector
; numbers times SEC_BYTES (which all of our disk drivers assume; see
; sec_seek), and closing it afterward.  The default segment is the same as
; E's, and each sector goes through sec_buf, so that it can be stored wherever
; E can store it.  A failure leaves any sectors already stored.
;
; Inputs:
;	SI -> command text after the L
;
; Outputs:
;	Carry set if the command or the memory is invalid; otherwise, carry
;	clear (after displaying any error)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	com_l
;
DEFPROC	com_rd
	inc	si
	call	skip_space
	push	si
	call	parse_sec		; DX:AX = first sector
	pop	bx			; BX -> drive name
	jc	ld9
	mov	word ptr [sec_buf],ax	; (which isn't in use yet)
	mov	word ptr [sec_buf+2],dx
	call	parse_hex		; AX = number of sectors
	jc	ld9
	push	ax
	mov	bp,[dump_seg]
	call	parse_addr		; BP:AX = address
	pop	cx			; CX = number of sectors
	jc	ld9
	mov	[mem_seg],bp
	xchg	bp,ax			; BP = offset
	call	end_command		; anything else on the line?
	jc	ld9			; yes
	jcxz	ld9			; (there must be at least one sector)
	mov	ax,SEC_BYTES
	mul	cx			; DX:AX = number of bytes
	add	ax,bp
	adc	dx,0
	sub	ax,1
	sbb	dx,0			; DX:AX = offset of the last byte
	jnz	ld9			; (it must be within the segment)
	mov	byte ptr [bx+2],0	; (end the drive name)
	mov	dx,bx			; DS:DX -> drive name
	mov	ax,DOS_HDL_OPENRO
	int	21h			; AX = handle
	mov	si,offset READ_MSG
	jc	put_err			; (eg, a file is open for writing)
	push	bx			; save the drive name
	xchg	bx,ax			; BX = handle
	mov	di,bp			; mem_seg:DI -> memory
	mov	bp,cx			; BP = number of sectors
	mov	ax,word ptr [sec_buf]
	mov	dx,word ptr [sec_buf+2]	; DX:AX = first sector
	call	sec_seek
	jc	rd5
rd2:	mov	cx,SEC_BYTES
	mov	dx,offset sec_buf	; DS:DX -> sector buffer
	mov	ah,DOS_HDL_READ
	int	21h			; AX = bytes read
	jc	rd5
	cmp	ax,cx			; did the sector exist (read in full)?
	jne	rd5			; no (AX is displayed as an error code)
	mov	si,dx
rd3:	lodsb
	call	poke_b			; (carry set if the address is invalid)
	jc	rd4
	loop	rd3
	dec	bp
	jnz	rd2
rd4:	sbb	si,si			; SI = -1 if not valid, or zero
	jmp	short rd6
rd5:	mov	si,offset READ_MSG
rd6:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
	pop	bx			; BX -> drive name
	test	si,si			; were they all stored?
	jz	rd9			; yes (carry clear)
	jns	put_err			; no, a sector couldn't be read
rd8:	stc				; no, the memory isn't valid
rd9:	ret
ENDPROC	com_rd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_err
;
; Displays "Unable to", a verb, and a name, plus the error in DEBUG builds, or
; if the error is ERR_BADDRIVE, simply "Invalid drive".
;
; Inputs:
;	AX = error code
;	SI -> verb (eg, LOAD_MSG)
;	BX -> name
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, SI (and CX and DX in DEBUG builds)
;
; Called by:
;	com_main, com_rd
;
DEFPROC	put_err
	cmp	ax,ERR_BADDRIVE		; no such drive?
	jne	pe1			; no
	mov	si,offset DRIVE_MSG
	call	put_string
	jmp	short pe9
pe1:
	IFDEF DEBUG
	push	ax			; save the error code
	ENDIF
	push	si
	mov	si,offset UNABLE_MSG
	call	put_string
	pop	si
	call	put_string
	mov	si,bx
	call	put_string		; display the name
	IFDEF DEBUG
	mov	si,offset ERRNUM_MSG
	call	put_string
	pop	ax
	call	put_dec			; display the error code
	mov	al,')'
	call	put_char
	ENDIF
pe9:	call	newline
	clc
	ret
ENDPROC	put_err

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sec_seek
;
; Seeks a volume handle to a sector, whose offset must fit in 32 bits.
;
; Inputs:
;	BX = handle
;	DX:AX = sector
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, and AX isn't
;	ERR_BADDRIVE (see put_err)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	com_ds, com_rd
;
	ASSERT	SEC_BYTES,EQ,512	; (see the shifts below)
DEFPROC	sec_seek
	cmp	dx,80h			; is the sector's offset 32 bits?
	cmc
	xchg	ax,dx			; AX:DX = sector
	jc	ssk9			; no (and AX is 80h or more)
	mov	ch,al
	mov	cl,dh
	mov	dh,dl
	mov	dl,0
	shl	dx,1
	rcl	cx,1			; CX:DX = sector * SEC_BYTES
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
ssk9:	ret
ENDPROC	sec_seek

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_ds
;
; Program mode's read_sec (for DS): reads the sector into sec_buf as com_rd
; does, through a volume handle (closed before the dump, since a CTRL-C can
; end that), and returns to read_sec to dump it there, or to display the
; driver's messages.
;
; Inputs:
;	BX = drive # (0 for A:)
;	DX:AX = sector
;
; Outputs:
;	Carry clear if successful, set if not (see read_sec)
;
; Modifies:
;	Any
;
; Called by:
;	read_sec
;
DEFPROC	com_ds
	push	dx
	push	ax
	mov	di,offset sec_buf
	mov	[dump_base],di		; (see dump_rows)
	mov	dx,di			; DS:DX -> drive name
	xchg	ax,bx
	add	ax,(':' SHL 8) + 'A'
	mov	[di],ax
	mov	byte ptr [di+2],0
	mov	ax,DOS_HDL_OPENRO
	int	21h			; AX = handle
	xchg	bx,ax			; BX = handle, or error code
	pop	ax
	pop	dx			; DX:AX = sector
	jc	cds8
	call	sec_seek
	jc	cds7
	mov	cx,SEC_BYTES
	mov	dx,offset sec_buf	; DS:DX -> sector buffer
	mov	ah,DOS_HDL_READ
	int	21h			; AX = bytes read
	jc	cds7
	cmp	ax,cx			; did the sector exist (read in full)?
cds7:	pushf
	mov	ah,DOS_HDL_CLOSE
	int	21h
	popf
	jc	cds9			; no
	jmp	rsc5
cds8:	cmp	bx,ERR_BADDRIVE		; no such drive?
	jne	cds9			; no
	jmp	rsc6
cds9:	jmp	rsc7
ENDPROC	com_ds

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_help
;
; Program mode's ? command (in place of cmd_help): HELP_MSG's lines, merged in
; order with our own (com_lines, for L, LS, and Q), except at ring 3, the
; lines for the commands that we don't support there (R3_NOHELP), which are
; skipped, and for the last line (for CTRL-A, which DOS's line editing uses),
; which com_lines' last line (which points to HELP KEYS) replaces; help_line
; skips any line for another letter, and a group's commands (see cmd_help).
;
; Inputs:
;	DS = our data, help_key = '?' or a command letter
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, CX, DX, SI, ES
;
; Called by:
;	COM_JMPS (makes cmd_help a JMP to it)
;
DEFPROC	com_help
	push	ds
	pop	es
	cld
	mov	si,offset HELP_MSG
	mov	bx,offset com_lines	; BX -> our next line
ch1:	cmp	si,offset HELP_END	; the last line?
	je	ch5			; yes
	mov	ax,[bx]
	mov	dx,[si]
	xchg	al,ah
	xchg	dl,dh
	cmp	ax,dx			; does our next line come first?
	ja	ch2			; no
	xchg	bx,si
	call	help_line
	xchg	bx,si
	jmp	ch1
ch2:	mov	ax,[si]			; AX = the line's first two characters
	push	di
	mov	di,offset R3_NOHELP
	mov	cx,COM_NNOHELP
	cmp	[com_r3],0		; at ring 3?
	je	ch2a			; no
	mov	cl,R3_NNOHELP
ch2a:	repne	scasw			; one we don't support?
	pop	di
	jne	ch3			; no, so display it (see help_line)
	inc	[mute]			; yes, so skip it
	call	help_line
	dec	[mute]
	jmp	ch1
ch3:	call	help_line
	jmp	ch1
ch5:	lea	si,[bx+1]		; SI -> com_lines' last line
	jmp	help_tail		; (which returns carry clear)
ENDPROC	com_help

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_sels
;
; Returns a code segment (or selector) and a data segment (or selector) for
; PSP:0100h, where our file starts: in real mode, CS+10h for both, and in
; protected mode, selectors from CPU (CPU_MAP), which com_main frees when we
; exit.  This runs before com_main switches to them (so it can't use any
; absolute addresses), and exits if CPU has no selectors.
;
; At ring 3 (only in protected mode, where CS is a code alias, not DS), we
; can't call CPU, so we copy ourselves (from PSP:0100h up to our stack) to
; offset 0 of a block of our own instead, which DOS frees when we exit, and
; return its selector and code alias, with com_r3 set in the copy.
;
; Inputs:
;	CS = our PSP's code segment, DS = ES = our PSP
;
; Outputs:
;	AX = code segment, DX = data segment
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	com_main
;
DEFPROC	com_sels
	mov	ax,cs
	mov	dx,ds
	cmp	ax,dx			; is CS our PSP (real mode)?
	je	csl0			; yes
	test	al,3			; ring 3?
	jnz	csl2			; yes
csl0:	mov	ah,CPU_GETINFO
	call	cpu_call		; AH = CPUF_* flags
	mov	al,0
	test	ah,CPUF_PM		; is CS a selector?
	jz	csl1			; no
	mov	al,ADDR_SEL		; yes
csl1:	mov	bx,cs
	mov	ah,CPU_SEGINFO
	call	cpu_call		; DX:CX = our PSP's address
	add	cx,100h
	adc	dx,0			; DX:CX = PSP:0100h
	mov	si,1
	sub	di,di			; SI:DI = 64K
	push	dx
	push	cx
	mov	ax,(CPU_MAP SHL 8) OR MEMF_CODE
	call	cpu_call		; AX = code segment
	pop	cx
	pop	dx
	jc	csl9
	push	ax
	mov	ax,CPU_MAP SHL 8	; (a data segment)
	call	cpu_call		; AX = data segment
	xchg	dx,ax
	pop	ax
	jc	csl9
	ret
csl2:	mov	bx,sp
	mov	cl,4
	shr	bx,cl			; BX = paras (up to our stack)
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_CBLK
	int	21h			; AX = the block's selector
	jc	csl9
	mov	es,ax
	mov	si,100h
	sub	di,di
	mov	cx,sp
	sub	cx,si
	shr	cx,1
	cld
	rep	movsw			; copy PSP:0100h up to our stack
	inc	es:[com_r3]
	push	ds
	pop	es			; (ES = PSP again)
	xchg	bx,ax			; BX = the copy's selector
	DOSUTIL	ALIAS,0			; AX = its code alias
	mov	dx,bx
	jnc	csl8
csl9:	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h			; (we can't run without them)
csl8:	ret
ENDPROC	com_sels

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_free
;
; Frees the segment (or selector) in BX (see com_sels); in real mode,
; there's nothing to free.  It runs at PSP:0000h (see cm9d), so it can't use
; any absolute addresses.
;
; Inputs:
;	BX = segment (or selector)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	com_main
;
DEFPROC	com_free
	push	cx
	sub	cx,cx			; (one selector)
	mov	ah,CPU_UNMAP
	call	cpu_call
	pop	cx
	ret
ENDPROC	com_free

;
; DTREG assembles SGDT or SIDT (op) with a 6-byte operand (mem), as it does in
; 386dev.inc: MASM5 calls that size an FWORD, but MASM 4.00 has no FWORD (.TYPE
; says it's undefined) and wants a QWORD.
;
DTREG	macro	op,mem
IF .TYPE FWORD
	op	fword ptr mem
ELSE
	op	qword ptr mem
ENDIF
	endm

	.286p

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_cpu
;
; At ring 3, CPU calls come here (see cpu_call), since ring 3 code can't call
; CPU: CPU_RWMEM accesses the memory itself (see r3_rwmem), CPU_QUERY asks DOS
; for the block (see DOS_UTL_QRYMEM), and CPU_SEGINFO returns a GDT selector's
; base (see r3_base), or an LDT selector (with RPL 3) in place of its base, so
; that at_ip can still compare addresses; anything else fails (eg, CPU_SYSREGS,
; so that the monitor works as it does with the 8086 CPU).  DM's first
; CPU_QUERY also finds DOS's selector (see r3_dos), for md_sys.  CPU_DEBUG
; goes to DOS as well (see DOS_UTL_MAPSEG), which takes a breakpoint's
; address as it was set (BX:SI; see hw_arm), not as a linear address.
;
; Inputs:
;	The same as CPU's
;
; Outputs:
;	The same as CPU's (but a failure leaves AX unchanged)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	COM_JMPS (makes cpu_call a JMP to it),
;	com_main (via rc8, which it makes CMD_VEC's entry, so VC, VL, VT fail)
;
DEFPROC	r3_cpu
	cmp	ah,CPU_RWMEM
	je	r3_rwmem
	cmp	ah,CPU_DEBUG
	jne	rc0a
	push	cx
	push	di
	mov	di,cx			; DX:DI = value
	xchg	cx,ax			; CL = debug register #
	DOSUTIL	MAPSEG,7
	pop	di
	pop	cx
	ret
rc0a:
	cmp	ah,CPU_QUERY
	jne	rc1
	test	bx,bx			; the first block?
	jnz	rc0			; no
	call	r3_dos
rc0:	mov	cx,bx			; CX = PMB #
	mov	dl,4			; DL = 4 (copy its PMB to ES:DI)
	DOSUTIL	QRYMEM
	ret
rc1:	cmp	ah,CPU_SEGINFO
	jne	rc8
	test	al,ADDR_PHYS OR ADDR_LIN OR ADDR_RIGHTS	; (we can't tell)
	jnz	rc8
	mov	dx,bx
	or	dl,3
	sub	cx,cx			; DX:CX = the selector, as an address
	test	bl,4			; an LDT selector (and carry clear)?
	jnz	rc9			; yes
	push	bx
	push	si
	call	r3_base			; DX:CX = its base
	pop	si
	pop	bx
rc9:	ret
rc8:	stc
	ret
ENDPROC	r3_cpu

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_rwmem
;
; Copies CX bytes from BX:SI to ES:DI (or with ADDR_WRITE, from ES:DI to
; BX:SI), if LSL, VERR, and VERW say that the selector allows it (so that
; we don't fault).  A code selector isn't writable, so if it's the code alias
; of a block (eg, a COM program's CS, or an NE program's code segment, for a
; breakpoint or an E), we write through the block's own selector instead.  A
; selector that LSL rejects may still be readable, by address (see r3_base),
; which stores whole words, as mem_val has room for.  It preserves only DS
; (mem_io, the only caller, saves the rest).
;
; Inputs:
;	AL = ADDR_* flags (ADDR_WRITE for a write), CX = number of bytes
;	BX:SI -> memory, ES:DI -> buffer
;
; Outputs:
;	Carry set if the memory can't be accessed
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	r3_cpu
;
DEFPROC	r3_rwmem
	push	ds
	mov	dx,cx
	dec	dx
	add	dx,si			; DX = offset of the last byte
	jc	rw8			; (it wraps)
	push	ax
	lsl	ax,bx			; AX = the segment's limit
	jnz	rw5			; (it's not one that we can use)
	cmp	dx,ax			; is the last byte within it?
	pop	ax
	ja	rw8			; no
	test	al,ADDR_WRITE		; a write?
	jnz	rw2			; yes
	verr	bx			; can we read it?
	jnz	rw8			; no
	mov	ds,bx			; DS:SI -> memory (ES:DI -> buffer)
	jmp	short rw4
rw2:	verw	bx			; can we write it?
	jz	rw3			; yes
	DOSUTIL	ALIAS,1			; AX = the block it's a code alias of
	jc	rw8			; (it's not)
	verw	ax			; can we write that?
	jnz	rw8			; no
	xchg	bx,ax			; BX = the block's selector
rw3:	push	es
	pop	ds			; DS:DI -> buffer
	mov	es,bx
	xchg	si,di			; DS:SI -> buffer, ES:DI -> memory
rw4:	rep	movsb
	clc
	jmp	short rw9
rw5:	pop	ax
	test	al,ADDR_WRITE		; a write?
	jnz	rw8			; yes (we can only read by address)
	push	si
	push	dx
	call	r3_base			; DX:CX = base, AX = limit
	pop	bx			; BX = offset of the last byte
	pop	si
	jc	rw8
	cmp	ax,bx			; is it within the limit?
	jb	rw8			; no
	sub	bx,si			; BX = number of bytes - 1
	add	cx,si
	adc	dx,0			; DX:CX = address of the bytes
rw6:	push	bx
	call	r3_peek			; AX = the word there
	pop	bx
	jc	rw8
	stosw
	sub	bx,2			; more bytes?
	jns	rw6			; yes
	clc
	jmp	short rw9
rw8:	stc
rw9:	pop	ds
	ret
ENDPROC	r3_rwmem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_dos
;
; Records the selector in the INT 20h gate as DOS's (DOS_MSC_GETVARS's ES
; doesn't survive the return to ring 3).  SIDT and SGDT aren't privileged.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	dos_seg = DOS's selector (unless the gate can't be read)
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	r3_cpu
;
DEFPROC	r3_dos
	push	bx
	sub	sp,6
	mov	si,sp
	DTREG	sidt,<ss:[si]>
	pop	ax
	pop	cx
	pop	dx
	mov	dh,0			; DX:CX = the IDT's base
	add	cx,INT_DOSTERM * 8 + 2
	adc	dl,0			; DX:CX -> the gate's selector
	call	r3_peek			; AX = the selector
	jc	rds8
	mov	[dos_seg],ax
rds8:	pop	bx
	ret
ENDPROC	r3_dos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_base
;
; Reads the descriptor of a GDT selector.  Ring 3 can't use one that isn't
; DPL 3 (eg, the BIOS data selector or a driver's), but its base and limit
; are in the GDT, which is below 1Mb, in memory that we can read (see
; r3_peek), and which doesn't cross a 64K boundary.
;
; Inputs:
;	BX = selector
;
; Outputs:
;	Carry clear if valid: DX:CX = base, AX = limit
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	r3_cpu, r3_rwmem
;
DEFPROC	r3_base
	test	bl,4			; is it in the LDT?
	jnz	rb8			; yes
	sub	sp,6
	mov	si,sp
	DTREG	sgdt,<ss:[si]>
	pop	ax			; AX = the GDT's limit
	pop	cx
	pop	dx
	mov	dh,0			; DX:CX = its base
	and	bl,NOT 7
	cmp	ax,bx			; is the selector within the limit?
	jb	rb9			; no (and carry is set)
	add	cx,bx
	adc	dl,0			; DX:CX -> descriptor
	call	r3_peek			; AX = its limit
	push	ax
	call	r3_peek			; AX = its base (bits 0-15)
	push	ax
	call	r3_peek			; AL = base (bits 16-23), AH = access
	pop	cx			; CX = base (bits 0-15)
	pop	bx			; BX = limit
	test	ah,ah			; is it present (the top bit)?
	jns	rb8			; no
	mov	dl,al
	mov	dh,0			; DX:CX = base
	xchg	ax,bx			; AX = limit (and carry is clear)
	ret
rb8:	stc
rb9:	ret
ENDPROC	r3_base

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_peek
;
; Returns the word at physical address DX:CX, below 1Mb, and advances CX
; past it.  It doesn't use DOS_UTL_MAPSEG's selector, because a session has
; only one, and replacing it would free one that our parent may still be using
; (eg, for a BASIC program's DEF SEG).
;
; Inputs:
;	DX:CX = physical address
;
; Outputs:
;	Carry clear if successful: AX = word
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	r3_base, r3_dos, r3_rwmem
;
DEFPROC	r3_peek
	mov	bx,dx
	mov	si,cx
	DOSUTIL	MAPSEG,1
	inc	cx
	inc	cx			; (which leaves carry alone)
	ret
ENDPROC	r3_peek
	.8086

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_go
;
; At ring 3, G, P, and T resume through here (in place of cg1).  To go past a
; breakpoint at CS:IP, cg1 single-steps its instruction (with TF), but for an
; INT n, the single-step trap would come from the INT's ring 0 handler, where
; we can't see it (and where a debugger loaded as a driver would stop).  So
; at an INT n, if the temporary breakpoint is free, we put it after the INT
; (or after the string that follows it; see chk_over), with BP_GO, so that
; reaching it resumes (see mon1), and resume without TF, as we do if P put
; it there.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	None (it resumes the machine)
;
; Modifies:
;	Any
;
; Called by:
;	COM_JMPS (makes cg1 a JMP to it)
;
DEFPROC	r3_go
	call	ip_mem			; mem_seg:DI -> CS:IP
	call	peek_b			; AL = its opcode
	cmp	al,0CDh			; INT n?
	jne	rg8			; no
	call	chk_over		; mem_seg:DI -> the next instruction
	test	bp_tab[5],BP_SET	; is the temporary breakpoint free?
	jnz	rg1			; no
	mov	word ptr bp_tab[0],di
	mov	ax,[mem_seg]
	mov	word ptr bp_tab[2],ax
	mov	al,BP_SET
	or	al,BP_GO
	mov	bp_tab[5],al
rg1:	cmp	word ptr bp_tab[0],di	; is it after the INT (eg, for P)?
	jne	rg8			; no (eg, for G addr)
	mov	ax,[mem_seg]
	cmp	word ptr bp_tab[2],ax
	jne	rg8
	call	arm
	jmp	short rg9		; (with no TF)
rg8:	call	arm			; (as cg1 does)
	mov	al,2
	jnc	rg9
	jmp	step
rg9:	jmp	resume
ENDPROC	r3_go

	IFDEF DEBUG
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_dec (DEBUG builds only)
;
; Displays a value in decimal (for put_err's error numbers).
;
; Inputs:
;	AX = unsigned value
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	put_err
;
DEFPROC	put_dec
	mov	cx,10
	sub	dx,dx
	div	cx			; AX = quotient, DX = remainder
	push	dx
	test	ax,ax			; any more digits?
	jz	pdec1			; no
	call	put_dec
pdec1:	pop	ax
	jmp	hex_digit		; display AL (0-9) as a digit
ENDPROC	put_dec
	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_put
;
; Program version of put_char (which preserves all registers): displays AL
; with DOS_TTY_WRITE.
;
; Inputs:
;	AL = byte to display
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	COM_JMPS (makes put_raw a JMP to it)
;
DEFPROC	dos_put
	push	dx
	push	ax
	mov	dl,al
	mov	ah,DOS_TTY_WRITE
	int	21h
	pop	ax
	pop	dx
	ret
ENDPROC	dos_put

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_line
;
; Program version of get_line: reads a command with DOS_TTY_INPUT, so that
; DOS's line editing works, with the last line that wasn't empty as the one
; that UP (or F3) recalls.  CTRL-C goes back to the prompt (see com_ctrlc).
; Tabs become spaces, and any other control characters (eg, the LF of a line
; from a file) are ignored.
;
; Inputs:
;	None
;
; Outputs:
;	command contains a null-terminated line
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	COM_JMPS (makes get_line a JMP to it)
;
DEFPROC	com_line
	push	si
	push	di
	push	es
	push	ds
	pop	es
	mov	si,offset com_last
	mov	di,offset com_inp
	mov	dx,di			; DS:DX -> INPBUF
	mov	cx,INP_BYTES/2
	rep	movsw
	mov	ah,DOS_TTY_INPUT
	int	21h
	mov	si,dx
	sub	bx,bx
	mov	dl,[si+1]		; DL = # characters (INP_CNT)
	test	dl,dl			; an empty line?
	jz	cln3			; yes
	mov	di,offset com_last
	mov	cl,INP_BYTES/2		; (CX was zero)
	rep	movsw
	mov	si,offset com_inp+2	; SI -> INP_DATA
cln1:	lodsb				; (CL = 0 for put_cmd)
	cmp	al,CHR_TAB
	jne	cln1a
	mov	al,' '
cln1a:	cmp	al,' '
	jb	cln2
	call	put_cmd
cln2:	dec	dl
	jnz	cln1
cln3:	mov	command[bx],dl
	pop	es
	pop	di
	pop	si
	jmp	newline			; (DOS displayed only a CR)
ENDPROC	com_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; com_ctrlc
;
; Program mode's CTRL-C (INT 23h) handler, which DOS calls when dos_put's
; output sees a Ctrl-C (and has echoed it, with a CR and LF): if the monitor
; is running (on its stack), it abandons the command and goes back to the
; prompt (see cmd_stop), as the driver does; otherwise (eg, in com_main, or
; in a program that we loaded, which inherits this handler), it ends the
; program, as DOS's own handler would, with a RETF and carry set.
;
; Inputs:
;	None
;
; Outputs:
;	Carry set (to end the program), unless the monitor is running
;
; Modifies:
;	None (or DS, when it goes to cmd_reset, which doesn't return)
;
; Called by:
;	com_main (installs it), DOS (INT 23h)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	com_ctrlc,far
	push	ax
	mov	ax,ss
	cmp	ax,cs:[0].DDH_DATA	; on the monitor's stack?
	pop	ax
	je	cc1			; yes
	stc
	ret				; no, so end the program
cc1:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	jmp	cmd_reset
ENDPROC	com_ctrlc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dbgdev_init
;
; Open the COM port exclusively, and then install the interrupt hooks; a
; failure closes the port and leaves no hooks.
;
; The arguments are the COM descriptor and then any switches (using the
; current switch char), each of which is a monitor command (eg, /BP 70:100).
; If there are any, our final RET becomes an INT 3, and get_line reads them
; from sw_get, as if they had been typed, followed by a G, so that booting
; continues with any breakpoints set; /H omits the G, so that the monitor
; prompts instead.  /G is ignored, since it would resume us before the end
; of the switches.
;
; Inputs:
;	ES:BX -> DDPI (DDPI_BUFPTR -> arguments)
;
; Outputs:
;	DDPI updated
;
; Modifies:
;	Any
;
; Called by:
;	dbgdev_req
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
;
; Everything that INIT needs is here or later, beyond DS's area.
;
	ASSERT	<$ - offset resident_end>,GE,DSEC_AREA
DEFPROC	dbgdev_init,far
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[sw_char],dl
	ASSUME	DS:NOTHING
	mov	di,bx			; ES:DI -> DDPI
	lds	si,es:[di].DDPI_BUFPTR	; DS:SI -> arguments
	mov	bx,si			; BX -> COM descriptor
din0:	lodsb
	cmp	al,' '			; end of the descriptor?
	ja	din0			; no
	mov	byte ptr [si-1],0
din0a:	test	al,al			; end of the arguments?
	jz	din0c			; yes
	lodsb
	cmp	al,dl			; a switch?
	jne	din0a			; no
	call	skip_h
	mov	ax,ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[sw_ptr]._OFF,si
	mov	[sw_ptr]._SEG,ax
	push	ax
	push	bx
	mov	bx,offset gl1
	mov	ax,offset sw_get
	call	set_rel			; get_line calls sw_get
	pop	bx
	pop	ax
	mov	byte ptr [din7],0CCh	; INT 3
	mov	ds,ax
	ASSUME	DS:NOTHING
;
; Find any later /H now, too (skip_h sets sw_halt), so that we can say why
; we're stopping (see HALT_MSG).
;
din0b:	lodsb
	test	al,al			; end of the arguments?
	jz	din0c			; yes
	cmp	al,dl			; another switch?
	jne	din0b			; no
	call	skip_h
	jmp	din0b
din0c:	mov	dx,bx			; DS:DX -> COM descriptor
	mov	ax,DOS_HDL_OPENRW OR MODE_DENY_RW
	int	21h			; open the port for exclusive access
	jnc	din0d
	jmp	din9
din0d:	xchg	bx,ax			; BX = handle
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_COMDEBUG
	int	21h
	jnc	din0e
	jmp	din8
din0e:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	al,dl
	and	al,COMDBG_XON OR COMDBG_RTS
	mov	[com_flow],al
	xor	dl,al
	mov	ax,dx
	and	ax,COMDBG_PORT
	mov	[com_port],ax
;
; Nothing else can fail, so install the hooks: INT 00h, INT 04h, INT 01h,
; INT 03h, INT 13h, INT 21h, INT 68h, and the port's hardware interrupt (its
; IRQ, which IOCTL_COMDEBUG returned in DX's top 4 bits), and then have the
; UART interrupt us when data (or a BREAK) arrives, and have CPU give us any
; fatal exception, too (see CPU_SETFAULT), keeping the previous handler
; (DOS's), which gets the exceptions that VT doesn't trap (see dbg_fault).
;
	call	set_dos
	call	hook_vecs
	push	dx
	mov	bx,offset vec_save+4
	mov	al,04h
	call	sv1			; hook INT 04h, too
	mov	[vec_save+18],cs
	mov	[vec_save+22],cs
	mov	bx,offset vec_save+16
	mov	al,INT_FDC
	call	sv1			; and INT 13h
	mov	al,INT_DOSFUNC
	call	sv1			; and INT 21h
	mov	al,INT_SYM
	mov	cx,offset sym_int
	mov	dx,cs
	call	far ptr DDINT_SETVEC	; and INT 68h (see sym_int)
	pop	dx
	mov	al,dh
	mov	cl,4
	shr	al,cl
	add	al,INT_HW_TMR		; AL = the IRQ's vector
	and	dx,COMDBG_PORT		; DX = port
	push	dx
	mov	cx,offset dbgdev_com
	mov	dx,cs
	cli
	call	far ptr DDINT_SETVEC	; DX:CX = previous vector
	mov	[old_com]._OFF,cx
	mov	[old_com]._SEG,dx
	pop	dx
	inc	dx			; DX -> REG_IER (DLAB is clear)
	mov	al,IER_RBR_AVAIL OR IER_DELTA
	out	dx,al
	sti
	cld
	mov	cx,offset dbg_fault
	mov	dx,cs			; DX:CX -> dbg_fault
	mov	ah,CPU_SETFAULT
	call	cpu_call		; DX:CX = previous handler
	mov	[old_fault]._OFF,cx
	mov	[old_fault]._SEG,dx
	mov	si,offset BANNER
	call	put_string
;
; A /H stop has no other message (it's not a fault or a failed assertion),
; so say what it is, naming the switch with the current switch char.
;
	cmp	[sw_halt],'H'		; was there a /H?
	jne	din2			; no
	mov	al,[sw_char]
	mov	[HALT_SW],al
	call	put_string		; (SI -> HALT_MSG)
din2:	mov	es:[di].DDPI_END._OFF,offset dsec_end
	mov	es:[di].DDPI_END._SEG,cs
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
din7:	nop				; (switches change this to INT 3)
;
; Unless /H was given, a DBGBRK doesn't stop us from now on (see brk_skip).
;
	cmp	[sw_halt],'H'		; was there a /H?
	je	din7a			; yes
	inc	[brk_skip]
din7a:	ret
din8:	mov	ah,DOS_HDL_CLOSE
	int	21h
din9:	mov	es:[di].DDP_STATUS,DDSTAT_DONE + DDSTAT_ERROR + DDERR_GENFAIL
	ret
ENDPROC	dbgdev_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sw_get
;
; get_line's input (in place of get_char) while INIT performs its switches:
; the text of each switch is a line, ended by the next switch char or the
; end of the arguments.  Then we supply a G, or after a /H, read from the
; port; either way, get_line's get_char call is restored at the end of the
; last line (or immediately, if there were no lines), since we're not
; resident.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	AL = next byte
;
; Modifies:
;	AX (and DX, from get_char, once the switches are done)
;
; Called by:
;	dbgdev_init
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	sw_get
	push	si
	push	ds
sg1:	lds	si,cs:[sw_ptr]
	ASSUME	DS:NOTHING
	lodsb
	cmp	al,cs:[sw_char]		; the next switch?
	jne	sg2			; no
	call	skip_h
	jmp	short sg4
sg2:	test	al,al			; end of the switches?
	jnz	sg5			; no
	dec	si			; (stay at the null)
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	cmp	[sw_halt],al		; was there a /H (or is this our G)?
	jne	sg3			; yes
	cmp	[sw_last],CHR_RETURN	; at the start of a line?
	jne	sg4			; no, so end it
	inc	[sw_halt]		; (so the G's end restores get_char)
	mov	[sw_ptr]._OFF,offset G_CMD
	mov	[sw_ptr]._SEG,cs
	jmp	sg1
sg3:	push	bx
	mov	bx,offset gl1
	mov	ax,offset get_char
	call	set_rel			; get_line calls get_char again
	pop	bx
	cmp	[sw_last],CHR_RETURN	; at the start of a line?
	jne	sg4			; no, so end it
	pop	ds
	pop	si
	jmp	get_char
sg4:	mov	al,CHR_RETURN
sg5:	pop	ds			; DS = our data again (see get_line)
	mov	[sw_ptr]._OFF,si
	mov	[sw_last],al
	pop	si
	ret
ENDPROC	sw_get

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; skip_h
;
; Skip any /H switches (setting sw_halt) and /G switches, each up to the
; next switch char.
;
; Inputs:
;	DS:SI -> switch text (after the switch char)
;
; Outputs:
;	DS:SI -> switch text (or the null at the end of the arguments)
;
; Modifies:
;	AL
;
; Called by:
;	dbgdev_init, sw_get
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	skip_h
sh1:	mov	al,[si]
	and	al,NOT 20h		; upper-case the switch letter
	cmp	al,'G'			; /G?
	je	sh2			; yes
	cmp	al,'H'			; /H?
	jne	sh9			; no
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[sw_halt],al		; (nonzero)
	pop	ds
	ASSUME	DS:NOTHING
sh2:	lodsb
	test	al,al			; end of the arguments?
	jz	sh8			; yes
	cmp	al,cs:[sw_char]		; the next switch?
	jne	sh2			; no
	jmp	sh1
sh8:	dec	si
sh9:	ret
ENDPROC	skip_h

	DEFPTR	sw_ptr			; next switch text (see sw_get)
	DEFBYTE	sw_char,0		; switch char
	DEFBYTE	sw_halt,0		; nonzero after /H (or for our G)
	DEFBYTE	sw_last,CHR_RETURN	; last byte from sw_get
	DEFBYTE	com_r3,0		; nonzero at ring 3 (see com_sels)
	DEFLBL	G_CMD,byte
	db	"G",0

	DEFLBL	BANNER,byte
	db	"BASIC-DOS Debugger "
	VERSION_STR
	db	13,10,"CTRL-C or BREAK to stop, ? for help",13,10,0
	db	"Startup stopped by "	; (HALT_MSG, which must follow BANNER)
	DEFBYTE	HALT_SW,'/'
	db	"H, G to continue",13,10,0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_jmp
;
; Make the instruction at BX a JMP to AX.  Its set_rel entry changes the
; target of the JMP or CALL at BX to AX instead.
;
; Inputs:
;	AX = target, DS:BX -> instruction (DS = our data)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	com_main, dbgdev_init (via set_rel), sw_get (via set_rel)
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	set_jmp
	mov	byte ptr [bx],0E9h	; JMP (near)
	DEFLBL	set_rel,near
	sub	ax,bx
	sub	ax,3			; AX = displacement
	mov	[bx+1],ax
	ret
ENDPROC	set_jmp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_dos
;
; Records DOS's segment (or selector), for DM (see md_sys), and where its
; active SCB's offset is, for the prompt (see get_sess), and then sets up the
; disassembler for the processor (see set_cpu).
;
; Inputs:
;	DS = our data (DDH_DATA)
;
; Outputs:
;	dos_seg, dos_vars, and dos_scb set (and see set_cpu)
;
; Modifies:
;	AX, BX
;
; Called by:
;	com_main, dbgdev_init
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	set_dos
	push	dx
	push	es
	mov	ah,DOS_MSC_GETVARS
	int	21h			; ES:BX -> DOS's variables
	mov	[dos_seg],es
	mov	[dos_vars],bx
	mov	[dos_scb],dx		; (DX -> its active SCB's offset)
	pop	es
	pop	dx
ENDPROC	set_dos				; fall into set_cpu

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_cpu
;
; Before an 80386, opcodes 64h-67h aren't prefixes, MOV with a segment
; register has only ES, CS, SS, and DS, and only 0Fh 00h-07h are two-byte
; opcodes; on an 8086 or 8088, opcodes 60h-6Fh are copies of 70h-7Fh, C0h-C1h
; of C2h-C3h, and C8h-C9h of CAh-CBh, and 0Fh is POP CS.  So if CPU says
; that's the processor (with CPUF_HWTYPE, which real mode doesn't change), we
; change the disassembler's OPTAB entries and tests to match, and keep the
; flags in cpu_flags, since an 80386's registers are displayed in another
; format (see show_regs).  A program at ring 3, which can't call CPU, uses
; set_cpux, with flags from SYSINFO (see com_main).
;
; Inputs:
;	DS = our data (DDH_DATA)
;	AH = CPUF_* flags (set_cpux only)
;
; Outputs:
;	cpu_flags = CPUF_* flags
;
; Modifies:
;	AX
;
; Called by:
;	com_main (via set_cpux), set_dos (falls into it)
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	set_cpu
	push	cx
	push	dx
	mov	ah,CPU_GETINFO
	call	cpu_call		; AH = CPUF_* flags (and DX:CX)
	jmp	short sc0
	DEFLBL	set_cpux,near
	push	cx
	push	dx
sc0:	mov	[cpu_flags],ah		; (see chk_386)
	cmp	ah,CPUTYPE_80386 SHL 6	; an 80386?
	jae	sc9			; yes
	mov	dl,ah
	push	si
	push	di
	push	es
	push	ds
	pop	es
	cld
	mov	byte ptr [dc_386+1],8	; (only 0Fh 00h-07h)
	mov	byte ptr [op_sreg+1],3	; (only ES, CS, SS, and DS)
	mov	di,offset OPTAB+(64h-60h)*2
	mov	ax,word ptr OPTAB+(0D6h-60h)*2
	mov	cx,4
	rep	stosw			; 64h-67h = D6h (M_BAD, no operands)
	test	dl,CPUF_HWTYPE		; an 8086 or 8088?
	jnz	sc8			; no
	mov	si,offset OPTAB+(70h-60h)*2
	mov	di,offset OPTAB
	mov	cx,16
	rep	movsw			; 60h-6Fh = 70h-7Fh
	mov	si,offset OPTAB+(0C2h-60h)*2
	mov	di,offset OPTAB+(0C0h-60h)*2
	movsw
	movsw				; C0h-C1h = C2h-C3h
	add	si,(0CAh-0C4h)*2
	add	di,(0C8h-0C2h)*2
	movsw
	movsw				; C8h-C9h = CAh-CBh
	mov	byte ptr [dc_0f+1],0FFh	; (AL is below 20h there, so no 0Fh)
sc8:	pop	es
	pop	di
	pop	si
sc9:	pop	dx
	pop	cx
	ret
ENDPROC	set_cpu

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hook_vecs
;
; Points vec_save's INT 00h, 04h, 01h, and 03h entries at our handlers (by
; setting their segments to CS), and then exchanges them with the vectors
; (see swap_vecs).
;
; Inputs:
;	DS = our data (DDH_DATA)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX
;
; Called by:
;	com_main, dbgdev_init
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	hook_vecs
	mov	[vec_save+2],cs
	mov	[vec_save+6],cs
	mov	[vec_save+10],cs
	mov	[vec_save+14],cs
ENDPROC	hook_vecs			; fall into swap_vecs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swap_vecs
;
; Exchange the INT 00h, INT 01h, and INT 03h vectors with vec_save (in the
; resident code, since dbg_int0 and cmd_g use the previous INT 00h handler),
; which hook_vecs first points at our handlers.  INT 04h's entry is skipped,
; since only the driver hooks it (see dbgdev_init): DOS restores the others if
; a program ends with them hooked (see psp_restvec), but not INT 04h.  Its sv1
; exchanges vector AL with the entry at BX and advances BX past it (as
; dbgdev_init does for INT 04h, 13h, and 21h).
;
; At ring 3, DOS gets and sets them instead, which reflects an interrupt from
; ring 3 code in our session to our handler (see RVEC in r3supp.asm), and gets
; us a stub in place of the previous handler (which chains to it); setting
; the stub again restores it.  INT 00h isn't hooked there, since only VT
; needs it.
;
; Inputs:
;	DS = our data (DDH_DATA)
;	AL = vector, BX -> its vec_save entry (sv1 only)
;
; Outputs:
;	None (sv1 advances BX to the next entry)
;
; Modifies:
;	AX, BX (and CX and DX, for sv1)
;
; Called by:
;	com_l, com_main, dbgdev_init (via sv1), hook_vecs (falls into it)
;
DEFPROC	swap_vecs
	push	cx
	push	dx
	mov	bx,offset vec_save+8
	cmp	[com_r3],0		; at ring 3 (where there's no VT)?
	jne	sw1			; yes, so INT 00h isn't hooked
	mov	bx,offset vec_save
	mov	al,00h
	call	sv1
	add	bx,4			; (skip INT 04h)
sw1:	mov	al,01h
	call	sv1
	mov	al,03h
	call	sv1
	pop	dx
	pop	cx
	ret
sv1:	mov	cx,[bx]._OFF
	mov	dx,[bx]._SEG
	cmp	[com_r3],0		; at ring 3?
	jne	sv2			; yes
	call	far ptr DDINT_SETVEC	; DX:CX = previous vector
sv1a:	mov	[bx]._OFF,cx
	mov	[bx]._SEG,dx
	add	bx,4
	ret
sv2:	push	es
	push	bx
	push	ax
	mov	ah,DOS_MSC_GETVEC
	int	21h			; ES:BX = previous vector
	pop	ax
	push	es
	push	bx
	push	ds
	mov	ds,dx
	mov	dx,cx			; DS:DX = new vector
	mov	ah,DOS_MSC_SETVEC
	int	21h
	pop	ds
	pop	cx
	pop	dx			; DX:CX = previous vector
	pop	bx
	pop	es
	jmp	sv1a
ENDPROC	swap_vecs

	DEFBYTE	com_runs,0		; 0 L, 1 running, 2 program loaded, 3 Q
	DEFWORD	com_cs,0		; our PSP's code segment (see com_main)
	DEFWORD	com_ss,0		; com_main's stack (see com_exec2)
	DEFWORD	com_sp,0		; com_main's entry SP (see com_l)
	DEFWORD	com_blk,0		; memory without a program (see com_mem)
;
; Program mode's own commands, in order, for com_help (0FFh comes after any
; other line, and is followed by the line that replaces HELP_MSG's last one),
; and the commands that it skips (each as two characters): the driver's, and
; at ring 3, those that need CPU.
;
	DEFLBL	com_lines,byte
	db	"L file [args]",9,"load program",13,10
	db	"LS drv: s n a",9,"load sector(s)",13,10
	db	"Q",9,9,"quit",13,10,0FFh
	db	"See HELP KEYS for a list of all line-editing keys",13,10,0
	DEFLBL	R3_NOHELP,byte
	db	"DGDIDLGTLNV?VCVLVTI[O["
COM_NNOHELP	equ	3
R3_NNOHELP	equ	11
;
; The instructions that com_main makes JMPs (see set_jmp), each paired with
; its new target: COM_NJMPS of them in any mode, and R3_NJMPS more at ring 3.
;
	DEFWORD	COM_JMPS,<put_raw,dos_put,get_line,com_line,cmd_help,com_help>
	dw	cpu_call,r3_cpu,ct1v,ct2a,cg1,r3_go,cm5c,dbg_brk
COM_NJMPS	equ	3
R3_NJMPS	equ	4
;
; The EPB for DOS_PSP_EXEC1 (we define DOSHEAP, not DOSPSP, so this is laid
; out by hand, and CMD_TAIL is PSP_CMDTAIL).
;
	DEFWORD	epb,0			; EPB_ENVSEG (0 = the parent's)
	DEFPTR	epb_tail		; EPB_CMDTAIL
	DEFPTR	epb_fcb1		; EPB_FCB1 (-1 to build from the tail)
	DEFPTR	epb_fcb2		; EPB_FCB2
	DEFPTR	epb_sp			; EPB_INIT_SP (returned)
	DEFPTR	epb_ip			; EPB_INIT_IP (returned)
;
; The COMDATA tells the loader that we need only a small heap (for com_rd's
; and com_ds's sector buffer, com_line's line buffers, and the stack in
; program mode); without it, we'd get half of the available memory.  As a
; driver, everything past DS's area (see dsec_end) is discarded anyway.
;
	COMHEAP	<SEC_BYTES+2*INP_BYTES+2048>
sec_buf	equ	$
com_inp	equ	$+SEC_BYTES
com_last equ	$+SEC_BYTES+INP_BYTES

CODE	ends

	end
