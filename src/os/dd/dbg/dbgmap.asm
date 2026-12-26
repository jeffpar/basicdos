;
; BASIC-DOS Loadable Serial Debugger (Memory Map)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The DM command's display of the memory map (see dump_blocks), LN, which
; names the memory that an address is in (see cmd_l), and K, which does the
; same for the return addresses on the stack (see cmd_k).  It's resident,
; and it's separate because dbgdev.asm has no symbol space for it; the I and
; O commands are here because dbgcmd.asm has none for them.
;
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	uart.inc
	include	cpu.inc
	include	v86.inc

CODE	segment word public 'CODE'

	EXTNEAR	<cpu_call,fetch_word,hex_addr,hex_byte,hex_word,ip_mem>
	EXTNEAR	<lin_addr,newline,pad,peek_b,put_char,put_string,space>
	EXTNEAR	<end_command,parse_addr,skip_space,sym_list,sym_put>
	EXTNEAR	<chk_386,get_size,hex_eax,parse_h32,parse_hex>
	EXTNEAR	<mem_io>
	EXTBYTE	<col,cpu_mode,ln_find,mem_mode,mute>
	EXTWORD	<dos_seg,ln_addr,mem_seg,mem_val,regs>
	EXTABS	<R_SP,R_SS>
	public	ll1,ll2			; (patched by dbginit.asm)

	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING

;
; K's data is here, ahead of the code that uses it, because MASM 4.00 has to
; know each variable's size on its first pass.
;
K_LINES		equ	20	; the addresses that K displays by default
K_MAXGAP	equ	512	; the most stack K reads with no address
	DEFWORD	k_cnt,0			; the addresses left for K to display
	DEFLONG	ln_end,0		; the end of the memory ln_span marked
	DEFWORD	k_sp,0			; K's place on the stack (see cmd_k),
	DEFWORD	k_ss,0			; its segment (or its bits 16-31),
	DEFWORD	k_cs,0			; the segment of the last address,
	DEFWORD	k_left,0		; the bytes of stack left to read,
	DEFWORD	k_gap,0			; the bytes since the last address,
	DEFBYTE	k_mode,0		; the mode of its addresses,
	DEFBYTE	k_buf,0,10		; and what precedes one (see k_chk)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_l
;
; LN [address] ("list near") displays an address (CS:IP by default), its
; linear address, the name of the memory it's in, as DM would show it, and
; the nearest symbol at or below it, if its program's symbols are loaded (see
; ln_line); LM [map] lists the symbol files that are, or the symbols of the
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
cl8:	stc
cl9:	ret
cl0:	cmp	al,'N'
	jne	cl8
	call	ip_mem			; mem_seg:DI = CS:IP (the default)
	call	end_command
	jnc	ln_line			; no address
	mov	bp,[mem_seg]
	call	parse_addr		; BP:AX = address
	jc	cl9
	mov	[mem_seg],bp
	xchg	di,ax
	call	end_command
	jc	cl9			; there's more
ENDPROC	cmd_l				; fall into ln_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_line
;
; Displays an address, its linear address, the name of the memory it's in,
; as DM would show it (see put_name), padded so that every line's symbol is
; in the same column (see ln_off), and the nearest symbol at or below it (see
; sym_put), and ends the line.  Program mode at ring 3, where we have no
; linear addresses (see r3_cpu), makes ll1 a JMP to ll2, so that the address
; and the symbol are all that it displays.
;
; Inputs:
;	mem_seg:DI (in mem_mode) = address
;
; Outputs:
;	Carry set if the address isn't valid (and nothing was displayed)
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	cmd_l (falls into it), k_hit
;
DEFPROC	ln_line
	mov	bx,[mem_seg]
	mov	al,[mem_mode]
	call	lin_addr		; DX:CX = linear address
	jc	ll9
	call	hex_addr		; (with its mode's prefix)
ll1:	mov	ax,cx			; (com_main changes this)
	call	hex_addr6
	push	di
	call	put_name
	pop	di
ll2:	mov	ax,-1			; (the nearest symbol, however far)
	call	sym_put
	call	newline
	clc
ll9:	ret
ENDPROC	ln_line

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmd_k
;
; K [count] ("stack trace") displays CS:IP as LN does (see ln_line), and
; then, the same way, each return address that it finds on the stack, until
; it has displayed count addresses (K_LINES by default), reading up from
; SS:SP (or in a flat machine, from ESP, where each entry is a dword and a
; return address is a linear address).  An entry is a return address only if
; a CALL or an INT ends at it (see k_chk): a far one (the entry and the next,
; as offset and segment) if a far CALL or an INT does, and otherwise a near
; one, in the segment of the address before it, if a near CALL does.  So
; data that happens to pass is displayed as well, and an address that no
; CALL or INT precedes (eg, a hardware interrupt's) isn't.
;
; An INT's address is followed by its FLAGS.  In protected mode, a far
; address in another ring's code is one that a gate switched stacks for, so
; the SP and SS that follow it (and the FLAGS, after an INT) are where that
; code's stack continues (eg, from a function of the system's to the ring 3
; program that called it), and we continue there.  A gate is only ever called
; from an outer ring, so an address in an inner ring's code, or one that no
; stack of its ring's follows (see k_ring), is just data; that also means that
; we can't switch stacks more than 3 times.
;
; The trace also ends where the stack does (see k_stack), where it can't be
; read (eg, at its selector's limit), or after K_MAXGAP bytes with no return
; address.
;
; Inputs:
;	SI -> command text after K
;
; Outputs:
;	Carry set if invalid
;
; Modifies:
;	Any
;
; Called by:
;	CMD_TABLE
;
DEFPROC	cmd_k
	mov	ax,K_LINES
	call	end_command
	jnc	ck0			; no count
	call	parse_hex		; AX = count
	jc	ck0a
	call	end_command
	jnc	ck0
ck0a:	ret
ck0:	mov	[k_cnt],ax
	call	ip_mem			; mem_seg:DI = CS:IP
	mov	bp,di
	mov	ax,[mem_seg]
	mov	[k_cs],ax
	mov	al,[mem_mode]
	mov	[k_mode],al
	sub	ax,ax
	call	k_hit			; display it (and zero k_gap)
	jbe	ck0a			; (it's invalid, or the only one)
	mov	si,offset regs
	mov	bx,[si+R_SS]
	test	[k_mode],ADDR_LIN	; in a flat machine?
	jz	ck1			; no
	mov	bx,[si+VR_ESP+2-VR_DSSEL]	; yes (bits 16-31 of ESP)
ck1:	mov	ax,[si+R_SP]
	call	k_stack
ck2:	mov	cx,2			; CX = the size of a stack entry
	test	[k_mode],ADDR_LIN
	jz	ck2a
	mov	cl,4
ck2a:	cmp	[k_left],cx		; is there another entry?
	jb	ck9			; no
	cmp	[k_gap],K_MAXGAP	; or too much stack with no address?
	jae	ck9			; yes
	sub	bx,bx
	call	k_rd			; AX = the entry
	jc	ck9			; (the stack can't be read)
	xchg	bp,ax			; BP = offset
	cmp	cl,4			; a flat machine's (always near)?
	je	ck5			; yes
	cmp	[k_left],4		; is there a segment after it?
	jb	ck5			; no
	mov	bl,2
	call	k_rd			; AX = segment
	jc	ck5
	xchg	bx,ax			; BX:BP = a far address?
	mov	dh,18h			; (FF /3 is a far CALL)
	call	k_chk
	jc	ck5			; no
	cbw
	add	al,4			; AX = 4 (after a CALL) or 6 (an INT)
	cmp	al,6
	jne	ck3
;
; An INT also pushed FLAGS, whose bits 1, 3, and 5 are always 1, 0, and 0.
;
	cmp	[k_left],ax
	jb	ck5
	push	bx
	mov	bx,4
	mov	cx,2
	call	k_rd			; AX = FLAGS
	pop	bx
	jc	ck5
	and	al,2Ah
	cmp	al,02h			; could it be FLAGS?
	jne	ck5			; no
	mov	ax,6
ck3:	mov	dx,bx
	xor	dx,[k_cs]		; DL = the RPL bits that differ
	test	[k_mode],ADDR_SEL	; protected mode?
	jz	ck3a			; no
	test	dl,3			; is the address in another ring?
	jz	ck3a			; no
	call	k_ring			; DX:AX = its stack
	jc	ck5			; (it has none, so it's not an address)
	mov	[k_cs],bx
	push	ax
	push	dx
	sub	ax,ax
	call	k_hit
	pop	bx
	pop	ax
	jz	ck9			; (that's the last one)
	call	k_stack			; continue on that stack
	jmp	short ck4
ck9:	clc
	ret
ck3a:	mov	[k_cs],bx
	call	k_hit
	jz	ck9			; (that's the last one)
ck4:	jmp	ck2
ck5:	mov	bx,[k_cs]
	mov	ax,2
	test	[k_mode],ADDR_LIN
	jz	ck5a
	mov	bx,[mem_val+2]		; (bits 16-31 of a flat machine's)
	mov	al,4
ck5a:	push	ax
	mov	dh,10h			; (FF /2 is a near CALL)
	call	k_chk			; is BX:BP a near address?
	pop	ax			; AX = the entry's size
	jc	ck6			; no
	mov	[k_cs],bx
	call	k_hit
	jnz	ck4
	ret				; (that's the last one)
ck6:	add	[k_gap],ax
	call	k_adv
	jmp	ck2
ENDPROC	cmd_k

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; k_ring
;
; For cmd_k, finds the stack that a gate switched from: the SP and SS that
; follow a return address in another ring's code, or that follow the FLAGS
; after it, which a gate's function may have added (see VKD's gfx_gate).  It
; has to be an outer ring, and SS has to be writable data with the same RPL
; (so an SP isn't mistaken for one, since a ring 3 selector is odd).
;
; Inputs:
;	BX = the address's selector, AX = its offset from k_sp to SP (4, or 6
;	if there are FLAGS)
;
; Outputs:
;	Carry clear if successful: DX:AX = stack
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	cmd_k
;
DEFPROC	k_ring
	push	bx
	mov	dx,bx
	and	dl,3
	mov	cl,byte ptr [k_cs]
	and	cl,3
	cmp	dl,cl			; is it an outer ring?
	jb	kr9			; no
	xchg	bx,ax			; BX = offset (and DL = its RPL)
kr1:	mov	cx,2
	add	bx,cx
	call	k_rd			; AX = SS
	jc	kr9			; (the stack can't be read)
	push	bx
	push	dx
	xchg	bx,ax			; BX = SS
	xor	dl,bl
	test	dl,3			; does it have the same RPL?
	jnz	kr2			; no
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL OR ADDR_RIGHTS
	call	cpu_call		; AL = its access rights
	jnc	kr1a
	mov	al,0			; (it's not a valid selector)
kr1a:	and	al,1Ah
	cmp	al,12h			; is it writable data?
kr2:	mov	ax,bx			; AX = SS
	pop	dx
	pop	bx			; BX = its offset
	jz	kr3			; yes
	cmp	bx,8			; did we try the words after FLAGS?
	jb	kr1			; no
	stc
	jmp	short kr9
kr3:	push	ax
	mov	cx,2
	sub	bx,cx
	call	k_rd			; AX = SP
	pop	dx			; DX = SS
kr9:	pop	bx
	ret
ENDPROC	k_ring

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; k_stack
;
; Sets the stack that cmd_k reads, and how much of it there can be: no more
; than 64K (which is all of a flat machine's that we'll read), or up to the
; end of its segment, or in real mode, up to the end of the memory that it's
; in, as DM divides it (see put_name and ln_span), since that's where a
; program's stack usually begins (in protected mode, the stack selector's
; limit is there, and stops k_rd).
;
; Inputs:
;	BX:AX = stack address (in k_mode)
;
; Outputs:
;	k_ss, k_sp, and k_left set
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	cmd_k
;
DEFPROC	k_stack
	mov	[k_sp],ax
	mov	[k_ss],bx
	xchg	di,ax			; BX:DI = the stack
	mov	si,-1			; SI = the most to read
	mov	[ln_end].LW,si
	mov	[ln_end].HW,si
	mov	al,[k_mode]
	test	al,ADDR_LIN		; a flat machine's stack?
	jnz	ks9			; yes
	mov	si,di
	neg	si			; SI = bytes to the end of its segment
	test	al,al			; a real-mode stack?
	jnz	ks9			; no
	call	lin_addr		; DX:CX = its address
	push	cx
	push	dx
	inc	[mute]			; (so that put_name displays nothing)
	call	put_name		; ln_end = the end of its memory
	dec	[mute]
	pop	dx
	pop	cx
	mov	ax,[ln_end].LW
	sub	ax,cx
	mov	cx,[ln_end].HW
	sbb	cx,dx			; CX:AX = bytes to the end of that
	jnz	ks9
	cmp	ax,si			; fewer than to the segment's end?
	jae	ks9			; no
	xchg	si,ax
ks9:	mov	[k_left],si
	ret
ENDPROC	k_stack

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; k_rd
;
; Reads an entry of the stack that cmd_k is tracing (see mem_io).
;
; Inputs:
;	BX = its offset from k_sp, CX = its size (2 or 4)
;
; Outputs:
;	Carry clear if successful: AX = mem_val
;
; Modifies:
;	AX, DI
;
; Called by:
;	cmd_k, k_ring
;
DEFPROC	k_rd
	mov	al,[k_mode]
	mov	[mem_mode],al
	mov	ax,[k_ss]
	mov	[mem_seg],ax
	mov	di,[k_sp]
	add	di,bx
	mov	ah,cl
	mov	al,0
	jmp	mem_io
ENDPROC	k_rd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; k_hit
;
; For cmd_k: advances past a return address, displays it (see ln_line), and
; counts it.  Its k_adv entry only advances.
;
; Inputs:
;	AX = bytes to advance, k_cs:BP = the address (k_hit only)
;
; Outputs:
;	k_sp, k_ss, k_left (and k_gap and k_cnt) updated; k_hit only: carry
;	set if the address isn't valid, and ZF set if it's the last to display
;
; Modifies:
;	AX, BX, CX, DX, DI (k_adv: none)
;
; Called by:
;	cmd_k
;
DEFPROC	k_hit
	mov	[k_gap],0
	call	k_adv
	mov	ax,[k_cs]
	mov	[mem_seg],ax
	mov	al,[k_mode]
	mov	[mem_mode],al
	mov	di,bp
	call	ln_line
	dec	[k_cnt]			; (DEC leaves carry as it was)
	ret
	DEFLBL	k_adv,near
	add	[k_sp],ax
	adc	[k_ss],0		; (only a flat machine's ESP carries)
	sub	[k_left],ax
	ret
ENDPROC	k_hit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; k_chk
;
; Checks whether the instruction that ends at an address is a CALL or an INT
; of the kind that would have pushed it, from the (up to) 8 bytes before it:
; for a near address, CALL rel16 (or rel32, in a flat machine's 32-bit code)
; or FF /2 (CALL r/m), and for a far one, CALL seg:off, INT n, or FF /3 (CALL
; far [m]).  A far CALL's operand isn't checked (the function may be another
; that it jumped to), and neither is an INT's.
;
; A far address's selector has to be a code segment's, if we can tell (at
; ring 3, CPU_SEGINFO can't).
;
; Inputs:
;	BX:BP = address (in k_mode), DH = 10h (near) or 18h (far)
;
; Outputs:
;	Carry clear if it is: AL = 2 if it's an INT, 0 otherwise
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	cmd_k
;
DEFPROC	k_chk
	push	bx
	push	dx
	cmp	dh,18h			; a far address?
	jne	kc0			; no
	test	[k_mode],ADDR_SEL	; protected mode?
	jz	kc0			; no
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL OR ADDR_RIGHTS
	call	cpu_call		; AL = the selector's access rights
	jc	kc0			; (unknown, or k_buf's read will fail)
	and	al,18h
	cmp	al,18h			; is it code?
	jne	kc3			; no (and carry is set)
kc0:	push	ds
	pop	es
	mov	di,offset k_buf
	sub	ax,ax
	mov	cx,4
	rep	stosw			; DI -> the end of the 8 bytes
	mov	cl,8
	mov	si,bp
	sub	si,cx			; BX:SI -> the 8 bytes before it
	jnb	kc2
	test	[k_mode],ADDR_LIN	; a linear address?
	jz	kc1			; no
	dec	bx			; yes (so they start below its 64K)
	jmp	short kc2
kc1:	add	cx,si			; no, so read the BP bytes before it
	jz	kc3			; (if any; and carry is set)
	sub	si,si
kc2:	sub	di,cx
	mov	al,[k_mode]
	mov	ah,CPU_RWMEM
	call	cpu_call		; (r3_cpu preserves only DS)
kc3:	pop	dx
	pop	bx
	jc	kc9
	mov	si,offset k_buf+6	; SI -> the 2 bytes before it
	mov	di,si
	cmp	dh,18h			; a far address?
	jne	kc4			; no
	mov	al,0
	cmp	byte ptr [si-3],OP_CALLF
	je	kc9			; it follows a far CALL
	mov	al,2
	cmp	byte ptr [si],OP_INT
	je	kc9			; it follows an INT
	jmp	short kc6
kc4:	dec	di			; DI -> the 3 bytes before it
	test	[k_mode],ADDR_LIN	; 32-bit code?
	jz	kc5			; no
	dec	di
	dec	di			; (5 bytes, for a CALL rel32)
kc5:	cmp	byte ptr [di],OP_CALL
	je	kc9			; it follows a near CALL
;
; Look for FF /2 (or /3) at each place where one could end at the address:
; 2 to 4 bytes before it, or as many as 7 in 32-bit code (see k_len).
;
kc6:	mov	cx,2			; CX = bytes from SI to the address
kc7:	cmp	byte ptr [si],0FFh
	jne	kc8
	mov	al,[si+1]		; AL = ModRM
	mov	ah,al
	and	ah,38h
	cmp	ah,dh			; the CALL we're looking for?
	jne	kc8			; no
	call	k_len			; AL = its length
	cmp	al,cl			; does it end at the address?
	mov	al,0
	je	kc9			; yes
kc8:	dec	si
	inc	cx
	cmp	cl,8
	jb	kc7
	stc
kc9:	ret
ENDPROC	k_chk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; k_len
;
; Returns the length of an FF /r instruction from its ModRM (and SIB): the
; 2 bytes and its displacement, which in 16-bit code is as many bytes as mod
; (1 or 2), or 2 for mod 0 with r/m 6, and in 32-bit code is 1 byte for mod
; 1, 4 for mod 2, or 4 for mod 0 with r/m 5 (or SIB base 5), plus the SIB that
; r/m 4 means.
;
; Inputs:
;	AL = ModRM, SI -> the instruction (in k_buf), k_mode
;
; Outputs:
;	AL = length
;
; Modifies:
;	AX, DL
;
; Called by:
;	k_chk
;
DEFPROC	k_len
	mov	ah,al
	and	ah,7			; AH = r/m
	mov	dl,ah			; DL = r/m (or SIB base)
	rol	al,1
	rol	al,1
	and	al,3			; AL = mod
	cmp	al,3			; a register?
	je	kl7			; yes
	test	[k_mode],ADDR_LIN	; 32-bit code?
	jnz	kl2			; yes
	test	al,al
	jnz	kl9			; mod 1 or 2
	cmp	ah,6			; mod 0: a 16-bit address?
	jne	kl9			; no
	mov	al,2
	jmp	short kl9
kl2:	cmp	ah,4			; an SIB?
	jne	kl3			; no
	mov	dl,[si+2]
	and	dl,7			; DL = its base
kl3:	cmp	al,1
	je	kl5			; mod 1
	ja	kl4			; mod 2
	cmp	dl,5			; mod 0: a 32-bit address?
	jne	kl5			; no
kl4:	mov	al,4
kl5:	cmp	ah,4			; count the SIB
	jne	kl9
	inc	ax
	jmp	short kl9
kl7:	mov	al,0
kl9:	add	al,2
	ret
ENDPROC	k_len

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
;	k_stack, ln_line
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
;	ln_find = 2 if it's the memory to name (and ln_end = its end)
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
	mov	[ln_end].LW,cx		; (and its end is K's; see k_stack)
	mov	[ln_end].HW,si
lsp8:	pop	bx
lsp9:	ret
ENDPROC	ln_span

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_on
;
; Unmutes the output for the name of the memory that ln_span marked (if this
; is that memory), and zeros col, so that ln_off can pad the name.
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
	mov	[col],0
lo9:	ret
ENDPROC	ln_on

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ln_off
;
; Mutes the output again after ln_on (if this memory was named), which also
; ends put_name's search, after padding the name to 8 columns and a space
; (a type's name, such as <DOS>, is shorter than a program's or a driver's).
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
	push	ax
	mov	ah,9
	call	pad
	pop	ax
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
