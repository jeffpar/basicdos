	page	,132
	title	BASIC-DOS Loadable Serial Debugger (Symbols)
	subttl	dbgsym.asm

;
; BASIC-DOS Loadable Serial Debugger (Symbols)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Symbol files (see sym.inc): sym_load reads a program's file into memory,
; sym_place records where the program's segments are, and then an address
; has a name (see sym_put, for LN, and sym_lbl, for U), and a name an address
; (see sym_addr, for any command that takes one); LM lists the files (see
; sym_list).  Each file stays as MAPSYM wrote it, and is read as other memory
; is (through CPU), so it can be anywhere.  It's resident.
;
; As a program, we load the file of the program that we load (see com_sym).
; As a driver, DOS tells us what it loads and frees (see sym_int), so every
; program that has a file gets its symbols, including a 32-bit (LE) program,
; whose file's segments are its objects, at linear addresses in its flat
; machine: those apply only while we're stopped in that machine (see sym_ok).
;
	include	macros.inc
	include	dev.inc
	include	devapi.inc
	DOSFUNC equ 1
	include	dosapi.inc
	include	cpu.inc
	include	v86.inc
	include	sym.inc
	include	symapi.inc

CODE	segment word public 'CODE'

	EXTNEAR	<cpu_call,find_reg,hex_addr,hex_word,lin_addr,newline,pad>
	EXTNEAR	<chk_flat,put_char,space>
	EXTBYTE	<mem_mode>
	EXTWORD	<mem_seg,sys_regs,xregs>

	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING

;
; A repeat count of more than one word needs two pairs of brackets, since
; DEFBYTE passes it on to another macro.
;
	DEFBYTE	sym_tab,0,<<SYM_MAX * (size SYMIMG)>>
	DEFLBL	sym_end
	DEFWORD	sym_img,0		; -> sym_tab entry of the file to read
	DEFWORD	sym_file,0		; offset of its file (see sym_walk)
	DEFWORD	sym_map,0		; offset of the map
	DEFWORD	sym_seg,0		; offset of the segment
	DEFWORD	sym_tbl,0		; offset of the segment's symbol table
	DEFLONG	sym_val,0		; a symbol's offset in its segment
	DEFLONG	sym_lin,0		; the address that sym_put looks for
	DEFLONG	sym_toff,0		; and its offset in a segment
	DEFLONG	sym_base,0		; the address of sad_seg's segment
	DEFWORD	sym_disp,0		; the nearest symbol's distance from it
	DEFWORD	sym_bimg,0		; that symbol's file (0 if none),
	DEFWORD	sym_bmap,0		; its map,
	DEFWORD	sym_bsym,0		; and the offset of its SY_NAMELEN
	DEFWORD	sym_nptr,0		; -> the name that sym_addr looks for
	DEFWORD	sym_mptr,0		; -> its map's name, if any
	DEFWORD	sym_pseg,0		; sym_place's segment (or selector),
	DEFWORD	sym_pnum,0		; and segment number (-1 for all)
	DEFWORD	sym_plim,-1		; and limit in real mode (see spl_seg)
	DEFWORD	sym_new,0		; -> sym_tab entry that sym_load fills
	DEFWORD	sym_own,0		; its SYI_OWNER (0 if DOS has it)
	DEFWORD	sym_nldt,0		; and its SYI_LDT
	DEFWORD	sym_cur,0		; -> entry of the program being loaded
	DEFBYTE	sym_parm,0,<<size SYMPARMS>>	; (see spl_seg)
	DEFBYTE	sym_nlen,0		; length of sym_nptr's name
	DEFBYTE	sym_mlen,0		; length of sym_mptr's name (0 if none)
	DEFBYTE	sym_pmode,0		; sym_place's ADDR_* flags
	DEFBYTE	sym_cnt,0		; # of files loaded
	DEFBYTE	sym_flat,0		; nonzero for a flat machine's address
	DEFBYTE	sym_w32,0		; nonzero if SY_VALUE is 32 bits
	DEFBYTE	sym_nmode,0		; sym_load's SYI_MODE
	DEFBYTE	sym_pend,0		; nonzero if sym_fname is to be loaded
	DEFBYTE	sym_buf,0,SYM_BUFLEN
	DEFBYTE	sym_fname,0,SYM_PATH

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_rd
;
; Reads CX bytes at offset DI of the current file (sym_img) into sym_buf, or
; as many as the file has there.  Its sym_io entry writes them instead, if AL
; is ADDR_WRITE.
;
; Inputs:
;	CX = number of bytes (no more than sym_buf holds), DI = offset
;	AL = 0 or ADDR_WRITE (sym_io)
;
; Outputs:
;	Carry clear if successful; SI -> sym_buf
;
; Modifies:
;	AX, SI
;
; Called by:
;	com_sym, sad_seg, spl_seg (via sym_io), sym_rdn, sym_rdw, sym_walk
;
DEFPROC	sym_rd
	mov	al,0
	DEFLBL	sym_io,near
	push	bx
	push	cx
	push	dx
	push	di
	push	bp
	push	es
	mov	bx,[sym_img]
	mov	dx,[bx].SYI_LEN
	sub	dx,di			; DX = bytes from there to the end
	jbe	sio8			; (none)
	cmp	cx,dx
	jbe	sio1
	mov	cx,dx
