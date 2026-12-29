;
; BASIC-DOS Compatibility Utility Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by msdos.asm and batch.asm.
;
OVL_STACK	equ	512		; the INT 21h hook's stack
OVL_RELOCS	equ	64		; relocations read at a time
DOS_STACK	equ	1024		; our own stack (with EXEC's frames)
TAIL_LEN	equ	size PSP - PSP_CMDTAIL	; a command tail's buffer
EX_NAMELEN	equ	160		; room for a program's full name
BAT_MAX		equ	6		; batch files that CALL can nest
BAT_LEN	equ	128		; a batch file line (DOS allows 127)
BAT_NAMELEN	equ	96		; room for a batch file's full name
BAT_PFXLEN	equ	64		; room for a FOR item's file spec
ENV_MAX		equ	1024		; the master environment's size
;
; DOS_DSK_GETDPB (see dosapi.inc) for the default drive, which only we need.
;
DOS_DSK_GETDEF	equ	1Fh		; get default drive's DPB (DS:BX)

BATCTX		struc			; a running batch file (see bat_start)
BC_PSP		dw	?		; COMMAND's PSP (which runs it)
BC_POS		dd	?		; the position of its next line
BC_SHIFT	db	?		; SHIFTs so far
BC_FORVAR	db	?		; FOR's variable (0 if no FOR)
BC_FIND		db	?		; FOR: 1 while finding an item's files
BC_PFXLEN	db	?		; FOR: length of the item's path
BC_FORPTR	dw	?		; FOR: the next item (in BC_FOR)
BC_FORCMD	dw	?		; FOR: the command (in BC_FOR)
BC_DTA		db	size FFB dup (?); FOR: the item's FFB (see for_next)
BC_PFX		db	BAT_PFXLEN dup (?); FOR: the item (a file spec)
BC_FOR		db	BAT_LEN dup (?); FOR: its items and its command
BC_NAME		db	BAT_NAMELEN dup (?); the file's full name
BC_ARGS		db	BAT_LEN dup (?); its command line (%0 first)
BATCTX		ends
;
; The heap's size (in parts, since MASM 4.00 has no line continuation).
;
HEAP_LEN	= size EPB + TAIL_LEN + size EXEHDR + OVL_RELOCS*4 + OVL_STACK
HEAP_LEN	= HEAP_LEN + DOS_STACK + BAT_MAX*size BATCTX + BAT_LEN+1
HEAP_LEN	= HEAP_LEN + BAT_LEN*6 + size FFB + ENV_MAX
