;
; BASIC-DOS 80286/80386 Processor (CPU) Driver: Interrupts and Exceptions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; CPU's protected-mode interrupt and exception handling (its IDT's stubs, the
; ROM reflection of hardware and software interrupts, the vectors that drivers
; install, and the fatal exception report), which is linked after 386vio.asm
; and before 386v86.asm, so that CPU always keeps it (see cpu_len).
;
	BIOSAPI equ 1
	BIOSKEY equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	386dev.inc

FL_RESULTS	equ	FL_CARRY OR FL_ZERO OR FL_SIGN OR FL_OVFL

DEV	group	CODE

CODE	segment para public 'CODE'

	EXTNEAR	<v86_syspf,pm_ptr,vio_fault>

	.286p

        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pic_init
;
; Initializes the master PIC with a new vector base, keeping its mask.
;
; Inputs:
;	AH = vector base
;
; Outputs:
;	None
;
; Modifies:
;	AL
;
; Called by:
;	pm_pmode
;
DEFPROC	pic_init
	in	al,21h
	push	ax			; save the mask (ICW1 clears it)
	mov	al,11h			; ICW1: edge-triggered, cascade, ICW4
	out	20h,al
	mov	al,ah
	out	21h,al			; ICW2: vector base
	mov	al,04h
	out	21h,al			; ICW3: slave on IRQ 2
	mov	al,01h
	out	21h,al			; ICW4: 8086 mode
	pop	ax
	out	21h,al			; restore the mask
	ret
