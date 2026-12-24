;
; BASIC-DOS NE Library Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; NEMOD is the kernel's record of a library that's loaded (see nelib.asm),
; which DOS_UTL_QRYSCB copies for LIST MODULES (see item_query).  Its users
; are the programs' IDs (see ne_who), which are also what DOS_UTL_QRYSCB
; returns for a program (see PROGINFO in query.inc).
;
NEMOD		struc
NM_NEXT		dw	?	; 00h: next library's record (0 if none)
NM_NAME		db	9 dup(?); 02h: module name (length byte and name)
NM_PATH		db     46 dup(?); 0Bh: file name (see ne_lib)
NM_TILE		dw	?	; 39h: its DGROUP's tile (see ne_inst), or 0
NM_TMPL		dw	?	; 3Bh: and its DGROUP's template
NM_NUSERS	dw	?	; 3Dh: # of programs that use it
NM_USERS	dw	?	; 3Fh: their IDs (up to NM_MAXUSERS)
NEMOD		ends
NM_SIZE		equ	256	; size of NEMOD with all its users (see NEBUF)
;
; While a module is being loaded, its block holds its NE header at NEBUF (see
; neload.asm), which is where a library's record ends, so that's what limits
; its users.
;
	IFDEF	DOSNE			; (which has the PSP's definition)
NEBUF		equ	size PSP
NM_MAXUSERS	equ	(NEBUF - NM_USERS) / 2
	ASSERT	NEBUF,EQ,NM_SIZE
	ENDIF
