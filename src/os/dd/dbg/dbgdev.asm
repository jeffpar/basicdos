;
; BASIC-DOS Loadable Serial Debugger
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage (in CONFIG.BD):
;
;	DEVICE=BD\BIN\DEBUG.COM COM2:9600,N,8,1 [/cmd...]
;
; Each switch is a monitor command, performed once the driver is installed
; (eg, /BP 70:100), and then booting continues, unless one of them is /H.
;
; DEBUG.COM can also be run as a program (DEBUG [program [arguments]]), with
; a monitor on the console.  It loads the program without starting it and
; displays the registers as of the program's start; G runs it, and Q (or the
; program's termination) exits.  Without a program, the registers are as of
; DEBUG's own start (PSP:0100h, where a RET makes G exit).  A switch performs
; one command and exits (eg, DEBUG /DB 40:0 or DEBUG /DM).  Any value may also
; be a 16-bit register name (eg, DB DS:DX).  In protected mode, where programs
; run at ring 3 (unless CONFIG.BD has RING=0), the program and DEBUG both do,
; and DEBUG can't call CPU, so it reaches memory only through selectors that
; ring 3 can use (and reads other memory below 1Mb; see r3_base in dbginit.asm)
; and it has no LN, & or # addresses, system registers, or fault traps (see
; r3_cpu).  The driver also has DG, DI, and DL.
;
; Ctrl-C or a serial BREAK stops the machine as soon as it arrives (via the
; port's hardware interrupt), as do breakpoints, single-steps (T and P), and
; any other INT 1 or INT 3.  Every exception is hooked (INT 00h and, in the
; driver, INT 04h, and in protected mode, the rest through CPU_SETFAULT), but
; one stops the machine only if VT traps its vector (VL lists them, and VC
; clears them); otherwise, it's passed on (eg, to DOS, which ends the
; program), as GT passes on a trapped one.  A fault that DOS declines (which
; would stop the machine; see CPU_SETFAULT) stops it here first, as if it
; were trapped, and GT then has CPU report it and offer us the halt, which
; we keep: we display the same "System halted" message and wait for CTRL-C
; (or BREAK).  G, P, and T then resume at CS:IP (eg, after a fix), and GT
; keeps it halted (displaying the same message and waiting again), so that we
; never give up control.  The monitor displays the registers and the
; current instruction, and then accepts commands (? lists them) until G, GT,
; P, or T.
;
; In a driver, VT can also trap a function of a software interrupt (eg, VT 1302
; for INT 13h reads, or VT 213D for DOS opens), which displays a report of each
; call and passes it on, instead of stopping the machine (see dbg_int13 and
; dbg_int21).  What VT can trap, the V commands, and the DG, DI, and DL table
; dumps are in dbgvec.asm, and D, DB, DW, and DS are in dbgcmd.asm.
;
; Memory is read and written through CPU (see CPU_RWMEM, and cpu_call, which
; every CPU call goes through), which checks every address, and can store
; breakpoints in code segments (but not in the parts of CPU that we call,
; such as DDINT_CPU itself).  When CPU is the
; 80386 driver (see CPU_SYSREGS), we work in either mode: the prompt is ]
; in protected mode (> in real mode; see put_prompt), an address may start
; with & (real mode) or # (protected mode), and otherwise has the current
; mode, every address is displayed with its prefix, and the registers include
; the MSW, GDTR, and IDTR, plus in protected mode, the LDTR, the TR, and each
; segment register's base (a linear address) and limit (see CPU_SEGINFO).  In
; any mode, % starts a linear address and %% a physical one (which are the
; same without paging; see ADDR_LIN).  On an 80386, the registers are the
; 32-bit registers, with FS and GS (and in protected mode, CR0, CR2, and CR3
; in place of the MSW), and a stop that interrupts a V86 machine (eg, a
; Ctrl-C) stops the machine (see get_v86).
;
; The disassembler is in dbgdis.asm, which LINK puts after this module, and
; which is resident, too.  Only INIT calls DOS, and it's in dbginit.asm,
; which LINK puts after the resident code, along with program mode.  The
; monitor can interrupt DOS (or an IRQ handler), so it runs on a private
; stack with interrupts disabled, polling the UART of a COM port that INIT
; opened with MODE_DENY_RW.  For the same reason, it can't use the DOS
; utility functions (eg, SPRINTF), which enable interrupts and reenter the
; DOS dispatcher.
;
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	uart.inc
	include	cpu.inc
	include	v86.inc

CODE	segment para public 'CODE'

	EXTNEAR	<com_main,com_quit,dbgdev_init>
	EXTNEAR	<chk_over,cmd_a,dis_line>
	EXTNEAR	<chk_sess,chk_trap,cmd_v,get_sess,list_sess,put_vec,rpt_vec>
	EXTNEAR	<dump_memory>
	EXTNEAR	<end_command,find_ereg,find_reg,get_line,parse_addr,parse_h32>
	EXTNEAR	<parse_hex,parse_range,skip_space,cmd_i,cmd_o,get_size,put_val>
	EXTNEAR	<set_step>
	EXTBYTE	<DIV_MSG,FAULT_MSG,OVF_MSG>
	EXTNEAR	<put_fmt>
	public	mon3b,mon4,mon4a,ct1v,cg1	; (patched by dbginit.asm)
	public	ct2a

;
; When run as a program, execution begins at the DDH, so DDH_NEXT_OFF holds a
; JMP SHORT to in_buf, which DOS accepts in place of FFFFh (see load_devices).
;
COM_JMP		equ	((size DDH - 2) SHL 8) OR 0EBh

DBGDEV	DDH	<COM_JMP,-1,DDATTR_COLON+DDATTR_CHAR,dbgdev_req,0,2020204755424544h>
;
; in_buf must follow the DDH: its initial contents (which don't matter to the
; driver) are a JMP to com_main, which (like everything that runs only as a
; program) is in dbginit.asm, after resident_end, so a driver doesn't keep it.
;
IN_MASK		equ	127	; in_buf is a ring buffer, with one slot unused
	ASSUME	CS:CODE
	DEFLBL	in_buf,byte
	jmp	near ptr com_main
	db	IN_MASK+1-3 dup (0)
;
; The interrupted registers are copied from the interrupted stack to regs,
; where the monitor can change them (even SS:SP), and then copied back (see
; resume).  These are their offsets, in the order they're pushed, from last
; to first; SP and SS are saved as they were before the interrupt, which for
; code interrupted at another ring (ie, a ring 3 program, while we're at ring
; 0) are in the interrupt frame (see chk_ring).  On an 80386, the rest of
; the registers (the upper halves, FS, and GS) are in xregs, a V86REGS just
; before regs (see monitor), so their offsets from regs are negative (see
; X_REGS).
;
R_SP		equ	0
R_SS		equ	2
R_DS		equ	6
R_IP		equ	22
	public	R_IP		; (see dbgcmd.asm)
R_CS		equ	24
R_FL		equ	26
R_AX		equ	20
REGS_LEN	equ	28
X_REGS		equ	-VR_DSSEL	; the offset of xregs from regs
;
; Each breakpoint (BP_TAB entry) has an offset, segment, original byte, and
; state (BP_* flags, plus ADDR_SEL if the segment is a selector, or ADDR_V86
; if it's a V86 machine's, which is followed by its physical address; see
; put_bp); entry 0 is the temporary breakpoint (for G addr, P, and BP 0),
; which is cleared when CS:IP reaches it.
;
BP_SET		equ	02h	; breakpoint is set
BP_ARMED	equ	04h	; breakpoint's INT 3 is in memory
BP_STEP		equ	08h	; temporary breakpoint ends a P step
BP_GO		equ	10h	; temporary breakpoint resumes (see r3_go)
BP_HLT		equ	40h	; breakpoint is a HLT in ring 3 code (see arm)
BP_FLAT		equ	80h	; a flat machine's (with ADDR_V86; see put_bp)
	public	BP_SET,BP_GO	; (see com_main)
CPU_DUAL	equ	80h	; cpu_mode: CPU is the 80386 driver
	public	CPU_DUAL	; (see dbgcmd.asm)
BP_SIZE		equ	10
NUM_BPS		equ	10
;
; trace_mode flags, for the T or P command in progress (see cmd_t).
;
TRACE_BRIEF	equ	01h	; display only the instruction (no R)
TRACE_OVER	equ	02h	; step over CALL, INT, LOOP, and REP (P)
;
; vec_save holds our INT 00h, 04h, 01h, 03h, 13h, and 21h handlers, which
; dbginit.asm's swap_vecs (or for INT 04h, 13h, and 21h, which only the driver
; hooks, dbgdev_init) exchanges with the vectors, so once they're hooked, it
; holds the previous handlers (eg, DOS's INT 00h handler, for GT), and the
; offset of INT 00h's and INT 04h's is the vector (see dbg_int0 and cmd_gt).
;
	DEFWORD	vec_save,<dbg_int0,0,dbg_int4,0,dbg_int1,0,dbg_int3,0>
	dw	dbg_int13,0,dbg_int21,0
	DEFPTR	old_fault		; previous fault handler (DOS's)
	DEFPTR	fault_ret		; CPU's return address for a fault
	DEFPTR	old_com			; original COM interrupt handler
	DEFWORD	com_port,0		; UART base port
	DEFWORD	dos_vars,0		; DOS_MSC_GETVARS's BX (see set_dos)
	DEFWORD	dos_scb,0		; DOS_MSC_GETVARS's DX (see get_sess)
	DEFWORD	dos_seg,0		; DOS's segment (see hook_vecs)
	DEFWORD	dump_off,0		; offset of the next D command
	DEFWORD	dump_seg,0		; segment of the next D command
	DEFBYTE	dump_size,1		; 1 (DB), 2 (DW), or 4 (DD), for D
	DEFWORD	dump_base,0		; DS's buffer, during DS (see dump_sec)
					; (and nonzero until the next command)
	DEFWORD	u_off,0			; offset of the next U command
	DEFWORD	u_seg,0			; segment of the next U command
	DEFWORD	mem_seg,0		; segment of the memory to access
	DEFWORD	mem_val,0,2		; bytes read or written (see mem_io)
	DEFBYTE	mem_mode,0		; ADDR_SEL if mem_seg is a selector
	DEFBYTE	dump_mode,0		; ADDR_SEL if dump_seg is a selector
	DEFBYTE	u_mode,0		; ADDR_SEL if u_seg is a selector
	DEFWORD	a_off,0			; offset of the next A command
	DEFWORD	a_seg,0			; segment of the next A command
	DEFBYTE	a_mode,0		; ADDR_SEL if a_seg is a selector
	DEFBYTE	cpu_mode,0		; CPU_DUAL, plus ADDR_SEL if in PM
	DEFBYTE	ip_mode,0		; CS:IP's mode (see get_v86)
	DEFBYTE	cpu_flags,0		; CPU_GETINFO's flags (see set_cpu)
;
; sys_regs holds what CPU_SYSREGS returns: the GDTR and IDTR (6 bytes each)
; and the address that a V86 machine's interrupt handler returns to (see
; get_v86), and then the MSW, LDTR, and TR.
;
	DEFWORD	sys_regs,0,11
	DEFWORD	trace_cnt,0		; T or P steps remaining
	DEFWORD	xregs,0,VR_DSSEL/2	; 80386 registers (must precede regs)
	DEFWORD	regs,0,REGS_LEN/2	; saved registers
	DEFWORD	fault_ec,0		; (after regs, for V_FEC and V_FVEC)
	DEFBYTE	fault_vec,0		; the vector of a fault (or INT 0 or 4)
	DEFPTR	frame_ptr		; end of the interrupt frame's FLAGS
	DEFBYTE	bp_tab,0,BP_SIZE*NUM_BPS
	DEFLBL	bp_end
	DEFBYTE	com_flow,0		; COMDBG_XON and/or COMDBG_RTS
	DEFBYTE	paused,0		; set by XOFF, cleared by XON
	DEFBYTE	in_head,0		; next byte to read from in_buf
	DEFBYTE	in_tail,0		; next byte to write in in_buf
	DEFBYTE	why,0			; 1, 3 (INT 1, INT 3), -1 (trapped
					; fault), -2 (declined fault; see
					; dbg_fatal), -3 (halted; see
					; FAULT_HALTED), -4 (INT 0 or INT 4),
					; 13h or 21h (see dbg_int13), or 0
	DEFBYTE	trap_21,0		; nonzero if INT 21h has traps
	DEFBYTE	brk_skip,0		; nonzero to resume past a DBGBRK
	DEFBYTE	notstart,0		; loaded, not yet started (prog mode)
	DEFWORD	prog_chars,0		; prog mode prompt chars (put_prompt)
	DEFBYTE	sess_num,0		; our session # in prog mode (from 1)
	DEFWORD	start_hook,0		; -> com_exec2 (see com_main)
	DEFBYTE	tracing,0		; 1 for T or P, 2 for G past a BP
	DEFBYTE	trace_mode,0		; TRACE_* flags (0 after other stops)
	DEFBYTE	col,0			; output column (see pad)
	DEFBYTE	mute,0			; nonzero to discard output
	DEFBYTE	help_key,0		; ? or a command letter (see cmd_help)
	DEFBYTE	ln_find,0		; 1 while put_name looks, 2 to name
	DEFLONG	ln_addr,0		; the address that put_name looks for
;
; Register names, with offsets of the saved registers in regs, in display
; order, and then the segment registers in the PCjs Debugger's order (see
; show_regs), where find_reg also finds FS and GS (see X_REGS).
;
	DEFLBL	REG_TABLE,byte
	db	"AX",20,"BX",18,"CX",16,"DX",14,"SP",0,"BP",12,"SI",10,"DI",8
	DEFLBL	SEG_TABLE,byte
	db	"DS",6,"ES",4,"SS",2,"CS",24,"IP",22
	DEFLBL	SEG_386,byte
	db	"SS",2,"DS",6,"ES",4,"CS",24
	db	"FS",X_REGS+VR_FS,"GS",X_REGS+VR_GS
;
; Flag names (clear, set), for the flags in FLAG_MASK, from high to low;
; they must immediately follow SEG_386 (see find_reg and show_regs).
;
FLAG_MASK	equ	0ED5h	; OF, DF, IF, SF, ZF, AF, PF, and CF
	DEFLBL	FLAG_NAMES,byte
	db	"NVOV","UPDN","DIEI","PLNG","NZZR","NAAC","POPE","NCCY"
	DEFLBL	FLAG_END,byte

	DEFLBL	HELP_MSG,byte
	db	"A [addr]",9,"assemble",13,10
	db	"B?",9,9,"breakpoint commands",13,10
	db	"BC n|*",9,9,"clear breakpoint(s)",13,10
	db	"BL",9,9,"list breakpoints",13,10
	db	"BP [n] addr",9,"set breakpoint",13,10
	db	"D?",9,9,"dump commands",13,10
	db	"DB [range]",9,"dump bytes",13,10
	db	"DW [range]",9,"dump words",13,10
	db	"DD [range]",9,"dump dwords",13,10
	db	"DG [sel]",9,"dump GDT (or selector)",13,10
	db	"DI [vec]",9,"dump IDT",13,10
	db	"DL [n [sel]]",9,"dump LDT for session",13,10
	db	"DM",9,9,"dump memory blocks",13,10
	db	"DS drv: s [n]",9,"dump sector(s)",13,10
	db	"E?",9,9,"edit commands",13,10
	db	"EB addr [list]",9,"edit bytes",13,10
	db	"EW addr [list]",9,"edit words",13,10
	db	"ED addr [list]",9,"edit dwords",13,10
	db	"G [addr]",9,"go (to address)",13,10
	db	"GT",9,9,"go, passing on any trap",13,10
	db	"I[W|D] port",9,"input from port",13,10
	db	"LN [addr]",9,"list nearest block",13,10
	db	"O[W|D] port val",9,"output to port",13,10
	db	"P[R] [count]",9,"step over instruction",13,10
	db	"R [reg | F]",9,"display or edit registers",13,10
	db	"T[R] [count]",9,"trace instruction",13,10
	db	"U [range]",9,"unassemble",13,10
	db	"V?",9,9,"vector commands",13,10
	db	"VC n|*",9,9,"clear vector trap(s)",13,10
	db	"VL [n]",9,9,"list vector traps",13,10
	db	"VT n",9,9,"trap vector",13,10
	DEFLBL	HELP_END,byte		; (program mode adds lines here)
	db	"CTRL-A",9,9,"repeat last command",13,10,0

	DEFLBL	ASSERT_MSG,byte
	db	"Assertion failure",0
