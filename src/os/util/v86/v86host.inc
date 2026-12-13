;
; BASIC-DOS V86 Utility Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; V86.COM's modules: V86.ASM (startup, the machine's memory, and running it),
; V86BIOS.ASM (BIOS video, keyboard, and printer functions), V86DOS.ASM (DOS
; functions), V86HW.ASM (interrupts and I/O ports), V86PROC.ASM (memory
; blocks, loading programs, and FPU), and V86UTIL.ASM (DOSUTIL functions,
; which ends with the heap).
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	v86.inc
	include	snd.inc

;
; The machine's memory starts with its vectors (each pointing to its own HLT,
; at STUB_SEG:vector, so that the machine exits when a program's interrupt
; or exception goes to a default handler, except for INT 08h and 1Ch, whose
; default handlers are code at STUB_TICK, and INT 33h, whose is the IRET
; there, which is how programs know that there's no mouse, or if the system
; has a mouse driver, code at STUB_MOUSE; see mou_vec).
;
; Then a copy of the BIOS data, the 256 bytes at 500h that DOS and its
; programs use (eg, BASIC keeps its data segment at 510h), where only DDINT's
; entry points are set (to HLTs, too; see bios.inc) and the console's scan
; codes (see KQ_HEAD), the vectors' HLTs (and STUB_CTRLC, for the return from
; a program's CTRLC handler, STUB_TICK, STUB_VIRQ, STUB_IDLE, and STUB_MOUSE),
; and then MCBs, from ARENA_SEG to the end of its memory (V86_PARAS, unless
; the /M switch gave a size, from V86_MINK to V86_MAXK), for the programs'
; memory.
;
V86_MINK	equ	4	; least memory a machine can have, in K
V86_MAXK	equ	640	; and the most
V86_PARAS	equ	V86_MAXK SHL 6	; the default, in paragraphs
STUB_SEG	equ	0060h	; the HLTs (one for each vector)
STUB_CTRLC	equ	0100h	; (at STUB_SEG) a CTRLC handler's return
STUB_TICK	equ	0101h	; (at STUB_SEG) INT 1Ch, IRET, and IRET
STUB_VIRQ	equ	0105h	; (at STUB_SEG) an interrupt's return (virq)
STUB_IDLE	equ	0106h	; (at STUB_SEG) an INT 28h's return (see idle)
STUB_MOUSE	equ	0107h	; (at STUB_SEG) INT 33h's code (see MOU_STUB)
IDLE_MS		equ	50	; how long idle sleeps before each INT 28h
IDLE_FUNCS	= (1 SHL DOS_TTY_ECHO) OR (1 SHL DOS_TTY_IN)
IDLE_FUNCS	= IDLE_FUNCS OR (1 SHL DOS_TTY_READ) OR (1 SHL DOS_TTY_INPUT)
ARENA_SEG	equ	0072h	; the first MCB
ENV_PARAS	equ	40h	; size of the first program's environment
COM_MAX		equ	0FF00h - 2	; most of a COM program that can load
FL_RESULTS	equ	FL_CARRY OR FL_ZERO OR FL_SIGN OR FL_OVFL
PFT_LEN		equ	20	; (the size of PSP_PFT)
MACH_PFT	equ	PFT_LEN - 1	; handles the machine's programs get

;
; The heap (VARS, after the image) holds the machine's registers, and then
; these buffers, followed by the stack.
;
NAME_LEN	equ	132		; (command lines are < 128 chars)
V_NAME		equ	size V86REGS	; the program's name, as given
V_PATH		equ	V_NAME + NAME_LEN	; with the directory found in
V_TAIL		equ	V_PATH + NAME_LEN + 16	; a command tail (for a PSP)
V_EPB		equ	V_TAIL + 128	; an EPB (or SPB)
V_HDR		equ	V_EPB + 24	; an EXE header (or a far pointer)
V_FCB		equ	V_HDR + 32	; an FCB (from DOS_FCB_PARSE)
V_REFS		equ	V_FCB + 40	; references to each SFH (see i21open)
V_BUF		equ	V_REFS + 256	; (relocations, strings, tokens)
BUF_LEN		equ	512
V_STUB		equ	V_BUF + BUF_LEN	; INT 2Bh and a format (uprintf)
STUB_LEN	equ	512
V_PARMS		equ	V_STUB + STUB_LEN	; its parameters
PARMS_LEN	equ	256
V_POP		equ	V_PARMS + PARMS_LEN	; a popup, or what it covers
POP_W		equ	30		; its width (see pop_on)
POP_LEN		equ	POP_W * 2 * 3	; (three rows of it)
V_IDLE		equ	V_POP + POP_LEN	; the registers that idle saved
V_END		equ	V_IDLE + size V86REGS
STACK_LEN	equ	2048
