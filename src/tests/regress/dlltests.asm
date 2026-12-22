;
; BASIC-DOS NE Library Tests
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; DLLTESTS.EXE is an NE program (see DLLTESTS.DEF) that imports DOSCALLS.DLL's
; functions by ordinal, so it tests the NE loader's library support (see
; load_ne) and the functions themselves: it calls DosWrite directly (calls
; that share one relocation record) and through a far pointer in its data
; segment (another record, in another segment), then every other function
; except DosExecPgm, checking each result against the DOS call it stands for,
; and ends with DosExit.  A failure names the check that failed (they're
; numbered in order).  In real mode, where the kernel doesn't load NE
; programs, its stub (this file assembled with STUB defined) just says that
; the tests were skipped.
;
	DOSFUNC equ 1
	include	macros.inc
	include	dosapi.inc
	include	os2.inc

	IFNDEF	STUB
	.286c
	extrn	DOSEXIT:far,DOSSETSIGHANDLER:far,DOSALLOCSEG:far
	extrn	DOSREALLOCSEG:far,DOSFREESEG:far,DOSGETMACHINEMODE:far
	extrn	DOSDEVIOCTL:far,DOSCHGFILEPTR:far,DOSCLOSE:far,DOSDELETE:far
	extrn	DOSNEWSIZE:far,DOSOPEN:far,DOSQCURDISK:far,DOSQFILEMODE:far
	extrn	DOSQHANDTYPE:far,DOSSETMAXFH:far,DOSSETVEC:far
	extrn	DOSGETVERSION:far,DOSGETPID:far,DOSREAD:far,DOSWRITE:far
	extrn	DOSFINDCLOSE:far,DOSFINDFIRST:far,DOSFINDNEXT:far
	extrn	DOSMOVE:far,DOSSLEEP:far,DOSGETDATETIME:far,DOSSETDATETIME:far
;
; PUSHP pushes a far pointer to one of our variables.
;
PUSHP	macro	var
	push	ds
	push	offset DGROUP:var
	endm

;
; LINK needs an automatic data segment (DGROUP), which holds our data and
; stack; the stub has only a stack, which follows its code.
;
_DATA	segment word public 'DATA'
pWrite	dd	DOSWRITE
written	dw	-1
step	dw	0
sp0	dw	0
hf	dw	0
action	dw	0
pos	dd	0
value	dw	0
drive	dw	0
drives	dd	0
pidinfo	dw	3 dup (0)
htype	dw	0
hflags	dw	0
sel	dw	0
prev	dd	0
hdir	dw	HDIR_CREATE
nfound	dw	1
ffbuf	FILEFINDBUF <>
buf	db	16 dup (0)
fname	db	"DLLTESTS.TMP",0
fname2	db	"DLLTESTS.TM2",0
datime	db	11 dup (0)		; DosGetDateTime's structure
msg1	db	"DOSCALLS "
MSG1_LEN equ	$ - msg1
msg2	db	"calls "
MSG2_LEN equ	$ - msg2
msg3	db	"returned",13,10
MSG3_LEN equ	$ - msg3
passed	db	"DLLTESTS passed",13,10,'$'
failed	db	13,10,"DLLTESTS failed (check "
failnum	db	"00)",13,10,'$'
_DATA	ends

STACK	segment	stack
	dw	512 dup (?)
STACK	ends

DGROUP	group	_DATA,STACK

;
; A function in an IOPL segment (see DLLTESTS.DEF), which LINK gives a
; moveable entry in our entry table, so main's far call to it is a reference
; to one of our own entries, by ordinal (see ne_own).  A program's IOPL
; segment runs at the program's ring; only a library's runs at ring 2.
;
IOPL_TEXT segment word public 'CODE'
	ASSUME	CS:IOPL_TEXT, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	movfn,far
	sub	ax,ax
	ret
ENDPROC	movfn
IOPL_TEXT ends
	ENDIF

CODE	segment word public 'CODE'

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

	IFDEF	STUB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; The stub's entry point: says that the tests were skipped, and exits (exit
; code 0).
;
; Inputs:
;	CS = CODE
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	BASIC-DOS (runs the stub, in real mode)
;
DEFPROC	main
	push	cs
	pop	ds
	mov	dx,offset skipped
	mov	ah,DOS_TTY_PRINT
	int	21h
	mov	ax,DOS_PSP_RETURN SHL 8
	int	21h
ENDPROC	main

skipped	db	"DLLTESTS skipped",13,10,'$'

	ELSE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; DLLTESTS' entry point: calls each DOSCALLS function (see the description at
