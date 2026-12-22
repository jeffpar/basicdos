;
; BASIC-DOS Command History and Filename Completion
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; readCmd, which the main loop calls to read a command, addHist, and
; HISTORY$.  The history is a block of HIST_SIZE bytes (see HIST_SEG),
; allocated when the first command is added, with the commands (the startup
; command, if any, and those entered at the prompt) stored as length-prefixed
; strings, newest first, followed by a zero length; the oldest commands are
; dropped to make room for new ones.  readCmd also completes filenames when
; TAB is pressed (see tabCmd).
;
; This module is not part of COMMAND's core (see CMD.LRF and HEAP.ASM): when
; only the core is loaded, the main loop calls DOS_TTY_INPUT instead, and
; genFuncExpr refuses HISTORY$ with "Not enough memory".
;
	DOSFFB equ 1
	DOSFUNC equ 1
	include	cmd.inc

CODE    SEGMENT

	EXTNEAR	<allocStr,strIllegal>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

HIST_SIZE	equ	1024		; size of the history block, in bytes
;
; Filename completion's state, which tabCmd keeps in TOKENBUF, since that's
; unused until the command is entered.
;
TABDATA		struc
TAB_DTA		db size FFB + 1 dup (?)	; 00h: DTA (and a byte for PATHCHAR)
TAB_SPEC	db   69 dup (?)		; 2Ch: word to complete, "**.*", null
TAB_WLEN	dw	?		; 71h: length of the word (in TAB_SPEC)
TAB_NAME	db	?		; 73h: position of the name in the line
TAB_POS		db	?		; 74h: cursor position (-1: no search)
TAB_COLS	dw	?		; 75h: line's start column and length
TAB_WORD	db	?		; 77h: position of the word in the line
TAB_QUOT	db	?		; 78h: is the word quoted? (2 if by us)
TAB_PRE		db   65 dup (?)		; 79h: room for a quote and directory
TAB_FULL	db  257 dup (?)		; BAh: name (and PATHCHAR or quote)
TABDATA		ends

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readCmd
;
; Reads a command into INPUTBUF with DOS_UTL_EDITLN, which returns UP and
; DOWN to us (after erasing the line), so that we can display the next older
; or newer command in the history that begins with the characters typed (any
; command, if none were typed), and TAB, so that we can complete a filename
; (see tabCmd).  The typed line is saved in LINEBUF, as entry 0 (see getHist),
; so that DOWN can return to it.  An entered command is added to the history,
; unless it's empty or the same as the newest one.  If there's no memory for
; the history, this is the same as DOS_TTY_INPUT.
;
; Inputs:
;	BX -> CMDHEAP
;	DX -> INPUTBUF
;	DS = ES = SS
;
; Outputs:
;	INPUTBUF filled in, as for DOS_TTY_INPUT
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	readCmd
	call	histBlock		; is there a history block?
	jnc	gl1			; yes
	mov	ah,DOS_TTY_INPUT	; no memory, so no history
	int	21h
	ret

gl1:	sub	cx,cx			; CX = entry # (0 for the typed line)
	mov	al,1			; AL = 1 for editing notifications
gl2:	mov	[bx].TOKENBUF.TAB_POS,-1; no completion search (see tabCmd)
	call	chkOlder		; ignore UP if there's no older command
	lea	dx,[bx].INPUTBUF
	DOSUTIL	EDITLN			; AX = key, unless the line was entered
gl2a:	cmp	al,CHR_TAB		; TAB?
	je	gl10			; yes
	cmp	al,CHR_CTRLE		; UP?
	je	gl3			; yes
	cmp	al,CHR_CTRLX		; DOWN?
	jne	gl8			; no, so it was entered (see addHist)

gl3:	test	cx,cx			; is the typed line displayed?
	jnz	gl4			; no
	lea	si,[bx].INPUTBUF.INP_CNT
	lea	di,[bx].LINEBUF
	mov	cl,[si]
	inc	cx			; CX = length byte and characters
	rep	movsb			; save the typed line as entry 0

