;
; BASIC-DOS Serial Port IRQ Detection
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The COM and MOUSE drivers are separate images, so each one includes this
; in its initialization code (which is discarded after initialization).
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_irq
;
; No BIOS records a port's IRQ, and a third or fourth port has none that's
; standard, so with interrupts off, have the UART request a transmitter-empty
; interrupt, and then withdraw it; the request register (IRR) bit of the PIC
; that goes away is the port's IRQ (only the first PIC's IRQs, 0-7, are
; found).  Without one, it's IRQ4 for a 3xxh port, and IRQ3 for a 2xxh port.
;
; Inputs:
;	DX = port
;
; Outputs:
;	AL = IRQ
;
; Modifies:
;	AX, CX
;
; Called by:
;	ddcom_init (comdev.asm), ddmou_init (moudev.asm)
;
DEFPROC	find_irq
	cli
	mov	al,0Ah			; OCW3: read the IRR
	out	20h,al
	add	dx,REG_MCR
	mov	al,MCR_OUT2		; enable the UART's interrupt output
	out	dx,al
	sub	dx,REG_MCR - REG_IER
	mov	al,IER_THR_EMPTY	; request an interrupt
	out	dx,al
	in	al,20h
	mov	ah,al			; AH = IRR with the request
	mov	al,0			; withdraw it
	out	dx,al
	add	dx,REG_MCR - REG_IER
	out	dx,al			; (and disable the output again)
	sub	dx,REG_MCR
	in	al,20h			; AL = IRR without it
	sti
	not	al
	and	al,ah			; AL = the bit that went away
	mov	cl,-1
fq1:	inc	cx
	shr	al,1
	jc	fq9			; CL = its IRQ
	jnz	fq1
	mov	cl,dh			; no bit, so use the port's
	inc	cx			; usual IRQ (2xxh -> 3, 3xxh -> 4)
fq9:	xchg	ax,cx			; AL = IRQ
	ret
ENDPROC	find_irq
