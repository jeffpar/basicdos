;
; BASIC-DOS CHAIN and MERGE
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; CHAIN replaces the running program with another, or with MERGE, merges
; another file's lines into it, and keeps running, like MSBASIC (keeping the
; variables that COMMON lists, or with ALL, every variable); the MERGE
; command merges a file's lines into the loaded program at the prompt, and
; RUN file runs a file (replacing the running program, if any), while RUN in
; a program restarts it.
;
; This module is not part of COMMAND's core (see CMD.LRF and HEAP.ASM): when
; only the core is loaded, genCommands refuses CHAIN, cmdDOS refuses MERGE,
; and cmdRun refuses RUN file (and RUN in a program), with "Not enough memory"
; (see genUpper).
;
	DOSFUNC equ 1
	include	cmd.inc
	include	gen.inc
	include	8086.inc

CODE    SEGMENT

	EXTNEAR	<genStr,genLong,genPushZeroLong,genPushImmByteAL,genCallCS>
	EXTNEAR	<getNextToken,peekNextToken,peekNextSymbol>
	EXTNEAR	<genInit,genMore,findLabel,genJmp5,rtError,ctrlc>
	EXTNEAR	<releaseStr,findProgram,openError,freeAllCode,freeAllVars>
	EXTNEAR	<chkProgram,cmdLoad,storeLine,nextLine,freeAllBlocks>
	EXTNEAR	<getFileName,cmdRunFlags,closeFile,codeSeg,getNextSymbol>
	EXTNEAR	<addVar,findVar,getVarLen,freeVarStr,freeArray,freeCache>
	EXTNEAR	<evFree,getNum,usageError>
	EXTSTR	<BAS_EXT>
	EXTABS	<TOK_MERGE>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

CH_MERGE	equ	01h		; CHAIN MERGE
CH_ALL		equ	02h		; CHAIN ...,ALL
CH_RUN		equ	04h		; RUN (restart; see runFile)
CH_COMMON	equ	08h		; CHAIN (keep the COMMON variables)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genChain
;
; Generate code for "CHAIN [MERGE] file[,[line][,ALL]]", which pushes the
; filename, the line # (0 if none), and the CH_* flags for doChain (always
; including CH_COMMON).  CHAIN's DELETE option isn't supported.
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
;	KEYWORD_TOKENS (CHAIN)
;
DEFPROC	genChain
	mov	dx,CH_COMMON		; DX = CH_* flags
	mov	al,CLS_KEYWORD
	call	peekNextToken
	jbe	gch1
	cmp	al,TOK_MERGE		; CHAIN MERGE?
	jne	gch1			; no
	mov	si,ds:[PSP_HEAP]
	mov	bx,[si].TOKLET_NEXT	; yes, so consume MERGE
	inc	dx			; DX = CH_MERGE
gch1:	push	dx
	call	genStr			; push the filename
	jc	gch9
	cmp	al,','			; is there a line # (or ALL)?
	jne	gch3			; no
	call	peekNextSymbol
	cmp	al,','			; is the line # omitted?
	je	gch2			; yes
	call	genLong			; push the line #
	jc	gch9
	cmp	al,','			; is ALL next?
	je	gch4			; yes
	jmp	short gch5
