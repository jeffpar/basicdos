;
; BASIC-DOS Compatibility Utility: Batch Files
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; MSDOS's INT 12h hook and batch file support (see msdos.asm), followed by
; its data and the COMHEAP that ends the image, which are separate from
; msdos.asm only because it has no symbol space for them.
;
	DOSPSP equ 1
	DOSFUNC equ 1
	DOSFFB equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	bios.inc
	include	devapi.inc
	include	dosapi.inc
	include	parser.inc
	include	msdos.inc

CODE    SEGMENT word public 'CODE'

	EXTNEAR	<qual_name>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mem_init
;
; Hooks INT 12h (see int12), which the kernel (or V86.COM) unhooks when we
; end, as it does our other hooks.
;
; Inputs:
;	DS = CS
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX
;
; Called by:
;	main
;
DEFPROC	mem_init
	mov	dx,offset int12
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_MEMORY
	int	21h
	ret
ENDPROC	mem_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int12
;
; Our INT 12h hook: the memory size is where the current program's memory
; ends, because DOS has nothing above a program that got all the memory, so
; some programs that take over the machine (eg, NetWare 386's SERVER) use
; everything below the BIOS's memory size, but BASIC-DOS can have blocks there
; (eg, COMMAND's), whose MCBs must survive until the program ends.
;
; Inputs:
;	None
;
; Outputs:
;	AX = memory size (in K)
;
; Modifies:
;	AX
;
; Called by:
;	mem_init (installs it)
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	int12,far
	push	bx
	push	cx
	push	es
	mov	ah,DOS_PSP_GET
	int	21h			; BX = the current PSP
	mov	es,bx
	mov	ax,es:[PSP_PARAS]	; AX = the segment after its memory
	mov	cl,6
	shr	ax,cl			; (64 paras per K)
	pop	es
	pop	cx
	pop	bx
	iret
ENDPROC	int12

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_func
;
; Does a batch file function for COMMAND (see MSBAT_START and MSBAT_NEXT in
; devapi.inc), if it's in our session (in real mode, our vectors are every
; session's), after dropping the batch files of any COMMAND that has ended
; (see bat_drop).
;
; Inputs:
;	AL = 0 (MSBAT_START) or 1 (MSBAT_NEXT), and the function's registers
;
; Outputs:
;	As the function says, or carry set if we don't do it
;
; Modifies:
;	AX
;
; Called by:
;	int2f
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	bat_func
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	push	ds
	push	es
	push	ax
	push	cx
	DOSUTIL	GETCSN			; CL = current session
	cmp	cl,cs:[bat_sess]	; ours?
	pop	cx
	pop	ax
	stc
	jne	bf9			; no
	mov	bp,ds			; BP = the caller's DS
	push	cs
	pop	ds
	ASSUME	DS:CODE
	push	ax
	mov	ah,DOS_PSP_GET
	int	21h			; BX = the caller's (COMMAND's) PSP
	mov	[bat_psp],bx
	push	cx
	push	dx
	push	si
	call	bat_drop		; drop any ended COMMAND's batch files
	pop	si
	pop	dx
	pop	cx
	pop	ax
	test	al,al			; MSBAT_START?
	jnz	bf1			; no
	call	bat_start
	jmp	short bf9
bf1:	cmp	al,MSBAT_NEXT AND 0FFh
	stc
	jne	bf9
	call	bat_next
bf9:	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	bat_func

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_drop
;
; Drops every newest batch file whose COMMAND is neither the caller nor one
; of its parents (eg, a COMMAND that a batch file's program ran, which ended
; while running a batch file of its own), since that COMMAND has ended.
;
; Inputs:
;	bat_psp = the caller's PSP
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	bat_func, bat_next
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	bat_drop
	push	es
bd1:	mov	si,[bat_top]
	test	si,si			; any batch file?
	jz	bd9			; no
	mov	ax,[si].BC_PSP		; AX = its COMMAND's PSP
	mov	dx,[bat_psp]
	mov	cx,16			; (parents to check, at most)
bd2:	cmp	dx,ax			; is it the caller or a parent?
	je	bd9			; yes
	test	dx,dx
	jz	bd3
	mov	es,dx
	mov	dx,es:[PSP_PARENT]	; DX = the next parent
	loop	bd2
bd3:	call	bat_pop			; no
	jmp	bd1
bd9:	pop	es
	ret
ENDPROC	bat_drop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_end
;
; Ends the caller's batch processing (eg, after CTRL-C, or a GOTO with no
; such label): each of its batch files ends (see bat_pop).
;
; Inputs:
;	bat_psp = the caller's PSP
;
; Outputs:
;	Carry set (so that bat_next has no command)
;
; Modifies:
;	AX, SI
;
; Called by:
;	bat_ask, bat_next, dispatch
;
DEFPROC	bat_end
	mov	ax,[bat_psp]
be1:	mov	si,[bat_top]
	test	si,si			; any batch file?
	jz	be9			; no
	cmp	[si].BC_PSP,ax		; the caller's?
	jne	be9			; no
	call	bat_pop
	jmp	be1
be9:	stc
	ret
ENDPROC	bat_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_pop
;
; Ends the newest batch file (eg, at its end), so the batch file that CALLed
; it, if any, continues; once none is left, ECHO is on again, as in DOS.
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
;	bat_drop, bat_end, bat_next
;
DEFPROC	bat_pop
	sub	[bat_top],size BATCTX
	dec	[bat_cnt]		; any left?
	jnz	bp9			; yes
	mov	[bat_top],0		; no
	mov	[bat_echo],1
	mov	[bat_pend],0
bp9:	ret
ENDPROC	bat_pop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_start (REG_AX = 0BD00h)
;
; Starts a batch file for COMMAND (MSBAT_START): if the caller is running a
; batch file, and its last command wasn't CALL, the new one replaces it (as
; DOS chains to it); otherwise, it's a new batch file, which ends before any
; batch file that CALLed it (or ran the program that ran COMMAND) continues.
;
; Inputs:
;	BX = COMMAND's PSP
;	BP:SI -> the batch file's full name
;	BP:DX -> the command line (from the file's name, as typed, to a CR or
;	a null)
;
; Outputs:
;	Carry clear if successful, set if not (eg, too many CALLs)
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	bat_func
;
DEFPROC	bat_start
	mov	al,0
	mov	[bat_brk],al
	xchg	al,[bat_call]		; AL = 1 if it's a CALL
	mov	di,[bat_top]
	test	di,di			; is a batch file running?
	jz	bs1			; no
	cmp	[di].BC_PSP,bx		; the caller's?
	jne	bs1a			; no
	test	al,al			; is it CALLing this one?
	jz	bs2			; no, so this one replaces it
	jmp	short bs1a
bs1:	mov	di,offset bat_ctxs - size BATCTX
bs1a:	cmp	[bat_cnt],BAT_MAX	; room for another?
	cmc
	jc	bs9			; no
	inc	[bat_cnt]
	add	di,size BATCTX		; DI -> its BATCTX