gl4:	mov	dx,cx			; DX = entry # to check
gl5:	inc	dx			; UP checks the next older entry
	cmp	al,CHR_CTRLE		; UP?
	je	gl6			; yes
	dec	dx
	dec	dx			; DOWN checks the next newer entry
	js	gl7			; none is newer than the typed line
gl6:	call	getHist			; ES:SI -> entry DX
	jc	gl7			; there's none older than the oldest
	call	chkPrefix		; does it begin with the typed line?
	jne	gl5			; no
	mov	cx,dx			; CX = entry # to display
;
; Display entry CX: either the one we found, or if there was none, the one
; that was displayed before (which the line editor erased).
;
gl7:	mov	dx,cx
	call	getHist			; ES:SI -> entry CX
	push	cx
	push	ds
	push	es
	pop	ds			; DS:SI -> entry
	ASSUME	DS:NOTHING
	push	ss
	pop	es
	lea	di,[bx].INPUTBUF.INP_CNT
	mov	cl,[si]
	mov	ch,0
	inc	cx			; CX = length byte and characters
	rep	movsb			; copy the entry to INPUTBUF
	pop	ds
	ASSUME	DS:DATA
	pop	cx
	mov	al,3			; AL = 3 to display the entry, too
	jmp	gl2
;
; Complete the filename at the cursor, and display the line again with the
; cursor after it.  The line displayed is then the typed line (entry 0).
; The line editor leaves the line displayed for TAB (with its starting column
; and display length in DX), and tabPut erases it only if the line changes,
; so a search that finds nothing redisplays nothing.
;
gl10:	mov	[bx].TOKENBUF.TAB_COLS,dx
	call	tabCmd			; CL = cursor position
	push	cx
	sub	cx,cx			; CX = 0 (the typed line)
	mov	al,7			; AL = 7 to restore the cursor, too
	call	chkOlder
	pop	cx
	mov	ch,byte ptr [bx].TOKENBUF.TAB_COLS
	cmp	byte ptr [bx].TOKENBUF.TAB_COLS+1,0
	je	gl11			; the line was erased (or was empty)
	or	al,10h			; it's still displayed (CH = column)
gl11:	lea	dx,[bx].INPUTBUF
	DOSUTIL	EDITLN
	sub	cx,cx			; CX = 0 (the typed line)
	jmp	gl2a