gch2:	mov	si,ds:[PSP_HEAP]
	mov	bx,[si].TOKLET_NEXT	; consume the comma
	call	genPushZeroLong		; (no line #)
gch4:	mov	al,CLS_VAR
	call	getNextToken
	jbe	gch8
	cmp	cx,3			; is the name ALL?
	jne	gch8			; no (eg, DELETE)
	cmp	al,'A'
	jne	gch8
	mov	ax,[si+1]
	and	ax,0DFDFh		; (upper-case the rest)
	cmp	ax,'LL'
	jne	gch8
	pop	dx
	or	dl,CH_ALL
	push	dx
	jmp	short gch5
gch3:	call	genPushZeroLong		; no line #
gch5:	pop	ax			; AL = CH_* flags
	GENPUSHB al
	GENCALL	doChain
	ret
gch8:	stc
gch9:	pop	dx
	ret
ENDPROC	genChain

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genCommon
;
; Generate code for "COMMON var[()][,var[()]]...", which, as in MSBASIC,
; generates no code: it marks each variable (or with "()", array) as one that
; CHAIN passes to the next program (see keepCommon).  Each mark is a record
; in a var block, whose type is VAR_NONE (so that findVar never returns it
; for a variable, and the other var block walkers skip it, since it has no
; data), and whose name is the variable's key (see makeKey).  A COMMON takes
; effect when its line is generated, so it must come before the CHAIN.
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any but DI and ES
;
; Called by:
;	KEYWORD_TOKENS (COMMON)
;
DEFPROC	genCommon
	push	di
	push	es
	push	bp
	sub	sp,32
	mov	bp,sp			; SS:BP -> key buffer
gcm1:	mov	al,CLS_VAR
	call	getNextToken		; AH = CLS_VAR_*, SI -> name (CX chars)
	jbe	gcm8
	and	ah,VAR_TYPE		; AH = var type
	push	ax
	call	getNextSymbol		; AL = next symbol, if any
	pop	dx			; DH = var type
	jc	gcm8			; (it's not a symbol)
	push	ss
	pop	es
	mov	di,bp			; ES:DI -> key buffer
	cmp	al,'('			; an array?
	jne	gcm3			; no
	call	getNextSymbol
	jc	gcm8
	cmp	al,')'			; COMMON lists an array as "name()"
	jne	gcm8
;
; Build the array variable's name (the name and its element type's suffix;
; see findArray) in the key buffer, where makeKey turns it into a key.
;
	cmp	cx,30
	jbe	gcm2
	mov	cx,30
gcm2:	rep	movsb
	mov	al,'%'
	cmp	dh,VAR_LONG
	je	gcm2a
	mov	al,'$'
	cmp	dh,VAR_STR
	je	gcm2a
	mov	al,'#'
gcm2a:	stosb
	mov	cx,di
	mov	di,bp
	sub	cx,di			; CX = length of the array's name
	mov	si,di			; DS:SI -> the name (DS = SS)
	mov	dh,VAR_ARRAY
	call	getNextSymbol		; AL = next symbol, if any
	jc	gcm8
gcm3:	push	ax
	mov	ah,dh
	call	makeKey			; DS:SI -> key, CX = its length
	mov	ah,VAR_NONE
	call	addVar			; DX:SI -> the record's "data"
	pop	ax
	jc	gcm9
;
; addVar gives a VAR_NONE variable 2 bytes of data, but a record has none, so
; a new record's 2 bytes (the last in the block) become the end of the block.
; If the record already existed, it isn't at the end, so it's left alone.
;
	mov	es,dx
	mov	dx,es:[BLK_FREE]
	sub	dx,si
	cmp	dx,2			; a new record?
	jne	gcm4			; no
	mov	es:[BLK_FREE],si	; yes, so remove its data
gcm4:	cmp	al,','			; another variable?
	je	gcm1			; yes
	cmp	al,':'			; a colon ending the statement?
	je	gcm9			; yes (carry is clear)
	test	al,al			; the end of the line?
	jz	gcm9			; yes (carry is clear)
gcm8:	stc
gcm9:	lea	sp,[bp+32]
	pop	bp
	pop	es
	pop	di
	ret
ENDPROC	genCommon

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; makeKey
;
; Makes a COMMON record's name (see genCommon) from a variable's name and
; type: up to 30 characters of the name (a var block name is at most 31),
; followed by a digit for the type ('1' through '7'), so that different
; types of variables with the same name (eg, A, A$, and A() as "A#") get
; different keys.
;
; Inputs:
;	AH = var type (VAR_*)
;	CX = length of name
;	DS:SI -> name
;	ES:DI -> key buffer (32 bytes; it may be where the name is)
;
; Outputs:
;	CX = length of the key
;	DS:SI -> key (if DS = ES)
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	genCommon, keepCommon
;
DEFPROC	makeKey
	cmp	cx,30
	jbe	mk1
	mov	cx,30
mk1:	push	di
	rep	movsb			; copy the name
	mov	al,ah
	mov	cl,5
	shr	al,cl
	add	al,'0'			; AL = '1' through '7'
	stosb				; followed by the type digit
	mov	cx,di
	pop	di
	sub	cx,di			; CX = length of the key
	mov	si,di
	ret
ENDPROC	makeKey

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; doChain
;
; Used by "CHAIN [MERGE] file[,[line][,ALL]]", which replaces the running
; program, as MSBASIC does: the file's lines replace the program's text (or,
; with MERGE, are merged into it), the variables are freed (except those that
; COMMON lists, or with ALL, none of them; see keepCommon), and the program
; starts again at the line (or its first line), with
; the stack (and therefore any GOSUBs and FOR loops) reset to where it was
; when the program started (see ERR_SP in genCode), and no ON ERROR handler.
;
; The file is found before anything is freed, so a missing file is a runtime
; error (which an ON ERROR handler can catch); if the file can't be loaded
; after that, the program ends (via ctrlc).
;
; Inputs:
;	string value (filename)
;	32-bit line # (0 if none)
;	CH_* flags
;
; Outputs:
;	None (does not return)
;
; Modifies:
;	Any
;
; Called by:
;	genChain (generated code), runFile (via dc4a)
;
DEFPROC	doChain,FAR
	ARGVAR	pName,dword
	ARGVAR	lineNum,dword
	ARGVAR	chFlags,word
	ENTER
	push	ss
	pop	ds
	ASSUME	DS:DATA
	mov	bx,ds:[PSP_HEAP]
	cmp	[lineNum].HW,0		; is the line # out of range?
	mov	al,BERR_ILLFUNC		; ("Illegal function call")
	jne	dc8			; yes
	les	di,[pName]		; ES:DI -> filename
	ASSUME	ES:NOTHING
	call	releaseStr		; (which leaves the string intact)
	mov	si,di
	mov	ax,es
	push	ss
	pop	es
	ASSUME	ES:DATA
	lea	di,[bx].LINEBUF
	push	di
	sub	cx,cx
	test	si,si			; empty string?
	jz	dc1			; yes
	mov	ds,ax			; DS:SI -> filename
	ASSUME	DS:NOTHING
	lodsb
	mov	cl,al
	rep	movsb			; copy it to LINEBUF
	push	ss
	pop	ds
	ASSUME	DS:DATA
dc1:	pop	si			; SI -> LINEBUF
dc2:	cmp	di,si			; remove any trailing spaces
	je	dc3			; (eg, MUSIC.BAS's "MARCH ")
	cmp	byte ptr [di-1],' '
	jne	dc3
	dec	di
	jmp	dc2
dc3:	mov	[di],cl			; null-terminate the name
	mov	cx,di
	sub	cx,si			; CX = length of the name
	DOSUTIL	STRUPR
	mov	dx,offset BAS_EXT
	call	findProgram		; LINEBUF = the file's name, if found
	jnc	dc4
	cmp	al,ERR_BADDRIVE		; was there no such drive to search?
	mov	al,BERR_BADDRIVE	; ("Invalid drive")
	je	dc8			; right
	mov	al,BERR_NOFILE		; ("File not found")
dc8:	jmp	rtError
;
; We've found the file, so the current program is done: discard its stack
; and its code, and its variables too, except for any that COMMON listed, or
; all of them if ALL was given (see keepCommon).  runFile also
; enters here (at dc4a), with BX -> CMDHEAP, CX = CH_* flags, DX = line #,
; and the file's name in LINEBUF (unless CH_RUN keeps the program's text).
;
dc4:	mov	cx,[chFlags]
	mov	dx,[lineNum].LW
dc4a:	mov	sp,[bx].ERR_SP
	push	dx
	push	cx
	call	freeAllCode
	pop	ax			; AL = CH_* flags
	test	al,CH_ALL		; keeping the variables?
	jnz	dc5			; yes
	call	keepCommon		; no, just any COMMON ones
dc5:	test	al,CH_RUN		; restarting the program?
	jnz	dc5a			; yes
	lea	si,[bx].LINEBUF		; DS:SI -> the file's name
	test	al,CH_MERGE
	jnz	dc6
	mov	dx,offset BAS_EXT
	call	cmdLoad			; replace the program's text
	jmp	short dc6a
dc5a:	mov	al,[bx].GEN_FLAGS	; keep the program's text, and
	and	al,GEN_BATCH		; restart a BAT file as one
	jnz	dc6c
	jmp	short dc6b
dc6:	call	mergeFile		; or merge the file's lines into it
dc6a:	jc	dc9			; error (and a message was printed)
	mov	bx,ds:[PSP_HEAP]
dc6b:	mov	al,GEN_BASIC
dc6c:	sub	si,si
	call	genInit			; ES:DI -> the program's new code
	jbe	dc9			; (or there's nothing to run)
	ASSUME	ES:NOTHING
	pop	dx			; DX = line #
	mov	si,di			; SI -> where to start
	test	dx,dx			; was a line # given?
	jz	dc7			; no
;
; Start at the line the way GOTO does: generate a placeholder that becomes a
; JMP to the line once genMore reaches it (see genGoto).  Since the code may
; be kept for RUN (see keepCode), which must start at the first line, the code
; begins with a JMP around the placeholder, and we start just past that JMP.
;
	inc	di
	inc	di			; ES:DI -> the cap
	mov	ax,OP_JMPS OR (7 SHL 8)	; (skips the next 7 bytes)
	stosw
	mov	si,di
	mov	ax,OP_MOV_BP_SP
	stosw
	xchg	ax,dx			; AX = line #
	call	findLabel		; add a reference to the line
	call	genJmp5			; and generate its placeholder
	GENCALL	genMore			; and then the cap again
	mov	es:[BLK_FREE],di
dc7:	cmp	[bx].EVT_SEG,0		; did the program trap events?
	je	dc7a			; no
	call	evFree			; yes, but the new program doesn't
dc7a:	sub	ax,ax
	mov	[bx].ERR_NUM,ax		; no error or ON ERROR handler
	mov	[bx].ERR_ADDR._SEG,ax
	mov	dx,es
	call	codeSeg
	mov	ds,[bx].VBLKDEF.BDEF_NEXT
	ASSUME	DS:NOTHING
	push	dx
	push	si
	ret				; jump to the new code
dc9:	jmp	ctrlc
ENDPROC	doChain

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; keepCommon
;
; Frees the variables of a program that CHAIN is replacing, except for those
; that COMMON listed (see genCommon), which keep their places in the var
; blocks (their strings point back to them), with the others overwritten by
; VAR_DEAD bytes (and their strings and arrays freed).  The first pass over
; the var blocks does that, and the second removes the COMMON records, since
; the next program's own COMMONs decide what it passes on.  If no variable is
; kept (eg, there's no COMMON), or the flags in AL don't include CH_COMMON
; (eg, RUN), every variable is freed (see freeAllVars).  The program's code
; is already gone (see doChain), so nothing refers to the freed variables.
;
; Inputs:
;	AL = CH_* flags
;	DS = SS
;
; Outputs:
;	None
;
; Modifies:
;	CX, DX, SI, DI, ES
;
; Called by:
;	doChain
;
DEFPROC	keepCommon
	test	al,CH_COMMON		; is this a CHAIN?
	jnz	kc1			; yes
	jmp	freeAllVars
kc1:	push	ax
	push	bx
	push	bp
	sub	sp,32
	mov	bp,sp			; SS:BP -> key buffer
	mov	bx,1			; BL = pass (1), BH = 0 (none kept)
kc2:	mov	si,ds:[PSP_HEAP]
	mov	ax,[si].VBLKDEF.BDEF_NEXT
	jmp	short kc4
kc3:	mov	ax,es:[BLK_NEXT]
kc4:	test	ax,ax			; any more var blocks?
	jnz	kc5			; yes
	jmp	kc10
kc5:	mov	es,ax
	mov	di,size VBLK		; ES:DI -> first var in the block
kc6:	mov	al,es:[di]
	cmp	al,VAR_DEAD		; dead byte?
	jne	kc7			; no
	inc	di
	jmp	kc6
kc7:	jb	kc3			; end of the block
	mov	ah,al
	and	ax,(VAR_TYPE SHL 8) OR VAR_NAMELEN
	mov	cl,al
	mov	ch,0			; CX = length of name
	lea	si,[di+1]		; ES:SI -> name
	push	ax
	push	di
	mov	di,si
	add	di,cx			; ES:DI -> var data
	call	getVarLen		; AX = length of var data
	add	ax,di
	xchg	dx,ax			; DX -> next var
	pop	di
	pop	ax			; AH = var type
	test	ah,ah			; a COMMON record?
	jnz	kc8			; no
	cmp	bl,2			; yes, so remove it in the second pass
	je	kc9
	jmp	short kc9c
kc8:	cmp	bl,1			; a variable, which only the first
	jne	kc9c			; pass checks
	push	dx
	push	di
	push	es
	push	ds
	push	es
	pop	ds			; DS:SI -> name
	push	ss
	pop	es
	mov	di,bp			; ES:DI -> key buffer
	call	makeKey			; CX = length of key
	pop	ds			; DS:SI -> key
	mov	ah,VAR_NONE
	call	findVar			; is there a COMMON record for it?
	pop	es
	pop	di
	pop	dx
	jc	kc9			; no
	mov	bh,1			; yes, so keep the variable
	jmp	short kc9c
;
; Remove the var (or record) at ES:DI (ending at DX), freeing a variable's
; string or array first.
;
kc9:	push	dx
	mov	al,es:[di]
	mov	ah,al
	and	ax,(VAR_TYPE SHL 8) OR VAR_NAMELEN
	mov	cl,al
	mov	ch,0
	mov	si,di
	inc	si
	add	si,cx			; ES:SI -> var data
	cmp	ah,VAR_STR		; a string?
	jne	kc9a			; no
	push	es
	push	di
	les	di,es:[si]
	call	freeVarStr		; free its string (if any)
	pop	di
	pop	es
	jmp	short kc9b
kc9a:	cmp	ah,VAR_ARRAY		; an array?
	jne	kc9b			; no
	push	ds
	push	es
	push	di
	push	es
	pop	ds			; DS:SI -> array variable
	call	freeArray		; free its block (and strings)
	pop	di
	pop	es
	pop	ds
kc9b:	pop	dx
	mov	cx,dx
	sub	cx,di
	mov	al,VAR_DEAD
	rep	stosb			; ES:DI -> next var
	jmp	kc6
kc9c:	mov	di,dx			; ES:DI -> next var
	jmp	kc6
kc10:	test	bh,bh			; was any variable kept?
	jz	kc11			; no
	inc	bx			; BL = pass 2
	cmp	bl,2			; was that the first pass?
	jne	kc10a			; no
	jmp	kc2
kc10a:	lea	sp,[bp+32]
	pop	bp
	pop	bx
;
; Like freeAllVars, free the functions (and any cached code), and reset
; OPTION BASE (each array keeps its own lower bound).
;
	call	freeCache
	mov	si,ds:[PSP_HEAP]
	mov	[si].OPT_BASE,0
	lea	si,[si].FBLKDEF
	call	freeAllBlocks
	pop	ax
	ret
kc11:	lea	sp,[bp+32]
	pop	bp
	pop	bx
	pop	ax
	jmp	freeAllVars
ENDPROC	keepCommon

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdMerge
;
; Process "MERGE file", which merges the lines of a BAS file into the loaded
; program (see mergeFile).  The file is found the same way LOAD finds it (see
; findProgram), but only as a .BAS file.  A running program must use CHAIN
; MERGE instead.
;
; Inputs:
;	BX -> CMDHEAP
;	DS:SI -> filespec (with length CX)
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (MERGE)
;
DEFPROC	cmdMerge
	call	chkProgram		; is a program running?
	jc	cm9			; yes
	mov	dx,offset BAS_EXT
	call	findProgram		; find the file
	jnc	mergeFile
	jmp	openError		; report error (AX) opening file (SI)
cm9:	ret
ENDPROC	cmdMerge

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; runFile
;
; Process "RUN [file]" when a file is given or a program is running (see
; cmdRun), as in MSBASIC.  The file is a BAS file, found the same way MERGE
; finds it (see findProgram), and if it isn't found, RUN fails like any other
; command (see cmdDOS).  At the prompt, RUN file is LOAD file followed by RUN.
; In a program, RUN file replaces the program, as CHAIN file does (see
; doChain), and RUN alone restarts the program (as a BAT file, if it is one),
; and either way, all open files are closed first.  An empty string variable
; (eg, RUN E$) is the same as RUN alone.  A number instead of a file (eg, RUN
; 100) restarts the program at that line, which only a program can do.
;
; Inputs:
;	BX -> CMDHEAP
;	DI -> TOKENBUF
;
; Outputs:
;	Carry set if the file couldn't be found or loaded; otherwise, whatever
;	RUN returns (in a program, it doesn't return)
;
; Modifies:
;	Any
;
; Called by:
;	cmdRun (through genUpper)
;
DEFPROC	runFile
	mov	dl,[bx].CMD_ARG
	sub	cx,cx			; (no default)
	call	getFileName		; DS:SI -> filename, CX = length
	mov	al,CH_RUN		; AL = CH_* flags (if there's no file)
	mov	dx,0			; DX = line # (none)
	jc	rf1			; there's no file (or it's empty)
;
; If the name is all digits, it's the line to restart the program at.
;
	push	si
	add	cx,si			; CX -> end of the name
	call	getNum			; AX = value, SI -> 1st non-digit
	cmp	si,cx			; was that all of it?
	pop	si
	jne	rf0			; no, so it's a file
	xchg	dx,ax			; DX = line #
	cmp	[bx].CBLKDEF.BDEF_NEXT,0; is a program running?
	mov	al,CH_RUN
	jne	rf3			; yes
	jmp	usageError		; no ("Syntax error")
rf0:	sub	cx,si			; CX = length again
	push	dx
	mov	dx,offset BAS_EXT
	call	findProgram		; find the file
	pop	dx
	jc	rf8
	mov	al,0			; AL = CH_* flags (none)
rf1:	cmp	[bx].CBLKDEF.BDEF_NEXT,0; is a program running?
	jne	rf3			; yes
	test	al,al			; is there a file?
	jnz	rf2			; no
	mov	dx,offset BAS_EXT
	call	cmdLoad			; yes, so load it
	jc	rf9
rf2:	mov	al,GEN_BASIC
	jmp	cmdRunFlags		; and run it
rf3:	push	dx
	push	ax
	push	bx
	sub	ax,ax
	push	ax
	push	ax			; push 0 (all files)
	push	cs
	call	closeFile		; close them (a FAR function)
	pop	bx
	pop	cx			; CX = CH_* flags
	pop	dx			; DX = line # (if any)
	jmp	dc4a			; replace or restart the program
rf8:	jmp	openError		; report error (AX) opening file (SI)
rf9:	ret
ENDPROC	runFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mergeFile
;
; Loads a file into text blocks of its own (see cmdLoad), and then adds each
; of its lines to the program, replacing any line with the same # (see
; storeLine).  Every line must be numbered, except blank lines, which are
; skipped.
;
; Inputs:
;	BX -> CMDHEAP
;	DS:SI -> filename
;
; Outputs:
;	Carry clear if successful, set if error (and a message was printed)
;
; Modifies:
;	Any
;
; Called by:
;	cmdMerge, doChain
;
DEFPROC	mergeFile
	sub	ax,ax
	xchg	ax,[bx].TBLKDEF.BLK_NEXT; set the program's text aside
	push	ax
;
; cmdLoad records the file's name (see setName), but the program keeps its own.
;
	push	word ptr ds:[PSP_FCB1+1]
	push	word ptr ds:[PSP_FCB1+3]
	push	word ptr ds:[PSP_FCB1+5]
	push	word ptr ds:[PSP_FCB1+7]
	mov	dx,offset BAS_EXT
	call	cmdLoad			; and load the file
	pop	word ptr ds:[PSP_FCB1+7]
	pop	word ptr ds:[PSP_FCB1+5]
	pop	word ptr ds:[PSP_FCB1+3]
	pop	word ptr ds:[PSP_FCB1+1]
	mov	bx,ds:[PSP_HEAP]
	pop	ax
	xchg	ax,[bx].TBLKDEF.BLK_NEXT; AX = the file's text
	push	ax			; (until it's freed below)
	jc	mf8
	mov	es,ax
	ASSUME	ES:NOTHING
	mov	di,size TBLK - 3
	sub	cx,cx
mf1:	call	nextLine		; ES:DI -> line (AX = #, CX = length)
	cmc
	jnc	mf8			; no more lines
	test	ax,ax			; an unnumbered line?
	jnz	mf2			; no
	jcxz	mf1			; yes, but it's blank, so skip it
mf2:	push	cx
	push	di
	push	es
	lea	si,[di+3]
	lea	di,[bx].LINEBUF
	push	di
	push	es
	push	ss
	pop	es
	pop	ds			; DS:SI -> the line's text
	ASSUME	DS:NOTHING
	push	cx
	rep	movsb			; copy it to LINEBUF
	pop	cx
	pop	si			; SI -> LINEBUF
	push	ss
	pop	ds
	ASSUME	DS:DATA
	call	storeLine		; and add it to the program
	pop	es
	pop	di
	pop	cx
	jnc	mf1
mf8:	mov	si,sp			; SI -> the file's text
	pushf
	call	freeAllBlocks		; free it
	popf
	pop	ax
	ret
ENDPROC	mergeFile

CODE	ENDS

	end
