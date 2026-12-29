;
; BASIC-DOS Archive Utility Input and Output
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; What all the decoders share.  While a file is being decoded, these registers
; are reserved:
;
;	SI -> next input byte (see getByte)
;	DI -> next output byte (see putByte)
;	DX = input bits, the next one in bit 0, and CH = how many (see getBits)
;
; A decoder just runs until it's interrupted: once the last byte of a file has
; been written, flush discards everything that the decoder has on the stack and
; returns to decode's caller, as do decBad and the input and output errors.
;
	DOSFUNC equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	arc.inc

CODE	segment word public 'CODE'

	EXTNEAR	<unstore,unpack,unsqueeze,uncrunch5,uncrunch6,uncrunch7>
	EXTNEAR	<uncrush,unsquash,unshrink,unreduce,explode,inflate>
	EXTNEAR	<readBuf,takeRun>
	IF	ENABLE_7Z
	EXTNEAR	<un7z>
	ENDIF
	EXTBYTE	<crcTab,sumTab,inEnd,work,outTop>
	EXTBYTE	<entMethod,entFlags,isImg,VERB_READ,VERB_WRITE>
	EXTWORD	<arcHdl,outHdl,errVerb>
	EXTLONG	<entPos,entCSize,entSize,entCRC,crcPoly>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; decode
;
; Decompress the current entry's data to the output file, if there is one, and
; check its CRC.
;
; Inputs:
;	entMethod, entPos, entCSize, entSize, and entCRC describe the data
;	arcHdl and outHdl = handles (outHdl is 0 if there's no output file,
;	STDOUT for TYPE, or STDERR for LOAD, which exchanged them)
;
; Outputs:
;	Carry clear if successful, and DX:AX = the CRC (the 32-bit one, if
;	setSum was called); otherwise, carry set and AX = 0 if the data is
;	bad, or an error code (and errVerb -> the verb for its message)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	decodeFix
;
DEFPROC	decode
	push	bp
	mov	[decSP],sp
	call	decInit
	mov	ax,WIN_MAX
	call	setWin
	mov	si,offset inEnd		; (nothing has been read yet)
	mov	ax,[outLeft].LW
	or	ax,[outLeft].HW		; is the file empty?
	jz	decDone			; yes
	mov	bl,[entMethod]
	mov	bh,0
	add	bx,bx
	call	[METHODS+bx]		; (it returns only if the data ends
	jmp	short decBad		; before the file does)
