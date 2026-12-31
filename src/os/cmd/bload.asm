;
; BASIC-DOS BLOAD, BSAVE, and OUT Statements, INP Function, and PEEK Support
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; BLOAD and BSAVE read and write MSBASIC's memory image files: a 7-byte
; header (see BSV_*), the bytes of the memory, and an end-of-file character.
; The memory is in the DEF SEG segment, with the limits that PEEK and POKE
; have (see defSeg and getSeg), and what those need to know about the console's
; own video memory is here, too (see getFrame, getOwn,
; and getMem).
; This module is linked after INIT.OBJ (see CMD.LRF), so if only the core was
; loaded, genCommands reports "Not enough memory" for either statement.
;
	DOSFUNC equ 1
	GFXDEFS equ 1
	include	cmd.inc
	include	bios.inc
	include	gen.inc

CODE    SEGMENT

	EXTNEAR	<chkWord,defSeg,defSegBasic,genCallCS,genLong,genLongs>
	EXTNEAR	<callMem,genPushImmLong,ioctlCon>
	EXTWORD	<CODE_DS>
	EXTNEAR	<genStr,getSeg,releaseStr,rtError,rtOpenErr,strIllegal>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;
; The header of a memory image file
;
BSV_ID		equ	0	; signature (BSVID)
BSV_SEG		equ	1	; segment of the memory
BSV_OFF		equ	3	; and its offset
BSV_LEN		equ	5	; length of the memory
BSV_SIZE	equ	7

BSVID		equ	0FDh

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genBload
;
; Generate code for "BLOAD file[,offset]".  Without an offset, the code
; pushes 65536, which no offset can be (see bload).
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (BLOAD)
;
DEFPROC	genBload
	call	genStr			; push the filename
	jc	gbl9
	cmp	al,','			; is there an offset?
	jne	gbl1			; no
	call	genLong			; yes, so push it
	jnc	gbl2
gbl9:	ret
gbl1:	GENPUSH	1,0
gbl2:	GENCALL	bload
	ret
ENDPROC	genBload

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genBsave
;
; Generate code for "BSAVE file,offset,length".
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (BSAVE)
;
DEFPROC	genBsave
	call	genStr			; push the filename
	jc	gbs9
	cmp	al,','
	stc
	jne	gbs9
	mov	si,offset bsave
gbs2:	mov	cl,2
	jmp	genLongs		; push the offset and the length
gbs9:	ret
ENDPROC	genBsave

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genOut
;
; Generate code for "OUT port,value".
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (OUT)
;
DEFPROC	genOut
	mov	si,offset outPort
	jmp	gbs2
