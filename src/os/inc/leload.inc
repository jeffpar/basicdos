;
; BASIC-DOS LE Program Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The layout of le_host's data, which follows the PSP in an LE program's PSP
; block, as load_le sets it up (see leload.asm) and le_host uses it (see
; lehost.asm), the offsets in its fault message (see LE_INIT), and the
; flat machine's page size (see le_mapseg).  Until the program runs, what
; will be le_host's stack still holds the LE header, the object table, and
; LEV_DELTA, as load_le read them, where a debugger that loaded the program
; finds its objects (see DEBUG's le_sym).
;
LE_PGSIZE	equ	1000h		; the only page size we load
LE_MSGLEN	equ	42		; length of the fault message
LED_MACH	equ	size PSP	; word: the flat machine
LED_REGS	equ	LED_MACH + 2	; V86REGS: its registers
LED_DS		equ	LED_REGS + size V86REGS	; word: DS for a DOS call
LED_ES		equ	LED_DS + 2	; word: ES for a DOS call
LED_PTR		equ	LED_ES + 2	; dword: a transfer's next address
LED_CNT		equ	LED_PTR + 4	; dword: bytes left to transfer
LED_TOT		equ	LED_CNT + 4	; dword: bytes transferred
LED_DBG		equ	LED_TOT + 4	; word: set by a debugger at ring 3
LED_MSG		equ	LED_DBG + 2	; fault message (see LE_INIT)
LED_TBL		equ	LED_MSG + LE_MSGLEN	; function table (see LE_INIT)
LE_MCODE	equ	3*8 + 3		; its code selector, from LED_MACH
LE_MDATA	equ	4*8 + 3		; and its data selector (see fl_lin)
	IFDEF	DOSNE			; (which the LE header needs)
LE_MAXOBJ	equ	16		; the most objects a program can have
LE_HDR		equ	200h		; LE header (LEH_LEN bytes)
LE_OBJS		equ	LE_HDR + LEH_LEN; object table (LE_MAXOBJ entries)
LEV_TMP		equ	LE_OBJS + LE_MAXOBJ * LEO_LEN
LEV_DELTA	equ	LEV_TMP + 8	; dword: added to the file's addresses
	ENDIF
LE_MSGVEC	equ	10		; offsets of the vector,
LE_MSGERR	equ	17		; error code,
LE_MSGSEG	equ	26		; and address
