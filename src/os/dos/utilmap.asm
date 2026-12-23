;
; BASIC-DOS Protected-Mode Memory Mapping Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Only protected mode needs this code, so like utilpm.asm's, it follows
; dos_fault, in the part of the kernel's resident code that real mode doesn't
; keep (see set_fault, which installs these functions, and utl_segself, which
; real mode uses instead).
;
	DOSPSP equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	dos.inc
	include	dosapi.inc
	include	cpu.inc
	include	v86.inc

DOS	segment word public 'CODE'

	EXTWORD	<scb_active>
	EXTBYTE	<pmb_buf,scb_locked>
	EXTNEAR	<get_psp,le_mapseg,mem_alias,para_len,psp_owner>
	EXTNEAR	<r3_chkblk,r3_chkstk,scb_release>

	.286p

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_alias (AH = 27h)
;
; Returns the code alias of a memory block (see mem_alias), which a program
; needs to execute code that it writes into the block (eg, COMMAND.COM's code
; blocks), or with REG_AL = 1, the reverse: the block's own selector, with
; the alias's RPL, which a program needs to change code that it runs through
; the alias (eg, DEBUG.COM storing a breakpoint at ring 3, where code isn't
; writable).
;
; Inputs:
;	REG_AL = 0 for a block's code alias, or 1 for a code alias's block
;	REG_BX = block's segment (or selector), or with REG_AL = 1, its alias
;
; Outputs:
;	Carry clear if successful: REG_AX = code segment (or selector), or
;	with REG_AL = 1, the block's segment (or selector)
;	Carry set if error: REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	set_fault (puts it in UTILTBL)
;
DEFPROC	utl_alias,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	mov	ax,[bp].REG_BX
	cmp	byte ptr [bp].REG_AL,1	; a code alias's block instead?
	je	ua1			; yes