; the top of this file), checking each result, and ends with DosExit (exit
; code 0); a failed check ends the program with exit code 1 (see chk0).
;
; Inputs:
;	SS:SP -> DGROUP's stack
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	BASIC-DOS (loads the NE program)
;
DEFPROC	main
	mov	ax,DGROUP
	mov	ds,ax
	ASSUME	DS:DGROUP
	mov	[sp0],sp
;
; DosWrite, to the standard output handle.
;
	mov	dx,1
	mov	si,offset DGROUP:msg1
	mov	cx,MSG1_LEN
	call	pushArgs
	call	DOSWRITE		; write "DOSCALLS "
	call	chkw
	mov	si,offset DGROUP:msg2
	mov	cx,MSG2_LEN
	call	pushArgs
	call	[pWrite]		; write "calls "
	call	chkw
	mov	si,offset DGROUP:msg3
	mov	cx,MSG3_LEN
	call	pushArgs
	call	DOSWRITE		; write "returned"
	call	chkw
;
; DosGetMachineMode, DosGetVersion, DosGetPid, and DosQCurDisk.
;
	dec	[value]
	PUSHP	value
	call	DOSGETMACHINEMODE
	call	chk0
	cmp	byte ptr [value],1	; protected mode?
	call	chkz
	PUSHP	value
	call	DOSGETVERSION
	call	chk0
	mov	ah,DOS_MSC_GETVER
	int	21h
	xchg	al,ah
	cmp	ax,[value]
	call	chkz
	PUSHP	pidinfo
	call	DOSGETPID
	call	chk0
	mov	ah,DOS_PSP_GET
	int	21h
	cmp	bx,[pidinfo]
	call	chkz
	cmp	[pidinfo+2],1
	call	chkz
	PUSHP	drive
	PUSHP	drives
	call	DOSQCURDISK
	call	chk0
	mov	ah,DOS_DSK_GETDRV
	int	21h
	cbw
	xchg	cx,ax			; CX = current drive
	mov	ax,1
	shl	ax,cl
	test	word ptr [drives],ax	; is its bit set?
	call	chknz
	inc	cx
	cmp	cx,[drive]
	call	chkz
;
; DosSetMaxFH (a PSP has 20 handles) and DosQHandType.
;
	push	20
	call	DOSSETMAXFH
	call	chk0
	push	21
	call	DOSSETMAXFH
	call	chkerr
	push	1
	PUSHP	htype
	PUSHP	hflags
	call	DOSQHANDTYPE
	call	chk0
;
; DosOpen (create or replace), DosWrite, DosChgFilePtr, DosNewSize,
; DosRead, and DosClose.
;
	mov	ax,12h
	call	open
	call	chk0
	cmp	[action],1		; created (2) or replaced (3)?
	call	chknz
	push	[hf]
	PUSHP	htype
	PUSHP	hflags
	call	DOSQHANDTYPE
	call	chk0
	cmp	[htype],0		; a file?
	call	chkz
	mov	dx,[hf]
	mov	si,offset DGROUP:msg1
	mov	cx,MSG1_LEN
	call	pushArgs
	call	DOSWRITE
	call	chkw
	mov	ax,2
	call	seek			; the end is the file's size
	cmp	word ptr [pos],MSG1_LEN
	call	chkz
	push	[hf]
	push	0
	push	4
	call	DOSNEWSIZE		; set the file's size to 4
	call	chk0
	mov	ax,1
	call	seek			; which doesn't move its position
	cmp	word ptr [pos],MSG1_LEN
	call	chkz
	mov	ax,2
	call	seek
	cmp	word ptr [pos],4
	call	chkz
	mov	ax,0
	call	seek
	push	[hf]
	PUSHP	buf
	push	size buf
	PUSHP	written
	call	DOSREAD
	call	chk0
	cmp	[written],4
	call	chkz
	cmp	word ptr [buf],'OD'	; the first two bytes of msg1?
	call	chkz
	call	close
;
; DosFindFirst (with a new directory handle), DosFindNext (there's only one
; such file, so it finds none), DosFindClose (twice, since the handle is then
; invalid), and DosFindFirst with the system's handle and a buffer that's too
; small.
;
	mov	ax,size ffbuf
	call	find
	call	chk0
	cmp	[nfound],1
	call	chkz
	cmp	word ptr [ffbuf].FF_SIZE,4
	call	chkz
	cmp	[ffbuf].FF_NAMELEN,12	; the length of fname?
	call	chkz
	push	[hdir]
	PUSHP	ffbuf
	push	size ffbuf
	PUSHP	nfound
	call	DOSFINDNEXT
	cmp	ax,ERROR_NO_MORE_FILES
	call	chkz
	cmp	[nfound],0		; no more files, so none found?
	call	chkz
	push	[hdir]
	call	DOSFINDCLOSE
	call	chk0
	push	[hdir]
	call	DOSFINDCLOSE
	call	chkerr
	mov	[hdir],HDIR_SYSTEM
	mov	ax,size ffbuf - 1
	call	find
	call	chkerr
