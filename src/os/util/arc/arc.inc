;
; BASIC-DOS Archive Utility Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by every module of ARCHIVE.COM.
;

;
; The work area is shared by everything that needs a lot of memory: a decoder
; puts its tables at the start, and its output buffer at the end (outTop), so
; that a full output buffer always ends at the same place.  The decoders that
; copy earlier output (see copyMatch) use their output buffer as a circular
; window, too.
;
WORK_LEN	equ	9000h
WIN_MAX		equ	8000h	; window for everything but the following:
WIN_LZW		equ	1000h	; the LZW decoders (which don't need one)
WIN_REDUCE	equ	4000h	; and "reduce" (which needs 4K)

INBUF_LEN	equ	4096	; (a multiple of the sector size)
TYPE_LEN	equ	512	; most that TYPE writes at once (see outMax)
NAME_LEN	equ	250	; longest name in an archive
DIR_MAX		equ	200	; subdirectories that listArc keeps track of

;
; The LZW decoders' tables, in the work area: each code's prefix code (a word;
; or LZ_ROOT, or LZ_FREE if the code isn't in use), each code's last character,
; and the stack where a string is built from its last character to its first.
; LZ_USED marks a prefix that partialClear must keep.
;
LZ_CODES	equ	2000h	; 13-bit codes
LZ_PREFIX	equ	0
LZ_NEXT		equ	2000h	; (crunch: follows a 12-bit LZ_PREFIX)
LZ_SUFFIX	equ	LZ_PREFIX + LZ_CODES * 2
LZ_STKEND	equ	LZ_SUFFIX + LZ_CODES * 2
LZ_ROOT		equ	0FFFFh
LZ_FREE		equ	0BFFEh
LZ_USED		equ	40h	; (in the prefix's high byte)

;
; A Huffman tree (see huffBuild): for every 8 bits of input, the length and
; symbol of the code that they begin with (a length of zero if it has more than
; 8 bits), the number of codes of each length, and every symbol, in the order
; of their codes.  The first tree can have 288 symbols, and the others 64.
;
H_LEN		equ	0	; 256 bytes
H_SYM		equ	100h	; 256 words
H_COUNT		equ	300h	; 17 words (for lengths of 0-16)
H_SYMS		equ	322h	; a word for each symbol
TREE1		equ	0
TREE2		equ	TREE1 + H_SYMS + 288 * 2
TREE3		equ	TREE2 + H_SYMS + 64 * 2
LENS		equ	TREE3 + H_SYMS + 64 * 2
LENS_MAX	equ	288 + 32

;
; Values of entMethod: 1 through 9 are ARC's own types, the rest are ZIP's
; methods, and zero is anything that we can't decompress (see METHODS).
;
METH_NONE	equ	0
METH_ZIP	equ	10	; ZIP's method 0 (stored), and then the others
METH_IMPLODE	equ	METH_ZIP + 6
METH_MAX	equ	METH_ZIP + 8

;
; Values of entFlags (the bits of a ZIP header's flags that matter)
;
ENTF_CRYPT	equ	01h	; encrypted
ENTF_BIT1	equ	02h	; implode: 8K window (instead of 4K)
ENTF_BIT2	equ	04h	; implode: the literals have a tree, too

;
; Values of swFlags: each switch's bit is 1 SHL the number of letters that
; follow it in SWITCHES (see getArgs); SW_TYPE isn't a switch.
;
SW_TYPE		equ	400h	; the command is TYPE
SW_F		equ	200h	; full names only
SW_N		equ	100h	; sort by name
SW_R		equ	80h	; reverse the sort
SW_T		equ	40h	; sort by time, newest first
SW_Z		equ	20h	; sort by size, largest first
SW_V		equ	10h	; verify
SW_W		equ	08h	; names only, in columns
SW_S		equ	04h	; subdirectories, too
SW_Y		equ	02h	; overwrite files without asking
SW_B		equ	01h	; (COPY allows this, but ignores it)
SW_COPY		equ	SW_Y OR SW_B		; for COPY only
SW_DIR		equ	NOT (SW_COPY OR SW_S)	; for DIR only
SW_SORT		equ	SW_N OR SW_T OR SW_Z	; DIR allows one of these,
SW_SHOW		equ	SW_F OR SW_V OR SW_W	; and one of these

;
; DIR's record for an entry, if it has to sort them (see addRec)
;
KEY_NAME	equ	13		; (8 + 3 characters, a period, and 0)
SORTREC		struc
REC_NEXT	dw	?		; 00h: next record, or 0
REC_DIR		dw	?		; 02h: directory (a DIRREC, or 0)
REC_POS		dd	?		; 04h: position of the entry's header
REC_KEY		db KEY_NAME dup (?)	; 08h: name; or time or size (4 bytes)
SORTREC		ends