sio1:	or	al,[bx].SYI_MODE
	mov	si,di
	add	si,[bx].SYI_OFF
	mov	bx,[bx].SYI_SEG
	adc	bx,0			; (only an address's offset can carry)
	push	ds
	pop	es
	mov	di,offset sym_buf	; ES:DI -> sym_buf
	mov	ah,CPU_RWMEM
	call	cpu_call
	jmp	short sio9
sio8:	stc
sio9:	pop	es
	pop	bp
	pop	di
	pop	dx
	pop	cx
	pop	bx
	mov	si,offset sym_buf
	ret
ENDPROC	sym_rd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_rdw
;
; Reads the word at offset DI of the current file (see sym_rd).
;
; Inputs:
;	DI = offset
;
; Outputs:
;	Carry clear if successful: AX = the word
;
; Modifies:
;	AX
;
; Called by:
;	snr_seg, sym_ent
;
DEFPROC	sym_rdw
	push	cx
	push	si
	mov	cx,2
	call	sym_rd
	mov	ax,[si]
	pop	si
	pop	cx
	ret
ENDPROC	sym_rdw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_rdn
;
; Reads the name at offset DI of the current file (see sym_rd): its length,
; and then its characters (up to SYM_NAME).
;
; Inputs:
;	DI = offset
;
; Outputs:
;	Carry clear if successful: SI -> the length (in sym_buf)
;
; Modifies:
;	AX, SI
;
; Called by:
;	sad_seg, sym_pname
;
DEFPROC	sym_rdn
	push	cx
	mov	cx,SYM_NAME+1
	call	sym_rd
	pop	cx
	ret
ENDPROC	sym_rdn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_rdv
;
; Reads the SYMDEF at offset DI of the current file (see sym_rd), whose value
; is 16 bits, or in a segment with SDF_32BIT (sym_w32), 32.
;
; Inputs:
;	DI = offset
;
; Outputs:
;	Carry clear if successful: DX:AX = its value, and SI -> its name (in
;	sym_buf, as for sym_rdn)
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	snr_seg, sym_ent
;
DEFPROC	sym_rdv
	push	cx
	mov	cx,SY_VALUE32 + 1 + SYM_NAME
	call	sym_rd
	pop	cx
	jc	srv9
	lodsw
	sub	dx,dx
	cmp	[sym_w32],dl		; a 32-bit value?
	je	srv9			; no (and carry is clear)
	mov	dx,[si]
	inc	si
	inc	si			; (which leaves carry clear)
srv9:	ret
ENDPROC	sym_rdv

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_ent
;
; Reads the symbol of an entry in the current segment's table (see sym_rdw
; and sym_rdv).
;
; Inputs:
;	BX = offset of the entry
;
; Outputs:
;	Carry clear if successful: DX:AX = the symbol's value, and SI -> its
;	name (in sym_buf, as for sym_rdn)
;
; Modifies:
;	AX, DX, SI, DI
;
; Called by:
;	sad_seg, sdv_seg, sls_seg
;
DEFPROC	sym_ent
	mov	di,bx
	call	sym_rdw			; AX = offset of its SYMDEF
	jc	sen9
	xchg	di,ax
	add	di,[sym_seg]
	call	sym_rdv