;
; The names of the registers that show_regs displays in protected mode after
; the segment registers, in order (A20 is always enabled then), and the
; flags' letters in the PCjs Debugger's format.
;
	DEFLBL	SYS_NAMES,byte
	db	"LD=",0
	DEFLBL	SYS_GD,byte
	db	" GD=",0," ID=",0," TR=",0," A20=ON ",0
	db	"CR0=",0," CR2=",0," CR3=",0
	DEFLBL	SYS_MS,byte
	db	" MS=",0," PS=",0
	DEFLBL	PM_FLAGS,byte
	db	"VDITSZAPC"
PM_FLAG_MASK	equ	0FD5h	; OF, DF, IF, TF, SF, ZF, AF, PF, and CF
;
; The offset (from regs) of each general register's upper half (in xregs),
; by its own offset / 2 (see put_regval), and IP's (see find_ereg), which is
; zero except in a flat machine, and the offset in regs of each
; V86REGS low word, VR_EDI through VR_EAX (with SP for the unused one) and
; VR_EIP through VR_DS (see map_v86).
;
	DEFLBL	HI_TAB,byte
	db	X_REGS+VR_ESP+2,0,0,0,X_REGS+VR_EDI+2,X_REGS+VR_ESI+2
	db	X_REGS+VR_EBP+2,X_REGS+VR_EDX+2,X_REGS+VR_ECX+2
	db	X_REGS+VR_EBX+2,X_REGS+VR_EAX+2,X_REGS+VR_EIP+2
	DEFLBL	V86_MAP,byte
	db	8,10,12,0,18,14,16,20,22,24,26,0,2,4,6

;
; Commands, and the procedures that perform them (with SI -> the text after
; the command letter); each returns carry set if the command was invalid.
;
	DEFLBL	CMD_TABLE,byte
	db	'A'
	dw	cmd_a
	db	'B'
	dw	cmd_b
	db	'D'
	dw	dump_memory
	db	'E'
	dw	cmd_e
	db	'G'
	dw	cmd_g
	DEFLBL	CMD_IO,byte		; (ring 3 program mode changes these)
	db	'I'
	dw	cmd_i
	db	'O'
	dw	cmd_o
	DEFLBL	CMD_LN,byte		; (program mode at ring 3 changes this)
	db	'L'
	dw	cmd_l
	db	'P'
	dw	cmd_p
	db	'R'
	dw	cmd_r
	db	'T'
	dw	cmd_t
	db	'U'
	dw	cmd_u
	DEFLBL	CMD_VEC,byte		; (program mode at ring 3 changes this)
	db	'V'
	dw	cmd_v
	db	'?'
	dw	cmd_help
	DEFLBL	CMD_Q,byte
	db	0			; program mode changes this to 'Q'
	dw	com_quit
	db	0

	DEFLBL	REGNAMES,byte
	db	"ALCLDLBLAHCHDHBHAXCXDXBXSPBPSIDIESCSSSDSFSGS"

CMD_MAX		equ	79
	public	CMD_MAX		; (see dbgcmd.asm)
	DEFBYTE	last_cmd,0,CMD_MAX+1	; the last command (for CTRL-A)
	DEFBYTE	command,0,CMD_MAX+1
	DEFWORD	mon_stack,0,128
	DEFLBL	mon_stack_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dbgdev_req
;
; Besides INIT, OPEN and CLOSE (which do nothing) and WRITE are supported, so
; that DOS can send DPRINTF output to the debugger's port (see sysinit).
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	DDP_STATUS updated
;
; Modifies:
;	AX, CX, DX, SI, DS (and for INIT, any; see dbgdev_init)
;
; Called by:
;	DBGDEV (DDH_REQUEST)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	dbgdev_req,far
	mov	al,es:[bx].DDP_CMD
	cmp	al,DDC_INIT
	jne	drq1
	jmp	near ptr dbgdev_init
drq1:	mov	dx,DDSTAT_DONE
	cmp	al,DDC_OPEN
	je	drq9
	cmp	al,DDC_CLOSE
	je	drq9
	cmp	al,DDC_WRITE
	jne	drq8
	mov	cx,es:[bx].DDPRW_LENGTH
	jcxz	drq9
	lds	si,es:[bx].DDPRW_ADDR	; DS:SI -> data
drq2:	lodsb
	push	ds
	mov	ds,cs:[0].DDH_DATA
	call	put_char
	pop	ds
	loop	drq2
	mov	es:[bx].DDPRW_LENGTH,cx	; zero bytes remaining
	jmp	short drq9
drq8:	mov	dx,DDSTAT_ERROR + DDERR_UNKCMD
drq9:	mov	es:[bx].DDP_STATUS,dx
	ret
ENDPROC	dbgdev_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dbgdev_com (COM hardware interrupt)
;
; Enter the monitor if Ctrl-C (or BREAK) was received, or if put_char received
; it during a report (and enabled the THR interrupt that got us here); other
; input is discarded.  If our UART isn't interrupting, chain to the original
; handler (eg, for another port that shares the IRQ).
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
;	dbgdev_init (installs it)
;
DEFPROC	dbgdev_com,far
	push	ax
	push	dx
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	dx,[com_port]
	add	dx,REG_IIR
	in	al,dx
	test	al,IIR_NO_INT		; is our UART interrupting?
	jnz	dcm8			; no
dcm1:	cmp	al,IIR_INT_THR		; did put_char request this?
	jne	dcm1a			; no
	dec	dx			; DX -> REG_IER
	mov	al,IER_RBR_AVAIL OR IER_DELTA
	out	dx,al
	cmp	al,al			; (ZF set)
	jmp	short dcm3
dcm1a:	call	poll_rx
	jz	dcm2
	cmp	al,CHR_CTRLC		; Ctrl-C (or BREAK)?
	je	dcm3			; yes (ZF set)
dcm2:	mov	dx,[com_port]
	add	dx,REG_IIR
	in	al,dx
	test	al,IIR_NO_INT		; anything else pending?
	jz	dcm1			; yes (otherwise, ZF clear)
dcm3:	mov	al,20h
	out	20h,al			; EOI the interrupt
	pop	ds
	ASSUME	DS:NOTHING
	pop	dx
	pop	ax
	jz	dbg_brk			; enter the monitor on Ctrl-C
	iret
dcm8:	pop	ds
	pop	dx
	pop	ax
	jmp	cs:[old_com]
