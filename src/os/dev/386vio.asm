;
; BASIC-DOS 80286/80386 Processor (CPU) Driver: Video Ports
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The rest of CPU's lending of the video ports (see ddcpu_setldt), including
; the fault that gives them to the session that uses one (vio_fault), which is
; separate only because 386dev.asm has no symbol space for it.  It's linked
; after 386dev.asm, so that CPU always keeps it (see cpu_len).
;
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	cpu.inc
	include	386dev.inc

DEV	group	CODE

CODE	segment byte public 'CODE'

	EXTNEAR	<iopl_off>

	.286p

        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; out_frame
;
; Checks whether the frame at the top of the ring 0 stack (SS0:SP0; the
; active session's, whose program was interrupted) returns to an outer ring
; (ie, its CS is a present ring 2 or 3 code selector).
;
; Inputs:
;	DS = SEL_SYS
;
; Outputs:
;	ZF set if so, clear if not (or if there's no stack)
;	ES:BX = SS0:SP0, SI = its CS (if ZF is set)
;
; Modifies:
;	BX, SI, ES
;
; Called by:
;	ddcpu_setldt, iopl_off, vio_irq
;
DEFPROC	out_frame
	push	ax
	mov	si,ds:[SYS_VARS].SV_TSSSP0
	mov	bx,ds:[SYS_TSS+si]
	add	si,si
	mov	si,ds:[SYS_TSS+si]	; SI:BX = SS0:SP0
	verw	si			; is there a ring 0 stack?
	jnz	rf9			; no
	mov	es,si
	mov	si,es:[bx-8]		; SI = the frame's CS (if any)
	mov	ax,si
	and	al,2
	cmp	al,2			; RPL 2 or 3?
	jne	rf9			; no
	lar	ax,si
	jnz	rf9
	and	ah,ACC_PRESENT OR ACC_SEG OR 08h
	cmp	ah,ACC_PRESENT OR ACC_SEG OR 08h	; present code?
rf9:	pop	ax
	ret
ENDPROC	out_frame

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vio_mine
;
; Checks whether the active session has the video ports: they're lent (not
; held), and it's the one using them.
;
; Inputs:
;	DS = SEL_SYS
;
; Outputs:
;	ZF set if so, clear if not
;
; Modifies:
;	BX
;
; Called by:
;	iopl_off, vio_fault, vio_map
;
DEFPROC	vio_mine
	mov	bx,word ptr ds:[SYS_VARS].SV_SESNUM	; BH = SV_VIOSES
	cmp	bh,1			; lent (1-32)?
	jl	vm9			; no
	cmp	bl,ds:[SYS_VARS].SV_VIOOWN
vm9:	ret
ENDPROC	vio_mine
	ASSERT	SV_VIOSES,EQ,<SV_SESNUM + 1>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vio_map
;
; Lets the active session's programs use the video ports, or not (see
; IOMAP_VIDEO and iopl_off).
;
; Inputs:
;	DS = SEL_SYS
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	ddcpu_setldt, vio_fault
;
DEFPROC	vio_map
	cmp	ds:[SYS_VARS].SV_TYPE,CPUTYPE_80386	; a bitmap?
	jae	vp0			; yes
	jmp	iopl_off
vp0:	call	vio_mine		; does this session have them?
	mov	ax,0
	je	vp1			; yes
	dec	ax			; no
vp1:	db	66h,98h			; CWDE
	db	66h			; (MOV [...],EAX)
	mov	ds:[SYS_IOMAP+IOMAP_VIDEO],ax
	clc
	ret
