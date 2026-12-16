;
; BASIC-DOS Version Check
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Every COM program that requires BASIC-DOS includes this code at the start of
; main (or getArgs, for the filters), before it uses anything that only
; BASIC-DOS provides (eg, INT 2Bh or PSP_HEAP), since the disk may also be
; used with another DOS (see SYS /D).
; BASIC-DOS identifies itself by returning SIG_BASICDOS in BX; on any other
; DOS, the program prints a message and ends with exit code 1.  The INT 20h is
; for PC DOS 1.x, which has no DOS_PSP_RETURN.
;
; The CALL pushes the message's address, so the code works at any offset (see
; com_main in dbginit.asm); CS = DS = PSP when another DOS starts us.
;
; Modifies:
;	AX, BX, CX
;
	mov	ah,DOS_MSC_GETVER
	int	21h
	cmp	bx,SIG_BASICDOS		; BASIC-DOS?
	je	ck9			; yes
	call	ck8
	db	"BASIC-DOS required",13,10,'$'
ck8:	pop	dx			; DS:DX -> message
	mov	ah,DOS_TTY_PRINT
	int	21h
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
	int	20h
ck9:
