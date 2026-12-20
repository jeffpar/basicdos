;
; BASIC-DOS Runtime for Uncommon Statements and Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for IOCTL #, KEY n, PROMPT$ =, SWAP, and WIDTH device
; (see genrec.asm), the IOCTL$, LPOS, PROMPT$, RND, and SGN functions, and the
; prompt that PROMPT$ describes.  Unlike fileio.asm and upmisc.asm, this isn't
; part of COMMAND's overlay (see tail.asm); RND (unlike RND%) and SGN are here
; because doubles aren't available with only the core.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	fileio.inc
	include	str.inc

CODE	SEGMENT

	EXTNEAR	<allocStr,chkScrn,evUser,getByteArg,getFile,ioctlErr,nextRnd>
	EXTNEAR	<releaseStr,setKeep,setWidth,strIllegal,strKeep>

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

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
	jc	io8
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
; getRnd (RND)
;
; Returns a pseudo-random double from 0 up to (but not including) 1; the
; arg is processed like getRndLong's.  The double is the next 31-bit value
; from nextRnd divided by 2^31, which we build directly (no FPU required).
;
; Inputs:
;	pointer to double result (in a slot)
;	1 32-bit arg on stack (popped)
;
; Outputs:
;	double result updated
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	MID_DATA (the PREDEF_VARS entry for RND that follows it)
;
DEFPROC	getRnd,FAR
	RETVAR	pRnd,dword
	ARGVAR	seedRnd,dword
	ENTER
	mov	dx,[seedRnd].HW
	mov	ax,[seedRnd].LW
	call	nextRnd			; CX:BX = 0 to MAXINT
	sub	dx,dx			; DX = high word of the double
	mov	ax,cx
	or	ax,bx			; zero?
	jz	gr9			; yes, so the double is zero, too
	mov	dx,3FEh			; exponent for values from .5 to 1
gr1:	test	ch,40h			; is bit 30 set yet?
	jnz	gr2			; yes
	shl	bx,1
	rcl	cx,1
	dec	dx			; no, so shift and adjust the exponent
	jmp	gr1
;
; Drop bits 31 and 30 (the latter is implied by the exponent), and then
; shift the remaining 30 bits, along with the exponent in DX, by 4 more bits,
; so that the top 20 bits are in the low bits of DX and all of CX.
;
gr2:	shl	bx,1
	rcl	cx,1
	shl	bx,1
	rcl	cx,1
	mov	ax,4
gr3:	shl	bx,1
	rcl	cx,1
	rcl	dx,1
	dec	ax
	jnz	gr3
gr9:	les	di,[pRnd]
	sub	ax,ax
	stosw
	xchg	ax,bx
	stosw
	xchg	ax,cx
	stosw
	xchg	ax,dx
	stosw
	LEAVE
	RETURN