ENDPROC	vio_map

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vio_rec
;
; Finds a session's VIOREC, at the bottom of its ring 2 stack (or one whose
; VR_MAIN and VR_SAVED are SV_VIONONE, which stays zero, if there are no ring
; 2 stacks).
;
; Inputs:
;	DL = session # + 1 (1-32)
;	DS = SEL_SYS
;
; Outputs:
;	ES:BX -> VIOREC (and BL = 0 unless it's SV_VIONONE)
;
; Modifies:
;	BX, ES
;
; Called by:
;	ddcpu_setldt, vio_irq, vio_take, vio_user
;
DEFPROC	vio_rec
	imul	bx,ds:[SYS_VARS].SV_TSSSP0,6
	mov	bx,ds:[SYS_TSS+bx]	; BX = SS2
	mov	es,bx
	test	bx,bx			; is there one?
	jz	vr1			; no
	mov	bh,dl
	mov	bl,0
	dec	bh
	ret
vr1:	mov	bx,SYS_VARS + SV_VIONONE - VR_MAIN
	push	ds
	pop	es
	ret
ENDPROC	vio_rec
	ASSERT	<(SYS_VARS + SV_VIONONE - VR_MAIN) AND 0FFh>,NE,0
	ASSERT	R2_STACK,EQ,256

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vio_user
;
; Checks whether the active session is, or shares the ports with, session AL
; (see SETLDT_SHARE).
;
; Inputs:
;	AL = session # + 1 (1-32; any other value matches none)
;	DS = SEL_SYS
;
; Outputs:
;	ZF set if so, clear if not
;	DL = active session # + 1, ES:BX -> its VIOREC
;
; Modifies:
;	BX, DL, ES
;
; Called by:
;	ddcpu_setldt, vio_fault
;
DEFPROC	vio_user
	mov	dl,ds:[SYS_VARS].SV_SESNUM
	call	vio_rec
	cmp	al,1			; a session?
	jl	vu9			; no
	cmp	al,dl			; the active one?
	je	vu9			; yes
	cmp	al,es:[bx].VR_MAIN
vu9:	ret
ENDPROC	vio_user

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vio_take
;
; Gives the video ports to the active session (see SETLDT_SHARE).  If the
; session that had them was interrupted in ring 2 code (eg, one of GFX.DLL's
; functions), its registers must be set again when it has the ports back,
; from its VIOREC, where that code records them (an EGA's can't be read);
; likewise, if the active session's must be, they're set now (and the vio_put
; entry only sets them).
;
; Inputs:
;	DL = active session # + 1, ES:BX -> its VIOREC
;	DS = SEL_SYS (and interrupts are off)
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	ddcpu_setldt, vio_fault, vio_irq (and vio_put)
;
DEFPROC	vio_take
	mov	al,0
	xchg	dl,ds:[SYS_VARS].SV_VIOOWN	; DL = who had them
	xchg	al,ds:[SYS_VARS].SV_VIOBUSY	; in ring 2 code?
	test	al,al
	jz	vt2			; no
	push	es
	push	bx
	call	vio_rec			; ES:BX -> that session's VIOREC
	inc	es:[bx].VR_SAVED
	pop	bx
	pop	es
vt2:	sub	ax,ax
	xchg	al,es:[bx].VR_SAVED	; must this session's be set?
	test	al,al
	jz	vt9			; no
	DEFLBL	vio_put,near
	mov	si,offset VIO_IDX
	mov	dx,VIO_GCIDX
vt3:	mov	al,cs:[si]
	inc	si
	mov	bl,al			; (BL was 0; see vio_rec)
	mov	ah,es:[bx].VR_REGS
	cmp	al,VIO_MAPMASK		; the sequencer's (the last one)?
	jne	vt4			; no
	mov	dl,VIO_SEQIDX AND 0FFh
vt4:	out	dx,ax
	jne	vt3
	mov	bl,0
vt9:	ret
ENDPROC	vio_take

VIO_IDX	db	0,1,3,4,5,8		; set/reset, its enable, function, read
	db	VIO_MAPMASK		; map, mode, bit mask, and the map mask

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vio_irq
;
; For ddcpu_setldt's SETLDT_SHARE: takes the ports from whichever session has
; them (VIO_NONE), or sets the registers of the ring 2 code that an interrupt
; handler interrupted again (VIO_REGS): that's the active session's code, if
; it has the ports (see out_frame), or else the code that the session with
; the ports was running when it was last active (SV_VIOBUSY).
;
; Inputs:
;	DH = 0 (VIO_NONE) or 80h (VIO_REGS)
;	DS = SEL_SYS (and interrupts are off)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX, SI, ES
;
; Called by:
;	ddcpu_setldt
;
DEFPROC	vio_irq
	test	dh,dh			; VIO_REGS?
	js	vn1			; yes
	mov	bx,SYS_VARS + SV_VIONONE
	push	ds
	pop	es
	jmp	vio_take		; no session has them now
vn1:	mov	dl,ds:[SYS_VARS].SV_VIOOWN
	mov	al,ds:[SYS_VARS].SV_VIOBUSY
	cmp	dl,ds:[SYS_VARS].SV_SESNUM	; the active session?
	jne	vn2			; no
	call	out_frame		; in an outer ring's code?
	jne	vn9			; no
	test	si,1			; ring 2's?
	jnz	vn9			; no
	mov	al,1
vn2:	test	al,al
	jz	vn9
	call	vio_rec
	jmp	vio_put
vn9:	ret
ENDPROC	vio_irq

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vio_fault
;
; For exc_common: if ring 2 or 3 code had a general protection fault because
; it used a video port that its session shares, but another session has (see
; SETLDT_SHARE), gives it the ports.  An 80286 has no I/O permission bitmap,
; so its ring 2 code (eg, an IOPL segment's OUT) also comes here to get IOPL
; 2, which iopl_off takes away again when the session loses the ports; its
; ring 3 code can't use any port.
;
; Inputs:
;	DL = ring (2 or 3)
;	SS:SI -> the frame's IP, CS, and FLAGS
;
; Outputs:
;	Carry clear if the instruction can run again, set if not
;
; Modifies:
;	None
;
; Called by:
;	exc_common
;
DEFPROC	vio_fault
	pusha
	push	ds
	push	es
	push	SEL_SYS
	pop	ds
	cmp	ds:[SYS_VARS].SV_TYPE,CPUTYPE_80386	; a bitmap?
	jae	vf1			; yes
	cmp	dl,2			; no; from ring 2?
	jne	vf8			; no
	test	byte ptr ss:[si+5],FL_IOPL SHR 8	; with IOPL 0?
	jnz	vf8			; no
	jmp	short vf2
vf1:	call	vio_mine		; does it have the ports already?
	je	vf8			; yes, so that wasn't why
vf2:	mov	al,ds:[SYS_VARS].SV_VIOSES
	call	vio_user		; does it share them?
	jne	vf8			; no (or they're held)
	call	vio_take
	call	vio_map			; (and carry is clear)
	cmp	ds:[SYS_VARS].SV_TYPE,CPUTYPE_80386
	jae	vf7
	or	byte ptr ss:[si+5],(2 SHL 12) SHR 8	; IOPL 2
vf7:	clc
	jmp	short vf9
vf8:	stc
vf9:	pop	es
	pop	ds
	popa
	ret
ENDPROC	vio_fault

CODE	ends

	end