ENDPROC	readCmd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; addHist
;
; Adds the command in INPUTBUF to the history, unless it's empty or the same
; as the newest command (or there's no memory for the history).  readCmd
; enters at gl8 when a line is entered, and cmdInit calls us with the startup
; command.
;
; Inputs:
;	BX -> CMDHEAP
;	DS = ES = SS
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	cmdInit, readCmd
;
DEFPROC	addHist
	call	histBlock		; is there a history block?
	jc	gl9			; no
gl8:	mov	es,[bx].HIST_SEG
	lea	si,[bx].INPUTBUF.INP_CNT
	mov	cl,[si]
	mov	ch,0			; CX = # characters
	jcxz	gl9			; none
	inc	cx			; CX = size of the new entry
	sub	di,di			; ES:DI -> newest entry
	push	cx
	push	si
	repe	cmpsb			; is it the same as the newest?
	pop	si
	pop	cx
	je	gl9			; yes
;
; Find how many bytes of older entries we can keep, along with the new entry
; and a zero length.
;
	mov	dx,HIST_SIZE
	sub	dx,cx			; DX = room for older entries + a zero
	sub	di,di
gl8a:	mov	al,es:[di]
	mov	ah,0
	test	al,al			; end of the entries?
	jz	gl8b			; yes
	inc	ax
	add	ax,di			; AX -> next entry
	cmp	ax,dx			; does this entry fit?
	jae	gl8b			; no, so drop it (and the rest)
	xchg	di,ax
	jmp	gl8a
gl8b:	push	ds
	push	es
	pop	ds			; DS = history block
	ASSUME	DS:NOTHING
	mov	si,di			; SI = # bytes to keep
	add	di,cx
	mov	byte ptr [di],0		; store the new zero length
	push	cx
	mov	cx,si
	dec	si			; SI -> last byte to keep
	dec	di			; DI -> its new position
	std
	rep	movsb			; make room for the new entry
	cld
	pop	cx
	pop	ds
	ASSUME	DS:DATA
	sub	di,di
	lea	si,[bx].INPUTBUF.INP_CNT
	rep	movsb			; and store it
gl9:	push	ss
	pop	es
	ret
ENDPROC	addHist

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; histBlock
;
; Allocates the history block (HIST_SEG), if it isn't allocated yet.
;
; Inputs:
;	BX -> CMDHEAP
;	DS = ES = SS
;
; Outputs:
;	Carry clear if there's a history block, set if there's no memory
;
; Modifies:
;	AX
;
; Called by:
;	addHist, readCmd
;
DEFPROC	histBlock
	mov	ax,[bx].HIST_SEG
	test	ax,ax			; is there a history block yet?
	jnz	hb9			; yes (carry clear)
	push	bx
	mov	bx,HIST_SIZE / 16
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_HIGH
	int	21h
	pop	bx
	jc	hb9
	mov	[bx].HIST_SEG,ax
	push	es
	mov	es,ax
	mov	byte ptr es:[0],0	; no commands yet (and carry clear)
	pop	es
hb9:	ret
ENDPROC	histBlock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getHist
;
; Returns the specified command history entry (in HIST_SEG), or LINEBUF for
; entry 0.
;
; Inputs:
;	BX -> CMDHEAP
;	DX = entry # (1 for the newest command, or 0 for LINEBUF; see readCmd)
;
; Outputs:
;	Carry clear if the entry exists, and ES:SI -> its length byte
;
; Modifies:
;	SI, DI, ES
;
; Called by:
;	chkOlder, readCmd, strHistory
;
DEFPROC	getHist
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	ax
	push	ss
	pop	es
	lea	si,[bx].LINEBUF		; ES:SI -> entry 0
	mov	di,dx
	test	di,di			; entry 0?
	jz	gh9			; yes (carry clear)
	mov	es,ss:[bx].HIST_SEG
	sub	si,si
gh1:	mov	al,es:[si]
	cmp	al,1			; end of the entries?
	jb	gh9			; yes (carry set)
	dec	di			; is this the entry?
	jz	gh9			; yes (carry clear)
	mov	ah,0
	inc	ax
	add	si,ax			; SI -> next entry
	jmp	gh1
gh9:	pop	ax
	ret
ENDPROC	getHist

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkPrefix
;
; Checks whether a history entry begins with the line typed so far, ignoring
; case, for the Up and Down prefix search (see readCmd).
;
; Inputs:
;	BX -> CMDHEAP
;	ES:SI -> history entry
;
; Outputs:
;	ZF set if the entry begins with the typed line (in LINEBUF)
;
; Modifies:
;	SI, DI
;
; Called by:
;	chkOlder, readCmd
;
DEFPROC	chkPrefix
	push	ax
	push	cx
	mov	di,si			; ES:DI -> entry
	lea	si,[bx].LINEBUF		; DS:SI -> typed line
	mov	cl,[si]
	mov	ch,0			; CX = # characters typed
	cmpsb				; is the entry at least as long?
	ja	cp9			; no (ZF clear)
	jcxz	cp8			; nothing was typed
cp1:	lodsb				; AL = typed character
	mov	ah,es:[di]		; AH = entry's character
	inc	di
	xor	al,ah			; the same?
	jz	cp2			; yes
	cmp	al,20h			; or do they differ only in case?
	jne	cp9			; no (ZF clear)
	or	ah,20h
	sub	ah,'a'
	cmp	ah,'z'-'a'		; and are they letters?
	ja	cp9			; no (ZF clear)
cp2:	loop	cp1
cp8:	cmp	ax,ax			; ZF set (a match)
cp9:	pop	cx
	pop	ax
	ret
ENDPROC	chkPrefix

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkOlder
;
; Checks whether UP could display an older command than entry CX: for the
; typed line (entry 0), any command, since the characters it will begin with
; aren't known yet, and otherwise, one that begins with the typed line (see
; readCmd).  If there's none, DOS_UTL_EDITLN is told to ignore UP, so that
; the line is left alone.
;
; Inputs:
;	AL = DOS_UTL_EDITLN options
;	BX -> CMDHEAP
;	CX = entry # displayed
;
; Outputs:
;	AL updated (bit 3 set if UP should be ignored)
;
; Modifies:
;	AL, SI, DI
;
; Called by:
;	readCmd
;
DEFPROC	chkOlder
	push	dx
	push	es
	mov	dx,cx
