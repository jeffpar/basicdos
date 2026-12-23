;
; BASIC-DOS Loadable Serial Debugger (Memory Map)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The DM command's display of the memory map (see dump_blocks), and LN,
; which names the memory that an address is in (see cmd_l).  It's resident,
; and it's separate because dbgdev.asm has no symbol space for it; the I and
; O commands are here because dbgcmd.asm has none for them.
;
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	uart.inc
	include	cpu.inc
	include	v86.inc

CODE	segment word public 'CODE'

	EXTNEAR	<cpu_call,fetch_word,hex_addr,hex_byte,hex_word,ip_mem>
	EXTNEAR	<lin_addr,newline,peek_b,put_char,put_string,space>
	EXTNEAR	<end_command,parse_addr,skip_space,sym_list,sym_put>
	EXTNEAR	<chk_386,get_size,hex_eax,parse_h32,parse_hex>
	EXTBYTE	<cpu_mode,ln_find,mem_mode,mute>
	EXTWORD	<dos_seg,ln_addr,mem_seg>

	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_l
;
; LN [address] ("list near") displays an address (CS:IP by default), its
; linear address, the name of the memory it's in, as DM would show it, and
; the nearest symbol at or below it, if its program's symbols are loaded (see
; sym_put); LM [map] lists the symbol files that are, or the symbols of the
; one with that map's name (see sym_list).
;
; Inputs:
;	SI -> command text after L
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	Any
;
; Called by:
;	CMD_LN, com_l
;
DEFPROC	cmd_l
	lodsb
	cmp	al,'M'			; LM?
	jne	cl0			; no
	call	skip_space
	mov	di,si			; DI -> a map's name, if any
clm:	lodsb
	cmp	al,' '			; the end of the name?
	ja	clm			; no
	dec	si
	mov	dx,si
	sub	dx,di			; DL = its length (0 if none)
	call	end_command
	jc	cl9
	jmp	sym_list
cl0:	cmp	al,'N'
	jne	cl8
	call	ip_mem			; mem_seg:DI = CS:IP (the default)
	call	end_command
	jnc	cl1			; no address
	mov	bp,[mem_seg]
	call	parse_addr		; BP:AX = address
	jc	cl9
	mov	[mem_seg],bp
	xchg	di,ax
	call	end_command
	jc	cl9			; there's more