ENDPROC	pic_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; Protected-mode interrupts
;
; The IDT's default gates (see idt_default) send exceptions to exc_stubs,
; hardware interrupts (at 70h-7Fh, since the master PIC moves from 08h to 78h)
; to irq_stubs, and software interrupts to sw_int, which "reflect" each one to
; its real-mode vector's handler, if that's in the ROM, whose segments are
; identity code selectors (eg, F000h), at ring 0.  A driver's handler, which
; pm_setvec puts in the vector's gate, is called directly.
;
; Exception stubs for vectors 00h-0Fh (the IDT sends 03h-04h to sw_int
; instead); each one loads AL with its vector.
;
	DEFLBL	exc_stubs,near
	IRP	v,<0,1,2,3,4,5,6,7,8,9,0Ah,0Bh,0Ch,0Dh,0Eh,0Fh>
	pusha
	mov	al,v
	jmp	short exc_common
	ENDM

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; exc_common
;
; Vector 05h is also the BIOS's print screen interrupt, and 08h-0Fh are also
; IRQ 0-7 vectors in real mode, so if the frame (taken as having no error
; code) returns to ring 0 just past an INT for this vector (eg, the BIOS's
; IRQ 9 handler does INT 0Ah), we treat it as a software interrupt (see
; sw_int).  A general protection fault with a zero error code in the ROM,
; while DS (or ES) holds a null selector (0-3), is retried with a selector for
; that segment (see SEL_LOW), because the BIOS loads DS with 0 to address the
; vectors (or with 1: an Award BIOS gets vector 1Eh from 0001:0068h).  A
; ROM's MOV of a segment with no selector into DS or ES is emulated (see ex4);
; any other exception is fatal.
;
; Inputs:
;	AL = vector
;	PUSHA frame on the stack, followed by the error code (if any)
;
; Outputs:
;	None (it returns from the exception, or calls cpu_fatal)
;
; Modifies:
;	None (except DS or ES, for a fault that's retried or emulated)
;
; Called by:
;	exc_stubs
;
DEFPROC	exc_common
	mov	bp,sp
	mov	ah,al			; AH = vector
	mov	cx,[bp+18]		; CX = CS (if there's no error code)
;
; Only ring 0 can issue an INT that comes here (gate 00h is DPL 3, but DOS
; takes that vector before any ring 3 code runs), so a nonzero RPL means an
; exception (eg, BOUND, even after an instruction that ends in CD 05).
;
	test	cl,3			; is it a ring 0 CS?
	jnz	ex1			; no
	verr	cx			; is it readable?
	jnz	ex1			; no
	lsl	dx,cx			; DX = its limit
	mov	si,[bp+16]		; SI = IP (if there's no error code)
	cmp	si,2
	jb	ex1
	dec	si
	cmp	si,dx			; is SI within the limit?
	ja	ex1			; no
	push	ds
	mov	ds,cx
	mov	al,OP_INT
	cmp	[si-1],ax		; is there an INT for this vector?
	pop	ds
	jne	ex1			; no
	popa
	jmp	sw_int			; yes
ex1:	lea	si,[bp+16]		; SS:SI -> IP and CS
	sub	bx,bx			; BX = error code (if none)
	mov	cl,ah
	mov	dx,1
	shl	dx,cl
	test	dx,7D00h		; error code? (08h and 0Ah-0Eh)
	jz	ex8			; no
	mov	bx,ss:[si]		; BX = error code
	inc	si
	inc	si			; SS:SI -> IP and CS
;
; A page fault (which only an 80386 has) in a V86 machine's window is how
; its memory gets its pages (see v86_syspf), and then the instruction runs
; again; any other one is fatal.
;
	cmp	ah,INT_PF		; a page fault?
	jne	ex1a			; no
	call	v86_syspf		; did the page get its memory?
	jnc	ex3			; yes
ex1a:	cmp	ah,0Dh			; general protection fault
	jne	ex8
	test	bx,bx			; with a zero error code
	jnz	ex4			; no
;
; Ring 2 or 3 code whose session can have the video ports, but doesn't yet,
; gets them, and the instruction runs again.
;
	mov	dx,ss:[si+2]
	and	dl,3			; from ring 2 or 3?
	jz	ex1b			; no
	call	vio_fault		; did it get the ports?
	jnc	ex3			; yes
ex1b:	cmp	word ptr ss:[si+2],SEL_ROM	; in the ROM?
	jb	ex8			; no
	mov	dx,ds
	cmp	dx,4			; is DS a null selector?
	jae	ex2			; no
	shl	dx,3
	add	dx,SEL_LOW		; DX = selector for segment 0-3
ex1c:	mov	ds,dx
	jmp	short ex3
ex2:	mov	dx,es
	cmp	dx,4			; is ES a null selector?
	jae	ex8			; no
	shl	dx,3
	add	dx,SEL_LOW
ex2a:	mov	es,dx
ex3:	popa
	add	sp,2			; discard the error code
	iret
ex8:	cmp	ah,INT_DB		; a debug exception?
	je	ex9			; yes
ex8b:	mov	cx,bx			; CX = error code
	mov	al,0
	call	to_fault		; (unless there's a fault handler)
	jmp	cpu_fatal
;
; ROM code that loads DS or ES with a segment that has no selector (eg, the
; Compaq DeskPro 386 BIOS's format function, which reads from segment 1000h)
; gets a general protection fault whose error code is that selector.  If the
; instruction is a MOV from a register, we load SEL_RMSEG, with that segment's
; base, instead, and skip the instruction.
;
ex4:	cmp	word ptr ss:[si+2],SEL_ROM	; in the ROM?
	jb	ex8b		; no
	push	ds
	lds	di,ss:[si]		; DS:DI -> the instruction
	mov	cx,[di]			; CL = opcode, CH = ModR/M byte
	pop	ds
	cmp	cl,8Eh			; MOV to a segment register?
	jne	ex8b		; no
	mov	al,ch
	and	al,0F8h			; AL = its mod and reg fields
	cmp	al,0C0h			; ES from a register?
	je	ex4a			; yes
	cmp	al,0D8h			; DS from a register?
	jne	ex8b		; no
ex4a:	mov	al,ch
	not	al
	and	ax,7			; AX = 7 - register #
	add	ax,ax
	xchg	di,ax			; DI = its offset in the frame
	mov	ax,[bp+di]
	mov	dx,ax
	shl	ax,4
	shr	dx,12			; DX:AX = the segment's address
	push	ds
	mov	bx,SEL_SYS
	mov	ds,bx
	mov	bl,SEL_RMSEG		; BX = SEL_RMSEG (BH is still zero)
	call	pm_ptr
	pop	ds
	inc	word ptr ss:[si]
	inc	word ptr ss:[si]	; skip the instruction
	mov	dx,bx
	cmp	ch,0D8h			; DS?
	jae	ex1c			; yes
	jmp	short ex2a
;
; A debug exception that one of an 80386's hardware breakpoints caused (DR6
; has one of B0-B3, and not BS, a single-step trap; see CPU_DEBUG) and that
; no debugger took is ignored: eg, the kernel wrote the memory that a ring 3
; debugger is watching, whose handler gets only its own session's exceptions
; (see r3_reflect).  Since no debugger took it, none is left to disable the
; breakpoints either, and one on execution is a fault, which would recur
; forever, so DR7 is cleared, too.  EAX's upper half is the interrupted
; code's.
;
ex9:	push	ds
	mov	dx,SEL_SYS
	mov	ds,dx
	cmp	ds:[SYS_VARS].SV_FLAGS,CPUTYPE_80386 SHL 6
	pop	ds
	jb	ex9b			; (CPUF_HWTYPE is below an 80386's)
	db	66h,50h			; PUSH EAX
	db	0Fh,21h,0F0h		; MOV EAX,DR6
	mov	dx,ax
	and	dx,400Fh		; DX = BS and B0-B3
	dec	dx
	cmp	dx,0Fh			; any of B0-B3, without BS?
	jae	ex9a			; no
	and	al,0F0h
	db	0Fh,23h,0F0h		; MOV DR6,EAX (with B0-B3 clear)
	db	66h,33h,0C0h		; XOR EAX,EAX
	db	0Fh,23h,0F8h		; MOV DR7,EAX
	db	66h,58h			; POP EAX
	popa
	iret
ex9a:	db	66h,58h			; POP EAX
ex9b:	jmp	ex8b
ENDPROC	exc_common
;
; Hardware interrupt stubs for vectors 70h-7Fh; each one makes room for a far
; address and loads AL with its IRQ's real-mode vector.
;
	DEFLBL	irq_stubs,near
	IRP	v,<70h,71h,72h,73h,74h,75h,76h,77h,8,9,0Ah,0Bh,0Ch,0Dh,0Eh,0Fh>
	push	ax
	push	ax
	pusha
	mov	al,v
	jmp	short irq_common
	ENDM

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; irq_common
;
; Reflects a hardware interrupt (from a default gate) to its real-mode
; vector's handler, if that's in the ROM, by "returning" to it with the
; interrupt's own frame on the stack, so that it returns directly to the
; interrupted code; otherwise, we just end the interrupt.
;
; The keyboard's interrupts all come here (VKD chains to our gate; see
; get_vec), because the ROM would restart the machine for CTRL-ALT-DEL, which
; its code can't do in protected mode, so we do that instead.  It only gets
; that far when VKD hasn't already given it to DOS (and cleared CTL_SHIFT), ie,
; when no console has the keyboard, or DOS isn't running yet (or never will,
; if no SHELL could be loaded).
;
; Inputs:
;	AL = real-mode vector
;	PUSHA frame on the stack, followed by room for a far address
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	irq_stubs
;
DEFPROC	irq_common
	mov	bp,sp
	cmp	al,INT_HW_KBD		; a keyboard interrupt?
	jne	ic2			; no
	push	ds
	push	SEL_BIOS
	pop	ds
	ASSUME	DS:BIOS
	mov	ah,[KB_FLAG]
	and	ah,CTL_SHIFT OR ALT_SHIFT
	cmp	ah,CTL_SHIFT OR ALT_SHIFT	; are CTRL and ALT both down?
	jne	ic1			; no
	in	al,60h			; peek at the scan code
	cmp	al,SCAN_DEL		; CTRL-ALT-DEL?
	mov	al,INT_HW_KBD
	jne	ic1			; no
	mov	[RESET_FLAG],RESET_WARM	; restart, as utl_restart does
ic0:	in	al,64h
	test	al,02h			; is the 8042's input buffer full?
	jnz	ic0			; yes
	mov	al,0FEh			; 8042 command: pulse reset
	out	64h,al
	jmp	$
ic1:	pop	ds
	ASSUME	DS:NOTHING
ic2:
	call	rm_vector		; DX:CX = handler (if in the ROM)
	jc	ic8
	mov	[bp+16],cx
	mov	[bp+18],dx
	popa
	db	OP_RETF			; "return" to the handler
ic8:	mov	al,20h			; EOI both PICs
	out	0A0h,al
	out	20h,al
	popa
	add	sp,4
	iret
ENDPROC	irq_common

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sw_int
;
; Reflects a software interrupt (from a default gate) to its handler (see
; get_vec), getting the vector from the caller's INT instruction.  The
; handler is entered with interrupts disabled and an interrupt frame that
; returns to si_ret, which copies its result flags (CF, ZF, SF, and OF) to the
; caller's.  Callers handle any BIOS quirks with selectors (eg, INT 13h's
; buffers; see pm_rw in the FDD driver).  An interrupt with no handler is
; fatal.
;
; The stack above the PUSHA frame holds the handler's address (BP+16), its
; frame (BP+20), and the caller's frame (BP+26).
;
; Inputs:
;	The handler's inputs, and the caller's interrupt frame
;
; Outputs:
;	As the handler returns them (see si_ret)
;
; Modifies:
;	As the handler does
;
; Called by:
;	exc_common, idt_default (sets its default gates)
;
DEFPROC	sw_int
	sub	sp,10
	pusha
	mov	bp,sp
	push	ds
	lds	si,dword ptr [bp+26]	; DS:SI -> caller's next instruction
	mov	ax,[si-2]
	mov	cl,[si-1]
	pop	ds
	mov	bx,2			; BX = length of the INT
	cmp	al,OP_INT		; INT n?
	je	si1			; yes (AH = n)
	mov	ah,INT_BP
	dec	bx
	cmp	cl,OP_INT03		; INT3?
	je	si1			; yes
	mov	ah,0FFh			; no, so the vector is unknown
	dec	bx
	jmp	short si8
si1:	mov	al,ah
	call	get_vec			; DX:CX = handler
	test	dx,dx			; is there one?
	jz	si8			; no
	mov	[bp+16],cx
	mov	[bp+18],dx
	mov	word ptr [bp+20],offset DEV:si_ret
	mov	word ptr [bp+22],SEL_CPUCODE
	mov	cx,[bp+30]
	mov	[bp+24],cx		; the caller's flags
	popa
	db	OP_RETF			; "return" to the handler
si8:	sub	[bp+26],bx		; back the caller's IP up to the INT
	mov	cx,[bp+14]		; CX = caller's AX
	lea	si,[bp+26]		; SS:SI -> caller's IP and CS
	mov	al,0
	call	to_fault		; (unless there's a fault handler)
	jmp	cpu_fatal
ENDPROC	sw_int

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; si_ret
;
; A software interrupt's handler returns here (see sw_int), with the caller's
; frame on the stack.
;
; Inputs:
;	The handler's flags, and the caller's interrupt frame on the stack
;
; Outputs:
;	The caller's CF, ZF, SF, and OF set from the handler's
;
; Modifies:
;	None
;
; Called by:
;	sw_int (its handler's return address)
;
DEFPROC	si_ret
	push	bp
	mov	bp,sp
	pushf				; [bp-2] = handler's flags
	push	ax
	mov	ax,[bp-2]
	and	ax,FL_RESULTS
	and	word ptr [bp+6],NOT FL_RESULTS
	or	[bp+6],ax		; update the caller's flags
	pop	ax
	mov	sp,bp
	pop	bp
	iret
ENDPROC	si_ret

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pm_getvec (DDINT_GETVEC in protected mode)
;
; Returns a vector: its IDT gate (for vectors 08h-0Fh, the gates for IRQs
; 0-7, at 78h-7Fh), unless the gate is one of our defaults, in which case it's
; the real-mode vector, if that's in the ROM, or 0:0 if not (see get_vec).
;
; Inputs:
;	AL = vector #
;
; Outputs:
;	DX:CX = vector
;
; Modifies:
;	CX, DX
;
; Called by:
;	pm_pmode (installs it at DDINT_GETVEC)
;
DEFPROC	pm_getvec,far
	call	get_vec
	ret
ENDPROC	pm_getvec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pm_setvec (DDINT_SETVEC in protected mode)
;
; Sets a vector (see pm_getvec), returning the previous one: it replaces its
; gate's selector and offset, keeping its DPL (see idt_default): 3 for INT 0
; and the software interrupts that ring 3 code may issue (eg, INT 21h), and 0
; for everything else, which it may not.
;
; Inputs:
;	AL = vector #, DX:CX = new vector
;
; Outputs:
;	DX:CX = the previous vector
;
; Modifies:
;	CX, DX
;
; Called by:
;	pm_pmode (installs it at DDINT_SETVEC)
;
DEFPROC	pm_setvec,far
	pushf
	cli
	push	bx
	push	ds
	push	dx
	push	cx
	call	get_vec			; DX:CX = previous vector
	call	idt_gate		; DS:BX -> gate
	pop	[bx].DESC_LIMIT		; new offset
	pop	[bx].DESC_BASE		; and selector
	pop	ds
	pop	bx
	popf
	ret
ENDPROC	pm_setvec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_vec
;
; Returns a vector, as pm_getvec does, except that the keyboard's is always
; its gate (see irq_common).
;
; Inputs:
;	AL = vector #
;
; Outputs:
;	DX:CX = vector (see pm_getvec); carry set if 0:0
;
; Modifies:
;	CX, DX
;
; Called by:
;	pm_getvec, pm_setvec, sw_int
;
DEFPROC	get_vec
	push	bx
	push	ds
	call	idt_gate		; DS:BX -> gate
	mov	cx,[bx].DESC_LIMIT	; CX = offset
	mov	dx,[bx].DESC_BASE	; DX = selector
	pop	ds
	pop	bx
	cmp	dx,SEL_CPUCODE		; is it one of our default gates?
	jne	gv8			; no
	cmp	al,INT_HW_KBD		; yes, but is it the keyboard's?
	jne	rm_vector		; no
gv8:	clc
	ret
ENDPROC	get_vec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rm_vector
;
; Returns a vector's real-mode handler, if it's in the ROM.
;
; Inputs:
;	AL = vector #
;
; Outputs:
;	DX:CX = real-mode vector, if its segment is an identity code selector
;	(ie, the handler is in the ROM); otherwise, 0:0 and carry set
;
; Modifies:
;	CX, DX
;
; Called by:
;	get_vec, irq_common
;
DEFPROC	rm_vector
	push	ds
	push	bx
	mov	bx,SEL_LOW
	mov	ds,bx
	mov	bl,al
	mov	bh,0
	shl	bx,2
	mov	cx,[bx]._OFF
	mov	dx,[bx]._SEG
	pop	bx
	pop	ds
	cmp	dx,SEL_ROM		; is the handler in the ROM
	jb	rv8
	test	dx,SEL_IDSTEP - 1	; at an identity selector?
	jz	rv9			; yes (and carry is clear)
rv8:	sub	cx,cx
	sub	dx,dx
	stc
rv9:	ret
ENDPROC	rm_vector

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; idt_gate
;
; Returns the address of a vector's gate in the protected-mode IDT.
;
; Inputs:
;	AL = vector #
;
; Outputs:
;	DS:BX -> the vector's gate in the protected-mode IDT
;
; Modifies:
;	BX, DS
;
; Called by:
;	get_vec, pm_setvec
;
DEFPROC	idt_gate
	mov	bx,SEL_SYS
	mov	ds,bx
	mov	bl,al
	mov	bh,0
	cmp	bl,8			; vectors 08h-0Fh are IRQs 0-7,
	jb	ig1
	cmp	bl,10h			; whose gates are at 78h-7Fh
	jae	ig1
	add	bl,70h
ig1:	shl	bx,3
	add	bx,SYS_PIDT
	ret
ENDPROC	idt_gate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; to_fault
;
; Gives a fatal exception to the fault handler (see CPU_SETFAULT), if there
; is one, unless the exception occurred in CPU or in the handler's own code
; segment.  The stack below the faulting instruction's frame is rebuilt as the
; PUSHA frame, the handler's address, our return address (tf_ret, where a
; handler that declines the exception returns, or for cpu_fatal's offer of
; the halt, cpu_halt), the vector, and the error code, and then the
; registers are restored and we "return" to the handler.
;
; Inputs:
;	AH = vector, AL = 0 (or FAULT_HALTED, from cpu_fatal), CX = error code
;	SS:BP -> PUSHA frame (at or above SI-26)
;	SS:SI -> IP, CS, and FLAGS of the faulting instruction
;	DS and ES as they were
;
; Outputs:
;	Returns only if there's no handler (or it can't be used)
;
; Modifies:
;	BX, DX, DI
;
; Called by:
;	cpu_fatal, exc_common, sw_int
;
DEFPROC	to_fault
	push	ds
	mov	dx,SEL_SYS
	mov	ds,dx
	mov	dx,ds:[SYS_VARS].SV_FAULT._SEG
	pop	ds
	test	dx,dx			; is there a handler?
	jz	tf9			; no
	mov	bx,ss:[si+2]		; BX = faulting CS
	cmp	bx,dx			; is it the handler's?
	je	tf9			; yes
	cmp	bx,SEL_CPUCODE		; or ours?
	je	tf9			; yes
	lea	bx,[si-28]		; BX -> new PUSHA frame (< BP)
	sub	di,di
tf1:	mov	dx,[bp+di]
	mov	ss:[bx+di],dx
	inc	di
	inc	di
	cmp	di,16
	jb	tf1
	mov	sp,bx
	mov	ss:[si-2],cx		; error code
	xchg	al,ah
	mov	ss:[si-4],ax		; vector (and FAULT_HALTED, if set)
	mov	dx,offset DEV:tf_ret
	test	ah,ah			; is it cpu_fatal's offer?
	jz	tf2			; no
	mov	dx,offset DEV:cpu_halt
tf2:	mov	ss:[si-8],dx
	mov	ss:[si-6],cs		; our return address
	push	ds
	mov	dx,SEL_SYS
	mov	ds,dx
	mov	dx,ds:[SYS_VARS].SV_FAULT._OFF
	mov	ss:[si-12],dx
	mov	dx,ds:[SYS_VARS].SV_FAULT._SEG
	mov	ss:[si-10],dx
	pop	ds
	popa
	db	OP_RETF			; "return" to the handler
tf9:	ret
;
; A handler that declines the exception returns here, with the registers as
; they were, and SS:SP -> the vector, the error code, and the faulting
; instruction's frame.
;
	DEFLBL	tf_ret,near
	pusha				; (for cpu_fatal's offer)
	mov	bp,sp
	mov	ah,[bp+16]		; AH = vector
	mov	cx,[bp+18]		; CX = error code
	lea	si,[bp+20]		; SS:SI -> IP, CS, and FLAGS
ENDPROC	to_fault			; fall into cpu_fatal

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cpu_fatal
;
; Reports an exception (or an interrupt that has no handler) with the BIOS,
; as "CPU fault vv (EC=xxxx) at cccc:iiii", where EC is the error code,
; followed by "System halted", and then offers the halt to the fault handler
; (see to_fault), with FAULT_HALTED in the vector's high byte, so that a
; debugger can keep control; if the handler declines it (or there's none, or
; it can't be used), we stop the machine for good, at the cpu_halt entry
; (where a handler that declines it returns).
;
; Inputs:
;	AH = vector (0FFh for an unknown software interrupt)
;	CX = error code (or the caller's AX, for a software interrupt)
;	SS:BP -> PUSHA frame (see to_fault)
;	SS:SI -> IP, CS, and FLAGS
;	DS and ES as they were
;
; Outputs:
;	None (it never returns)
;
; Modifies:
;	None (it never returns)
;
; Called by:
;	exc_common, sw_int, to_fault (falls into it, and makes cpu_halt a
;	handler's return address)
;
DEFPROC	cpu_fatal
	push	si
	push	bp
	push	word ptr ss:[si]	; IP
	push	word ptr ss:[si+2]	; CS
	push	cx
	push	ax			; AH = vector
	mov	bp,sp			; BP -> vector, error code, CS, and IP
	mov	si,offset DEV:fatal_fields
	sub	di,di
cft1:	lods	byte ptr cs:[si]
	cmp	al,4			; a field's # of digits (or the end)?
	ja	cft2			; no, a character
	cbw
	xchg	cx,ax			; CX = # of digits
	jcxz	cft8			; the end
	mov	ax,[bp+di]
	call	pr_hex
	inc	di
	inc	di
	jmp	cft1
cft2:	call	pr_char
	jmp	cft1
cft8:	pop	ax			; AH = vector
	pop	cx			; CX = error code
	add	sp,4
	pop	bp
	pop	si
	mov	al,FAULT_HALTED
	call	to_fault		; (unless there's a fault handler)
	DEFLBL	cpu_halt,near
	HALT_FATAL
ENDPROC	cpu_fatal
;
; Each field is a # of digits (4, or 2 for the vector, in AH); 0 ends them.
;
	DEFLBL	fatal_fields,byte
	db	"CPU fault ",2," (EC=",4,") at ",4,":",4,13,10
	db	"System halted",13,10,0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pr_hex
;
; Prints the high CX digits of AX (in hex) with the BIOS.  Its pr_char entry
; prints the character in AL.
;
; Inputs:
;	AX = value, CX = # of digits (or for pr_char, AL = character)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	cpu_fatal (also via pr_char)
;
DEFPROC	pr_hex
ph1:	rol	ax,4
	push	ax
	and	al,0Fh
	add	al,90h			; convert the low nibble to hex
	daa
	adc	al,40h
	daa
	call	pr_char
	pop	ax
	loop	ph1
	ret
	DEFLBL	pr_char,near
	mov	ah,VIDEO_TTYOUT
	mov	bh,0
	int	INT_VIDEO
	ret
ENDPROC	pr_hex

	ASSERT	<offset exc_common - offset exc_stubs>,EQ,<16 * 5>
	ASSERT	<offset irq_common - offset irq_stubs>,EQ,<16 * 7>
CODE	ends

	end
