;
; BASIC-DOS Sound Runtime Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for PLAY and SOUND, their generators and BEEP's (which
; live here rather than in gensys.asm, because this module isn't part of
; COMMAND's core; see genPlay), and the PLAY parsing functions that DRAW
; shares (playChar and playNum; see gfx.asm, and for PLAY and DRAW variables,
; strvar.asm).
;
	DOSFUNC equ 1
	include	cmd.inc
	include	gen.inc

CODE    SEGMENT

	EXTNEAR	<releaseStr,strIllegal,genStr,genLongs,genCallCS,getStrVar>
	EXTNEAR	<execStr,genPushImmLong>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genPlay
;
; Generate code for "PLAY string".  The PLAY and SOUND generators live here
; rather than in gensys.asm because this module isn't part of COMMAND's core
; (see CMD.LRF): when only the core is loaded, genCommands refuses PLAY and
; SOUND with "Not enough memory" (see genUpper in gencmd.asm), which it can
; only do if their generators are outside the core, too.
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
;	KEYWORD_TOKENS (PLAY)
;
DEFPROC	genPlay
	call	genStr
	jc	gpl9
	GENCALL	doPlay
gpl9:	ret
ENDPROC	genPlay

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genBeep
;
; Generate code for "BEEP", which, as in MSBASIC, sounds the speaker at 800Hz
; for about 1/4 second: the same as "SOUND 800,5" (see doSound).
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
;	KEYWORD_TOKENS (BEEP)
;
DEFPROC	genBeep
	GENPUSH	0,800			; frequency
	GENPUSH	0,5			; duration (ticks)
	GENCALL	doSound
	ret
ENDPROC	genBeep

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genSound
;
; Generate code for "SOUND frequency,duration"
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
;	KEYWORD_TOKENS (SOUND)
;
DEFPROC	genSound
	mov	si,offset doSound
	mov	cl,2			; CL = # of expressions
	jmp	genLongs		; (see genmisc.asm)
ENDPROC	genSound

SND_END		equ	PLAY_STATE+4	; BIOS tick count when the SOUND ends
SND_BUSY	equ	PLAY_STATE+6	; non-zero if SND_END is valid (byte)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; doPlay
;
; Used by "PLAY string", which supports these commands from MSBASIC's music
; language (in upper or lower case, with spaces ignored):
;
;	A-G[#|+|-][len][.]	note (# or + for sharp, - for flat)
;	Nn[.]			note n (1-84), or a rest if n is 0
;	On, <, >		octave (0-6; default 4), down 1, or up 1
;	Ln			length (1-64; default 4, a quarter note)
;	Pn[.]			pause (rest) of length n (1-64)
;	Tn			tempo (32-255 quarter notes per minute;
;				default 120)
;	MN, ML, MS		normal (7/8), legato (full), or staccato (3/4)
;	MF, MB			ignored (music always plays in the foreground)
;	Xvariable;		play the commands in a string variable
;
; Any number can be "=variable;" instead (see playNum), and semicolons can
; separate commands.
;
; The octave, length, tempo, and mode persist from one PLAY to the next, in
; the first 4 bytes of PLAY_STATE: the octave XOR 4, length XOR 4, tempo XOR
; 120, and mode (0 for MN, 1 for ML, or 2 for MS), so that zero bytes (the
; initial state of the heap) are the defaults.  The rest of PLAY_STATE is
; used by SOUND (see SND_END and SND_BUSY).
;
; Inputs:
;	string value (popped)
;
; Outputs:
;	None
;
; Modifies:
;	Any
;
; Called by:
;	genPlay
;
DEFPROC	doPlay,FAR
	ARGVAR	pPlayStr,dword
	LOCVAR	plDepth,word		; # of X commands in progress (a word,
					; so that SP stays even; see ENTER)
	ENTER
	mov	[plDepth],0
	call	sndWait			; let any SOUND finish first
	push	ds
	lds	si,[pPlayStr]
	mov	cx,ds
	jcxz	dp9			; empty string
	lodsb
	mov	cl,al
	mov	ch,0			; CX = length, DS:SI -> characters
	mov	bx,ss:[PSP_HEAP]
	jmp	short dp1

dp8:	cmp	[plDepth],0		; end of an X command's string?
	je	dp8a			; no
	dec	[plDepth]
	pop	cx
	pop	si
	pop	ds			; yes, so resume the string that had it
	jmp	short dp1
dp8a:	les	di,[pPlayStr]
	call	releaseStr
dp9:	pop	ds
	LEAVE
	RETURN

dp1:	call	playChar		; AL = next command
	jc	dp8			; none
	cmp	al,'A'
	jb	dp3
	cmp	al,'G'
	ja	dp3
