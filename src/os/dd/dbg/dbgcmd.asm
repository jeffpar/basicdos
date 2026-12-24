;
; BASIC-DOS Loadable Serial Debugger (Command Input)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; get_cmd and get_line, which read a command line (see get_raw; program mode
; uses com_line instead), and the functions that parse its registers,
; values, addresses, and ranges, and the D commands that dump memory and disk
; sectors (see dump_memory and dump_sec), and the hardware breakpoint
; functions (set_hw, hw_arm, and hw_off).  It's resident, and it's separate
; because dbgdev.asm has no symbol space for it.
;
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	dos.inc
	include	uart.inc
	include	dosapi.inc
	include	cpu.inc

CODE	segment word public 'CODE'

	EXTNEAR	<chk_386,cpu_call,get_char,newline,put_char,space>
	EXTNEAR	<hex_byte,ax_mem,dump_blocks,dump_tbl>
	EXTNEAR	<hex_addr,mem_carry,mem_io,peek_b,put_string,com_ds>
	EXTNEAR	<ip_seg,sym_addr>
	EXTBYTE	<FLAG_NAMES,HI_TAB,REG_TABLE,REGNAMES,command,cpu_mode>
	EXTBYTE	<ip_mode,last_cmd,mem_mode>
	EXTWORD	<mem_val>
	EXTBYTE	<CMD_Q,dsec_buf,dsec_pkt,dump_mode,dump_size>
	EXTWORD	<mem_seg,regs,com_port,dos_scb,dos_seg,dos_vars,dsec_end>
	EXTWORD	<dump_base,dump_off,dump_seg>
	EXTABS	<CMD_MAX,CPU_DUAL,R_IP,SEC_BYTES>
	EXTBYTE	<bp_end,bp_tab,hw_hit,hw_num>
	EXTWORD	<hw_dr7>
	EXTABS	<BP_ARMED,BP_LIN,BP_SET,BP_SIZE>
	public	gl1			; (patched by dbginit.asm)
	public	rsc5,rsc6,rsc7		; (see com_ds, in dbginit.asm)

	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_cmd
