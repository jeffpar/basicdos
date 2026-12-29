;
; BASIC-DOS Code Generator: File I/O
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Generates code for these file I/O statements:
;
;	CLOSE				(genClose)
;	DOS				(genDOSCall)
;	INPUT #, LINE INPUT #		(genInputFile, via genInput)
;	LPRINT				(genLprint)
;	OPEN				(genOpen)
;	PRINT #				(genPrintFile, via genPrint)
;	WRITE #				(genWriteFile, via genWrite)
;
; See genrec.asm for the rest.
;
; This module is part of COMMAND's overlay (see tail.asm), so although it's
; outside COMMAND's core (see CMD.LRF), it's also available to programs on a
; 64K machine.  The core reaches it only through genCommands (eg, OPEN) or
; genUpper (eg, INPUT #; see gencon.asm for INPUT, LINE INPUT, PRINT, and
; WRITE).
;
; See gencmd.asm for an overview of all the gen*.asm files, and fileio.asm
; for the runtime functions.  Like gencmd.asm, these functions are called
; while generating code, with DS:BX -> TOKLETs and ES:DI -> code block.
;
	include	cmd.inc
	include	gen.inc
	include	8086.inc

CODE    SEGMENT

	EXTNEAR	<genExpr,getNextToken,genCvtType,peekNextSymbol,peekNextToken>
	EXTNEAR	<skipToken,genReadVars,genPrintArgs,genWriteEnd,openFile>
	EXTNEAR	<closeFile,fileOut,selectInput,fileItem,genWriteArgs,dosCall>
	EXTNEAR	<prnOut>
	EXTNEAR	<genCallCS,genPushImm,genPushImmLong,genPushImmByteAL>

	EXTABS	<TOK_FOR,TOK_INPUT,TOK_AS,TOK_OUTPUT,TOK_APPEND,TOK_RANDOM>

        ASSUME  CS:CODE, DS:DATA, ES:DATA, SS:DATA

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genOpen
;
; Generate code for "OPEN file [FOR INPUT|OUTPUT|APPEND|RANDOM] AS [#]n
; [LEN=reclen]", where no FOR implies RANDOM, and the default record length
; is 128.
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
;	KEYWORD_TOKENS (OPEN)
;
DEFPROC	genOpen
	jmp	short go0
go8:	stc
go9:	ret
go0:	call	genExpr			; push the filename
	jbe	go8
	mov	al,VAR_STR
	call	genCvtType		; it must be a string
	jc	go9
	call	getKeyword		; FOR or AS?
	mov	dx,3			; DX = 3 for RANDOM
	cmp	al,TOK_AS		; AS (ie, no FOR)?
	je	go2			; yes
	cmp	al,TOK_FOR
	jne	go8
	call	getKeyword		; INPUT, OUTPUT, APPEND, or RANDOM?
	sub	dx,dx			; DX = 0 for INPUT
	cmp	al,TOK_INPUT
	je	go1
	inc	dx			; DX = 1 for OUTPUT
	cmp	al,TOK_OUTPUT
	je	go1
	inc	dx			; DX = 2 for APPEND
	cmp	al,TOK_APPEND
	je	go1
	inc	dx			; DX = 3 for RANDOM
	cmp	al,TOK_RANDOM
	jne	go8
go1:	call	getKeyword		; AS?
	cmp	al,TOK_AS
	jne	go8
go2:	GENPUSH	dx			; push the mode
	call	genFileNum		; push the file number
	jc	go9
	mov	al,CLS_VAR
	call	peekNextToken		; LEN?
	jbe	go4			; no (eg, the next statement)
	cmp	cx,3
	jne	go4
	mov	ax,[si]
	and	ax,0DFDFh
	cmp	ax,'EL'
	jne	go4
	mov	al,[si+2]
	and	al,0DFh
	cmp	al,'N'
	jne	go4
	call	skipToken		; consume LEN
	mov	al,CLS_SYM
	call	getNextToken
	jbe	go8
	cmp	al,'='
	jne	go8
	call	genExpr			; push the record length
	jbe	go8
	mov	al,VAR_LONG
	call	genCvtType
	jc	go9
	jmp	short go5