;
; DosOpen (an existing file, and a new file only), DosQFileMode, DosMove
; (to a new name and back), and DosDelete.
;
	mov	ax,01h
	call	open
	call	chk0
	cmp	[action],1		; existed?
	call	chkz
	call	close
	mov	ax,10h
	call	open			; it exists, so this fails
	call	chkerr
	call	qmode
	call	chk0
	PUSHP	fname
	PUSHP	fname2
	push	0
	push	0
	call	DOSMOVE
	call	chk0
	call	qmode			; the old name is gone, so this fails
	call	chkerr
	PUSHP	fname2
	PUSHP	fname
	push	0
	push	0
	call	DOSMOVE
	call	chk0
	PUSHP	fname
	push	0
	push	0
	call	DOSDELETE
	call	chk0
	call	qmode
	call	chkerr
	mov	ax,01h
	call	open			; it doesn't exist, so this fails
	call	chkerr
;
; DosAllocSeg, DosReallocSeg, and DosFreeSeg (which zeroes our ES, since ES
; is the segment).
;
	push	100
	PUSHP	sel
	push	0
	call	DOSALLOCSEG
	call	chk0
	mov	es,[sel]
	mov	word ptr es:[98],1234h
	push	2000
	push	[sel]
	call	DOSREALLOCSEG
	call	chk0
	mov	es,[sel]
	cmp	word ptr es:[98],1234h
	call	chkz
	mov	word ptr es:[1998],5678h
	push	[sel]
	call	DOSFREESEG
	call	chk0
	mov	ax,es
	test	ax,ax
	call	chkz
	push	[sel]
	call	DOSFREESEG		; it's already free, so this fails
	call	chkerr
;
; DosSetSigHandler (accept CTRL-C signals, then back to the default, and an
; unsupported signal), DosSetVec (get a vector), and DosDevIOCtl.
;
	push	cs
	push	offset sighand
	PUSHP	prev
	PUSHP	value
	push	2
	push	1
	call	DOSSETSIGHANDLER
	call	chk0
	cmp	[value],0		; was the action the default?
	call	chkz
	push	0
	push	0
	PUSHP	prev
	PUSHP	value
	push	0
	push	1
	call	DOSSETSIGHANDLER
	call	chk0
	cmp	[value],2		; was the action ours?
	call	chkz
	cmp	[prev]._OFF,offset sighand
	call	chkz
	push	0
	push	0
	push	0
	push	0
	push	0
	push	0
	push	0
	push	3
	call	DOSSETSIGHANDLER
	call	chkerr
	push	0
	push	0
	push	0
	PUSHP	prev
	call	DOSSETVEC
	call	chk0
	push	0
	push	0
	push	0
	push	0
	push	20h
	push	8
	push	1
	call	DOSDEVIOCTL
	call	chkerr
;
; DosSleep, DosGetDateTime, and DosSetDateTime (the same date and time, and
; then the 32nd of the month).
;
	push	0
	push	100			; 100 milliseconds
	call	DOSSLEEP
	call	chk0
	PUSHP	datime
	call	DOSGETDATETIME
	call	chk0
	PUSHP	datime
	call	DOSSETDATETIME
	call	chk0
	mov	[datime+4],32
	PUSHP	datime
	call	DOSSETDATETIME
	cmp	ax,ERROR_TS_DATETIME
	call	chkz
;
; A far call to a function in our IOPL segment.
;
	call	far ptr movfn
	call	chk0
;
; Every function must have removed its parameters.
;
	cmp	sp,[sp0]
	call	chkz
	mov	dx,offset DGROUP:passed
	mov	ah,DOS_TTY_PRINT
	int	21h
	push	1			; end the process
	push	0			; with exit code 0
	call	DOSEXIT
	sub	ax,ax
	inc	ax			; DosExit returned
	call	chk0
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pushArgs
;
; Pushes DosRead's and DosWrite's parameters, for CX bytes at DS:SI and
; handle DX.
;
; Inputs:
;	DX = file handle
;	DS:SI -> buffer
;	CX = # bytes
;
; Outputs:
;	Parameters pushed (under our return address)
;
; Modifies:
;	BX
;
; Called by:
;	main
;
DEFPROC	pushArgs
	pop	bx			; BX = return address
	push	dx			; file handle
	push	ds
	push	si			; buffer
	push	cx			; # bytes
	PUSHP	written			; where to store the # written
	jmp	bx
