;
; BASIC-DOS Logical (NUL) Device Driver
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	include	macros.inc
	include	dev.inc
	include	devapi.inc

DEV	group	CODE,DATA

CODE	segment para public 'CODE'

	public	NUL
NUL	DDH	<offset DEV:ddnul_end+16,,DDATTR_CHAR,offset ddnul_init,-1,20202020204C554Eh>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddnul_req
;
; Driver request: every request succeeds, a WRITE by "writing" every byte,
; and any other request (including READ) by doing nothing.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	For DDC_WRITE, DDPRW_LENGTH = 0 (every byte "written")
;	For all other requests (including reads), nothing changes
;
; Modifies:
;	None
;
; Called by:
;	ddnul_init (sets DDH_REQUEST)
;
        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddnul_req,far
	cmp	es:[bx].DDP_CMD,DDC_WRITE
	jne	dnr9
	mov	es:[bx].DDPRW_LENGTH,0	; no bytes remain to be written
dnr9:	ret
ENDPROC	ddnul_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddnul_init
;
; Driver initialization: keeps only the code before ddnul_init, and makes
; ddnul_req the driver's request entry.
;
; Inputs:
;	ES:BX -> DDPI
;
; Outputs:
;	DDPI's DDPI_END updated
;
; Modifies:
;	DS
;
; Called by:
;	NUL (DDH_REQUEST, for DDC_INIT)
;
        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddnul_init,far
	mov	es:[bx].DDPI_END._OFF,offset ddnul_init
	mov	ds,cs:[0].DDH_DATA
	mov	ds:[0].DDH_REQUEST,offset DEV:ddnul_req
	ret
ENDPROC	ddnul_init

CODE	ends

DATA	segment para public 'DATA'

ddnul_end	db	16 dup(0)

DATA	ends

	end