cl1:	mov	bx,[mem_seg]
	mov	al,[mem_mode]
	call	lin_addr		; DX:CX = linear address
	jc	cl9
	call	hex_addr		; (with its mode's prefix)
	mov	ax,cx
	call	hex_addr6
	push	di
	call	put_name
	call	space
	pop	di
	mov	ax,-1			; (the nearest symbol, however far)
	call	sym_put
	call	newline
	clc
	ret
cl8:	stc
cl9:	ret
ENDPROC	cmd_l

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_i
;
; I port reads a byte from an I/O port and displays it, IW port reads a
; word, and ID port (on an 80386) a dword.
;
; Inputs:
;	SI -> command text after I
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	CMD_TABLE
;
DEFPROC	cmd_i
	call	io_port			; DX = port, BX = size
	jc	ci9
	call	end_command
	jc	ci9
	cmp	bl,2
	je	ci1			; a word
	jb	ci0			; a byte
	db	66h
	in	ax,dx			; IN EAX,DX
	call	hex_eax
	jmp	short ci2
ci0:	in	al,dx
	call	hex_byte
	jmp	short ci2
ci1:	in	ax,dx
	call	hex_word
ci2:	call	newline
	clc
ci9:	ret
ENDPROC	cmd_i

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_o
;
; O port value writes a byte to an I/O port, OW port value writes a word,
; and OD port value (on an 80386) a dword.
;
; Inputs:
;	SI -> command text after O
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	CMD_TABLE
;
DEFPROC	cmd_o
	call	io_port			; DX = port, BX = size
	jc	co9
	push	dx
	cmp	bl,4			; a dword?
	je	co0			; yes
	call	parse_hex		; AX = value
	jmp	short co1
co0:	call	parse_h32		; DX:AX = value
co1:	pop	cx
	jc	co9
	call	end_command
	jc	co9
	xchg	cx,dx			; DX = port, CX = bits 16-31
	cmp	bl,2
	je	co3			; a word (and carry is clear)
	jb	co2			; a byte
	push	cx
	push	ax
	db	66h
	pop	ax			; POP EAX
	db	66h			; OUT DX,EAX
co3:	out	dx,ax
	ret
;
; O writes a byte, so a larger value is invalid.
;
co2:	cmp	ah,1
	cmc
	jc	co9
	out	dx,al
co9:	ret
ENDPROC	cmd_o

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; io_port
;
; Parses the B, W, or D (if any) and the port that follow I or O (see
; get_size).
;
; Inputs:
;	SI -> command text after I or O
;
; Outputs:
;	If carry clear, DX = port, BX = size, and SI -> next character
;	If carry set, there's no port, or it's a dword without an 80386
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	cmd_i, cmd_o
;
DEFPROC	io_port
	call	get_size		; BX = size
	cmp	bl,4			; a dword?
	jne	ip1			; no
	call	chk_386			; an 80386?
	jc	ip9			; no
ip1:	call	parse_hex		; AX = port
	xchg	dx,ax
ip9:	ret
ENDPROC	io_port

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dump_blocks
;
; DM displays memory in address order, as CPU describes it (see CPU_QUERY):
; each block's address, length, owner, and name (or type), after any memory
; below the first block (see ma_low), with each of the system's blocks shown
; as the drivers in it (see ma_drvs).  If CPU describes no blocks, DM is
; invalid.  At ring 3, where we can't call CPU, r3_cpu gets the blocks from
; DOS and reads the driver chain itself (see r3_base).  Its ma_walk entry
; walks the blocks without checking the command (see put_name).
;
; Inputs:
;	SI -> command text after DM
;
; Outputs:
;	Carry set if invalid (or there are no blocks)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	dump_memory, put_name (via ma_walk)
;
DEFPROC	dump_blocks
	call	end_command
	jnc	ma_walk
	ret
	DEFLBL	ma_walk,near		; (see put_name)
	sub	sp,size PMB
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> PMB buffer
	sub	bx,bx			; BX = PMB #
ma1:	mov	ah,CPU_QUERY
	call	cpu_call
	jc	ma9			; no more blocks
	test	bx,bx			; the first block?
	jnz	ma2			; no
	mov	si,offset MA_HDR
	call	put_string
	call	ma_low
ma2:	call	ma_sys			; a block of the system's?
	jnc	ma6			; yes (and it's displayed)
	mov	ax,es:[di].PMB_ADDR.LW
	mov	dl,byte ptr es:[di].PMB_ADDR.HW
	call	hex_addr6
	mov	ax,es:[di].PMB_LEN.LW
	mov	dl,byte ptr es:[di].PMB_LEN.HW
	call	hex_addr6
	mov	ax,es:[di].PMB_OWNER
	lea	si,[di].PMB_NAME
	cmp	byte ptr es:[si],0	; named?
	jne	ma5			; yes
	mov	dl,es:[di].PMB_TYPE
	cmp	dl,PMBTYPE_USED		; allocated?
	jne	ma3			; no (eg, free)
	mov	dl,al			; DL = owner (eg, the system)
	cmp	ax,MCBOWNER_SYSTEM	; owned by a process (or driver)?
	jbe	ma3			; no
	mov	dl,es:[di].PMB_MCBTYPE	; yes, so DL is its type, if any
	test	dl,dl
	jnz	ma3
	dec	dx			; (no type, so MA_DATA)
ma3:	call	ma_type
	jmp	short ma6
ma5:	call	ma_name
ma6:	inc	bx
	jmp	ma1
ma9:	add	sp,size PMB
	cmp	bx,1			; were there any blocks (carry if not)?
	ret
ENDPROC	dump_blocks

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_low
;
; The 8086 CPU's blocks start after its own code (and the first block's MCB),
; so if the first block doesn't start at zero, ma_low displays the memory below
; it (up to that MCB) as the system's (see ma_drvs).
;
; Inputs:
;	ES:DI -> PMB (of the first block)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dump_blocks
;
DEFPROC	ma_low
	mov	cx,es:[di].PMB_ADDR.LW
	jcxz	ml9			; the first block starts at zero
	sub	cx,size MCB
	sub	ax,ax
	cwd				; DX:AX = zero
	mov	si,dx			; SI:CX = end
	jmp	short ma_drvs
ml9:	ret
ENDPROC	ma_low

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_sys
;
; Displays a block if it's the system's (and has no name), as the drivers in
; it (see ma_drvs), and otherwise returns carry set (after checking the block
; for put_name; see ln_span).
;
; Inputs:
;	ES:DI -> PMB
;
; Outputs:
;	Carry clear if the block was displayed
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dump_blocks
;
DEFPROC	ma_sys
	mov	ax,es:[di].PMB_ADDR.LW
	mov	dx,es:[di].PMB_ADDR.HW	; DX:AX = address
	mov	cx,es:[di].PMB_LEN.LW
	mov	si,es:[di].PMB_LEN.HW
	add	cx,ax
	adc	si,dx			; SI:CX = end
	cmp	es:[di].PMB_TYPE,PMBTYPE_USED
	jne	ms8
	cmp	es:[di].PMB_OWNER,MCBOWNER_SYSTEM
	jne	ms8
	cmp	byte ptr es:[di].PMB_NAME,0
	je	ma_drvs
ms8:	call	ln_span
	stc
	ret
ENDPROC	ma_sys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_drvs
;
; Displays memory of the system's as a row for each driver in it, from the
; driver chain (which devinit keeps in memory order), with any other memory
; as SYS (or DOS, for the memory DOS is in).  A driver ends where the next
; one begins (or at the end of the memory); the chain's links are segments in
; real mode and selectors in protected mode, so we read them through CPU
; (see mem_io and lin_addr).
;
; Inputs:
;	DX:AX = address, SI:CX = end
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	ma_low, ma_sys
;
DEFPROC	ma_drvs
	LOCVAR	mrCur,dword
	LOCVAR	mrEnd,dword
	LOCVAR	mrNext,dword
	ENTER
	push	bx
	push	di
	mov	[mrCur].LW,ax
	mov	[mrCur].HW,dx
	mov	[mrEnd].LW,cx
	mov	[mrEnd].HW,si
	mov	al,[cpu_mode]
	and	al,ADDR_SEL
	mov	[mem_mode],al		; links are selectors in protected mode
	mov	[mem_seg],BIOS
	mov	di,offset DD_LIST	; mem_seg:DI -> head of the chain
md1:	call	fetch_word
	xchg	cx,ax			; CX = offset of the next driver
	call	fetch_word		; AX = its segment (or selector)
	cmp	cx,-1			; end of the chain?
	jne	md2			; no
md8:	mov	cx,[mrEnd].LW
	mov	dx,[mrEnd].HW
	call	md_sys			; display any memory that's left
	pop	di
	pop	bx
	clc
	LEAVE
	ret
md2:	mov	[mem_seg],ax
	mov	di,cx			; mem_seg:DI -> driver
	call	md_addr			; DX:CX = its address
	jc	md8
	mov	ax,cx
	sub	ax,[mrCur].LW
	mov	ax,dx
	sbb	ax,[mrCur].HW
	jb	md1			; it's before the rest of the memory
	mov	ax,cx
	sub	ax,[mrEnd].LW
	mov	ax,dx
	sbb	ax,[mrEnd].HW
	jnb	md1			; it's after the memory
	call	md_sys			; display any memory before it
	push	di
	call	fetch_word
	xchg	cx,ax			; CX = offset of the next driver
	call	fetch_word		; AX = its segment (or selector)
	mov	di,cx
	inc	cx			; end of the chain?
	jz	md5			; yes
	push	[mem_seg]
	mov	[mem_seg],ax
	call	md_addr			; DX:CX = next driver's address
	pop	[mem_seg]
	jc	md5
	mov	ax,[mrEnd].LW
	sub	ax,cx
	mov	ax,[mrEnd].HW
	sbb	ax,dx
	jb	md5			; it's after the memory
	mov	ax,[mrCur].LW
	sub	ax,cx
	mov	ax,[mrCur].HW
	sbb	ax,dx
	jb	md6			; it's after this driver
md5:	mov	cx,[mrEnd].LW
	mov	dx,[mrEnd].HW
md6:	pop	di
	call	md_span			; AX = owner
	call	hex_word
	call	space
	add	di,DDH_NAME		; mem_seg:DI -> driver's name
	mov	cx,size DDH_NAME
	call	ln_on
md7:	call	peek_b
	call	put_char
	inc	di
	loop	md7
	call	ln_off
	call	newline
	sub	di,DDH_NAME + size DDH_NAME
	jmp	md1
ENDPROC	ma_drvs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; md_addr
;
; For ma_drvs: returns the address of the driver at mem_seg:DI (see
; lin_addr).
;
; Inputs:
;	mem_seg:DI -> driver (in mem_mode)
;
; Outputs:
;	Carry clear if valid: DX:CX = its address
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	ma_drvs
;
DEFPROC	md_addr
	mov	bx,[mem_seg]
	mov	al,[mem_mode]
	jmp	lin_addr
ENDPROC	md_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; md_sys
;
; For ma_drvs (whose frame it uses): displays the memory from mrCur to DX:CX,
; if any, as SYS (or DOS, if DOS's segment is in it), and advances mrCur.
;
; Inputs:
;	BP -> ma_drvs's frame, DX:CX = end
;
; Outputs:
;	mrCur = DX:CX
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	ma_drvs
;
DEFPROC	md_sys
	cmp	cx,[mrCur].LW
	jne	ds1
	cmp	dx,[mrCur].HW
	je	ds9
ds1:	mov	[mrNext].LW,cx
	mov	[mrNext].HW,dx
	push	di
	mov	bx,[dos_seg]
	sub	di,di
	mov	al,[cpu_mode]
	call	lin_addr		; DX:CX = DOS's address
	pop	di
	mov	bl,MCBOWNER_SYSTEM	; BL = SYS
	jc	ds2
	mov	ax,cx
	sub	ax,[mrCur].LW
	mov	ax,dx
	sbb	ax,[mrCur].HW
	jb	ds2			; DOS is before this memory
	sub	cx,[mrNext].LW
	sbb	dx,[mrNext].HW
	jnb	ds2			; or after it
	mov	bl,MA_DOS
ds2:	mov	cx,[mrNext].LW
	mov	dx,[mrNext].HW
	call	md_span
	mov	dl,bl
	jmp	ma_type
ds9:	ret
ENDPROC	md_sys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; md_span
;
; For ma_drvs (whose frame it uses): displays the address and length of the
; memory from mrCur to DX:CX, advances mrCur to DX:CX, and returns the owner
; (the system) in AX (after checking the memory for put_name; see ln_span).
;
; Inputs:
;	BP -> ma_drvs's frame, DX:CX = end
;
; Outputs:
;	AX = MCBOWNER_SYSTEM, and mrCur = DX:CX
;
; Modifies:
;	AX, SI
;
; Called by:
;	ma_drvs, md_sys
;
DEFPROC	md_span
	mov	ax,[mrCur].LW
	push	dx
	mov	si,dx
	mov	dx,[mrCur].HW		; DX:AX = address, SI:CX = end
	call	ln_span
	call	hex_addr6		; the address
	pop	dx
	mov	ax,cx
	sub	ax,[mrCur].LW
	push	dx
	sbb	dx,[mrCur].HW
	call	hex_addr6		; and the length
	pop	dx
	mov	[mrCur].LW,cx
	mov	[mrCur].HW,dx
	mov	ax,MCBOWNER_SYSTEM
	ret
ENDPROC	md_span

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hex_addr6
;
; Displays DL:AX as 6 hex digits (an address or length), and a space.
;
; Inputs:
;	DL:AX = value
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	cmd_l, dump_blocks, md_span
;
DEFPROC	hex_addr6
	push	ax
	mov	al,dl
	call	hex_byte
	pop	ax
	call	hex_word
	jmp	space
ENDPROC	hex_addr6

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_type
;
; Displays the owner in AX, and then falls into put_type to display the name
; of block type DL and a newline.
;
; Inputs:
;	AX = owner, DL = block type
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	dump_blocks, md_sys
;
DEFPROC	ma_type
	call	hex_word
	call	space
ENDPROC	ma_type				; fall into put_type

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_type
;
; Displays the name of block type DL (from MA_TYPES), and a newline; for an
; unknown type, it displays only the newline.
;
; Inputs:
;	DL = block type
;
; Outputs:
;	None
;
; Modifies:
;	AL, CX, SI
;
; Called by:
;	ma_type (falls into it)
;
DEFPROC	put_type
	call	ln_on
	push	es
	push	cs
	pop	es
	mov	si,offset MA_TYPES
pt1:	lodsb
	cmp	al,dl			; matching type?
	je	pt2			; yes
	add	si,4
	cmp	si,offset MA_END
	jb	pt1
	jmp	short pt3		; no name or type
pt2:	mov	al,'<'
	call	put_char
	mov	cx,4
	call	put_n
	mov	al,'>'
	call	put_char
pt3:	pop	es
	call	ln_off
	jmp	newline
ENDPROC	put_type

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ma_name
;
; Displays the owner in AX, and then the 8-character name at ES:SI, and a
; newline.
;
; Inputs:
;	AX = owner, ES:SI -> name
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	dump_blocks
;
DEFPROC	ma_name
	call	hex_word
	call	space
	call	ln_on
	mov	cx,8
	call	put_n
	call	ln_off
	jmp	newline
ENDPROC	ma_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_name
;
; Displays the name of the memory at linear address DX:CX, as DM would show
; it (or nothing, if no block has it), by walking the blocks as DM does, with
; the output muted except for that name (see ln_span, ln_on, and ln_off).
;
; Inputs:
;	DX:CX = linear address
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	cmd_l
;
DEFPROC	put_name
	push	bx
	push	si
	push	di
	push	bp
	push	es
	push	[mem_seg]
	mov	al,[mem_mode]
	push	ax
	mov	[ln_addr].LW,cx
	mov	[ln_addr].HW,dx
	mov	[ln_find],1
	inc	[mute]
	call	ma_walk
	dec	[mute]
	mov	[ln_find],0
	pop	ax
	mov	[mem_mode],al
	pop	[mem_seg]
	pop	es
	pop	bp
	pop	di
	pop	si
	pop	bx
	ret
ENDPROC	put_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_span
;
; While put_name looks for ln_addr, ln_span marks the memory from DX:AX up to
; SI:CX as the memory to name, if it contains that address (see ln_on).
;
; Inputs:
;	DX:AX = start, SI:CX = end
;
; Outputs:
;	ln_find = 2 if it's the memory to name
;
; Modifies:
;	None
;
; Called by:
;	ma_sys, md_span
;
DEFPROC	ln_span
	cmp	[ln_find],1		; looking?
	jne	lsp9			; no
	push	bx
	mov	bx,[ln_addr].LW
	sub	bx,ax
	mov	bx,[ln_addr].HW
	sbb	bx,dx			; is the address below the start?
	jb	lsp8			; yes
	mov	bx,[ln_addr].LW
	sub	bx,cx
	mov	bx,[ln_addr].HW
	sbb	bx,si			; is it below the end?
	jnb	lsp8			; no
	inc	[ln_find]		; yes, so name this memory
lsp8:	pop	bx
lsp9:	ret
ENDPROC	ln_span

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_on
;
; Unmutes the output for the name of the memory that ln_span marked (if this
; is that memory).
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
;	ma_drvs, ma_name, put_type
;
DEFPROC	ln_on
	cmp	[ln_find],2		; naming this memory?
	jne	lo9			; no
	dec	[mute]
lo9:	ret
ENDPROC	ln_on

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_off
;
; Mutes the output again after ln_on (if this memory was named), which also
; ends put_name's search.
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
;	ma_drvs, ma_name, put_type
;
DEFPROC	ln_off
	cmp	[ln_find],2		; was this memory named?
	jne	lf9			; no
	inc	[mute]
	dec	[ln_find]		; (and we're done)
lf9:	ret
ENDPROC	ln_off

	DEFLBL	MA_HDR,byte
	db	"Addr   Length Own  Name",13,10,0
;
; Memory block types (as owner, PMB_TYPE, or PMB_MCBTYPE), each followed by a
; 4-character name (zero-padded).  MA_DATA and MA_DOS are pseudo-types, for
; a program's memory with no type and for the memory DOS is in (see md_sys).
;
MA_DATA	equ	MCBTYPE_NONE-1
MA_DOS	equ	MCBTYPE_NONE-2

	DEFLBL	MA_TYPES,byte
	db	MCBOWNER_NONE,"FREE",MCBOWNER_SYSTEM,"SYS",0
	db	PMBTYPE_SYS,"CPU",0,PMBTYPE_RSVD,"RSVD"
	db	MCBTYPE_ABLK,"ARR",0,MCBTYPE_CBLK,"CODE"
	db	MCBTYPE_EBLK,"ENV",0,MA_DATA,"DATA",MA_DOS,"DOS",0
	db	MCBTYPE_FBLK,"FUNC",MCBTYPE_SBLK,"STR",0
	db	MCBTYPE_TBLK,"TEXT",MCBTYPE_VBLK,"VAR",0
	DEFLBL	MA_END,byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_n
;
; Displays up to CX characters (stopping at a null).
;
; Inputs:
;	ES:SI -> characters to display, up to CX (or a null)
;
; Outputs:
;	None
;
; Modifies:
;	AL, CX, SI
;
; Called by:
;	list_sess, ma_name, put_type
;
DEFPROC	put_n
pn1:	lods	byte ptr es:[si]
	test	al,al
	jz	pn9
	call	put_char
	loop	pn1
pn9:	ret
ENDPROC	put_n

CODE	ends

	end
