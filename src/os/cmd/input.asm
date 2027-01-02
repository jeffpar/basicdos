;
; BASIC-DOS INPUT and WRITE Runtime Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for INPUT and LINE INPUT (from the keyboard, or from a
; file selected by selectInput) and WRITE (to the screen, or to a file made
; STDOUT by fileOut), which are part of COMMAND's core, unlike the rest of the
; file I/O functions (see fileio.asm), along with syncFiles, which cleanUpTo
; calls after every command, and strToLong, which converts numeric items when
; there's no FPU driver.
;
; Nothing is buffered between statements: INPUT # and LINE INPUT # read a
; chunk of the file into LINEBUF, take the next item (or line) from it, and
; seek back to the end of that item.  A device can't seek, so its data is read
; only through the end of the item (see fileMore).  INPUT and LINE INPUT (from
; the keyboard) read a line into LINEBUF (see inputLine) and take items from it
; the same way.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	fileio.inc

CODE    SEGMENT

	EXTNEAR	<rtError,newStr,releaseStr,hideCursor,printCRLF,chkStdout>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; inputLine
;
; Used by "INPUT [prompt;|,]var[,var]..." and "LINE INPUT [prompt;]var$" to
; display the prompt (followed by "? " if requested) and read a line from the
; keyboard into LINEBUF, where fileItem then finds the items for each var.
; Missing items are simply empty (or zero), and extra items are ignored, but if
; inputItem and inputDone are loaded, they check INPUT's items, too, and like
; MSBASIC, ask the user to "Redo from start" if they don't match the variables.
;
; Inputs:
;	prompt string (popped)
;	16-bit flags (popped): bit 0 to display "? ", bit 1 for LINE INPUT,
;	bit 8 to stay on the line ("INPUT;")
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genInputLine (generated code)
;
DEFPROC	inputLine,FAR
	ARGVAR	pPrompt,dword
	ARGVAR	wInFlags,word
	ENTER
	push	ds
	lds	si,[pPrompt]		; DS:SI -> prompt
	sub	cx,cx
	test	si,si			; is there one?
	jz	il1			; no
	lodsb
	mov	cl,al
	PRINTF	<"%.*ls">,cx,si,ds
	les	di,[pPrompt]
	call	releaseStr
il1:	test	byte ptr [wInFlags],1	; display "? "?
	jz	il2			; no
	PRINTF	<"? ">
il2:	push	ss
	pop	ds
	mov	bx,ds:[PSP_HEAP]
	lea	dx,[bx].LINEBUF		; DS:DX -> LINEBUF
	mov	word ptr [bx].LINEBUF,254; (INP_MAX = 254, INP_CNT = 0)
	mov	ah,DOS_TTY_INPUT
	int	21h
	call	hideCursor		; (the input displayed it again)
	test	byte ptr [wInFlags+1],1	; "INPUT;"?
	jnz	il3			; yes, so stay on the line
	call	printCRLF
il3:	mov	ax,[wInFlags]
	shr	al,1
	cbw				; AX = 1 for LINE INPUT (and no slot)
	mov	[bx].FILE_CUR,ax
	mov	al,INP_DATA		; the line starts after its length
	mov	ah,[bx].LINEBUF.INP_CNT
	add	ah,al
	mov	word ptr [bx].FILE_POS,ax ; (this sets FILE_END, too)
	mov	[bx].LINEBUF.INP_CNT,','; (see inputItem)
	pop	ds
	LEAVE
	RETURN