ENDPROC	getRnd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSgn (SGN)
;
; Returns -1 if x is negative, 0 if x is zero, or 1 if x is positive.
;
; Inputs:
;	32-bit return value
;	far pointer to double (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, DX, SI, ES
;
; Called by:
;	MID_DATA (the PREDEF_VARS entry for SGN that follows it)
;
DEFPROC	getSgn,FAR
	RETVAR	retSgn,dword
	ARGVAR	pSgn,dword
	ENTER
	les	si,[pSgn]
	mov	dx,es:[si+6]
	and	dh,7Fh			; clear DX's sign too, for signed zero
	mov	ax,dx
	or	ax,es:[si+4]
	or	ax,es:[si+2]
	or	ax,es:[si]		; zero?
	jz	sg9			; yes (DX:AX = 0)
	mov	ax,1
	cwd				; DX:AX = 1
	test	es:[si+6],8000h		; negative?
	jz	sg9			; no
	neg	ax
	cwd				; DX:AX = -1
sg9:	mov	[retSgn].LW,ax
	mov	[retSgn].HW,dx
	LEAVE
	RETURN
ENDPROC	getSgn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swapVars
;
; Used by "SWAP var1,var2", which exchanges the values of two variables (or
; array elements) of the same type.  A string in the pool records its owner,
; so after swapping strings, we update their owners.
;
; Inputs:
;	far pointer to 1st variable (popped)
;	far pointer to 2nd variable (popped)
;	16-bit type (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	genSwap
;
DEFPROC	swapVars,FAR
	ARGVAR	pSwapA,dword
	ARGVAR	pSwapB,dword
	ARGVAR	wSwapType,word
	ENTER
	push	ds
	lds	si,[pSwapA]
	les	di,[pSwapB]
	mov	ax,[wSwapType]
	mov	cx,2			; CX = # words for a long or string
	cmp	al,VAR_DOUBLE
	jne	swv1
	add	cx,cx			; or 4 for a double
swv1:	mov	ax,[si]
	xchg	ax,es:[di]
	mov	[si],ax
	inc	si
	inc	si
	inc	di
	inc	di
	loop	swv1
	mov	ax,[wSwapType]
	cmp	al,VAR_STR		; strings?
	jne	swv9			; no
	lds	si,[pSwapA]
	call	swapOwner
	lds	si,[pSwapB]
	call	swapOwner
swv9:	pop	ds
	LEAVE
	RETURN
ENDPROC	swapVars

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swapOwner
;
; Makes the variable at DS:SI the owner of its pool string, if any (or its
; holder, if the variable is a local; see setStr).
;
; Inputs:
;	DS:SI -> string variable
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DI, ES
;
; Called by:
;	swapVars
;
DEFPROC	swapOwner
	les	di,[si]			; ES:DI = string value
	test	di,di			; empty?
	jz	so9			; yes
	cmp	es:[BLK_SIG],SIG_SBLK	; in the pool?
	jne	so9			; no
	cmp	byte ptr es:[di-STR_HDR],STR_HELD
	jb	so9			; not owned or held (see setStr)
	mov	ax,ss
	mov	cx,ds
	cmp	ax,cx			; is the variable a local?
	mov	al,STR_OWNED
	jne	so1			; no
	dec	ax			; yes (AL = STR_HELD)
so1:	mov	es:[di-STR_HDR],al
	mov	es:[di-STR_HDR+1],si
	mov	es:[di-STR_HDR+3],ds
so9:	ret
ENDPROC	swapOwner

;
; PROMPT_MAX is the longest prompt format that PROMPT_BUF holds (with its
; length byte and null).
;
PROMPT_MAX	equ	DOS_REGS - PROMPT_BUF - 2

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strPrompt (PROMPT$)
;
; Returns the format of the prompt (see showPrompt), which is kept in CMDHEAP
; (PROMPT_BUF), like PATH$ (see strPath), so it survives NEW, CLEAR, RUN, etc.
;
; Inputs:
;	32-bit return value
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genLet, pv6 (the PREDEF_VARS entry for PROMPT$)
;
DEFPROC	strPrompt,FAR
	mov	si,PROMPT_BUF
	jmp	strKeep
ENDPROC	strPrompt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setPrompt (PROMPT$ = string)
;
; Copies up to PROMPT_MAX characters of the string to PROMPT_BUF (see setPath).
;
; Inputs:
;	string value (popped)
;
; Outputs:
;	None (the string value is removed from the stack)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genSetPrompt
;
DEFPROC	setPrompt,FAR
	mov	di,PROMPT_BUF
	mov	dl,PROMPT_MAX
	jmp	setKeep
ENDPROC	setPrompt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; showPrompt
;
; Displays the prompt that PROMPT$ describes.  It's a PRINTF format whose
; specifiers get their values from their letters: %d is the current drive
; (eg, "A:"), %s is its current directory (eg, "\"), %g is the mode character
; ('>', ']', or ')'; see printPrompt), %l is its left counterpart ('<', '[',
; or '('), %n is the session number, %c is the number of the session whose
; console it uses (as START lists them), the date letters (%F, %W, %M, %D, %X,
; and %Y) use today's date, and the time letters (%G, %H, %N, %S, and %A) use
; the current time.  In a copy of the format, we change %g and %l to %c, %n
; and %c to %d, and %d to %s, which is what sprintf needs to display them.
;
; We pass the values as typed parameters (see DOS_UTL_TPRINTF), and any other
; specifier that takes a value (%u, %x, %f, or a * width or precision) gets a
; VAR_NONE value, which sprintf displays as-is, so every specifier gets the
; value it expects, and none of them reads past the values we pushed.
;
; Inputs:
;	AL = mode character, AH = its left counterpart (see printPrompt)
;	DS = SS
;	LINEBUF = current drive and directory (see getCurDir)
;
; Outputs:
;	ES = SS
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	printPrompt
;
SP_COPY	equ	PROMPT_MAX + 8		; [bp-SP_COPY] = format copy

DEFPROC	showPrompt
	push	bx
	push	bp
	mov	bp,sp
	push	ax			; [bp-2] = mode characters
	DOSUTIL	GETDATE			; AX = date (since AL isn't 1)
	push	ax			; [bp-4] = date
	DOSUTIL	GETTIME,0		; AX = time
	push	ax			; [bp-6] = time
	sub	sp,PROMPT_MAX + 2
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> format copy
	DOSUTIL	GETCSN			; CL = session #
	DOSUTIL	QRYSCB,1		; BX = its console's session # (from 1)
	mov	ch,0
	inc	cx			; (from 1, as START lists them)
	push	cx			; [bp-SP_COPY-2] = session #
	push	bx			; [bp-SP_COPY-4] = console's session #
;
; Split LINEBUF's length-prefixed "d:\path" into the drive (in a string of
; our own) and the directory (by replacing the ':' with its length).
;
	mov	si,ds:[PSP_HEAP]
	lea	bx,[si].LINEBUF
	mov	al,':'
	push	ax
	mov	ax,[bx]			; AL = length, AH = drive letter
	sub	al,2
	mov	[bx+2],al		; LINEBUF+2 -> directory
	mov	al,2
	push	ax			; [bp-SP_COPY-8] -> drive
	lea	si,[si].PROMPT_BUF+1
	mov	cx,PROMPT_MAX + 1
	rep	movsb			; copy the format and its null
	lea	si,[bp-SP_COPY]		; DS:SI -> format copy
	sub	sp,(PROMPT_MAX / 2) * 6	; room for every value
	mov	bx,sp			; SS:BX -> next value
	push	cs
	pop	es
shp1:	lodsb
	cmp	al,'%'			; a specifier?
	je	shp3			; yes
shp2:	test	al,al			; end of the format?
	jnz	shp1			; no
	push	ss
	pop	es			; (main's ES, which CS isn't in PM)
	lea	bx,[bp-SP_COPY]		; DS:BX -> format copy
	DOSUTIL	TPRINTF
	mov	sp,bp
	pop	bp
	pop	bx
	ret
;
; Look up the specifier's next character.  If it isn't in PROMPT_SPECS (eg,
; %%, or the null), the specifier ends without a value; otherwise, CX is its
; distance from the end of PROMPT_SPECS, which tells us what it needs, and CH
; is the letter that sprintf sees.
;
shp3:	lodsb
	mov	di,offset PROMPT_SPECS
	mov	cx,PROMPT_SPECLEN
	repne	scasb
	jne	shp2			; the specifier ends
	cmp	cl,14			; a flag, width, precision, or size?
	jb	shp3			; yes, so the specifier continues
	mov	ch,al
	sub	ax,ax			; AX = VAR_NONE
	cmp	cl,18			; %u, %x, %f, or *?
	jb	shp8			; yes
	mov	al,VAR_LONG
	cwd				; DX = 0
	mov	di,[bp-4]		; the date
	cmp	cl,24			; a date letter?
	jb	shp8			; yes
	mov	di,[bp-6]		; the time
	cmp	cl,29			; a time letter?
	jb	shp8			; yes
	mov	dx,ss
	mov	al,VAR_STR
	mov	di,ds:[PSP_HEAP]
	lea	di,[di].LINEBUF+2	; DX:DI -> current directory
	je	shp8			; %s
	mov	ch,'s'
	lea	di,[bp-SP_COPY-8]	; DX:DI -> current drive
	cmp	cl,31			; %d?
	jb	shp8			; yes
	mov	al,VAR_LONG
	cwd				; DX = 0
	mov	ch,'c'
	mov	di,[bp-2]		; the mode character
	je	shp8			; %g
	mov	di,[bp-1]		; its left counterpart (the low byte)
	cmp	cl,33			; %l?
	jb	shp8			; yes
	mov	ch,'d'
	mov	di,[bp-SP_COPY-2]	; the session #
	je	shp8			; %n
	mov	di,[bp-SP_COPY-4]	; the console's session # (%c)
shp8:	mov	[si-1],ch		; the letter that sprintf sees
	mov	[bx],ax			; type
	mov	[bx+2],di		; value
	mov	[bx+4],dx
	add	bx,6
	jmp	shp1
ENDPROC	showPrompt
;
; The characters that can follow a '%', in order of decreasing CX (see shp3).
;
PROMPT_SPECS	db	"cnlg"		; console, session, left, mode (31-34)
		db	"d"		; current drive (30)
		db	"s"		; current directory (29)
		db	"GHNSA"		; time letters (24-28)
		db	"FWMDXY"	; date letters (18-23)
		db	"uxf*"		; no value (14-17)
		db	"-#.b0123456789"; flags, width, precision, size (0-13)
PROMPT_SPECLEN	equ	$ - PROMPT_SPECS

CODE	ENDS

	end
