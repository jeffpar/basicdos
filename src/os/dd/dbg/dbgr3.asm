;
; BASIC-DOS Loadable Serial Debugger (Program Mode at Ring 3)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This is the part of DEBUG.COM that only a program at ring 3 needs, where
; CPU can't be called: r3_cpu and its helpers stand in for it (see cpu_call),
; and r3_go for cg1.  It's also where a 32-bit (LE) program that we loaded is
; debugged from: its code runs in a flat machine (see v86.inc), which DOS
; runs for it from 16-bit code in its PSP's block (le_host), so we stop in
; that code, and present the machine instead, as the driver does for one
; that CPU stops (see get_v86): r3_cpu gives the monitor the machine's
; registers from the block (see le_regs), and its memory through one of the
; machine's selectors (see le_rwmem).
;
; LINK puts this module last, after dbginit.asm, so it ends with the
; program's COMDATA, which the heap follows.
;
	DOSFUNC equ 1
	DOSPSP equ 1
	DOSNE equ 1
	include	macros.inc
	include	dosapi.inc
	include	cpu.inc
	include	v86.inc
	include	leload.inc
	include	sym.inc
	include	debug.inc

CODE	segment word public 'CODE'

	EXTNEAR	<arm,chk_over,ip_mem,peek_b,put_bp,resume,step,sym_place>
	EXTBYTE	<bp_tab,sym_parm,why>
	EXTWORD	<dos_seg,mem_seg>
	EXTLONG	<epb_ip,frame_ptr>
	EXTABS	<BP_GO,BP_SET>

	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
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
; While a 32-bit program is loaded (le_psp), its flat machine's linear
; addresses can be used as well: we have no physical addresses, so a linear
; address stands in for its own (CPU_SEGINFO, which also knows that the
; machine's code and data selectors have a base of zero), and CPU_RWMEM
; takes either as a linear address (see le_rwmem).  DOS can't check those
; addresses, though (see DOS_UTL_MAPSEG), so CPU_DEBUG fails, and there are
; no hardware breakpoints meanwhile.  CPU_SYSREGS still fails, too, but first
; stores what makes get_v86 see a stop in the program's 16-bit code (which
; is all le_host's) as a stop in the machine: the frame's own IP, with the
; program's CS, as the address that a machine's stops return to.  CPU_V86
; then gives it the machine's registers (see le_regs).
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
	jne	rc0b
	test	al,ADDR_PHYS OR ADDR_LIN	; a linear address?
	jnz	rc0c			; yes
	jmp	r3_rwmem
rc0c:	jmp	le_rwmem
rc0b:	cmp	ah,CPU_DEBUG
	jne	rc0a
	cmp	[le_psp],1		; is there a flat machine?
	cmc
	jc	rc0d			; yes
	push	cx
	push	di
	mov	di,cx			; DX:DI = value
	xchg	cx,ax			; CL = debug register #
	DOSUTIL	MAPSEG,7
	pop	di
	pop	cx
rc0d:	ret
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
	jne	rc2
	test	al,ADDR_RIGHTS		; (we can't tell)
	jnz	rc8
	test	al,ADDR_PHYS OR ADDR_LIN	; a linear address?
	jz	rc1a			; no
	mov	cx,[le_psp]
	stc
	jcxz	rc9			; (there's no flat machine)
	mov	dx,bx
	test	al,ADDR_SEL		; or the base of a selector, as one?
	jz	rc1d			; no
;
; A flat machine's code and data selectors have the only bases that we know.
;
	push	es
	mov	es,cx
	mov	ax,es:[LED_MACH]
	pop	es
	or	dl,3
	add	ax,LE_MCODE
	cmp	ax,dx			; its code selector?
	je	rc1c			; yes
	add	ax,LE_MDATA - LE_MCODE
	cmp	ax,dx			; its data selector?
	jne	rc8			; no
rc1c:	sub	dx,dx
rc1d:	sub	cx,cx			; DX:CX = the address (carry is clear)
	mov	ax,-1
	ret
rc1a:	mov	dx,bx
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
rc2:	cmp	[le_psp],0		; is there a flat machine?
	je	rc8			; no
	cmp	ah,CPU_V86
	je	le_regs
	cmp	ah,CPU_SYSREGS
	jne	rc8
	mov	ax,[epb_ip]._SEG
	mov	[di+14],ax		; (see get_v86)
	les	bx,[frame_ptr]
	mov	ax,es:[bx-6]		; AX = the frame's IP
	mov	[di+12],ax
	DEFLBL	rc8,near
	stc
	ret
ENDPROC	r3_cpu

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; le_regs
;
; CPU_V86's AL = 2 and 3 for a 32-bit program that we loaded: its flat
; machine's registers are in its PSP's block (LED_REGS), where le_host runs
; the machine with them (and where load_le stored its first ones, so they're
; there before the program starts, too).  The copy that we return has the CS
; and SS that the machine always runs with, and makes a single-step trap
; one, since le_host sends us that as an INT 3 (with VR_VEC = 01h), too.
; The copy that we store has a VR_VEC of zero, which tells le_host that the
; machine should run again, and we set LED_DBG (to any nonzero value), which
; tells it that its INT 3s have a debugger at ring 3 to go to.
;
; Inputs:
;	AL = 2 (copy from the block) or 3 (copy to it)
;	ES:DI -> V86REGS (in our data)
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	r3_cpu
;
DEFPROC	le_regs
	push	di
	push	es
	mov	cx,VR_DSSEL / 2
	mov	si,LED_REGS
	cmp	al,2			; copying from the block?
	mov	es,[le_psp]
	jne	lr1			; no
	mov	ax,es:[LED_MACH]
	push	ds
	push	es
	pop	ds
	pop	es
	rep	movsw
	push	es
	pop	ds
	add	ax,LE_MCODE
	mov	word ptr [di-VR_DSSEL].VR_CS,ax
	add	ax,LE_MDATA - LE_MCODE
	mov	word ptr [di-VR_DSSEL].VR_SS,ax
	cmp	[di-VR_DSSEL].VR_VEC,1	; a single-step trap (INT 01h)?
	jne	lr9			; no
	mov	[why],1
	jmp	short lr9
lr1:	xchg	si,di			; DS:SI -> V86REGS, ES:DI -> LED_REGS
	rep	movsw
	mov	es:[LED_REGS].VR_VEC,cx
	mov	es:[LED_DBG],es
lr9:	pop	es
	pop	di
	clc
	ret
ENDPROC	le_regs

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
; le_rwmem
;
; CPU_RWMEM for a linear address in the flat machine of a 32-bit program
; that we loaded: DOS points one of the machine's two selectors at the
; address (see DOS_UTL_MAPSEG), which covers only as many of its bytes as
; are in consecutive physical pages, so we go on from there with the next
; address.  le_host points that selector somewhere else whenever it needs
; it, so it's ours while the machine is stopped.
;
; Inputs:
;	AL = ADDR_* flags (ADDR_WRITE for a write), CX = number of bytes
;	BX:SI = linear address, ES:DI -> buffer
;
; Outputs:
;	Carry set if the memory can't be accessed
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	r3_cpu
;
DEFPROC	le_rwmem
	mov	dx,[le_psp]
	cmp	dx,1			; is there a flat machine?
	jb	lw9			; no (and carry is set)
	push	bp
	push	ds
	xchg	bp,ax			; BP = flags
	mov	ds,dx
	ASSUME	DS:NOTHING
lw1:	push	bx
	push	cx
	push	si
	mov	dx,bx
	mov	cx,si			; DX:CX = linear address
	mov	bx,ds:[LED_MACH]
	mov	si,1			; (the second selector)
	DOSUTIL	MAPSEG,4		; AX = selector, CX = its limit
	pop	si
	pop	dx			; DX = number of bytes
	pop	bx
	jc	lw8
	inc	cx			; CX = how many it covers (0 if 64K)
	jz	lw2
	cmp	cx,dx			; all of them?
	jb	lw3			; no
lw2:	mov	cx,dx
lw3:	sub	dx,cx			; DX = bytes left
	add	si,cx
	adc	bx,0			; BX:SI = their linear address
	push	si
	push	ds
	test	bp,ADDR_WRITE		; a write?
	jnz	lw4			; yes
	mov	ds,ax
	sub	si,si			; DS:SI -> memory
	rep	movsb
	jmp	short lw5
lw4:	push	es
	push	es
	pop	ds
	mov	si,di			; DS:SI -> buffer
	mov	es,ax
	sub	di,di			; ES:DI -> memory
	rep	movsb
	mov	di,si
	pop	es			; ES:DI -> buffer (again)
lw5:	pop	ds
	pop	si
	mov	cx,dx
	or	cx,cx			; any more bytes (and carry is clear)?
	jnz	lw1			; yes
lw8:	pop	ds
	ASSUME	DS:CODE
	pop	bp
lw9:	ret
ENDPROC	le_rwmem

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
; it there.  A flat machine's INT n never traps here either (the machine
; exits, and the trap follows the next instruction that it runs).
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
	mov	bx,offset bp_tab
	test	byte ptr [bx+5],BP_SET	; is the temporary breakpoint free?
	jnz	rg1			; no
	mov	ax,di
	mov	bp,[mem_seg]
	call	put_bp			; (BP:AX = address, in mem_mode)
	jc	rg8
	or	bp_tab[5],BP_GO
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

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; le_sym
;
; Records where the objects of the 32-bit program that we just loaded are
; (see sym_place), as DOS tells a debugger that's a driver (see load_le):
; the LE header, the object table, and what load_le added to its addresses
; are still in the program's PSP block (see leload.inc), which they share
; with le_host's stack, so this must be done before the program runs.
;
; Inputs:
;	le_psp = the program's PSP, ES = DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	com_sym
;
DEFPROC	le_sym
	push	bp
	sub	bp,bp			; BP = the object's number
	mov	si,LE_OBJS
ls1:	mov	es,[le_psp]
	cmp	bp,es:[LE_HDR+LEH_NOBJ]	; any more objects?
	jae	ls9			; no
	inc	bp
	mov	di,offset sym_parm
	mov	[di].SP_NUM,bp
	mov	ax,es:[LED_MACH]
	add	ax,LE_MCODE		; AX = the machine's code selector
	mov	[di].SP_SEL,ax
	mov	ax,es:[si+LEO_BASE]
	mov	dx,es:[si+LEO_BASE+2]
	add	ax,es:[LEV_DELTA]
	adc	dx,es:[LEV_DELTA+2]	; DX:AX = its linear address
	mov	[di].SP_BASE.LW,ax
	mov	[di].SP_BASE.HW,dx
	mov	ax,es:[si+LEO_SIZE]
	mov	[di].SP_LEN.LW,ax
	mov	ax,es:[si+LEO_SIZE+2]
	mov	[di].SP_LEN.HW,ax
	push	si
	push	ds
	pop	es
	mov	dx,bp
	mov	cl,ADDR_LIN
	call	sym_place
	pop	si
	add	si,LEO_LEN
	jmp	ls1
ls9:	push	ds
	pop	es
	pop	bp
	ret
ENDPROC	le_sym

;
; The PSP of the 32-bit (LE) program that we loaded, or zero if we didn't
; load one (see com_sym); epb_ip then has its CS, which is le_host's.
;
	DEFWORD	le_psp,0
;
; The COMDATA tells the loader that we need only a small heap (for com_rd's
; and com_ds's sector buffer, com_line's line buffers, and the stack in
; program mode); without it, we'd get half of the available memory.  As a
; driver, everything past DS's area (see dsec_end) is discarded anyway.
;
	COMHEAP	<SEC_BYTES+2*INP_BYTES+2048>
	DEFLBL	sec_buf,byte		; (see com_inp and com_last)

CODE	ends

	end