ENDPROC	dbgdev_com

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dbgdev_enter (dbg_int0, dbg_int1, dbg_int3, dbg_fault, and dbg_brk)
;
; Save the interrupted registers on the interrupted stack, copy them to regs,
; and run the monitor on our own stack, with DS, ES, and SS all addressing
; our data (DDH_DATA, which in protected mode is a data alias of CS).
;
; Its entry points are dbg_int0 and dbg_int4 (INT 00h and INT 04h), dbg_int1
; and dbg_int3 (INT 01h and INT 03h), dbg_brk (a Ctrl-C or BREAK; see
; dbgdev_com), dbg_int21 and dbg_int13 (whose trapped functions are reported
; and passed on), dbg_fault (CPU's fault handler; see CPU_SETFAULT), and
; dbg_fatal (where a fault that the previous handler declines returns);
; mon_sp is the MOV that switches to the monitor's stack (which program mode
; changes, and which GT jumps to for a halt).
;
; An exception (dbg_fault, dbg_int0, or dbg_int4) whose vector VT doesn't
; trap (see chk_trap) goes to the previous handler instead, as it was, except
; that a fault's return address is replaced with dbg_fatal.
;
; Inputs:
;	Interrupt frame on SS:SP (with interrupts disabled), which for
;	dbg_fault (see CPU_SETFAULT) follows a return address, the vector,
;	and the error code (and for dbg_fatal, just the vector and error code)
;
; Outputs:
;	None (the monitor resumes the interrupted code, and a call that
;	doesn't stop is passed on)
;
; Modifies:
;	None
;
; Called by:
;	cmd_g (via mon_sp, and it pushes dbg_fatal as a return address),
;	cmd_p (compares vectors with dbg_int13 and dbg_int21),
;	COM_JMPS (via dbg_brk, which com_main makes cm5c jump to),
;	com_main (via dbg_brk), dbgdev_com (via dbg_brk),
;	dbgdev_init (installs dbg_fault; see CPU_SETFAULT),
;	vec_save (dbg_int0, dbg_int4, dbg_int1, dbg_int3, dbg_int13, and
;	dbg_int21, which swap_vecs and dbgdev_init install),
;	CPU (dbg_fault, for a fault, and dbg_fatal, when the previous
;	handler declines it)
;
DEFPROC	dbgdev_enter,far
;
; The monitor's own disk read (see dump_sec) goes straight to the previous
; handler, since regs holds the registers of whatever we stopped, and the
; monitor is using its stack (this stub is here to keep de1 within reach of
; the others).
;
	DEFLBL	dbg_int13,near
	cmp	cs:[dump_base],0	; is DS reading its sector?
	je	di13			; no
	jmp	dword ptr cs:[vec_save+16]
di13:	push	ax
	mov	al,INT_FDC
	jmp	de1
	DEFLBL	dbg_int0,near
	push	ax
	mov	al,0
	jmp	short di1
	DEFLBL	dbg_int4,near
	push	ax
	mov	al,4
di1:	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	cbw				; AX = vector
	call	chk_trap		; is it trapped?
	mov	[fault_vec],al
	pop	ds
	ASSUME	DS:NOTHING
	jc	di3			; yes
	test	al,al			; INT 00h?
	pop	ax
	jnz	di2			; no
	jmp	dword ptr cs:[vec_save]	; pass it on
di2:	jmp	dword ptr cs:[vec_save+4]
di3:	mov	al,-4			; (INT 00h or INT 04h)
	jmp	short de1
	DEFLBL	dbg_int1,near
	push	ax
	mov	al,1
	jmp	short de1
	DEFLBL	dbg_int3,near
	push	ax
	mov	al,3
	jmp	short de1
	DEFLBL	dbg_brk,near
	push	ax
	mov	al,0
	jmp	short de1
;
; INT 21h is far busier than INT 13h, so unless one of its functions is
; trapped (see set_vec), its calls go straight to the previous handler.
;
	DEFLBL	dbg_int21,near
	cmp	cs:[trap_21],0		; are any of its functions trapped?
	jne	di21			; yes
	jmp	dword ptr cs:[vec_save+20]
di21:	push	ax
	mov	al,INT_DOSFUNC
	jmp	short de1
	DEFLBL	dbg_fault,near
	push	bp
	mov	bp,sp
	push	ax
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ax,offset dbg_fatal
	xchg	ax,[bp+2]
	mov	[fault_ret]._OFF,ax
	mov	ax,cs
	xchg	ax,[bp+4]
	mov	[fault_ret]._SEG,ax	; (see cmd_gt)
	mov	ax,[bp+6]		; AX = vector
	call	chk_fault		; a HLT breakpoint, or trapped?
	jc	df1			; yes (AL = 3 or -1)
	test	ah,FAULT_HALTED		; is CPU offering us its halt?
	mov	al,-3			; (a halt)
	jnz	df1			; yes, so we keep control
	pop	ds
	ASSUME	DS:NOTHING
	pop	ax
	pop	bp
	jmp	cs:[old_fault]		; no, so pass it on
;
; A fault that the previous handler declines returns here (which would stop
; the machine; see CPU_SETFAULT), so we stop for it, as if it were trapped.
;
	DEFLBL	dbg_fatal,near
	sub	sp,4			; (where the return address was)
	push	bp
	mov	bp,sp
	push	ax
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	al,-2			; (a declined fault)
df1:	mov	ah,[bp+6]
	mov	[fault_vec],ah
	push	word ptr [bp+8]
	pop	[fault_ec]
	pop	ds
	ASSUME	DS:NOTHING
	pop	word ptr [bp+8]		; (the interrupted AX, for de1)
	pop	bp
	add	sp,6			; discard the return address and vector
de1:	push	bx
	push	cx
	push	dx
	push	bp
	push	si
	push	di
	push	ds
	push	es
	push	ss
	mov	bp,sp
	xchg	dx,ax			; DL = why
	lea	ax,[bp+REGS_LEN-2]	; AX = SP before the interrupt
	push	ax
	mov	si,sp
	push	ss
	pop	ds
	mov	es,cs:[0].DDH_DATA
	mov	di,offset regs
	mov	cx,REGS_LEN/2
	cld
	rep	movsw
	push	es
	pop	ds
	ASSUME	DS:CODE
	mov	[why],dl
	mov	[frame_ptr]._OFF,ax
	mov	[frame_ptr]._SEG,ss
	push	es
	pop	ss
	DEFLBL	mon_sp,near		; (com_main changes this stack)
	mov	sp,offset mon_stack_end
	mov	ah,[why]
	cmp	ah,3			; a software interrupt with functions?
	jg	de2			; yes
	jmp	monitor
;
; Display the report of a function that VT traps, and pass every call on as it
; was made: nothing has changed the registers on the interrupted stack, so we
; restore them from there, not regs.  DOS gets the caller's own frame, so we
; just jump to it.  The ROM can return with a RETF 2, which wouldn't restore
; the caller's flags (eg, TF) and would leave a caller at another ring with
; the wrong SP, so we call it and do what CPU does for a default gate (see
; si_ret): copy its result, CF, to the caller's flags, and IRET.
;
de2:	mov	al,byte ptr regs[R_AX+1]; AX = function's number (eg, 1302h)
	call	rpt_vec
;
; A Ctrl-C that put_char received needs the THR interrupt that follows the
; report's last byte, so wait for it; otherwise, if the next report began
; first, its next byte would cancel that interrupt before interrupts were
; enabled.
;
	mov	dx,[com_port]
	add	dx,REG_LSR
de2a:	in	al,dx
	test	al,LSR_THRE
	jz	de2a
	mov	ss,[frame_ptr]._SEG
	mov	sp,[frame_ptr]._OFF
	sub	sp,REGS_LEN-2		; SS:SP -> the saved SS
	cmp	[why],INT_FDC		; (POPs don't change this comparison)
	pop	ax
	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	di
	pop	si
	pop	bp
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	je	de3			; it's INT 13h
	jmp	dword ptr cs:[vec_save+20]
de3:	pushf
	call	dword ptr cs:[vec_save+16]
	push	bp
	mov	bp,sp
	rcr	word ptr [bp+6],1	; (the caller's CF out, the result in)
	rol	word ptr [bp+6],1	; (and the result into CF's position)
	pop	bp
	iret
ENDPROC	dbgdev_enter

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; monitor
;
; On an 80386, save the rest of the registers in xregs (nothing so far has
; changed them), and then get the processor's mode (and system registers, if
; CPU is the 80386 driver), remove breakpoints, finish any G past a
; breakpoint (or T or P with a count), and process commands.  cmd_p goes to
; mon1 when a step that it simulated is done, and cmd_stop goes back to the
; prompt at mon4; program mode changes mon3b, mon4, and mon4a (see com_main).
;
; Inputs:
;	DS = SS = CODE (with SP = mon_stack_end), and regs, why, and
;	frame_ptr as dbgdev_enter set them
;
; Outputs:
;	None (it never returns: G, GT, P, and T resume the machine)
;
; Modifies:
;	Any
;
; Called by:
;	cmd_p (via mon1), cmd_stop (via mon4), dbgdev_enter
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	monitor
	push	ds
	pop	es
	call	chk_386			; an 80386?
	jc	mon0			; no
	db	66h,60h			; PUSHAD
	mov	si,sp
	mov	di,offset xregs
	mov	cx,16
	rep	movsw			; (VR_EDI through VR_EAX)
	mov	sp,si
	mov	ax,word ptr xregs[VR_EBX-2]	; (PUSHAD's ESP)
	mov	word ptr xregs[VR_ESP+2],ax
	mov	word ptr xregs[VR_EIP+2],cx	; (zero, outside a machine)
	db	66h,9Ch			; PUSHFD
	pop	ax
	pop	word ptr xregs[VR_EFL+2]
	db	8Ch,26h			; MOV [xregs+VR_FS],FS
	dw	offset xregs+VR_FS
	db	8Ch,2Eh			; MOV [xregs+VR_GS],GS
	dw	offset xregs+VR_GS
mon0:	mov	di,offset sys_regs	; ES:DI -> GDTR and IDTR buffer
	mov	ah,CPU_SYSREGS
	call	cpu_call		; AX = MSW, CX = LDTR, DX = TR
	mov	bl,0
	jc	mon0a			; it's not the 80386 driver
	mov	sys_regs[16],ax
	mov	sys_regs[18],cx
	mov	sys_regs[20],dx
	and	al,ADDR_SEL		; (the MSW's PE bit)
	or	al,CPU_DUAL
	mov	bl,al
mon0a:	mov	[cpu_mode],bl
	and	bl,ADDR_SEL
	mov	[ip_mode],bl
	call	get_v86			; stopped in a machine?
	test	[ip_mode],ADDR_V86 OR ADDR_LIN	; (whose frame isn't ours)
	jnz	mon0b			; yes
	call	chk_ring		; interrupted at another ring?
	jz	mon0b			; no
	les	bx,[frame_ptr]
	les	ax,es:[bx]
	mov	regs[R_SP],ax
	mov	regs[R_SS],es		; yes, so get its SS:SP from the frame
mon0b:	call	flat_fault
	call	disarm
	mov	dl,0			; DL = nonzero if a T or P step is done
	mov	al,0
	xchg	al,[tracing]
;
; A step's TF can be saved (eg, by a PUSHF, or on an 8086, by a hardware
; interrupt, which takes priority over the step's trap) and restored later,
; so TF is always cleared, and a single-step trap with TF set when we weren't
; tracing resumes, as G past a breakpoint does.
;
	mov	ah,byte ptr regs[R_FL+1]
	and	byte ptr regs[R_FL+1],0FEh
	cmp	[why],1			; a single-step trap?
	jne	mon1			; no
	test	al,al			; were we tracing?
	jnz	mon0c			; yes
	test	ah,01h			; was TF set?
	jz	mon1			; no (it was an INT 1)
	mov	al,2			; yes, so resume
mon0c:	dec	al			; was it T or P?
	jnz	mon0d			; no
	inc	dx			; yes, so the step is done
	jmp	short mon1
mon0d:	call	arm			; no, G past a breakpoint
	jc	mon0e			; but we're at another one
	jmp	resume
mon0e:	call	disarm			; (DL is zero, since arm zeroes it)
;
; Reaching the temporary breakpoint, however we got there, clears it, and if
; P set it, the P step is done; if G set it after an INT at ring 3 (BP_GO),
; we resume.
;
mon1:	mov	bx,offset bp_tab
	call	bp_mem
	call	at_ip			; is it at CS:IP?
	jne	mon1a			; no
	mov	al,0
	xchg	al,[bx+5]		; yes, so clear it
	test	al,BP_GO		; and resume (see r3_go)?
	jz	mon1b			; no
	jmp	cg1
mon1b:	and	al,BP_STEP
	or	dl,al
mon1a:	test	dl,dl			; is a T or P step done?
	jz	mon2			; no
	jmp	mon3			; yes
mon2:	call	mon_reset
;
; A vector's message starts by naming it (see put_vec), and a fault (see
; dbg_fault) then gets the same message that CPU displays, including "System
; halted" for a halt.
;
	mov	al,[why]
	cmp	al,-4			; a fault, INT 00h, or INT 04h?
	jb	mon2d			; no
	push	ax
	mov	ah,[fault_vec]
	mov	al,0
	call	put_vec
	pop	ax
	cmp	al,-3			; a fault (trapped, declined, or halt)?
	jb	mon2a			; no
	mov	si,offset FAULT_MSG
	call	put_fmt			; (SI -> the next string)
	call	newline
	cmp	[why],-3		; a halt?
	jne	mon3			; no
	call	put_string		; "System halted"
	call	newline
;
; A halt then waits, as a halted machine would, until CTRL-C (or BREAK) brings
; back the monitor (polling the port, since interrupts are still disabled).
;
mon2h:	call	poll_rx
	jz	mon2h
	cmp	al,CHR_CTRLC		; CTRL-C (or BREAK)?
	jne	mon2h			; no
	jmp	short mon3
;
; A trapped INT 00h or INT 04h gets the same message that DOS displays.
;
mon2a:	mov	si,offset DIV_MSG
	cmp	[fault_vec],0		; INT 00h (a divide error)?
	je	mon2c			; yes
	mov	si,offset OVF_MSG
	jmp	short mon2c
;
; An INT 3 that isn't a breakpoint (disarm clears why for those) and follows
; a NOP is an ASSERT, so say so; any other is a DBGBRK, which a driver loaded
; without /H resumes past, as G would (see dbgdev_init).
;
mon2d:	cmp	al,3			; INT 3 other than a breakpoint?
	jne	mon3			; no
	call	ip_mem			; DI -> byte after the INT 3
	dec	di
	dec	di
	call	peek_b
	cmp	al,90h			; NOP (OP_NOP in 8086.inc)?
	je	mon2b			; yes, so it's an ASSERT
	cmp	[brk_skip],0		; should a DBGBRK stop us?
	je	mon3			; yes
	jmp	cg1			; no, so resume
mon2b:	mov	si,offset ASSERT_MSG
mon2c:	call	put_string
	call	newline
mon3:	call	ip_mem
	mov	[u_off],di		; U and A default to CS:IP
	mov	[a_off],di
	mov	ax,[mem_seg]
	mov	[u_seg],ax
	mov	[a_seg],ax
	mov	bl,[mem_mode]
	cmp	bl,ADDR_LIN		; in a flat machine (see get_v86)?
	je	mon3a			; yes (D defaults to the same 64K)
	mov	ax,regs[R_DS]
mon3a:	mov	[dump_seg],ax		; D defaults to DS
	mov	[u_mode],bl		; in the current mode
	mov	[a_mode],bl
	mov	[dump_mode],bl
mon3b:	call	show_step		; (com_main changes this, and mon4)
	cmp	[trace_cnt],0		; more T or P steps?
	je	mon4			; no
	call	do_trace		; (which never returns)

mon4:	call	put_prompt
	call	get_line
mon4a:	mov	si,offset command
	call	skip_space
	lodsb
	test	al,al			; empty line?
	jz	mon4			; yes
	push	ax
	push	si
	mov	si,offset command
	mov	bx,offset last_cmd
mon4b:	lodsb				; save it for CTRL-A (see get_line)
	mov	[bx],al
	inc	bx
	test	al,al
	jnz	mon4b
	pop	si
	pop	ax			; AL = the command's first character
	mov	[dump_base],0		; (a DS command sets it; see dump_sec)
	mov	bx,offset CMD_TABLE
mon5:	cmp	al,[bx]
	je	mon6
	add	bx,3
	cmp	byte ptr [bx],0
	jne	mon5
	jmp	short mon8
mon6:	mov	dx,[bx+1]
	cmp	byte ptr [si],'?'	; the command letter and a '?'?
	jne	mon7			; no
	mov	dx,offset cmd_help	; yes, so display the letter's help
mon7:	mov	[help_key],al
	call	dx
	jnc	mon4
mon8:	mov	al,'?'
	call	put_char
	call	newline
	jmp	mon4
ENDPROC	monitor

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_stop
;
; Abandons whatever the monitor is doing, for a Ctrl-C while it's displaying
; something (see put_char, or in program mode, com_ctrlc), so we can't assume
; anything about the stack (but SS is the monitor's, whose top is mon_sp's,
; which program mode changes), and go back to the prompt, as get_line does
; for a Ctrl-C; this also ends a T or P with steps remaining.  Nothing that
; we can interrupt needs more than that, because breakpoints aren't in memory
; while the monitor runs, and any muted output (see put_name) wouldn't have
; come here; only ln_find can be left set.  Its cmd_reset entry does the same
; without the newline (for DOS's ^C, which ends the line; see com_ctrlc).
;
; Inputs:
;	None
;
; Outputs:
;	None (it goes back to the prompt, at mon4, instead of returning)
;
; Modifies:
;	Any (SP is reset to the top of the monitor's stack)
;
; Called by:
;	com_ctrlc (via cmd_reset), put_char (for a Ctrl-C)
;
DEFPROC	cmd_stop
	call	newline
	DEFLBL	cmd_reset,near		; (DOS's ^C ends the line; com_ctrlc)
	mov	sp,word ptr [mon_sp+1]	; (the operand of mon_sp's MOV SP)
	mov	[ln_find],0
	call	mon_reset
	jmp	mon4
ENDPROC	cmd_stop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mon_reset
;
; Ends any T or P with steps remaining (so that show_step shows the
; registers), and discards any buffered input and any XOFF pause.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	cmd_stop, monitor
;
DEFPROC	mon_reset
	sub	ax,ax
	mov	[trace_cnt],ax		; no more steps
	mov	[trace_mode],al		; (and show_step shows the registers)
	mov	al,[in_tail]		; discard any buffered input
	mov	[in_head],al
	mov	[paused],0
	ret
ENDPROC	mon_reset

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_v86
;
; A stop whose interrupt frame returns to where the handler of a hardware
; interrupt from a V86 machine returns (see CPU_SYSREGS) interrupted that
; handler (eg, ours, for a CTRL-C, or a single-step trap or INT 3 that CPU
; sends us from the machine; see rs3), so we stop the machine instead: its
; registers (see CPU_V86) replace regs (and xregs), and CS:IP's mode
; (ip_mode) is ADDR_V86, until resume gives them back.  A breakpoint in CPU
; at that address doesn't (its frame returns past the INT 3).
;
; The machine may be a flat machine instead (see v86.inc), which runs 32-bit
; code in protected mode: its registers aren't a V86 machine's (VM is clear),
; so ip_mode is ADDR_SEL and ADDR_LIN, which means that EIP is a linear
; address (see ip_mem), that an address with no prefix is one, too (see
; parse_addr), and that the code at one has 32-bit operands and addresses
; (see decode).  CPU sends us its INT 3s (and its single-step traps, when
; rs3 asks for them) the same way.  It falls into map_v86 (with DL zero) to
; copy the machine's registers to regs.
;
; Inputs:
;	frame_ptr -> end of the interrupt frame's FLAGS, and sys_regs as
;	CPU_SYSREGS stored them
;
; Outputs:
;	If stopped in a machine, ip_mode = ADDR_V86 (or for a flat machine,
;	ADDR_SEL OR ADDR_LIN), and regs and xregs = its registers
;
; Modifies:
;	AX, BX, DX, SI, DI, ES
;
; Called by:
;	monitor
;
DEFPROC	get_v86
	les	bx,[frame_ptr]
	mov	ax,es:[bx-6]		; AX = the frame's IP
	cmp	ax,sys_regs[12]		; the handler's return address?
	jne	mv9			; no
	mov	ax,es:[bx-4]		; AX = the frame's CS
	cmp	ax,sys_regs[14]
	jne	mv9			; no
	push	ds
	pop	es
	mov	di,offset xregs		; ES:DI -> V86REGS
	mov	ax,(CPU_V86 SHL 8) OR 2
	call	cpu_call
	jc	mv9			; there's no machine
	mov	al,ADDR_V86
	test	byte ptr xregs[VR_EFL+2],02h	; is it a V86 machine (VM)?
	jnz	mv0			; yes
	mov	al,ADDR_SEL OR ADDR_LIN	; no, a flat machine
mv0:	mov	[ip_mode],al
	mov	dl,0
ENDPROC	get_v86				; fall into map_v86

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; map_v86
;
; Copies the low words of the V86REGS in xregs to regs (DL = 0), or from
; regs (DL nonzero); FS and GS are always in xregs (see SEG_386).
;
; Inputs:
;	DL = 0 (xregs to regs) or nonzero (regs to xregs)
;
; Outputs:
;	regs (or xregs) updated
;
; Modifies:
;	AX, BX, SI, DI
;
; Called by:
;	get_v86 (via mv9, also falls into it), resume
;
DEFPROC	map_v86
	mov	si,offset V86_MAP
	mov	di,offset xregs
mv1:	lodsb
	cbw
	xchg	bx,ax			; BX = the register's offset in regs
	mov	ax,[di]
	test	dl,dl			; to regs?
	jnz	mv2			; no
	mov	regs[bx],ax
mv2:	mov	ax,regs[bx]
	mov	[di],ax
	add	di,4
	cmp	di,offset xregs+VR_VEC	; past VR_EAX?
	jne	mv3			; no
	mov	di,offset xregs+VR_EIP
mv3:	cmp	si,offset V86_MAP+15
	jb	mv1
mv9:	ret
ENDPROC	map_v86

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; resume
;
; Copy regs to the (possibly new) stack, below the saved SS:SP, and then
; restore them all and IRET; to resume another ring, they go below its SS:SP
; in the interrupt frame instead, since the IRET pops those, too.  On an
; 80386, xregs are restored first (with a POPAD, whose low words the rest
; replace).  A V86 machine's registers go back to it instead (see get_v86),
; and the handler that we interrupted gets its own (still on its stack),
; since its caller (CPU) resumes the machine with the machine's.  Its
; rs_pass entry resumes that handler without giving the machine its
; registers back (see flat_fault).  A loaded program that hasn't started yet
; is started instead (see start_hook).
;
; Inputs:
;	regs (and xregs) = the registers to resume with
;
; Outputs:
;	None (it doesn't return)
;
; Modifies:
;	Any (every register becomes its value in regs)
;
; Called by:
;	cmd_g (also via rs_pass), flat_fault (via rs_pass), monitor, r3_go
;
DEFPROC	resume
	cmp	[notstart],0		; a loaded program not yet started?
	jz	rsa			; no
	mov	[notstart],0		; yes, so start it (see com_exec2)
	jmp	[start_hook]
rsa:	call	set_step		; (see SCSTAT_STEP)
	push	ds
	pop	es
	test	[ip_mode],ADDR_V86 OR ADDR_LIN	; resuming a machine?
	jnz	rs3			; yes
	call	chk_386			; an 80386?
	jc	rsb			; no
	sub	sp,32
	mov	di,sp
	mov	si,offset xregs
	mov	cx,16
	rep	movsw			; (VR_EDI through VR_EAX)
;
; FS and GS are loaded only if R changed them: in protected mode, one that
; was loaded in real mode (eg, by the ROM) may not be a selector at all.
;
	db	8Ch,0E0h		; MOV AX,FS
	cmp	ax,xregs[VR_FS]		; has it changed?
	je	rsa1			; no
	db	8Eh,26h			; MOV FS,[xregs+VR_FS]
	dw	offset xregs+VR_FS
rsa1:	db	8Ch,0E8h		; MOV AX,GS
	cmp	ax,xregs[VR_GS]		; has it changed?
	je	rsa2			; no
	db	8Eh,2Eh			; MOV GS,[xregs+VR_GS]
	dw	offset xregs+VR_GS
rsa2:	db	66h,61h			; POPAD
rsb:	les	di,dword ptr regs[R_SP]
	call	chk_ring		; resuming another ring?
	jz	rs1			; no
	call	put_sssp		; yes, ES:BX -> its SS:SP in the frame
	mov	di,bx
rs1:	sub	di,REGS_LEN
	push	di
	mov	si,offset regs
	mov	cx,REGS_LEN/2
	rep	movsw
	pop	di
rs2:	mov	ax,es
	mov	ss,ax
	lea	sp,[di+4]		; skip the saved SP and SS
	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	di
	pop	si
	pop	bp
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	iret
	ASSUME	DS:CODE
rs3:	mov	dl,1
	call	map_v86			; (regs to xregs)
;
; CPU sends us the machine's single-step traps and INT 3s (see VR_VEC in
; v86.inc) while we're stepping it (TF) or it has an armed breakpoint.
;
	mov	al,byte ptr regs[R_FL+1]
	and	al,01h			; AL = TF
	mov	bx,offset bp_tab
rs3a:	mov	ah,[bx+5]
	and	ah,BP_ARMED OR ADDR_V86
	cmp	ah,BP_ARMED OR ADDR_V86	; an armed breakpoint in the machine?
	jne	rs3b			; no
	mov	al,1
rs3b:	add	bx,BP_SIZE
	cmp	bx,offset bp_end
	jb	rs3a
	cbw
	mov	xregs[VR_VEC],ax
	mov	di,offset xregs		; ES:DI -> V86REGS
	mov	ax,(CPU_V86 SHL 8) OR 3
	call	cpu_call
	DEFLBL	rs_pass,near		; (see flat_fault)
	les	di,[frame_ptr]
	sub	di,REGS_LEN
	jmp	rs2
ENDPROC	resume

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; flat_fault
;
; A fault in a flat machine comes to us as an INT 3 from the machine, with
; its vector in VR_VEC (which is 03h for an INT 3) and its error code in
; VR_ERR (see CPU_V86 in v86.inc): if VT traps the vector, we stop, as for
; any trapped fault, and otherwise we return to CPU without giving the
; machine's registers back (at rs_pass), which passes the fault on, as GT
; does (the machine exits, and DOS ends its program).
;
; Inputs:
;	ip_mode, why, and xregs (from get_v86)
;
; Outputs:
;	If VT traps the fault, why = -1, with fault_vec and fault_ec set
;	(it doesn't return for a fault that isn't trapped)
;
; Modifies:
;	AX
;
; Called by:
;	monitor
;
DEFPROC	flat_fault
	test	[ip_mode],ADDR_LIN	; in a flat machine?
	jz	ff9			; no
	cmp	[why],3			; from an INT 3?
	jne	ff9			; no
	mov	ax,xregs[VR_VEC]
	cmp	al,3			; an INT 3 of the machine's?
	je	ff9			; yes
	call	chk_trap		; is the vector trapped?
	jnc	rs_pass			; no
	mov	[fault_vec],al
	mov	ax,word ptr xregs[VR_ERR]
	mov	[fault_ec],ax
	mov	[why],-1
ff9:	ret
ENDPROC	flat_fault

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_ring
;
; In protected mode, an interrupt from code at another ring than ours (ie, a
; ring 3 program, while we're a driver at ring 0) switched stacks, and pushed
; the interrupted SS:SP before the FLAGS, CS, and IP (see frame_ptr), and an
; IRET to that ring pops them again.
;
; Inputs:
;	regs (CS) and cpu_mode
;
; Outputs:
;	ZF clear if regs are from another ring
;
; Modifies:
;	AX
;
; Called by:
;	monitor, resume, sim_int
;
DEFPROC	chk_ring
	test	[cpu_mode],ADDR_SEL	; protected mode?
	jz	ck9			; no
	mov	ax,cs
	xor	al,byte ptr regs[R_CS]
	test	al,3			; is it our ring?
ck9:	ret
ENDPROC	chk_ring

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_sssp
;
; Stores regs' SS:SP in the interrupt frame (see chk_ring).
;
; Inputs:
;	regs (SS:SP) and frame_ptr
;
; Outputs:
;	ES:BX -> SS:SP in the frame
;
; Modifies:
;	AX, BX, ES
;
; Called by:
;	resume, sim_int
;
DEFPROC	put_sssp
	les	bx,[frame_ptr]
	mov	ax,regs[R_SP]
	mov	es:[bx],ax
	mov	ax,regs[R_SS]
	mov	es:[bx+2],ax
	ret
ENDPROC	put_sssp

;
; Commands (DS = CS and interrupts disabled; DF clear for strings).
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_b
;
; BP[n] addr sets breakpoint n (1-9, or 0 for the temporary one), or the
; first free one (1-9); BC clears the listed breakpoints (or * for all); BL
; lists them.
;
; Inputs:
;	SI -> command text after B
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	Any
;
; Called by:
;	CMD_TABLE
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	cmd_b
	lodsb
	cmp	al,'L'
	je	cmd_bl
	cmp	al,'C'
	je	cmd_bc
	cmp	al,'P'
	stc
	jne	cb9
	call	skip_space
	mov	ax,[si]
	cmp	ah,' '			; is this an index?
	jne	cb2			; no
	call	get_slot
	jc	cb2
	inc	si
	jmp	short set_bp
cb2:	mov	bx,offset bp_tab+BP_SIZE
cb3:	test	byte ptr [bx+5],BP_SET	; free?
	jz	set_bp			; yes
	add	bx,BP_SIZE
	cmp	bx,offset bp_end
	jb	cb3
	stc
cb9:	ret

cmd_bc:	call	skip_space
	lodsb
	test	al,al
	jz	cb9
	cmp	al,'*'
	jne	bc2
	mov	bx,offset bp_tab+5
	mov	cx,NUM_BPS
bc1:	mov	byte ptr [bx],0
	add	bx,BP_SIZE
	loop	bc1
	jmp	cmd_bc
bc2:	call	get_slot
	jc	cb9
	mov	byte ptr [bx+5],0
	jmp	cmd_bc

cmd_bl:	call	end_command
	jc	cb9
	mov	bx,offset bp_tab
	mov	dl,'0'
bl1:	test	byte ptr [bx+5],BP_SET
	jz	bl2
	mov	al,dl
	call	put_char
	call	space
	call	bl_mem
	call	dis_line
bl2:	add	bx,BP_SIZE
	inc	dx
	cmp	dl,'9'
	jbe	bl1
	ret
ENDPROC	cmd_b

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_bp
;
; Sets breakpoint BX to the address at SI.  Its put_bp entry sets it to the
; address in BP:AX (in mem_mode) instead, without parsing (see cmd_p).
;
; Inputs:
;	BX -> BP_TAB entry
;	SI -> address (the default segment is CS), or BP:AX = address
;	(put_bp)
;
; Outputs:
;	Carry clear if successful, set if invalid
;
; Modifies:
;	AX, CX, DX, SI, BP
;
; Called by:
;	cmd_b, cmd_g, cmd_p (via put_bp)
;
DEFPROC	set_bp
	call	ip_seg
	xchg	bp,ax			; BP = CS
	call	parse_addr
	jc	sb9
;
; A breakpoint needs a segment, and a V86 machine's only while we're stopped
; in that machine (whose INT 3 then comes to us; see rs3), where put_bp also
; stores its physical address, which bp_mem uses, since & may mean another
; session's machine at the next stop (see cmd_bl).  A linear address is a
; flat machine's (with BP_FLAT), likewise, while we're stopped in one.
;
	test	[mem_mode],ADDR_PHYS
	stc
	jnz	sb9
	call	end_command
	jc	sb9
	DEFLBL	put_bp,near		; (BX -> entry, BP:AX = address)
	mov	cl,[mem_mode]
	test	cl,ADDR_V86 OR ADDR_LIN	; a machine's?
	jz	sb1			; no
	test	[ip_mode],cl		; are we stopped in one like it?
	stc
	jz	sb9			; no
	push	ax
	push	bx
	push	di
	xchg	di,ax
	mov	bx,bp
	mov	al,cl
	call	lin_addr		; DX:CX = its physical address
	pop	di
	pop	bx
	pop	ax
	jc	sb9
	mov	[bx+6],cx
	mov	[bx+8],dx
	mov	cl,[mem_mode]
	shl	cl,1			; (ADDR_LIN becomes BP_FLAT)
	and	cl,BP_FLAT
	or	cl,ADDR_V86
sb1:	mov	[bx],ax
	mov	[bx+2],bp
	or	cl,BP_SET		; (carry is clear)
	mov	[bx+5],cl
sb9:	ret
ENDPROC	set_bp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bl_mem
;
; Makes breakpoint BX the memory to access, as bp_mem does, except that a
; machine's is displayed as it was set (&segment:offset, or a flat machine's
; linear address), if the machine that & (or %) means now has it there, or
; else at its physical address.
;
; Inputs:
;	BX -> BP_TAB entry
;
; Outputs:
;	mem_seg:DI = its address (in mem_mode)
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	cmd_b
;
DEFPROC	bl_mem
	call	bp_mem
	test	byte ptr [bx+5],ADDR_V86	; a machine's?
	jz	bk9			; no
	push	dx
	push	bx
	push	di
	call	bl_mode			; AL = its mode
	mov	di,[bx]
	mov	bx,[bx+2]
	call	lin_addr		; DX:CX = where & (or %) has it now
	pop	di
	pop	bx
	jc	bk8			; (there's no machine)
	cmp	cx,[bx+6]
	jne	bk8
	cmp	dx,[bx+8]
	jne	bk8			; (it's another machine's)
	mov	di,[bx]
	mov	ax,[bx+2]
	mov	[mem_seg],ax
	call	bl_mode
	mov	[mem_mode],al
bk8:	pop	dx
bk9:	ret
ENDPROC	bl_mem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bl_mode
;
; Returns the mode of a machine's breakpoint as it was set: ADDR_V86, or for
; a flat machine's (BP_FLAT), ADDR_LIN.
;
; Inputs:
;	BX -> BP_TAB entry
;
; Outputs:
;	AL = mode
;
; Modifies:
;	AL
;
; Called by:
;	bl_mem
;
DEFPROC	bl_mode
	mov	al,ADDR_V86
	test	byte ptr [bx+5],BP_FLAT	; a flat machine's?
	jz	bd9			; no
	mov	al,ADDR_LIN
bd9:	ret
ENDPROC	bl_mode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_slot
;
; Returns the BP_TAB entry of a breakpoint number.
;
; Inputs:
;	AL = breakpoint number ('0'-'9')
;
; Outputs:
;	If carry clear, BX -> BP_TAB entry
;
; Modifies:
;	AX, BX
;
; Called by:
;	cmd_b
;
DEFPROC	get_slot
	sub	al,'0'
	cmp	al,NUM_BPS		; '0'-'9'?
	cmc
	jc	gs9			; no
	mov	ah,BP_SIZE
	mul	ah
	add	ax,offset bp_tab
	xchg	bx,ax
gs9:	ret
ENDPROC	get_slot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_e
;
; E[B] addr [list] stores the list of bytes and quoted strings at addr, or
; if there's no list, displays each byte and prompts for a list to replace
; it; an empty line ends.  EW does the same with words, and ED with dwords.
;
; Inputs:
;	SI -> command text after E
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	Any
;
; Called by:
;	CMD_TABLE
;
DEFPROC	cmd_e
	call	get_size		; BX = size
	mov	bp,[dump_seg]
	call	parse_addr
	jc	ce9
	xchg	di,ax
	mov	[mem_seg],bp		; mem_seg:DI -> memory
	call	end_command
	jnc	ce1
	jmp	short store_list
ce1:	mov	ah,bl
	mov	al,0
	call	mem_io
	jc	ce9
	call	hex_addr
	mov	cx,bx
	call	put_val
	mov	al,'.'
	call	put_char
	push	bx
	call	get_line
	pop	bx
	mov	si,offset command
	call	end_command		; empty line?
	jnc	ce9			; yes
	call	store_list
	jnc	ce1
ce9:	ret
ENDPROC	cmd_e

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; store_list
;
; Stores a list of bytes, words, or dwords (and the characters of quoted
; strings, a byte at a time) at mem_seg:DI.
;
; Inputs:
;	BX = size of each value (1, 2, or 4)
;	SI -> list of values and quoted strings (separated by spaces or
;	commas, as A's DB allows)
;	mem_seg:DI -> memory
;
; Outputs:
;	Carry clear if successful (DI updated), set if invalid
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	asm_line, cmd_e
;
DEFPROC	store_list
sl1:	call	skip_space
	lodsb
	cmp	al,','			; a comma between items?
	je	sl1			; yes
	test	al,al
	jz	sl9
	cmp	al,'"'
	je	sl2
	cmp	al,"'"
	je	sl2
	dec	si
	cmp	bl,4			; dwords?
	je	sl4			; yes
	call	parse_hex
	jc	sl9
	cmp	bl,2			; words?
	je	sl5			; yes
	test	ah,ah			; a byte?
	jnz	sl8			; no
	jmp	short sl5
sl4:	call	parse_h32		; DX:AX = value
	jc	sl9
	mov	mem_val[2],dx
sl5:	mov	[mem_val],ax
	mov	ah,bl
	mov	al,ADDR_WRITE
	call	mem_io
	mov	cx,bx
sl6:	call	inc_di			; (preserving carry)
	loop	sl6
	jnc	sl1
	ret
sl2:	mov	ah,al			; AH = quote
sl3:	lodsb
	test	al,al			; missing the closing quote?
	jz	sl8			; yes
	cmp	al,ah
	je	sl1
	push	ax
	call	poke_b
	pop	ax
	jc	sl9
	jmp	sl3
sl8:	stc
sl9:	ret
ENDPROC	store_list

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_g
;
; G [addr] removes any breakpoint at CS:IP, steps past it, and then sets all
; the breakpoints (including the temporary one, which addr replaces) and
; resumes.  GT instead passes the trapped exception that stopped us (see VT)
; on to its previous handler (eg, DOS's, which ends the program), as if it
; hadn't been trapped, since resuming would only run the instruction again
; (eg, an 80286 or later reports a DIV's address, not the next one); for a
; fault, the handler returns to dbg_fatal if it declines it.  GT after a
; declined fault returns it to CPU, which reports it and offers us the halt,
; after which GT just keeps it halted (see mon2h), so that we never give up
; control.  Its step entry (AL = 1 for T or P, or 2 for G past a
; breakpoint) sets TF and resumes.
;
; Inputs:
;	SI -> command text after G
;
; Outputs:
;	Carry set if invalid (otherwise, it resumes the machine)
;
; Modifies:
;	Any
;
; Called by:
;	cmd_p (via cg1, via step), CMD_TABLE, monitor (via cg1),
;	r3_go (via step)
;
DEFPROC	cmd_g
	lodsb
	cmp	al,'T'			; GT?
	je	cmd_gt			; yes
	dec	si
	call	end_command
	jnc	cg1
	mov	bx,offset bp_tab
	call	set_bp
	jc	cg9
cg1:	call	arm
	mov	al,2
	jnc	cg8
	DEFLBL	step,near
	mov	[tracing],al
	or	byte ptr regs[R_FL+1],01h	; set TF
cg8:	jmp	resume
cg9:	ret
cmd_gt:	call	end_command
	jc	cg9
	mov	al,[why]
	cmp	al,-4			; INT 00h or INT 04h?
	je	gt1			; yes
	cmp	al,-3			; a halt?
	jb	cg9			; not a fault (nothing to pass on)
	jne	gt0			; no
	jmp	mon_sp			; yes, so we stay halted
gt0:	test	[ip_mode],ADDR_LIN	; a flat machine's fault?
	jnz	gt9			; yes (see flat_fault)
	call	arm			; (one at CS:IP isn't needed)
	mov	di,regs[R_IP]
	mov	cx,[old_fault]._OFF
	mov	dx,[old_fault]._SEG	; DX:CX = previous handler
	mov	si,offset dbg_fatal	; SI = its return address
	cmp	[why],-1		; a trapped fault?
	je	gt0a			; yes
	mov	cx,[fault_ret]._OFF
	mov	dx,[fault_ret]._SEG	; DX:CX = CPU
	sub	si,si			; (which needs no return address)
gt0a:	call	sim_int			; ES:BX -> the frame it pushed
	sub	bx,4
	mov	al,[fault_vec]
	cbw
	mov	es:[bx],ax		; push the vector
	mov	ax,[fault_ec]
	mov	es:[bx+2],ax		; and the error code
	test	si,si			; and a return address?
	jz	gt0b			; no
	sub	bx,4
	mov	es:[bx],si
	mov	es:[bx+2],cs
gt0b:	mov	regs[R_SP],bx
	jmp	resume
gt1:	call	arm
	mov	bl,[fault_vec]
	mov	bh,0			; BX = vector (0 or 4)
	mov	di,regs[R_IP]
	mov	cx,vec_save[bx]
	mov	dx,vec_save[bx+2]	; DX:CX = previous handler
	call	sim_int
	jmp	resume
gt9:	jmp	rs_pass
ENDPROC	cmd_g

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_p
;
; T [count] executes count (default 1) instructions, displaying the next
; instruction after each (TR displays the registers, too).  Like DEBUG, it
; steps into an INT (other than one that we handle) by simulating it.  P (or
; PR) is the same, except that it steps over a CALL, INT, LOOP, or REP string
; instruction, by setting the temporary breakpoint after it (with BP_STEP)
; and resuming, as G does.  Its cmd_t entry is T, and its do_trace entry
; (which the monitor calls while steps remain) performs the next step.
;
; Inputs:
;	SI -> command text after P (or T)
;
; Outputs:
;	Carry set if invalid (otherwise, it resumes the machine)
;
; Modifies:
;	Any
;
; Called by:
;	CMD_LN (also via cmd_t), monitor (via do_trace)
;
DEFPROC	cmd_p
	mov	bl,TRACE_BRIEF OR TRACE_OVER
	jmp	short ct0
ct9:	ret
	DEFLBL	cmd_t,near
	mov	bl,TRACE_BRIEF
ct0:	cmp	byte ptr [si],'R'	; TR or PR?
	jne	ct0a			; no
	inc	si
	dec	bx			; (clearing TRACE_BRIEF)
ct0a:	mov	ax,1
	call	end_command
	jnc	ct1
	call	parse_hex
	jc	ct9
	test	ax,ax
	stc
	jz	ct9
	call	end_command
	jc	ct9
ct1:	mov	[trace_cnt],ax
	mov	[trace_mode],bl
	DEFLBL	do_trace,near
	dec	[trace_cnt]
	call	ip_mem
	call	peek_w			; AX = first two bytes at CS:IP
	cmp	al,0CCh			; INT 3 (one byte)?
	je	ct1b			; yes, so skip it
	cmp	al,0CDh			; INT n?
	jne	ct2			; no
	cmp	[ip_mode],ADDR_V86	; in a machine (whose INTs keep TF)?
	je	ct2			; yes, so just trace it
	ja	ct2a			; a flat machine's exits: step over it
	mov	al,ah
;
; Program mode at ring 3 makes this a JMP to ct2a, which steps over an INT n,
; since tracing into its ring 0 handler would trap where we can't stop.
;
ct1v:	call	far ptr DDINT_GETVEC	; DX:CX = vector
	jc	ct2			; there's none (eg, in protected mode)
	mov	ax,cs
	cmp	dx,ax			; is it one of ours (eg, INT 3)?
	jne	ct1c			; no
	mov	bx,16
	cmp	cx,offset dbg_int13	; one that always passes it on?
	je	ct1e			; yes
	mov	bl,20
	cmp	cx,offset dbg_int21	; likewise?
	jne	ct1a			; no
ct1e:	mov	cx,vec_save[bx]
	mov	dx,vec_save[bx+2]	; so DX:CX = the previous handler
	jmp	short ct1c
;
; Tracing into one of our own handlers would only stop at its first
; instruction, so skip the INT instead, as if it had just returned.
;
ct1a:	mov	ax,1
	call	ip_add
ct1b:	mov	ax,1
	call	ip_add
	jmp	short ct1d
ct1c:	test	[trace_mode],TRACE_OVER	; P?
	jnz	ct2a			; yes, so step over the INT
	inc	di
	inc	di			; DI = offset after the INT
	call	sim_int
ct1d:	pop	ax			; discard our return address
	mov	dl,1			; (the step is done)
	jmp	mon1
ct2:	test	[trace_mode],TRACE_OVER	; P?
	jz	ct3			; no
ct2a:	call	chk_over		; DI -> next instruction
	jnc	ct3			; but trace this one
	mov	bx,offset bp_tab
	xchg	ax,di
	mov	bp,[mem_seg]
	call	put_bp			; (replacing any temporary breakpoint)
	or	bp_tab[5],BP_STEP
	jmp	cg1
ct3:	mov	al,1
	jmp	step
ENDPROC	cmd_p

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sim_int
;
; Simulate an interrupt into DX:CX, as the processor would, by pushing an
; interrupt frame (CS:DI and the flags) on the interrupted stack and clearing
; IF and TF; from another ring, the frame goes below its SS:SP in the
; original frame (see chk_ring), and the handler runs on that stack.
;
; Inputs:
;	DX:CX = handler, DI = return offset (in the interrupted CS)
;
; Outputs:
;	ES:BX -> the frame pushed (regs' SS:SP), and regs' CS:IP = DX:CX
;
; Modifies:
;	AX, BX, ES
;
; Called by:
;	cmd_g, cmd_p
;
DEFPROC	sim_int
	les	bx,dword ptr regs[R_SP]
	call	chk_ring		; from another ring?
	jz	si1			; no
	call	put_sssp		; yes, ES:BX -> its SS:SP in the frame
	mov	regs[R_SS],es
si1:	sub	bx,6
	mov	regs[R_SP],bx
	mov	es:[bx],di		; push the return address
	mov	ax,regs[R_CS]
	mov	es:[bx+2],ax
	mov	ax,regs[R_FL]		; and the flags
	mov	es:[bx+4],ax
	and	byte ptr regs[R_FL+1],0FCh	; and clear IF and TF
	mov	regs[R_IP],cx
	mov	regs[R_CS],dx
	ret
ENDPROC	sim_int

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_r
;
; R displays the registers; R reg displays one and prompts for a new value
; (unless one follows), and R F displays the flags and prompts for new ones.
;
; Inputs:
;	SI -> command text after R
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	Any
;
; Called by:
;	CMD_LN
;
DEFPROC	cmd_r
	call	end_command
	jc	cr1
	call	show_regs
	clc
	ret
;
; R with a 32-bit register (eg, EAX, or in a flat machine, EIP) is the same,
; with a 32-bit value.
;
cr0:	mov	dx,[si+1]		; DX = its name (after the E)
	add	si,3
	cmp	byte ptr [si],' '	; is the name longer?
	ja	cr0b			; yes
	call	end_command		; is there a value?
	jc	cr0a			; yes
	mov	al,'E'
	call	put_char
	xchg	ax,dx
	call	put_2ch
	call	space
	mov	ax,regs[di]
	call	hex_word
	mov	ax,regs[bx]
	call	hex_word
	call	newline
	mov	al,':'
	call	put_char
	push	bx
	push	di
	call	get_line
	pop	di
	pop	bx
	mov	si,offset command
	call	end_command		; empty line?
	jnc	cr0c			; yes
cr0a:	call	parse_h32
	jc	cr0c
	call	end_command
	jc	cr0c
	mov	regs[bx],ax
	mov	regs[di],dx
	ret
cr0b:	stc
cr0c:	ret
cr1:	mov	ax,[si]
	cmp	al,'F'
	jne	cr2
	cmp	ah,' '			; just F?
	ja	cr2			; no
	inc	si
	call	end_command
	jnc	rf0
	ret
cr2:	call	find_ereg		; a 32-bit register?
	jnc	cr0			; yes
	mov	ax,[si]
	call	find_reg
	jc	cr9
	inc	si
	inc	si
	cmp	byte ptr [si],' '	; is the name longer?
	ja	cr8			; yes
	call	end_command		; is there a value?
	jc	cr5			; yes
	call	put_2ch
	call	space
	mov	ax,regs[bx]
	call	hex_word
	call	newline
	mov	al,':'
	call	put_char
	push	bx
	call	get_line
	pop	bx
	mov	si,offset command
	call	end_command		; empty line?
	jnc	cr9			; yes
cr5:	call	parse_hex
	jc	cr9
	call	end_command
	jc	cr9
	mov	regs[bx],ax
	ret
cr8:	stc
cr9:	ret

rf0:	call	show_flags
	call	put_prompt
	call	get_line
	mov	si,offset command
rf1:	call	skip_space
	lodsw
	test	al,al
	jz	cr9
	mov	bx,offset FLAG_NAMES
	mov	dx,FLAG_MASK
	mov	cx,8000h
rf2:	test	dx,cx			; CX = next flag bit
	jnz	rf3
rf2a:	shr	cx,1
	jmp	rf2
rf3:	cmp	ax,[bx]
	je	rf4
	cmp	ax,[bx+2]
	je	rf5
	add	bx,4
	cmp	bx,offset FLAG_END
	jb	rf2a
	stc
	ret
rf4:	not	cx
	and	regs[R_FL],cx
	jmp	rf1
rf5:	or	regs[R_FL],cx
	jmp	rf1
ENDPROC	cmd_r

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_u
;
; U [range] disassembles 20h bytes (or the range), continuing from the last
; U (or CS:IP).
;
; Inputs:
;	SI -> command text after U
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	Any
;
; Called by:
;	CMD_LN
;
DEFPROC	cmd_u
	mov	bp,[u_seg]
	mov	di,[u_off]
	mov	al,[u_mode]
	mov	[mem_mode],al		; (unless there's an address)
	mov	bx,20h
	call	parse_range
	jc	cu9
	mov	[mem_seg],bp
	mov	dx,di
cu1:	call	dis_line
	mov	ax,di
	sub	ax,dx
	cmp	ax,bx
	jb	cu1
	mov	[u_off],di
	mov	ax,[mem_seg]
	mov	[u_seg],ax
	mov	al,[mem_mode]
	mov	[u_mode],al
cu9:	ret
ENDPROC	cmd_u

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_l
;
; LN [address] ("list near") displays an address (CS:IP by default), its
; linear address, and the name of the memory it's in, as DM would show it.
;
; Inputs:
;	SI -> command text after L
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	Any
;
; Called by:
;	CMD_LN, com_l
;
DEFPROC	cmd_l
	lodsb
	cmp	al,'N'
	jne	cl8
	call	ip_mem			; mem_seg:DI = CS:IP (the default)
	call	end_command
	jnc	cl1			; no address
	mov	bp,[mem_seg]
	call	parse_addr		; BP:AX = address
	jc	cl9
	mov	[mem_seg],bp
	xchg	di,ax
	call	end_command
	jc	cl9			; there's more
cl1:	mov	bx,[mem_seg]
	mov	al,[mem_mode]
	call	lin_addr		; DX:CX = linear address
	jc	cl9
	call	hex_addr		; (with its mode's prefix)
	mov	ax,cx
	call	hex_addr6
	call	put_name
	call	newline
	clc
	ret
cl8:	stc
cl9:	ret
ENDPROC	cmd_l

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dump_blocks
;
; DM displays memory in address order, as CPU describes it (see CPU_QUERY):
; each block's address, length, owner, and name (or type), after any memory
; below the first block (see ma_low), with each of the system's blocks shown
; as the drivers in it (see ma_drvs).  If CPU describes no blocks, DM is
; invalid.  At ring 3, where we can't call CPU, r3_cpu gets the blocks from
; DOS and reads the driver chain itself (see r3_base).  Its ma_walk entry
; walks the blocks without checking the command (see put_name).
;
; Inputs:
;	SI -> command text after DM
;
; Outputs:
;	Carry set if invalid (or there are no blocks)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	dump_memory, put_name (via ma_walk)
;
DEFPROC	dump_blocks
	call	end_command
	jnc	ma_walk
	ret
	DEFLBL	ma_walk,near		; (see put_name)
	sub	sp,size PMB
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> PMB buffer
	sub	bx,bx			; BX = PMB #
ma1:	mov	ah,CPU_QUERY
	call	cpu_call
	jc	ma9			; no more blocks
	test	bx,bx			; the first block?
	jnz	ma2			; no
	mov	si,offset MA_HDR
	call	put_string
	call	ma_low
ma2:	call	ma_sys			; a block of the system's?
	jnc	ma6			; yes (and it's displayed)
	mov	ax,es:[di].PMB_ADDR.LW
	mov	dl,byte ptr es:[di].PMB_ADDR.HW
	call	hex_addr6
	mov	ax,es:[di].PMB_LEN.LW
	mov	dl,byte ptr es:[di].PMB_LEN.HW
	call	hex_addr6
	mov	ax,es:[di].PMB_OWNER
	lea	si,[di].PMB_NAME
	cmp	byte ptr es:[si],0	; named?
	jne	ma5			; yes
	mov	dl,es:[di].PMB_TYPE
	cmp	dl,PMBTYPE_USED		; allocated?
	jne	ma3			; no (eg, free)
	mov	dl,al			; DL = owner (eg, the system)
	cmp	ax,MCBOWNER_SYSTEM	; owned by a process (or driver)?
	jbe	ma3			; no
	mov	dl,es:[di].PMB_MCBTYPE	; yes, so DL is its type, if any
	test	dl,dl
	jnz	ma3
	dec	dx			; (no type, so MA_DATA)
ma3:	call	ma_type
	jmp	short ma6
ma5:	call	ma_name
ma6:	inc	bx
	jmp	ma1
ma9:	add	sp,size PMB
	cmp	bx,1			; were there any blocks (carry if not)?
	ret
ENDPROC	dump_blocks

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_low
;
; The 8086 CPU's blocks start after its own code (and the first block's MCB),
; so if the first block doesn't start at zero, ma_low displays the memory below
; it (up to that MCB) as the system's (see ma_drvs).
;
; Inputs:
;	ES:DI -> PMB (of the first block)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dump_blocks
;
DEFPROC	ma_low
	mov	cx,es:[di].PMB_ADDR.LW
	jcxz	ml9			; the first block starts at zero
	sub	cx,size MCB
	sub	ax,ax
	cwd				; DX:AX = zero
	mov	si,dx			; SI:CX = end
	jmp	short ma_drvs
ml9:	ret
ENDPROC	ma_low

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_sys
;
; Displays a block if it's the system's (and has no name), as the drivers in
; it (see ma_drvs), and otherwise returns carry set (after checking the block
; for put_name; see ln_span).
;
; Inputs:
;	ES:DI -> PMB
;
; Outputs:
;	Carry clear if the block was displayed
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dump_blocks
;
DEFPROC	ma_sys
	mov	ax,es:[di].PMB_ADDR.LW
	mov	dx,es:[di].PMB_ADDR.HW	; DX:AX = address
	mov	cx,es:[di].PMB_LEN.LW
	mov	si,es:[di].PMB_LEN.HW
	add	cx,ax
	adc	si,dx			; SI:CX = end
	cmp	es:[di].PMB_TYPE,PMBTYPE_USED
	jne	ms8
	cmp	es:[di].PMB_OWNER,MCBOWNER_SYSTEM
	jne	ms8
	cmp	byte ptr es:[di].PMB_NAME,0
	je	ma_drvs
ms8:	call	ln_span
	stc
	ret
ENDPROC	ma_sys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_drvs
;
; Displays memory of the system's as a row for each driver in it, from the
; driver chain (which devinit keeps in memory order), with any other memory
; as SYS (or DOS, for the memory DOS is in).  A driver ends where the next
; one begins (or at the end of the memory); the chain's links are segments in
; real mode and selectors in protected mode, so we read them through CPU
; (see mem_io and lin_addr).
;
; Inputs:
;	DX:AX = address, SI:CX = end
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	ma_low, ma_sys
;
DEFPROC	ma_drvs
	LOCVAR	mrCur,dword
	LOCVAR	mrEnd,dword
	LOCVAR	mrNext,dword
	ENTER
	push	bx
	push	di
	mov	[mrCur].LW,ax
	mov	[mrCur].HW,dx
	mov	[mrEnd].LW,cx
	mov	[mrEnd].HW,si
	mov	al,[cpu_mode]
	and	al,ADDR_SEL
	mov	[mem_mode],al		; links are selectors in protected mode
	mov	[mem_seg],BIOS
	mov	di,offset DD_LIST	; mem_seg:DI -> head of the chain
md1:	call	fetch_word
	xchg	cx,ax			; CX = offset of the next driver
	call	fetch_word		; AX = its segment (or selector)
	cmp	cx,-1			; end of the chain?
	jne	md2			; no
md8:	mov	cx,[mrEnd].LW
	mov	dx,[mrEnd].HW
	call	md_sys			; display any memory that's left
	pop	di
	pop	bx
	clc
	LEAVE
	ret
md2:	mov	[mem_seg],ax
	mov	di,cx			; mem_seg:DI -> driver
	call	md_addr			; DX:CX = its address
	jc	md8
	mov	ax,cx
	sub	ax,[mrCur].LW
	mov	ax,dx
	sbb	ax,[mrCur].HW
	jb	md1			; it's before the rest of the memory
	mov	ax,cx
	sub	ax,[mrEnd].LW
	mov	ax,dx
	sbb	ax,[mrEnd].HW
	jnb	md1			; it's after the memory
	call	md_sys			; display any memory before it
	push	di
	call	fetch_word
	xchg	cx,ax			; CX = offset of the next driver
	call	fetch_word		; AX = its segment (or selector)
	mov	di,cx
	inc	cx			; end of the chain?
	jz	md5			; yes
	push	[mem_seg]
	mov	[mem_seg],ax
	call	md_addr			; DX:CX = next driver's address
	pop	[mem_seg]
	jc	md5
	mov	ax,[mrEnd].LW
	sub	ax,cx
	mov	ax,[mrEnd].HW
	sbb	ax,dx
	jb	md5			; it's after the memory
	mov	ax,[mrCur].LW
	sub	ax,cx
	mov	ax,[mrCur].HW
	sbb	ax,dx
	jb	md6			; it's after this driver
md5:	mov	cx,[mrEnd].LW
	mov	dx,[mrEnd].HW
md6:	pop	di
	call	md_span			; AX = owner
	call	hex_word
	call	space
	add	di,DDH_NAME		; mem_seg:DI -> driver's name
	mov	cx,size DDH_NAME
	call	ln_on
md7:	call	peek_b
	call	put_char
	inc	di
	loop	md7
	call	ln_off
	call	newline
	sub	di,DDH_NAME + size DDH_NAME
	jmp	md1
ENDPROC	ma_drvs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; md_addr
;
; For ma_drvs: returns the address of the driver at mem_seg:DI (see
; lin_addr).
;
; Inputs:
;	mem_seg:DI -> driver (in mem_mode)
;
; Outputs:
;	Carry clear if valid: DX:CX = its address
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	ma_drvs
;
DEFPROC	md_addr
	mov	bx,[mem_seg]
	mov	al,[mem_mode]
	jmp	lin_addr
ENDPROC	md_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; md_sys
;
; For ma_drvs (whose frame it uses): displays the memory from mrCur to DX:CX,
; if any, as SYS (or DOS, if DOS's segment is in it), and advances mrCur.
;
; Inputs:
;	BP -> ma_drvs's frame, DX:CX = end
;
; Outputs:
;	mrCur = DX:CX
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	ma_drvs
;
DEFPROC	md_sys
	cmp	cx,[mrCur].LW
	jne	ds1
	cmp	dx,[mrCur].HW
	je	ds9
ds1:	mov	[mrNext].LW,cx
	mov	[mrNext].HW,dx
	push	di
	mov	bx,[dos_seg]
	sub	di,di
	mov	al,[cpu_mode]
	call	lin_addr		; DX:CX = DOS's address
	pop	di
	mov	bl,MCBOWNER_SYSTEM	; BL = SYS
	jc	ds2
	mov	ax,cx
	sub	ax,[mrCur].LW
	mov	ax,dx
	sbb	ax,[mrCur].HW
	jb	ds2			; DOS is before this memory
	sub	cx,[mrNext].LW
	sbb	dx,[mrNext].HW
	jnb	ds2			; or after it
	mov	bl,MA_DOS
ds2:	mov	cx,[mrNext].LW
	mov	dx,[mrNext].HW
	call	md_span
	mov	dl,bl
	jmp	ma_type
ds9:	ret
ENDPROC	md_sys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; md_span
;
; For ma_drvs (whose frame it uses): displays the address and length of the
; memory from mrCur to DX:CX, advances mrCur to DX:CX, and returns the owner
; (the system) in AX (after checking the memory for put_name; see ln_span).
;
; Inputs:
;	BP -> ma_drvs's frame, DX:CX = end
;
; Outputs:
;	AX = MCBOWNER_SYSTEM, and mrCur = DX:CX
;
; Modifies:
;	AX, SI
;
; Called by:
;	ma_drvs, md_sys
;
DEFPROC	md_span
	mov	ax,[mrCur].LW
	push	dx
	mov	si,dx
	mov	dx,[mrCur].HW		; DX:AX = address, SI:CX = end
	call	ln_span
	call	hex_addr6		; the address
	pop	dx
	mov	ax,cx
	sub	ax,[mrCur].LW
	push	dx
	sbb	dx,[mrCur].HW
	call	hex_addr6		; and the length
	pop	dx
	mov	[mrCur].LW,cx
	mov	[mrCur].HW,dx
	mov	ax,MCBOWNER_SYSTEM
	ret
ENDPROC	md_span

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hex_addr6
;
; Displays DL:AX as 6 hex digits (an address or length), and a space.
;
; Inputs:
;	DL:AX = value
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	cmd_l, dump_blocks, md_span
;
DEFPROC	hex_addr6
	push	ax
	mov	al,dl
	call	hex_byte
	pop	ax
	call	hex_word
	jmp	space
ENDPROC	hex_addr6

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_type
;
; Displays the owner in AX, and then falls into put_type to display the name
; of block type DL and a newline.
;
; Inputs:
;	AX = owner, DL = block type
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	dump_blocks, md_sys
;
DEFPROC	ma_type
	call	hex_word
	call	space
ENDPROC	ma_type				; fall into put_type

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_type
;
; Displays the name of block type DL (from MA_TYPES), and a newline; for an
; unknown type, it displays only the newline.
;
; Inputs:
;	DL = block type
;
; Outputs:
;	None
;
; Modifies:
;	AL, CX, SI
;
; Called by:
;	ma_type (falls into it)
;
DEFPROC	put_type
	call	ln_on
	push	es
	push	cs
	pop	es
	mov	si,offset MA_TYPES
pt1:	lodsb
	cmp	al,dl			; matching type?
	je	pt2			; yes
	add	si,4
	cmp	si,offset MA_END
	jb	pt1
	jmp	short pt3		; no name or type
pt2:	mov	al,'<'
	call	put_char
	mov	cx,4
	call	put_n
	mov	al,'>'
	call	put_char
pt3:	pop	es
	call	ln_off
	jmp	newline
ENDPROC	put_type

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_name
;
; Displays the owner in AX, and then the 8-character name at ES:SI, and a
; newline.
;
; Inputs:
;	AX = owner, ES:SI -> name
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	dump_blocks
;
DEFPROC	ma_name
	call	hex_word
	call	space
	call	ln_on
	mov	cx,8
	call	put_n
	call	ln_off
	jmp	newline
ENDPROC	ma_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_name
;
; Displays the name of the memory at linear address DX:CX, as DM would show
; it (or nothing, if no block has it), by walking the blocks as DM does, with
; the output muted except for that name (see ln_span, ln_on, and ln_off).
;
; Inputs:
;	DX:CX = linear address
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	cmd_l
;
DEFPROC	put_name
	push	bx
	push	si
	push	di
	push	bp
	push	es
	push	[mem_seg]
	mov	al,[mem_mode]
	push	ax
	mov	[ln_addr].LW,cx
	mov	[ln_addr].HW,dx
	mov	[ln_find],1
	inc	[mute]
	call	ma_walk
	dec	[mute]
	mov	[ln_find],0
	pop	ax
	mov	[mem_mode],al
	pop	[mem_seg]
	pop	es
	pop	bp
	pop	di
	pop	si
	pop	bx
	ret
ENDPROC	put_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_span
;
; While put_name looks for ln_addr, ln_span marks the memory from DX:AX up to
; SI:CX as the memory to name, if it contains that address (see ln_on).
;
; Inputs:
;	DX:AX = start, SI:CX = end
;
; Outputs:
;	ln_find = 2 if it's the memory to name
;
; Modifies:
;	None
;
; Called by:
;	ma_sys, md_span
;
DEFPROC	ln_span
	cmp	[ln_find],1		; looking?
	jne	lsp9			; no
	push	bx
	mov	bx,[ln_addr].LW
	sub	bx,ax
	mov	bx,[ln_addr].HW
	sbb	bx,dx			; is the address below the start?
	jb	lsp8			; yes
	mov	bx,[ln_addr].LW
	sub	bx,cx
	mov	bx,[ln_addr].HW
	sbb	bx,si			; is it below the end?
	jnb	lsp8			; no
	inc	[ln_find]		; yes, so name this memory
lsp8:	pop	bx
lsp9:	ret
ENDPROC	ln_span

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_on
;
; Unmutes the output for the name of the memory that ln_span marked (if this
; is that memory).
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
;	ma_drvs, ma_name, put_type
;
DEFPROC	ln_on
	cmp	[ln_find],2		; naming this memory?
	jne	lo9			; no
	dec	[mute]
lo9:	ret
ENDPROC	ln_on

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_off
;
; Mutes the output again after ln_on (if this memory was named), which also
; ends put_name's search.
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
;	ma_drvs, ma_name, put_type
;
DEFPROC	ln_off
	cmp	[ln_find],2		; was this memory named?
	jne	lf9			; no
	inc	[mute]
	dec	[ln_find]		; (and we're done)
lf9:	ret
ENDPROC	ln_off

	DEFLBL	MA_HDR,byte
	db	"Addr   Length Own  Name",13,10,0
;
; Memory block types (as owner, PMB_TYPE, or PMB_MCBTYPE), each followed by a
; 4-character name (zero-padded).  MA_DATA and MA_DOS are pseudo-types, for
; a program's memory with no type and for the memory DOS is in (see md_sys).
;
MA_DATA	equ	MCBTYPE_NONE-1
MA_DOS	equ	MCBTYPE_NONE-2

	DEFLBL	MA_TYPES,byte
	db	MCBOWNER_NONE,"FREE",MCBOWNER_SYSTEM,"SYS",0
	db	PMBTYPE_SYS,"CPU",0,PMBTYPE_RSVD,"RSVD"
	db	MCBTYPE_ABLK,"ARR",0,MCBTYPE_CBLK,"CODE"
	db	MCBTYPE_EBLK,"ENV",0,MA_DATA,"DATA",MA_DOS,"DOS",0
	db	MCBTYPE_FBLK,"FUNC",MCBTYPE_SBLK,"STR",0
	db	MCBTYPE_TBLK,"TEXT",MCBTYPE_VBLK,"VAR",0
	DEFLBL	MA_END,byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_n
;
; Displays up to CX characters (stopping at a null).
;
; Inputs:
;	ES:SI -> characters to display, up to CX (or a null)
;
; Outputs:
;	None
;
; Modifies:
;	AL, CX, SI
;
; Called by:
;	list_sess, ma_name, put_type
;
DEFPROC	put_n
pn1:	lods	byte ptr es:[si]
	test	al,al
	jz	pn9
	call	put_char
	loop	pn1
pn9:	ret
ENDPROC	put_n

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_help
;
; ? displays the list of commands (HELP_MSG), with a group's line (eg, D?)
; in place of the group's commands, and a command letter followed by ? (eg,
; D?) displays only the lines for that letter's commands (see help_key),
; without the last line (for CTRL-A).
;
; Inputs:
;	help_key = '?' or a command letter
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, SI
;
; Called by:
;	CMD_VEC (in CMD_TABLE), monitor (for a letter and ?),
;	COM_JMPS (com_main makes it a JMP to com_help)
;
DEFPROC	cmd_help
	mov	si,offset HELP_MSG
chp1:	call	help_line
	cmp	si,offset HELP_END
	jb	chp1
	DEFLBL	help_tail,near		; (com_help's last line)
	cmp	[help_key],'?'		; all the commands?
	jne	hl9			; no (carry clear; letters follow '?')
	jmp	put_string		; (which returns carry clear)
ENDPROC	cmd_help

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; help_line
;
; Displays the help line at SI (through its LF), or skips it, for help_key:
; for '?', it displays any line, except that a group's line (a letter and a
; '?', eg, D?) is followed by the group's commands (the lines after it with
; the same letter), which it skips, and for a command letter, it displays
; only the lines for that letter's commands (not the group's line).
;
; Inputs:
;	DS:SI -> help line
;
; Outputs:
;	SI -> next line (after any group's commands)
;
; Modifies:
;	AX, SI
;
; Called by:
;	cmd_help, com_help
;
DEFPROC	help_line
	mov	ax,[si]			; AL = the line's letter, AH = the next
	cmp	[help_key],'?'		; all the commands?
	jne	hl3			; no
	cmp	ah,'?'			; a group's line (eg, D?)?
	jne	hl1			; no, so display it
	mov	ah,al
	call	hl1			; yes, so display it
hl2:	cmp	[si],ah			; and skip the group's commands
	jne	hl9
	call	hl0
	jmp	hl2
hl3:	cmp	ah,'?'			; a group's line?
	je	hl0			; yes, so skip it
	cmp	al,[help_key]		; one of the letter's commands?
	jne	hl0			; no, so skip it
hl1:	lodsb				; display (unless muted) up to a LF
	call	put_char		; (which preserves AX)
	cmp	al,CHR_LINEFEED
	jne	hl1
	ret
hl0:	lodsb				; skip up to a LF
	cmp	al,CHR_LINEFEED
	jne	hl0
hl9:	ret
ENDPROC	help_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; arm
;
; Write an INT 3 at every breakpoint except any at CS:IP, or in ring 3 code
; (in protected mode), a HLT, whose general protection fault comes to us
; (see dbg_fault and chk_hlt) before any ring 3 handler of INT 3 could take
; it (eg, DEBUG's, run as a program in that session).
;
; Inputs:
;	bp_tab, and CS:IP in regs
;
; Outputs:
;	Carry set if a breakpoint is at CS:IP (and DL zero, either way)
;
; Modifies:
;	AX, BX, DX, DI
;
; Called by:
;	cmd_g, monitor, r3_go
;
DEFPROC	arm
	mov	bx,offset bp_tab
	mov	dl,0
ar1:	test	byte ptr [bx+5],BP_SET
	jz	ar3
	call	bp_mem
	call	at_ip
	jne	ar2
	mov	dl,1
	jmp	short ar3
ar2:	call	peek_b			; AL = original byte
	jc	ar3			; (the address isn't valid)
	mov	[bx+4],al
	mov	ax,(BP_ARMED SHL 8) OR 0CCh	; (INT 3)
	test	byte ptr [bx+5],ADDR_SEL	; a selector
	jz	ar2a
	test	byte ptr [bx+2],3	; at ring 3?
	jz	ar2a			; no
	mov	ax,((BP_ARMED OR BP_HLT) SHL 8) OR 0F4h	; (HLT)
ar2a:	push	ax
	call	poke_b
	pop	ax
	jc	ar3
	or	[bx+5],ah
ar3:	add	bx,BP_SIZE
	cmp	bx,offset bp_end
	jb	ar1
	shr	dl,1
	ret
ENDPROC	arm

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_fault
;
; Returns carry set if dbg_fault should stop for fault AX: with AL = 3 for a
; HLT breakpoint (see arm), whose frame's IP (at BP+10) it moves past the
; HLT, as for an INT 3, or AL = -1 if VT traps the vector.
;
; Inputs:
;	AX = vector, BP -> dbg_fault's frame
;
; Outputs:
;	Carry set to stop (AL = 3 or -1)
;
; Modifies:
;	AL
;
; Called by:
;	dbgdev_enter
;
DEFPROC	chk_fault
	cmp	ax,0Dh			; #GP (INT_GP in 8086.inc)?
	jne	cf1			; no
	call	chk_hlt			; at one of our HLT breakpoints?
	mov	ax,0Dh			; (the vector again)
	jnc	cf1			; no
	inc	word ptr [bp+10]
	mov	al,3
	ret
cf1:	call	chk_trap		; is it trapped?
	mov	al,-1			; (carry set if so)
	ret
ENDPROC	chk_fault

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_hlt
;
; Returns carry set if dbg_fault's frame is at one of our HLT breakpoints
; (an armed BP_HLT; see arm).
;
; Inputs:
;	BP -> dbg_fault's frame (the faulting IP at BP+10, and CS at BP+12)
;
; Outputs:
;	Carry set if so
;
; Modifies:
;	AX
;
; Called by:
;	chk_fault
;
DEFPROC	chk_hlt
	push	bx
	mov	bx,offset bp_tab
ch1:	mov	al,[bx+5]
	and	al,BP_ARMED OR BP_HLT
	cmp	al,BP_ARMED OR BP_HLT	; an armed HLT?
	jne	ch2			; no
	mov	ax,[bx]
	cmp	ax,[bp+10]		; at its IP?
	jne	ch2
	mov	ax,[bx+2]
	cmp	ax,[bp+12]		; and CS?
	stc
	je	ch9			; yes
ch2:	add	bx,BP_SIZE
	cmp	bx,offset bp_end	; (carry set until the end)
	jb	ch1
	clc
ch9:	pop	bx
	ret
ENDPROC	chk_hlt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; disarm
;
; Restore the original bytes at all the breakpoints, in reverse order (in
; case two share an address); if INT 3 stopped at one, back up IP to it.
;
; Inputs:
;	bp_tab, why, and CS:IP in regs
;
; Outputs:
;	If INT 3 stopped at a breakpoint, IP is backed up, and why is zero
;
; Modifies:
;	AX, BX, DX, DI
;
; Called by:
;	com_main, monitor
;
DEFPROC	disarm
	mov	bx,offset bp_end
da1:	sub	bx,BP_SIZE
	test	byte ptr [bx+5],BP_ARMED
	jz	da2
	and	byte ptr [bx+5],0FFh XOR (BP_ARMED OR BP_HLT)
	call	bp_mem
	mov	al,[bx+4]
	call	poke_b			; (which advances DI)
	cmp	[why],3			; INT 3?
	jne	da2			; no
	call	at_ip			; did it stop here?
	jne	da2			; no
	mov	ax,-1
	call	ip_add
	mov	[why],0			; (only once)
da2:	cmp	bx,offset bp_tab
	ja	da1
	ret
ENDPROC	disarm

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; at_ip
;
; Compares physical addresses, so that a breakpoint matches CS:IP even if
; it was set in the other mode (eg, &F000:E05B and #F000:E05B).
;
; Inputs:
;	mem_seg:DI = address (in mem_mode)
;
; Outputs:
;	ZF set if it's CS:IP (in the current mode)
;
; Modifies:
;	AX
;
; Called by:
;	arm, chk_fmt, dis_line, disarm, monitor
;
DEFPROC	at_ip
	push	bx
	push	cx
	push	dx
	push	si
	mov	al,[mem_mode]
	mov	bx,[mem_seg]
	call	lin_addr		; DX:CX = address of mem_seg:DI
	jc	ai8
	mov	si,cx
	push	dx
	push	di
	mov	di,regs[R_IP]
	call	ip_seg			; AX = segment, CL = mode
	xchg	bx,ax
	xchg	ax,cx
	call	lin_addr		; DX:CX = address of CS:IP
	pop	di
	pop	bx			; BX:SI = address of mem_seg:DI
	jc	ai8
	cmp	cx,si
	jne	ai9
	cmp	dx,bx
	jmp	short ai9
ai8:	test	sp,sp			; (ZF clear, since SP isn't zero)
ai9:	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	at_ip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lin_addr
;
; Returns the physical address of an address in any mode, through CPU
; (see CPU_SEGINFO).
;
; Inputs:
;	AL = mode (ADDR_SEL, plus any other bits), BX:DI = address
;
; Outputs:
;	Carry clear if valid: DX:CX = physical address (see CPU_SEGINFO)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	at_ip, bl_mem, cmd_l, md_addr, md_sys, set_bp
;
DEFPROC	lin_addr
	and	al,ADDR_SEL OR ADDR_PHYS OR ADDR_V86 OR ADDR_LIN
	mov	ah,CPU_SEGINFO
	push	si
	mov	si,di			; (the offset, for ADDR_LIN)
	call	cpu_call		; DX:CX = base address
	pop	si
	jc	la9
	add	cx,di
	adc	dx,0			; (carry is clear)
la9:	ret
ENDPROC	lin_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ip_mem
;
; Make CS:IP (in the current mode; see ip_seg) the memory to access (mem_seg
; and mem_mode), with its offset in DI.  Its ax_mem entry makes segment AX
; (in the system's mode, cpu_mode) the memory to access instead, leaving DI
; alone.
;
; Inputs:
;	regs (CS:IP), or AX = segment (ax_mem)
;
; Outputs:
;	mem_seg:DI (in mem_mode) = the address
;
; Modifies:
;	AX, DI
;
; Called by:
;	chk_sess (via ax_mem), cmd_l, cmd_p, dis_line, fcb_mem (via ax_mem),
;	get_sess (via ax_mem), list_sess (via ax_mem), monitor,
;	put_fmt (via ax_mem), r3_go, set_step (via ax_mem), show_regs
;
DEFPROC	ip_mem
	push	cx
	mov	di,regs[R_IP]
	call	ip_seg			; AX = segment, CL = mode
	mov	[mem_seg],ax
	mov	[mem_mode],cl
	pop	cx
	ret
	DEFLBL	ax_mem,near		; (AX = segment, in the system's mode)
	mov	[mem_seg],ax
	mov	al,[cpu_mode]
	jmp	short bm1
ENDPROC	ip_mem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bp_mem
;
; Make the breakpoint at BX the memory to access (mem_seg and mem_mode),
; with its offset in DI; a V86 machine's is its physical address (see
; put_bp).
;
; Inputs:
;	BX -> BP_TAB entry
;
; Outputs:
;	mem_seg:DI (in mem_mode) = the address
;
; Modifies:
;	AX, DI
;
; Called by:
;	arm, bl_mem, disarm, ip_mem (via bm1), monitor
;
DEFPROC	bp_mem
	mov	di,[bx]
	mov	ax,[bx+2]
	mov	[mem_seg],ax
	mov	al,[bx+5]
	and	al,ADDR_SEL OR ADDR_V86
	cmp	al,ADDR_V86		; a V86 machine's (see put_bp)?
	jne	bm1			; no
	mov	di,[bx+6]
	mov	ax,[bx+8]
	mov	[mem_seg],ax		; (its physical address)
	mov	al,ADDR_PHYS
bm1:	and	al,ADDR_SEL OR ADDR_V86 OR ADDR_PHYS
	mov	[mem_mode],al
	ret
ENDPROC	bp_mem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ip_add
;
; Adds AX (signed) to IP, or in a flat machine, to EIP.
;
; Inputs:
;	AX = amount
;
; Outputs:
;	regs' IP (or EIP) updated
;
; Modifies:
;	DX
;
; Called by:
;	cmd_p, disarm
;
DEFPROC	ip_add
	cwd
	add	regs[R_IP],ax
	adc	dx,0			; DX = what to add to bits 16-31
	test	[ip_mode],ADDR_LIN	; in a flat machine?
	jz	ia9			; no
	add	regs[X_REGS+VR_EIP+2],dx
ia9:	ret
ENDPROC	ip_add

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ip_seg
;
; Returns CS and its mode, or in a flat machine (see get_v86), bits 16-31 of
; EIP and ADDR_LIN, since EIP is a linear address there.
;
; Inputs:
;	regs and ip_mode
;
; Outputs:
;	AX = segment, CL = mode
;
; Modifies:
;	AX, CL
;
; Called by:
;	at_ip, ip_mem, set_bp
;
DEFPROC	ip_seg
	mov	ax,regs[R_CS]
	mov	cl,[ip_mode]
	test	cl,ADDR_LIN		; in a flat machine?
	jz	is9			; no
	mov	ax,regs[X_REGS+VR_EIP+2]
	mov	cl,ADDR_LIN
is9:	ret
ENDPROC	ip_seg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_flat
;
; Checks whether the memory to access is a flat machine's (32-bit) code.
;
; Inputs:
;	ip_mode and mem_mode
;
; Outputs:
;	ZF clear if the memory to access is a linear address while we're
;	stopped in a flat machine (see get_v86), whose code is 32-bit code
;
; Modifies:
;	AL
;
; Called by:
;	asm_line, decode, dis_line
;
DEFPROC	chk_flat
	mov	al,[ip_mode]
	and	al,[mem_mode]
	and	al,ADDR_LIN
	ret
ENDPROC	chk_flat

;
; Monitor helpers.
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; poll_rx
;
; Read a byte from the UART, if one has arrived; a BREAK is returned as
; Ctrl-C, and if XON/XOFF is enabled, XON and XOFF update paused instead.
;
; Inputs:
;	None
;
; Outputs:
;	ZF clear if a byte was returned in AL
;
; Modifies:
;	AX, DX
;
; Called by:
;	dbgdev_com, get_char, monitor, put_char
;
DEFPROC	poll_rx
	mov	dx,[com_port]
	add	dx,REG_LSR
	in	al,dx
	test	al,LSR_BI		; BREAK?
	jnz	pr8			; yes
	and	al,LSR_DR		; data ready?
	jz	pr9			; no
	sub	dx,REG_LSR - REG_RBR
	in	al,dx			; AL = data
	test	[com_flow],COMDBG_XON
	jz	pr7
	mov	ah,0
	cmp	al,CHR_CTRLQ		; XON?
	je	pr1			; yes
	inc	ah
	cmp	al,CHR_CTRLS		; XOFF?
	jne	pr7			; no
pr1:	mov	[paused],ah
	cmp	al,al			; set ZF (nothing returned)
	ret
pr8:	mov	al,CHR_CTRLC
pr7:	test	al,al			; (NUL is ignored)
pr9:	ret
ENDPROC	poll_rx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; space
;
; Transmit a space (falling into put_char).
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	cmd_b, cmd_r, cmd_v, decode, dt_line, dump_memory, get_line, hex_addr,
;	hex_addr6, list_sess, ma_drvs, ma_name, ma_type, pad, put_opnd,
;	put_regval, put_vec, rpt_vec, show_flags, show_regs
;
DEFPROC	space
	mov	al,' '
ENDPROC	space				; fall into put_char

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_char
;
; Transmit AL, honoring XON/XOFF and RTS/CTS flow control; while waiting,
; received bytes are buffered for get_char (eg, so that pasted commands
; aren't lost during long dumps), except while the machine is running after
; a report (see dbg_int13), when a Ctrl-C enables the THR interrupt instead,
; so that dbgdev_com enters the monitor once the report is over and
; interrupts are enabled, and other input is discarded; at any other time, a
; Ctrl-C goes to cmd_stop.  A VT100's buffer has room for only 32 more bytes
; when it sends XOFF, so a report must poll for it, too.  Nothing is
; transmitted while mute is set, but col is always updated.  Program mode
; changes its put_raw entry (see COM_JMPS).
;
; Inputs:
;	AL = byte to send
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	cmd_b, cmd_e, cmd_r, cmd_v, help_line,
;	COM_JMPS (com_main makes put_raw a JMP to dos_put),
;	dbgdev_req, decode, dt_line, dump_memory, get_line, hex_addr,
;	hex_digit, list_sess, ma_drvs, monitor, newline, put_2ch, put_ah,
;	put_desc, put_err, put_fmt, put_mnemx, put_n, put_opnd, put_prompt,
;	put_regval, put_sbyte, put_seg, put_string, put_type, put_vec,
;	show_regs, skip_fmt, space (falls into it)
;
DEFPROC	put_char
	inc	[col]
	cmp	[mute],0
	jne	pc9
	DEFLBL	put_raw			; (com_main changes this)
	push	dx
	push	ax
pc1:	call	poll_rx
	jz	pc2
	cmp	[why],3			; running after a report?
	jng	pc1b			; no
	cmp	al,CHR_CTRLC		; Ctrl-C (or BREAK)?
	jne	pc2			; no
	mov	dx,[com_port]
	inc	dx			; DX -> REG_IER
	mov	al,IER_RBR_AVAIL OR IER_DELTA OR IER_THR_EMPTY
	out	dx,al
	jmp	short pc2
pc1b:	cmp	al,CHR_CTRLC		; Ctrl-C (or BREAK)?
	jne	pc1c			; no
	jmp	cmd_stop		; yes, so stop the command
pc1c:	push	bx
	mov	bl,[in_tail]
	mov	bh,0
	mov	in_buf[bx],al
	inc	bx
	and	bl,IN_MASK
	cmp	bl,[in_head]		; buffer full?
	je	pc1a			; yes (discard the byte)
	mov	[in_tail],bl
pc1a:	pop	bx
pc2:	cmp	[paused],0
	jne	pc1
	mov	dx,[com_port]
	test	[com_flow],COMDBG_RTS
	jz	pc3
	add	dx,REG_MSR
	in	al,dx
	sub	dx,REG_MSR
	test	al,MSR_CTS
	jz	pc1
pc3:	add	dx,REG_LSR
	in	al,dx
	test	al,LSR_THRE
	jz	pc1
	sub	dx,REG_LSR - REG_THR
	pop	ax
	out	dx,al
	pop	dx
pc9:	ret
ENDPROC	put_char

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pad
;
; Transmit at least one space, and more until col reaches AH.
;
; Inputs:
;	AH = column
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	cmd_a, cmd_v, decode, dis_line, list_sess
;
DEFPROC	pad
pd1:	call	space
	cmp	[col],ah
	jb	pd1
	ret
ENDPROC	pad

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_char
;
; Returns the next byte of input: the oldest that put_char buffered, or else
; the next one received (waiting for it).
;
; Inputs:
;	None
;
; Outputs:
;	AL = next byte (buffered or received)
;
; Modifies:
;	AX, DX
;
; Called by:
;	COM_JMPS (com_main makes it a JMP to dos_get), get_line, sw_get
;
DEFPROC	get_char
	push	bx
	mov	bl,[in_head]
	cmp	bl,[in_tail]		; anything buffered?
	jne	gc2			; yes
gc1:	call	poll_rx
	jz	gc1
	jmp	short gc9
gc2:	mov	bh,0
	mov	al,in_buf[bx]
	inc	bx
	and	bl,IN_MASK
	mov	[in_head],bl
gc9:	pop	bx
	ret
ENDPROC	get_char

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_string
;
; Displays a null-terminated string.
;
; Inputs:
;	SI -> null-terminated string
;
; Outputs:
;	Carry clear (and SI -> the byte after the null)
;
; Modifies:
;	AL, SI
;
; Called by:
;	cmd_a, cmd_help (also for com_help), com_main, dbgdev_init,
;	dis_line, dsl_show, dump_blocks, dump_sec, dump_tbl, monitor,
;	put_err, sel_type, show_regs, skip_fmt
;
DEFPROC	put_string
ps1:	lodsb
	test	al,al
	jz	ps9
	call	put_char
	jmp	ps1
ps9:	ret
ENDPROC	put_string

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; newline
;
; Transmits a CR and LF, and resets col.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	cmd_a, cmd_l, cmd_r, cmd_stop, cmd_v, com_main, dis_line, dsl_show,
;	dump_memory, dump_sec, get_line, list_sess, ma_drvs, ma_name, monitor,
;	put_err, put_type, rpt_vec, show_regs
;
DEFPROC	newline
	mov	al,CHR_RETURN
	call	put_char
	mov	al,CHR_LINEFEED
	call	put_char
	mov	[col],0
	ret
ENDPROC	newline

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hex_addr
;
; Displays mem_seg:DI, and a space: with its mode's prefix (& or #) if CPU
; is the 80386 driver, or for a linear or physical address, % (or %%) and
; bits 16-31 (or 16-23 before an 80386) and then the offset.  While DS dumps
; its buffer (see dump_sec), it's just DI's offset from dump_base instead.
;
; Inputs:
;	mem_seg:DI (in mem_mode), and dump_base
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	cmd_a, cmd_e, cmd_l, dis_line, dump_memory
;
DEFPROC	hex_addr
	mov	ax,[dump_base]
	test	ax,ax			; is DS dumping its buffer?
	jz	ha0b			; no
	neg	ax
	add	ax,di			; yes, so AX = the offset in it
	jmp	short ha3a
ha0b:	test	[mem_mode],ADDR_PHYS OR ADDR_LIN	; physical or linear?
	jz	ha1			; neither
	mov	al,'%'
	call	put_char
	test	[mem_mode],ADDR_PHYS	; physical?
	jz	ha0			; no
	call	put_char		; (%%)
ha0:	mov	ax,[mem_seg]		; AX = bits 16-31
	call	chk_386			; an 80386?
	jc	ha0a			; no
	call	hex_word
	jmp	short ha3
ha0a:	call	hex_byte		; (bits 16-23)
	jmp	short ha3
ha1:	test	[cpu_mode],CPU_DUAL	; does the mode matter?
	jz	ha2			; no
	mov	al,'&'
	test	[mem_mode],ADDR_SEL	; protected mode?
	jz	ha1a			; no
	mov	al,'#'
ha1a:	call	put_char
ha2:	mov	ax,[mem_seg]
	call	hex_word
	mov	al,':'
	call	put_char
ha3:	mov	ax,di
ha3a:	call	hex_word
	jmp	space
ENDPROC	hex_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hex_word
;
; Displays AX as 4 hex digits (falling into hex_byte for the low byte).
;
; Inputs:
;	AX = value
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	cmd_r, cmd_v, dsl_show, dt_line, dump_memory, dump_tbl, hex_addr,
;	hex_addr6, hex_eax, ma_drvs, ma_name, ma_type, put_desc, put_fmt,
;	put_opnd, put_regval, put_vec, show_regs
;
DEFPROC	hex_word
	push	ax
	mov	al,ah
	call	hex_byte
	pop	ax
ENDPROC	hex_word			; fall into hex_byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hex_byte
;
; Displays AL as 2 hex digits (falling into hex_digit for the low digit).
;
; Inputs:
;	AL = value
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	cmd_i, cmd_v, dis_line, dsl_show, hex_addr, hex_addr6, hex_word (also
;	falls into it), list_sess, put_desc, put_fmt, put_opnd, put_prompt,
;	put_sbyte, put_val, skip_fmt
;
DEFPROC	hex_byte
	push	ax
	push	cx
	mov	cl,4
	shr	al,cl
	pop	cx
	call	hex_digit
	pop	ax
	and	al,0Fh
ENDPROC	hex_byte			; fall into hex_digit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hex_digit
;
; Displays AL as a hex digit.
;
; Inputs:
;	AL = 0-15
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	hex_byte (also falls into it), put_dec, put_prompt
;
DEFPROC	hex_digit
	add	al,90h			; convert AL to '0'-'9' or 'A'-'F'
	daa
	adc	al,40h
	daa
	jmp	put_char
ENDPROC	hex_digit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_reg
;
; Displays the name of a register (falling into put_2ch).
;
; Inputs:
;	AL = register (as in REGNAMES)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX
;
; Called by:
;	put_opnd, put_seg
;
DEFPROC	put_reg
	cbw
	xchg	bx,ax
	shl	bx,1
	mov	ax,word ptr REGNAMES[bx]
ENDPROC	put_reg				; fall into put_2ch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_2ch
;
; Displays 2 characters (AL, and then AH).
;
; Inputs:
;	AX = 2 characters
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	cmd_r, put_opnd, put_reg (falls into it), put_regval, show_flags
;
DEFPROC	put_2ch
	call	put_char
	mov	al,ah
	jmp	put_char
ENDPROC	put_2ch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_step
;
; After a T or P step (without R), display only the instruction at CS:IP;
; otherwise, display the registers, too (falling into show_regs).
;
; Inputs:
;	trace_mode
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	monitor
;
DEFPROC	show_step
	test	[trace_mode],TRACE_BRIEF
	jnz	sr9
ENDPROC	show_step			; fall into show_regs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_regs
;
; Display the saved registers and flags, followed by the instruction at CS:IP.
; In real mode before an 80386, they're in the same format as DEBUG, with a
; line for the MSW, GDTR, and IDTR if CPU is the 80386 driver; otherwise,
; they're in the PCjs Debugger's format, with the flags as 0 or 1 (and no CS
; or IP in real mode, which the instruction shows), and on an 80386, the
; 32-bit registers, FS, and GS; in protected mode, each segment register has
; its [base,limit], followed by the system registers.
;
; Inputs:
;	regs (and xregs), and sys_regs
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	cmd_r, show_step (via sr9, also falls into it)
;
DEFPROC	show_regs
	mov	si,offset REG_TABLE
	call	chk_386			; an 80386?
	jnc	sr3			; yes
	test	[ip_mode],ADDR_SEL	; protected mode?
	jnz	sr3			; yes
sr1:	cmp	si,offset SEG_TABLE	; start of the second line?
	jne	sr2			; no
	call	newline
sr2:	call	put_regval
	cmp	si,offset SEG_386
	jb	sr1
	call	show_flags
	call	newline
	test	[cpu_mode],CPU_DUAL	; is CPU the 80386 driver?
	jz	sr9			; no
	mov	si,offset SYS_MS+1
	call	put_string		; "MS="
	mov	ax,sys_regs[16]
	call	hex_word
	mov	si,offset SYS_GD
	call	put_string		; " GD="
	mov	bx,offset sys_regs
	call	put_dtr
	call	put_string		; " ID="
	mov	bx,offset sys_regs+6
	call	put_dtr
sr8:	call	newline
sr9:	call	ip_mem
	jmp	dis_line
;
; The PCjs Debugger's format starts with the general registers (four per
; line on an 80386), and then in real mode (or V86 mode), SS, DS, ES, FS,
; and GS, followed by the flags.
;
sr3:	call	put_regval
	cmp	si,offset REG_TABLE+4*3	; after DX?
	jne	sr3a			; no
	call	chk_386			; an 80386?
	jc	sr3a			; no
	call	newline
sr3a:	cmp	si,offset SEG_TABLE
	jb	sr3
	call	newline
	mov	si,offset SEG_386
	test	[ip_mode],ADDR_SEL	; protected mode?
	jnz	sr5			; yes
sr4:	call	put_regval
	cmp	si,offset SEG_386+3*3	; CS's entry?
	jne	sr4a			; no
	add	si,3			; (skip it)
sr4a:	cmp	si,offset FLAG_NAMES
	jb	sr4
	mov	si,offset SYS_MS+6	; "PS="
	jmp	sr7
;
; In protected mode, they're SS, DS, and ES, and then CS (and FS and GS),
; followed by the LDTR, GDTR, IDTR, TR, and A20, and then CR0, CR2, and CR3
; on an 80386 (or else the MSW), and the flags.
;
sr5:	call	put_regval		; SS, DS, and ES
	cmp	si,offset SEG_386+3*3	; CS's entry?
	jb	sr5
	call	newline
	call	put_regval		; CS
	call	chk_386			; an 80386?
	jc	sr5a			; no
	call	put_regval		; FS
	call	put_regval		; GS
sr5a:	call	newline
	mov	si,offset SYS_NAMES
	call	put_string		; "LD="
	mov	ax,sys_regs[18]
	push	ax
	call	hex_word
	pop	ax
	call	put_desc
	call	put_string		; " GD="
	mov	bx,offset sys_regs
	call	put_dtr
	call	put_string		; " ID="
	mov	bx,offset sys_regs+6
	call	put_dtr
	call	put_string		; " TR="
	mov	ax,sys_regs[20]
	call	hex_word
	call	put_string		; " A20=ON "
	call	newline
	call	chk_386			; an 80386?
	jc	sr6			; no
	call	put_string		; "CR0="
	db	0Fh,20h,0C0h		; MOV EAX,CR0
	call	hex_eax
	call	put_string		; " CR2="
	db	0Fh,20h,0D0h		; MOV EAX,CR2
	call	hex_eax
	call	put_string		; " CR3="
	db	0Fh,20h,0D8h		; MOV EAX,CR3
	call	hex_eax
	add	si,5			; (past " MS=")
	jmp	short sr7
sr6:	mov	si,offset SYS_MS+1
	call	put_string		; "MS="
	mov	ax,sys_regs[16]
	call	hex_word
sr7:	call	put_string		; " PS="
	call	chk_386			; an 80386?
	jc	sr7a			; no
	mov	ax,regs[X_REGS+VR_EFL+2]
	call	hex_word		; (bits 31-16)
sr7a:	mov	ax,regs[R_FL]
	mov	dx,ax
	call	hex_word
	call	space
	mov	cl,4
	shl	dx,cl			; DX = flags, with OF in bit 15
	mov	bx,PM_FLAG_MASK SHL 4	; BX = flags to display, likewise
spf1:	shl	bx,1			; display the next flag?
	jnc	spf3			; no
	lodsb
	call	put_char		; its letter
	mov	al,'0'
	test	dh,80h			; is it set?
	jz	spf2			; no
	inc	ax
spf2:	call	put_char		; and 0 or 1
	test	bx,bx			; any more?
	jz	spf9			; no
	call	space
spf3:	shl	dx,1
	jmp	spf1
spf9:	jmp	sr8
ENDPROC	show_regs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_386
;
; Returns carry clear on an 80386 (see set_cpu).
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear on an 80386, set otherwise
;
; Modifies:
;	None
;
; Called by:
;	find_ereg, hex_addr, io_port, monitor, put_desc, put_regval, resume,
;	show_regs
;
DEFPROC	chk_386
	cmp	[cpu_flags],CPUTYPE_80386 SHL 6
	ret
ENDPROC	chk_386

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hex_eax
;
; Displays EAX (8 hex digits).
;
; Inputs:
;	EAX = value
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	cmd_i, show_regs
;
DEFPROC	hex_eax
	db	66h,50h			; PUSH EAX
	pop	dx
	pop	ax
	call	hex_word		; (bits 31-16)
	xchg	ax,dx
	jmp	hex_word
ENDPROC	hex_eax

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_regval
;
; Display the register whose name (2 characters) and offset in regs are at
; SI as NAME=VALUE (on an 80386, a general register's 32-bit register, eg,
; EAX), followed in protected mode by a segment register's [base,limit], and
; then a space.
;
; Inputs:
;	SI -> register's name and offset (eg, in REG_TABLE)
;
; Outputs:
;	SI -> next register
;
; Modifies:
;	AX, BX, CX, DX, SI (advanced to the next register), DI
;
; Called by:
;	show_regs
;
DEFPROC	put_regval
	lodsw
	xchg	dx,ax			; DX = its name
	lodsb
	cbw
	xchg	bx,ax			; BX = its offset in regs
	sub	di,di			; DI = its upper half's (none)
	cmp	si,offset SEG_TABLE	; a general register?
	ja	pv1			; no
	call	chk_386			; on an 80386?
	jc	pv1			; no
	mov	al,'E'
	call	put_char
	mov	di,bx
	shr	di,1
	mov	al,HI_TAB[di]
	cbw
	xchg	di,ax			; DI = its upper half's (see X_REGS)
pv1:	xchg	ax,dx
	call	put_2ch
	mov	al,'='
	call	put_char
	test	di,di			; an upper half?
	jz	pv2			; no
	mov	ax,regs[di]
	call	hex_word
pv2:	mov	ax,regs[bx]
	call	hex_word
	cmp	si,offset SEG_TABLE	; a segment register (or IP)?
	jbe	pv9			; no
	test	[ip_mode],ADDR_SEL	; protected mode (with no IP)?
	jz	pv9			; no
	mov	ax,regs[bx]		; (hex_word changed AX)
	call	put_desc
pv9:	jmp	space
ENDPROC	put_regval

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_dtr
;
; Display [base,limit] for the GDTR or IDTR at BX, with a 24-bit base before
; an 80386 (see put_desc).
;
; Inputs:
;	BX -> GDTR or IDTR (as SGDT or SIDT stores it)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	show_regs
;
DEFPROC	put_dtr
	mov	ax,[bx]			; AX = limit
	mov	cx,[bx+2]
	mov	dx,[bx+4]		; DX:CX = base
	jmp	short put_bl
ENDPROC	put_dtr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_desc
;
; Display [base,limit] for the selector in AX (see CPU_SEGINFO; nothing is
; displayed if it isn't valid), with a 24-bit base before an 80386.  Its
; put_bl entry displays DX:CX and AX as [base,limit] (see put_dtr).
;
; Inputs:
;	AX = selector (or for put_bl, DX:CX = base and AX = limit)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	put_dtr (via put_bl), put_regval, show_regs
;
DEFPROC	put_desc
	xchg	bx,ax
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL OR ADDR_LIN
	call	cpu_call		; DX:CX = base, AX = limit
	jc	pd9
	DEFLBL	put_bl,near
	push	ax
	mov	al,'['
	call	put_char
	call	chk_386			; an 80386?
	jc	pd8			; no
	mov	al,dh
	call	hex_byte		; (bits 31-24)
pd8:	mov	al,dl
	call	hex_byte
	mov	ax,cx
	call	hex_word
	mov	al,','
	call	put_char
	pop	ax
	call	hex_word
	mov	al,']'
	jmp	put_char
pd9:	ret
ENDPROC	put_desc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_prompt
;
; Display the prompt, which is the current session's number (see get_sess),
; in hex, as DL lists it, bracketed by the CPU's mode, as COMMAND's prompt
; brackets it: '<' and '>' in real mode, '[' and ']' in protected mode, or
; '(' and ')' in V86 mode.  In program mode, com_main sets prog_chars from our
; PSP's PSP_MODE, since cpu_mode can't tell at ring 3 (or in a V86 machine);
; a driver uses ip_mode (see get_v86).
;
; Inputs:
;	prog_chars and ip_mode
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI
;
; Called by:
;	cmd_r, monitor
;
DEFPROC	put_prompt
	mov	ax,[prog_chars]		; AL = left, AH = right
	test	al,al			; program mode?
	jnz	pp1			; yes
	mov	ax,('>' SHL 8) OR '<'
	cmp	[ip_mode],ADDR_SEL	; real mode?
	jb	pp1			; yes
	mov	ax,(']' SHL 8) OR '['
	test	[ip_mode],ADDR_V86	; protected mode (or a flat machine)?
	jz	pp1			; yes
	mov	ax,(')' SHL 8) OR '('	; V86 mode
pp1:	push	ax
	call	put_char
	call	get_sess		; AL = session # (or 0 if none)
	test	al,al
	jz	pp8
	cmp	al,10h			; one hex digit?
	jb	pp2			; yes
	call	hex_byte
	jmp	short pp8
pp2:	call	hex_digit
pp8:	pop	ax
	mov	al,ah
	jmp	put_char
ENDPROC	put_prompt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; show_flags
;
; Displays the flags in FLAG_MASK as DEBUG does (eg, NV UP EI PL), with
; their names from FLAG_NAMES.
;
; Inputs:
;	regs (FLAGS)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	cmd_r, show_regs
;
DEFPROC	show_flags
	mov	si,offset FLAG_NAMES
	mov	dx,regs[R_FL]
	mov	cl,4
	shl	dx,cl			; DX = flags, with OF in bit 15
	mov	bx,FLAG_MASK SHL 4	; BX = flags to display, likewise
sf1:	shl	bx,1			; display the next flag?
	jnc	sf3			; no
	lodsw
	xchg	cx,ax			; CX = name if clear
	lodsw				; AX = name if set
	test	dh,80h			; is the flag set?
	jnz	sf2			; yes
	xchg	cx,ax
sf2:	call	put_2ch
	call	space
sf3:	shl	dx,1
	test	bx,bx
	jnz	sf1
	ret
ENDPROC	show_flags

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fetch_word (see fetch, in dbgdis.asm)
;
; Reads the word at mem_seg:DI (see peek_w), and advances DI past it.
;
; Inputs:
;	mem_seg:DI -> next instruction word
;
; Outputs:
;	AX = next instruction word; DI advanced
;
; Modifies:
;	AX, DI (and mem_seg, if DI wraps; see mem_carry)
;
; Called by:
;	chk_fmt, ma_drvs, put_opnd
;
DEFPROC	fetch_word
	call	peek_w
	call	inc_di
	jmp	inc_di
ENDPROC	fetch_word

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; peek_w
;
; Read the word at mem_seg:DI through CPU (see mem_io).
;
; Inputs:
;	mem_seg:DI (in mem_mode)
;
; Outputs:
;	Carry clear if successful: AX = mem_val
;	Carry set if the address isn't valid: AX = FFFFh
;
; Modifies:
;	AX
;
; Called by:
;	chk_sess, cmd_p, fetch_word, get_sess, list_sess, put_fmt, set_step
;
DEFPROC	peek_w
	mov	ax,200h
	jmp	short mem_io
ENDPROC	peek_w

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; peek_b
;
; Read the byte at mem_seg:DI through CPU (see mem_io).
;
; Inputs:
;	mem_seg:DI (in mem_mode)
;
; Outputs:
;	Carry clear if successful: AL = mem_val
;	Carry set if the address isn't valid: AX = FFFFh
;
; Modifies:
;	AX
;
; Called by:
;	arm, chk_sess, dump_memory, fcb_mem, fetch, get_sess, list_sess,
;	ma_drvs, monitor, put_fmt, r3_go, set_step
;
DEFPROC	peek_b
	mov	ax,100h
	jmp	short mem_io
ENDPROC	peek_b

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; poke_b
;
; Write AL at mem_seg:DI through CPU (see mem_io), and advance DI.  Its
; inc_di entry just advances DI, and when DI wraps, mem_carry carries into
; mem_seg, if that's bits 16-31 of a linear or physical address (preserving
; the flags).
;
; Inputs:
;	AL = byte, mem_seg:DI (in mem_mode)
;
; Outputs:
;	Carry set if the address isn't valid; DI advanced
;
; Modifies:
;	AX, DI (and mem_seg, if DI wraps)
;
; Called by:
;	arm, asm_line, com_rd, disarm, dump_memory (via mem_carry),
;	fetch (via inc_di), fetch_word (via inc_di), set_step, store_list
;	(also via inc_di)
;
DEFPROC	poke_b
	mov	byte ptr [mem_val],al
	mov	ax,100h OR ADDR_WRITE
	call	mem_io
	DEFLBL	inc_di,near
	inc	di
	jnz	pk9
	DEFLBL	mem_carry,near
	pushf
	test	[mem_mode],ADDR_PHYS OR ADDR_LIN
	jz	pk8
	inc	[mem_seg]
pk8:	popf
pk9:	ret
ENDPROC	poke_b

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mem_io
;
; Reads (or writes) AH bytes (1, 2, or 4) of mem_val at mem_seg:DI, through CPU
; (see CPU_RWMEM), which checks the address.
;
; Inputs:
;	AH = 1, 2, or 4, AL = 0 (read) or ADDR_WRITE, mem_seg:DI (in
;	mem_mode)
;
; Outputs:
;	Carry clear if successful: AX = mem_val
;	Carry set if the address isn't valid: AX = FFFFh
;
; Modifies:
;	AX
;
; Called by:
;	cmd_e, dump_memory, peek_b, peek_w, poke_b, store_list
;
DEFPROC	mem_io
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	es
	mov	cl,ah
	mov	ch,0			; CX = length
	or	al,[mem_mode]		; AL = ADDR_* flags
	mov	si,di
	mov	bx,[mem_seg]		; BX:SI -> memory
	push	ds
	pop	es
	mov	di,offset mem_val	; ES:DI -> mem_val
	mov	ah,CPU_RWMEM
	call	cpu_call
	mov	ax,[mem_val]
	jnc	mi9
	mov	ax,-1
mi9:	pop	es
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	mem_io

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cpu_call
;
; Every CPU call goes through here, so that program mode at ring 3, where
; CPU can't be called, can make this a JMP to r3_cpu instead (see com_main).
; Since a near CALL is relative, com_sels and com_free can use it, too, from
; CS before (or after) it's rebased.
;
; Inputs:
;	AH = CPU function (and its other inputs; see cpu.inc)
;
; Outputs:
;	As the function returns them
;
; Modifies:
;	What the function modifies
;
; Called by:
;	com_free, COM_JMPS (at ring 3, com_main makes it a JMP to r3_cpu),
;	com_sels, dbgdev_init, dt_line, dump_blocks,
;	dump_tbl, get_v86, lin_addr, list_sess, mem_io, monitor, parse_addr,
;	put_desc, resume, sel_lin, set_cpu
;
DEFPROC	cpu_call
	call	far ptr DDINT_CPU
	ret
ENDPROC	cpu_call

CODE	ends

	end
