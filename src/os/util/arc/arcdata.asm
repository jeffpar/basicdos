;
; BASIC-DOS Archive Utility Memory
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; All of our buffers, in the heap that follows the image, so this has to be the
; last module.
;
	DOSFUNC equ 1
	DOSPSP	equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	arc.inc

CODE	segment word public 'CODE'

ARG_LEN		equ	132			; a command line
ENT_LEN		equ	NAME_LEN + 64		; a header, and a name
OUT_LEN		equ	ARG_LEN + NAME_LEN + 4	; an output filename
CRC_LEN		equ	400h
DIR_LEN		equ	DIR_MAX * 11
STACK_LEN	equ	1024			; (walk uses some at each level)

HEAP_LEN1	equ	ARG_LEN * 2 + ENT_LEN + (NAME_LEN + 2) * 2 + OUT_LEN
HEAP_LEN2	equ	size FCB * 2 + CRC_LEN * 2 + DIR_LEN + 2
HEAP_LEN3	equ	INBUF_LEN + WORK_LEN
	COMHEAP	<HEAP_LEN1 + HEAP_LEN2 + HEAP_LEN3 + STACK_LEN>

argBuf		equ	$			; arguments (see getArgs)
innerDir	equ	argBuf + ARG_LEN	; see setInner
tmpName		equ	innerDir + 0		; (or see getTemp)
entBuf		equ	innerDir + ARG_LEN	; header (see readAt), or DTA
entName		equ	entBuf + ENT_LEN	; name (see setName)
lastDir		equ	entName + NAME_LEN + 2	; see newDir
srcPath		equ	lastDir + 0		; (or see getSource)
outName		equ	lastDir + NAME_LEN + 2	; output filename
patFCB		equ	outName + OUT_LEN	; see setInner
entFCB		equ	patFCB + size FCB	; see matchName
crcTab		equ	entFCB + size FCB	; see initCRC
sumTab		equ	crcTab + CRC_LEN	; (for verify)
dirTab		equ	sumTab + CRC_LEN	; see listArc
inBuf		equ	dirTab + DIR_LEN + 2	; (after a byte for inflate)
inEnd		equ	inBuf + INBUF_LEN	; (where getByte needs more)
work		equ	inBuf + INBUF_LEN	; work area
outTop		equ	work + WORK_LEN
	public	argBuf,innerDir,entBuf,entName,lastDir,outName,patFCB,entFCB
	public	crcTab,sumTab,dirTab,inBuf,inEnd,work,outTop,tmpName,srcPath

CODE	ends

	end
