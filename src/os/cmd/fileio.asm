;
; BASIC-DOS File I/O Runtime Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for CLOSE, DOS, INPUT #, LINE INPUT #, LPRINT, OPEN,
; PRINT #, and WRITE # (see genfile.asm), and for the DOS, EOF, INPUT$, LOC,
; and LOF functions (see filerec.asm and filemisc.asm for the rest).
;
; This module is part of COMMAND's overlay (see tail.asm), so although it's
; outside COMMAND's core (see CMD.LRF), it's also available to programs on a
; 64K machine, unlike the INPUT, LINE INPUT, and WRITE functions that files
; share with the keyboard and screen, which are in the core (see input.asm).
;
; See fileio.inc for the slot that each OPEN file has in FILE_DATA.
;
; Nothing is buffered between statements: GET # and PUT # build each record
; in LINEBUF, and INPUT # and LINE INPUT # take their items from LINEBUF, too
; (see fileItem), so there's nothing to discard (or keep in sync) when another
; command or program runs.  The exception is a device's next byte, which EOF or
; LOC may have to read, and since they can't put it back, FS_NEXT has it until
; the next read (see nextByte).
;
	DOSFUNC equ 1
	include	cmd.inc
	include	fileio.inc

CODE    SEGMENT

	EXTNEAR	<rtError,releaseStr,openMode,strIllegal,getByteArg,newStr>
	EXTNEAR	<fileCall,fileRead,fileErr1>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openFile
