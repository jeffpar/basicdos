;
; BASIC-DOS File I/O Runtime Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for CLOSE, DOS, INPUT #, IOCTL #, KEY n, LINE INPUT #,
; LPRINT, OPEN, PRINT #, WIDTH device, and WRITE # (see genfile.asm), and for
; the DOS, EOF, INPUT$, IOCTL$, LOC, LOF, and LPOS functions (FIELD, GET #,
; PUT #, LSET, RSET, the MID$ statement, and the CVD, CVI, CVL, MKD$, MKI$,
; and MKL$ functions are in filerec.asm).
; Like genfile.asm, this is outside COMMAND's core (see CMD.LRF), unlike the
; INPUT, LINE INPUT, and WRITE functions that files share with the keyboard
; and screen (see input.asm).
;
; See fileio.inc for the slot that each OPEN file has in FILE_DATA.
;
; Nothing is buffered between statements: GET # and PUT # build each record
; in LINEBUF, and INPUT # and LINE INPUT # take their items from LINEBUF, too
; (see fileItem), so there's nothing to discard (or keep in sync) when another
; command or program runs.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	fileio.inc

CODE    SEGMENT

	EXTNEAR	<rtError,allocStr,releaseStr,openMode,strIllegal>
	EXTNEAR	<getByteArg,newStr,setWidth,evUser>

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
	cmp	cl,3			; random access?
	jne	of2			; no
	push	ax
	push	bx
	xchg	bx,ax			; BX = handle
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDATA
	int	21h			; DL bit 7 is set for a device
	pop	bx
	pop	ax
	jc	of2
	test	dl,80h			; a device?
	jz	of2			; no
	inc	cx			; yes, so it's mode 4 (FM_DEVICE)
of2:	mov	ah,cl
	mov	word ptr ss:[bx].FILE_DATA,ax	; record the handle and mode
	mov	ax,[lRecLen].LW
	mov	word ptr ss:[bx].FS_RLEN,ax	; record length
	sub	ax,ax
	mov	word ptr ss:[bx].FS_REC,ax	; no records used yet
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
; failed close is a "Device I/O error", or "Disk full" if there was no room for
; what PRINT # or WRITE # wrote (since writes to STDOUT don't report errors).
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
	cmp	al,ERR_DISKFULL
	mov	al,BERR_DISKFULL	; "Disk full"
	je	cs8
	mov	al,BERR_DEVIO		; "Device I/O error"
cs8:	jmp	rtError
cs9:	ret
ENDPROC	closeSlot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileOut
;
; Used by "PRINT #n" and "WRITE #n" to make file n STDOUT (like redirOut,
; which does the same for ":>"), until redirEnd restores STDOUT; we record the
; file's handle for redirEnd with bit 7 set, so that it leaves the file open
; and checks for a printer error instead (see chkOut).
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
; until redirEnd restores STDOUT (and checks for a printer error).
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
; selectInput
;
; Used by "INPUT #n" and "LINE INPUT #n" to select file n for fileItem.
;
; Inputs:
;	32-bit file number (popped)
;	16-bit flag (popped): 0 for INPUT #, 1 for LINE INPUT #
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	genInputFile
;
DEFPROC	selectInput,FAR
	ARGVAR	lInNum,dword
	ARGVAR	wInLine,word
	ENTER
	mov	ax,[lInNum].LW
	mov	dl,FM_INPUT OR FM_DEVICE
	call	getFile			; AL = handle
	mov	cx,[wInLine]
	mov	ah,cl
	mov	bx,ss:[PSP_HEAP]
	mov	word ptr ss:[bx].FILE_CUR,ax
	LEAVE
	RETURN
