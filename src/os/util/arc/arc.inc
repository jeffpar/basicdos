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
; Change this to 1 to include 7Z files (see arc7z.asm and un7z.asm, which are
; empty without it).  They can only be read, they take about 4.2K more, and the
; ones with large blocks need too much memory, so for now, they're disabled.
;
ENABLE_7Z	equ	0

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
; The LZW encoders (see arcenc.asm) use the same LZ_PREFIX and LZ_SUFFIX
; tables, and they put their output buffer where the stack would be.  To find
; a string, they also have each code's first child and next sibling, in a
; block of their own (ENC_PARAS).  LZ_GONE marks a code whose prefix was
; removed by partialClear before the code was added, so it can't be used.
;
ENC_OUT		equ	LZ_STKEND
ENC_CHILD	equ	0
ENC_SIB		equ	LZ_CODES * 2
ENC_PARAS	equ	LZ_CODES * 4 / 16
LZ_GONE		equ	20h	; (in the prefix's high byte)
CHECK_GAP	equ	2048	; input between "crunch" ratio checks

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
; ARC entry header.  Type 1 doesn't have the last field.
;
ARCHDR		struc
AH_MARK		db	?	; 00h: ARC_MARK
AH_TYPE		db	?	; 01h: type (0 at the end of the archive)
AH_NAME		db    13 dup (?); 02h: name (null-terminated)
AH_CSIZE	dd	?	; 0Fh: size of the data
AH_DATE		dw	?	; 13h: date
AH_TIME		dw	?	; 15h: time
AH_CRC		dw	?	; 17h: CRC
AH_SIZE		dd	?	; 19h: size of the file
ARCHDR		ends
ARC_MARK	equ	1Ah
ARC_TYPES	equ	9	; types that we can decompress
ARC_INFO	equ	20	; the first of the types that aren't files
ARC_INFOS	equ	10	; and how many of them there are

;
; ZIP local header
;
LOCHDR		struc
LH_SIG		dd	?	; 00h: "PK",3,4
LH_VERSION	dw	?	; 04h: version needed
LH_FLAGS	dw	?	; 06h: flags
LH_METHOD	dw	?	; 08h: method
LH_TIME		dw	?	; 0Ah: time
LH_DATE		dw	?	; 0Ch: date
LH_CRC		dd	?	; 0Eh: CRC
LH_CSIZE	dd	?	; 12h: size of the data
LH_SIZE		dd	?	; 16h: size of the file
LH_NAMELEN	dw	?	; 1Ah: length of the name that follows
LH_XLEN		dw	?	; 1Ch: and of the "extra" data after that
LOCHDR		ends

;
; ZIP central directory header
;
CENHDR		struc
CH_SIG		dd	?	; 00h: "PK",1,2
CH_MADE		dw	?	; 04h: version made by
CH_VERSION	dw	?	; 06h: version needed (and so on, as in LOCHDR)
CH_FLAGS	dw	?	; 08h: flags (see ENTF_CRYPT)
CH_METHOD	dw	?	; 0Ah: method
CH_TIME		dw	?	; 0Ch: time
CH_DATE		dw	?	; 0Eh: date
CH_CRC		dd	?	; 10h: CRC
CH_CSIZE	dd	?	; 14h: size of the data
CH_SIZE		dd	?	; 18h: size of the file
CH_NAMELEN	dw	?	; 1Ch: length of the name that follows,
CH_XLEN		dw	?	; 1Eh: the "extra" data after that,
CH_CLEN		dw	?	; 20h: and the comment after that
		db     8 dup (?); 22h: (attributes, etc)
CH_LOCAL	dd	?	; 2Ah: position of the local header
CENHDR		ends

;
; ZIP end of central directory record
;
ENDHDR		struc
EH_SIG		dd	?	; 00h: "PK",5,6
		dw	3 dup (?) ; 04h
EH_COUNT	dw	?	; 0Ah: number of entries
EH_LEN		dd	?	; 0Ch: length of the central directory
EH_POS		dd	?	; 10h: position of the central directory
EH_CLEN		dw	?	; 14h: length of the comment that follows
ENDHDR		ends

SIG_PK		equ	4B50h	; "PK"
SIG_LOC		equ	0403h
SIG_CEN		equ	0201h
SIG_END		equ	0605h
SIG_7Z		equ	7A37h	; "7z"
SIG_7Z2		equ	0AFBCh	; (see SZHDR)
	IF	ENABLE_7Z
SIG_LEN		equ	32	; (longest header at the start of a file)
	ELSE
SIG_LEN		equ	2
	ENDIF

;
; An IMG file's list of entries (see openImg) has a record for each one: the
; last 10 bytes of its DIRENT (in the same order), and its entire name, with a
; backslash after each directory (and after the name of a directory).  The
; first record is the root's, with no name.
;
IMGREC		struc
IR_TIME		dw	?	; 00h: time
IR_DATE		dw	?	; 02h: date
IR_CLN		dw	?	; 04h: first cluster
IR_SIZE		dd	?	; 06h: size
IR_NAME		db	?	; 0Ah: name (null-terminated)
IMGREC		ends
IMG_PATH	equ	128	; longest name (including the null)
IMG_CHUNK	equ	8000h	; most of a directory that's read at once
FAT_WIN		equ	514	; part of the FAT that's read at once

;
; Values of entMethod: 1 through 9 are ARC's own types, the rest are ZIP's
; methods, and zero is anything that we can't decompress (see METHODS).
;
METH_NONE	equ	0
METH_ZIP	equ	10	; ZIP's method 0 (stored), and then the others
METH_IMPLODE	equ	METH_ZIP + 6
METH_MAX	equ	METH_ZIP + 8
METH_7Z		equ	METH_MAX + 1	; anything in a 7Z file (see un7z)

;
; The ARC types and ZIP methods that ARCHIVE writes (see addFile)
;
ARC_STORE	equ	2
ARC_CRUNCH	equ	8
ZIP_SHRINK	equ	1

;
; Values of entFlags (the bits of a ZIP header's flags that matter, and ours)
;
ENTF_CRYPT	equ	01h	; encrypted
ENTF_BIT1	equ	02h	; implode: 8K window (instead of 4K)
ENTF_BIT2	equ	04h	; implode: the literals have a tree, too
ENTF_DIR	equ	20h	; 7Z: a directory
ENTF_SOLID	equ	40h	; 7Z: compressed along with other files
ENTF_NOCRC	equ	80h	; there's no CRC to check

;
; Values of swFlags: each switch's bit is 1 SHL the number of letters that
; follow it in SWITCHES (see getArgs); SW_TYPE isn't a switch.
;
SW_TYPE		equ	400h	; the command is TYPE (or LOAD)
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