bs2:	mov	[bat_top],di
	push	cs
	pop	es			; ES:DI -> BATCTX
	mov	[di].BC_PSP,bx
	sub	ax,ax
	mov	word ptr [di].BC_POS,ax
	mov	word ptr [di].BC_POS+2,ax
	mov	[di].BC_SHIFT,al
	mov	[di].BC_FORVAR,al
	push	di
	push	dx
	push	ds
	mov	ds,bp
	ASSUME	DS:NOTHING
	lea	di,[di].BC_NAME
	call	qual_name		; its full name (so CD can't lose it)
	pop	ds
	ASSUME	DS:CODE
	pop	dx
	pop	di
	lea	di,[di].BC_ARGS
	mov	si,dx			; BP:SI -> command line
	mov	cx,BAT_LEN - 1
	push	ds
	mov	ds,bp
	ASSUME	DS:NOTHING
bs4:	lodsb				; copy the command line
	cmp	al,CHR_RETURN
	je	bs5
	test	al,al
	jz	bs5
	stosb
	loop	bs4
bs5:	mov	al,0
	stosb				; (carry clear)
	pop	ds
	ASSUME	DS:CODE
bs9:	ret
ENDPROC	bat_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_next (REG_AX = 0BD01h)
;
; Gets the next command of the newest batch file for COMMAND (MSBAT_NEXT):
; reads its lines (or makes its FOR's next command; see for_next), replacing
; %0-%9 and %name% (see expand), skipping labels, and running batch commands
; itself (see dispatch), until there's a command for COMMAND to run, which is
; also displayed with the prompt first, unless ECHO is off (or the line
; starts with "@").  Since we run a batch command once it's been displayed,
; such a line returns MSBAT_ECHO alone, and is run on the next call
; (bat_pend).  At the end of a batch file, the one that CALLed it continues.
;
; If CTRL-C ended the last command (or a program; see int21), we ask whether
; to end batch processing, as DOS does.
;
; Inputs:
;	CL = ERRORLEVEL
;	CH = 1 if CTRL-C ended the last command, or 0
;	ES:DI -> INPBUF for the command
;
; Outputs:
;	If carry clear, the command is in the INPBUF, and AL = MSBAT_ECHO,
;	MSBAT_RUN, or both; if carry set, there's no command
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	bat_func
;
DEFPROC	bat_next
	mov	[bat_inp]._OFF,di
	mov	[bat_inp]._SEG,es
	push	cs
	pop	es
	ASSUME	ES:CODE
	mov	bx,[bat_top]
	test	bx,bx			; is a batch file running?
	jz	bn0			; no
	mov	ax,[bat_psp]
	cmp	[bx].BC_PSP,ax		; the caller's?
	je	bn0a			; yes
bn0:	stc				; no (eg, a parent's)
	ret
bn0a:	mov	[bat_err],cl
	mov	al,0
	mov	[bat_call],al
	xchg	al,[bat_brk]
	or	al,ch			; did CTRL-C end the last command?
	jz	bn1			; no
	call	bat_ask			; end batch processing?
	jnc	bn1			; no
	ret
bn1:	mov	si,offset bat_line
	mov	al,0
	xchg	al,[bat_pend]		; was the line displayed?
	test	al,al
	jnz	bn6			; yes, so run it
bn2:	mov	bx,[bat_top]
	test	bx,bx			; is a batch file still running?
	jz	bn0			; no
	mov	ax,[bat_psp]
	cmp	[bx].BC_PSP,ax		; the caller's?
	jne	bn0			; no (eg, a parent's)
	cmp	[bx].BC_FORVAR,0	; is it running a FOR?
	je	bn3			; no
	call	for_next		; bat_line = its next command
	jnc	bn5
	jmp	bn2			; (the FOR is done)
bn3:	call	read_line		; SI -> its next line
	jnc	bn4
	test	al,al			; the end of the file?
	jz	bn3a			; yes
	jmp	bn7			; no, an error
bn3a:	call	bat_pop
	call	bat_drop		; (and any left by ended COMMANDs)
	jmp	bn2
bn4:	call	skip_sp
	cmp	byte ptr [si],':'	; a label?
	je	bn2			; yes
	cmp	byte ptr [si],0		; an empty line?
	je	bn2			; yes
	call	expand			; bat_line = the line, with %s replaced
bn5:	mov	si,offset bat_line
	mov	al,[bat_echo]
	cmp	byte ptr [si],'@'	; displayed?
	jne	bn5a			; yes, unless ECHO is off
	inc	si
	mov	al,0			; no
bn5a:	test	al,al
	jz	bn6
	call	set_inp			; display it first
	mov	[bat_pend],1		; and run it next time
	mov	al,MSBAT_ECHO
	clc
	ret
bn6:	call	dispatch		; run it (or have COMMAND run it)
	jc	bn9			; batch processing ended
	test	al,al			; a command for COMMAND?
	jz	bn2			; no
	clc
bn9:	ret
bn7:	PRINTF	<"Batch file missing",13,10>
	jmp	bat_end
ENDPROC	bat_next

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bat_ask
;
; Asks whether to end batch processing (after CTRL-C), as DOS does.
;
; Inputs:
;	None
;
; Outputs:
;	Carry set if batch processing ended, clear if not
;
; Modifies:
;	AX, DX
;
; Called by:
;	bat_next
;
DEFPROC	bat_ask
	PRINTF	<"Terminate batch job (Y/N)? ">
ba2:	mov	ah,DOS_TTY_IN
	int	21h			; AL = key
	and	al,NOT 20h		; (upper-case)
	cmp	al,'Y'
	je	ba3
	cmp	al,'N'
	jne	ba2
ba3:	push	ax
	PRINTF	<"%c",13,10>,ax
	pop	ax
	cmp	al,'N'			; end it?
	je	ba9			; no (carry clear)
	jmp	bat_end			; yes
ba9:	ret
ENDPROC	bat_ask

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_line
;
; Reads a batch file's next line (as DOS does, opening the file, reading
; from where the last line ended, and closing it again, so the file can
; change while it runs), up to a CR, LF, or CTRL-Z (or BAT_LEN characters).
;
; Inputs:
;	BX -> BATCTX
;
; Outputs:
;	If carry clear, SI -> the line (null-terminated, in bat_raw); if
;	carry set, AL = 0 at the end of the file, or 1 if it can't be read
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	bat_next, find_label
;
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:NOTHING
DEFPROC	read_line
	push	bx
	push	bx
	lea	dx,[bx].BC_NAME
	mov	ax,DOS_HDL_OPENRO
	int	21h			; open the file
	pop	si			; SI -> BATCTX
	jc	rl8
	xchg	bx,ax			; BX = handle
	mov	dx,word ptr [si].BC_POS
	mov	cx,word ptr [si].BC_POS+2
	mov	ax,DOS_HDL_SEEKBEG
	int	21h			; seek to the line
	jc	rl7
	mov	dx,offset bat_raw
	mov	cx,BAT_LEN
	mov	ah,DOS_HDL_READ
	int	21h			; AX = bytes read
	jc	rl7
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	cx			; CX = bytes read
	xchg	bx,si			; BX -> BATCTX
	mov	si,offset bat_raw	; SI -> the line
	mov	di,si			; DI -> its next character
	mov	al,0			; AL = 0 (the end of the file)
	jcxz	rl9			; nothing left
	cmp	byte ptr [si],CHR_CTRLZ	; DOS's end of file?
	je	rl9			; yes
rl2:	mov	al,[di]
	cmp	al,CHR_RETURN
	je	rl3
	cmp	al,CHR_LINEFEED
	je	rl3
	cmp	al,CHR_CTRLZ		; (the line ends, but not the file)
	je	rl4
	inc	di
	loop	rl2
	jmp	short rl4		; (no end in BAT_LEN characters)
rl3:	mov	byte ptr [di],0		; end the line
	inc	di			; (and use the CR or LF)
	cmp	al,CHR_RETURN		; a CR?
	jne	rl5			; no
	dec	cx			; yes, so is an LF after it?
	jz	rl5			; no
	cmp	byte ptr [di],CHR_LINEFEED
	jne	rl5			; no
	inc	di			; yes (so use it too)
	jmp	short rl5
rl4:	mov	byte ptr [di],0		; end the line (bat_raw has room)
rl5:	mov	cx,di
	sub	cx,si			; CX = characters used
	add	word ptr [bx].BC_POS,cx
	adc	word ptr [bx].BC_POS+2,0
	clc
	pop	bx
	ret
rl7:	mov	ah,DOS_HDL_CLOSE
	int	21h
rl8:	mov	al,1			; AL = 1 (it can't be read)
rl9:	stc
	pop	bx
	ret
ENDPROC	read_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; expand
;
; Copies a batch file line to bat_line with its batch file arguments (%0-%9,
; after any SHIFTs) and environment variables (%name%, from the master
; environment) replaced, "%%" as "%", and any other "%" dropped, as DOS does.
;
; Inputs:
;	SI -> the line (null-terminated)
;
; Outputs:
;	bat_line = the expanded line (null-terminated)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	bat_next
;
DEFPROC	expand
	mov	di,offset bat_line
ex1:	mov	dx,offset bat_line + BAT_LEN*2 - 1
	cmp	di,dx			; any room left?
	jae	ex9			; no
	lodsb
	test	al,al			; the end of the line?
	jz	ex9			; yes
	cmp	al,'%'
	jne	ex8
	lodsb
	cmp	al,'%'			; "%%"?
	je	ex8			; yes (so a "%")
	mov	ah,al
	sub	ah,'0'
	cmp	ah,9			; "%0" through "%9"?
	ja	ex3			; no
	call	get_arg			; yes (DX = the end of the room)
	jmp	ex1
ex3:	dec	si			; SI -> the variable's name
	mov	bx,si
ex4:	lodsb
	test	al,al			; a "%" after it?
	jz	ex7			; no (so the "%" is dropped)
	cmp	al,'%'
	jne	ex4
	mov	cx,si
	dec	cx
	sub	cx,bx			; CX = the name's length
	push	dx
	call	env_find		; DX -> "name=value"
	mov	ax,dx
	pop	dx
	jc	ex1			; no such variable (so nothing)
	push	si
	xchg	si,ax
	add	si,cx
	inc	si			; SI -> its value
	call	str_copy
	pop	si
	jmp	ex1
ex7:	mov	si,bx			; (continue after the "%")
	jmp	ex1
ex8:	stosb
	jmp	ex1
ex9:	mov	byte ptr [di],0
	ret
ENDPROC	expand

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_arg
;
; Copies a batch file argument (a word of its command line, which starts with
; its name, as typed, and whose words are separated by DOS's delimiters; see
; chk_delim), after any SHIFTs; there's nothing for an argument past the end.
;
; Inputs:
;	AH = argument # (0-9)
;	DI -> where it goes
;	DX -> the end of the room for it
;
; Outputs:
;	DI -> the end of the copy
;
; Modifies:
;	AX, BX, DI
;
; Called by:
;	expand
;
DEFPROC	get_arg
	push	si
	mov	bx,[bat_top]
	add	ah,[bx].BC_SHIFT	; AH = argument # after SHIFTs
	jc	ga9			; (too many SHIFTs)
	lea	si,[bx].BC_ARGS
ga1:	lodsb				; skip any delimiters
	test	al,al			; any more words?
	jz	ga9			; no
	call	chk_delim
	je	ga1
	dec	si			; SI -> the next word
	test	ah,ah			; is it this one?
	jz	ga3			; yes
ga2:	lodsb				; no, so skip it
	test	al,al
	jz	ga9
	call	chk_delim
	jne	ga2
	dec	ah
	jmp	ga1
ga3:	lodsb				; copy it
	call	chk_delim		; (which includes a null)
	je	ga9
	cmp	di,dx			; any room left?
	jae	ga9			; no
	stosb
	jmp	ga3
ga9:	pop	si
	ret
ENDPROC	get_arg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_delim
;
; Checks for one of DOS's delimiters between a batch file's words: a space,
; a tab, a comma, a semicolon, or an equal sign (or a null, which ends the
; line).
;
; Inputs:
;	AL = character
;
; Outputs:
;	ZF set if it's a delimiter
;
; Modifies:
;	None
;
; Called by:
;	find_label, for_next, get_arg, match_word
;
DEFPROC	chk_delim
	push	cx
	push	di
	mov	di,offset DELIMS
	mov	cx,DELIMS_LEN
	repne	scasb
	pop	di
	pop	cx
	ret
ENDPROC	chk_delim

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; skip_sp
;
; Skips spaces and tabs.
;
; Inputs:
;	SI -> text
;
; Outputs:
;	SI -> the first other character
;
; Modifies:
;	SI
;
; Called by:
;	bat_next, dispatch, do_break, do_echo, do_for, do_if, do_path,
;	do_set, find_label, get_on
;
DEFPROC	skip_sp
sp1:	cmp	byte ptr [si],CHR_SPACE
	je	sp2
	cmp	byte ptr [si],CHR_TAB
	jne	sp9
sp2:	inc	si
	jmp	sp1
sp9:	ret
ENDPROC	skip_sp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; match_word
;
; Checks whether text starts with a word (in any case), followed by a
; delimiter (see chk_delim), a period, or a slash (eg, "ECHO." or "CD\").
;
; Inputs:
;	SI -> text
;	DI -> the word (its length, and then its upper-case characters)
;
; Outputs:
;	ZF set (and SI -> what follows it) if it matches; otherwise, ZF
;	clear (and SI unchanged)
;
; Modifies:
;	AX, SI
;
; Called by:
;	dispatch, do_for, do_if, get_on
;
DEFPROC	match_word
	push	cx
	push	di
	push	si
	mov	cl,[di]
	mov	ch,0			; CX = its length
	inc	di
mw1:	lodsb
	call	to_upper
	cmp	al,[di]
	jne	mw8
	inc	di
	loop	mw1
	mov	al,[si]
	cmp	al,'.'
	je	mw7
	cmp	al,'/'
	je	mw7
	call	chk_delim		; a delimiter after it?
	jne	mw8			; no
mw7:	pop	ax			; (discard the original SI)
	cmp	al,al			; ZF set
	jmp	short mw9
mw8:	pop	si			; ZF clear
mw9:	pop	di
	pop	cx
	ret
ENDPROC	match_word

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; to_upper
;
; Converts a lower-case letter to upper case.
;
; Inputs:
;	AL = character
;
; Outputs:
;	AL = character (upper case, if it's a letter)
;
; Modifies:
;	AL
;
; Called by:
;	env_find, env_set, find_label, match_word
;
DEFPROC	to_upper
	cmp	al,'a'
	jb	tu9
	cmp	al,'z'
	ja	tu9
	sub	al,20h
tu9:	ret
ENDPROC	to_upper

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; str_copy
;
; Copies a null-terminated string (without its null), as far as there's room.
;
; Inputs:
;	SI -> string
;	DI -> where it goes
;	DX -> the end of the room for it
;
; Outputs:
;	DI -> the end of the copy
;
; Modifies:
;	AL, SI, DI
;
; Called by:
;	dispatch, do_echo, expand, for_next, set_path
;
DEFPROC	str_copy
sc1:	cmp	di,dx			; any room left?
	jae	sc9			; no
	lodsb
	test	al,al
	jz	sc9
	stosb
	jmp	sc1
sc9:	ret
ENDPROC	str_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; env_find
;
; Finds a variable (by name, in any case) in the master environment.
;
; Inputs:
;	BX -> its name
;	CX = the name's length
;
; Outputs:
;	If carry clear, DX -> the variable ("name=value"); otherwise, there's
;	no such variable
;
; Modifies:
;	AX, DX
;
; Called by:
;	do_path, env_set, expand
;
DEFPROC	env_find
	push	cx
	push	si
	push	di
	mov	di,offset env_buf
	jcxz	ef8			; (no name)
ef1:	cmp	byte ptr [di],0		; the end of the environment?
	je	ef8			; yes
	mov	dx,di
	mov	si,bx
	push	cx
ef2:	lodsb
	call	to_upper
	cmp	al,[di]
	jne	ef3
	inc	di
	loop	ef2
	cmp	byte ptr [di],'='	; the end of the variable's name?
ef3:	pop	cx
	je	ef9			; yes (carry clear)
	mov	di,dx
	mov	al,0
	push	cx
	mov	cx,ENV_MAX
	repne	scasb			; skip the variable
	pop	cx
	jmp	ef1
ef8:	stc
ef9:	pop	di
	pop	si
	pop	cx
	ret
ENDPROC	env_find

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; env_set
;
; Sets a variable in the master environment (SET), whose name is converted to
; upper case, replacing any it had, or removing it, if the value is empty.
;
; Inputs:
;	BX -> its name (which is converted to upper case)
;	CX = the name's length
;	SI -> its value (null-terminated)
;
; Outputs:
;	Carry set if there's no room for it (which is reported)
;
; Modifies:
;	AX, DX, DI
;
; Called by:
;	do_path, do_set
;
DEFPROC	env_set
	push	cx
	push	si
	mov	di,bx
es1:	mov	al,[di]			; the name in upper case
	call	to_upper
	stosb
	loop	es1
	pop	si
	pop	cx
	call	env_find		; DX -> the variable, if any
	jc	es3
	push	cx
	push	si
	mov	si,dx
	mov	di,dx
es2:	lodsb				; SI -> what follows the variable
	test	al,al
	jnz	es2
	mov	cx,offset env_buf + 1
	add	cx,[env_len]
	sub	cx,si			; CX = what follows it (with the null)
	mov	ax,si
	sub	ax,di
	sub	[env_len],ax
	rep	movsb			; remove the variable
	pop	si
	pop	cx
es3:	cmp	byte ptr [si],0		; an empty value?
	je	es9			; yes (carry clear)
	mov	di,si
	mov	al,0
	push	cx
	mov	cx,ENV_MAX
	repne	scasb
	pop	cx
	sub	di,si			; DI = the value's length + 1
	add	di,cx
	add	di,[env_len]
	cmp	di,ENV_MAX - 2		; room for "name=value", and the end?
	jbe	es4			; yes
	PRINTF	<"Out of environment space",13,10>
	stc
	ret
es4:	push	cx
	push	si
	mov	di,offset env_buf
	add	di,[env_len]
	mov	si,bx
	rep	movsb			; name
	mov	al,'='
	stosb
	pop	si
	push	si
es5:	lodsb				; value
	stosb
	test	al,al
	jnz	es5
	stosb				; the environment's final null
	dec	di
	sub	di,offset env_buf
	mov	[env_len],di		; (carry clear)
	pop	si
	pop	cx
es9:	ret
ENDPROC	env_set

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_inp
;
; Stores a command in COMMAND's INPBUF (see bat_next), as DOS_TTY_INPUT
; would, as far as there's room.
;
; Inputs:
;	SI -> the command (null-terminated)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	bat_next, dispatch, do_echo, set_path
;
DEFPROC	set_inp
	push	es
	les	di,[bat_inp]		; ES:DI -> INPBUF
	mov	cl,es:[di].INP_MAX
	mov	ch,0
	dec	cx			; (room for the CR)
	push	di
	lea	di,[di].INP_DATA
	mov	dx,di
si1:	lodsb
	test	al,al
	jz	si2
	stosb
	loop	si1
si2:	mov	byte ptr es:[di],CHR_RETURN
	sub	di,dx
	xchg	ax,di			; AL = its length
	pop	di
	mov	es:[di].INP_CNT,al
	pop	es
	ret
ENDPROC	set_inp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_dta
;
; Finds a file (DOS_DSK_FFIRST, for a normal file) or the next one
; (DOS_DSK_FNEXT), with an FFB of our own as the DTA, keeping the caller's.
;
; Inputs:
;	AH = DOS_DSK_FFIRST (DX -> file spec) or DOS_DSK_FNEXT
;	DI -> FFB
;
; Outputs:
;	Carry clear if a file was found (in the FFB), set if not
;
; Modifies:
;	AX
;
; Called by:
;	do_if, for_next
;
DEFPROC	find_dta
	push	bx
	push	cx
	push	dx
	push	es
	push	ax
	push	dx
	mov	ah,DOS_DSK_GETDTA
	int	21h			; ES:BX = the caller's DTA
	mov	dx,di
	mov	ah,DOS_DSK_SETDTA
	int	21h			; DTA = our FFB
	pop	dx
	pop	ax
	sub	cx,cx			; CX = 0 (normal files)
	int	21h			; find the file
	pushf
	push	ds
	push	es
	pop	ds
	mov	dx,bx
	mov	ah,DOS_DSK_SETDTA
	int	21h			; restore the caller's DTA
	pop	ds
	popf
	pop	es
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	find_dta

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_label
;
; Finds the line after a batch file's label (GOTO), comparing up to eight
; characters in any case, as DOS does, so that its next line follows it, and
; ends any FOR.
;
; Inputs:
;	SI -> the label (without its ":")
;
; Outputs:
;	Carry clear if found, set if not
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	dispatch
;
DEFPROC	find_label
	mov	bx,[bat_top]
	sub	ax,ax
	mov	[bx].BC_FORVAR,al
	mov	word ptr [bx].BC_POS,ax
	mov	word ptr [bx].BC_POS+2,ax
	mov	di,si			; DI -> the label
fl1:	push	di
	call	read_line		; SI -> the next line
	pop	di
	jc	fl9			; no more (or it can't be read)
	call	skip_sp
	cmp	byte ptr [si],':'	; a label?
	jne	fl1			; no
	inc	si
	mov	dx,di
	mov	cx,8			; (the characters that count)
fl2:	mov	al,[di]
	call	to_upper
	mov	ah,al
	lodsb
	call	to_upper
	call	chk_delim		; the end of the line's label?
	je	fl3			; yes
	cmp	al,ah			; no, so the same character?
	jne	fl4			; no
	inc	di
	loop	fl2
	jmp	short fl8		; the same 8 characters
fl3:	mov	al,ah
	call	chk_delim		; the end of the label too?
	je	fl8			; yes
fl4:	mov	di,dx
	jmp	fl1
fl8:	clc
fl9:	ret
ENDPROC	find_label

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dispatch
;
; Runs a batch file's command: a batch command (see BAT_CMDS) runs here (eg,
; SHIFT, CALL, GOTO, and PAUSE, and do_break, do_echo, do_for, do_if, do_path,
; and do_set), and so do CTTY, PROMPT, and VERIFY, which do nothing; DOS's
; names for some of COMMAND's commands (CHDIR, MKDIR, RMDIR, RENAME, and
; ERASE) become COMMAND's (CD, MD, RD, REN, and DEL); and COMMAND runs any
; other command, as typed.
;
; Inputs:
;	SI -> the command (null-terminated)
;
; Outputs:
;	Carry set if batch processing ended; otherwise, AL = MSBAT_RUN if the
;	command (in COMMAND's INPBUF) is COMMAND's to run, or 0 if it ran here
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS (via dp3, via dp4, via dp5, via dp6, via dp7, via dp7a, via
;	dp7b, via dp7c, via dp7d, via dp9), bat_next, do_if
;
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:NOTHING
DEFPROC	dispatch
	call	skip_sp
	mov	di,offset BAT_CMDS
dp1:	mov	al,[di]
	test	al,al			; the end of the table?
	jnz	dp1a			; no
	jmp	dp8			; yes, so COMMAND runs it
dp1a:	call	match_word		; is it this batch command?
	je	dp2			; yes
	mov	al,[di]
	cbw
	add	di,ax
	add	di,3			; DI -> the next one
	jmp	dp1
dp2:	mov	al,[di]
	cbw
	add	di,ax
	jmp	word ptr [di+1]		; (SI -> what follows its name)
dp3:	mov	bx,[bat_top]		; SHIFT
	inc	[bx].BC_SHIFT
	jmp	dp9
dp4:	call	skip_sp			; CALL
	cmp	byte ptr [si],0		; anything to call?
	jne	dp4a			; yes
	jmp	dp9
dp4a:	mov	[bat_call],1		; (see bat_start)
	jmp	dp8
dp5:	call	skip_sp			; GOTO
	cmp	byte ptr [si],':'
	jne	dp5a
	inc	si
dp5a:	call	find_label
	jnc	dp9
	PRINTF	<"Label not found",13,10>
	jmp	bat_end
dp6:	PRINTF	<"Press any key to continue . . . ">	; PAUSE
	mov	ah,DOS_TTY_READ
	int	21h
	PRINTF	<13,10>
	jmp	short dp9
dp7:	mov	dx,offset STR_CD	; CHDIR
	jmp	short dp7e
dp7a:	mov	dx,offset STR_MD	; MKDIR
	jmp	short dp7e
dp7b:	mov	dx,offset STR_RD	; RMDIR
	jmp	short dp7e
dp7c:	mov	dx,offset STR_REN	; RENAME
	jmp	short dp7e
dp7d:	mov	dx,offset STR_DEL	; ERASE
dp7e:	mov	di,offset bat_out
	push	si
	mov	si,dx
	mov	dx,offset bat_out + BAT_LEN*4 - 1
	call	str_copy		; COMMAND's name
	pop	si
	call	str_copy		; and the rest of the command
	mov	byte ptr [di],0
	mov	si,offset bat_out
dp8:	call	set_inp			; for COMMAND to run
	mov	al,MSBAT_RUN
	clc
	ret
dp9:	mov	al,0			; (CTTY, PROMPT, REM, VERIFY)
	clc
	ret
ENDPROC	dispatch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_echo
;
; Runs ECHO: alone, it displays whether ECHO is on, ECHO ON and ECHO OFF turn
; it on and off, and with any other text, COMMAND displays the text with
; PRINT (eg, PRINT "text"), including any redirection (eg, ECHO text >> FILE
; becomes PRINT "text" :>> FILE) or pipe, and "ECHO." displays a blank line.
; Its show_on entry displays whether something is on.
;
; Inputs:
;	SI -> what follows ECHO (show_on: CX -> name, DL = 0 if it's off)
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS, do_break (via show_on)
;
DEFPROC	do_echo
	mov	al,[si]
	cmp	al,'.'			; "ECHO." (a blank line)?
	jne	ec0			; no
	jmp	ec8
ec0:	cmp	al,CHR_SPACE		; skip one delimiter, as DOS does
	je	ec1
	cmp	al,CHR_TAB
	jne	ec2
ec1:	inc	si
ec2:	mov	bx,si			; BX -> the text
	call	skip_sp
	cmp	byte ptr [si],0		; any text?
	jne	ec3			; yes
	mov	dl,[bat_echo]
	mov	cx,offset STR_ECHO
	DEFLBL	show_on,near
	mov	ax,offset STR_ON
	test	dl,dl
	jnz	ec2a
	mov	ax,offset STR_OFF
ec2a:	PRINTF	<"%s is %s",13,10>,cx,ax
	jmp	ec9
ec3:	call	get_on			; "ON" or "OFF"?
	jne	ec5			; no (so it's text)
	mov	[bat_echo],dl
	jmp	short ec9
ec5:	mov	di,offset bat_out
	mov	dx,offset bat_out + BAT_LEN*4 - 16
	mov	si,offset STR_PRINTQ
	call	str_copy		; 'PRINT "'
	mov	si,bx			; SI -> the text
ec6:	cmp	di,dx			; any room left?
	jae	ec7			; no
	lodsb
	test	al,al			; the end of the text?
	jz	ec7			; yes
	cmp	al,'>'			; output redirection?
	je	ec6b			; yes
	cmp	al,'|'			; a pipe?
	je	ec6c			; yes
	cmp	al,'<'			; input redirection?
	je	ec7			; yes (which ECHO ignores)
	cmp	al,'"'			; a quotation mark?
	jne	ec6a			; no
	push	si
	mov	si,offset STR_QUOTE
	call	str_copy		; '"+CHR$(34)+"'
	pop	si
	jmp	ec6
ec6a:	stosb
	jmp	ec6
ec6b:	mov	al,'"'
	stosb
	mov	ax,(':' SHL 8) OR CHR_SPACE
	stosw				; '" :' (for ">" or ">>")
	jmp	short ec6d
ec6c:	mov	ax,(CHR_SPACE SHL 8) OR '"'
	stosw				; '" ' (for "|")
ec6d:	dec	si			; SI -> the symbol
	mov	dx,offset bat_out + BAT_LEN*4 - 1
	call	str_copy		; and the rest
	jmp	short ec7a
ec7:	mov	al,'"'
	stosb
ec7a:	mov	byte ptr [di],0
	mov	si,offset bat_out
	jmp	short ec8a
ec8:	mov	si,offset STR_PRINT	; "PRINT"
ec8a:	call	set_inp			; for COMMAND to run
	mov	al,MSBAT_RUN
	clc
	ret
ec9:	mov	al,0
	clc
	ret
ENDPROC	do_echo

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_on
;
; Checks whether text is ON or OFF (in any case), and nothing else.
;
; Inputs:
;	SI -> text
;
; Outputs:
;	ZF set and DL = 1 (ON) or 0 (OFF) if so; otherwise, ZF clear
;
; Modifies:
;	AX, DL, SI, DI
;
; Called by:
;	do_break, do_echo
;
DEFPROC	get_on
	mov	dl,1
	mov	di,offset KW_ON
	call	match_word		; "ON"?
	je	go1			; yes
	dec	dx
	mov	di,offset KW_OFF
	call	match_word		; "OFF"?
	jne	go9			; no
go1:	call	skip_sp
	cmp	byte ptr [si],0		; and nothing else?
go9:	ret
ENDPROC	get_on

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_break
;
; Runs BREAK: alone, it displays whether BREAK is on, and BREAK ON and BREAK
; OFF (or BREAK=ON and BREAK=OFF) turn it on and off, which is whether DOS
; checks for CTRL-C in every function, or only in those that read or write
; characters (see DOS_MSC_CTRLC).
;
; Inputs:
;	SI -> what follows BREAK
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_break
	call	skip_sp
	cmp	byte ptr [si],'='
	jne	br1
	inc	si
	call	skip_sp
br1:	cmp	byte ptr [si],0		; anything?
	jne	br2			; yes
	mov	ax,DOS_MSC_CTRLC SHL 8
	int	21h			; DL = 1 if BREAK is on, 0 if not
	mov	cx,offset STR_BREAK
	jmp	show_on			; display it
br2:	call	get_on			; "ON" or "OFF"?
	jne	se8			; no
	mov	ax,(DOS_MSC_CTRLC SHL 8) OR 1
	int	21h			; set it to DL
	jmp	short se9
ENDPROC	do_break

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_set
;
; Runs SET: alone, it displays the master environment, and SET name=value
; sets a variable in it (see env_set); for PATH, COMMAND also sets PATH$
; (see set_path).
;
; Inputs:
;	SI -> what follows SET
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_set
	call	skip_sp
	cmp	byte ptr [si],0		; anything?
	jne	se2			; yes
	mov	si,offset env_buf	; no, so display the environment
se1:	cmp	byte ptr [si],0		; its end?
	je	se9			; yes
	push	si
	PRINTF	<"%s",13,10>,si
	pop	si
se1a:	lodsb
	test	al,al
	jnz	se1a
	jmp	se1
se2:	mov	bx,si			; BX -> the name
se3:	lodsb
	test	al,al			; an "="?
	jz	se8			; no
	cmp	al,'='
	jne	se3
	mov	cx,si
	dec	cx
	sub	cx,bx			; CX = the name's length
	jcxz	se8			; (no name)
	call	env_set			; set it (SI -> its value)
	jc	se9
	cmp	cx,4			; PATH?
	jne	se9
	cmp	word ptr [bx],'AP'
	jne	se9
	cmp	word ptr [bx+2],'HT'
	jne	se9
	jmp	set_path		; yes
se8:	PRINTF	<"Syntax error",13,10>
se9:	mov	al,0
	clc
	ret
ENDPROC	do_set

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_path
;
; Runs PATH: alone, it displays the master environment's PATH, and PATH path
; (or PATH=path, or PATH ; for none) sets it, as SET PATH=path does.
;
; Inputs:
;	SI -> what follows PATH
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_path
	call	skip_sp
	cmp	byte ptr [si],'='
	jne	pa1
	inc	si
	call	skip_sp
pa1:	mov	bx,offset STR_PATH
	mov	cx,4			; BX -> "PATH" (CX = its length)
	cmp	byte ptr [si],0		; anything?
	jne	pa2			; yes
	call	env_find		; DX -> "PATH=path"
	mov	ax,offset STR_NOPATH
	jc	pa1a
	xchg	ax,dx
pa1a:	PRINTF	<"%s",13,10>,ax
	jmp	short pa9
pa2:	cmp	word ptr [si],';'	; ";" alone?
	jne	pa3			; no
	inc	si			; yes (so no path)
pa3:	call	env_set
	jc	pa9
	jmp	set_path
pa9:	mov	al,0
	clc
	ret
ENDPROC	do_path

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_path
;
; Has COMMAND set PATH$ (PATH$="path"), so that it finds programs as the new
; PATH says.
;
; Inputs:
;	SI -> the path (null-terminated)
;
; Outputs:
;	As for dispatch (AL = MSBAT_RUN)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	do_path, do_set
;
DEFPROC	set_path
	mov	di,offset bat_out
	mov	dx,offset bat_out + BAT_LEN*4 - 2
	push	si
	mov	si,offset STR_PATHQ
	call	str_copy		; 'PATH$="'
	pop	si
	call	str_copy		; the path
	mov	ax,'"'
	stosw				; '"' (and a null)
	mov	si,offset bat_out
	call	set_inp			; for COMMAND to run
	mov	al,MSBAT_RUN
	clc
	ret
ENDPROC	set_path

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_if
;
; Runs IF [NOT] condition command, where the condition is ERRORLEVEL n (true
; if ERRORLEVEL is n or more), EXIST filespec (true if a file matches), or
; string1==string2 (true if they're the same, in the same case): if it's true
; (or false, with NOT), the command runs (see dispatch).
;
; Inputs:
;	SI -> what follows IF
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_if
	call	skip_sp
	sub	cx,cx			; CL = 1 for NOT, CH = 1 if true
	mov	di,offset KW_NOT
	call	match_word		; NOT?
	jne	cn1			; no
	inc	cx
	call	skip_sp
cn1:	mov	di,offset KW_ERRLVL
	call	match_word		; ERRORLEVEL?
	jne	cn3			; no
	call	skip_sp
	mov	bx,si
	sub	ax,ax			; AX = n
cn2:	mov	dl,[si]
	sub	dl,'0'
	cmp	dl,9			; a digit?
	ja	cn2a			; no
	inc	si
	test	ah,ah			; (already more than 255?)
	jnz	cn2			; yes
	mov	dh,10
	mul	dh
	add	al,dl
	adc	ah,0
	jmp	cn2
cn2a:	cmp	si,bx			; any digits?
	je	cn8			; no
	test	ah,ah			; more than 255?
	jnz	cn6			; yes (so false)
	cmp	[bat_err],al		; ERRORLEVEL n or more?
	jb	cn6			; no
	jmp	short cn5		; yes
cn3:	mov	di,offset KW_EXIST
	call	match_word		; EXIST?
	jne	cn4			; no
	call	skip_sp
	mov	dx,si			; DX -> the file spec
cn3a:	lodsb
	cmp	al,CHR_SPACE
	ja	cn3a
	dec	si			; SI -> what follows it
	cmp	si,dx			; anything?
	je	cn8			; no
	mov	bl,[si]
	mov	byte ptr [si],0
	mov	di,offset bat_dta
	mov	ah,DOS_DSK_FFIRST
	call	find_dta		; does a file match?
	mov	[si],bl
	jc	cn6			; no
	jmp	short cn5		; yes
cn4:	mov	bx,si			; BX -> the first string
cn4a:	lodsb
	cmp	al,'='
	je	cn4b
	cmp	al,CHR_SPACE
	ja	cn4a
cn4b:	dec	si
	mov	dx,si
	sub	dx,bx			; DX = its length
	call	skip_sp
	cmp	word ptr [si],'=='
	jne	cn8
	inc	si
	inc	si
	call	skip_sp
	mov	di,si			; DI -> the second string
cn4c:	lodsb
	cmp	al,CHR_SPACE
	ja	cn4c
	dec	si			; SI -> what follows it
	mov	ax,si
	sub	ax,di			; AX = its length
	cmp	ax,dx			; the same lengths?
	jne	cn6			; no
	push	cx
	push	si
	xchg	cx,ax
	mov	si,bx
	repe	cmpsb			; the same characters?
	pop	si
	pop	cx
	jne	cn6			; no
cn5:	inc	ch			; true
cn6:	xor	ch,cl			; (or false, with NOT)
	call	skip_sp
	test	ch,ch			; run the command?
	jz	cn9			; no
	jmp	dispatch		; yes
cn8:	PRINTF	<"Syntax error",13,10>
cn9:	mov	al,0
	clc
	ret
ENDPROC	do_if

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; do_for
;
; Runs FOR %v IN (set) DO command (written FOR %%v in a batch file): it
; records the set's items and the command, for for_next, which then makes
; the command for each item in turn (with %v replaced by the item).
;
; Inputs:
;	SI -> what follows FOR
;
; Outputs:
;	As for dispatch
;
; Modifies:
;	Any (other than segment registers)
;
; Called by:
;	BAT_CMDS
;
DEFPROC	do_for
	call	skip_sp
	lodsb
	cmp	al,'%'
	jne	fo8
	lodsb
	mov	dl,al			; DL = the variable
	cmp	al,CHR_SPACE
	jbe	fo8
	call	skip_sp
	mov	di,offset KW_IN
	call	match_word		; IN?
	jne	fo8			; no
	call	skip_sp
	lodsb
	cmp	al,'('
	jne	fo8
	mov	bx,[bat_top]
	lea	di,[bx].BC_FOR
	mov	[bx].BC_FORPTR,di
	mov	cx,BAT_LEN - 1
fo1:	lodsb				; copy the set
	test	al,al
	jz	fo8
	cmp	al,')'
	je	fo2
	stosb
	loop	fo1
	jmp	short fo8
fo2:	mov	al,0
	stosb
	call	skip_sp
	push	di
	mov	di,offset KW_DO
	call	match_word		; DO?
	pop	di
	jne	fo8			; no
	call	skip_sp
	mov	[bx].BC_FORCMD,di
fo3:	lodsb				; copy the command
	stosb
	test	al,al
	loopnz	fo3
	jnz	fo8			; (no room for all of it)
	mov	[bx].BC_FORVAR,dl
	mov	[bx].BC_FIND,0
	jmp	short fo9
fo8:	PRINTF	<"Syntax error",13,10>
fo9:	mov	al,0
	clc
	ret
ENDPROC	do_for

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; for_next
;
; Makes a FOR's command for its next item (see do_for): an item with a "*"
; or "?" is each file that it matches (with the item's drive and path, if
; any), and any other item is itself.
;
; Inputs:
;	BX -> BATCTX
;
; Outputs:
;	If carry clear, bat_line = the command; if carry set, the FOR is done
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	bat_next
;
DEFPROC	for_next
	cmp	[bx].BC_FIND,0		; finding an item's files?
	je	fn2			; no
	lea	di,[bx].BC_DTA
	mov	ah,DOS_DSK_FNEXT
	call	find_dta		; its next file?
	jnc	fn5			; yes
	mov	[bx].BC_FIND,0		; no
fn2:	mov	si,[bx].BC_FORPTR
fn2a:	lodsb				; skip any delimiters
	test	al,al			; any more items?
	jnz	fn2b			; yes
	jmp	fn8
fn2b:	call	chk_delim
	je	fn2a
	dec	si			; SI -> the next item
	lea	di,[bx].BC_PFX
	mov	dx,di			; DX -> after its path (none yet)
	mov	cx,BAT_PFXLEN - 1
	mov	ah,0			; AH = 1 if it has "*" or "?"
fn3:	lodsb
	call	chk_delim		; the end of the item?
	je	fn4			; yes
	jcxz	fn3			; (no room for the rest)
	stosb
	dec	cx
	cmp	al,'*'
	je	fn3a
	cmp	al,'?'
	jne	fn3b
fn3a:	mov	ah,1
fn3b:	cmp	al,CHR_BSLASH
	je	fn3c
	cmp	al,'/'
	je	fn3c
	cmp	al,':'
	jne	fn3
fn3c:	mov	dx,di			; (after the path so far)
	jmp	fn3
fn4:	dec	si
	mov	[bx].BC_FORPTR,si
	mov	byte ptr [di],0
	test	ah,ah			; a file spec?
	jz	fn6			; no (so the item is itself)
	lea	di,[bx].BC_PFX
	sub	dx,di
	mov	[bx].BC_PFXLEN,dl	; its path's length
	mov	dx,di			; DX -> the file spec
	lea	di,[bx].BC_DTA
	mov	ah,DOS_DSK_FFIRST
	call	find_dta		; its first file?
	jc	fn2			; none (so on to the next item)
	mov	[bx].BC_FIND,1
fn5:	lea	di,[bx].BC_PFX		; the item is the file (and path)
	mov	al,[bx].BC_PFXLEN
	cbw
	add	di,ax
	lea	si,[bx+BC_DTA+FFB_NAME]
fn5a:	lodsb
	stosb
	test	al,al
	jnz	fn5a
fn6:	mov	si,[bx].BC_FORCMD	; the command, with the item
	mov	di,offset bat_line
	mov	dx,offset bat_line + BAT_LEN*2 - 1
fn7:	cmp	di,dx			; any room left?
	jae	fn7c			; no
	lodsb
	test	al,al
	jz	fn7c
	cmp	al,'%'			; the variable?
	jne	fn7b			; no
	mov	ah,[si]
	cmp	ah,[bx].BC_FORVAR
	jne	fn7b			; no
	inc	si			; yes, so the item instead
	push	si
	lea	si,[bx].BC_PFX
	call	str_copy
	pop	si
	jmp	fn7
fn7b:	stosb
	jmp	fn7
fn7c:	mov	byte ptr [di],0		; (carry clear)
	ret
fn8:	mov	[bx].BC_FORVAR,0	; the FOR is done
	stc
	ret
ENDPROC	for_next

;
; Batch commands (see dispatch): each name's length and characters, and
; the address that runs it.
;
	DEFLBL	BAT_CMDS,byte
	db	4,"ECHO"
	dw	offset do_echo
	db	3,"SET"
	dw	offset do_set
	db	2,"IF"
	dw	offset do_if
	db	4,"GOTO"
	dw	offset dp5
	db	3,"REM"
	dw	offset dp9
	db	5,"SHIFT"
	dw	offset dp3
	db	4,"CALL"
	dw	offset dp4
	db	3,"FOR"
	dw	offset do_for
	db	5,"PAUSE"
	dw	offset dp6
	db	4,"PATH"
	dw	offset do_path
	db	5,"CHDIR"
	dw	offset dp7
	db	5,"MKDIR"
	dw	offset dp7a
	db	5,"RMDIR"
	dw	offset dp7b
	db	6,"RENAME"
	dw	offset dp7c
	db	5,"ERASE"
	dw	offset dp7d
	db	6,"PROMPT"
	dw	offset dp9
	db	5,"BREAK"
	dw	offset do_break
	db	6,"VERIFY"
	dw	offset dp9
	db	4,"CTTY"
	dw	offset dp9
	db	0

	DEFLBL	DELIMS,byte		; (see chk_delim)
	db	0,CHR_SPACE,CHR_TAB,',',';','='
DELIMS_LEN	equ	$ - DELIMS

KW_NOT		db	3,"NOT"
KW_ERRLVL	db	10,"ERRORLEVEL"
KW_EXIST	db	5,"EXIST"
KW_IN		db	2,"IN"
KW_DO		db	2,"DO"
KW_ON		db	2,"ON"
KW_OFF		db	3,"OFF"

	DEFSTR	STR_CD,<"CD",0>
	DEFSTR	STR_MD,<"MD",0>
	DEFSTR	STR_RD,<"RD",0>
	DEFSTR	STR_REN,<"REN",0>
	DEFSTR	STR_DEL,<"DEL",0>
	DEFSTR	STR_ECHO,<"ECHO",0>
	DEFSTR	STR_BREAK,<"BREAK",0>
	DEFSTR	STR_ON,<"on",0>
	DEFSTR	STR_OFF,<"off",0>
	DEFSTR	STR_PRINTQ,<"PRINT ",'"',0>
	DEFSTR	STR_PRINT,<"PRINT",0>
	DEFSTR	STR_QUOTE,<'"+CHR$(34)+"',0>
	DEFSTR	STR_PATHQ,<"PATH$=",'"',0>
	DEFSTR	STR_PATH,<"PATH">
	DEFSTR	STR_NOPATH,<"No Path",0>

;
; DOS's "list of lists" (as of DOS 3.1), which DOS_MSC_GETVARS returns (see
; int21): the first MCB, the number of drives, and the first device driver,
; NUL, which is all that we have to put in it (it's the only driver in the
; chain, since BASIC-DOS's own aren't like DOS's); the rest is pointers to
; tables that we don't have (FFFFh:FFFFh, which is how DOS's lists end).
;
	DEFWORD	lol_mcb,0		; -02h: the first MCB
	DEFLBL	dos_lol,byte
	db	20h dup (0FFh)
	DEFWORD	lol_drvs,0		; 20h: block devices and LASTDRIVE
	dw	-1,-1,8004h,0,0		; 22h: NUL's DDH (the last)
	db	"NUL     ",0		; 34h: (no JOINed drives)

	DEFLONG	old21,0			; the INT 21h vector we hooked
	DEFLONG	old2f,0			; and the INT 2Fh vector
	DEFWORD	cd_drv,-1		; the CD-ROM drive (0 = A:), or -1
	DEFWORD	dos_ver,0		; the DOS version we were given
	DEFWORD	ovl_ss,0		; the caller's stack, while a load
	DEFWORD	ovl_sp,0		; uses ours (zero if none is)
	DEFWORD	ovl_seg,0		; its load segment
	DEFWORD	ovl_fix,0		; and relocation factor
	DEFLONG	ovl_rem,0		; bytes of its image left to read
	DEFWORD	bat_top,0		; the newest batch file (0 if none)
	DEFWORD	bat_psp,0		; the PSP of the COMMAND calling us
	DEFLONG	bat_inp,0		; that COMMAND's INPBUF (see bat_next)
	DEFWORD	env_len,0		; the master environment's length
	DEFBYTE	bat_cnt,0		; batch files running (see bat_start)
	DEFBYTE	bat_echo,1		; 1 if ECHO is on
	DEFBYTE	bat_call,0		; 1 if the last command was CALL
	DEFBYTE	bat_brk,0		; 1 if CTRL-C ended a program
	DEFBYTE	bat_pend,0		; 1 if bat_line is to run next
	DEFBYTE	bat_err,0		; ERRORLEVEL (see bat_next)
	DEFBYTE	bat_sess,0		; our session (see main)

	DEFSTR	V86_TAIL,<"/C START V86 MSDOS ">
V86_TAIL_LEN	equ	$ - V86_TAIL
	DEFSTR	CMD_PATH,<"?:\BD\BIN\COMMAND.COM",0>
	DEFSTR	VERB_FIND,<"find",0>
	DEFSTR	VERB_LOAD,<"load",0>

	COMHEAP	<HEAP_LEN>	; COMHEAP (heap size) must be the last item

dos_epb		equ	$			; COMMAND's EPB
dos_tail	equ	dos_epb + size EPB	; and its command tail
ovl_hdr		equ	dos_tail + TAIL_LEN	; an overlay's header
ovl_buf		equ	ovl_hdr + size EXEHDR	; and its relocations
ovl_top		equ	ovl_buf + OVL_RELOCS*4 + OVL_STACK	; (its stack)
bat_ctxs	equ	ovl_top			; batch files (see BATCTX)
bat_raw		equ	bat_ctxs + BAT_MAX*size BATCTX	; a batch file's line
bat_line	equ	bat_raw + BAT_LEN + 1	; the line, expanded
bat_out		equ	bat_line + BAT_LEN*2	; a command for COMMAND
bat_dta		equ	bat_out + BAT_LEN*4	; IF EXIST's FFB
env_buf		equ	bat_dta + size FFB	; the master environment

	public	dos_epb,dos_tail,ovl_hdr,ovl_buf,ovl_top,env_buf

CODE	ENDS

	end