go4:	GENPUSH	0,128			; push the default record length
go5:	GENCALL	openFile
	ret
ENDPROC	genOpen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genClose
;
; Generate code for "CLOSE [[#]n[,[#]n]...]", where no file number closes
; all files.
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
;	KEYWORD_TOKENS (CLOSE)
;
DEFPROC	genClose
	mov	al,CLS_ANY
	call	peekNextToken		; any file numbers?
	jnz	gc1			; yes
	GENPUSH	0,0			; no, so push 0 (all files)
	GENCALL	closeFile
	clc
	ret
gc1:	call	genFileNum		; push the file number
	jc	gc9
	push	ax
	GENCALL	closeFile
	pop	ax
	cmp	al,','			; another file number?
	je	gc1			; yes
	clc
gc9:	ret
ENDPROC	genClose

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genPrintFile
;
; Generate code for "PRINT #n[,args]" (genPrint calls us when PRINT is
; followed by '#'), which prints the args like PRINT, with the file as STDOUT.
;
; Inputs:
;	DS:BX -> TOKLETs (at the '#')
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genPrint
;
DEFPROC	genPrintFile
	call	genFileOut		; DX:CX -> redirection word
	jc	gpf9
gpf1:	push	dx			; (genLprint uses this, too)
	push	cx
	call	genPrintArgs		; generate the rest of PRINT
	jmp	genWriteEnd
gpf9:	ret
ENDPROC	genPrintFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genInputFile
;
; Generate code for "INPUT #n,var[,var]..." or "LINE INPUT #n,var$" (genInput
; calls us via genUpper, at the '#'), which selects the file (see selectInput)
; and then reads the next item (or line) into each variable (see fileItem).
;
; Inputs:
;	CX = 0 for INPUT #, 1 for LINE INPUT #
;	DS:BX -> TOKLETs (at the '#')
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genInput
;
DEFPROC	genInputFile
	push	cx
	call	genFileNum		; push the file number
	pop	dx
	jc	gif9
	cmp	al,','			; is a comma next?
	jne	gif8			; no
	GENPUSH	dx			; push the LINE INPUT flag
	GENCALL	selectInput
	mov	cx,offset fileItem
	jmp	genReadVars		; read the variables
gif8:	stc
gif9:	ret
ENDPROC	genInputFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genWriteFile
;
; Generate code for "WRITE #n,..." (genWrite calls us via genUpper, at the
; '#'), which makes the file STDOUT (see genFileOut) and then generates the
; rest of WRITE.
;
; Inputs:
;	DS:BX -> TOKLETs (at the '#')
;	ES:DI -> code block
;
; Outputs:
;	Carry clear if successful, set if error
;
; Modifies:
;	Any
;
; Called by:
;	genWrite
;
DEFPROC	genWriteFile
	call	genFileOut		; DX:CX -> redirection word
	jc	gwf9
	jmp	genWriteArgs
gwf9:	ret
ENDPROC	genWriteFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genDosCall
;
; Generate code for "DOS ax[,bx[,cx[,dx|string]]]", which calls DOS (INT 21h)
; with the values in AX, BX, CX, and DX (omitted values are zero), or with
; DS:DX -> a string, which must be the last value (see dosCall).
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
;	KEYWORD_TOKENS (DOS)
;
DEFPROC	genDosCall
	mov	cx,4			; CX = # of values left
gds1:	push	cx
	call	genExpr			; push the next value
	pop	cx
	jbe	gds8
	cmp	dl,VAR_STR		; is it a string?
	jne	gds2			; no
	cmp	cl,1			; yes, so is it the last value (DX)?
	jne	gds2			; no (and genCvtType will refuse it)
	cmp	al,','			; is another value following it?
	jne	gds5			; no (DL = VAR_STR)
	jmp	short gds8
gds2:	push	cx
	push	ax
	mov	al,VAR_LONG
	call	genCvtType		; a numeric value must be a long
	pop	ax
	pop	cx
	jc	gds9
	mov	dl,VAR_LONG
	cmp	al,','			; is there another value?
	jne	gds3			; no
	loop	gds1			; yes, if there can be another
gds8:	stc
gds9:	ret
gds3:	dec	cx			; CX = # of values omitted
	jcxz	gds5