co1:	inc	dx
	call	getHist			; ES:SI -> entry DX
	jc	co8			; there's no older entry
	jcxz	co9			; any entry will do for the typed line
	call	chkPrefix		; does it begin with the typed line?
	jne	co1			; no
	jmp	short co9
co8:	or	al,8			; ignore UP
co9:	pop	es
	pop	dx
	ret
ENDPROC	chkOlder

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tabCmd
;
; Completes the word that ends at the cursor with the first file or directory
; whose name begins with the word's name (the part after its last PATHCHAR or
; colon), replacing the name (and adding PATHCHAR to a directory).  If TAB is
; pressed again, with no other keys, the next matching name replaces it, and
; after the last one, the typed name is restored (UP or DOWN ends the search,
; too).  To search inside a completed directory, PATHCHAR is typed again,
; and the name replaces it.  If there's no word (eg, the cursor follows a
; space), a TAB is inserted.  With BASDOS32, names are matched and completed
; with their long names (see tabFind), and a name that contains a space (or
; one of "+,;=") gets a quote before the word, unless the cursor is already
; inside quotes, in which case the word begins after the quote; a quoted
; filename also gets a closing quote (but a directory doesn't, so that the
; path can go on).
;
; The search's state is in TOKENBUF (see TABDATA), and LINEBUF has a copy of
; the line, so that we can tell whether the line has been changed since the
; last completion.
;
; Inputs:
;	AH = cursor position
;	BX -> CMDHEAP
;	INPUTBUF has the line (as DOS_UTL_EDITLN returned it)
;	DS = ES = SS
;
; Outputs:
;	CL = cursor position; INPUTBUF updated
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	readCmd
;
DEFPROC	tabCmd
	mov	al,ah
	mov	ah,0
	xchg	dx,ax			; DX = cursor position
	lea	si,[bx].INPUTBUF.INP_CNT
	cmp	dl,[bx].TOKENBUF.TAB_POS; where the last completion left it?
	jne	tc1			; no
	lea	di,[bx].LINEBUF
	mov	cl,[si]
	mov	ch,0
	inc	cx			; CX = length byte and characters
	repe	cmpsb			; is the line unchanged, too?
	jne	tc1			; no
	jmp	tc6			; yes, so find the next match

tc1:	mov	[bx].TOKENBUF.TAB_POS,dl
	lea	di,[bx].INPUTBUF.INP_DATA
	mov	si,di
	add	si,dx			; SI -> cursor
	mov	cx,dx			; CX = # characters before it
	mov	[bx].TOKENBUF.TAB_QUOT,ch
	jcxz	tc3
;
; If an odd number of quotes precedes the cursor, the word begins after the
; last one (and can contain spaces).
;
	push	cx
	push	di
	mov	ax,'"'			; AL = quote, AH = 0 (even)
tq1:	repne	scasb
	jne	tq2
	xor	ah,1			; AH = 1 if odd
	jcxz	tq2
	jmp	tq1