ENDPROC	pushArgs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find
;
; Calls DosFindFirst for our file, with a buffer of AX bytes.
;
; Inputs:
;	AX = size of the buffer
;	DS = DGROUP
;
; Outputs:
;	AX = DosFindFirst's result
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	find
	PUSHP	fname
	PUSHP	hdir
	push	0			; attributes
	PUSHP	ffbuf
	push	ax			; size of the buffer
	PUSHP	nfound
	push	0
	push	0
	call	DOSFINDFIRST
	ret
ENDPROC	find

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; open
;
; Calls DosOpen for our file, with open flags AX, to read and write.
;
; Inputs:
;	AX = open flags
;	DS = DGROUP
;
; Outputs:
;	AX = DosOpen's result (hf and action set on success)
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	open
	PUSHP	fname
	PUSHP	hf
	PUSHP	action
	push	0
	push	0			; initial size
	push	0			; attributes
	push	ax			; open flags
	push	2			; open mode
	push	0
	push	0
	call	DOSOPEN
	ret
ENDPROC	open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; seek
;
; Calls DosChgFilePtr for our file with method AX and no distance, and checks
; the result (see chk0).
;
; Inputs:
;	AX = method
;	DS = DGROUP
;
; Outputs:
;	pos = new position
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	seek
	push	[hf]
	push	0
	push	0
	push	ax
	PUSHP	pos
	call	DOSCHGFILEPTR
	jmp	short chk0
ENDPROC	seek

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; close
;
; Calls DosClose for our file and checks the result (see chk0).
;
; Inputs:
;	DS = DGROUP
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	close
	push	[hf]
	call	DOSCLOSE
	jmp	short chk0
ENDPROC	close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; qmode
;
; Calls DosQFileMode for our file.
;
; Inputs:
;	DS = DGROUP
;
; Outputs:
;	AX = DosQFileMode's result (value = attributes on success)
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	qmode
	PUSHP	fname
	PUSHP	value
	push	0
	push	0
	call	DOSQFILEMODE
	ret
ENDPROC	qmode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkw
;
; Each check counts itself and ends the program if it fails (see chk0):
; chkw requires AX to be zero (a function's success) and CX bytes written.
;
; Inputs:
;	AX = function result
;	CX = # bytes that should have been written
;	DS = DGROUP
;
; Outputs:
;	step incremented
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	chkw
	test	ax,ax
	jnz	chkz
	cmp	[written],cx
	jmp	short chkz
ENDPROC	chkw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkerr
;
; Counts the check, and ends the program unless AX isn't zero (a function's
; failure).
;
; Inputs:
;	AX = function result
;	DS = DGROUP
;
; Outputs:
;	step incremented
;
; Modifies:
;	AX
;
; Called by:
;	main
;
DEFPROC	chkerr
	test	ax,ax
	jmp	short chknz
ENDPROC	chkerr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk0
;
; Counts the check, and ends the program unless AX is zero (a function's
; success).  Its chkz and chknz entries require the zero flag to be set and
; clear.  A failed check prints its number (step) and exits with code 1.
;
; Inputs:
;	AX = function result (chk0 only)
;	DS = DGROUP
;
; Outputs:
;	step incremented
;
; Modifies:
;	AX
;
; Called by:
;	chkerr, chkw, close, main, seek
;
DEFPROC	chk0
	test	ax,ax
chkz	label	near
	lahf
	xor	ah,40h			; reverse the zero flag
	sahf
chknz	label	near
	lahf
	inc	[step]
	sahf
	jz	fail
	ret
fail:	mov	ax,[step]
	aam				; AH = tens, AL = ones
	xchg	al,ah
	or	ax,'00'
	mov	word ptr [failnum],ax
	mov	dx,offset DGROUP:failed
	mov	ah,DOS_TTY_PRINT
	int	21h
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
ENDPROC	chk0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sighand
;
; The signal handler that we give DosSetSigHandler; nothing signals it.
;
; Inputs:
;	Signal parameters (2 words) above the far return address
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	main (passes it to DosSetSigHandler)
;
DEFPROC	sighand,FAR
	ret	4
ENDPROC	sighand

	ENDIF

CODE	ends

	IFDEF	STUB
STACK	segment	stack
	dw	512 dup (?)
STACK	ends
	ENDIF

	end	main
