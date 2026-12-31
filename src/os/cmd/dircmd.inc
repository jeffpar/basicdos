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
; dirFlags values (DIRF_*).  DIRF_REV, DIRF_SUBS, and DIRF_TIME are the bits of
; /R, /S, and /T in the high word of PSP_LETTERS, DIRF_FULL is the bit of /F in
; its low byte, merged with them (it's also the bit of /V in the high word, so
; dirOpts has to check which it is), and DIRF_SIZE and DIRF_NAME are the bits
; of /Z there and of /N in the low word's high byte, merged and shifted
; (DIRF_AH, which dirOpts shifts right 1; see cmdDir).
;
DIRF_SIZE	equ	01h		; /Z (sort by size, largest first)
DIRF_REV	equ	02h		; /R (reverse the sort order)
DIRF_SUBS	equ	04h		; /S (list subdirectories, too)
DIRF_TIME	equ	08h		; /T (sort by time, newest first)
DIRF_NAME	equ	10h		; /N (sort by name)
DIRF_FULL	equ	20h		; /F (list only full names)
DIRF_LISTED	equ	40h		; a directory has been listed
DIRF_EMPTY	equ	80h		; an empty root is being listed
DIRF_AL		equ	DIRF_FULL OR DIRF_REV OR DIRF_SUBS OR DIRF_TIME
DIRF_AH		equ	(DIRF_SIZE OR DIRF_NAME) SHL 9 ; /Z and /N in AH

;
; DIR's filespec is at the start of LINEBUF (127 characters at most; see
; getFileName), its last component (eg, "*.*") is saved at DIR_PAT, since
; /S replaces it with each subdirectory's name, and DIR_TMP has 64 bytes for
; other uses (eg, the path that dirHeader prints).  A component of over 63
; characters (eg, an LFN) runs into DIR_TMP, so it can't be used with /S.
;
DIR_PAT		equ	LINEBUF+128
DIR_TMP		equ	LINEBUF+192

;
; dirFlags through dirDrive are the first of cmdDir's local variables, so that
; procedures in diropt.asm can reach them in cmdDir's frame, too.
;
DIR_FLAGS	equ	byte ptr [bp-1]
DIR_FC		equ	[bp-8]		; dirFiles (use its LW and HW)
DIR_BC		equ	[bp-12]		; dirBytes
DIR_DRIVE	equ	word ptr [bp-14]		; dirDrive