;
; Used by "OPEN file [FOR INPUT|OUTPUT|APPEND|RANDOM] AS #n [LEN=reclen]".
; As in MSBASIC, an error is a runtime error (eg, "File not found"), which
; ON ERROR can handle.  A random access file's record length must be from 1
; to 255 (since GET # and PUT # build records in LINEBUF).
;
; Also as in MSBASIC, "SCRN:" is the screen (ie, the session's console, CON),
; a device opened without FOR (eg, "COM1:300,E,7,2"; see ddcom_open) can be
; used for both input and output (mode 4; see FM_DEVICE), and if a device's
; name (eg, "COM1:", or any name with a colon after its 2nd character, such as
; "TCP:host:80") can't be opened, it's a "Device unavailable" error, or
; "Device timeout" if the device timed out.  Unlike a file, a device opened
; without FOR is opened only once (not created if the open fails).
;
; Inputs:
;	string value (popped)
;	16-bit mode (popped): 0 for INPUT, 1 for OUTPUT, 2 for APPEND, 3 for
;	RANDOM (as OPEN without FOR implies)
;	32-bit file number (popped)
;	32-bit record length (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genOpen
;
DEFPROC	openFile,FAR
	ARGVAR	pName,dword
	ARGVAR	wMode,word
	ARGVAR	lNum,dword
	ARGVAR	lRecLen,dword
	ENTER
	push	ds
	mov	ax,[lNum].LW
	call	getSlot			; SS:BX -> slot
	mov	al,BERR_FILEOPEN	; "File already open"
	cmp	ss:[bx].FILE_DATA,0
	jne	of9
	mov	ax,[lRecLen].LW
	dec	ax
	or	ax,[lRecLen].HW
	cmp	ax,255			; is the record length 1-255?
	mov	al,BERR_ILLFUNC		; "Illegal function call"
	jb	of0b			; yes
of9:	jmp	rtError
of0b:	push	ss
	pop	es
	mov	di,ss:[PSP_HEAP]
	lea	di,[di].LINEBUF
	mov	dx,di			; ES:DX -> LINEBUF
	lds	si,[pName]		; DS:SI -> filename
	sub	cx,cx
	test	si,si			; empty string?
	jz	of1			; yes
	call	chkScrn			; the screen?
	jne	of0			; no
	push	cs
	pop	ds
	mov	si,offset CON_NAME	; DS:SI -> "CON:" instead
	inc	byte ptr [lRecLen+1]	; (this becomes FS_LINE)
of0:	lodsb
	mov	cl,al
of0a:	lodsb				; copy the filename to LINEBUF
	stosb
	cmp	al,':'			; a colon?
	jne	of0c			; no
	mov	ax,di
	sub	ax,dx
	cmp	ax,3			; after the 2nd character (a device)?
	jb	of0c			; no
	mov	byte ptr [wMode+1],BERR_NODEVICE ; yes ("Device unavailable")
of0c:	loop	of0a
of1:	xchg	ax,cx
	stosb				; and null-terminate it
	les	di,[pName]
	call	releaseStr
	push	ss
	pop	ds			; DS:DX -> filename
	mov	ax,[wMode]
	cmp	ax,(BERR_NODEVICE SHL 8) OR 3	; a device without FOR?
	jne	of1a			; no
	inc	ax			; yes, so it's mode 4 (FM_DEVICE)
	push	ax
	mov	ax,DOS_HDL_OPENRW	; and it's opened only once
	int	21h
	jmp	short of1b
of1a:	push	ax
	call	openMode		; AX = handle
of1b:	pop	cx			; CL = mode (CH set if a device)
	jc	of8
	push	ax
	push	bx
	xchg	bx,ax			; BX = handle
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDATA
	int	21h			; DL bit 7 is set for a device
	pop	bx
	pop	ax
	shl	dl,1			; a device?
	jnc	of2			; no
	mov	byte ptr [lRecLen],0	; yes, so it has no record length
	cmp	cl,3			; random access?
	jne	of2			; no
	inc	cx			; yes, so it's mode 4 (FM_DEVICE)
of2:	mov	ah,cl
	mov	word ptr ss:[bx].FILE_DATA,ax	; record the handle and mode
	mov	ax,[lRecLen].LW
	mov	word ptr ss:[bx].FS_RLEN,ax	; record length (or FS_LINE)
	sub	ax,ax
	mov	word ptr ss:[bx].FS_REC,ax	; no records (or bytes) yet
	mov	word ptr ss:[bx].FS_FIELDS+2,ax	; and no FIELD table
	pop	ds
	LEAVE
	RETURN
of8:	mov	cl,ch			; CL = BERR_NODEVICE for a device name
	test	cl,cl			; a device name?
	jz	of8a			; no
	cmp	al,ERR_NOTREADY		; did the device time out?
	jne	of8b			; no ("Device unavailable")
	mov	cl,BERR_TIMEOUT		; yes ("Device timeout")
	jmp	short of8b
	DEFLBL	rtOpenErr,near		; (bload and bsave enter here)
of8a:	mov	cl,BERR_FILEOPEN	; "File already open" (elsewhere)
	cmp	al,ERR_SHARE
	je	of8b
	mov	cl,BERR_NOFILE		; "File not found"
	cmp	al,ERR_NOFILE
	je	of8b
	mov	cl,BERR_BADDRIVE	; "Invalid drive"
	cmp	al,ERR_BADDRIVE
	je	of8b
	mov	cl,BERR_PATHFILE	; "Path/File access error"
of8b:	xchg	ax,cx
	jmp	rtError
ENDPROC	openFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; closeFile
;
; Used by "CLOSE [#n]", which closes file n, or all files if n is zero.
; Closing a file that isn't open does nothing.  A failed close is a runtime
; error; DOS closes the handle even when its metadata commit fails, so its
; slot must still be marked closed.
;
; Inputs:
;	32-bit file number (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	genClose, runFile
;
DEFPROC	closeFile,FAR
	ARGVAR	lCloseNum,dword
	ENTER
	mov	ax,[lCloseNum].LW
	test	ax,ax			; all files?
	jnz	cf2			; no
	mov	cx,FILE_MAX
cf1:	mov	ax,cx
	call	closeSlot
	loop	cf1
	jmp	short cf9
cf2:	call	closeSlot
cf9:	LEAVE
	RETURN
ENDPROC	closeFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; closeSlot
;
; Closes the specified file, if it's open, and zeroes its handle in the slot; a
; failed close is a "Device I/O error" (or "Disk full"; see fileErr).
;
; Inputs:
;	AX = file number
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX
;
; Called by:
;	closeFile
;
DEFPROC	closeSlot
	call	getSlot			; SS:BX -> slot
	mov	al,0
	xchg	al,ss:[bx].FILE_DATA	; AL = handle (and zero it)
	test	al,al			; was the file open?
	jz	cs9			; no
	mov	bl,al
	mov	bh,0			; BX = handle
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jnc	cs9
	jmp	fileErr1
cs9:	ret
ENDPROC	closeSlot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dropRedir
;
; Called before an ON ERROR handler runs, to restore STDOUT if the line with
; the error redirected it, and close the file if it was opened by ":>" (see
; redirOut) rather than OPEN (see fileOut).  Any redirection that was already
; in effect (eg, "GOSUB 100 :> FILE", with an error in line 100) remains.  A
; device's handles can all have the same SFH, so we must skip an OPEN one.  Any
; error from closing the file is ignored, since we already have one to handle.
;
; Inputs:
;	SS:BX -> CMDHEAP
;	SS:SI = SP of the statement with the error; the STDOUT it started with
;	is 5 bytes above that (see doGosub and genCode)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI, DS
;
; Called by:
;	rtError (via chkUpper)
;
DEFPROC	dropRedir
	push	ss
	pop	ds
	mov	al,[si+5]
	xchg	al,ds:[PSP_PFT][STDOUT]	; AL = the redirected STDOUT, if any
	cmp	al,ds:[PSP_PFT][STDOUT]	; was it redirected?
	je	drd9			; no
	mov	dx,size PSP_PFT - 1	; DX = handle (starting with the last)
drd1:	mov	si,dx
	cmp	al,[si].PSP_PFT		; is the handle for that file?
	jne	drd3			; no
	mov	di,bx
	mov	cx,FILE_MAX
drd2:	cmp	dl,[di].FILE_DATA	; is it an OPEN file's handle?
	je	drd3			; yes (eg, PRINT #)
	add	di,FILE_SLOT
	loop	drd2
	push	bx
	mov	bx,dx
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	bx
	ret
drd3:	dec	dx
	cmp	dl,STDPRN		; (there may be none; eg, LPRINT)
	ja	drd1
drd9:	ret
ENDPROC	dropRedir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileOut
;
; Used by "PRINT #n" and "WRITE #n" to make file n STDOUT (like redirOut,
; which does the same for ":>"), until redirEnd restores STDOUT; we record the
; file's handle for redirEnd with bit 7 set, so that it leaves the file open.
;
; Inputs:
;	32-bit file number (popped)
;	[pOutW] -> redirection word (in the code block)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DI, ES
;
; Called by:
;	genFileOut
;
DEFPROC	fileOut,FAR
	ARGVAR	lOutNum,dword
	ARGVAR	pOutW,dword
	ENTER
	mov	ax,[lOutNum].LW
	mov	dl,FM_OUTPUT OR FM_APPEND OR FM_DEVICE
	call	getFile			; AL = handle
	mov	bl,al
	mov	bh,0
	mov	al,ss:[PSP_PFT][bx]	; AL = SFH of the file
	xchg	al,ss:[PSP_PFT][STDOUT]	; AL = previous STDOUT SFH
	mov	ah,bl
	or	ah,80h			; AH = handle for redirEnd (see above)
	les	di,[pOutW]
	stosw				; record the redirection
	LEAVE
	RETURN
ENDPROC	fileOut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; prnOut
;
; Used by "LPRINT" to make PRN (the process's STDPRN) STDOUT, like fileOut,
; until redirEnd restores STDOUT.
;
; Inputs:
;	[pPrnW] -> redirection word (in the code block)
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI, ES
;
; Called by:
;	genLprint
;
DEFPROC	prnOut,FAR
	ARGVAR	pPrnW,dword
	ENTER
	mov	al,ss:[PSP_PFT][STDPRN]	; AL = SFH of PRN
	xchg	al,ss:[PSP_PFT][STDOUT]	; AL = previous STDOUT SFH
	mov	ah,STDPRN OR 80h	; AH = handle (see fileOut)
	les	di,[pPrnW]
	stosw				; record the redirection
	LEAVE
	RETURN
ENDPROC	prnOut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileEof (EOF)
;
; Returns -1 (true) if file n (open for INPUT) is at its end (or at a CTRLZ),
; or 0 (false) if not.  For a device that reports how many bytes are waiting
; (eg, COM1; see inCount), it's true if none are, as in MSBASIC.  We have to
; read the next byte of any other device, so we save it for the next read.
;
; Inputs:
;	32-bit return value
;	32-bit file number (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	PREDEF_VARS
;
DEFPROC	fileEof,FAR
	RETVAR	retEof,dword
	ARGVAR	lEofNum,dword
	ENTER
	push	ds
	push	ss
	pop	ds
	mov	ax,[lEofNum].LW
	mov	dl,FM_INPUT OR FM_RANDOM OR FM_DEVICE
	call	getFile			; DS:BX -> slot
	cmp	byte ptr [bx].FS_RLEN,0	; a device?
	jne	fe2			; no
	cmp	byte ptr [bx].FS_STATE,FSS_NEXT ; do we have its next byte?
	je	fe1			; yes (so don't wait for another)
	call	inCount			; AX = # bytes waiting (eg, for COM1)
	jc	fe1			; it doesn't report that
	cmp	ax,1			; carry set if none
	jmp	short fe9
fe1:	call	nextByte		; AL = next byte
	jc	fe9			; there isn't one
	mov	ah,FSS_NEXT
	mov	word ptr [bx].FS_NEXT,ax ; save it for the next read
	jmp	short fe3
fe2:	call	readByte		; AL = next byte
	jc	fe9			; there isn't one
	push	ax
	mov	cx,-1
	mov	dx,cx			; CX:DX = -1
	mov	ax,DOS_HDL_SEEKCUR
	call	fileCall		; seek back over the byte
	pop	ax
fe3:	xor	al,CHR_CTRLZ		; is it a CTRLZ?
	cmp	al,1			; carry set if so
fe9:	sbb	ax,ax
	cwd				; DX:AX = -1 (true) or 0 (false)
	jmp	short fl9		; (fileLoc's frame is the same)
ENDPROC	fileEof

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileLof (LOF)
;
; Returns the size of file n, in bytes.
;
; Inputs:
;	32-bit return value
;	32-bit file number (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	PREDEF_VARS
;
DEFPROC	fileLof,FAR
	RETVAR	retLof,dword
	ARGVAR	lLofNum,dword
	ENTER
	mov	ax,[lLofNum].LW
	call	seekCur			; DX:AX = position (BX = handle)
	push	dx
	push	ax
	sub	cx,cx
	mov	dx,cx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = size
	mov	[retLof].LW,ax
	mov	[retLof].HW,dx
	pop	dx
	pop	cx			; CX:DX = position
	mov	ax,DOS_HDL_SEEKBEG
	int	21h			; restore the position
	LEAVE
	RETURN
ENDPROC	fileLof

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileLoc (LOC)
;
; Returns the last record # used by GET # or PUT # for a random access file,
; or for any other file, the position divided by 128 (as in MSBASIC), except
; for a device that reports how many bytes are waiting (eg, COM1; see
; inCount), which returns that number (at most 255), as MSBASIC does.
;
; Inputs:
;	32-bit return value
;	32-bit file number (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	PREDEF_VARS
;
DEFPROC	fileLoc,FAR
	RETVAR	retLoc,dword
	ARGVAR	lLocNum,dword
	ENTER
	push	ds
	push	ss
	pop	ds
	mov	ax,[lLocNum].LW
	call	seekCur			; DX:AX = position (CL = mode)
	xchg	di,ax			; DX:DI = position
	mov	bx,si			; DS:BX -> slot
	call	inCount			; AX = # bytes waiting (eg, for COM1)
	jc	fl0			; not a device that reports it
	sub	dx,dx
	cmp	ax,255			; more than 255?
	jbe	fl9			; no
	mov	ax,255
	jmp	short fl9
fl0:	xchg	ax,di			; DX:AX = position
	cmp	cl,3			; random access?
	jne	fl1			; no
	mov	ax,word ptr [bx].FS_REC
	sub	dx,dx
	mov	dl,[bx].FS_RECHI
	jmp	short fl9
fl1:	mov	cx,7
fl2:	shr	dx,1
	rcr	ax,1
	loop	fl2			; DX:AX = position / 128
fl9:	mov	[retLoc].LW,ax
	mov	[retLoc].HW,dx
	pop	ds
	LEAVE
	RETURN
ENDPROC	fileLoc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; seekCur
;
; Returns the current position of the specified open file, along with its
; handle, mode, and slot.
;
; Inputs:
;	AX = file number (any mode)
;
; Outputs:
;	DX:AX = file position, BX = handle, CL = mode, SS:SI -> slot
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	fileLoc, fileLof
;
DEFPROC	seekCur
	mov	dl,FM_INPUT OR FM_OUTPUT OR FM_APPEND OR FM_RANDOM OR FM_DEVICE
	call	getFile			; AL = handle, AH = mode
	mov	si,bx
	mov	bl,al
	mov	bh,0			; BX = handle
	push	ax
	sub	cx,cx
	mov	dx,cx
	mov	ax,DOS_HDL_SEEKCUR
	int	21h			; DX:AX = position
	pop	cx
	mov	cl,ch			; CL = mode
	ret
ENDPROC	seekCur

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; inCount
;
; Returns the number of bytes waiting to be read from a device that reports
; it with IOCTL_INSTATUS (eg, COM1; see ddcom_ioctl), including one that's in
; FS_NEXT, but not an LF that nextByte will skip (which we have to read to be
; sure).  Any error other than ERR_BADCMD (a driver without IOCTL_INSTATUS) is
; a runtime error (eg, the end of a TCP connection opened with NOWAIT).
;
; Inputs:
;	DS:BX -> slot (DS = SS)
;
; Outputs:
;	If carry clear, AX = # bytes
;
; Modifies:
;	AX
;
; Called by:
;	fileEof, fileLoc
;
DEFPROC	inCount
	push	dx
	cmp	byte ptr [bx].FS_RLEN,1	; a device (ie, no record length)?
	cmc
	jc	ic9			; no
ic0:	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_INSTATUS
	call	fileCall		; DX = # bytes (if the driver has it)
	jnc	ic1
	cmp	ax,ERR_BADCMD		; does the driver lack IOCTL_INSTATUS?
	stc
	je	ic9			; yes
	jmp	ioctlErr
ic1:	mov	ax,word ptr [bx].FS_NEXT
	cmp	ah,FSS_NEXT
	jb	ic8			; FS_NEXT is empty
	je	ic3			; FS_NEXT has a byte, so count it
	test	dx,dx			; has anything arrived since the CR?
	jz	ic8			; no
	call	readByte		; AL = next byte
	jc	ic8			; (there must be one)
	mov	ah,FSS_NEXT
	cmp	al,CHR_LINEFEED		; the LF of a CRLF?
	jne	ic2			; no, so save it in FS_NEXT
	sub	ax,ax			; yes, so FS_NEXT is empty
ic2:	mov	word ptr [bx].FS_NEXT,ax
	je	ic0			; it was an LF, so ask again (and wait
	dec	dx			; again, if it's a driver that waits)
ic3:	inc	dx
ic8:	xchg	ax,dx			; AX = # bytes
	clc
ic9:	pop	dx
	ret
ENDPROC	inCount

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nextByte
;
; Returns the next byte from an INPUT file or device: the byte in FS_NEXT, if
; there is one; otherwise, we read one, and if it's the LF of a CRLF whose CR
; ended the last item, we skip it (see fileItem).
;
; Inputs:
;	DS:BX -> slot (DS = SS)
;
; Outputs:
;	AL = byte (carry set if none), and FS_NEXT is empty
;
; Modifies:
;	AX
;
; Called by:
;	fileEof, selectInput, strInput
;
DEFPROC	nextByte
	sub	ax,ax
	xchg	ax,word ptr [bx].FS_NEXT
	cmp	ah,FSS_NEXT		; do we already have the byte?
	je	nb9			; yes (carry is clear)
	call	readByte		; AL = byte (AH is unchanged)
	jc	nb9			; there isn't one
	cmp	ax,(FSS_CR SHL 8) OR CHR_LINEFEED
	je	nextByte		; skip the LF of a CRLF
	clc
nb9:	ret
ENDPROC	nextByte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readByte
;
; Reads one byte from an OPEN file.
;
; Inputs:
;	DS:BX -> slot (DS = SS)
;
; Outputs:
;	AL = byte (carry set if none)
;
; Modifies:
;	AL
;
; Called by:
;	fileEof, inCount, nextByte
;
DEFPROC	readByte
	push	cx
	push	dx
	push	ax			; (the byte replaces AL)
	mov	dx,sp			; DS:DX -> byte
	mov	cx,1
	call	fileRead
	pop	ax
	pop	dx
	pop	cx
	ret
ENDPROC	readByte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strInput (INPUT$)
;
; Returns a string of n characters (1-255) read from file f (opened for INPUT,
; or a device opened without FOR, eg, COM1), or if f is 0 (or omitted), from
; the keyboard, without displaying them; as in MSBASIC, every key counts (eg,
; ENTER), and an extended key is a zero followed by its scan code.  Reading
; past the end of a file is an "Input past end" error.
;
; Inputs:
;	32-bit return value
;	32-bit count (popped)
;	32-bit file number (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	FALSE_DATA (the PREDEF_VARS entry for INPUT$ that follows it)
;
DEFPROC	strInput,FAR
	RETVAR	retInput,dword
	ARGVAR	lInCount,dword
	ARGVAR	lInFile,dword
	ENTER
	push	ds
	mov	ax,[lInCount].LW
	mov	dx,[lInCount].HW
	call	getByteArg		; AX = count (0-255)
	xchg	cx,ax			; CX = count
	jcxz	snX			; (it must be 1-255)
	push	ss
	pop	ds
	mov	si,ds:[PSP_HEAP]
	lea	dx,[si].LINEBUF		; DS:DX -> LINEBUF
	mov	ax,[lInFile].LW
	test	ax,ax			; from the keyboard?
	jnz	sn2			; no
	mov	di,dx
	push	cx
sn1:	mov	ah,DOS_TTY_READ
	int	21h			; AL = next key (not displayed)
	mov	[di],al
	inc	di
	loop	sn1
	pop	cx
	jmp	short sn8
sn2:	push	cx
	push	dx
	mov	dl,FM_INPUT OR FM_DEVICE
	call	getFile			; DS:BX -> slot
	pop	dx
	push	dx
	cmp	[bx].FS_STATE,ch	; is FS_STATE set?
	je	sn3			; no
	call	nextByte		; AL = next byte
	jc	sn9			; there isn't one
	mov	si,dx
	mov	[si],al
	inc	dx
	dec	cx			; is that all we need?
	jz	sn4			; yes
sn3:	call	fileRead		; AX = # bytes read
	cmp	ax,cx			; were there enough?
	jb	sn9			; no
sn4:	pop	dx
	pop	cx
sn8:	mov	si,dx			; SS:SI -> characters
	call	newStr			; DX:AX = string
	mov	[retInput]._OFF,ax
	mov	[retInput]._SEG,dx
	pop	ds
	LEAVE
	RETURN
sn9:	mov	al,BERR_INPUTEND	; "Input past end"
	jmp	rtError
snX:	jmp	strIllegal
ENDPROC	strInput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; selectInput
;
; Used by "INPUT #n" and "LINE INPUT #n" to select file n for fileItem, which
; reads the file as needed, starting with an empty LINEBUF, unless we have to
; get a device's next byte first (see nextByte).
;
; Inputs:
;	32-bit file number (popped)
;	16-bit flag (popped): 0 for INPUT #, 1 for LINE INPUT #
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	genInputFile (generated code)
;
DEFPROC	selectInput,FAR
	ARGVAR	lInNum,dword
	ARGVAR	wInLine,word
	ENTER
	push	ds
	push	ss
	pop	ds
	mov	ax,[lInNum].LW
	mov	dl,FM_INPUT OR FM_DEVICE
	call	getFile			; DS:BX -> slot
	mov	di,ds:[PSP_HEAP]
	sub	cx,cx			; CL = FILE_POS, CH = FILE_END
	cmp	[bx].FS_STATE,cl	; is FS_STATE set?
	je	si1			; no
	call	nextByte		; AL = next byte
	jc	si1			; (there isn't one; see fileItem)
	cmp	al,CHR_CTRLZ
	je	sn9			; "Input past end"
	mov	[di].LINEBUF,al		; it's the first byte of the data
	inc	ch
si1:	mov	word ptr [di].FILE_POS,cx
	or	bx,[wInLine]
	mov	[di].FILE_CUR,bx
	pop	ds
	LEAVE
	RETURN
ENDPROC	selectInput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkScrn
;
; Checks for one of the screen's names in SCRN_NAMES.
;
; Inputs:
;	DS:SI -> string (at its length byte)
;
; Outputs:
;	ZF set if the string is "SCRN:" or "CON:" (in any case)
;
; Modifies:
;	AX
;
; Called by:
;	openFile, widthDev
;
DEFPROC	chkScrn
	push	cx
	push	di
	sub	cx,cx
	mov	di,offset SCRN_NAMES
cks1:	push	si
	mov	cl,cs:[di]
	inc	cx			; (the length byte, too)
cks2:	lodsb
	and	al,0DFh			; (see SCRN_NAMES)
	inc	di
	cmp	al,cs:[di-1]
	loope	cks2			; (ZF stays set if every byte matches)
	pop	si
	je	cks9			; a match
	add	di,cx			; DI -> next name
	test	byte ptr cs:[di],80h	; end of SCRN_NAMES?
	jz	cks1			; no
cks9:	pop	di
	pop	cx
	ret
ENDPROC	chkScrn

;
; SCRN_NAMES are the screen's names (each with its length), with each byte
; ANDed with 0DFh, as chkScrn does to every byte of the name (which upper-
; cases the letters): "SCRN:" and "CON:".  CON_NAME is the name that openFile
; opens for either one.
;
SCRN_NAMES	db	5,"SCRN",':' AND 0DFh
		db	4,"CON",':' AND 0DFh
		db	80h		; (end of SCRN_NAMES)
CON_NAME	db	4,"CON:"

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ioctlErr
;
; Converts the DOS error in AL to a BASIC error, using IOCTL_ERRS (see
; fileIoctl), and reports it as a runtime error.  dosCall enters at ie1 with
; SI -> DOS_ERRS, which continues with IOCTL_ERRS.
;
; Inputs:
;	AL = DOS error
;
; Outputs:
;	None (it doesn't return)
;
; Modifies:
;	Any
;
; Called by:
;	dosCall (via ie1), fileIoctl, fileIoctlStr, inCount
;
DEFPROC	ioctlErr
	mov	si,offset IOCTL_ERRS
ie1:	cmp	cs:[si],al		; does the DOS error match?
	je	ie2			; yes
	cmp	byte ptr cs:[si],0	; end of table?
	je	ie2			; yes
	inc	si
	inc	si
	jmp	ie1
ie2:	mov	al,cs:[si+1]		; AL = BASIC error number
	jmp	rtError
ENDPROC	ioctlErr

;
; DOS_ERRS maps the other DOS errors that dosCall may encounter, and then
; continues with IOCTL_ERRS.
;
DOS_ERRS	db	ERR_INVALID,BERR_ILLFUNC, ERR_NOFILE,BERR_NOFILE
		db	ERR_NOPATH,BERR_PATHFILE, ERR_ACCDENIED,BERR_ACCESS
		db	ERR_BADHANDLE,BERR_FILENUM, ERR_SHARE,BERR_ACCESS
		db	ERR_BADDRIVE,BERR_BADDRIVE, ERR_NOMEMORY,BERR_NOMEMORY
IOCTL_ERRS	db	ERR_WRPROTECT,BERR_ACCESS, ERR_NOTREADY,BERR_NOTREADY
		db	ERR_BADCMD,BERR_ILLFUNC, ERR_BADMEDIA,BERR_MEDIA
		db	ERR_NOSECTOR,BERR_MEDIA, 0,BERR_DEVIO

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dosCall (DOS)
;
; Used by "DOS ax[,bx[,cx[,dx|string]]]" to call DOS (INT 21h) with those
; values in AX, BX, CX, and DX, or with DS:DX -> a null-terminated copy of the
; string (in LINEBUF).  The registers that DOS returns are saved in DOS_REGS
; for the DOS function (see getDos), and a failure (carry set) is a runtime
; error: "File not found" (53), "Path/File access error" (75), "Invalid drive"
; (77), "Permission denied" (70), "Bad file number" (52), and "Illegal
; function call" (5) for the corresponding DOS errors, and otherwise the same
; errors as IOCTL #.
;
; Inputs:
;	32-bit AX value (popped)
;	32-bit BX value (popped)
;	32-bit CX value (popped)
;	32-bit DX value or string pointer (popped)
;	16-bit type (popped): VAR_STR (low byte) if DX is a string
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genDosCall
;
DEFPROC	dosCall,FAR
	ARGVAR	lDosAX,dword
	ARGVAR	lDosBX,dword
	ARGVAR	lDosCX,dword
	ARGVAR	lDosDX,dword
	ARGVAR	wDosType,word
	ENTER
	push	ds
	mov	dx,[lDosDX].LW		; DX = value
	cmp	byte ptr [wDosType],VAR_STR ; is it a string?
	jne	dc2			; no
	push	ss
	pop	es
	mov	di,ss:[PSP_HEAP]
	lea	di,[di].LINEBUF
	mov	dx,di			; ES:DX -> LINEBUF
	lds	si,[lDosDX]		; DS:SI -> string
	sub	cx,cx
	test	si,si			; empty string?
	jz	dc1			; yes
	lodsb
	mov	cl,al
	rep	movsb			; copy the string to LINEBUF
dc1:	xchg	ax,cx
	stosb				; and null-terminate it
	les	di,[lDosDX]
	call	releaseStr
	push	ss
	pop	ds			; DS:DX -> string
dc2:	mov	ax,[lDosAX].LW
	mov	bx,[lDosBX].LW
	mov	cx,[lDosCX].LW
	clc				; (utility functions don't clear carry)
	int	21h
	push	bx
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].DOS_REGS[0],ax
	pop	ss:[bx].DOS_REGS[2]
	mov	ss:[bx].DOS_REGS[4],cx
	mov	ss:[bx].DOS_REGS[6],dx	; (carry is unchanged)
	jc	dc8
	pop	ds
	LEAVE
	RETURN
dc8:	mov	si,offset DOS_ERRS
	jmp	ie1
ENDPROC	dosCall

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getDos (DOS)
;
; Returns register n (0 for AX, 1 for BX, 2 for CX, or 3 for DX) as DOS
; returned it to the last DOS statement (see dosCall), from 0 to 65535;
; any other n is an "Illegal function call".
;
; Inputs:
;	32-bit return value
;	32-bit register number (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	PREDEF_VARS
;
DEFPROC	getDos,FAR
	RETVAR	retDos,dword
	ARGVAR	lDosReg,dword
	ENTER
	mov	bx,[lDosReg].LW
	cmp	[lDosReg].HW,0		; is the register number 0-3?
	jne	gdo8			; no
	cmp	bx,3
	ja	gdo8			; no
	add	bx,bx
	mov	si,ss:[PSP_HEAP]
	mov	ax,ss:[si+bx].DOS_REGS
	mov	[retDos].LW,ax
	mov	[retDos].HW,0
	LEAVE
	RETURN
gdo8:	jmp	strIllegal
ENDPROC	getDos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFile
;
; Returns the handle and mode of the specified file, after checking that the
; file is open and that its mode is one of those allowed.
;
; Inputs:
;	AX = file number
;	DL = modes allowed (FM_* bits)
;
; Outputs:
;	AL = handle, AH = mode, SS:BX -> slot (otherwise, a "Bad file number"
;	error if the file isn't open, or a "Bad file mode" error)
;
; Modifies:
;	AX, BX
;
; Called by:
;	fileEof, fileIoctl, fileIoctlStr, fileOut, fileRecord, seekCur,
;	selectInput, setField, strInput
;
DEFPROC	getFile
	call	getSlot
	mov	ax,word ptr ss:[bx].FILE_DATA	; AL = handle, AH = mode
	test	al,al			; is the file open?
	jz	gsX			; no
	push	cx
	mov	cl,ah
	mov	ch,1
	shl	ch,cl			; CH = 1 SHL mode
	test	ch,dl			; is the mode allowed?
	pop	cx
	jz	gfX			; no
	ret
gfX:	mov	al,BERR_FILEMODE	; "Bad file mode"
	jmp	rtError
ENDPROC	getFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSlot
;
; Returns the slot of the specified file number, after checking that the number
; is valid.
;
; Inputs:
;	AX = file number
;
; Outputs:
;	SS:BX -> slot (ie, its FILE_DATA); otherwise, a "Bad file number" error
;
; Modifies:
;	AX, BX
;
; Called by:
;	closeSlot, getFile (also via gsX), openFile
;
DEFPROC	getSlot
	dec	ax
	cmp	ax,FILE_MAX		; is the file number valid?
	jae	gsX			; no
	mov	bx,FILE_SLOT
	push	dx
	mul	bx			; AX = offset of slot
	pop	dx
	xchg	bx,ax
	add	bx,ss:[PSP_HEAP]	; SS:BX.FILE_DATA -> slot
	ret
gsX:	mov	al,BERR_FILENUM		; "Bad file number"
	jmp	rtError
ENDPROC	getSlot

CODE	ENDS

	end
