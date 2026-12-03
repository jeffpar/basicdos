;
; BASIC-DOS PCjs Interface Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The ways that BASIC-DOS (or a program running on it) and the PCjs emulator
; work together; see "Running in PCjs" in the Technical Reference.  Without
; PCjs, none of them does anything: there's no saved date and time, and DOS
; fails a request with ERR_INVALID.
;
; The signature "PCJS", as two words.
;
PCJS_SIG1	equ	'P' OR ('C' SHL 8)
PCJS_SIG2	equ	'J' OR ('S' SHL 8)
;
; A request is an INT 21h with AX = PCJS_REQ or PCJS_REPLY, BX = PCJS_SIG1,
; CX = PCJS_SIG2, and DS:DX -> the request, a string ending with a null or a
; CR (eg, "LOAD A: PC DOS 2.00"); PCJS_REPLY also gives PCjs a buffer for its
; reply, at ES:DI, of SI bytes, which gets a null-terminated string of CR LF
; lines.  The result is carry clear and AX = 0 if it succeeded (eg, a disk was
; loaded), or AX = n if it found n choices (none of which it took; the reply
; lists them), or carry set and AX = an error code (eg, ERR_NOFILE).
;
PCJS_REQ	equ	7F00h
PCJS_REPLY	equ	7F01h
;
; A PCjs machine without a real-time clock (eg, a PC or XT) saves the date
; and time in vectors 58h-5Bh when it reads a BASIC-DOS boot sector into
; 0:7C00h: "PCJS" (PCJS_SIG1 and PCJS_SIG2), the day and month (bytes), the
; year (word), the ticks since midnight (dword), and the BIOS tick count
; (dword).
;
INT_CLKDATA	equ	58h	; first of the 4 vectors (see ddclk_init)