ENDPROC	inputLine

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileItem
;
; Used by "INPUT" and "LINE INPUT" (and their # forms) for each variable, to
; get the next item (or line) of the keyboard line read by inputLine, or of
; the file selected by selectInput, as a string; genReadVars then converts it
; to the variable's type, as READ does with DATA items.
;
; As in MSBASIC, leading spaces, tabs, CRs, and LFs are skipped, and an item
; ends at a comma, CR, or LF, or for a numeric variable, a space or tab, too;
; a quoted item ends at its closing quote, and may contain commas.  A line
; (for LINE INPUT #) ends at a CR or LF.  CRLF counts as one delimiter, and
; a CTRLZ marks the end of the file.  Reading past the end of the file is an
; "Input past end" error.
;
; Whatever follows the item in LINEBUF is left for the statement's next item
; (see FILE_POS), unless it's from a file, which we seek back over instead.  A
; device may not have sent the LF of a CRLF yet, so rather than wait for it,
; we set FS_STATE, so that the next read (see nextByte) can skip it.
;
; Inputs:
;	32-bit return value
;	16-bit variable type (popped)
;
; Outputs:
;	32-bit return value updated (the item's string value)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genInput (generated code), genInputFile (generated code), inputItem
;
DEFPROC	fileItem,FAR
	RETVAR	retFI,dword
	ARGVAR	wFIType,word
	LOCVAR	fiEnd,word		; end of the data read
	LOCVAR	fiSlot,word		; slot (0 if the keyboard)
	ENTER
	push	ds
	push	ss
	pop	ds
	mov	bx,ds:[PSP_HEAP]
	lea	si,[bx].LINEBUF
	mov	di,si
	mov	ax,word ptr [bx].FILE_POS
	sub	cx,cx
	xchg	cl,ah			; AX = FILE_POS, CX = FILE_END
	add	si,ax			; SI -> next character
	add	di,cx			; DI -> end of the data
	mov	[fiEnd],di
	sub	cx,cx			; CX = 0 (no item yet)
	mov	ax,[bx].FILE_CUR
	test	al,1			; LINE INPUT?
	jz	fi0			; no
	dec	ax
	mov	[wFIType],cx		; yes, so the type is 0 (see fileScan)
fi0:	mov	[fiSlot],ax
	mov	dx,[wFIType]		; DL = variable type
;
; Skip leading whitespace (unless it's LINE INPUT, which takes everything up
; to the end of the line), and then find the end of the item.
;
fi1:	call	fileMore		; is there any more data?
	jc	fiEOF			; no
	test	dl,dl			; LINE INPUT?
	jz	fi3			; yes
	lodsb
	cmp	al,' '
	je	fi1
	cmp	al,CHR_TAB
	je	fi1
	cmp	al,CHR_RETURN
	je	fi1
	cmp	al,CHR_LINEFEED
	je	fi1
	mov	cx,si			; CX -> start of the item, if it's
	cmp	al,'"'			; a quoted item
	jne	fi2a			; it isn't
fi2:	mov	bx,si			; BX -> end of the item, so far
	call	fileMore
	jc	fi4			; there's no closing quote
	lodsb
	cmp	al,'"'			; closing quote?
	jne	fi2			; no
	mov	dl,VAR_STR		; yes, so skip anything (even spaces)
	push	bx			; up to the delimiter
	call	fileScan
	pop	bx
	jmp	short fi4
;
; There's no more data, which is fine for the keyboard (the item is empty).
;
fiEOF:	cmp	[fiSlot],0		; keyboard?
	je	fi3			; yes
	mov	al,BERR_INPUTEND	; "Input past end"
	jmp	rtError
fi2a:	dec	si
fi3:	mov	cx,si			; CX -> start of the item (or line)
	mov	bx,si
	call	fileScan		; BX -> end of the item
;
; The item is from CX to BX, and SI is at its delimiter (or the end of the
; data), so return the item as a string, and then LINEBUF can be reused.
;
fi4:	push	si
	push	di
	mov	si,cx			; SI -> start of the item
	mov	cx,bx
	sub	cx,si			; CX = length of the item
	call	newStr			; DX:AX = string value
	mov	[retFI]._OFF,ax
	mov	[retFI]._SEG,dx
	pop	di
	pop	si
;
; Consume the delimiter, and if it's a CR, an LF that follows it.
;
	mov	bx,[fiSlot]
	cmp	si,di			; is there a delimiter?
	jae	fi6			; no
	lodsb
	cmp	al,CHR_RETURN
	jne	fi6
	cmp	si,di			; is the next byte here, too?
	jb	fi5			; yes
	cmp	byte ptr [bx].FS_RLEN,0	; a device?
	je	fi7			; yes, so check later (AL = FSS_CR)
	sub	cx,cx			; no, so read some more of the file
	call	fileMore
	jc	fi6
fi5:	cmp	byte ptr [si],CHR_LINEFEED
	jne	fi6
	inc	si
fi6:	mov	al,0
;
; SI is the end of what we used, so if it's a file, seek back over the rest.
;
fi7:	test	bx,bx			; keyboard?
	jz	fi9			; yes
	mov	[bx].FS_STATE,al
	cmp	byte ptr [bx].FS_RLEN,0	; a device?
	je	fi9			; yes
	mov	dx,si
	sub	dx,[fiEnd]		; DX = -(# bytes not used)
	jz	fi9			; none
	mov	di,si			; (nothing is left in LINEBUF)
	mov	cx,-1			; CX:DX = distance
	mov	ax,DOS_HDL_SEEKCUR
	call	fileCall
fi9:	mov	bx,ds:[PSP_HEAP]
	lea	cx,[bx].LINEBUF
	sub	si,cx			; SI = position of the next item
	sub	di,cx			; DI = end of the data
	mov	cx,di
	xchg	ax,si
	mov	ah,cl
	mov	word ptr [bx].FILE_POS,ax ; (this sets FILE_END, too)
	pop	ds
	LEAVE
	RETURN
ENDPROC	fileItem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileScan
;
; Finds the delimiter at the end of an item (or line).
;
; Inputs:
;	CX, SI, DI = the same as fileMore, but CX must be nonzero
;	BX -> end of the item if SI is already at the delimiter
;	DL = variable type (0 for LINE INPUT)
;
; Outputs:
;	BX -> end of the item (without trailing whitespace, unless it's a line)
;	SI -> its delimiter (or SI = DI if there isn't one)
;
; Modifies:
;	AL, BX, SI, DI, ES
;
; Called by:
;	fileItem
;
DEFPROC	fileScan
fs1:	cmp	si,di			; any data left?
	jae	fs8			; no
fs2:	mov	al,[si]
	cmp	al,CHR_RETURN
	je	fs9
	cmp	al,CHR_LINEFEED
	je	fs9
	test	dl,dl			; LINE INPUT?
	jz	fs4			; yes, so nothing else ends it
	cmp	al,','
	je	fs9
	cmp	al,' '
	je	fs3
	cmp	al,CHR_TAB
	jne	fs4
fs3:	cmp	dl,VAR_STR		; string variable?
	jne	fs9			; no (whitespace ends a number)
	inc	si			; yes, but don't include this unless
	jmp	fs1			; there's more to the item
fs4:	inc	si
	mov	bx,si			; BX -> end of the item, so far
	jmp	fs1
fs8:	call	fileMore		; any more data?
	jnc	fs2			; yes
fs9:	ret
ENDPROC	fileScan

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileMore
;
; Checks for more data in LINEBUF, and if there isn't any, reads more from the
; file: up to LINEBUF's 255-byte limit, since fileItem seeks back over what it
; doesn't use.  A device can't do that, so we ask its driver how many bytes we
; can read without going past the end of the item (see IOCTL_INSCAN), and if
; the driver doesn't support that, we read only one byte.  The console returns
; only one line in any case.
;
; Every byte that can end an item is a comma or less, and every byte that can
; end a line is less than a space; anything else that is, too, just ends the
; read early (ie, another read follows).
;
; Inputs:
;	CX = 0 if there's no item yet (ie, LINEBUF can be reused)
;	SI -> next character
;	DI -> end of the data
;	fileItem's stack frame
;
; Outputs:
;	Carry clear if there's more data at SI (and DI is updated), or carry
;	set if not (or if the item has reached LINEBUF's limit)
;
; Modifies:
;	AX, SI, DI, ES
;
; Called by:
;	fileItem, fileScan
;
DEFPROC	fileMore
	cmp	si,di			; any data left?
	cmc
	jnc	fm9			; yes
	push	bx
	push	cx
	push	dx
	mov	bx,ds:[PSP_HEAP]
	lea	dx,[bx].LINEBUF		; DX -> LINEBUF
	mov	bx,[fiSlot]
	cmp	bx,1			; keyboard?
	jb	fm8			; yes, so there's no more (carry set)
	cmp	di,[fiEnd]		; did a CTRLZ end the data?
	jb	fm8			; yes (carry set)
	mov	ax,dx
	add	ax,255
	jcxz	fm1			; there's no item yet, so start over
	mov	dx,di			; DX -> room for more
fm1:	sub	ax,dx			; AX = # bytes of room
	stc
	jz	fm8			; none
	xchg	cx,ax			; CX = # bytes
	cmp	word ptr [bx].FS_RLEN,0	; a device (and not the console)?
	jne	fm3			; no
	push	dx
	mov	ch,cl			; CH = most bytes to read
	mov	cl,','			; CL = highest byte that ends an item
	cmp	byte ptr [wFIType],0	; LINE INPUT?
	jne	fm2			; no
	mov	cl,' '-1		; yes
fm2:	mov	dx,1			; (DX is unchanged if this fails)
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_INSCAN
	call	fileCall		; DX = # bytes
	mov	cx,dx
	pop	dx
fm3:	call	fileRead		; AX = # bytes read
	mov	si,dx			; SI -> data
	mov	di,dx
	add	di,ax
	mov	[fiEnd],di		; save the end of the data
	xchg	cx,ax
	mov	di,si
	push	ss
	pop	es
	mov	al,CHR_CTRLZ
	repne	scasb			; any CTRLZ?
	jne	fm4			; no (DI -> end of the data)
	dec	di			; yes (DI -> CTRLZ)
fm4:	cmp	si,di
	cmc				; carry set if there's no data
fm8:	pop	dx
	pop	cx
	pop	bx
fm9:	ret
ENDPROC	fileMore

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileRead
;
; Reads from an OPEN file.  An error is treated like the end of the file,
; except for a general failure (eg, a COM port whose input buffer overflowed;
; see ddcom_read), which is a "Device I/O error".
;
; Inputs:
;	DS:BX -> slot
;	CX = # bytes
;	DS:DX -> buffer
;
; Outputs:
;	AX = # bytes read (carry set if none)
;
; Modifies:
;	AX
;
; Called by:
;	fileMore, readByte, strInput
;
DEFPROC	fileRead
	mov	ah,DOS_HDL_READ
	call	fileCall
	jnc	frd1
	cmp	al,ERR_GENFAIL		; was any input lost?
	je	frd2			; yes
	sub	ax,ax
frd1:	cmp	ax,1
	ret
frd2:	mov	al,BERR_DEVIO		; "Device I/O error"
	jmp	rtError
ENDPROC	fileRead

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileCall
;
; Calls DOS with the handle of an OPEN file.
;
; Inputs:
;	DS:BX -> slot
;	AX = function (and any other registers that it needs, except BX)
;
; Outputs:
;	As for the function (including the carry flag)
;
; Modifies:
;	As for the function (BX is preserved)
;
; Called by:
;	fileEof, fileItem, fileMore, fileRead, inCount
;
DEFPROC	fileCall
	push	bx
	mov	bl,[bx].FILE_DATA
	mov	bh,0			; BX = handle
	int	21h
	pop	bx
	ret
ENDPROC	fileCall

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; writeValue
;
; Used by "WRITE [#n,]" for each value: numbers are written without leading
; or trailing spaces, strings are written in quotes, and the values are
; separated by commas, ending with CRLF after the last one.
;
; Inputs:
;	value (popped): 32-bit VAR_LONG, or a far pointer to a VAR_STR
;	or VAR_DOUBLE
;	16-bit type of the value (popped)
;	16-bit flag (popped): zero if more values follow
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genWrite (generated code)
;
DEFPROC	writeValue,FAR
	ARGVAR	wvValue,dword
	ARGVAR	wvType,word
	ARGVAR	wvLast,word
	ENTER
	push	ds
	mov	ax,[wvValue]._OFF
	mov	dx,[wvValue]._SEG
	mov	cx,[wvType]		; CL = type
	cmp	cl,VAR_LONG
	jne	wv1
	PRINTF	<"%ld">,ax,dx		; DX:AX = 32-bit value
	jmp	short wv8
wv1:	cmp	cl,VAR_DOUBLE
	jne	wv2
	PRINTF	<"%f">,ax,dx		; DX:AX -> double
	jmp	short wv8
wv2:	xchg	si,ax
	mov	ds,dx			; DS:SI -> string
	sub	cx,cx
	test	si,si			; empty string?
	jz	wv3			; yes
	lodsb
	mov	cl,al			; CX = length
wv3:	PRINTF	<34,"%.*ls",34>,cx,si,ds
	les	di,[wvValue]
	call	releaseStr
wv8:	cmp	byte ptr [wvLast],0	; more values?
	jnz	wv9			; no
	PRINTF	<",">
	jmp	short wv10
wv9:	call	printCRLF
	call	chkStdout		; report any error
wv10:	pop	ds
	LEAVE
	RETURN
ENDPROC	writeValue

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; syncFiles
;
; Called by cleanUpTo after it closes the handles that a command opened, so
; that any OPEN file whose handle was closed is marked closed, too.
;
; Inputs:
;	SS:BX -> CMDHEAP
;
; Outputs:
;	None
;
; Modifies:
;	CX, SI, DI
;
; Called by:
;	cleanUp
;
DEFPROC	syncFiles
	lea	si,[bx].FILE_DATA
	mov	cx,FILE_MAX
sf1:	mov	di,ss:[si]
	and	di,0FFh			; DI = handle (0 if none)
	cmp	byte ptr ss:[PSP_PFT][di],SFH_NONE
	jne	sf2
	mov	ss:[si],ch		; zero the handle (CH is zero)
sf2:	add	si,FILE_SLOT
	loop	sf1
	ret
ENDPROC	syncFiles

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strToLong
;
; Converts a string value to a long, for READ and INPUT when there's no FPU
; driver (and therefore no doubles, which VAL requires).
;
; Inputs:
;	32-bit return value
;	string value (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genReadVars (generated code)
;
DEFPROC	strToLong,FAR
	RETVAR	retLong,dword
	ARGVAR	pLongStr,dword
	ENTER
	push	ds
	sub	ax,ax
	cwd				; DX:AX = 0
	lds	si,[pLongStr]
	test	si,si			; empty string?
	jz	stl9			; yes
	lodsb
	mov	cl,al
	mov	ch,0			; DS:SI -> string, CX = length
	mov	bl,10
	DOSUTIL	ATOI32			; DX:AX = value
	les	di,[pLongStr]
	call	releaseStr
stl9:	mov	[retLong].LW,ax
	mov	[retLong].HW,dx
	pop	ds
	LEAVE
	RETURN
ENDPROC	strToLong

CODE	ENDS

	end