;
; Process a note (A-G), with an optional sharp or flat, and optional length.
;
	sub	al,'A'
	cbw
	xchg	di,ax
	mov	dl,cs:NOTE_MAP[di]
	mov	dh,0			; DX = semitone (0-11)
	jcxz	dp2a
	mov	al,[si]
	cmp	al,'#'
	je	dp2
	cmp	al,'+'
	je	dp2
	cmp	al,'-'
	jne	dp2a
	dec	dx			; flat
	dec	dx
dp2:	inc	dx			; sharp
	inc	si
	dec	cx
dp2a:	mov	al,byte ptr ss:[bx].PLAY_STATE+0
	xor	al,4
	mov	ah,12
	mul	ah
	add	dx,ax			; DX = note # (0-83, if valid)
	push	dx
	call	playNum
	jnc	dp2b
	call	getLen
dp2b:	pop	dx
dp2c:	call	playNote
	jmp	dp1

dp3:	cmp	al,'N'
	jne	dp4
	call	needNum
	xchg	dx,ax
	dec	dx			; DX = note #, or -1 for a rest
	call	getLen
	jmp	dp2c

dp4:	cmp	al,'P'
	jne	dp5
	call	needNum
	mov	dx,-1			; DX = rest
	jmp	dp2c

dp5:	cmp	al,'O'
	jne	dp6
	call	needNum
	cmp	ax,6
	ja	dpX
dp5a:	xor	al,4
	mov	byte ptr ss:[bx].PLAY_STATE+0,al
	jmp	dp1
dpX:	jmp	strIllegal
dpN:	jmp	dp1

dp6:	mov	ah,-1
	cmp	al,'<'
	je	dp6a
	mov	ah,1
	cmp	al,'>'
	jne	dp7
dp6a:	mov	al,byte ptr ss:[bx].PLAY_STATE+0
	xor	al,4
	add	al,ah
	cmp	al,6			; still in range?
	ja	dpN			; no, so ignore it
	jmp	dp5a

dp7:	cmp	al,'L'
	jne	dp7a
	call	needNum
	call	chkLen
	xor	al,4
	mov	byte ptr ss:[bx].PLAY_STATE+1,al
	jmp	dp1

dp7a:	cmp	al,'T'
	jne	dp7b
	call	needNum
	cmp	ax,32
	jb	dpX
	cmp	ax,255
	ja	dpX
	xor	al,120
	mov	byte ptr ss:[bx].PLAY_STATE+2,al
	jmp	dp1

dp7b:	cmp	al,'M'
	jne	dp7d
	call	playChar
	jc	dpX
	mov	ah,0
	cmp	al,'N'
	je	dp7c
	inc	ah
	cmp	al,'L'
	je	dp7c
	inc	ah
	cmp	al,'S'
	je	dp7c
	cmp	al,'F'
	je	dpN
	cmp	al,'B'
	je	dpN
	jmp	short dpX
dp7c:	mov	byte ptr ss:[bx].PLAY_STATE+3,ah
	jmp	dp1

