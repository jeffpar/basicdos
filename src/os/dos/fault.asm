;
; BASIC-DOS Protected-Mode Fault Handler
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dos.inc
	include	dosapi.inc
	include	cpu.inc

DOS	segment word public 'CODE'

	EXTNEAR	<get_psp,psp_owner,dos_abort,r3_end>
	EXTNEAR	<dos_check,dos_leave,scb_wait>
	EXTWORD	<r3_ksel,scb_active,dos_data>
	EXTBYTE	<int_level,prog_user,scb_locked>

	.286p

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_fault (see CPU_SETFAULT)
;
; In protected mode, CPU gives us any exception that it can't handle (unless
; it occurred in CPU), and a debugger passes on the ones it doesn't trap (eg,
; DEBUG.COM, unless its VT command traps the vector).  If it occurred in the
; current program's own code (including any block of code that it owns, and
; at ring 3, any code at all, such as a shared library's), we report it and
; end the program, as dos_dverr does (or for a session's last program, such
; as its shell, signal a CTRLC; see psp_term).
;
; With programs at ring 3, a protection fault in the kernel while it's working
; for a program (usually a bad pointer that the program gave it) ends the
; program the same way, after resetting whatever the kernel was doing (see
; r3_end).  That excludes a fault in a hardware interrupt, which isn't working
; for the program, and a fault while already ending the program.
;
; Otherwise, we decline it by returning, so that the debugger (if any) can stop
; for it, or CPU reports it and stops the machine (and CPU's offer of the
; halt, with FAULT_HALTED, is declined, too, since we found it fatal).
;
; Only protected mode needs this and the NE loader that follows it (see
; neload.asm), so in real mode, sysinit's tables start here (see set_fault).
;
; Its dos_fterm entry (which r3_end also uses) prints the fault and aborts
; the program, with the values to print on the stack.
;
; Inputs:
;	SS:SP -> return address, vector, error code, and the faulting
;	instruction's IP, CS, and FLAGS
;
; Outputs:
;	None (it returns only to decline the fault)
;
; Modifies:
;	None
;
; Called by:
;	r3_gp (via dos_fterm), set_fault (installs it; see CPU_SETFAULT)
;
DEFPROC	dos_fault,DOSFAR
	push	ax
	push	bx
	push	es
	mov	bx,sp
	call	get_psp			; AX = current PSP (ZF set if none)
	jnz	df0a			; (df9 is here, in reach of every jump)
df9:	pop	es
	pop	bx
	pop	ax
	ret
df0a:	mov	es,ax
	mov	ax,ss:[bx+16]		; AX = faulting CS
	cmp	cs:[r3_ksel],ax		; the kernel, with programs at ring 3?
	jne	df0c			; no
	mov	ax,ss:[bx+10]		; AX = vector (and any FAULT_HALTED)
	sub	ax,0Ah
	cmp	ax,0Eh-0Ah		; #TS, #NP, #SS, #GP, or #PF (no halt)?
	ja	df9			; no
	cmp	cs:[int_level],-1	; in a hardware interrupt?
	jne	df9			; yes
	push	bx
	mov	bx,cs:[scb_active]
	cmp	cs:[bx].SCB_SP0,0	; does it have a ring 3 program?
	je	df0b			; no (and carry is clear)
	test	cs:[bx].SCB_STATUS,SCSTAT_FAULT
	jnz	df0b			; we're already ending it
	stc
df0b:	pop	bx
	jnc	df9
	jmp	short df1
df0c:	cmp	es:[PSP_START]._SEG,ax	; is it the program's code?
	je	df1			; yes
	test	al,3			; ring 2 or 3 code (eg, a library's)?
	jnz	df1			; yes, so it's the program's, too
;
; It's also the program's own code if it's in a block that the program owns
; (eg, one of COMMAND's code blocks), which CPU finds from the selector (a
; program that shares another copy's code has it in PSP_START, although the
; other copy owns it; see load_program); the block's owner is compared with
; the program's owner ID (see psp_owner), which at ring 3 isn't its PSP.
;
	push	bx
	push	cx
	push	dx
	push	di
	sub	sp,size PMB
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> PMB buffer
	xchg	cx,ax			; CX = faulting CS
	mov	bx,-1
	mov	dx,bx			; DX = -1 (CX is a selector)
	mov	ah,CPU_QUERY
	call	far ptr DDINT_CPU	; PMB of the block at CX
	jc	df0			; there's none (AX = a nonzero error)
	push	es:[di].PMB_OWNER	; save the block's owner
	call	get_psp			; AX = current PSP
	call	psp_owner		; AX = its owner ID
	pop	cx			; CX = the block's owner
	jc	df0			; no PSP block (AX = a nonzero error)
	sub	ax,cx			; AX = 0 if the program owns the block
df0:	add	sp,size PMB
	pop	di
	pop	dx
	pop	cx
	pop	bx
	test	ax,ax			; is it the program's own code?
	jz	df1			; yes
;
; A driver that restores a program's registers outside of an interrupt (eg,
; VKD; see wait_sels) can also load a not-present LDT selector (see below).
;
	cmp	word ptr ss:[bx+10],0Bh	; #NP?
	jne	df0d			; no
	test	byte ptr ss:[bx+12],4	; for an LDT selector?
	jz	df0d			; no
	cmp	cs:[int_level],-1	; in a hardware interrupt?
	je	df1			; no
