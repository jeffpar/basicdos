;
; BASIC-DOS Program and File Query Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; DOS_UTL_QRYSCB (see utl_qryscb) fills a PROGINFO with facts about one of a
; session's programs (AL = 2), or a FILEINFO with facts about an open file or
; device (AL = 3); for a library (AL = 4), it copies an NEMOD (see nemod.inc).
;
PROGINFO	struc
PI_NAME		db	8 dup(?); 00h: program's name
PI_PFT		db     20 dup(?); 08h: its file numbers (see PSP_PFT)
PROGINFO	ends
MAX_PARENTS	equ	8	; most programs in a session that DOS follows

FILEINFO	struc		; (through FI_REFS, the start of an SFB)
FI_NAME		db     11 dup(?); 00h: file's (or device's) name
FI_ATTR		db	?	; 0Bh: attribute bits (DIRATTR_*)
FI_DEVICE	dd	?	; 0Ch: device driver
FI_CONTEXT	dw	?	; 10h: device context
FI_DRIVE	db	?	; 12h: drive # (-1 for a device)
FI_MODE		db	?	; 13h: open mode (MODE_*)
FI_REFS		db	?	; 14h: # of references (0 if it's not open)
FI_FCB		db	?	; 15h: nonzero if an FCB opened it
FILEINFO	ends