ENDPROC	selectInput

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileEof (EOF)
;
; Returns -1 (true) if file n (open for INPUT) is at its end (or at a CTRLZ),
; or 0 (false) if not.  For a device that reports how many bytes are waiting
; (eg, COM1; see inCount), it's true if none are, as in MSBASIC.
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
	mov	ax,[lEofNum].LW
	mov	dl,FM_INPUT OR FM_RANDOM OR FM_DEVICE
	call	getFile			; AL = handle
	mov	bl,al
	mov	bh,0			; BX = handle
	call	inCount			; AX = # bytes waiting (eg, for COM1)
	jc	fe0			; not a device that reports it
	cmp	ax,1			; carry set if none
	sbb	dx,dx			; DX = -1 (true) if none
	jmp	short fe9
fe0:	push	ss
	pop	ds
	push	ax			; (room for one byte)
	mov	dx,sp			; DS:DX -> room
	mov	cx,1
	mov	ah,DOS_HDL_READ
	int	21h			; read the next byte, if any
	pop	cx			; CL = byte
	mov	dx,-1			; DX = -1 (true)
	jc	fe9			; (treat an error like the end)
	dec	ax			; was a byte read?
	jnz	fe9			; no
	push	cx
	mov	cx,dx			; CX:DX = -1
	mov	ax,DOS_HDL_SEEKCUR
	int	21h			; yes, so seek back over it
	pop	cx
	mov	dx,-1
	cmp	cl,CHR_CTRLZ		; was it a CTRLZ?
	je	fe9			; yes
	inc	dx			; no, so DX = 0 (false)
fe9:	mov	[retEof].LW,dx
	mov	[retEof].HW,dx
	pop	ds
	LEAVE
	RETURN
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
;	AX, BX, CX, DX, DI
;
; Called by:
;	PREDEF_VARS
;
DEFPROC	fileLoc,FAR
	RETVAR	retLoc,dword
	ARGVAR	lLocNum,dword
	ENTER
	mov	ax,[lLocNum].LW
	call	seekCur			; DX:AX = position (CL = mode)
	xchg	di,ax			; DX:DI = position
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
	mov	bx,si
	mov	ax,word ptr ss:[bx].FS_REC
	sub	dx,dx
	mov	dl,ss:[bx].FS_RECHI
	jmp	short fl9
fl1:	mov	cx,7
fl2:	shr	dx,1
	rcr	ax,1
	loop	fl2			; DX:AX = position / 128
fl9:	mov	[retLoc].LW,ax
	mov	[retLoc].HW,dx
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
; it with IOCTL_INSTATUS (eg, COM1; see ddcom_ioctl).  Any error other than
; ERR_BADCMD (a driver without IOCTL_INSTATUS) is a runtime error (eg, the
; end of a TCP connection opened with NOWAIT).
;
; Inputs:
;	BX = handle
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
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETDATA
	int	21h			; DL bit 7 is set for a device
	jc	ic9
	shl	dl,1			; is it a device?
	cmc
	jc	ic9			; no
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_INSTATUS
	int	21h			; DX = # bytes (if the driver has it)
	jnc	ic8
	cmp	ax,ERR_BADCMD		; does the driver lack IOCTL_INSTATUS?
	stc
	je	ic9			; yes
	jmp	ioctlErr
ic8:	xchg	ax,dx
ic9:	pop	dx
	ret
