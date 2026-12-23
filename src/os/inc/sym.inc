;
; BASIC-DOS Symbol File Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; MAPSYM builds a program's symbol file (SYM) from the map file that LINK
; writes, and DEBUG loads it to name the program's addresses (see dbgsym.asm).
; A file is a list of maps (one, unless files were joined, as in BASDEV.SYM),
; ending with a 4-byte record whose MD_NEXT is zero; each map has a ring of
; segments, and each segment a table of the offsets of its symbols, in address
; order.  Offsets in paragraphs ("paras") are from the start of the file, and
; the others are from the start of their SEGDEF.
;
MAPDEF		struc
MD_NEXT		dw	?	; 00h: next map (paras), 0 in the last record
MD_FLAGS	db	?	; 02h
MD_RSVD		db	?	; 03h
MD_ENTRY	dw	?	; 04h: the entry point's segment (see SD_NUM)
MD_NCONSTS	dw	?	; 06h: # of constants
MD_CONSTS	dw	?	; 08h: offset of the constants' table
MD_NSEGS	dw	?	; 0Ah: # of segments
MD_SEGS		dw	?	; 0Ch: first segment (paras)
MD_MAXSYM	db	?	; 0Eh: length of the longest symbol name
MD_NAMELEN	db	?	; 0Fh: length of the map's name, which follows
MAPDEF		ends
MD_ENDLEN	equ	4	; length of a file's last record

;
; A file leaves SD_SEG and SD_BASE zero, for a debugger's use, and MAPSYM 4.00
; writes no line numbers (which SD_LIMIT would locate), so DEBUG records where
; a segment was loaded in those fields of its copy (see sym_place).  For an
; object of a flat (LE) program (ADDR_LIN in SD_MODE), SD_SEG is its machine's
; code selector, SD_BASE is its linear address there, and SD_LIMIT and SD_RSVD
; are its last offset (32 bits).  SDF_32BIT says only how long SY_VALUE is:
; MAPSYM32 6.01 sets it in every segment of a 32-bit map, and MAPSYM 5.01 only
; where a symbol is above 64K.
;
SEGDEF		struc
SD_NEXT		dw	?	; 00h: next segment (paras)
SD_NSYMS	dw	?	; 02h: # of symbols
SD_SYMS		dw	?	; 04h: offset of the table of SYMDEF offsets
SD_NUM		dw	?	; 06h: frame (or in an NE file, its number)
SD_SEG		dw	?	; 08h: (DEBUG) its segment or selector
SD_BASE		dd	?	; 0Ah: (DEBUG) its address (see lin_addr)
SD_FLAGS	db	?	; 0Eh: SDF_32BIT
SD_MODE		db	?	; 0Fh: (DEBUG) SD_PLACED, and SD_SEG's ADDR_*
SD_LIMIT	dw	?	; 10h: (DEBUG) its last offset
SD_RSVD		dw	?	; 12h
SD_NAMELEN	db	?	; 14h: length of its name, which follows
SEGDEF		ends
SDF_32BIT	equ	01h	; SD_FLAGS: SY_VALUE is 32 bits
SD_PLACED	equ	80h	; SD_MODE: the segment is loaded

SYMDEF		struc
SY_VALUE	dw	?	; 00h: the symbol's offset in its segment
SY_NAMELEN	db	?	; 02h: length of its name, which follows
SYMDEF		ends
SY_VALUE32	equ	4	; an SDF_32BIT segment's SY_VALUE is this long

;
; DEBUG's record of a symbol file in memory (see sym_tab), which it reads as
; it reads other memory (see sym_io): SYI_SEG:SYI_OFF, in SYI_MODE.  A file
; that the driver loaded (see sym_int) also has the program that owns its
; memory: the PSP, and since PSPs in different LDTs can have the same
; selector, the LDTR at the time (zero in real mode).
;
SYMIMG		struc
SYI_LEN		dw	?	; 00h: length of the file (0 if unused)
SYI_SEG		dw	?	; 02h: segment (or bits 16-31 of an address)
SYI_OFF		dw	?	; 04h: offset (or bits 0-15)
SYI_OWNER	dw	?	; 06h: the program's PSP (0 if none)
SYI_LDT		dw	?	; 08h: and its LDTR
SYI_MODE	db	?	; 0Ah: ADDR_* flags for SYI_SEG
SYMIMG		ends

;
; What SYMN_SEG passes for each object of an LE program (see symapi.inc): the
; first fields of WDEB386's D386_Device_Params.
;
SYMPARMS	struc
SP_NUM		dw	?	; 00h: the object's number (see SD_NUM)
SP_SEL		dw	?	; 02h: its machine's code selector
SP_BASE		dd	?	; 04h: its linear address in the machine
SP_LEN		dd	?	; 08h: its length
SYMPARMS	ends

SYM_MAX		equ	16	; most symbol files in memory at once
SYM_NAME	equ	32	; longest name that DEBUG compares or prints
SYM_PATH	equ	68	; longest path of a symbol file
SYM_BUFLEN	equ	size SEGDEF + SYM_NAME