gds4:	push	cx
	push	dx
	GENPUSH	0,0			; push a zero for each one
	pop	dx
	pop	cx
	loop	gds4
gds5:	mov	al,dl
	GENPUSHB al			; push the type of the last value
	GENCALL	dosCall
	clc
	ret
ENDPROC	genDosCall

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genFileOut
;
; Generate code for "#n" in PRINT # and WRITE #, which makes the file STDOUT
; until the end of the statement (see genRedir, which does the same thing for
; ":>"), along with the word in the code where fileOut records the previous
; STDOUT, which the caller must pass to genRedirEnd.
;
; Inputs:
;	DS:BX -> TOKLETs (at the '#')
;	ES:DI -> code block
;
; Outputs:
;	If carry clear, DX:CX -> redirection word
;
; Modifies:
;	Any
;
; Called by:
;	genPrintfFile, genPrintFile, genWriteFile
;
DEFPROC	genFileOut
	call	genOutWord		; DX:CX -> redirection word
	push	dx
	push	cx
	call	genFileNum		; push the file number
	pop	cx
	pop	dx			; DX:CX -> redirection word
	jc	gfo9
	cmp	al,','			; a comma must follow
	je	gfo1			; unless there's nothing else
	test	al,al
	stc
	jnz	gfo9
gfo1:	mov	si,offset fileOut
gfo2:	push	dx			; (genLprint enters here with prnOut)
	push	cx
	push	si
	GENPUSH	dx,cx			; push pointer to redirection word
	pop	cx
	GENCALL	cx
	pop	cx
	pop	dx
	clc
gfo9:	ret
ENDPROC	genFileOut

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genLprint
;
; Generate code for "LPRINT", which prints like PRINT, with PRN as STDOUT
; (see prnOut) until the end of the statement; printArgs reports any printer
; error (see chkStdout).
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
;	KEYWORD_TOKENS (LPRINT)
;
DEFPROC	genLprint
	call	genOutWord		; DX:CX -> redirection word
	mov	si,offset prnOut
	call	gfo2
	jmp	gpf1			; generate the rest of PRINT
ENDPROC	genLprint

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genOutWord
;
; Generate the word where fileOut or prnOut records the previous STDOUT, and
; a JMP over it.
;
; Inputs:
;	ES:DI -> code block
;
; Outputs:
;	DX:CX -> redirection word
;
; Modifies:
;	AX, CX, DX, DI
;
; Called by:
;	genFileOut, genLprint
;
DEFPROC	genOutWord
	mov	ax,(2 SHL 8) OR OP_JMPS	; JMP over the redirection word
	stosw
	mov	dx,es
	mov	cx,di			; DX:CX -> redirection word
	sub	ax,ax
	stosw
	ret
ENDPROC	genOutWord

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; genFileNum
;
; Generate code to push a file number (as a long), with an optional '#'.
;
; Inputs:
;	DS:BX -> TOKLETs
;	ES:DI -> code block
;
; Outputs:
;	If carry clear, AL = the symbol that ended the number (eg, ','), if any
;
; Modifies:
;	Any
;
; Called by:
;	genClose, genField, genFileOut, genGetFile, genInputFile, genIoctl,
;	genOpen
;
DEFPROC	genFileNum
	call	peekNextSymbol
	jbe	gfn1
	cmp	al,'#'			; '#' first?
	jne	gfn1			; no
	call	skipToken		; yes, so consume it
gfn1:	call	genExpr
	jbe	gfn8			; no number
	push	ax
	mov	al,VAR_LONG
	call	genCvtType		; the file number must be a long
	pop	ax
	jnc	gfn9
gfn8:	stc
gfn9:	ret
ENDPROC	genFileNum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getKeyword
;
; Gets the next token if it's a keyword.
;
; Inputs:
;	DS:BX -> TOKLETs
;
; Outputs:
;	AL = ID of the next token if it's a keyword (otherwise, AL = 0)
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	genField, genOpen
;
DEFPROC	getKeyword
	mov	al,CLS_KEYWORD
	call	getNextToken
	jbe	gk8
	ret
gk8:	mov	al,0
	ret
ENDPROC	getKeyword

CODE	ENDS

	end
