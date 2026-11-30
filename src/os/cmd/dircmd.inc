;
; BASIC-DOS DIR Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by dircmd.asm (DIR, in COMMAND's core) and diropt.asm (its options
; that aren't part of the core).
;

;
; dirFlags values (DIRF_*).  DIRF_REV, DIRF_SUBS, and DIRF_TIME are the bits
; of /R, /S, and /T in the high word of PSP_LETTERS, and DIRF_SIZE and
; DIRF_NAME are the bits of /Z there and of /N in the low word's high byte,
; merged and shifted (DIRF_AH, which dirOpts shifts right 1; see cmdDir).
;
DIRF_SIZE	equ	01h		; /Z (sort by size, largest first)
DIRF_REV	equ	02h		; /R (reverse the sort order)
DIRF_SUBS	equ	04h		; /S (list subdirectories, too)
DIRF_TIME	equ	08h		; /T (sort by time, newest first)
DIRF_NAME	equ	10h		; /N (sort by name)
DIRF_LISTED	equ	20h		; a directory has been listed
DIRF_EMPTY	equ	40h		; an empty root is being listed
DIRF_AH		equ	(DIRF_SIZE OR DIRF_NAME) SHL 9 ; /Z and /N in AH