ENDPROC	genOut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; inPort (INP)
;
; Returns the byte at an I/O port (see portIO).
;
; Inputs:
;	32-bit return value
;	32-bit port (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	PREDEF_VARS (INP)
;
DEFPROC	inPort,FAR
	RETVAR	retInp,dword
	ARGVAR	inpPort,dword
	ENTER
	mov	ax,[inpPort].LW
	mov	bx,[inpPort].HW
	mov	cl,7			; CL = 7 to read
	call	portIO
	mov	[retInp].LW,ax
	mov	[retInp].HW,0
	LEAVE
	RETURN
ENDPROC	inPort

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; outPort
;
; Used by "OUT port,value" to write value (0-255) to an I/O port (see portIO).
;
; Inputs:
;	2 32-bit args on stack
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	genOut
;
DEFPROC	outPort,FAR
	pop	si
	pop	di			; DI:SI = return address
	pop	cx
	pop	dx			; DX:CX = value
	pop	ax
	pop	bx			; BX:AX = port
	push	di
	push	si
	or	dl,ch
	or	dl,dh			; is the value 0-255?
	jnz	pio8			; no
	mov	ch,cl
	mov	cl,8			; CL = 8 to write CH
	call	portIO
	ret
ENDPROC	outPort

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; portIO
;
; Reads or writes a port: directly in real mode (or at ring 0), and otherwise
; with the console's IOCTL_GETMODE, which has the same CL, and does that only
; for its own video adapter's ports, while the console has the screen.  Any
; other port (or a console with no adapter) is an "Illegal function call".
;
; Inputs:
;	BX:AX = port (32-bit value; see chkWord)
;	CL = 7 to read, or 8 to write CH
;
; Outputs:
;	AX = byte read, if any
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	inPort, outPort
;
DEFPROC	portIO
	call	chkWord
	xchg	dx,ax			; DX = port
	mov	ax,cs
	cmp	ax,cs:[CODE_DS]		; real mode?
	je	pio1			; yes
	test	al,3			; ring 0?
	jz	pio1			; yes
	call	errMode			; AX = byte read
	jnc	pio9
pio8:	jmp	strIllegal
pio1:	mov	al,ch
	cmp	cl,7			; read?
	je	pio2			; yes
	out	dx,al
	ret
pio2:	in	al,dx
	mov	ah,0
pio9:	ret
ENDPROC	portIO

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; errMode
;
; Issues the console's IOCTL_GETMODE, using STDERR, since PRINT # and :>
; redirect STDOUT while they evaluate their values.
;
; Inputs:
;	CL, CH, DX = IOCTL_GETMODE inputs
;
; Outputs:
;	AX = result, if carry is clear
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	peekBios, portIO
;
DEFPROC	errMode
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETMODE
	mov	bx,STDERR
	int	21h
	xchg	ax,dx
	ret
ENDPROC	errMode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; peekBios
;
; The BIOS data's video fields (eg, the mode at 449h) describe whichever
; console used the BIOS last, so for a byte of the BIOS data from EQUIP_FLAG
; up to CRT_MODE_SET (which includes them all), PEEK asks the console for
; its own (see IOCTL_GETMODE); a console that can't say (eg, a terminal)
; leaves the byte as it is.  A POKE there is still ignored in protected
; mode, since the BIOS data is read-only (see pokeByte).
;
; Inputs:
;	AX = byte at DEF SEG:offset
;	BX = offset
;
; Outputs:
;	AX = that byte, or the console's, if it's one of those
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	peekByte
;
DEFPROC	peekBios
	mov	dx,bx			; DX = offset
	mov	bx,ss:[PSP_HEAP]
	mov	bx,ss:[bx].PEEK_SEG.HW
	not	bx			; BX = DEF SEG segment (see defSeg)
;
; Only segments up to 46h reach those fields (the last one ends at 465h),
; so a segment above that can be skipped, and shifting one that isn't gives
; its address without losing any bits.
;
	cmp	bx,(BIOS_DATA + offset CRT_MODE_SET - offset RS232_BASE) SHR 4
	ja	pbs9			; not those fields
	push	cx
	mov	cl,4
	shl	bx,cl
	add	dx,bx			; DX = address
	jc	pbs8			; past 64K
	sub	dx,BIOS_DATA + offset EQUIP_FLAG - offset RS232_BASE
	cmp	dx,offset CRT_MODE_SET - offset EQUIP_FLAG
	jae	pbs8			; not those fields
	add	dx,offset EQUIP_FLAG - offset RS232_BASE
	push	ax
	mov	cl,3			; DX = offset in the BIOS data
	call	errMode			; AX = the console's byte
	pop	dx
	jnc	pbs8
	xchg	ax,dx			; (the console can't say)
pbs8:	pop	cx
pbs9:	ret
ENDPROC	peekBios

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bload
;
; Used by "BLOAD file[,offset]", which loads a memory image file at DEF
; SEG:offset, or, without an offset, at the segment and offset that it was
; saved from (see blImage).  As with POKE, memory that can't be written (see
; getSeg) is left as it is.
;
; An error is a runtime error, as for OPEN (see openFile): "Bad file mode"
; if the file isn't a memory image, or "Input past end" if it's shorter than
; its header says.
;
; Inputs:
;	string value (popped)
;	32-bit offset (popped), or 65536 if there was none
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genBload
;
DEFPROC	bload,FAR
	ARGVAR	blName,dword
	ARGVAR	blOff,dword
	ENTER
	push	ds			; (the program's)
	cmp	[blOff].HW,1		; was an offset given?
	je	bl1			; no
	mov	ax,[blOff].LW
	mov	bx,[blOff].HW
	call	chkWord			; yes, so it must be a valid one
bl1:	les	di,[blName]
	call	bsName			; DS:DX -> the filename
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	bl8
	xchg	bx,ax			; BX = handle
	mov	di,ds:[PSP_HEAP]
	push	[di].PEEK_SEG.LW	; save DEF SEG (see blImage)
	push	[di].PEEK_SEG.HW
	push	di
	call	blImage			; AL = error # (0 if none)
	pop	di
	pop	[di].PEEK_SEG.HW
	pop	[di].PEEK_SEG.LW
	call	bsClose
	pop	ds
	LEAVE
	RETURN
bl8:	jmp	rtOpenErr
ENDPROC	bload

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; blImage (bload internal function, using its frame)
;
; Reads a memory image file's header and then its memory.
;
; Inputs:
;	BX = handle
;	DS:DX -> LINEBUF (DS = SS)
;
; Outputs:
;	AL = error # (0 if none)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	bload
;
DEFPROC	blImage
	mov	cx,BSV_SIZE
	mov	ah,DOS_HDL_READ
	int	21h			; read the header
	jc	bli7
	mov	si,dx			; SI -> header
	cmp	ax,cx
	jne	bli8
	cmp	byte ptr [si].BSV_ID,BSVID
	jne	bli8			; it's not a memory image
	mov	di,[blOff].LW		; DI = offset
	cmp	[blOff].HW,1		; was an offset given?
	jne	bli1			; yes
;
; No, so the memory returns to the segment and offset that it was saved
; from: defSeg selects the segment (and bload restores DEF SEG afterwards).
; BASIC's own segment is saved as FFFFh (see bsave), which isn't where it is.
;
	mov	di,[si].BSV_OFF
	push	bx
	push	si
	mov	ax,[si].BSV_SEG
	cmp	ax,-1			; saved from BASIC's own segment?
	jne	bli0			; no
	push	cs
	call	defSegBasic		; yes, so that's where it returns
	jmp	short bli0a
bli0:	sub	cx,cx
	push	cx
	push	ax			; (a 32-bit arg)
	push	cs
	call	defSeg
bli0a:	pop	si
	pop	bx
bli1:	mov	cx,[si].BSV_LEN
	jcxz	bli5			; no memory
	dec	cx
	mov	ax,di
	add	ax,cx			; AX = offset of the last byte
	jc	bli6			; which must be in the segment
	push	bx
	pushf				; (see getSeg)
	call	getSeg			; ES = segment
	lahf
	popf
	sahf
	pop	bx
	jc	bli5			; past its end, or read-only, so
	jnz	bli5			; nothing is loaded (see pokeByte)
	inc	cx			; CX = length
	push	ds
	push	es
	pop	ds
	mov	dx,di			; DS:DX -> the memory
	mov	ah,DOS_HDL_READ
	int	21h
	pop	ds
	jc	bli7
	cmp	ax,cx			; was all of it there?
	mov	al,BERR_INPUTEND	; "Input past end"
	jb	bli9			; no
bli5:	mov	al,0
bli9:	ret
bli6:	mov	al,BERR_ILLFUNC		; "Illegal function call"
	ret
bli7:	mov	al,BERR_DEVIO		; "Device I/O error"
	ret
bli8:	mov	al,BERR_FILEMODE	; "Bad file mode"
	ret
ENDPROC	blImage

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bsave
;
; Used by "BSAVE file,offset,length", which saves length bytes at DEF
; SEG:offset in a memory image file.  All of the memory must be in the
; segment (see getSeg).  An error is a runtime error, as for OPEN (see
; openFile), and a short write is "Disk full".
;
; Inputs:
;	string value (popped)
;	32-bit offset (popped)
;	32-bit length (popped)
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genBsave
;
DEFPROC	bsave,FAR
	ARGVAR	bsFile,dword
	ARGVAR	bsOff,dword
	ARGVAR	bsLen,dword
	ENTER
	push	ds			; (the program's)
	mov	ax,[bsLen].LW
	mov	bx,[bsLen].HW
	call	chkWord
	xchg	cx,ax			; CX = length
	mov	ax,[bsOff].LW
	mov	bx,[bsOff].HW
	call	chkWord
	jcxz	bs1
	dec	cx
	add	ax,cx			; AX = offset of the last byte
	jc	bs7			; which must be in the segment
bs1:	pushf				; (see getSeg)
	call	getSeg			; ES = segment
	lahf
	popf
	sahf
	jc	bs7
	push	es
	les	di,[bsFile]
	call	bsName			; DS:DX -> the filename
	mov	ah,DOS_HDL_CREATE
	sub	cx,cx
	int	21h
	pop	es
	jc	bs8
	xchg	bx,ax			; BX = handle
;
; Build the header in LINEBUF, with DEF SEG's segment (which PEEK_SEG stores
; NOT; see defSeg).
;
	mov	si,dx
	mov	di,ds:[PSP_HEAP]
	mov	ax,[di].PEEK_SEG.HW
	not	ax
	mov	byte ptr [si].BSV_ID,BSVID
	mov	[si].BSV_SEG,ax
	mov	ax,[bsOff].LW
	mov	[si].BSV_OFF,ax
	mov	ax,[bsLen].LW
	mov	[si].BSV_LEN,ax
	mov	cx,BSV_SIZE
	call	bsWrite			; write the header,
	jc	bs2
	push	ds
	push	es
	pop	ds
	mov	dx,[bsOff].LW
	mov	cx,[bsLen].LW
	call	bsWrite			; the memory,
	pop	ds
	jc	bs2
	mov	dx,si
	mov	byte ptr [si],CHR_CTRLZ
	mov	cx,1
	call	bsWrite			; and the end-of-file character
bs2:	call	bsClose
	pop	ds
	LEAVE
	RETURN
bs7:	jmp	strIllegal
bs8:	jmp	rtOpenErr
ENDPROC	bsave

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bsClose
;
; Closes a memory image file, and then reports the error in AL, or a failed
; close, if any.
;
; Inputs:
;	BX = handle
;	AL = error # (0 if none)
;
; Outputs:
;	None (a runtime error occurs if AL is non-zero or the close fails)
;
; Modifies:
;	AX
;
; Called by:
;	bload, bsave
;
DEFPROC	bsClose
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
	jnc	bsc1
	test	al,al			; was there already an error?
	jnz	bsc1			; yes
	mov	al,BERR_DEVIO		; "Device I/O error"
bsc1:	test	al,al
	jz	bsc9
	jmp	rtError
bsc9:	ret
ENDPROC	bsClose

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bsWrite
;
; Writes bytes to a memory image file.
;
; Inputs:
;	BX = handle
;	DS:DX -> the bytes, CX = # bytes
;
; Outputs:
;	Carry clear and AL = 0 if they were all written; otherwise, carry set
;	and AL = error #
;
; Modifies:
;	AX
;
; Called by:
;	bsave
;
DEFPROC	bsWrite
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	bsw8
	sub	ax,cx			; were they all written?
	jz	bsw9			; yes (AL = 0, and carry is clear)
	mov	al,BERR_DISKFULL	; no ("Disk full", and carry is set)
	ret
bsw8:	mov	al,BERR_DEVIO		; "Device I/O error"
bsw9:	ret
ENDPROC	bsWrite

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bsName
;
; Copies a filename to LINEBUF, with a null after it, and releases the
; string.
;
; Inputs:
;	ES:DI = string value
;
; Outputs:
;	DS:DX -> the filename (DS = SS)
;
; Modifies:
;	AX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	bload, bsave
;
DEFPROC	bsName
	call	releaseStr		; (which leaves the string intact)
	mov	si,di
	push	es
	pop	ds			; DS:SI -> string, if any
	push	ss
	pop	es
	mov	di,ss:[PSP_HEAP]
	lea	di,[di].LINEBUF
	mov	dx,di
	sub	cx,cx
	test	si,si			; empty string?
	jz	bsn1			; yes
	lodsb
	mov	cl,al
	rep	movsb
bsn1:	xchg	ax,cx
	stosb				; null-terminate it
	push	ss
	pop	ds
	ret
ENDPROC	bsName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFrame
;
; Returns the video mode of STDOUT's console and the segment (or, in
; protected mode, the selector) of its own video memory, which are cached in
; GFX_MODE and GFX_FRAME (see gfxInit).  In a graphics mode in a window, it
; has none, and the segment is 0.  GFX_FRAME's high word is the segment (or
; selector) of the console's far entry for drawing, or 0 if it has none (see
; winData).
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear if the console has video memory: DL = video mode, AX =
;	segment (or selector) of its video memory
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	getMem, getOwn, gfxInit
;
DEFPROC	getFrame
	mov	bx,ss:[PSP_HEAP]
	mov	ax,ss:[bx].GFX_DATA.GFX_FRAME.LW
	mov	dl,byte ptr ss:[bx].GFX_DATA.GFX_MODE
	sub	dl,1			; is the mode cached?
	jnc	gf9			; yes (and carry is clear, unlike DEC)
	push	cx
	mov	cl,1
	mov	al,IOCTL_GETMODE
	call	ioctlCon		; DX = video memory
	jc	gf8
	push	dx
	mov	cl,0
	mov	al,IOCTL_GETMODE
	call	ioctlCon		; DL = video mode
	pop	ax
	jc	gf8
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].GFX_DATA.GFX_FRAME.LW,ax
	inc	dx
	mov	byte ptr ss:[bx].GFX_DATA.GFX_MODE,dl
	push	ax
	push	dx
	mov	cl,4
	mov	al,IOCTL_GETMODE
	call	ioctlCon		; DX = its drawing entry
	jnc	gf7
	sub	dx,dx			; (it has none)