;
; Reads a command for the monitor: get_line, which also saves the line as it
; was typed (unless it's empty) for CTRL-A and CTRL-E (see get_raw).
;
; Inputs:
;	None
;
; Outputs:
;	command contains a null-terminated line
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	monitor
;
DEFPROC	get_cmd
	call	get_raw
	push	si
	mov	si,offset command
	call	skip_space
	cmp	byte ptr [si],0		; an empty line?
	je	gln1			; yes (so keep the last command)
	sub	bx,bx
gc1:	mov	al,command[bx]
	mov	last_cmd[bx],al
	inc	bx
	test	al,al
	jnz	gc1
	jmp	short gln1
ENDPROC	get_cmd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_line
;
; Reads a line (see get_raw) and converts it to upper case, except inside
; quotes.
;
; Inputs:
;	None
;
; Outputs:
;	command contains a null-terminated line
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	cmd_a, cmd_e, cmd_r, get_cmd (via gln1)
;
DEFPROC	get_line
	call	get_raw
	push	si
gln1:	mov	si,offset command
	mov	cl,0			; CL = 1 inside quotes
gln2:	lodsb
	test	al,al
	jz	gln9
	call	quote
	test	cl,cl			; inside quotes?
	jnz	gln2			; yes
	cmp	al,'a'
	jb	gln2
	cmp	al,'z'
	ja	gln2
	sub	byte ptr [si-1],'a'-'A'
	jmp	gln2
gln9:	pop	si
	ret
ENDPROC	get_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_raw
;
; Reads and echoes a line, as typed.  BACKSPACE (or DEL) erases a character,
; CTRL-X (or DOWN) erases the line, CTRL-E (or UP) replaces it with the last
; command (see get_cmd), which can then be edited, CTRL-A on an empty line
; repeats the last command, and CTRL-C cancels the line.  UP and DOWN are a
; terminal's key sequences (ESC [ A or ESC O A, and B), so the rest of any
; other key's sequence is skipped; an ESC followed by anything else is
; ignored.  Program mode makes this a JMP to com_line (see COM_JMPS).
;
; Inputs:
;	None
;
; Outputs:
;	command contains a null-terminated line
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	get_cmd, get_line
;
DEFPROC	get_raw
	sub	bx,bx			; BX = line length
	mov	ch,bl			; CH = 1 after ESC, 2 in a sequence
gl1:	call	get_char		; (dbgdev_init changes this)
	test	ch,ch			; in a key sequence?
	jz	gl2			; no
	dec	ch			; yes, after its ESC?
	jnz	gl1b			; no
	cmp	al,'['			; yes, so does a sequence follow?
	je	gl1a			; yes
	cmp	al,'O'
	jne	gl2			; no
gl1a:	mov	ch,2
	jmp	gl1
gl1b:	cmp	al,'@'			; a parameter (eg, of a shifted key)?
	jb	gl1a			; yes, so skip it
	mov	ch,0			; no, so this ends the sequence
	mov	ah,CHR_CTRLE
	cmp	al,'A'			; UP?
	je	gl1c			; yes
	mov	ah,CHR_CTRLX
	cmp	al,'B'			; DOWN?
	jne	gl1			; no (ignore any other key)
gl1c:	mov	al,ah
gl2:	cmp	al,CHR_RETURN
	je	gl9
	cmp	al,CHR_CTRLC
	je	gl8
	cmp	al,CHR_BACKSPACE
	je	gl3
	cmp	al,CHR_DEL
	je	gl3
	cmp	al,CHR_ESCAPE		; the start of a key sequence?
	je	gl4			; yes
	cmp	al,CHR_CTRLA		; repeat the last command?
	jne	gl2a			; no
	test	bx,bx			; yes, but only on an empty line
	jz	gl5
gl2a:	cmp	al,CHR_CTRLE		; recall the last command?
	je	gl5			; yes
	cmp	al,CHR_CTRLX		; erase the line?
	je	gl5			; yes
	cmp	al,' '			; ignore any other control characters
	jb	gl1
	cmp	bx,CMD_MAX
	jae	gl1
	call	put_char
	mov	command[bx],al
	inc	bx
	jmp	gl1
gl3:	call	erase
	jmp	gl1
gl4:	inc	ch
	jmp	gl1
;
; Erase the line, and then, unless this is CTRL-X, display the last command,
; which CTRL-A also enters.
;
gl5:	call	erase
	jnz	gl5
	cmp	al,CHR_CTRLX
	je	gl1
gl6:	mov	ah,last_cmd[bx]
	test	ah,ah
	jz	gl7
	mov	command[bx],ah
	inc	bx
	xchg	al,ah
	call	put_char
	xchg	al,ah
	jmp	gl6
gl7:	cmp	al,CHR_CTRLA
	je	gl9
	jmp	gl1
gl8:	sub	bx,bx
gl9:	mov	command[bx],0
	jmp	newline
ENDPROC	get_raw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; erase
;
; Erases the last character of the line that get_raw is reading, if any.
;
; Inputs:
;	BX = line length
;
; Outputs:
;	BX updated; ZF set if the line is empty now
;
; Modifies:
;	BX
;
; Called by:
;	get_raw
;
DEFPROC	erase
	test	bx,bx
	jz	er9
	push	ax
	mov	al,CHR_BACKSPACE
	call	put_char
	call	space
	mov	al,CHR_BACKSPACE
	call	put_char
	pop	ax
	dec	bx
er9:	ret
ENDPROC	erase

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; quote
;
; Toggles the quote state in CL if AL is a quote (" or ').
;
; Inputs:
;	AL = character
;	CL = 1 inside quotes, 0 otherwise
;
; Outputs:
;	CL updated
;
; Modifies:
;	CL
;
; Called by:
;	get_line
;
DEFPROC	quote				; toggle CL if AL is a quote
	cmp	al,'"'
	je	qt1
	cmp	al,"'"
	jne	qt9
qt1:	xor	cl,1
qt9:	ret
ENDPROC	quote

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; skip_space
;
; Skips any spaces in the command text.
;
; Inputs:
;	SI -> command text (which never contains tabs; see get_raw)
;
; Outputs:
;	SI -> first non-space
;
; Modifies:
;	SI
;
; Called by:
;	asm_line, cmd_b, cmd_r, cmd_v, com_l, com_rd, end_command, get_cmd,
;	get_num, h32_term, hex_term, monitor, parse_addr, parse_opnd,
;	parse_range, parse_sec, store_list
;
DEFPROC	skip_space
ss1:	cmp	byte ptr [si],' '
	jne	ss9
	inc	si
	jmp	ss1
ss9:	ret
ENDPROC	skip_space

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; end_command
;
; Checks for the end of the command (nothing but spaces left).
;
; Inputs:
;	SI -> command text
;
; Outputs:
;	Carry clear if only spaces remain, set otherwise (SI -> non-space)
;
; Modifies:
;	SI
;
; Called by:
;	asm_line, cmd_a, cmd_b, cmd_e, cmd_g, cmd_k, cmd_l, cmd_p, cmd_r,
;	cmd_v, com_quit, com_rd, dump_blocks, dump_sec, dump_tbl, parse_range,
;	set_bp
;
DEFPROC	end_command
	call	skip_space
	cmp	byte ptr [si],1		; CF set if null
	cmc
	ret
ENDPROC	end_command

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_reg
;
; Finds a register's name in REG_TABLE.
;
; Inputs:
;	AX = register name (2 characters)
;
; Outputs:
;	If carry clear, BX = offset of the register in regs (negative for FS
;	and GS; see X_REGS)
;
; Modifies:
;	BX
;
; Called by:
;	cmd_r, find_ereg, h32_term, hex_term, reg_val
;
DEFPROC	find_reg
	mov	bx,offset REG_TABLE
fr1:	cmp	ax,[bx]
	je	fr2
	add	bx,3
	cmp	bx,offset FLAG_NAMES
	jb	fr1
	stc
	ret
fr2:	push	ax
	mov	al,[bx+2]
	cbw
	xchg	bx,ax
	pop	ax			; (carry is clear)
	ret
ENDPROC	find_reg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_ereg
;
; Finds a 32-bit register's name (EAX through EDI, or EIP), which only an
; 80386 has.
;
; Inputs:
;	SI -> text
;
; Outputs:
;	If carry clear, BX = the offset of its low word in regs, and DI =
;	its high word's
;
; Modifies:
;	AX, BX, DI
;
; Called by:
;	cmd_r, h32_term
;
DEFPROC	find_ereg
	cmp	byte ptr [si],'E'
	jne	fe8
	call	chk_386			; an 80386?
	jc	fe9			; no
	mov	ax,[si+1]
	call	find_reg
	jc	fe9
	cmp	bx,R_IP			; a general register, or IP?
	ja	fe8			; no
	mov	di,bx
	shr	di,1
	mov	al,HI_TAB[di]
	cbw
	xchg	di,ax
	test	di,di			; does it have a high word?
	jnz	fe9			; yes (and carry is clear)
fe8:	stc
fe9:	ret
ENDPROC	find_ereg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; reg_val
;
; Returns a 16-bit register's saved value.
;
; Inputs:
;	AL = 16-bit register (as in REGNAMES)
;
; Outputs:
;	AX = its saved value
;
; Modifies:
;	AX, BX
;
; Called by:
;	chk_fmt, dis_line, reg_val32
;
DEFPROC	reg_val
	cbw
	xchg	bx,ax
	shl	bx,1
	mov	ax,word ptr REGNAMES[bx]
	call	find_reg		; BX = its offset in regs
	mov	ax,regs[bx]
	ret
ENDPROC	reg_val

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; reg_val32
;
; Returns the 32-bit general register that includes 16-bit register AL.
;
; Inputs:
;	AL = 16-bit register (as in REGNAMES)
;
; Outputs:
;	DX:AX = its saved 32-bit value
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	put_opnd
;
DEFPROC	reg_val32
	call	reg_val
	push	ax
	shr	bx,1
	mov	al,HI_TAB[bx]
	cbw
	xchg	bx,ax
	mov	dx,regs[bx]
	pop	ax
	ret
ENDPROC	reg_val32

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parse_h32
;
; Parse a 32-bit value: a hex value of up to 8 digits, or a register's name
; (a 16-bit register's, or on an 80386, a 32-bit one's), and any terms added
; to it or subtracted from it, with + or - (and no spaces; eg, ESP+8).
;
; Inputs:
;	SI -> command text
;
; Outputs:
;	If carry clear, DX:AX = value, and SI -> next character
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	cmd_o, cmd_r, parse_addr, parse_sec
;
DEFPROC	parse_h32
	call	h32_term
	jc	ph39
ph31:	mov	cl,[si]
	cmp	cl,'+'			; another term to add?
	je	ph32			; yes
	cmp	cl,'-'			; or to subtract?
	clc
	jne	ph39			; no
ph32:	inc	si
	push	dx
	push	ax
	push	cx
	call	h32_term		; DX:AX = the term
	pop	cx
	jc	ph38
	cmp	cl,'-'
	jne	ph33
	neg	dx
	neg	ax
	sbb	dx,0
ph33:	pop	cx
	add	ax,cx
	pop	cx
	adc	dx,cx
	jmp	ph31
ph38:	pop	cx
	pop	cx			; (carry is still set)
ph39:	ret
ENDPROC	parse_h32

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; h32_term
;
; Parses one term of a 32-bit value (see parse_h32): a 32-bit register's
; name (on an 80386), a 16-bit register's name, or a hex value of up to 8
; digits.
;
; Inputs:
;	SI -> command text
;
; Outputs:
;	If carry clear, DX:AX = value, and SI -> next character
;	If carry set, no digits or too many
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	parse_h32
;
DEFPROC	h32_term
	call	skip_space
	push	bx
	push	di
	call	find_ereg		; a 32-bit register?
	jc	ht1			; no
	add	si,3
	mov	ax,regs[bx]
	mov	dx,regs[di]
	jmp	short ht8
ht1:	mov	ax,[si]
	call	find_reg		; a 16-bit register?
	jc	ht2			; no
	inc	si
	inc	si
	mov	ax,regs[bx]
	sub	dx,dx			; (carry is clear)
	jmp	short ht8
ht2:	sub	ax,ax
	cwd				; DX:AX = value
	mov	cx,si			; CX -> first digit
ht3:	mov	bl,[si]
	sub	bl,'0'
	cmp	bl,10
	jb	ht4
	sub	bl,'A'-'0'-10
	cmp	bl,10
	jb	ht7
	cmp	bl,16
	jae	ht7
ht4:	test	dh,0F0h			; room for another digit?
	stc
	jnz	ht8			; no
	mov	bh,4
ht5:	shl	ax,1
	rcl	dx,1
	dec	bh
	jnz	ht5
	or	al,bl
	inc	si
	jmp	ht3
ht7:	cmp	cx,si			; CF set if any digits
	cmc
ht8:	pop	di
	pop	bx
	ret
ENDPROC	h32_term

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sel_lin
;
; Makes the linear address of selector:offset the memory to access.
;
; Inputs:
;	AX = selector, CX:DI = offset
;
; Outputs:
;	Carry clear if the selector is valid: mem_seg:DI = linear address,
;	and mem_mode = ADDR_LIN
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	dis_line, parse_addr
;
DEFPROC	sel_lin
	push	bx
	push	dx
	push	cx
	xchg	bx,ax
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL OR ADDR_LIN
	call	cpu_call		; DX:CX = its base (a linear address)
	pop	ax
	jc	sn9
	add	di,cx
	adc	ax,dx
	mov	[mem_seg],ax
	mov	[mem_mode],ADDR_LIN	; (carry is clear)
	clc
sn9:	pop	dx
	pop	bx
	ret
ENDPROC	sel_lin

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parse_hex
;
; Parse a hex value, or a 16-bit register name (for the register's value);
; no register name is also a hex value.  Terms can be added or subtracted,
; with + or - (and no spaces; eg, IP+2).
;
; Inputs:
;	SI -> command text
;
; Outputs:
;	If carry clear, AX = value, and SI -> next character
;	If carry set, no digits or too many
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	cmd_p, cmd_r, com_rd, dump_sec, dump_tbl, parse_addr, parse_num,
;	parse_range, store_list
;
DEFPROC	parse_hex
	call	hex_term
	jc	px9
px1:	mov	cl,[si]
	cmp	cl,'+'			; another term to add?
	je	px2			; yes
	cmp	cl,'-'			; or to subtract?
	clc
	jne	px9			; no
px2:	inc	si
	push	ax
	push	cx
	call	hex_term		; AX = the term
	pop	cx
	pop	dx
	jc	px9
	cmp	cl,'-'
	jne	px3
	neg	ax
px3:	add	ax,dx
	jmp	px1
px9:	ret
ENDPROC	parse_hex

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hex_term
;
; Parses one term of a 16-bit value (see parse_hex): a 16-bit register's
; name or a hex value of up to 4 digits.
;
; Inputs:
;	SI -> command text
;
; Outputs:
;	If carry clear, AX = value, and SI -> next character
;	If carry set, no digits or too many
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	parse_hex
;
DEFPROC	hex_term
	call	skip_space
	push	bx
	mov	ax,[si]
	call	find_reg		; a register name?
	jc	ph0			; no
	inc	si
	inc	si
	mov	ax,regs[bx]		; (carry is clear)
	pop	bx
	ret
ph0:	pop	bx
	sub	ax,ax
	mov	cx,si			; CX -> first digit
ph1:	mov	dl,[si]
	sub	dl,'0'
	cmp	dl,10
	jb	ph2
	sub	dl,'A'-'0'-10
	cmp	dl,10
	jb	ph3
	cmp	dl,16
	jae	ph3
ph2:	test	ah,0F0h			; room for another digit?
	jnz	ph8			; no
	shl	ax,1
	shl	ax,1
	shl	ax,1
	shl	ax,1
	or	al,dl
	inc	si
	jmp	ph1
ph3:	cmp	cx,si			; CF set if any digits
	cmc
	ret
ph8:	stc
	ret
ENDPROC	hex_term

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parse_addr
;
; Parse [&|#][segment:]offset, where either may be a register name (see
; parse_hex), or a symbol's name in place of both (see sym_addr); & means
; real mode (in protected mode, the active session's V86 machine, if any;
; see ADDR_V86), and # protected mode (if CPU is the 80286 driver), and
; otherwise the address has the current mode; or parse %address,
; a linear address (see ADDR_LIN), or %%address, a physical one (ADDR_PHYS),
; of up to 8 hex digits, whose "segment" is bits 16-31 (see parse_h32, for
; what else it may be).  In a flat machine (see get_v86), an address with no
; prefix is a linear address, too.
;
; Inputs:
;	SI -> command text
;	BP = default segment
;
; Outputs:
;	If carry clear, BP:AX = address (in mem_mode), and SI -> next character
;
; Modifies:
;	AX, CX, DX, SI, BP
;
; Called by:
;	cmd_a, cmd_e, cmd_l, com_rd, parse_range, set_bp
;
DEFPROC	parse_addr
	call	skip_space
	cmp	byte ptr [si],'%'	; a physical address?
	je	pa4			; yes
	mov	al,[ip_mode]		; AL = current mode
	cmp	byte ptr [si],'&'	; real mode?
	jne	pa1			; no
	test	al,al			; while in protected mode?
	jz	pa2			; no
;
; In protected mode, a real-mode address is in the active session's V86
; machine, if it has one.
;
	push	bx
	push	si
	sub	bx,bx
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_V86
	call	cpu_call		; is there a machine?
	pop	si
	pop	bx
	cmc
	sbb	al,al
	and	al,ADDR_V86		; AL = ADDR_V86 if so, else 0
	jmp	short pa2
pa1:	cmp	byte ptr [si],'#'	; protected mode?
	jne	pa3			; no
	test	[cpu_mode],CPU_DUAL	; is it available?
	stc
	jz	pa9			; no
	mov	al,ADDR_SEL
pa2:	inc	si
pa3:	test	al,ADDR_LIN		; in a flat machine (see get_v86)?
	jz	pa3a			; no
	mov	[mem_mode],ADDR_LIN	; yes, so it's a linear address,
	call	sym_addr		; BP:AX = a symbol's (in its program)?
	jc	pa4b			; no
	mov	dx,bp
	call	ph31			; plus or minus any terms
	jmp	short pa4c
pa3a:	mov	[mem_mode],al
;
; A symbol's name (see sym_addr) is a whole address, to which terms can be
; added (or subtracted), as they can to an offset (eg, main+3).
;
	call	sym_addr		; BP:AX = a symbol's address?
	jc	pa3b			; no
	jmp	px1			; yes
pa3b:	call	parse_hex
	jc	pa9
	cmp	byte ptr [si],':'
	jne	pa8
	xchg	bp,ax			; BP = segment
	inc	si
	jmp	parse_hex
pa8:	clc
pa9:	ret
pa4:	inc	si
	mov	al,ADDR_LIN
	cmp	byte ptr [si],'%'	; %% (a physical address)?
	jne	pa4a			; no
	inc	si
	mov	al,ADDR_PHYS
pa4a:	mov	[mem_mode],al
pa4b:	call	parse_h32		; DX:AX = address
pa4c:	jc	pa7
;
; A linear address can also be selector:offset (eg, ES:80, or CS:EIP in a
; flat machine), which is the selector's base plus the offset.
;
	cmp	byte ptr [si],':'
	jne	pa6
	cmp	[mem_mode],ADDR_LIN
	stc
	jne	pa7
	inc	si
	push	ax
	call	parse_h32		; DX:AX = offset
	pop	bp			; BP = selector
	jc	pa7
	push	di
	xchg	di,ax
	mov	cx,dx
	xchg	ax,bp
	call	sel_lin			; mem_seg:DI = linear address
	xchg	ax,di			; AX = bits 0-15
	pop	di
	mov	dx,[mem_seg]
	jc	pa7
pa6:	mov	bp,dx			; BP = bits 16-31
	clc
pa7:	ret
ENDPROC	parse_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parse_range
;
; Parse [address [end | L count]] and the end of the command.
;
; Inputs:
;	SI -> command text
;	BP:DI = default address
;	BX = default count
;
; Outputs:
;	If carry clear, BP:DI = address, and BX = count
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	cmd_u, dump_memory
;
DEFPROC	parse_range
	call	end_command
	jnc	prg9
	call	parse_addr
	jc	prg9
	xchg	di,ax			; DI = offset
	call	skip_space
	cmp	byte ptr [si],'L'
	jne	prg2
	inc	si
	call	parse_hex
	jc	prg9
	test	ax,ax
	jz	prg8
	jmp	short prg3
prg2:	cmp	byte ptr [si],0
	je	prg9
	call	parse_hex		; AX = end offset
	jc	prg9
	sub	ax,di
	jb	prg9
	inc	ax
	jz	prg8
prg3:	xchg	bx,ax			; BX = count
	jmp	end_command
prg8:	stc
prg9:	ret
ENDPROC	parse_range

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_size
;
; Parses the B, W, or D (if any) that follows E, I, or O.  Since B and D are
; also hex digits, one that a letter or digit follows is part of an address or
; port instead (eg, ID21 is port D21, and EDS:0 is address DS:0).
;
; Inputs:
;	SI -> command text after E, I, or O
;
; Outputs:
;	BX = size (1 for B or none, 2 for W, or 4 for D), SI -> next character
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	cmd_e, io_port
;
DEFPROC	get_size
	mov	bx,1
	mov	ax,[si]
	cmp	al,'W'
	je	gz1
	cmp	ah,'0'			; a letter or digit next?
	jae	gz9			; yes
	cmp	al,'B'
	je	gz2
	cmp	al,'D'
	jne	gz9
	inc	bx
	inc	bx
gz1:	inc	bx
gz2:	inc	si
gz9:	ret
ENDPROC	get_size

;
; put_err's messages (see dbginit.asm) are here for DS, which follows "read "
; with "sector".
;
	DEFLBL	UNABLE_MSG,byte
	db	"Unable to ",0
	DEFLBL	READ_MSG,byte
	db	"read ",0,"sector",0
	DEFLBL	DRIVE_MSG,byte
	db	"Invalid drive",0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parse_sec
;
; Parses the drive and sector that follow DS or LS.
;
; Inputs:
;	SI -> command text after DS or LS
;
; Outputs:
;	If carry clear, BX = drive # (0 for A:), DX:AX = sector, and
;	SI -> next character
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	com_rd, dump_sec
;
DEFPROC	parse_sec
	call	skip_space
	lodsw				; AL = drive letter, AH = colon
	sub	ax,(':' SHL 8) + 'A'
	cmp	ax,26			; are they?
	cmc
	jc	psc9			; no
	push	ax
	call	parse_h32		; DX:AX = sector
	pop	bx			; BX = drive #
psc9:	ret
ENDPROC	parse_sec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dump_sec
;
; DS drive: sector [count] dumps sectors of a FAT volume (one by default),
; each with read_sec, until one can't be read.
;
; Inputs:
;	SI -> command text after DS
;
; Outputs:
;	Carry set if the command was invalid; otherwise, carry clear (after
;	displaying the sectors, or a message)
;
; Modifies:
;	Any
;
; Called by:
;	dump_memory
;
DEFPROC	dump_sec
	call	parse_sec		; BX = drive #, DX:AX = sector
	jc	dsc9
	push	dx
	push	ax
	call	end_command
	mov	ax,1			; AX = number of sectors, by default
	jnc	dsc1
	call	parse_hex
	jc	dsc1
	call	end_command
dsc1:	xchg	cx,ax			; CX = number of sectors
	pop	ax
	pop	dx
	jc	dsc9
	stc
	jcxz	dsc9			; (there must be at least one sector)
dsc2:	push	cx
	push	bx
	push	dx
	push	ax
	call	read_sec
	pop	ax
	pop	dx
	pop	bx
	pop	cx
	jc	dsc3			; it couldn't be read
	add	ax,1
	adc	dx,0			; DX:AX = the next sector
	loop	dsc2
dsc3:	clc
dsc9:	ret
ENDPROC	dump_sec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_sec
;
; Reads a sector of a FAT volume into our sector buffer and dumps it as
; bytes, with offsets in place of addresses (see dump_rows).
; Program mode reads it with DOS (see com_ds), and rejoins us to dump it or
; display our messages.  A driver could be stopped anywhere, even in DOS, so
; we send the request to the drive's driver ourselves, as DOS would (see
; dev_request), with the drive's BPB as DOS has it.  Drivers don't expect
; concurrent requests, so the read fails unless DOS's scb_locked and int_level
; say that no session is locked and no hardware interrupt is being serviced
; (see SCB_LOCKOFF); it also fails if the BPB isn't valid (eg, a diskette
; drive that DOS hasn't read yet), if the volume has no FAT (eg, a CD-ROM),
; and if the sector is past its end.
;
; The ROM enables interrupts, so until the driver returns, our port's are off
; (a CTRL-C would re-enter the monitor), DOS is told that an interrupt is
; being serviced (see DDINT_ENTER), so that no other reschedules, and we're on
; a larger stack than the monitor's (see dsec_end); and while dump_base is
; set, the ROM's INT 13h calls bypass our hook (see dbg_int13).  The buffer,
; the request, and that stack are memory that only a driver keeps (see
; resident_end).
;
; Inputs:
;	BX = drive # (0 for A:)
;	DX:AX = sector
;
; Outputs:
;	Carry clear if successful, set if not (after displaying a message)
;
; Modifies:
;	Any
;
; Called by:
;	dump_sec
;
	ASSERT	<size DDPRW>,EQ,28	; (see the STOSWs below)
DEFPROC	read_sec
	cmp	[CMD_Q],0		; program mode?
	je	rsc0			; no
	jmp	com_ds			; yes, so DOS reads the sector
;
; Find the drive's BPB in DOS's table, whose entries are larger in BASDOS32
; (see get_sizes).
;
rsc0:	push	ax
	mov	ax,BIOS
	mov	es,ax
	mov	al,size BPBEX
	cmp	byte ptr es:[DOS_CPU],0	; is the kernel BASDOS32?
	je	rsc1			; no
	mov	al,BPBEX_SIZE32
rsc1:	mul	bl			; AX = the BPB's offset in the table
	mov	es,[dos_seg]
	mov	di,[dos_vars]
	mov	si,es:[di+DV_BPB_TABLE-DV_MEM_SIZE]._OFF
	add	si,ax			; ES:SI -> the drive's BPB
	pop	ax			; DX:AX = sector again
	cmp	si,es:[di+DV_BPB_TABLE-DV_MEM_SIZE]._SEG
	jae	rsc6			; there's no such drive
	mov	di,[dos_scb]		; ES:DI -> scb_active
	cmp	word ptr es:[di+SCB_LOCKOFF],-1	; could a driver be busy?
	jne	rsc7			; yes
	cmp	es:[si].BPB_SECBYTES,SEC_BYTES	; a valid BPB, and sector size?
	jne	rsc7			; no
	cmp	es:[si].BPB_FATS,0	; a FAT volume?
	je	rsc7			; no
	mov	cx,es:[si].BPB_DISKSECS
	sub	di,di			; DI:CX = the volume's sectors
	test	cx,cx
	jnz	rsc2
	mov	cx,es:[si].BPB_LARGESECS.LW
	mov	di,es:[si].BPB_LARGESECS.HW
rsc2:	cmp	ax,cx
	mov	cx,dx
	sbb	cx,di			; is the sector one of them?
	jb	rsc3			; yes
rsc7:	mov	si,offset UNABLE_MSG
	call	put_string
	call	put_string		; (SI -> READ_MSG, and then "sector")
rsc7a:	call	put_string
	call	newline
	stc
	ret
rsc6:	mov	si,offset DRIVE_MSG
	jmp	rsc7a
rsc3:	les	di,es:[si].BPB_DEVICE	; ES:DI -> the driver's DDH
	mov	cx,es:[di].DDH_REQUEST
	mov	bp,es			; BP:CX -> its request routine
;
; Build the DDPRW in dsec_pkt.
;
	push	ds
	pop	es
	mov	di,offset dsec_pkt
	push	ax
	mov	al,size DDPRW
	mov	ah,bl
	stosw				; DDP_LEN and DDP_UNIT
	mov	ax,DDC_READ
	stosw				; DDP_CMD (and DDP_STATUS)
	mov	al,0
	stosw				; (and DDP_CODE)
	stosw				; DDP_CONTEXT
	stosw
	stosw				; DDP_PTR
	mov	al,SIG_DDP
	stosw				; DDP_SIG and DDPRW_ID
	mov	ax,offset dsec_buf
	mov	[dump_base],ax		; (see dbg_int13 and hex_addr)
	stosw
	mov	ax,ds
	stosw				; DDPRW_ADDR
	pop	ax
	stosw				; DDPRW_LBA
	xchg	ax,dx
	stosw				; DDPRW_OFFSET (the LBA's upper half)
	mov	ax,SEC_BYTES
	stosw				; DDPRW_LENGTH
	xchg	ax,si
	stosw
	mov	ax,[dos_seg]
	stosw				; DDPRW_BPB
	mov	ax,sp
	mov	sp,offset dsec_end
	push	ax			; (the monitor's SP)
	push	bp
	push	cx
	mov	bp,sp			; [BP] -> the driver's request routine
	mov	dx,[com_port]
	inc	dx			; DX -> REG_IER
	mov	al,0
	out	dx,al			; no interrupts from our port
	call	far ptr DDINT_ENTER
	mov	bx,offset dsec_pkt	; ES:BX -> DDPRW
	call	dword ptr [bp]
;
; A driver preserves only SS:SP (see dev_request), and the ROM may have left
; interrupts on.
;
	cli
	cld
	push	ss
	pop	ds
	push	ss
	pop	es
	clc				; (so that DDINT_LEAVE just returns)
	pushf
	call	far ptr DDINT_LEAVE	; (which returns with an IRET)
	mov	dx,[com_port]
	inc	dx			; DX -> REG_IER
	mov	al,IER_RBR_AVAIL OR IER_DELTA
	out	dx,al			; (as dbgdev_init set it)
	pop	ax
	pop	ax
	pop	sp			; the monitor's stack again
	test	byte ptr [dsec_pkt].DDP_STATUS+1,DDSTAT_ERROR SHR 8
	jz	rsc5
	jmp	rsc7
rsc5:	mov	ax,ds
	call	ax_mem			; the memory to dump is ours
	mov	di,[dump_base]
	mov	cx,SEC_BYTES
	mov	ah,1			; (bytes)
	jmp	short dump_rows
ENDPROC	read_sec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dump_memory
;
; Parse D[B|W|D] [range] and dump memory as bytes, words, or dwords (128
; bytes by default, continuing from the last D, in the last format).  Rows
; are 16 bytes, with ASCII at the right; byte rows are aligned on 16 bytes,
; with a dash after the 8th byte, and word and dword rows are aligned on 16
; bytes plus up to 1 or 3, so that each value is whole.  As in get_size, DD
; followed by a letter or digit is D and an address (eg, DDS:0).
; Bytes that can't be read (see mem_io) are displayed as ?? (and . at the
; right).
;
; Its dump_rows entry is for DS, which dumps its sector buffer the same way
; (as bytes), except that with dump_base set, rows are aligned on 16 bytes
; from there and begin with their offset from it (see hex_addr), and the next
; D continues where the last one left off.
;
; Inputs:
;	SI -> command text after D
;	For dump_rows: AH = 1 (bytes), CX = length, mem_seg:DI (in mem_mode),
;	and dump_base = DI
;
; Outputs:
;	Carry clear if successful, set if invalid (dump state unchanged)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	CMD_TABLE
;
DEFPROC	dump_memory
	mov	ah,1
	lodsb
	cmp	al,'B'			; DB?
	je	dm0			; yes
	inc	ah
	cmp	al,'W'			; DW?
	je	dm0			; yes
	cmp	al,'D'			; DD?
	jne	dm0e			; no
	cmp	byte ptr [si],'0'	; (or D and an address?)
	jae	dm0a			; yes
	mov	ah,4
	jmp	short dm0
dm0e:	cmp	al,'S'			; DS?
	jne	dm0b			; no
	jmp	dump_sec
dm0b:	cmp	al,'M'			; DM?
	jne	dm0c			; no
	jmp	dump_blocks
dm0c:	cmp	al,'G'			; DG?
	je	dm0d			; yes
	cmp	al,'I'			; DI?
	je	dm0d			; yes
	cmp	al,'L'			; DL?
	jne	dm0a			; no
dm0d:	jmp	dump_tbl
dm0a:	dec	si
	mov	ah,[dump_size]		; no, so use the last format
dm0:	push	ax
	mov	bp,[dump_seg]
	mov	di,[dump_off]
	mov	al,[dump_mode]
	mov	[mem_mode],al		; (unless there's an address)
	mov	bx,128
	call	parse_range
	pop	ax
	jnc	dm1
	ret
dm1:	mov	[dump_seg],bp
	mov	[mem_seg],bp
	mov	al,[mem_mode]
	mov	[dump_mode],al
	mov	cx,bx			; CX = bytes remaining
	DEFLBL	dump_rows,near
	mov	[dump_size],ah
	mov	al,10h
	sub	al,ah
	cbw				; AX = 0Fh, or 0Eh (DW), or 0Ch (DD)
	mov	si,di
	sub	si,[dump_base]		; (rows are aligned from dump_base)
	and	ax,si
	mov	si,di
	sub	si,ax			; SI = start of the first row
;
; For each row, DL and DH are the first and last+1 columns to display.
;
dm6:	push	di
	mov	di,si
	call	hex_addr
	pop	di
	mov	ax,di
	sub	ax,si
	mov	dl,al
	mov	ax,16
	sub	al,dl
	cmp	ax,cx
	jbe	dm6a
	mov	al,[dump_size]		; include all of the last value
	mov	ah,al
	neg	ah
	dec	ax
	add	al,cl
	and	al,ah
dm6a:	add	al,dl
	mov	dh,al
	sub	bx,bx
dm6b:	push	cx
	mov	cl,[dump_size]
	mov	ch,0
	mov	al,' '
	cmp	bl,dl
	jb	dm6c
	cmp	bl,dh
	jae	dm6c
	push	di
	lea	di,[si+bx]
	mov	ah,cl
	mov	al,0
	call	mem_io			; mem_val = the value
	pop	di
	mov	al,'?'
	jc	dm6c
	call	put_val
	jmp	short dm6d
dm6c:	call	put_char		; 2 characters for each byte
	call	put_char
	loop	dm6c
dm6d:	pop	cx
	mov	al,' '
	cmp	bl,7			; (only true for bytes)
	jne	dm6e
	mov	al,'-'
dm6e:	call	put_char
	add	bl,[dump_size]
	cmp	bl,16
	jb	dm6b
	call	space
	sub	bx,bx
dm7:	mov	al,' '
	cmp	bl,dl
	jb	dm7b
	cmp	bl,dh
	jae	dm7b
	push	di
	lea	di,[si+bx]
	call	peek_b
	pop	di
	jc	dm7a
	cmp	al,' '
	jb	dm7a
	cmp	al,7Fh
	jb	dm7b
dm7a:	mov	al,'.'
dm7b:	call	put_char
	inc	bx
	cmp	bl,16
	jb	dm7
	call	newline
	mov	al,dh
	sub	al,dl
	cbw				; AX = bytes displayed
	add	di,ax			; (the offset wraps within the segment)
	add	si,16
	jnz	dm7c
	call	mem_carry		; (or carries into a linear address)
dm7c:	sub	cx,ax			; (a word may overshoot the count)
	jbe	dm7d
	jmp	dm6
dm7d:	cmp	[dump_base],0		; was this DS's buffer?
	jne	dm7e			; yes, so D continues where it was
	mov	[dump_off],di
	mov	ax,[mem_seg]
	mov	[dump_seg],ax
dm7e:	clc
	ret
ENDPROC	dump_memory

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_val
;
; Displays the first CX bytes of mem_val as a hex value.
;
; Inputs:
;	CX = size (1, 2, or 4), and mem_val (see mem_io)
;
; Outputs:
;	None
;
; Modifies:
;	AL, CX
;
; Called by:
;	cmd_e, dump_memory
;
DEFPROC	put_val
	push	bx
	mov	bx,cx
	mov	al,byte ptr mem_val[bx-1]
	pop	bx
	call	hex_byte
	loop	put_val
	ret
ENDPROC	put_val

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_hw
;
; Sets hardware breakpoint BX to the address at SI, and the length after it
; (1, 2, or 4 bytes; the default is 1, which is all that BE's can be), if
; CPU has debug registers for it (see CPU_DEBUG) and fewer than four others
; are set.  The registers hold linear addresses, which we work out now (see
; hw_lin and hw_arm); there's none for a physical address.  At ring 3,
; where we can't tell, DOS works it out instead (see r3_cpu), from the
; address as it was set.
;
; Inputs:
;	BX -> BP_TAB entry, DH = its last byte (BP_HW and the R/W bits)
;	SI -> address (the default segment is D's, or for BE, CS) and length
;
; Outputs:
;	Carry clear if successful, set if invalid
;
; Modifies:
;	AX, CX, DX, SI, DI, BP
;
; Called by:
;	cmd_b
;
DEFPROC	set_hw
	push	dx
	mov	ax,(CPU_DEBUG SHL 8) OR 6
	call	cpu_call		; are there debug registers?
	pop	dx
	jc	sw9			; no
	mov	di,offset bp_tab
	mov	al,4			; AL = the registers that are free
sw0:	add	di,BP_SIZE		; (the temporary one never has one)
	cmp	di,offset bp_end
	jae	sw0a
	cmp	di,bx			; the one we're setting?
	je	sw0			; yes
	test	byte ptr [di+5],BP_SET
	jz	sw0
	cmp	byte ptr [di+10],0	; a hardware breakpoint?
	je	sw0			; no
	dec	al			; yes, so it has one
	jnz	sw0
	stc				; (and that's all four)
	ret
sw0a:	mov	bp,[dump_seg]
	test	dh,03h			; BE (R/W = 00)?
	jnz	sw0b			; no
	call	ip_seg
	xchg	bp,ax			; yes, so the default segment is CS
sw0b:	push	dx
	call	parse_addr		; BP:AX = address (in mem_mode)
	pop	dx
	jc	sw9
	xchg	di,ax			; BP:DI = address
	mov	ax,1			; AX = length
	call	end_command		; is there one?
	jnc	sw1			; no
	push	dx
	call	parse_hex
	pop	dx
	jc	sw9
	call	end_command
	jc	sw9
;
; DR7's LEN bits are the length - 1 (which can't be 2), and the processor
; requires the address to be a multiple of the length.
;
sw1:	dec	ax
	cmp	ax,3			; is the length 1-4?
	ja	sw8			; no
	cmp	al,2			; 3?
	je	sw8			; yes
	test	di,ax			; is the address a multiple of it?
	jz	sw1a			; yes
sw8:	stc
sw9:	ret
sw7:	pop	dx
	jmp	sw8
sw1a:	test	dh,03h			; BE (R/W = 00)?
	jnz	sw1b			; no
	test	al,al			; is its length 1 (LEN must be 00)?
	jnz	sw8			; no
sw1b:	shl	al,1
	shl	al,1
	or	dh,al			; DH = BP_HW, and its LEN and R/W bits
	mov	al,[mem_mode]
	test	al,ADDR_PHYS		; a physical address?
	jnz	sw8			; yes
	mov	ah,BP_LIN		; (listed as one; see bl_mode)
	test	al,ADDR_LIN		; a linear address?
	jnz	sw2			; yes
	mov	ah,al
sw2:	push	dx
	push	ax
	call	hw_lin			; DX:CX = its linear address
	pop	ax
	jc	sw7			; (it has none)
	mov	[bx],di
	mov	[bx+2],bp
	mov	[bx+6],cx
	mov	[bx+8],dx
	or	ah,BP_SET		; (carry is clear)
	mov	[bx+5],ah
	pop	dx
	mov	[bx+10],dh		; (its last byte)
	ret
ENDPROC	set_hw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hw_lin
;
; Returns an address's linear address, which is what a debug register holds:
; a selector's base plus the offset, or a real-mode address's own, which is
; right in real mode and in a V86 machine that we're stopped in (see put_bp).
; Its hw_ip entry compares a hardware breakpoint's with CS:IP's, for arm.
;
; Inputs:
;	AL = mode, BP:DI = address, or BX -> BP_TAB entry (hw_ip)
;
; Outputs:
;	Carry clear if it has one: DX:CX = linear address, or ZF set if the
;	breakpoint is at CS:IP (hw_ip)
;
; Modifies:
;	AX, CX, DX, mem_seg and mem_mode, or only AX and those (hw_ip)
;
; Called by:
;	arm (via hw_ip), set_hw
;
DEFPROC	hw_lin
	mov	dx,bp
	mov	cx,di			; DX:CX = the address, if it's linear
	test	al,ADDR_LIN		; is it?
	jnz	hl9			; yes (and carry is clear)
	test	al,ADDR_SEL		; a selector's?
	jz	hl1			; no
	push	di
	mov	ax,bp
	sub	cx,cx
	call	sel_lin			; mem_seg:DI = its linear address
	mov	cx,di
	mov	dx,[mem_seg]
	pop	di
	ret
hl1:	cmp	al,[ip_mode]		; real mode, or stopped in a machine?
	stc
	jne	hl9			; no
	mov	ax,16
	mul	bp
	add	ax,di
	adc	dx,0			; (which clears carry)
	xchg	cx,ax			; DX:CX = segment * 16 + offset
hl9:	ret
	DEFLBL	hw_ip,near
	push	bp
	push	cx
	push	dx
	push	di
	mov	di,offset regs
	mov	di,[di+R_IP]
	call	ip_seg			; AX = CS, CL = its mode
	xchg	bp,ax
	xchg	ax,cx
	call	hw_lin			; DX:CX = CS:IP's linear address
	sbb	ax,ax			; does it have one?
	jnz	hl8			; no (and ZF is clear)
	cmp	cx,[bx+6]
	jne	hl8
	cmp	dx,[bx+8]
hl8:	pop	di
	pop	dx
	pop	cx
	pop	bp
	ret
ENDPROC	hw_lin

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hw_arm
;
; Loads the next debug register (DR0-DR3, in bp_tab's order, which is how
; list_bps matches DR6's bits to breakpoints) with a hardware breakpoint's
; linear address, and adds its bits to hw_dr7: its R/W and LEN bits, and its
; L and G bits (both, since a task switch clears L).  If CPU can't load the
; register (eg, at ring 3, the selector is no longer the program's; see
; r3_cpu), the breakpoint isn't enabled.
;
; Inputs:
;	BX -> BP_TAB entry
;
; Outputs:
;	hw_num and hw_dr7 updated, and the breakpoint is BP_ARMED if enabled
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	arm
;
DEFPROC	hw_arm
	push	dx
	mov	al,[hw_num]		; AL = debug register #
	inc	[hw_num]
	push	ax
	mov	ah,CPU_DEBUG
	mov	cx,[bx+6]
	mov	dx,[bx+8]		; DX:CX = its linear address
	mov	si,[bx]
	push	bx
	mov	bx,[bx+2]		; BX:SI = as it was set (see r3_cpu)
	call	cpu_call
	pop	bx
	pop	cx
	jc	hm9
	add	cl,cl			; CL = register # * 2
	mov	al,[bx+10]		; (its last byte)
	and	ax,0Fh			; AX = its LEN and R/W bits
	shl	ax,cl
	shl	ax,cl			; (4 bits per register, from bit 16)
	or	hw_dr7[2],ax
	mov	ax,3			; AX = its L and G bits
	shl	ax,cl			; (2 bits per register)
	or	[hw_dr7],ax
	or	byte ptr [bx+5],BP_ARMED
hm9:	pop	dx
	ret
ENDPROC	hw_arm

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hw_off
;
; Disables our hardware breakpoints, if arm enabled any, before the monitor
; touches any memory, and gets DR6 (which CPU clears) to see whether any
; stopped us: hw_hit is DR6's B0-B3 if they're ours, or 80h if any is set
; when we have none enabled, which is another debugger's breakpoint (eg,
; DEBUG's, run as a program, whose breakpoint the kernel reached).
;
; Inputs:
;	hw_dr7 (nonzero if ours are enabled)
;
; Outputs:
;	hw_hit updated, and hw_dr7 is zero
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	com_main, monitor
;
DEFPROC	hw_off
	mov	ax,(CPU_DEBUG SHL 8) OR 6
	mov	bl,80h
	sub	cx,cx
	cmp	[hw_dr7],cx		; are ours enabled?
	je	hf1			; no
	mov	[hw_dr7],cx
	cwd
	inc	ax			; yes, so DR7 = 0
	mov	bl,0Fh
hf1:	call	cpu_call		; AX = DR6
	jnc	hf2
	mov	al,0			; (there are no debug registers)
hf2:	and	al,0Fh			; any of B0-B3?
	jz	hf3			; no
	and	al,bl			; ours?
	jnz	hf3			; yes
	mov	al,bl			; no, another debugger's
hf3:	mov	[hw_hit],al
	ret
ENDPROC	hw_off

CODE	ends

	end
