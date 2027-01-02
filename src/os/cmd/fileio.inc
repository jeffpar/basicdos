;
; BASIC-DOS File I/O Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included after cmd.inc by fileio.asm, filerec.asm, input.asm, and others.
;
; Each OPEN file (#1 to #FILE_MAX) has a FILE_SLOT-byte slot in FILE_DATA,
; with its handle (0 if the file isn't open), its mode (see FM_*),
; and for random access, its record length, the last record # used, and a far
; pointer to its FIELD table (see setField); a file opened by a program is
; closed when the command that ran the program ends, along with its handle
; (see syncFiles).
;
; A device has no record length (FS_RLEN is zero).  And since what's been read
; from a device can't be put back by seeking, INPUT # reads it only through the
; end of an item (except for the console, which provides a line; see FS_LINE),
; and FS_STATE keeps track of what's between one item and the next.
;
FILE_MAX	equ	4		; max OPEN files (#1-#4)
FILE_SLOT	equ	10		; size of each file's slot
FS_RLEN		equ	FILE_DATA+2	; record length (byte), 0 if a device
FS_RECHI	equ	FILE_DATA+3	; bits 16-23 of last record # (byte)
FS_LINE		equ	FS_RECHI	; for a device, 1 if it's the console
FS_REC		equ	FILE_DATA+4	; bits 0-15 of last record # (word)
FS_NEXT		equ	FS_REC		; for a device, its next byte, if it's
FS_STATE	equ	FS_REC+1	; been read (FS_STATE = FSS_NEXT)
FS_FIELDS	equ	FILE_DATA+6	; FIELD table (dword; see setField)
FILE_CUR	equ	FILE_DATA+40	; slot for INPUT # (0 if INPUT), plus 1
					; if LINE INPUT (slot offsets are even)
FILE_POS	equ	FILE_DATA+42	; next character for INPUT in LINEBUF
FILE_END	equ	FILE_DATA+43	; end of the data for INPUT in LINEBUF

FSS_NEXT	equ	1		; FS_NEXT is the next byte
FSS_CR		equ	CHR_RETURN	; a CR ended the last item, so if the
					; next byte is an LF, skip it

FM_INPUT	equ	01h		; masks for getFile (1 SHL mode)
FM_OUTPUT	equ	02h
FM_APPEND	equ	04h
FM_RANDOM	equ	08h
FM_DEVICE	equ	10h		; a device opened without FOR, eg COM1