sen9:	ret
ENDPROC	sym_ent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_ok
;
; Checks whether a segment's symbols apply to an address: the segment must
; have been placed, and those of a flat program's object (placed with
; ADDR_LIN) are for a linear address in its flat machine (sym_flat), which is
; the one we're stopped in if that machine's CS is the object's selector, in
; the LDT of the file's program; any other segment's are for any other
; address.  It sets sym_w32, too, if the segment's values are 32 bits, which
; MAPSYM32 6.01 makes them in every object, and the OS/2 2.0 kit's MAPSYM
; 5.01 only in one that has a symbol above 64K.
;
; Inputs:
;	SI -> SEGDEF (see sym_walk)
;
; Outputs:
;	ZF set if they apply
;
; Modifies:
;	AX, BX
;
; Called by:
;	sad_seg, snr_seg
;
DEFPROC	sym_ok
	mov	al,[si].SD_FLAGS
	and	al,SDF_32BIT
	mov	[sym_w32],al
	mov	ah,[sym_flat]
	mov	al,[si].SD_MODE
	test	al,SD_PLACED		; is it loaded?
	jz	sok8			; no
	test	al,ADDR_LIN		; in a flat machine?
	jnz	sok1			; yes
	test	ah,ah			; (and is the address not one's?)
	ret
sok1:	test	ah,ah			; is the address one's?
	jz	sok8			; no
	mov	ax,[si].SD_SEG
	cmp	ax,xregs[VR_CS]		; that machine's?
	jne	sok9			; no
	mov	bx,[sym_img]
	mov	ax,[bx].SYI_LDT
	cmp	ax,sys_regs[18]		; (the LDTR; see mon0)
	ret
sok8:	test	sp,sp			; (ZF clear, since SP isn't zero)
sok9:	ret
ENDPROC	sym_ok

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_walk
;
; Calls a procedure for every segment of every map of every file, until one
; returns carry set.  The procedure can change any register, and sym_buf,
; but not sym_img, sym_file, sym_map, or sym_seg, which locate its segment.
;
; Inputs:
;	BP -> procedure, which is called with SI -> the segment's SEGDEF
;	and name (in sym_buf)
;
; Outputs:
;	Carry set if a call returned it set
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	sym_addr, sym_list, sym_place, sym_put
;
DEFPROC	sym_walk
	mov	bx,offset sym_tab
sw1:	cmp	[bx].SYI_LEN,0		; is there a file?
	je	sw8			; no
	mov	[sym_img],bx
	sub	di,di			; DI = offset of the first file in it
sw2:	mov	[sym_file],di
sw3:	mov	[sym_map],di
	mov	cx,size MAPDEF
	call	sym_rd			; SI -> the next map
	jc	sw8
	mov	ax,[si].MD_NEXT
	test	ax,ax			; the file's last record?
	jz	sw7			; yes
	push	ax
	mov	cx,[si].MD_NSEGS
	mov	ax,[si].MD_SEGS
sw4:	jcxz	sw6
	call	sym_off			; DI = offset of the next segment
	mov	[sym_seg],di
	push	cx
	mov	cx,size SEGDEF + SYM_NAME
	call	sym_rd			; SI -> its SEGDEF
	jc	sw5
	push	[si].SD_NEXT
	push	bx
	push	bp
	call	bp
	pop	bp
	pop	bx
	pop	ax			; AX = the segment after it
	pop	cx
	jc	sw9			; (the procedure is done)
	loop	sw4
sw6:	pop	ax			; AX = the next map
	call	sym_off
	jmp	sw3
sw5:	pop	cx			; (the file is damaged, so skip it)
	pop	ax
	jmp	short sw8
;
; Another file may follow this one's last record (see BASDEV.SYM).
;
sw7:	add	di,MD_ENDLEN
	cmp	di,[bx].SYI_LEN
	jb	sw2
sw8:	add	bx,size SYMIMG
	cmp	bx,offset sym_end
	jb	sw1
	ret				; (carry is clear)
sw9:	pop	ax			; (carry is still set)
	ret
ENDPROC	sym_walk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_off
;
; Converts an offset in paragraphs from the start of a file (sym_file) to an
; offset in the memory that holds it (see sym_rd).
;
; Inputs:
;	AX = paragraphs
;
; Outputs:
;	DI = offset
;
; Modifies:
;	AX, DI
;
; Called by:
;	sym_walk
;
DEFPROC	sym_off
	push	cx
	mov	cl,4
	shl	ax,cl
	pop	cx
	mov	di,[sym_file]
	add	di,ax
	ret
ENDPROC	sym_off

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_put
;
; Displays the name of the symbol at an address, or the nearest one below it
; in the same segment, as map!name, or map!name+distance (in hex); a segment
; must have been placed (see sym_place) for its symbols to be found.  A flat
; machine's linear address (see chk_flat) is looked for as it is, in that
; machine's segments (see sym_ok), and any other as its physical address,
; which is what the other segments have.
;
; Inputs:
;	mem_seg:DI (in mem_mode) = address
;	AX = the greatest distance to accept (0 for only the address itself)
;
; Outputs:
;	Carry set if there's no such symbol (and nothing was displayed)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	cmd_l, sym_lbl
;
DEFPROC	sym_put
	push	bx
	push	si
	push	di
	push	bp
	mov	[sym_disp],ax
	call	chk_flat		; a flat machine's linear address?
	mov	[sym_flat],al
	mov	dx,[mem_seg]
	mov	cx,di			; DX:CX = the address, if so
	jnz	spt1			; yes (and carry is clear)
	mov	bx,dx
	mov	al,[mem_mode]
	call	lin_addr		; DX:CX = its physical address
spt1:	jc	spt9
	mov	[sym_lin].LW,cx
	mov	[sym_lin].HW,dx
	mov	[sym_bimg],0
	mov	bp,offset snr_seg
	call	sym_walk
	mov	bx,[sym_bimg]
	cmp	bx,1			; was there one?
	jb	spt9			; no (and carry is set)
	mov	[sym_img],bx
	mov	ax,[sym_bmap]
	mov	[sym_map],ax
	call	sym_pmap
	mov	di,[sym_bsym]		; DI = offset of its SY_NAMELEN
	call	sym_pname
	mov	ax,[sym_disp]
	test	ax,ax			; any distance (and carry is clear)?
	jz	spt9			; no
	push	ax
	mov	al,'+'
	call	put_char
	pop	ax
	call	hex_word
	clc
spt9:	pop	bp
	pop	di
	pop	si
	pop	bx
	ret
ENDPROC	sym_put

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; snr_seg
;
; If sym_lin is in this segment (and it's a segment whose symbols apply to
; it; see sym_ok), finds the nearest symbol at or below it (the table is in
; address order, so it's a binary search), and if it's no farther than
; sym_disp, makes it the nearest one so far (see sym_put).
;
; Inputs:
;	SI -> SEGDEF (see sym_walk)
;
; Outputs:
;	Carry clear (so the walk continues)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	sym_put (via sym_walk)
;
DEFPROC	snr_seg
	call	sym_ok			; do its symbols apply?
	jne	snr8			; no
	mov	dx,[sym_lin].LW
	mov	ax,[sym_lin].HW
	sub	dx,[si].SD_BASE.LW
	sbb	ax,[si].SD_BASE.HW	; AX:DX = the address's offset in it
	jb	snr8			; (it's below the segment)
	cmp	ax,[si].SD_RSVD		; within its limit?
	jne	snr0
	cmp	dx,[si].SD_LIMIT
snr0:	ja	snr8			; no
	mov	[sym_toff].LW,dx
	mov	[sym_toff].HW,ax
	mov	cx,[si].SD_NSYMS
	mov	ax,[si].SD_SYMS
	add	ax,[sym_seg]
	mov	[sym_tbl],ax
	sub	bx,bx			; BX = lowest entry, CX = highest + 1
	mov	bp,-1			; BP = offset of the nearest SYMDEF
snr1:	cmp	bx,cx
	jae	snr5
	mov	si,bx
	add	si,cx
	rcr	si,1			; SI = the entry between them
	mov	di,si
	shl	di,1
	add	di,[sym_tbl]
	call	sym_rdw			; AX = offset of its SYMDEF
	jc	snr8
	xchg	di,ax
	add	di,[sym_seg]
	push	si
	call	sym_rdv			; DX:AX = its SY_VALUE
	pop	si
	jc	snr8
	cmp	[sym_toff].HW,dx	; is the symbol above the address?
	jne	snr2
	cmp	[sym_toff].LW,ax
snr2:	jb	snr3			; yes
	mov	bp,di
	mov	[sym_val].LW,ax
	mov	[sym_val].HW,dx
	lea	bx,[si+1]
	jmp	snr1
snr3:	mov	cx,si
	jmp	snr1
snr8:	clc
	ret
snr5:	cmp	bp,-1			; any symbol at or below it?
	je	snr8			; no
	mov	ax,[sym_toff].LW
	mov	dx,[sym_toff].HW
	sub	ax,[sym_val].LW
	sbb	dx,[sym_val].HW		; DX:AX = its distance
	jnz	snr8			; (64K or more)
	cmp	ax,[sym_disp]
	ja	snr8
	mov	[sym_disp],ax
	inc	bp
	inc	bp			; BP = offset of its SY_NAMELEN,
	cmp	[sym_w32],dl		; after a 16-bit value?
	je	snr6			; yes
	inc	bp
	inc	bp
snr6:	mov	[sym_bsym],bp
	mov	ax,[sym_map]
	mov	[sym_bmap],ax
	mov	ax,[sym_img]
	mov	[sym_bimg],ax
	ret				; (that CMP left carry clear: DL is 0)
ENDPROC	snr_seg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_pmap
;
; Displays the current map's name and a "!" (falling into sym_pname for the
; name).
;
; Inputs:
;	sym_img and sym_map
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	sls_seg, sym_put
;
DEFPROC	sym_pmap
	mov	di,[sym_map]
	add	di,MD_NAMELEN
	call	sym_pname
	mov	al,'!'
	jmp	put_char
ENDPROC	sym_pmap

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_pname
;
; Displays the name at offset DI of the current file (see sym_rdn).
;
; Inputs:
;	DI = offset of its length
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	sls_seg (also at spn0), sym_pmap, sym_put
;
DEFPROC	sym_pname
	call	sym_rdn
	jc	spn9
spn0:	lodsb				; (sls_seg's entry: SI -> the name)
	cmp	al,SYM_NAME		; longer than we read?
	jbe	spn1			; no
	mov	al,SYM_NAME
spn1:	cbw
	xchg	cx,ax			; CX = length
	jcxz	spn9
spn2:	lodsb
	call	put_char
	loop	spn2
spn9:	ret
ENDPROC	sym_pname

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_lbl
;
; If the address is a symbol's, displays the symbol as a label, on a line of
; its own (eg, "COMMAND!main:").
;
; Inputs:
;	mem_seg:DI (in mem_mode)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	dis_line
;
DEFPROC	sym_lbl
	cmp	[sym_cnt],0		; any symbols?
	je	slb9			; no
	push	cx
	push	dx
	sub	ax,ax			; (this address only)
	call	sym_put
	jc	slb8
	mov	al,':'
	call	put_char
	call	newline
slb8:	pop	dx
	pop	cx
slb9:	ret
ENDPROC	sym_lbl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_addr
;
; Parses a symbol's name, [map!]name, for its address.  Without a map's name,
; a name that could be a hex value or a register isn't a symbol (eg, ADD, or
; AX), and the first map with the symbol is used.  Names contain letters,
; digits, and "_", "?", "@", and "$", and their case doesn't matter.  In a
; flat machine (mem_mode is ADDR_LIN), only its own program's symbols are
; looked for (see sym_ok), and a symbol's address is a linear address.
;
; Inputs:
;	SI -> command text (in upper case), mem_mode
;
; Outputs:
;	If carry clear, BP:AX = address (in mem_mode), and SI -> next
;	character; otherwise, SI, BP, and mem_mode are unchanged
;
; Modifies:
;	AX, CX, DX, SI, BP
;
; Called by:
;	parse_addr
;
DEFPROC	sym_addr
	cmp	[sym_cnt],1		; any symbols?
	jnb	sad0			; yes
	ret				; (carry is set)
sad0:	push	bx
	push	di
	push	si
	push	bp
	mov	al,[mem_mode]
	and	al,ADDR_LIN		; a flat machine's (see parse_addr)?
	mov	[sym_flat],al
	sub	cx,cx			; CL = length, CH = what's in it
	mov	[sym_mlen],cl
sad1:	mov	di,si			; DI -> the name
sad2:	lodsb
	cmp	al,'!'			; was that a map's name?
	jne	sad3			; no
	mov	[sym_mptr],di
	mov	[sym_mlen],cl
	mov	cx,8000h		; (so this can only be a symbol)
	jmp	sad1
sad3:	cmp	al,'$'
	je	sad4
	cmp	al,'0'
	jb	sad5
	cmp	al,'9'
	jbe	sad4a			; (a hex digit)
	cmp	al,'?'
	jb	sad5
	cmp	al,'A'
	jb	sad4			; (? or @)
	cmp	al,'F'
	jbe	sad4a			; (a hex digit)
	cmp	al,'Z'
	jbe	sad4
	cmp	al,'_'
	jne	sad5
sad4:	or	ch,1			; (not a hex digit)
sad4a:	inc	cx
	jmp	sad2
sad5:	dec	si			; SI -> the character after the name
	test	cl,cl			; any name?
	jz	sad8			; no
	test	ch,80h			; with a map's name?
	jnz	sad6			; yes
	test	ch,1			; a hex value?
	jz	sad8			; yes
	cmp	cl,2
	jne	sad6
	mov	ax,[di]
	call	find_reg		; a register's name?
	jnc	sad8			; yes
sad6:	mov	[sym_nptr],di
	mov	[sym_nlen],cl
	push	si
	mov	bp,offset sad_seg
	call	sym_walk		; (carry set if it's found)
	pop	si
	jnc	sad8
	pop	ax
	pop	ax			; (discard the old BP and SI)
	mov	bp,[sym_pseg]
	mov	ax,[sym_val].LW
	mov	dl,[sym_pmode]
	test	dl,ADDR_LIN		; in a flat machine?
	jz	sad7			; no
	add	ax,[sym_base].LW
	mov	bp,[sym_val].HW
	adc	bp,[sym_base].HW	; yes, so BP:AX = its linear address
sad7:	and	dl,NOT SD_PLACED	; (which clears carry)
	mov	[mem_mode],dl
	jmp	short sad8a
sad8:	pop	bp
	pop	si
	stc
sad8a:	pop	di
	pop	bx
	ret
ENDPROC	sym_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sad_seg
;
; Looks for sym_addr's name in this segment's symbols, if they apply (see
; sym_ok), and it's in the map that sym_addr wants, if any.
;
; Inputs:
;	SI -> SEGDEF (see sym_walk)
;
; Outputs:
;	Carry set if it's found (which ends the walk): sym_pseg, sym_pmode,
;	sym_base, and sym_val are its segment, the segment's SD_MODE and
;	SD_BASE, and its offset
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	sym_addr (via sym_walk)
;
DEFPROC	sad_seg
	call	sym_ok			; do its symbols apply?
	jne	sds8			; no
	call	sym_segv		; BX = offset of its table, CX = count
	call	sym_inmap		; in the map that's wanted?
	jne	sds8			; no
	jcxz	sds8
sds3:	call	sym_ent			; DX:AX = its value, SI -> its name
	jc	sds8
	mov	[sym_val].LW,ax
	mov	[sym_val].HW,dx
	mov	di,[sym_nptr]
	mov	dl,[sym_nlen]
	call	sym_cmp			; is it the symbol?
	stc
	je	sds9			; yes
	inc	bx
	inc	bx
	loop	sds3
sds8:	clc
sds9:	ret
ENDPROC	sad_seg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_segv
;
; Saves what a segment's symbols need from its SEGDEF, which the next read
; (eg, of a name) replaces.
;
; Inputs:
;	SI -> SEGDEF (see sym_walk)
;
; Outputs:
;	sym_pseg, sym_pmode, and sym_base are its SD_SEG, SD_MODE, and SD_BASE
;	BX = offset of its symbol table, CX = number of symbols
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	sad_seg, sls_seg
;
DEFPROC	sym_segv
	mov	ax,[si].SD_SEG
	mov	[sym_pseg],ax
	mov	al,[si].SD_MODE
	mov	[sym_pmode],al
	mov	ax,[si].SD_BASE.LW
	mov	[sym_base].LW,ax
	mov	ax,[si].SD_BASE.HW
	mov	[sym_base].HW,ax
	mov	cx,[si].SD_NSYMS
	mov	bx,[si].SD_SYMS
	add	bx,[sym_seg]		; BX = offset of its table
	ret
ENDPROC	sym_segv

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_inmap
;
; Checks whether the current map (sym_map) is the one that a command named
; (sym_mptr), if it named one (sym_mlen isn't zero).
;
; Inputs:
;	None
;
; Outputs:
;	ZF set if it is (or none was named)
;
; Modifies:
;	AX, DX, SI, DI
;
; Called by:
;	sad_seg, sls_seg
;
DEFPROC	sym_inmap
	mov	dl,[sym_mlen]
	test	dl,dl			; in any map?
	jz	sim9			; yes
	mov	di,[sym_map]
	add	di,MD_NAMELEN
	call	sym_rdn			; SI -> this map's name
	mov	di,[sym_mptr]
	jnc	sym_cmp			; is it that map?
	test	sp,sp			; (ZF clear, since SP isn't zero)
sim9:	ret
ENDPROC	sym_inmap

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_cmp
;
; Compares a file's name with a name in a command (which is in upper case),
; ignoring the case of the file's.
;
; Inputs:
;	SI -> the file's name (its length, then its characters)
;	DI -> the command's name, DL = its length
;
; Outputs:
;	ZF set if they match
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	sym_inmap (which jumps here), sad_seg
;
DEFPROC	sym_cmp
	push	cx
	lodsb
	cmp	al,dl			; the same length?
	jne	scm9			; no
	cbw
	xchg	cx,ax			; CX = length
	jcxz	scm9			; (ZF is still set)
scm1:	lodsb
	cmp	al,'a'
	jb	scm2
	cmp	al,'z'
	ja	scm2
	sub	al,'a'-'A'
scm2:	cmp	al,[di]
	jne	scm9
	lea	di,[di+1]		; (LEA and LOOP leave ZF set)
	loop	scm1
scm9:	pop	cx
	ret
ENDPROC	sym_cmp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_list
;
; LM ("list maps") displays every segment of every symbol file in memory,
; as map!segment, and the address where the segment is, if it's been placed
; (a linear address, for a flat machine's).  LM map displays only that map's
; segments, each followed by its symbols, in address order: every symbol's
; address (or just its offset, in a segment that hasn't been placed) and name.
;
; Inputs:
;	DI -> the map's name (in upper case), DL = its length (0 if none)
;
; Outputs:
;	Carry clear
;
; Modifies:
;	Any
;
; Called by:
;	cmd_l
;
DEFPROC	sym_list
	mov	[sym_mptr],di
	mov	[sym_mlen],dl
	mov	bp,offset sls_seg
	jmp	sym_walk
ENDPROC	sym_list

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sls_seg
;
; Displays one of sym_list's segments: its line, and if LM named its map, a
; line for each of its symbols.
;
; Inputs:
;	SI -> SEGDEF (see sym_walk)
;
; Outputs:
;	Carry clear (so the walk continues)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	sym_list (via sym_walk)
;
DEFPROC	sls_seg
	call	sym_ok			; (which sets sym_w32)
	call	sym_segv		; BX = offset of its table, CX = count
	call	sym_inmap		; in the map to list, if any?
	jne	sls9			; no
	push	bx
	push	cx
	call	sym_pmap
	mov	di,[sym_seg]
	add	di,SD_NAMELEN
	call	sym_pname
	test	[sym_pmode],SD_PLACED	; is it loaded?
	jz	sls1			; no
	mov	ah,24
	call	pad
	sub	ax,ax
	cwd				; DX:AX = its first byte's offset
	call	sls_adr
sls1:	call	newline
	pop	cx
	pop	bx
	cmp	[sym_mlen],0		; list its symbols, too?
	je	sls9			; no
	jcxz	sls9
sls2:	call	sym_ent			; DX:AX = its value, SI -> its name
	jc	sls9
	push	bx
	push	cx
	call	sls_adr
	call	spn0			; (see sym_pname)
	call	newline
	pop	cx
	pop	bx
	inc	bx
	inc	bx
	loop	sls2
sls9:	clc
	ret
ENDPROC	sls_seg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sls_adr
;
; Displays the address of an offset in sym_segv's segment, and a space; if
; the segment hasn't been placed, it's just the offset (4 or 8 digits).
;
; Inputs:
;	DX:AX = offset
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX, DI
;
; Called by:
;	sls_seg
;
DEFPROC	sls_adr
	mov	bl,[sym_pmode]
	test	bl,SD_PLACED		; is the segment loaded?
	jz	sla2			; no
	xchg	di,ax			; DX:DI = the offset
	mov	ax,[sym_pseg]
	test	bl,ADDR_LIN		; in a flat machine?
	jz	sla1			; no
	add	di,[sym_base].LW
	adc	dx,[sym_base].HW	; yes, so it's at a linear address
	xchg	ax,dx
sla1:	mov	[mem_seg],ax
	and	bl,NOT SD_PLACED
	mov	[mem_mode],bl
	jmp	hex_addr
sla2:	cmp	[sym_w32],0		; a 32-bit offset?
	je	sla3			; no
	xchg	ax,dx
	call	hex_word
	xchg	ax,dx
sla3:	call	hex_word
	jmp	space
ENDPROC	sls_adr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_place
;
; Records where a segment of the current file's programs is (sym_img, which
; sym_load sets), so that its symbols have addresses: one segment, by its
; number (SD_NUM), or all of them, each at the segment plus its frame, for a
; program that was loaded as one image in real mode, or an object of a flat
; program (CL = ADDR_LIN), which sym_parm describes.
;
; Its sym_prog entry places a program that DOS has loaded: in real mode, its
; segments are all where its image is, which is at its PSP (a COM program,
; whose CS is its PSP), or after it; otherwise, each has a selector, and the
; only one we know is CS, the entry point's segment (a COM program's only
; one), so any other segment's symbols have no addresses.
;
; Inputs:
;	AX = segment or selector, CL = its ADDR_* flags, ES = DS
;	DX = the segment's number, or -1 for every segment (AX + its frame)
;	For sym_prog: AX = the program's CS, BX = its PSP, CL = ADDR_* flags,
;	and CH = nonzero if only CS is known (in protected mode, or at ring 3)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	com_sym (via sym_prog), le_sym, sym_int (also via sym_prog)
;
DEFPROC	sym_prog
	test	ch,ch			; is only CS known?
	jnz	spg1			; yes
	mov	dx,-1			; (every segment)
	cmp	ax,bx			; a COM program (CS is its PSP)?
	je	spg2			; yes
	lea	ax,[bx+10h]		; no, so its image follows the PSP
	jmp	short spg2
spg1:	push	ax
	push	cx
	sub	di,di
	mov	cx,size MAPDEF
	call	sym_rd			; SI -> the file's map
	mov	dx,[si].MD_ENTRY
	pop	cx
	pop	ax
spg2:
	DEFLBL	sym_place,near
	push	bp
	mov	[sym_pseg],ax
	mov	[sym_pnum],dx
	mov	[sym_pmode],cl
	push	[sym_img]
	pop	[sym_bimg]
	mov	bp,offset spl_seg
	call	sym_walk
	pop	bp
	ret
ENDPROC	sym_prog

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; spl_seg
;
; Places this segment, if it's one that sym_place wants: its segment (or
; selector), address, and limit (if it has one; a real-mode segment has none)
; are stored in its SEGDEF.  An object of a flat program is placed from
; sym_parm (its machine's code selector, its linear address there, and its
; length), and stays that: its symbols' values are offsets from that address,
; not from the segment of the program's entry point (see sym_int).
;
; Inputs:
;	SI -> SEGDEF (see sym_walk), ES = DS
;
; Outputs:
;	Carry clear (so the walk continues)
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	sym_place (via sym_walk)
;
DEFPROC	spl_seg
	mov	ax,[sym_img]
	cmp	ax,[sym_bimg]		; sym_place's file?
	jne	spl8			; no
	mov	ax,[si].SD_NUM
	mov	dx,[sym_pnum]
	test	[sym_pmode],ADDR_LIN	; an object of a flat program?
	jz	spl0			; no
	cmp	ax,dx			; this object?
	jne	spl8			; no
	push	si
	lea	di,[si].SD_SEG
	mov	si,offset sym_parm.SP_SEL
	movsw				; SD_SEG = SP_SEL,
	movsw
	movsw				; and SD_BASE = SP_BASE
	pop	si
	mov	ax,[sym_parm].SP_LEN.LW
	mov	cx,[sym_parm].SP_LEN.HW
	sub	ax,1
	sbb	cx,0			; CX:AX = its last offset
	mov	dl,ADDR_LIN
	jmp	short spl3
spl0:	test	[si].SD_MODE,ADDR_LIN	; one that's been placed?
	jnz	spl8			; yes (it isn't a segment, then)
	mov	bx,[sym_pseg]
	inc	dx			; every segment?
	jz	spl1			; yes
	dec	dx
	cmp	ax,dx			; this one?
	jne	spl8			; no
	sub	ax,ax
spl1:	add	bx,ax			; BX = its segment
	mov	[si].SD_SEG,bx
	mov	al,[sym_pmode]
	sub	di,di
	call	lin_addr		; DX:CX = its address, AX = its limit
	jc	spl8
	mov	[si].SD_BASE.LW,cx
	mov	[si].SD_BASE.HW,dx
	sub	cx,cx
	mov	dl,[sym_pmode]
	test	dl,ADDR_SEL		; a selector?
	jnz	spl3			; yes
	mov	ax,[sym_plim]		; (-1, unless sym_int knows its limit)
spl3:	mov	[si].SD_LIMIT,ax
	mov	[si].SD_RSVD,cx		; (bits 16-31 of an object's)
	or	dl,SD_PLACED
	mov	[si].SD_MODE,dl
	mov	di,[sym_seg]
	mov	cx,size SEGDEF
	mov	al,ADDR_WRITE
	call	sym_io
spl8:	clc
	ret
ENDPROC	spl_seg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_ext
;
; Makes the name of a program's symbol file (in sym_fname) from the program's
; path and name: the same, with the extension SYM.
;
; Inputs:
;	DS:SI -> the program's path and name, ES = our data
;
; Outputs:
;	Carry set if it's too long
;
; Modifies:
;	AX, DX, SI, DI
;
; Called by:
;	com_sym, sym_int
;
DEFPROC	sym_ext
	ASSUME	DS:NOTHING
	mov	di,offset sym_fname
	sub	dx,dx			; DX -> its extension, if any
snm1:	lodsb
	cmp	al,'.'
	jne	snm2
	mov	dx,di
snm2:	cmp	al,'\'
	je	snm3
	cmp	al,':'
	jne	snm4
snm3:	sub	dx,dx			; (that was a directory's)
snm4:	stosb
;
; The longest path that still has room for ".SYM" and a null after it.
;
	cmp	di,offset sym_fname + SYM_PATH - 4
	cmc
	jc	snm9
	test	al,al
	jnz	snm1
	dec	di			; DI -> the null
	test	dx,dx
	jz	snm5
	mov	di,dx
snm5:	mov	ax,'S.'
	stosw
	mov	ax,'MY'
	stosw
	sub	ax,ax			; (which clears carry)
	stosb
snm9:	ret
	ASSUME	DS:CODE
ENDPROC	sym_ext

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_load
;
; Loads a symbol file (sym_fname; see sym_ext), if there is one, of less
; than 64K, into memory allocated from the top, so that it isn't in the way
; of the program's own.  As a program, DOS allocates it: the program we load
; is the current one (see com_main), so it's freed when the program ends, as
; we do then, too.  As a driver, CPU allocates it (sym_own is the PSP that
; owns it), since CPU's selector for it isn't in an LDT, so we can read it
; while stopped in any session; DOS frees it with the PSP's memory, after
; telling us (see sym_int).
;
; The monitor can interrupt the driver here, and it reads the files we've
; loaded (see sym_walk), so nothing here uses what a walk does, and the new
; file's entry is filled in last (sym_new stays ours).
;
; LM lists the files in sym_tab's order, so its first entry is kept for the
; file of BASDEV's drivers, which the kernel reports last, and which are
; first in memory: sym_int comes in at sld0 with BX -> the first entry to
; consider.
;
; Inputs:
;	CL = ADDR_SEL in protected mode (the memory has a selector), or 0
;	sym_own and sym_nldt = SYI_OWNER and SYI_LDT (both zero as a program)
;
; Outputs:
;	Carry clear if it's loaded: sym_new and sym_img -> its entry (for
;	sym_place), and sym_pmode = CL
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	com_sym, sym_int
;
DEFPROC	sym_load
	mov	bx,offset sym_tab + size SYMIMG
sld0:	push	es
	mov	[sym_nmode],cl
sld1:	cmp	[bx].SYI_LEN,0		; a free entry?
	je	sld2			; yes
	add	bx,size SYMIMG
	cmp	bx,offset sym_end
	jb	sld1
	stc
sld1a:	jmp	sld9
sld2:	mov	[sym_new],bx
	mov	dx,offset sym_fname
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	sld1a
	xchg	bx,ax			; BX = handle
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = the file's length
	jc	sld7c
	test	dx,dx			; 64K or more?
	jnz	sld7c			; yes
	xchg	si,ax			; SI = length
	test	si,si			; anything in it?
	jz	sld7c			; no
	mov	ax,DOS_HDL_SEEKBEG	; (CX:DX is still zero)
	int	21h
	push	bx
	mov	bx,[sym_own]
	test	bx,bx			; are we a driver?
	jnz	sld3			; yes
	mov	bx,si
	add	bx,15
	rcr	bx,1
	mov	cl,3
	shr	bx,cl			; BX = its length in paragraphs
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_HIGH
	int	21h			; AX = segment (or selector)
	jmp	short sld4
sld3:	push	si
	mov	di,si
	sub	si,si			; SI:DI = its length
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_HIGH
	call	cpu_call		; AX = segment (or selector)
	pop	si
sld4:	pop	bx
	jc	sld8
	xchg	di,ax
	push	ds
	mov	ds,di
	sub	dx,dx			; DS:DX -> the memory
	mov	cx,si
	mov	ah,DOS_HDL_READ
	int	21h
	pop	ds
	jc	sld5
	cmp	ax,si			; all of it?
	je	sld7b			; yes
sld5:	cmp	[sym_own],0		; whose memory is it?
	jne	sld6
	mov	es,di
	mov	ah,DOS_MEM_FREE
	int	21h
	jmp	short sld7c
sld6:	push	bx
	mov	cx,di
	mov	dx,-1			; (the block with that selector)
	mov	ah,CPU_FREE
	call	cpu_call
	pop	bx
sld7c:	stc
	jmp	short sld8
sld7b:	push	bx
	mov	bx,[sym_new]
	mov	[sym_img],bx
	mov	[bx].SYI_SEG,di
	mov	[bx].SYI_OFF,0
	mov	ax,[sym_own]
	mov	[bx].SYI_OWNER,ax
	mov	ax,[sym_nldt]
	mov	[bx].SYI_LDT,ax
	mov	al,[sym_nmode]
	mov	[bx].SYI_MODE,al
	mov	[sym_pmode],al
	mov	[bx].SYI_LEN,si		; (which makes it a file; see sym_walk)
	inc	[sym_cnt]
	clc
	pop	bx
sld8:	pushf
	mov	ah,DOS_HDL_CLOSE
	int	21h
	popf
sld9:	pop	es
	ret
ENDPROC	sym_load

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sym_int
;
; As a driver, this is our INT_SYM handler (see symapi.inc), which DOS calls
; as it loads a program, so that we can load the program's symbol file, too:
;
;	SYMN_FILE has the program's path, which becomes its symbol file's
;	(see sym_ext); it isn't loaded yet, since the program still has all
;	of the memory.
;
;	SYMN_SEG says where part of the program is: the first one loads the
;	file (see sym_load), and each one places the segments it's for (see
;	sym_place), with interrupts off, so that the monitor can't interrupt
;	a walk with one of its own.
;
;	SYMN_FREE says that a PSP's memory is about to be freed, and with
;	it, any file that we loaded for it, so its sym_tab entry is free.
;
; Inputs:
;	AH = SYMN_* (anything else is ignored), and the registers it describes
;
; Outputs:
;	None (every register is preserved)
;
; Modifies:
;	None
;
; Called by:
;	INT 68h (see dbgdev_init)
;
DEFPROC	sym_int,far
	ASSUME	DS:NOTHING
	cmp	ah,SYMN_FILE
	je	sin0
	cmp	ah,SYMN_SEG
	je	sin0
	cmp	ah,SYMN_FREE
	je	sin0
	iret
sin0:	push	ax
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	push	ds
	push	es
	cld
	mov	bp,ds			; BP = the caller's DS
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	push	ds
	pop	es
	cmp	ah,SYMN_SEG
	je	sin2
	jb	sin6
;
; SYMN_FILE: BP:DX -> the program's path.
;
	sub	ax,ax
	mov	[sym_cur],ax
	mov	[sym_pend],al
	push	ds
	mov	ds,bp
	mov	si,dx
	call	sym_ext
	pop	ds
	jc	sin8			; (it's too long)
	inc	[sym_pend]
	jmp	short sin8
;
; SYMN_FREE: BX = the owner (a PSP, or a library's record).
;
sin6:	push	bx
	mov	di,offset sym_buf
	mov	ah,CPU_SYSREGS
	call	cpu_call		; CX = LDTR
	pop	dx
	jnc	sin7
	sub	cx,cx
sin7:	mov	bx,offset sym_tab - size SYMIMG
sin7a:	add	bx,size SYMIMG
	cmp	bx,offset sym_end
	jae	sin8
	cmp	[bx].SYI_LEN,0		; a file?
	je	sin7a			; no
	cmp	[bx].SYI_OWNER,dx	; that owner's?
	jne	sin7a			; no
;
; An owner in the GDT (a library's record) is the same in every LDT.
;
	test	dl,4			; an LDT selector (or a segment)?
	jz	sin7b			; no
	cmp	[bx].SYI_LDT,cx		; in this LDT?
	jne	sin7a			; no
sin7b:	mov	[bx].SYI_LEN,0
	dec	[sym_cnt]
	jmp	sin7a
sin8:	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	pop	ax
	iret
	ASSUME	DS:CODE
;
; SYMN_SEG: AL = SYMT_*, BP = the owner (eg, the program's PSP), and CX, DX,
; and SS:DI are what the type says (see symapi.inc).  The LDTR is zero in
; real mode, and so is all that CPU returns when it's the 8086 driver.
;
sin2:	push	ax
	push	cx
	push	dx
	push	di
	mov	bx,offset sym_tab	; BX -> the entry for BASDEV's file,
	cmp	al,SYMT_DEV
	je	sin2a
	add	bx,size SYMIMG		; or the first for any other
sin2a:	sub	ax,ax
	xchg	al,[sym_pend]
	test	al,al			; is there a file to load?
	jz	sin4			; no
	sti
	push	bx
	mov	di,offset sym_buf
	mov	ah,CPU_SYSREGS
	call	cpu_call		; AX = MSW, CX = LDTR
	pop	bx
	jnc	sin3
	sub	ax,ax
	sub	cx,cx
sin3:	and	al,ADDR_SEL		; (the MSW's PE bit)
	mov	[sym_nldt],cx
	mov	[sym_own],bp
	xchg	cx,ax
	push	bp
	call	sld0			; (see sym_load)
	pop	bp
	jc	sin4
	mov	ax,[sym_new]
	mov	[sym_cur],ax
sin4:	cli
	pop	di
	pop	dx
	pop	cx
	pop	ax
	mov	bx,[sym_cur]
	test	bx,bx			; is there a file for it?
	jz	sin4c			; no
	mov	[sym_img],bx
	cmp	al,SYMT_FLAT
	je	sin5
	mov	ah,[bx].SYI_MODE
	xchg	ax,cx			; AX = segment (or selector),
	xchg	cl,ch			; CL = its ADDR_* flags, CH = SYMT_*
	cmp	ch,SYMT_DEV
	je	sin6a
	jb	sin5a			; (SYMT_SEG: segment DX is at AX)
	cmp	ch,SYMT_IMAGE
	jne	sin4c
;
; SYMT_IMAGE comes last, and by then, a program may have loaded a library,
; whose file isn't the program's (and SYMT_SEG placed the segments of both).
;
	cmp	[bx].SYI_OWNER,bp	; is the file this owner's?
	jne	sin4c			; no
;
; In real mode, a segment has no limit, but an image that's all of its
; block (see sym_prog) has the block's, which keeps the symbols of code that
; a driver or the kernel has freed away from whatever is there now.
;
	test	cl,ADDR_SEL
	jnz	sin4a
	cmp	ax,bp			; is the image its owner's block?
	jne	sin4a			; no
	push	ax
	push	cx
	xchg	cx,ax
	mov	dx,-1			; DX:CX = the block
	mov	bx,dx
	mov	di,offset sym_fname	; (which is free, with its file loaded)
	mov	ah,CPU_QUERY
	call	cpu_call
	pop	cx
	pop	ax
	jc	sin4a
	mov	dx,[sym_fname].PMB_LEN.LW
	dec	dx
	cmp	[sym_fname].PMB_LEN.HW,0; is the block less than 64K?
	jne	sin4a			; no
	mov	[sym_plim],dx
sin4a:	mov	ch,cl
	mov	bx,bp			; BX = PSP
	call	sym_prog
sin4b:	or	[sym_plim],-1
sin4c:	jmp	sin8
sin5:	push	ds
	push	ss
	pop	ds
	mov	si,di			; DS:SI -> SYMPARMS
	mov	di,offset sym_parm
	mov	cx,(size SYMPARMS) / 2
	rep	movsw
	pop	ds
	mov	dx,[sym_parm].SP_NUM
	mov	cl,ADDR_LIN
sin5a:	call	sym_place
	jmp	sin4c
;
; SYMT_DEV: one of BASDEV's drivers is at AX, and DX is the segment of what
; follows it.  Its header says which of the file's maps is its (see sdv_seg).
;
sin6a:	mov	[sym_pseg],ax
	mov	[sym_pmode],cl
	mov	[sym_bimg],bx		; (BX = sym_img)
	sub	bp,dx			; BP = 0 if DOS follows it (the last)
	push	bp
	test	cl,ADDR_SEL		; does it have a limit?
	jnz	sin6b			; yes (its selector's)
	sub	dx,ax			; DX = its length in paragraphs
;
; Only a length of less than 64K is a limit (and a DEVICE= driver is in the
; list, too, where what follows it isn't what's after it in memory).
;
	cmp	dx,1000h
	jae	sin6b
	push	cx
	mov	cl,4
	shl	dx,cl
	pop	cx
	dec	dx
	mov	[sym_plim],dx
sin6b:	xchg	bx,ax
	sub	si,si			; BX:SI -> its header
	xchg	ax,cx			; AL = ADDR_* flags
	mov	cx,size DDH
	mov	di,offset sym_fname	; (which is free, with the file loaded)
	mov	ah,CPU_RWMEM
	call	cpu_call
	jc	sin6c
	or	[sym_pnum],-1		; (the map's segment; see spl_seg)
	mov	bp,offset sdv_seg
	call	sym_walk
;
; DOS follows the last driver in its list (see symapi.inc), so a map of the
; file that has no driver by then is of one that BASDEV didn't keep (eg,
; X86DEV on an 80386), and sdx_seg removes it.
;
sin6c:	pop	cx
	test	cx,cx			; was that the last driver?
	jnz	sin6d			; no
	mov	bp,offset sdx_seg
	call	sym_walk
sin6d:	jmp	sin4b
ENDPROC	sym_int

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sdx_seg
;
; Removes this segment's map, if it's one of sym_int's file and no driver
; has the segment (see sdv_seg): the map's MD_NSEGS becomes zero, so no walk
; finds its segments, and LM doesn't list it.
;
; Inputs:
;	SI -> SEGDEF (see sym_walk)
;
; Outputs:
;	Carry clear (so the walk continues)
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	sym_int (via sym_walk)
;
DEFPROC	sdx_seg
	mov	ax,[sym_img]
	cmp	ax,[sym_bimg]		; sym_int's file?
	jne	sdx9			; no
	test	[si].SD_MODE,SD_PLACED	; does a driver have it?
	jnz	sdx9			; yes
	and	word ptr [si],0		; (sym_buf is ours to change)
	mov	di,[sym_map]
	add	di,MD_NSEGS
	mov	cx,size MD_NSEGS
	mov	al,ADDR_WRITE
	call	sym_io
sdx9:	clc
	ret
ENDPROC	sdx_seg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sdv_seg
;
; Places this segment at sym_pseg, if it's the segment of a driver whose
; header (which sym_int read into sym_fname) is the one there: its first
; symbol is the header's label, which starts with the device's name, at
; offset 0, and another symbol is the request entry that the header has (so
; that of two drivers for a device, only the one that's there matches; eg,
; CPU's 386DEV and X86DEV).
;
; Inputs:
;	SI -> SEGDEF (see sym_walk), ES = DS
;
; Outputs:
;	Carry set if it's placed (which ends the walk)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	sym_int (via sym_walk)
;
DEFPROC	sdv_seg
	mov	ax,[sym_img]
	cmp	ax,[sym_bimg]		; sym_int's file?
	jne	sdv8			; no
	call	sym_ok			; (which sets sym_w32)
	test	[si].SD_MODE,SD_PLACED	; does a driver have it already?
	jnz	sdv8			; yes
	mov	cx,[si].SD_NSYMS
	mov	bx,[si].SD_SYMS
	add	bx,[sym_seg]		; BX = offset of its table, CX = count
	jcxz	sdv8
	call	sym_ent			; DX:AX = its first symbol's value
	jc	sdv8
	or	ax,dx			; is it at the header?
	jnz	sdv8			; no
	lodsb
	cbw
	xchg	dx,ax			; DX = the label's length
	mov	di,offset sym_fname + DDH_NAME
	mov	ah,size DDH_NAME
sdv1:	cmp	byte ptr [di],' '	; the end of the device's name?
	je	sdv2			; yes
	dec	dx			; is the label that long?
	js	sdv8			; no
	cmpsb				; with the same character?
	jne	sdv8			; no
	dec	ah
	jnz	sdv1
;
; The symbols are in address order, so the search for the request entry's
; ends at the first one that's above it.
;
sdv2:	dec	cx
	jz	sdv8
	inc	bx
	inc	bx
	call	sym_ent			; DX:AX = the next symbol's value
	jc	sdv8
	test	dx,dx
	jnz	sdv8
	cmp	ax,word ptr [sym_fname].DDH_REQUEST
	jb	sdv2
	jne	sdv8			; (the header's has no symbol)
	mov	di,[sym_seg]
	mov	cx,size SEGDEF
	call	sym_rd			; SI -> the SEGDEF again
	jc	sdv8
	call	spl_seg
	stc
	ret
sdv8:	clc
	ret
ENDPROC	sdv_seg

CODE	ends

	end