tq2:	pop	di
	pop	cx
	mov	[bx].TOKENBUF.TAB_QUOT,ah
	test	ah,ah			; is the cursor inside quotes?
	jz	tc2			; no
tq3:	dec	si
	cmp	[si],al			; is this the quote?
	jne	tq3			; no
	inc	si			; SI -> the word after it
	jmp	short tc3
;
; Find the start of the word: the first character after a space (or control
; character), quote, or symbol that separates filenames.
;
tc2:	mov	al,[si-1]
	cmp	al,CHR_SPACE
	jbe	tc3
	cmp	al,'"'
	je	tc3
	cmp	al,'|'
	je	tc3
	cmp	al,'+'			; '+' or ','?
	jb	tc2a
	cmp	al,','
	jbe	tc3
	cmp	al,';'			; ';', '<', '=', or '>'?
	jb	tc2a
	cmp	al,'>'
	jbe	tc3
tc2a:	dec	si
	loop	tc2

tc3:	mov	ax,si
	sub	ax,di
	mov	[bx].TOKENBUF.TAB_WORD,al
	mov	cx,dx
	add	cx,di
	sub	cx,si			; CX = length of the word
	jnz	tc4			; there is one
	mov	[bx].TOKENBUF.TAB_NAME,dl
	lea	si,[bx].TOKENBUF.TAB_SPEC
	mov	byte ptr [si],CHR_TAB
	inc	cx			; insert one TAB
	mov	dh,dl
	jmp	tc8
tc3a:	jmp	tc9

tc4:	cmp	cx,size TAB_SPEC - 5	; is there room for "**.*" and null?
	ja	tc3a			; no, so leave the word alone
;
; If the word ends with two PATHCHARs (eg, a PATHCHAR typed after a completed
; directory, to search inside it), leave the last one out of the word, so
; that the name replaces it.
;
	cmp	cx,2			; at least two characters?
	jb	tc4a			; no
	mov	di,si
	add	di,cx
	mov	ax,[di-2]		; AX = last two characters
	cmp	al,ah			; the same?
	jne	tc4a			; no
	cmp	al,[bx].PATH_CHAR	; and PATHCHAR?
	jne	tc4a			; no
	dec	cx			; yes, so leave the last one out
tc4a:	mov	[bx].TOKENBUF.TAB_WLEN,cx
;
; Copy the word to TAB_SPEC, noting where its name begins (DX) and whether
; the name has a period (AH).  The name gets "**" (and ".*" if it has no
; period): BASDOS treats that as "*" (and ".*"), while BASDOS32 treats it as
; a long-name pattern, since "*" doesn't end the name.
;
	lea	di,[bx].TOKENBUF.TAB_SPEC
	mov	dx,si			; DX -> name (so far)
	mov	ah,0
tc5:	lodsb
	stosb
	cmp	al,'.'			; period?
	jne	tc5a			; no
	mov	ah,al
tc5a:	cmp	al,':'
	je	tc5b
	cmp	al,[bx].PATH_CHAR
	jne	tc5c
tc5b:	mov	dx,si			; the name begins after PATHCHAR or ':'
	mov	ah,0
tc5c:	loop	tc5
	lea	si,[bx].INPUTBUF.INP_DATA
	sub	dx,si
	mov	[bx].TOKENBUF.TAB_NAME,dl
	mov	dh,ah
	mov	ax,'**'
	stosw
	test	dh,dh			; does the name have a period?
	jnz	tc5d			; yes
	mov	ax,'*.'
	stosw				; no, so match any extension
tc5d:	mov	byte ptr [di],0
	mov	ah,DOS_DSK_FFIRST
	jmp	short tc7

tc6:	mov	ah,DOS_DSK_FNEXT
tc7:	call	tabFind			; SI -> name, CX = length
	jc	tc7a			; no (more) matches
	call	tabQuote		; add quotes if needed
	call	tabPut			; replace the name
	jnc	tq10			; it fits
	cmp	dh,[bx].TOKENBUF.TAB_NAME; did we just add a quote?
	je	tc6			; no, so try the next
	dec	[bx].TOKENBUF.TAB_NAME	; yes, so undo that
	mov	[bx].TOKENBUF.TAB_QUOT,0
	jmp	tc6