;
; A ring 3 caller's selector is in a register, so the processor hasn't checked
; it, and the only alias that CPU keeps track of (and frees) is one for a
; block's own selector; so it has to be that, for a block that the caller owns.
; Otherwise, a program could use up the descriptors that the kernel needs.
;
	test	byte ptr [bp].REG_CS,3	; a ring 3 caller?
	jz	ua0			; no
	mov	bx,-1			; (its length isn't changing)
	xchg	cx,ax			; CX = block
	call	r3_chkblk		; CX = its first selector
	jc	ua9			; (AX = error code)
	mov	ax,[bp].REG_BX
	mov	dx,ax
	and	dl,NOT 3
	cmp	cx,dx			; is it the block's own selector?
	je	ua0			; yes
	mov	ax,ERR_BADADDR
	stc
	jmp	short ua9
ua0:	call	mem_alias
	jmp	short ua9
ua1:	LOCK_SCB			; (for pmb_buf)
	push	ds
	pop	es
	mov	di,offset pmb_buf	; ES:DI -> PMB buffer
	push	ax
	call	psp_owner		; the PMB of the block at AX's base
	pop	cx			; CX = the alias
	jc	ua8			; there's none (AX = error code)
	mov	ax,[pmb_buf].PMB_SEL
	and	cl,3
	or	al,cl			; AX = its selector (with alias's RPL)
ua8:	mov	[bp].REG_AX,ax
	UNLOCK_SCB_RET
ua9:	mov	[bp].REG_AX,ax		; (carry is unchanged)
	ret
ENDPROC	utl_alias

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; utl_mapseg (AH = 28h)
;
; Returns a selector for a real-mode segment's 64K, for programs that read
; and write memory by segment (eg, BASIC's DEF SEG, PEEK, and POKE).  The
; session keeps the selector (a later call replaces it), which is read-only,
; so that programs can read low memory (eg, the BIOS data area) and the ROMs,
; but not change them; that includes video memory, which may be another
; console's, so a program writes its own console's through the selector that
; the console gives it (see IOCTL_GETMODE).
;
; With REG_AL = 1, it returns a word from physical memory instead, and neither
; uses nor replaces the session's selector, for a program that must not disturb
; the selector of another program in its session (eg, DEBUG.COM at ring 3).
;
; With REG_AL = 2, it creates a V86 machine (see v86.inc), owned by the
; current program, whose memory's first selector names it (and which also has
; a console's video memory, if REG_DX is its selector, and REG_CL names its
; frame), and with REG_AL = 3, it runs one until it exits; both need CPU_TYPE
; 3 (see CPU_V86).  REG_AL = 4 and 5 are for a flat machine (see le_mapseg;
; a V86 machine's host can use REG_AL = 4, too), and REG_AL = 6 gives part
; of a V86 machine's memory its pages (CPU_V86 with AL = 9).
;
; With REG_AL = 7, it sets one of an 80386's debug registers (see CPU_DEBUG),
; for a ring 3 debugger's hardware breakpoints (eg, DEBUG.COM's BR and BW):
; DR0-DR3 to the linear address of REG_BX:REG_SI, in a segment that the caller
; can read, or DR7 to REG_DX:REG_DI (its enable bits only), or with REG_CL =
; 6, none; either way, it returns DR6 (bits 0-15), and clears it.
;
; Inputs:
;	REG_AL = 0, REG_BX = real-mode segment
;	REG_AL = 1, REG_BX:REG_SI = physical address (below 1Mb)
;	REG_AL = 2, REG_BX = paragraphs of memory for a V86 machine, REG_DX =
;	video memory's selector (or zero), REG_CL = its frame's first page
;	(0B0h for an MDA, or 0B8h; see v86_vsel)
;	REG_AL = 3, REG_BX = V86 machine, REG_ES:REG_DI -> V86REGS
;	REG_AL = 6, REG_BX = V86 machine, REG_DX:REG_CX = address in it,
;	REG_SI:REG_DI = # of bytes
;	REG_AL = 7, REG_CL = debug register # (0-3, 6, or 7), REG_BX:REG_SI =
;	address (for 0-3), REG_DX:REG_DI = value (for 7)
;
; Outputs:
;	Carry clear if successful: REG_AX = selector (or segment), or the word
;	(or with REG_AL = 2, the machine, and REG_DX = its video memory's
;	segment, or zero, with REG_AL = 3, the V86X_* exit, and with REG_AL =
;	7, DR6)
;	Carry set if error: REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	set_fault (puts it in UTILTBL)
;
DEFPROC	utl_mapseg,DOS
	sti
	and	[bp].REG_FL,NOT FL_CARRY
	mov	bx,[bp].REG_BX		; BX = segment
	mov	al,byte ptr [bp].REG_AL
	cmp	al,1			; read a word instead?
	jbe	ums0a			; maybe
	jmp	ums4			; no, a V86 machine
ums0a:	jne	ums0			; no
	mov	ax,ERR_BADADDR
	cmp	bx,10h			; below 1Mb, as a selector would be?
	cmc
	jc	ums8			; no
	mov	si,[bp].REG_SI		; BX:SI = physical address
	push	ss
	pop	es
	lea	di,[bp].REG_AX		; ES:DI -> caller's AX
	mov	cx,2
	mov	ax,(CPU_RWMEM SHL 8) OR ADDR_PHYS
	call	far ptr DDINT_CPU
	jc	ums8
	ret
ums0:
	mov	ax,bx
	mov	cl,4
	shl	ax,cl
	mov	dx,bx
	mov	cl,12
	shr	dx,cl
	xchg	cx,ax			; DX:CX = the segment's address
	mov	al,MEMF_RDONLY OR MEMF_USER
	mov	si,1
	sub	di,di			; SI:DI = 64K
	mov	ah,CPU_MAP
	call	far ptr DDINT_CPU	; AX = new selector
	jc	ums8
	mov	bx,[scb_active]
	xchg	ax,[bx].SCB_MAPSEL	; AX = the session's previous one
	test	ax,ax			; is there one?
	jz	ums3			; no
;
; Free the previous selector, and like mem_free, make sure the caller doesn't
; get it back in ES or DS.
;
	push	bx
	xchg	bx,ax			; BX = previous selector
	cmp	[bp].REG_ES,bx
	jne	ums2
	mov	[bp].REG_ES,0
ums2:	cmp	[bp].REG_DS,bx
	jne	ums2a
	mov	[bp].REG_DS,0
ums2a:	sub	cx,cx			; CX = 0 (one selector)
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU
	pop	bx
	clc
ums3:	mov	bx,[bx].SCB_MAPSEL
ums9:	mov	[bp].REG_AX,bx		; (carry is clear)
	ret
ums8:	mov	[bp].REG_AX,ax		; (carry is set)
	ret
ums4:	cmp	al,3			; run a machine?
	je	ums6			; yes
	jb	ums5
	cmp	al,6			; give its memory its pages?
	je	ums4a			; yes
	cmp	al,7			; set a debug register?
	je	ums10			; yes
	jmp	le_mapseg		; no, a flat machine's (see leload.asm)
ums4a:	mov	cx,[bp].REG_CX
	mov	dx,[bp].REG_DX
	mov	si,[bp].REG_SI
	mov	di,[bp].REG_DI
	mov	ax,(CPU_V86 SHL 8) OR 9
	call	far ptr DDINT_CPU
	jc	ums8
	ret
ums5:	xchg	ax,bx			; AX = paragraphs
	call	para_len		; SI:DI = length
	call	get_psp			; AX = owner
	xchg	bx,ax
	mov	dx,[bp].REG_DX		; DX = video memory's selector
	mov	cx,[bp].REG_CX		; CL = its frame's first page
	mov	ax,CPU_V86 SHL 8	; AL = 0 (create)
	call	far ptr DDINT_CPU	; AX = machine, DX = video segment
	jc	ums8
	mov	[bp].REG_DX,dx
	or	al,3			; (RPL 3, as for mem_alloc)
	jmp	short ums7
ums6:	mov	dx,[bp].REG_ES
	mov	di,[bp].REG_DI
	mov	cx,size V86REGS
	call	r3_chkstk		; can we write the caller's V86REGS?
	mov	ax,ERR_BADADDR
	jc	ums8			; no
	mov	es,dx
	mov	ax,(CPU_V86 SHL 8) OR 1	; AL = 1 (run)
	call	far ptr DDINT_CPU	; AL = V86X_*
	jc	ums8
	mov	ah,0
ums7:	xchg	bx,ax
	jmp	ums9
ums10:	mov	di,[bp].REG_CX		; DI = debug register # (low byte)
	mov	cx,[bp].REG_DI
	mov	dx,[bp].REG_DX		; DX:CX = value (for DR7)
;
; Only DR7's enable bits (0-9) are a program's to set: the kernel's own use
; of the debug registers would trap with GD (bit 13) set.
;
	and	ch,03h
	mov	ax,di
	cmp	al,4			; an address, for DR0-DR3?
	jae	ums11			; no
;
; A breakpoint's address must be in a segment that ring 3 can read, so that
; a program can't watch (or learn about) any memory but its own.
;
	or	bl,3
	verr	bx			; can it?
	mov	ax,ERR_BADADDR
	stc
	jnz	ums12			; no
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL OR ADDR_LIN
	call	far ptr DDINT_CPU	; DX:CX = its base (a linear address)
	jc	ums12
	add	cx,[bp].REG_SI
	adc	dx,0
	mov	ax,di
ums11:	mov	ah,CPU_DEBUG
	call	far ptr DDINT_CPU	; AX = DR6
	jnc	ums7
ums12:	jmp	ums8
ENDPROC	utl_mapseg

DOS	ends

	end
