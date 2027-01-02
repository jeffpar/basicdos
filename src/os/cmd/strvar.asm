;
; BASIC-DOS PLAY and DRAW String Variables, and INPUT's Item Checks
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The functions that PLAY and DRAW (see snd.asm and gfx.asm) use for the
; variables in their strings: "=variable;" for a number, and "Xvariable;" for
; a string of commands.
;
; Also, the functions that check what's typed for INPUT (see genInputKbd in
; genrec.asm), which are here only because this module has room for them.
;
	DOSFUNC equ 1
	include	cmd.inc
	include	fileio.inc
	include	fpu.inc

CODE    SEGMENT

	EXTNEAR	<strIllegal,findVar,callFPUFunc,fileItem>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; execStr
;
; Used by the X command in PLAY and DRAW strings (eg, DRAW "XA$;"), which
; executes the commands in the named string variable, and then resumes the
; string that contains the X command.  The caller's DS:SI and CX are pushed
; underneath our return address (and popped when the caller reaches the end
; of the X command's string, where it must check its depth), and up to 8
; X commands can be nested (eg, in a recursive DRAW).
;
; Inputs:
;	DS:SI -> variable name (CX = # characters left in the string)
;	SS:DI -> depth (byte)
;
; Outputs:
;	DS:SI -> characters of the variable (CX = length), and the depth is
;	incremented; carry is set if the string is empty (with DS:SI and CX
;	pushed, as above)
;
; Modifies:
;	AX, CX, DX, SI, DI, DS
;
; Called by:
;	doPlay, gfxDraw
;
DEFPROC	execStr
	cmp	byte ptr ss:[di],8	; are too many X commands in progress?
	jae	es9			; yes
	inc	byte ptr ss:[di]
	call	getStrPtr		; DX:AX -> string (DX = 0 if empty)
	pop	di			; DI = return address
	push	ds
	push	si
	push	cx			; save the containing string's state
	push	di
	mov	ds,dx
	mov	si,ax
	mov	cx,dx
	stc
	jcxz	es8			; empty string (carry set)
	lodsb
	mov	cl,al
	mov	ch,0			; CX = length, DS:SI -> characters
	clc
es8:	ret
es9:	jmp	strIllegal
ENDPROC	execStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getStrPtr
;
; Used for the X command in PLAY and DRAW strings (eg, DRAW "XA$;"), which
; uses the named string variable (see execStr).  It shares getStrVar's code,
; which parses the name and finds the variable.
;
; Inputs:
;	DS:SI -> name (CX = # characters left in the string)
;
; Outputs:
;	DX:AX -> string (its length, followed by its characters), or DX = 0
;	if the string is empty; carry is clear, and DS:SI and CX are advanced
;	past the name and ';' (an "Illegal function call" error occurs if the
;	name is invalid, or if the variable isn't a string)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	execStr
;
DEFPROC	getStrPtr
	mov	al,VAR_STR
	jmp	short gsv0
ENDPROC	getStrPtr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getStrVar
;
; Used for "=variable;" in PLAY and DRAW strings (eg, PLAY "O=J;"), which
; uses the value of the named numeric variable (getStrVar), and for the X
; command (eg, DRAW "XA$;"), which uses the named string variable (getStrPtr;
; see execStr).  The name ends at a semicolon (or the end of the string), and
; the variable's type comes from its suffix, if any (eg, "J%"), or else from
; the default type of its first letter (eg, DEFINT I-N).  A double is rounded
; to a long, and as in MSBASIC, a variable that doesn't exist yet has a value
; of zero (or is an empty string).
;
; Inputs:
;	DS:SI -> name (CX = # characters left in the string)
;
; Outputs:
;	AX = value (getStrVar), or DX:AX -> string (getStrPtr; its length,
;	followed by its characters), or DX = 0 if the string is empty; carry
;	is clear, and DS:SI and CX are advanced past the name and ';' (an
;	"Illegal function call" error occurs if the name is invalid, or if the
;	variable's type is wrong)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	getStrPtr (via gsv0), playNum
;
DEFPROC	getStrVar
	mov	al,0			; (a numeric type)
gsv0:	push	bx
	push	es
	push	bp
	mov	bp,sp
	push	ax			; [bp-2] = VAR_STR for getStrPtr
	sub	sp,VAR_NAMELEN+1	; (room for the name)
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> name buffer
	sub	bx,bx			; BX = length of name
gsv1:	jcxz	gsv2
	lodsb
	dec	cx
	cmp	al,';'			; end of name?
	je	gsv2			; yes
	cmp	al,'a'
	jb	gsv1a
	cmp	al,'z'
	ja	gsv1a
	sub	al,20h			; (upper-case it)
gsv1a:	cmp	bl,VAR_NAMELEN		; room for another character?
	jae	gsvX			; no
	stosb
	inc	bx
	jmp	gsv1
gsv2:	test	bx,bx			; any name?
	jz	gsvX			; no
	mov	ah,VAR_LONG
	mov	al,es:[di-1]		; AL = last character of name
	cmp	al,'%'
	je	gsv3
	mov	ah,VAR_STR
	cmp	al,'$'
	je	gsv3
	mov	ah,VAR_DOUBLE
	cmp	al,'!'
	je	gsv3
	cmp	al,'#'
	je	gsv3
	mov	al,es:[bp-(VAR_NAMELEN+3)]
	sub	al,'A'			; AL = index of 1st letter
	cmp	al,26
	jae	gsvX
	cbw
	mov	di,ss:[PSP_HEAP]
	add	di,ax
	mov	ah,ss:[di].DEFVARS	; AH = default type for that letter
	test	ah,ah			; set?
	jnz	gsv4			; yes
	mov	ah,VAR_LONG		; no, so it's VAR_LONG without an FPU
	cmp	word ptr ss:[PSP_FPUTBL]._SEG,0
	je	gsv4			; driver, and VAR_DOUBLE otherwise
	mov	ah,VAR_DOUBLE
	jmp	short gsv4
gsvX:	jmp	strIllegal
gsv3:	dec	bx			; (the suffix isn't part of the name)
gsv4:	push	cx
	push	si
	push	ds
	push	ss
	pop	ds			; (findVar requires DS = heap)
	lea	si,[bp-(VAR_NAMELEN+3)]
	mov	cx,bx			; DS:SI -> name, CX = length
	call	findVar			; DX:SI -> var data, AH = type
	jnc	gsv4a
	sub	ax,ax			; no such var, so its value is zero
	cwd				; (or for a string, it's empty)
	jmp	short gsv8
gsv4a:	mov	es,dx
	cmp	byte ptr [bp-2],VAR_STR	; is a string required?
	jne	gsv4b			; no
	cmp	ah,VAR_STR		; is the variable one?
	jne	gsvX			; no
	mov	ax,es:[si]
	mov	dx,es:[si+2]		; DX:AX -> string
	jmp	short gsv8
gsv4b:	cmp	ah,VAR_LONG
	jne	gsv5
	mov	ax,es:[si]		; AX = value
	jmp	short gsv8
gsv5:	cmp	ah,VAR_DOUBLE
	jne	gsvX
	lds	di,ss:[PSP_FPUTBL]	; DS:DI -> FPUTBL
	mov	ax,ds
	test	ax,ax
	jz	gsvX
	push	ax
	push	[di].FPU_CVT1DL		; push the conversion function address
	mov	di,sp
	push	es
	push	si			; push a pointer to the double
	call	dword ptr ss:[di]	; and replace it with a long
	pop	ax			; AX = value
	add	sp,6			; (discard the high word, address)
gsv8:	pop	ds
	pop	si
	pop	cx
	mov	sp,bp
	pop	bp
	pop	es
	pop	bx
	clc
	ret
ENDPROC	getStrVar

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; inputItem
;
; Used by "INPUT" from the keyboard for each variable, to check the next item
; of the line read by inputLine before fileItem gets it.  As in MSBASIC, the
; line must have exactly one item for each variable, separated by commas, and
; a numeric variable's item must be a number (or empty); if not, we zero
; INP_MAX, so that inputDone will ask for the line again.
;
; fileItem ends a numeric item at a space, too, so we change a numeric type to
; a string, since the item is a string until strVal converts it, and then the
; delimiter is always a comma (or the end of the line).
;
; There's a comma before every item (even the first; see inputLine), which we
; zero, so if inputDone finds one before FILE_POS, there's another item.
;
; If STDIN isn't the console, we don't check anything, since a file can't
; enter a line again, and if there's no FPU driver, we don't check numbers.
;
; Inputs:
;	32-bit return value
;	16-bit variable type (popped)
;
; Outputs:
;	32-bit return value updated (the item's string value; see fileItem)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genInputKbd (generated code)
;
DEFPROC	inputItem,FAR
	RETVAR	retII,dword
	ARGVAR	wIIType,word
	LOCVAR	iiValue,byte,8		; (ignored)
	ENTER
	push	ds
	push	ss
	pop	ds
	mov	al,ds:[PSP_PFT][STDIN]
	cmp	al,ds:[PSP_PFT][STDERR]	; is STDIN the console?
	jne	ii9			; no
	mov	bx,ds:[PSP_HEAP]
	lea	si,[bx].LINEBUF
	mov	al,byte ptr [bx].FILE_POS
	mov	ah,0
	add	si,ax			; SI -> next item, or the line's CR
	sub	byte ptr [si-1],','	; is there a comma before it?
	jne	ii8			; no, so there's no item
	cmp	byte ptr [wIIType],VAR_STR ; string variable?
	je	ii9			; yes
	cmp	word ptr ds:[PSP_FPUTBL]._SEG,0
	je	ii9			; no FPU driver
	mov	byte ptr [wIIType],VAR_STR
ii2:	lodsb
	cmp	al,' '
	je	ii2
	cmp	al,CHR_TAB
	je	ii2
	cmp	al,'&'			; hex or octal prefix?
	je	ii9			; yes, so let strVal deal with it
	dec	si
	mov	ax,[si]
	or	ah,20h
	cmp	ax,'x0'			; "0x" hex prefix?
	je	ii9			; yes
	push	bx
	push	ss
	pop	es
	lea	di,[iiValue]
	mov	bx,FPU_ATOD
	call	callFPUFunc		; SI -> whatever follows the number
	pop	bx
	cmp	byte ptr [si],'%'	; integer suffix?
	jne	ii3			; no
	inc	si
ii3:	lodsb
	cmp	al,' '
	je	ii3
	cmp	al,CHR_TAB
	je	ii3
	cmp	al,','			; was that the entire item?
	je	ii9			; yes
	cmp	al,CHR_RETURN
	je	ii9			; yes
ii8:	mov	[bx].LINEBUF.INP_MAX,0	; no, so the line needs to be redone
ii9:	pop	ds
	LEAVE
	jmp	fileItem
ENDPROC	inputItem

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; inputDone
;
; Used by "INPUT" from the keyboard after its last variable, to check whether
; the line matched the variables (see inputItem).  If not, we display MSBASIC's
; message, and the statement starts over (see genInputKbd).
;
; Inputs:
;	None
;
; Outputs:
;	Carry set if the statement must start over
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	genInputKbd (generated code)
;
DEFPROC	inputDone,FAR
	mov	al,ss:[PSP_PFT][STDIN]
	cmp	al,ss:[PSP_PFT][STDERR]	; is STDIN the console?
	jne	id8			; no
	mov	bx,ss:[PSP_HEAP]
	mov	al,byte ptr ss:[bx].FILE_POS
	mov	ah,0
	xchg	si,ax
	cmp	byte ptr ss:[bx+si].LINEBUF-1,','
	je	id1			; there's another item after the last
	cmp	ss:[bx].LINEBUF.INP_MAX,0 ; any missing or invalid items?
	jne	id8			; no
id1:	PRINTF	<"?Redo from start",13,10>
	stc
	ret
id8:	clc
	ret
ENDPROC	inputDone

CODE	ENDS

	end