ENDPROC	inCount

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
sn2:	push	dx
	mov	dl,FM_INPUT OR FM_DEVICE
	call	getFile			; AL = handle
	pop	dx
	mov	bl,al
	mov	bh,0			; BX = handle
	mov	ah,DOS_HDL_READ
	int	21h			; AX = # bytes read
	jc	sn9
	cmp	ax,cx			; were there enough?
	jb	sn9			; no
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
; keyDef
;
; Used by "KEY n,string", which in MSBASIC makes function key n (1-10) type
; the string.  BASIC-DOS doesn't assign strings to the function keys (they
; always return their key codes, as they do after KEY n,"" in MSBASIC), so we
; only check the key number.  For keys 15-20, which ON KEY(n) can trap, the
; string's two characters are the key's states and scan code (see evUser).
;
; Inputs:
;	32-bit key number (popped)
;	string value (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genKeyDef, widthDev (via kdX)
;
DEFPROC	keyDef,FAR
	ARGVAR	lKeyNum,dword
	ARGVAR	pKeyStr,dword
	ENTER
	les	di,[pKeyStr]
	sub	cx,cx			; CX = 0 (not two characters)
	test	di,di			; an empty string?
	jz	kd1			; yes
	cmp	byte ptr es:[di],2	; two characters?
	jne	kd1			; no
	mov	cx,es:[di+1]		; CX = the two characters
kd1:	call	releaseStr
	mov	ax,[lKeyNum].LW
	mov	dx,[lKeyNum].HW
	call	getByteArg		; AX = key number (0-255)
	dec	ax
	cmp	ax,10			; is it 1-10?
	jb	kd9			; yes
	sub	ax,14			; is it 15-20?
	cmp	ax,6
	jae	kdX			; no
	jcxz	kdX			; (it needs two characters)
	call	evUser			; (see evhelp.asm)
kd9:	LEAVE
	RETURN
kdX:	jmp	strIllegal
ENDPROC	keyDef

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; widthDev
;
; Used by "WIDTH device,width", where device is a string (eg, "COM1:"): for
; the screen ("CON:" or "SCRN:"), it's the same as WIDTH width (see setWidth);
; BASIC-DOS doesn't insert line breaks in any other device's output, so for
; any other device, we only check that the width is 1-255 (where 255, as in
; MSBASIC, means that lines are never broken).
;
; Inputs:
;	string value (popped)
;	32-bit width (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genWidthDev
;
DEFPROC	widthDev,FAR
	ARGVAR	pDev,dword
	ARGVAR	lDevWidth,dword
	ENTER
	push	ds
	sub	cx,cx
	lds	si,[pDev]		; DS:SI -> device name
	test	si,si			; empty string?
	jz	wd1			; yes
	call	chkScrn			; the screen?
	jne	wd1			; no
	inc	cx			; CX = 1 for the screen
wd1:	les	di,[pDev]
	call	releaseStr
	pop	ds
	jcxz	wd2
	push	[lDevWidth].HW
	push	[lDevWidth].LW
	push	cx			; (1 argument; see getArgs)
	push	cs
	call	near ptr setWidth	; WIDTH "CON:",n is WIDTH n
	jmp	short wd9
wd2:	mov	ax,[lDevWidth].LW
	mov	dx,[lDevWidth].HW
	call	getByteArg		; AX = width (0-255)
	test	ax,ax			; is it 1-255?
	jz	kdX			; no
wd9:	LEAVE
	RETURN
ENDPROC	widthDev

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
; fileIoctl
;
; Used by "IOCTL [#]n,code[,value|string[,value]]" to send an IOCTL request
; (DOS_HDL_IOCTL) to the device or volume open as file n (see genIoctl).
; A failure is a runtime error: "Permission denied" (70) for a write-protect
; error, "Disk not ready" (71), "Disk media error" (72) for unknown media or
; a sector not found, "Illegal function call" (5) for a request the driver
; doesn't support, and otherwise "Device I/O error" (57).
;
; Inputs:
;	32-bit file number (popped)
;	32-bit IOCTL code (popped)
;	32-bit value or string pointer (popped)
;	32-bit second value (popped)
;	16-bit type (popped): VAR_STR (low byte) if the first value is a string
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genIoctl
;
DEFPROC	fileIoctl,FAR
	ARGVAR	lIoNum,dword
	ARGVAR	lIoCode,dword
	ARGVAR	lIoCX,dword
	ARGVAR	lIoDX,dword
	ARGVAR	wIoType,word
	ENTER
	push	ds
	mov	ax,[lIoNum].LW
	mov	dl,FM_INPUT OR FM_OUTPUT OR FM_APPEND OR FM_RANDOM OR FM_DEVICE
	call	getFile			; AL = handle
	mov	bl,al
	mov	bh,0			; BX = handle
	mov	cx,[lIoCX].LW		; CX = first value
	cmp	byte ptr [wIoType],VAR_STR ; is the first value a string?
	jne	io1			; no
	lds	si,[lIoCX]		; yes, DS:SI -> string
	sub	cx,cx
	test	si,si			; empty string?
	jz	io1			; yes
	lodsb
	mov	cl,al			; CX = length, DS:SI -> data
io1:	mov	dx,[lIoDX].LW		; DX = second value
	mov	ax,[lIoCode].LW
	mov	ah,DOS_HDL_IOCTL
	int	21h
	pushf
	push	ax
	cmp	byte ptr [wIoType],VAR_STR
	jne	io2
	les	di,[lIoCX]
	call	releaseStr
io2:	pop	ax
	popf
	jc	io8
	pop	ds
	LEAVE
	RETURN
io8:	jmp	ioctlErr
ENDPROC	fileIoctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileIoctlStr (IOCTL$)
;
; Used by "IOCTL$(n,code[,value])" to send an IOCTL request to the device or
; volume open as file n, with LINEBUF as the request's data (CX = 255 and DX =
; value), and return the data the driver stored there as a string, using the
; count it returned in DX (eg, a PARTINFO from IOCTL_GETPART); an empty string
; means the driver returned nothing.  Errors are reported as for IOCTL #.
;
; Inputs:
;	32-bit return value
;	32-bit file number (popped)
;	32-bit IOCTL code (popped)
;	32-bit value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	FALSE_DATA (the PREDEF_VARS entry for IOCTL$ that follows it)
;
DEFPROC	fileIoctlStr,FAR
	RETVAR	retIoctl,dword
	ARGVAR	lIsNum,dword
	ARGVAR	lIsCode,dword
	ARGVAR	lIsVal,dword
	ENTER
	push	ds
	mov	ax,[lIsNum].LW
	mov	dl,FM_INPUT OR FM_OUTPUT OR FM_APPEND OR FM_RANDOM OR FM_DEVICE
	call	getFile			; AL = handle
	mov	bl,al
	mov	bh,0			; BX = handle
	mov	si,ss:[PSP_HEAP]
	lea	si,[si].LINEBUF
	push	ss
	pop	ds			; DS:SI -> LINEBUF
	mov	cx,255			; CX = its length
	mov	dx,[lIsVal].LW
	mov	ax,[lIsCode].LW
	mov	ah,DOS_HDL_IOCTL
	int	21h			; DX = # bytes stored
	jc	ioctlErr
	sub	ax,ax
	mov	[retIoctl]._OFF,ax
	mov	[retIoctl]._SEG,ax	; return an empty string
	cmp	dx,255
	jbe	is1
	mov	dx,255
is1:	mov	cx,dx			; CX = # bytes (1-255)
	jcxz	is9			; none
	call	allocStr		; ES:DI -> new string
	mov	[retIoctl]._OFF,di
	mov	[retIoctl]._SEG,es
	inc	di
	rep	movsb			; copy the data from LINEBUF
is9:	pop	ds
	LEAVE
	RETURN
ENDPROC	fileIoctlStr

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
gdo8:	mov	al,BERR_ILLFUNC		; "Illegal function call"
	jmp	rtError
ENDPROC	getDos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getLpos (LPOS)
;
; Returns the printer's current column (starting at 1), which PRN (LPT1)
; reports like the console's cursor position (see IOCTL_GETPOS); 1 if there's
; no printer.  As in early versions of BASICA, the argument is ignored.
;
; Inputs:
;	32-bit return value
;	32-bit arg (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	pv4 (the PREDEF_VARS entry for LPOS)
;
DEFPROC	getLpos,FAR
	RETVAR	retLpos,dword
	ARGVAR	lLpos,dword
	ENTER
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETPOS
	mov	bx,STDPRN
	int	21h			; DL = column (if there's a printer)
	jnc	glp1
	sub	dx,dx
glp1:	mov	al,dl
	mov	ah,0
	inc	ax
	mov	[retLpos].LW,ax
	mov	[retLpos].HW,0
	LEAVE
	RETURN
ENDPROC	getLpos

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