dp7d:	cmp	al,';'			; a separator?
	je	dp7e			; yes
	cmp	al,'X'
	jne	dp7f
	lea	di,[plDepth]
	call	execStr			; DS:SI -> the X command's string
	jnc	dp7e
	jmp	dp8			; (it's empty)
dp7e:	jmp	dp1
dp7f:	jmp	dpX

ENDPROC	doPlay

NOTE_MAP	db	9,11,0,2,4,5,7		; A-G semitones
;
; PIT divisors for the notes of octave 0 (C through B, where A is 110Hz);
; each octave above that halves them.
;
DIV_TBL		dw	18243,17219,16252,15340,14479,13667
		dw	12899,12175,11492,10847,10238,9664

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getLen
;
; Returns the current PLAY length (L), which PLAY_STATE stores XORed with 4 (so
; that zero is the default of 4).
;
; Inputs:
;	BX -> heap
;
; Outputs:
;	AX = current PLAY length
;
; Modifies:
;	AX
;
; Called by:
;	doPlay
;
DEFPROC	getLen
	mov	al,byte ptr ss:[bx].PLAY_STATE+1
	xor	al,4
	mov	ah,0
	ret
ENDPROC	getLen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; playChar
;
; Returns the next non-space character of a PLAY or DRAW string, upper-cased.
;
; Inputs:
;	DS:SI -> PLAY characters (CX remaining)
;
; Outputs:
;	Carry clear if AL = next character (upper-cased), set if none
;
; Modifies:
;	AL, CX, SI
;
; Called by:
;	doPlay, gfxDraw
;
DEFPROC	playChar
	stc
	jcxz	pc9
	lodsb
	dec	cx
	cmp	al,' '
	je	playChar
	cmp	al,'a'
	jb	pc8
	sub	al,20h
pc8:	clc
pc9:	ret
ENDPROC	playChar

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; playNum
;
; Returns the decimal number at DS:SI in a PLAY or DRAW string, or for
; "=variable;", the variable's value (see getStrVar).  Spaces before the
; number are skipped, as MSBASIC does (eg, DRAW "BM 253,74").
;
; Inputs:
;	DS:SI -> PLAY characters (CX remaining)
;
; Outputs:
;	Carry clear if AX = decimal number, set if there are no digits
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	doPlay, drNum, drSigned, gfxDraw, needNum
;
DEFPROC	playNum
	call	playSkip
	jcxz	pn0
	cmp	byte ptr [si],'='	; variable (eg, "O=J;")?
	jne	pn0			; no
	inc	si
	dec	cx
	jmp	getStrVar		; yes (and it clears carry)
pn0:	push	bx
	sub	bx,bx			; BX = value
	sub	di,di			; DI = # digits
pn1:	jcxz	pn8
	mov	al,[si]
	sub	al,'0'
	cmp	al,9
	ja	pn8
	inc	si
	dec	cx
	inc	di
	cbw
	push	ax
	mov	ax,10
	mul	bx
	pop	bx
	add	bx,ax			; BX = BX * 10 + digit
	jmp	pn1
pn8:	xchg	ax,bx
	pop	bx
	cmp	di,1			; carry set if no digits
	ret
ENDPROC	playNum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; playSkip
;
; Skips any spaces at DS:SI in a PLAY or DRAW string.
;
; Inputs:
;	DS:SI -> PLAY characters (CX remaining)
;
; Outputs:
;	DS:SI -> the next non-space character (CX remaining)
;
; Modifies:
;	CX, SI
;
; Called by:
;	drSigned, playNum
;
DEFPROC	playSkip
	jcxz	psk9
	cmp	byte ptr [si],' '
	jne	psk9
	inc	si
	dec	cx
	jmp	playSkip
psk9:	ret
ENDPROC	playSkip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkLen
;
; Checks that a PLAY length (eg, L4) is 1-64.
;
; Inputs:
;	AX = length
;
; Outputs:
;	None (an "Illegal function call" error occurs if AX isn't 1-64)
;
; Modifies:
;	None
;
; Called by:
;	doPlay, needNum (via cl9), playNote (also via cl9)
;
DEFPROC	chkLen
	dec	ax
	cmp	ax,64
	inc	ax
	jae	cl9
	ret
cl9:	jmp	strIllegal
ENDPROC	chkLen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; needNum
;
; Like playNum, but the number is required.
;
; Inputs:
;	DS:SI -> PLAY characters (CX remaining)
;
; Outputs:
;	AX = decimal number (an "Illegal function call" error occurs if
;	there are no digits)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	doPlay
;
DEFPROC	needNum
	call	playNum
	jc	cl9
	ret
ENDPROC	needNum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; playNote
;
; Plays a note (or rest) of the given length at the current tempo, followed
; by any dots (each of which increases the duration by half), using the
; current mode (MN, ML, or MS).
;
; Inputs:
;	AX = length (1-64)
;	DX = note # (0-83, where 0 is C in octave 0), or -1 for a rest
;	BX -> heap
;	DS:SI -> PLAY characters (CX remaining)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	doPlay
;
DEFPROC	playNote
	call	chkLen
	push	dx
	mov	dl,byte ptr ss:[bx].PLAY_STATE+2
	xor	dl,120
	mov	dh,0
	mul	dx			; AX = tempo * length
	xchg	di,ax
	mov	dx,3
	mov	ax,0A980h		; DX:AX = 240000
	div	di			; AX = duration (ms)
pln1:	jcxz	pln2
	cmp	byte ptr [si],'.'
	jne	pln2
	inc	si
	dec	cx
	mov	dx,ax
	shr	dx,1
	add	ax,dx			; increase the duration by half
	jmp	pln1
pln2:	pop	dx
	test	dx,dx			; rest?
	js	pln8			; yes
	cmp	dx,84
	jae	cl9
	push	cx
	push	ax
	xchg	ax,dx
	mov	dl,12
	div	dl			; AL = octave, AH = semitone
	mov	cl,al
	mov	al,ah
	cbw
	xchg	di,ax
	shl	di,1
	mov	ax,cs:DIV_TBL[di]
	shr	ax,cl			; AX = PIT divisor
	call	speakerOn
	pop	ax			; AX = duration
	mov	di,ax
	shr	di,1
	shr	di,1			; DI = duration / 4 (for MS)
	mov	cl,byte ptr ss:[bx].PLAY_STATE+3
	cmp	cl,1
	ja	pln3			; MS
	jb	pln2a			; MN
	sub	di,di			; ML
pln2a:	shr	di,1			; DI = duration / 8 (for MN)
pln3:	sub	ax,di			; AX = duration on
	call	sleepMs
	call	speakerOff
	xchg	ax,di			; AX = duration off
	pop	cx
pln8:	jmp	sleepMs
ENDPROC	playNote

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; doSound
;
; Used by "SOUND frequency,duration", where frequency is 37-32767 Hz and
; duration is in clock ticks (18.2 per second).
;
; Like MSBASIC, SOUND starts the sound and returns immediately, so the program
; keeps running while the sound plays (the CLOCK driver turns it off; see
; IOCTL_SOUND); however, the next SOUND waits for the current one to finish,
; unless its duration is zero, which turns off the current sound.
;
; Inputs:
;	2 32-bit args on stack
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	genBeep, genSound
;
DEFPROC	doSound,FAR
	ARGVAR	sndFreq,dword
	ARGVAR	sndTicks,dword
	ENTER
	cmp	[sndTicks].HW,0
	jne	dsX
	mov	cx,[sndTicks].LW	; CX = duration
	sub	dx,dx			; DX = 0 (turn the sound off)
	jcxz	ds8
	mov	bx,[sndFreq].LW
	cmp	[sndFreq].HW,0
	jne	dsX
	cmp	bx,37
	jb	dsX
	cmp	bx,32767
	ja	dsX
	mov	dx,12h
	mov	ax,34DEh		; DX:AX = 1193182 (PIT frequency)
	div	bx			; AX = PIT divisor
	call	sndWait
	push	ax
	DOSUTIL	GETTIME,1		; AX = BIOS tick count (low word)
	add	ax,cx
	mov	bx,ss:[PSP_HEAP]
	mov	ss:[bx].SND_END,ax
	mov	byte ptr ss:[bx].SND_BUSY,1
	pop	dx			; DX = PIT divisor
ds8:	DOSUTIL	SOUND,0			; start (or stop) the sound
	LEAVE
	RETURN
dsX:	jmp	strIllegal
ENDPROC	doSound

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sndWait
;
; Waits for the current SOUND (if any) to finish, yielding to other sessions
; while we wait.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	doPlay, doSound
;
DEFPROC	sndWait
	push	ax
	push	bx
	push	dx
	mov	bx,ss:[PSP_HEAP]
	cmp	byte ptr ss:[bx].SND_BUSY,0
	je	sw9
sw1:	DOSUTIL	GETTIME,1		; AX = BIOS tick count (low word)
	sub	ax,ss:[bx].SND_END	; has the end tick been reached?
	jns	sw8			; yes
	DOSUTIL	YIELD
	jmp	sw1
sw8:	mov	byte ptr ss:[bx].SND_BUSY,0
sw9:	pop	dx
	pop	bx
	pop	ax
	ret
ENDPROC	sndWait

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; speakerOn
;
; Programs don't use the timer and speaker ports themselves (with IOPL 0,
; ring 3 code can't), so the CLOCK driver turns the speaker on, for 65535
; ticks (about an hour), which is effectively until speakerOff (or a CTRLC,
; which turns it off too; see ctrlc).
;
; Inputs:
;	AX = PIT divisor
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	playNote
;
DEFPROC	speakerOn
	push	cx
	push	dx
	xchg	dx,ax			; DX = PIT divisor
	mov	cx,-1			; CX = # of ticks
	jmp	short spk1
ENDPROC	speakerOn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; speakerOff
;
; Turns the speaker off.  Its spk1 entry point, which speakerOn jumps to
; after pushing CX and DX, requests the sound (see DOS_UTL_SOUND) with the PIT
; divisor in DX and the number of ticks in CX.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	playNote, speakerOn (via spk1)
;
DEFPROC	speakerOff
	push	ax
	push	cx
	push	dx
	sub	dx,dx			; DX = 0 (turn the sound off)
	DOSUTIL	SOUND,0
	pop	dx
	pop	cx
	pop	ax
	ret
	DEFLBL	spk1,near
	DOSUTIL	SOUND,0
	pop	dx
	pop	cx
	ret
ENDPROC	speakerOff

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sleepMs
;
; Waits for the specified number of milliseconds (see DOS_UTL_SLEEP).
;
; Inputs:
;	AX = # milliseconds
;
; Outputs:
;	None
;
; Modifies:
;	DX
;
; Called by:
;	playNote
;
DEFPROC	sleepMs
	test	ax,ax
	jz	sm9
	push	ax
	push	cx
	xchg	dx,ax
	sub	cx,cx			; CX:DX = # milliseconds
	DOSUTIL	SLEEP
	pop	cx
	pop	ax
sm9:	ret
ENDPROC	sleepMs

CODE	ENDS

	end