gf7:	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].GFX_DATA.GFX_FRAME.HW,dx
	pop	dx
	pop	ax
	dec	dx			; (and carry is clear)
gf8:	pop	cx
gf9:	ret
ENDPROC	getFrame

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getOwn
;
; Checks whether a DEF SEG segment is where the console's video memory starts
; in its mode: B800h, or B000h in an MDA's mode 7, or A000h in an EGA or VGA
; graphics mode.
;
; Inputs:
;	BX = segment
;
; Outputs:
;	Carry clear if so: AX = selector of the console's memory, or in real
;	mode, the console's context (see getMem), if it has a far entry;
;	otherwise, carry set
;
; Modifies:
;	AX, DX
;
; Called by:
;	defSeg (via callUpper)
;
DEFPROC	getOwn
	push	bx
	call	getFrame		; DL = video mode, AX = video memory
	pop	bx
	jc	gow9			; the console has no video memory
	mov	dh,0B0h			; (an MDA's)
	cmp	dl,7			; mode 7?
	je	gow1			; yes
	mov	dh,0B8h			; (a CGA's, or an EGA's text modes)
	cmp	dl,0Dh			; an EGA or VGA graphics mode?
	jb	gow1			; no
	mov	dh,0A0h
gow1:	mov	dl,0			; DX = the segment its memory starts
	cmp	bx,dx			; is it that segment?
	stc
	jne	gow9			; no
	mov	dx,cs
	cmp	dx,cs:[CODE_DS]		; real mode?
	clc
	jne	gow9			; no
	push	bx
	sub	ax,ax
	call	callMem			; AX = the console's context, if any
	pop	bx
	test	ax,ax			; (carry is clear)
	jnz	gow9
	mov	ax,bx			; it has none, so return the segment
gow9:	ret
ENDPROC	getOwn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getMem
;
; The rest of getSeg, in real mode, for the console's video memory, whose
; segment can change at any time.
;
; Inputs:
;	BX = DEF SEG segment
;	DX = the console's context (see getOwn)
;
; Outputs:
;	ES = segment, with interrupts off (since they let it move)
;	ZF set, carry clear
;
; Modifies:
;	BX, DX, ES
;
; Called by:
;	getSeg
;
DEFPROC	getMem
	push	ax
	mov	es,bx
	xchg	ax,dx
	call	callMem			; ES = the memory's segment now
	cmp	al,al			; (set ZF, and clear carry)
	pop	ax
	ret
ENDPROC	getMem

CODE	ENDS

	end