tq10:	mov	cl,[bx].TOKENBUF.TAB_POS
	ret

;
; Restore the typed word (which replaces any quotes that we added, too).
;
tc7a:	lea	si,[bx].TOKENBUF.TAB_SPEC
	mov	cx,[bx].TOKENBUF.TAB_WLEN
	mov	dh,[bx].TOKENBUF.TAB_WORD
tc8:	call	tabPut
tc9:	mov	cl,-1
	xchg	cl,[bx].TOKENBUF.TAB_POS; CL = cursor (and no search now)
	ret
ENDPROC	tabCmd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tabQuote
;
; Adds quotes to the name that tabFind found, if the word is quoted, or if the
; name needs quotes (which then precede the whole word).  A command can't be
; quoted, so if the word is one (ie, it begins the line, or follows a "|" or
; ":"), we use the file's short name instead of a name that needs quotes.
;
; Inputs:
;	BX -> CMDHEAP
;	SI -> name (TAB_FULL), CX = length
;
; Outputs:
;	SI -> characters for tabPut, CX = length, DH = position to replace
;	from; if a quote was added before the word, TAB_NAME is updated (so
;	it's not DH) and TAB_QUOT is 2
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	tabCmd
;
DEFPROC	tabQuote
	mov	dh,[bx].TOKENBUF.TAB_NAME
	cmp	[bx].TOKENBUF.TAB_QUOT,0; is the word quoted?
	jne	tq8			; yes
;
; If the name contains a space (or one of "+,;="), put a quote (and the
; word's directory, if any) before it, and replace the word instead.
;
	push	cx
	push	si
tq4:	lodsb
	cmp	al,' '
	je	tq5
	cmp	al,'+'			; '+' or ','?
	jb	tq4a
	cmp	al,','
	jbe	tq5
	cmp	al,';'
	je	tq5
	cmp	al,'='
	je	tq5
tq4a:	loop	tq4
	pop	si
	pop	cx
	ret				; it doesn't need quotes
tq5:	pop	si			; SI -> name
	pop	cx
;
; Is the word a command?
;
	mov	al,[bx].TOKENBUF.TAB_WORD
	mov	ah,0
	mov	di,ax
tq6:	test	di,di			; does the word begin the line?
	jz	tq7			; yes
	dec	di
	mov	al,[bx+di].INPUTBUF.INP_DATA
	cmp	al,' '
	je	tq6
	cmp	al,'|'
	je	tq7			; yes
	cmp	al,':'
	jne	tq7a			; no
tq7:	lea	si,[bx].TOKENBUF.TAB_DTA.FFB_NAME
	jmp	tabLen			; use the short name
tq7a:	add	cx,si
	push	cx			; save the end of the name
	mov	al,dh
	mov	dh,[bx].TOKENBUF.TAB_WORD
	sub	al,dh
	cbw				; AX = length of the word's directory
	xchg	cx,ax
	sub	si,cx
	dec	si			; SI -> room for a quote and directory
	mov	di,si
	mov	al,'"'
	stosb
	push	si
	mov	al,dh
	mov	ah,0
	lea	si,[bx].INPUTBUF.INP_DATA
	add	si,ax			; SI -> the word's directory
	rep	movsb
	pop	si			; SI -> quote
	pop	cx
	sub	cx,si			; CX = new length
	inc	[bx].TOKENBUF.TAB_NAME	; the name moves after the quote
	mov	[bx].TOKENBUF.TAB_QUOT,2
tq8:	test	[bx].TOKENBUF.TAB_DTA.FFB_ATTR,10h
	jnz	tq9			; a directory has no closing quote
	mov	al,[bx].TOKENBUF.TAB_POS
	cmp	al,[bx].INPUTBUF.INP_CNT; does anything follow the cursor?
	jae	tq8a			; no
	mov	ah,0
	mov	di,ax
	cmp	[bx+di].INPUTBUF.INP_DATA,'"'
	je	tq9			; yes, a closing quote
tq8a:	mov	di,si
	add	di,cx
	mov	byte ptr [di],'"'
	inc	cx
tq9:	ret
ENDPROC	tabQuote

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tabFind
;
; Finds the first or next file or directory that matches TAB_SPEC, skipping
; "." and "..", with TAB_DTA as the DTA (and then restores the DTA), and
; copies its name to TAB_FULL: its full name (DOS_DSK_GETCWD with DL = 7Fh,
; which only BASDOS32 supports), or else its short name.
;
; Inputs:
;	AH = DOS_DSK_FFIRST or DOS_DSK_FNEXT
;	BX -> CMDHEAP
;
; Outputs:
;	Carry clear if found, SI -> name (TAB_FULL), CX = length (with
;	PATHCHAR, if a directory); carry set if not
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	tabCmd
;
DEFPROC	tabFind
	push	ax
	lea	dx,[bx].TOKENBUF.TAB_DTA
	mov	ah,DOS_DSK_SETDTA
	int	21h
	pop	ax
	lea	dx,[bx].TOKENBUF.TAB_SPEC
	mov	cx,10h			; DIRATTR_SUBDIR (for directories)
tf1:	int	21h
	jnc	tf1a
;
; BASDOS32 allows a long-name pattern only on a FAT volume, so on any other
; (eg, a CD-ROM), remove one "*" from "**" and search again.
;
	cmp	al,ERR_ACCDENIED
	stc
	jne	tf2
	mov	di,dx
	add	di,[bx].TOKENBUF.TAB_WLEN
	lea	si,[di+1]
	cmp	byte ptr [si],'*'	; have we already done that?
	stc
	jne	tf2			; yes
	push	cx
	mov	cx,4
	rep	movsb
	pop	cx
	mov	ah,DOS_DSK_FFIRST
	jmp	tf1
tf1a:	mov	ah,DOS_DSK_FNEXT
	cmp	byte ptr [bx].TOKENBUF.TAB_DTA.FFB_NAME,'.'
	je	tf1			; skip "." and ".."
	lea	si,[bx].TOKENBUF.TAB_FULL
	mov	cx,size TAB_FULL - 1	; (leave room for PATHCHAR)
	mov	dl,7Fh
	mov	ah,DOS_DSK_GETCWD
	int	21h			; get the full name
	jnc	tf2			; (carry clear)
	mov	di,si
	lea	si,[bx].TOKENBUF.TAB_DTA.FFB_NAME
	mov	cx,size FFB_NAME
	rep	movsb			; or else the short name
	clc
tf2:	pushf
	mov	dx,PSP_DTA
	mov	ah,DOS_DSK_SETDTA
	int	21h			; restore the DTA
	popf
	jc	tf9
	lea	si,[bx].TOKENBUF.TAB_FULL
	DEFLBL	tabLen,near		; (tabQuote gets the short name here)
	mov	di,si
	mov	cx,size TAB_FULL
	mov	al,0
	repne	scasb
	dec	di			; DI -> null
	test	byte ptr [bx].TOKENBUF.TAB_DTA.FFB_ATTR,10h
	jz	tf3			; not a directory
	mov	al,[bx].PATH_CHAR
	stosb				; replace the null with PATHCHAR
tf3:	mov	cx,di
	sub	cx,si			; CX = length (and carry clear)
tf9:	ret
ENDPROC	tabFind

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tabPut
;
; Replaces the characters from DH to the cursor (TAB_POS) with the
; specified characters, by building the new line in LINEBUF and then copying
; it to INPUTBUF, and moves the cursor (TAB_POS) after them.  If the line
; changes, we also erase the displayed line (see TAB_COLS), and zero its
; display length, so that readCmd displays the new line.
;
; Inputs:
;	BX -> CMDHEAP
;	DS:SI -> characters
;	CX = # characters
;	DH = position to replace from (usually TAB_NAME)
;
; Outputs:
;	Carry clear if replaced, set if the line would be too long
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	tabCmd
;
DEFPROC	tabPut
	cmp	ch,1			; more than 255 characters?
	cmc
	jc	tp9			; yes
	mov	al,[bx].INPUTBUF.INP_CNT
	sub	al,[bx].TOKENBUF.TAB_POS
	mov	dl,al			; DL = # characters after the cursor
	mov	ah,dh
	add	ah,cl			; AH = new cursor position
	jc	tp9
	add	al,ah			; AL = new length
	jc	tp9
	cmp	al,[bx].INPUTBUF.INP_MAX; is there room (and a RETURN)?
	cmc
	jc	tp9			; no
	lea	di,[bx].LINEBUF
	stosb				; store the new length
	push	si
	push	cx
	lea	si,[bx].INPUTBUF.INP_DATA
	mov	cl,dh
	rep	movsb			; copy the characters before the name
	pop	cx
	pop	si
	rep	movsb			; and the new characters
	mov	cl,[bx].TOKENBUF.TAB_POS
	lea	si,[bx].INPUTBUF.INP_DATA
	add	si,cx			; SI -> characters after the cursor
	mov	cl,dl
	rep	movsb			; and copy them, too
	mov	[bx].TOKENBUF.TAB_POS,ah
	lea	si,[bx].LINEBUF
	lea	di,[bx].INPUTBUF.INP_CNT
	mov	cl,[si]
	inc	cx			; CX = length byte and characters
	repe	cmpsb			; is the line unchanged?
	je	tp8			; yes
	dec	si
	dec	di
	inc	cx
	rep	movsb			; copy the rest of the new line
	xchg	cl,byte ptr [bx].TOKENBUF.TAB_COLS+1	; CX = length
	jcxz	tp8			; nothing is displayed
	mov	dl,CHR_BACKSPACE
	mov	ah,DOS_TTY_WRITE
tp7:	int	21h			; erase the displayed line
	loop	tp7
tp8:	clc
tp9:	ret
ENDPROC	tabPut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; strHistory (HISTORY$)
;
; Returns history entry n (1 for the newest command), or an empty string if
; there's no such entry.
;
; Inputs:
;	32-bit return value
;	32-bit entry # (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	pv7 (the PREDEF_VARS entry for HISTORY$)
;
DEFPROC	strHistory,FAR
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	RETVAR	retHist,dword
	ARGVAR	histNum,dword
	ENTER
	sub	cx,cx			; CX = length (none yet)
	mov	dx,[histNum].LW		; DX = entry #
	mov	ax,[histNum].HW
	test	ax,ax			; is the entry # negative?
	js	sh8			; yes
	jnz	sh1			; no, but there's no such entry
	mov	bx,ss:[PSP_HEAP]	; BX -> CMDHEAP
	cmp	ss:[bx].HIST_SEG,cx	; is there any history?
	je	sh1			; no
	test	dx,dx			; entry 0?
	jz	sh1			; yes (which is always empty)
	call	getHist			; ES:SI -> entry, if any
	jc	sh1
	lods	byte ptr es:[si]
	mov	cl,al			; CX = length
sh1:	push	ds
	push	es
	pop	ds			; DS:SI -> characters
	sub	ax,ax
	cwd				; DX:AX = empty string
	jcxz	sh2
	call	allocStr		; ES:DI -> new string
	mov	ax,di
	mov	dx,es
	inc	di
	rep	movsb
sh2:	pop	ds
	mov	[retHist]._OFF,ax
	mov	[retHist]._SEG,dx
	LEAVE
	RETURN
sh8:	jmp	strIllegal
ENDPROC	strHistory

CODE	ENDS

	end