df0d:	pop	es
	pop	bx
	pop	ax
	ret
;
; A not-present LDT selector is a driver's that it took away for now (see
; SELID_WAIT), so the session waits for it (see sel_wait), unless it can't.
;
df1:	cmp	word ptr cs:[scb_locked],-1	; can the session wait?
	jne	df1a			; no (a lock or an interrupt)
	mov	ax,ss:[bx+10]		; AX = vector (and any FAULT_HALTED)
	cmp	ax,0Dh			; #GP?
	je	df1b			; yes
	cmp	ax,0Bh			; #NP?
	jne	df1a			; no
	test	byte ptr ss:[bx+12],4	; for an LDT selector?
	jz	df1a			; no
df1w:	jmp	sel_wait
;
; A video port (3C0h-3DFh) that IN or OUT used with DX is one the console
; driver may be holding for the session (see SETLDT_VIDEO), while its console
; is hidden, so it waits for that, too (sel_wait takes error code 0 to mean
; the ports).
;
df1b:	cmp	word ptr ss:[bx+12],0	; error code 0?
	jne	df1a			; no
	push	dx
	sub	dx,3C0h
	cmp	dx,20h			; a video port?
	jae	df1d			; no
	push	ds
	push	si
	lds	si,ss:[bx+14]		; DS:SI -> the faulting instruction
	cld				; (IRET restores the program's DF)
df1c:	lodsb
	cmp	al,66h			; an operand size prefix?
	je	df1c			; yes
	cmp	al,0F3h			; or a REP prefix?
	je	df1c			; yes
	pop	si
	pop	ds
	and	al,0FCh
	cmp	al,6Ch			; INS or OUTS (6Ch-6Fh)?
	je	df1e			; yes
	cmp	al,0ECh			; or IN or OUT with DX (ECh-EFh)?
	jne	df1d			; no
df1e:	push	cx
	mov	ax,(CPU_SETLDT SHL 8) OR SETLDT_VIDEO
	mov	dl,VIO_QUERY
	call	far ptr DDINT_CPU	; DL = FFh if they're not held for it
	pop	cx
	inc	dl
	pop	dx
	jnz	df1w			; they are
	db	0A8h			; (TEST AL,imm8 skips the next POP)
df1d:	pop	dx
;
; With programs at ring 3, r3_end does the rest.  Otherwise, as in dos_dverr,
; the values to print (the vector, error code, and address) are already on the
; stack, once CS precedes IP.
;
df1a:	cmp	cs:[prog_user],0	; programs at ring 3?
	je	df2			; no
	mov	ax,ss:[bx+10]		; AX = vector
	mov	si,ss:[bx+12]		; SI = error code
	mov	dx,ss:[bx+14]
	mov	cx,ss:[bx+16]		; CX:DX = its address
	jmp	r3_end
df2:	mov	ax,ss:[bx+14]
	xchg	ax,ss:[bx+16]
	mov	ss:[bx+14],ax
	pop	es
	pop	bx
	pop	ax
	add	sp,4			; discard the return address
;
; r3_end comes here, too, with the same values on the stack.
;
	DEFLBL	dos_fterm,near
	PRINTF	<"CPU fault %02x (EC=%04x) at %04x:%04x",13,10>
	mov	ah,EXTYPE_FAULT
	jmp	dos_abort
ENDPROC	dos_fault

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sel_wait
;
; A program (or the kernel, resuming one with the selector in DS or ES) loaded
; a not-present LDT selector, so as if the faulting instruction were a DOS
; call, we wait for the selector's wait ID (see SELID_WAIT), and then return
; to the instruction, to try again.  The fault's return address, vector, and
; error code are where REG_FRAME's workspace goes, so the error code is in
; TMP_ES.  An error code of 0 is a video port's (see dos_fault), whose wait
; ID is SELID_WAIT:0 instead (see SETLDT_VIDEO).
;
; Inputs:
;	SS:SP -> ES, BX, AX, return address, vector, error code, and the
;	faulting instruction's IP, CS, and FLAGS
;
; Outputs:
;	None (dos_leave returns to the faulting instruction)
;
; Modifies:
;	None
;
; Called by:
;	dos_fault
;
DEFPROC	sel_wait,DOS
	pop	es
	pop	bx
	pop	ax
	cld
	sub	sp,size WS_TEMP - 8	; SP -> REG_WS
	push	ax			; (order must match REG_FRAME)
	push	bx
	push	cx
	push	dx
	push	ds
	push	si
	push	es
	push	di
	push	bp
	mov	bp,sp
	IFDEF	DOS32
	SAVE32
	ENDIF
	IF REG_CHECK
	push	offset dos_check	; (the marker that dos_leave checks)
	ENDIF
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	bx,[scb_active]
	inc	[bx].SCB_INDOS
	mov	ax,[bp].TMP_ES		; AX = the selector (or 0, the ports)
	shr	ax,3			; AL = its LDT index (and AH = 0)
	jnc	sw2			; (carry is the selector's TI bit)
	mov	ah,[bx].SCB_LDT
	or	ah,80h			; AX = its ID (see CPU_MAP)
sw2:	xchg	di,ax
	mov	dx,SELID_WAIT		; DX:DI = its wait ID
	call	scb_wait
	jnc	sw9
	DOSUTIL	YIELD			; (CTRLC is pending, so don't spin)
sw9:	jmp	dos_leave
ENDPROC	sel_wait

DOS	ends

	end