;
; Everything has been written, so check the CRC (if there is one: an IMG file
; doesn't have any).
;
decDone:call	crcFix			; AX = the final CRC's inversion
	mov	dx,ax
	xor	ax,[crc].LW
	xor	dx,[crc].HW
	test	[entFlags],ENTF_NOCRC	; is there a CRC to check?
	jnz	dc9			; no (carry clear)
	cmp	ax,[entCRC].LW
	jne	decBad
	cmp	dx,[entCRC].HW		; does it match?
	jne	decBad			; no
	cmp	[sumOn],0		; (carry clear)
	je	dc9
	mov	ax,[sum].LW		; it's an ARC file's, but DIR /V wants
	mov	dx,[sum].HW		; the other one
	not	ax
	not	dx
	jmp	short dc9
	DEFLBL	decBad,near
	sub	ax,ax			; AX = 0 (bad data)
	DEFLBL	decErr,near
	IF	ENABLE_7Z
	push	ds
	pop	es			; (7Z's code uses ES)
	ENDIF
	stc
dc9:	mov	sp,[decSP]
	pop	bp
	ret
ENDPROC	decode

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; decInit
;
; Get ready to read the current entry's data, and calculate its CRC.
;
; Inputs:
;	See decode
;
; Outputs:
;	None (an error goes to decErr)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	decode, loadHdr
;
DEFPROC	decInit
	mov	dx,[entPos].LW
	mov	cx,[entPos].HW
	mov	[inPos],dx
	mov	bx,[arcHdl]
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	rdErr
	mov	si,offset entCSize
	mov	di,offset inLeft
	mov	cx,4
	rep	movsw			; set inLeft and outLeft
	sub	ax,ax
	stosw				; clear inDone, rleFlag, and rleLast
	stosw
	call	crcFix
	stosw				; and set crc's initial value
	stosw
	mov	ax,-1
	stosw				; and sum's
	stosw
	ret
ENDPROC	decInit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; crcFix
;
; ZIP's CRC starts as all ones, and all of its bits are inverted at the end;
; ARC's starts as zero, and nothing is inverted.
;
; Inputs:
;	None
;
; Outputs:
;	AX = 0FFFFh for ZIP's CRC (which has a 32-bit polynomial), or 0 for
;	ARC's
;
; Modifies:
;	AX
;
; Called by:
;	addArc, decInit, decode, setSum
;
DEFPROC	crcFix
	mov	al,byte ptr [crcPoly+3]
	cbw
	mov	al,ah
	ret
ENDPROC	crcFix

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getByte
;
; Get the next byte of input.
;
; Inputs:
;	SI -> next input byte
;
; Outputs:
;	AL = byte, SI updated
;
; Modifies:
;	AL, SI
;
; Called by:
;	dropBits, getCode12, nextChunk, rcShift, uncrush, unpack, unsqueeze
;
DEFPROC	getByte
	cmp	si,offset inEnd		; is the buffer empty?
	je	gb1			; yes
	lodsb
	ret
gb1:	call	fill
	lodsb
	ret
ENDPROC	getByte

rdErr:	mov	[errVerb],offset VERB_READ
	jmp	decErr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fill
;
; Read more input, so that it ends at the end of the buffer (inEnd), and so
; that the next read starts at a sector boundary in the file.
;
; The bits that a decoder looks at (see getBits) can extend past the end of the
; input, so after the last byte, there are a few zeros; a decoder that uses all
; of those, too, has bad data.
;
; An IMG file's data is read from a run of clusters at a time (see takeRun).
;
; Inputs:
;	None
;
; Outputs:
;	SI -> next input byte
;
; Modifies:
;	SI
;
; Called by:
;	getByte, rawCopy, rawFar
;
DEFPROC	fill
	push	ax
	push	bx
	push	cx
	push	dx
	mov	ax,[inPos]
	and	ax,511
	mov	cx,INBUF_LEN
	sub	cx,ax			; CX = bytes to read
	cmp	[inLeft].HW,0
	jne	fi1
	cmp	cx,[inLeft].LW
	jbe	fi1
	mov	cx,[inLeft].LW		; (no more than there are)
	jcxz	fi3
fi1:	cmp	[isImg],0
	je	fi1a
	call	takeRun			; DX:AX = position, CX = bytes
	jc	fi4
	mov	si,offset inEnd
	sub	si,cx
	call	readBuf			; BX = bytes read
	jc	rdErr
	xchg	ax,bx
	jmp	short fi1b
fi1a:	mov	si,offset inEnd
	sub	si,cx
	mov	dx,si			; DS:DX -> buffer
	mov	bx,[arcHdl]
	mov	ah,DOS_HDL_READ
	int	21h
	jc	rdErr
fi1b:	cmp	ax,cx			; is the archive too short?
	jne	fi4			; yes
	add	[inPos],ax
	sub	[inLeft].LW,ax
	sbb	[inLeft].HW,0
fi2:	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
fi3:	cmp	[inDone],cl		; have we already supplied zeros?
	jne	fi4			; yes
	inc	[inDone]
	mov	si,offset inEnd - 4
	mov	[si],cx
	mov	[si+2],cx
	jmp	fi2
fi4:	jmp	decBad
ENDPROC	fill

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rawCopy
;
; Copy bytes from the input to the output.
;
; Inputs:
;	CX = number of bytes
;	SI -> next input byte
;	DI -> next output byte
;
; Outputs:
;	SI and DI updated
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	inflate, unstore
;
DEFPROC	rawCopy
	jcxz	rc9
	cmp	si,offset inEnd		; is the buffer empty?
	jne	rc1			; no
	call	fill
rc1:	mov	ax,offset inEnd
	sub	ax,si			; AX = bytes in the buffer
	cmp	ax,cx
	jbe	rc2
	mov	ax,cx
rc2:	sub	cx,ax
	push	cx
	xchg	cx,ax
	call	putBytes
	pop	cx
	jmp	rawCopy
rc9:	ret
ENDPROC	rawCopy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copyMatch
;
; Copy earlier output to the output, from the circular window that the output
; buffer is (which can overlap the copy; eg, at a distance of 1, the last byte
; is repeated).
;
; Inputs:
;	AX = distance (from 1 to the size of the window)
;	CX = number of bytes
;	DI -> next output byte
;
; Outputs:
;	DI updated
;
; Modifies:
;	AX, BX, CX, DI
;
; Called by:
;	explode, inflate, unreduce
;
DEFPROC	copyMatch
	push	si
	mov	si,di
	sub	si,ax			; SI -> the first byte
	jc	cm1			; (below the segment)
	mov	bx,[outStart]
	cmp	si,bx			; is it in the buffer?
	jae	cm2			; yes
cm1:	add	si,offset outTop	; no, so it's at the other end
	sub	si,[outStart]
cm2:	mov	ax,offset outTop
	sub	ax,si			; AX = bytes before the buffer's end
	cmp	cx,ax
	jbe	cm3
	sub	cx,ax
	xchg	cx,ax
	push	ax
	call	putBytes		; copy those, and then start over
	pop	cx
	mov	si,[outStart]
cm3:	call	putBytes
	pop	si
	ret
ENDPROC	copyMatch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; putBytes
;
; Output a string of bytes.
;
; Inputs:
;	SI -> bytes
;	CX = number of bytes
;	DI -> next output byte
;
; Outputs:
;	SI and DI updated
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	copyMatch, lzOut, rawCopy, un7z
;
DEFPROC	putBytes
	mov	ax,[outEnd]
	sub	ax,di			; AX = room in the buffer
	cmp	cx,ax			; does that leave any?
	jb	pb1			; yes
	sub	cx,ax
	xchg	cx,ax
	rep	movsb
	xchg	cx,ax			; CX = bytes left
	call	flush
	jmp	putBytes
pb1:	rep	movsb
	ret
ENDPROC	putBytes

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; putByte
;
; Output a byte.
;
; Inputs:
;	AL = byte
;	DI -> next output byte
;
; Outputs:
;	DI updated
;
; Modifies:
;	DI
;
; Called by:
;	explode, inflate, putRLE, unreduce
;
DEFPROC	putByte
	stosb
	cmp	di,[outEnd]		; is the buffer full?
	je	flush			; yes (fall into flush)
	ret
ENDPROC	putByte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; flush
;
; Add what's new in the output buffer to the CRC, and write it, if there's an
; output file.  If that's the end of the file, then so is decode.
;
; For TYPE, a CTRLZ ends the output, like COMMAND's TYPE, but not the decoding,
; since the CRC includes what follows it.
;
; Inputs:
;	DI = outEnd
;
; Outputs:
;	DI -> next output byte (it's at the start of the output buffer again
;	if the buffer was full)
;
; Modifies:
;	DI
;
; Called by:
;	putByte (falls into it), putBytes
;
DEFPROC	flush
	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	mov	si,[outPos]
	mov	cx,di
	sub	cx,si			; CX = bytes to write (never zero)
	mov	bx,offset crc
	mov	di,offset crcTab
	call	addCRC
	cmp	[sumOn],0		; do we need the other CRC, too?
	je	fl1			; no
	mov	bx,offset sum
	mov	di,offset sumTab
	call	addCRC
fl1:	push	cx
	mov	bx,[outHdl]
	test	bx,bx			; is there an output file?
	jz	fl2			; no
	cmp	bl,STDOUT		; is this TYPE?
	jne	fl1a			; no
	mov	di,si
	mov	dx,cx
	mov	al,CHR_CTRLZ
	repne	scasb			; any CTRLZ?
	xchg	cx,dx			; (DX = bytes after it)
	jne	fl1a			; no
	sub	cx,dx
	dec	cx			; CX = bytes before it
	mov	[outHdl],0		; and there's no more output
	jcxz	fl2
fl1a:	mov	dx,si			; DS:DX -> buffer
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	fl8a
	cmp	ax,cx
	mov	ax,ERR_DISKFULL
	jne	fl8
fl2:	pop	cx
	sub	[outLeft].LW,cx
	sbb	[outLeft].HW,0
	mov	di,si
	add	di,cx
	call	setOut
	cmp	di,[outEnd]		; was that the end of the file?
	je	fl7			; yes
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	ret
fl7:	jmp	decDone
fl8a:	cmp	bl,STDERR		; is this LOAD?
	je	fl2			; yes (COMMAND doesn't want the rest)
fl8:	mov	[errVerb],offset VERB_WRITE
	jmp	decErr
ENDPROC	flush

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addCRC
;
; Add a string of bytes to a CRC.
;
; Inputs:
;	SI -> bytes
;	CX = number of bytes (not zero)
;	BX -> CRC
;	DI -> its table (see initCRC)
;
; Outputs:
;	The CRC is updated
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	flush, loadHdr
;
DEFPROC	addCRC
	push	cx
	push	si
	push	bx
	mov	ax,[bx].LW
	mov	dx,[bx].HW
	mov	bh,0
ac1:	mov	bl,[si]
	inc	si
	xor	bl,al
	mov	al,ah
	mov	ah,dl
	mov	dl,dh
	xor	al,[bx+di]
	xor	ah,[bx+di+100h]
	xor	dl,[bx+di+200h]
	mov	dh,[bx+di+300h]
	loop	ac1
	pop	bx
	mov	[bx].LW,ax
	mov	[bx].HW,dx
	pop	si
	pop	cx
	ret
ENDPROC	addCRC

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setWin
;
; Set the size of the output buffer, or (setOut) continue after a flush, at its
; beginning again if it's full, and set outEnd to the end of it, or to where
; the next outMax bytes or the file will end, if that comes first.
;
; Inputs:
;	For setWin, AX = size
;	For setOut, DI -> end of the last output
;
; Outputs:
;	DI -> next output byte
;
; Modifies:
;	AX, DI
;
; Called by:
;	decode, flush (via setOut), lzw, un7z, uncrunch5, unreduce
;
DEFPROC	setWin
	neg	ax
	add	ax,offset outTop
	mov	[outStart],ax
	xchg	di,ax
	DEFLBL	setOut,near
	cmp	di,offset outTop	; is the buffer full?
	jb	sw0			; no
	mov	di,[outStart]
sw0:	mov	[outPos],di
	mov	ax,offset outTop
	sub	ax,di
	cmp	ax,[outMax]
	jbe	sw0a
	mov	ax,[outMax]
sw0a:	cmp	[outLeft].HW,0
	jne	sw1
	cmp	ax,[outLeft].LW
	jbe	sw1
	mov	ax,[outLeft].LW
sw1:	add	ax,di
	mov	[outEnd],ax
	ret
ENDPROC	setWin

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getBits
;
; Get bits from the input, where the first bit is always the low bit of a byte
; (and the low bit of the result).  There are always at least 8 bits in DX, so
; that huffDecode can look at them.  initBits starts with the next byte.
;
; Inputs:
;	CL = number of bits (0-16)
;	DX = bits, CH = number of bits in DX
;	SI -> next input byte
;
; Outputs:
;	AX = bits; CH, DX, and SI updated
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	explode, getVal, huffDecode, inflate, lzGet, nextReduce, readLens,
;	unreduce
;
DEFPROC	getBits
	cmp	cl,8			; more than 8?
	ja	gt1			; yes
	mov	ax,0FF00h
	rol	ax,cl			; AL = mask
	and	al,dl
	mov	ah,0
	jmp	short dropBits
gt1:	push	bx
	mov	bl,cl
	sub	bl,8
	mov	cl,8
	call	getBits			; AL = first 8
	mov	bh,al
	mov	cl,bl
	call	getBits			; and the rest
	mov	ah,al
	mov	al,bh
	pop	bx
	ret
	DEFLBL	initBits,near
	sub	dx,dx
	mov	cx,dx			; (fall into dropBits)
ENDPROC	getBits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dropBits
;
; Remove bits from DX, and then add a byte if there are fewer than 8 left.
;
; Inputs:
;	CL = number of bits (0-8)
;	DX = bits, CH = number of bits in DX
;	SI -> next input byte
;
; Outputs:
;	CH, DX, and SI updated
;
; Modifies:
;	CX, DX, SI
;
; Called by:
;	getBits (also via initBits, falls into it), huffDecode, inflate
;
DEFPROC	dropBits
	shr	dx,cl
	sub	ch,cl
	cmp	ch,8
	jae	db9
	push	ax
	call	getByte
	mov	ah,0
	mov	cl,ch
	shl	ax,cl
	or	dx,ax
	add	ch,8
	pop	ax
db9:	ret
ENDPROC	dropBits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; initCRC
;
; Build the CRC table for a polynomial, as 4 tables with a byte of each entry.
; ARC's 16-bit CRC uses the same code, since the high word of its polynomial
; (and so of every entry) is zero.
;
; DIR /V displays ZIP's CRC for the files in an ARC file, too, so for that,
; setSum builds another table, which makes decode calculate both.
;
; Inputs:
;	For initCRC, crcPoly = polynomial
;
; Outputs:
;	For setSum, sumOn is nonzero
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	listArc (via setSum), openArc
;
DEFPROC	setSum
	call	crcFix
	test	ax,ax			; is it a ZIP file?
	jnz	ic9			; yes, so there's only one CRC
	inc	[sumOn]
	mov	si,offset ZIP_POLY
	mov	di,offset sumTab
	jmp	short ic0
	DEFLBL	initCRC,near
	mov	si,offset crcPoly
	mov	di,offset crcTab
ic0:	sub	bx,bx
ic1:	mov	ax,bx
	sub	dx,dx
	mov	cx,8
ic2:	shr	dx,1
	rcr	ax,1
	jnc	ic3
	xor	ax,[si].LW
	xor	dx,[si].HW
ic3:	loop	ic2
	mov	[bx+di],al
	mov	[bx+di+100h],ah
	mov	[bx+di+200h],dl
	mov	[bx+di+300h],dh
	inc	bl
	jnz	ic1
ic9:	ret
ENDPROC	setSum

;
; The decoder for each entMethod (METH_NONE never gets this far, and there's
; no ZIP method 7)
;
	DEFLBL	METHODS,word
	dw	0
	dw	unstore,unstore,unpack,unsqueeze
	dw	uncrunch5,uncrunch6,uncrunch7,uncrush,unsquash
	dw	unstore,unshrink,unreduce,unreduce,unreduce,unreduce
	dw	explode,0,inflate
	IF	ENABLE_7Z
	dw	un7z
	ENDIF

	even
	DEFWORD	decSP,0			; SP to restore when decoding ends
inPos		dw	0		; low word of the input's file position
outStart	dw	0		; -> start of the output buffer
outPos		dw	0		; -> first byte that flush hasn't seen
	DEFWORD	outMax,WIN_MAX		; most bytes to output between flushes
outEnd		dw	0		; -> where flush is needed
;
; decode initializes everything from here on, in this order.
;
	DEFLONG	inLeft,0		; bytes of input not yet read
outLeft		dd	0		; bytes of output not yet written
inDone		db	0		; nonzero after the end of the input
		db	0
rleFlag		db	0		; nonzero if putRLE expects a count
rleLast		db	0		; the byte that it would repeat
	DEFLONG	crc,0			; CRC of what has been written
sum		dd	0		; and ZIP's CRC of it, if sumOn is set

ZIP_POLY	dd	0EDB88320h	; (see setSum)
sumOn		db	0
	public	outEnd,rleFlag,rleLast

CODE	ends

	end
