;
; BASIC-DOS NE Program Loader
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Only protected mode needs this code, so it follows dos_fault, in the part of
; the kernel's resident code that real mode doesn't keep (see set_fault).
;
	DOSPSP equ 1
	DOSFUNC equ 1
	DOSNE equ 1
	include	macros.inc
	include	bios.inc
	include	dos.inc
	include	dosapi.inc
	include	cpu.inc
	include	nemod.inc

DOS	segment word public 'CODE'

	EXTNEAR	<mem_alias,load_done,load_fail,load_le,r3_endvec>
	EXTWORD	<dos_data,scb_active>
	EXTBYTE	<def_drive,def_pathchar,prog_user,scb_locked>

	.286p
;
; While loading, a module's block holds its NE header at NEBUF, followed by
; its segment table, module reference table, and entry table, and then up to
; NE_RELMAX relocation records at a time.  The program's block is its PSP's,
; and each library has a block of its own, its record, which starts with an
; NEMOD (where the program has its PSP).
;
; Three of the header's fields are replaced as they're used: NE_CRC with the
; header's file offset, NE_LINKVER with the offset (in the block) of the
; relocation records, and the offset of each table that ne_tab reads with
; the table's offset in the block.
;
; A library is loaded once, for every program that uses it: its record stays
; in the list at ne_mods, with its tables (but not the relocation records),
; until no program uses it (see ne_drop).  Its code segments are in blocks
; that the record owns, with GDT selectors that only the kernel can write
; (and code aliases for programs; see ne_sel), and its data segments are in
; blocks with GDT selectors that programs can write, except its automatic
; data segment (DGROUP) if it's marked NEF_MULTIDATA, which each session (ie,
; each LDT) has a copy of, at the same LDT selector (see ne_inst).  The
; record lists the programs that use it by ID (see ne_who), which includes
; their LDT #.
;
NEBUF		equ	size PSP
NE_RELMAX	equ	64

NM_MAXUSERS	equ	(NEBUF - NM_USERS) / 2
	ASSERT	NEBUF,EQ,NM_SIZE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_ne
;
; In protected mode, load_program can't load an MZ program, whose relocations
; are paragraph arithmetic, but it can load an NE program, whose segment table
; gives each segment's type (code or data) and size, and whose relocations
; refer to segments by number (eg, PRIMES.EXE; see tests/misc/PRIMES.DEF).
; Each segment gets its own block, which the new PSP owns (so it's freed when
; the program ends, or by load_program if loading fails), and its own selector
; (for a code segment, the block's code alias).  The program must be marked
; NEF_PROTMODE (or be an OS/2 program, which gets OS/2's starting registers
; instead; see ne_os2), and it starts with DS and ES addressing its PSP, as
; an MZ program does.  A MOVEABLE segment is loaded like a FIXED one, since
; nothing changes a selector, and relocations can refer to a module's own
; moveable entries (see ne_own).
;
; Its relocations can also refer to functions in libraries, by ordinal (see
; ne_lib), which every program shares (see NEMOD); a library's entry point
; isn't called.
;
; load_program jumps here, and we continue at load_done (with the file closed,
; PSP_START and PSP_STACK set, ES = PSP, BX = paras for the PSP's block, and
; DX = 0) or at load_fail (with AX = error code).
;
; Inputs:
;	AX = # bytes read from the start of the file
;	BX = file handle
;	DS:DI = ES:DI -> EXE header (at NEBUF in the PSP's block)
;	SS:BP -> REG_FRAME (see load_program)
;
; Outputs:
;	None (it continues at load_done or load_fail)
;
; Modifies:
;	Any
;
; Called by:
;	load_le (via ne_mz), load_program, ne_lib (via ne_err, via ne_fail),
;	ne_load (via ne_err, via ne_fail, via ne_le, via ne_mz),
;	ne_os2 (via ne_err), ne_size (via ne_fail), ne_tab (via ne_fail)
;
DEFPROC	load_ne,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	mov	word ptr [bp].TMP_CX,0	; image can't be cached (see scb_load)
	push	bp
	mov	bp,sp
	push	ax			; (# bytes read)
	mov	ax,ds
	call	ne_who
	xchg	ax,[bp-2]		; [BP-2] = the program's ID
;
; Opening a library replaces the program's name in SCB_FILENAME, which
; load_done names the program's block with, so we save it (see ne_name).
;
	mov	si,cs:[scb_active]
	push	word ptr cs:[si].SCB_FILENAME+1
	push	word ptr cs:[si].SCB_FILENAME+3
	push	word ptr cs:[si].SCB_FILENAME+5
	push	word ptr cs:[si].SCB_FILENAME+7
	mov	dx,NEF_PROTMODE
	call	ne_load			; load the program's segments
;
; The program starts at CS:IP, which must be within a code segment, and its
; stack (SS:SP, where SP 0 means the top of the segment) must be in a data
; segment, with room below SP for the initial REG_FRAME (see load_program).
;
	mov	ax,ds:[NEBUF].NE_START._SEG
	call	ne_seg			; DS:DI -> CS's segment table entry
	jc	ne_err
	test	[di].NES_FLAGS,NESF_DATA; is it a code segment?
	jnz	ne_err			; no
	mov	ax,[di].NES_SIZE
	lsl	cx,ax			; CX = limit of segment
	cmp	ds:[NEBUF].NE_START._OFF,cx
	ja	ne_err			; IP isn't in it (its IRET would fault)
	call	mem_alias		; AX = its code alias
	jc	ne_fail
	mov	ds:[PSP_START]._SEG,ax
	mov	ax,ds:[NEBUF].NE_START._OFF
	mov	ds:[PSP_START]._OFF,ax
	mov	ax,ds:[NEBUF].NE_STACKPTR._SEG
	call	ne_seg			; DS:DI -> SS's segment table entry
	jc	ne_err
	test	[di].NES_FLAGS,NESF_DATA; is it a data segment?
	jz	ne_err			; no
	mov	ax,[di].NES_SIZE
	mov	ds:[PSP_STACK]._SEG,ax
	lsl	cx,ax			; CX = limit of segment
	mov	ax,ds:[NEBUF].NE_STACKPTR._OFF
	test	ax,ax			; SP zero?
	jnz	ne1			; no
	mov	ax,cx
	inc	ax			; AX = top of segment
ne1:	mov	ds:[PSP_STACK]._OFF,ax
	dec	ax			; AX = offset of top byte of stack
	cmp	ax,cx			; within the segment?
	ja	ne_err			; no
	cmp	ax,size REG_FRAME + 3	; with room for REG_FRAME and a zero?
	jb	ne_err			; no
	call	ne_os2			; (an OS/2 program starts in DOSCALLS)
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the file
	jc	ne_fail
	call	ne_name			; restore the program's name
	mov	sp,bp
	pop	bp
	push	ds
	pop	es			; ES = PSP
	mov	bx,size PSP SHR 4	; BX = paras for the PSP's block
	sub	dx,dx			; DX = 0 (no heap to zero)
	jmp	load_done
;
; A program (not a library) whose new header isn't an NE header may have an
; LE header (see leload.asm).
;
ne_le:	test	dh,NEF_LIBRARY SHR 8	; a library?
	jnz	ne_err			; yes
	jmp	load_le
;
; Every failure, in any of our procedures, ends up here (ne_mz if the file
; has no NE or LE header, so it's a real-mode program, which COMMAND reports
; as one that a V86 machine can run; ne_err if it's anything else we can't
; load; and ne_fail with an error code in AX), where the program stops using
; the libraries it loaded (which frees any that no other program uses, so
; neither DS nor ES can stay a library's).
;
	DEFLBL	ne_mz,near
	mov	ax,ERR_BADMODE
	jmp	short ne_fail
ne_err:	mov	ax,ERR_BADFORMAT	; COMMAND reports "Unable to load X"
ne_fail:
	push	ax
	mov	ax,[bp-2]		; AX = the program's ID
	call	ne_drop
	pop	ax
	mov	ds,cs:[dos_data]
	push	ds
	pop	es
	mov	sp,bp
	pop	bp
	jmp	load_fail
ENDPROC	load_ne

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_load
;
; Loads a module (the program, or a library that it or another library
; imports from): resizes the module's block to hold its tables, allocates and
; zeroes a block for each segment, loads the libraries it refers to (see
; ne_lib), and then reads each segment's data and applies its relocations.
; Any failure continues at ne_err or ne_fail (see load_ne), which discard our
; stack.
;
; Inputs:
;	AX = # bytes read from the start of the file
;	BX = file handle
;	DX = the NE_FLAGS it must have (of those we check)
;	DS = module's block, with the file's EXE header at NEBUF
;	SS:BP -> load_ne's frame
;
; Outputs:
;	None (a failure continues at ne_err or ne_fail)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	load_ne, ne_lib
;
DEFPROC	ne_load
	mov	si,NEBUF		; DS:SI -> EXE header
	cmp	ax,EXE_NEHDR + 4	; did we read the NE header's offset?
	jb	ne_mz			; no
	cmp	[si].EXE_OFFRELOC,EXE_NEHDR + 4
	jb	ne_mz			; there's no NE header
	push	dx
	mov	ax,[si+EXE_NEHDR]._OFF
	mov	dx,[si+EXE_NEHDR]._SEG	; DX:AX = file offset of NE header
	push	dx
	push	ax
	mov	cx,size NEHDR
	call	ne_read			; read the NE header
	pop	[si].NE_CRC._OFF
	pop	[si].NE_CRC._SEG	; NE_CRC = file offset of NE header
	pop	dx
	jc	ne_mz			; there's none (the file's too short)
	cmp	[si].NE_SIG,SIG_NE	; is it an NE header?
	jne	ne_le			; no
	mov	cx,[si].NE_FLAGS
	and	cx,NEF_PROTMODE OR NEF_SELFLOAD OR NEF_ERRORS OR NEF_LIBRARY
	cmp	cx,dx			; the right kind, and nothing we lack?
	jne	nl0a			; no (unless it's an OS/2 module)
nl0:	mov	cx,[si].NE_NSEGS	; CX = # segments
	jcxz	ne_err			; there are none
	cmp	cx,1F00h		; too many (for a block)?
	jae	ne_err			; yes
	shl	cx,3			; CX = size of segment table
;
; Resize the block (for the program, the largest available, which must
; shrink before we can allocate anything; see load_program) to what we'll
; read into it: the three tables and NE_RELMAX relocation records.
;
	mov	di,NEBUF + size NEHDR + NE_RELMAX*(size NEREL) + 15
	add	di,cx
	mov	ax,[si].NE_NMODS
	add	ax,ax			; AX = size of module reference table
	jc	ne_err
	add	di,ax
	jc	ne_err
	add	di,[si].NE_ENTLEN
	jc	ne_err			; the tables don't fit in a block
	call	ne_size			; resize the block to DI bytes
	jmp	short nl0d
;
; An OS/2 module needn't be marked NEF_PROTMODE, and its NE_OS is NEOS_OS2
; or, from a linker that didn't set NE_OS (eg, the linker of every OS/2 1.0
; program), zero.  In a module whose NE_OS is NEOS_OS2, NEF_SELFLOAD
; is OS/2's bit for a "bound" program (one whose stub runs it on DOS, too).
;
nl0a:	or	cl,NEF_PROTMODE
	cmp	[si].NE_OS,NEOS_OS2	; is it an OS/2 module?
	ja	nl0c			; no
	jb	nl0b			; perhaps
	and	ch,NOT (NEF_SELFLOAD SHR 8)
nl0b:	cmp	cx,dx			; is that all it lacked?
	je	nl0			; yes
nl0c:	jmp	ne_err
nl0d:
	mov	si,NEBUF + size NEHDR	; DS:SI -> segment table
	mov	di,NEBUF + NE_SEGTAB
	call	ne_tab			; read the segment table
	mov	cx,ds:[NEBUF].NE_NMODS
	shl	cx,1
	mov	di,NEBUF + NE_MODTAB
	call	ne_tab			; read the module reference table
	mov	cx,ds:[NEBUF].NE_ENTLEN
	mov	di,NEBUF + NE_ENTTAB
	call	ne_tab			; read the entry table
	mov	ds:[NEBUF].NE_LINKVER,si; NE_LINKVER -> relocation records
;
; Allocate a block for each segment (DGROUP's includes its heap and stack;
; see ne_alloc), zero it, and replace the segment's size in the table with
; its selector.
;
	mov	si,NEBUF + size NEHDR	; DS:SI -> segment table
	mov	cx,ds:[NEBUF].NE_NSEGS
	sub	dx,dx			; DX = segment #
nl1:	inc	dx
	test	[si].NES_FLAGS,NESF_ITERATED
	jnz	nl3			; (not supported)
	push	cx
	push	bx
	mov	ax,[si].NES_SIZE
	cmp	ax,1
	sbb	cx,cx
	neg	cx			; CX:AX = size (0 means 64K)
	cmp	dx,ds:[NEBUF].NE_AUTODATA
	jne	nl1a
	add	ax,ds:[NEBUF].NE_HEAP
	adc	cx,0
	add	ax,ds:[NEBUF].NE_STACK
	adc	cx,0			; CX:AX = size of DGROUP
nl1a:	add	ax,15
	adc	cx,0
	shr	ax,4
	shl	cx,12
	or	ax,cx			; AX = paras
	cmp	ax,1000h		; more than 64K?
	ja	nl3			; yes
	xchg	bx,ax			; BX = paras
	call	ne_alloc		; AX = new selector
	jc	nl3a
	mov	[si].NES_SIZE,ax
	mov	es,ax
	sub	di,di
	mov	cx,bx
	shl	cx,3			; CX = # words in block
	sub	ax,ax
	rep	stosw			; zero the block
	pop	bx
	pop	cx
	add	si,size NESEG
	loop	nl1
;
; Load each library that the module refers to (unless it's already loaded),
; now that the module's own segments have selectors, in case a library
; refers back to it.
;
	mov	cx,ds:[NEBUF].NE_NMODS
	jcxz	nl4			; it has no module references
	mov	si,ds:[NEBUF].NE_MODTAB	; DS:SI -> module references
nl2:	call	ne_lib			; replace the reference with a block
	inc	si
	inc	si
	loop	nl2
	jmp	short nl4
nl3:	jmp	ne_err
nl3a:	jmp	ne_fail
;
; Read each segment's data (if any) into its block, followed by its
; relocation records (if any), and apply them.
;
nl4:	mov	si,NEBUF + size NEHDR	; DS:SI -> segment table
	mov	cx,ds:[NEBUF].NE_NSEGS
nl5:	push	cx
	mov	ax,[si].NES_SECTOR
	test	ax,ax			; any data?
	jz	nl8			; no
	mov	cx,ds:[NEBUF].NE_SHIFT
	test	cx,cx
	jnz	nl6
	mov	cl,9			; (a shift of 0 means 9)
nl6:	sub	dx,dx
nl6a:	shl	ax,1
	rcl	dx,1
	loop	nl6a			; DX:AX = file offset of data
	mov	cx,[si].NES_LENGTH	; CX = length of data
	jcxz	nl3			; (64K of data isn't supported)
	mov	di,[si].NES_SIZE
	lsl	di,di			; DI = limit of segment
	dec	cx
	cmp	cx,di			; does the data fit?
	ja	nl3			; no
	inc	cx
	push	ds
	push	si
	mov	ds,[si].NES_SIZE
	sub	si,si			; DS:SI -> segment
	call	ne_read			; read its data
	pop	si
	pop	ds
	jc	nl3a
	test	[si].NES_FLAGS,NESF_RELOCS
	jz	nl8
	mov	es,[si].NES_SIZE	; ES = segment
	push	si
	mov	si,ds:[NEBUF].NE_LINKVER; DS:SI -> relocation records
	mov	cx,2
	call	ne_next			; read the # of records
	jc	nl3a
	mov	cx,[si]			; CX = # of records
nl7:	jcxz	nl7b
	push	cx
	cmp	cx,NE_RELMAX
	jb	nl7a
	mov	cx,NE_RELMAX
nl7a:	push	cx
	shl	cx,3
	call	ne_next			; read up to NE_RELMAX records
	pop	cx
	jc	nl3a
	call	ne_fix			; and apply them
	jc	nl3
	mov	si,ds:[NEBUF].NE_LINKVER
	pop	cx
	sub	cx,NE_RELMAX		; any more records?
	ja	nl7			; yes
nl7b:	pop	si
nl8:	pop	cx
	add	si,size NESEG
	loop	nl5
	ret
ENDPROC	ne_load

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_lib
;
; Replaces a module reference with the record of the library that it names
; (see NEMOD), which the program joins as a user, if it's loaded already (see
; ne_join), or otherwise, loads.  A library is a file with the module's name
; and a DLL extension, in the directory that a "LIBPATH=" line in CONFIG.BD
; names (lib_path, which sysinit sets), or by default, BD\DLL on the system
; drive (see def_drive; eg, DOSCALLS is C:\BD\DLL\DOSCALLS.DLL), that's
; marked NEF_PROTMODE and NEF_LIBRARY.  Any
; failure continues at ne_err or ne_fail (see load_ne).
;
; Inputs:
;	BX = file handle
;	DS:SI -> module reference (DS = module's block)
;	SS:BP -> load_ne's frame
;
; Outputs:
;	[SI] = library's record
;
; Modifies:
;	AX, DX, DI, ES
;
; Called by:
;	ne_load
;
DEFPROC	ne_lib
	push	bx
	push	cx
	push	si
	mov	ax,[si]
	add	ax,ds:[NEBUF].NE_IMPTAB
	sub	dx,dx
	add	ax,ds:[NEBUF].NE_CRC._OFF
	adc	dx,ds:[NEBUF].NE_CRC._SEG
	mov	si,ds:[NEBUF].NE_LINKVER
	mov	cx,size NM_NAME
	call	ne_read			; read the name (where records go)
	jc	nb1b
	mov	cl,[si]			; CX = length of name (CH is zero)
;
; A module's name is also its file's, so it can't be longer than 8.
;
	cmp	cl,size NM_NAME - 1
	ja	nb1a
	inc	cx			; CX = length with the length byte
	call	ne_find			; ES = its record, if it's loaded
	jne	nb2			; it isn't
	mov	ax,[bp-2]		; AX = the program's ID
	call	ne_join			; so the program joins it
	jc	nb1b
	jmp	nb7
nb1a:	jmp	ne_err
nb1b:	jmp	ne_fail
;
; Allocate a record, with room for the file's EXE header (ne_load resizes
; it), and zero its NEMOD; its first user is the program.
;
nb2:	push	cx
	push	si
	mov	ax,CPU_ALLOC SHL 8	; AL = 0 (a GDT data selector)
	mov	bx,MCBOWNER_SYSTEM
	sub	si,si
	mov	di,NEBUF + EXE_NEHDR + 4; SI:DI = length
	call	far ptr DDINT_CPU	; AX = new selector
	pop	si
	pop	cx
	jc	nb1b
	mov	es,ax
	sub	di,di
	push	cx
	mov	cx,NEBUF / 2
	sub	ax,ax
	rep	stosw
	mov	di,NM_NAME
	pop	cx
	push	cx
	push	si
	rep	movsb			; NM_NAME
	mov	si,NM_NAME + 1
	mov	ax,(CPU_SETBLK SHL 8) OR MCBTYPE_NONE
	mov	cx,es
	mov	dx,-1			; DX:CX = the record
	call	far ptr DDINT_CPU	; name it, for MEM (BX = its owner)
	mov	ax,[bp-2]
	mov	es:[NM_USERS],ax
	inc	es:[NM_NUSERS]		; the program is its first user
	mov	di,offset ne_mods
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	ax,es
	xchg	ax,[di]
	mov	es:[NM_NEXT],ax		; and it goes first in the list
	mov	di,NM_PATH
	mov	dl,[def_pathchar]
	mov	si,offset lib_path
	cmp	byte ptr [si],0		; did a LIBPATH line name a directory?
	jne	nb3			; yes
	mov	al,[def_drive]
	add	al,'A'
	mov	ah,':'
	stosw
	mov	si,offset LIB_DIR	; no, so it's the system drive's
nb3:	lodsb
	cmp	al,'\'
	jne	nb3a
	mov	al,dl			; (the system's path character)
nb3a:	stosb
	test	al,al
	jnz	nb3
	dec	di			; ES:DI -> the directory's null
	cmp	es:[di-1],dl		; does it end with a path character?
	je	nb3b			; yes
	mov	al,dl
	stosb
nb3b:	pop	ds
	ASSUME	DS:NOTHING
	pop	si
	pop	cx
	inc	si
	dec	cx
	rep	movsb
	mov	ax,'D.'
	stosw
	mov	ax,'LL'
	stosw
	sub	ax,ax
	stosb				; (eg, "C:\BD\DLL\DOSCALLS.DLL")
	push	ds
	push	es
	pop	ds			; DS = library's record
	mov	dx,NM_PATH
	mov	ah,DOS_HDL_OPEN
	int	21h			; open the file (AL = 0: read-only)
	jc	nb8
	xchg	bx,ax			; BX = file handle
	mov	si,NEBUF
	mov	cx,EXE_NEHDR + 4
	call	ne_next			; read the EXE header
	jc	nb9
	cmp	[si].EXE_SIG,SIG_EXE
	jne	nb8
	mov	dx,NEF_PROTMODE OR NEF_LIBRARY
	call	ne_load			; load the library's segments
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the file
;
; If each session has its own DGROUP, the one we loaded (into this session's
; copy, before any program could change it) becomes the template that
; others' copies start from (see ne_inst).
;
	mov	ax,ds:[NM_TILE]
	test	ax,ax			; a DGROUP for each session?
	jz	nb6			; no
	lsl	di,ax			; DI = its limit
	push	ax
	add	di,1
	mov	si,0
	adc	si,si			; SI:DI = its length
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_HIGH
	mov	bx,ds			; (the record owns it)
	call	far ptr DDINT_CPU	; AX = template (a GDT data selector)
	pop	si
	jc	nb9
	mov	ds:[NM_TMPL],ax
	call	ne_copy			; copy the DGROUP to it
;
; Its relocation records aren't needed anymore, only its tables.
;
nb6:	mov	di,ds:[NEBUF].NE_LINKVER
	call	ne_size			; resize the record to DI bytes
	mov	ax,ds			; AX = library's record
	pop	ds
	jmp	short nb7a
nb7:	mov	ax,es			; AX = library's record
nb7a:	pop	si
	mov	[si],ax
	pop	cx
	pop	bx
	ret
nb8:	jmp	ne_err
nb9:	jmp	ne_fail
ENDPROC	ne_lib
;
; The libraries' directory: lib_path is a "LIBPATH=" line's (null-terminated,
; and empty if there's none; lib_end is its last byte, which stays null), and
; LIB_DIR is the default, on the system drive; ne_mods is the first library's
; record (see NEMOD), or 0 if none is loaded.
;
	DEFLBL	lib_path,byte
	db	31 dup (0)
	DEFLBL	lib_end,byte
	db	0
LIB_DIR	db	"\BD\DLL",0
	DEFLBL	ne_mods,word
	dw	0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_find
;
; Finds the record of a library that's loaded (see NEMOD), by its name; with
; AX = a program's ID, only one that the program uses.
;
; Inputs:
;	DS:SI -> module name (a length byte and the name)
;	CX = its length, with the length byte
;	AX = a program's ID (ne_uses only)
;
; Outputs:
;	ZF set if found: ES = its record
;
; Modifies:
;	AX (ne_find only), DI, ES
;
; Called by:
;	ne_lib, ne_os2 (via ne_uses)
;
DEFPROC	ne_find
	sub	ax,ax
	DEFLBL	ne_uses,near
	mov	es,cs:[dos_data]
	mov	di,offset ne_mods	; ES:DI -> the first record
nf0:	mov	es,es:[di]
	push	es
	pop	di			; (ES = 0 if no more records)
	test	di,di			; any more?
	jz	nf0b			; no
	push	cx
	push	si
	mov	di,NM_NAME
	repe	cmpsb			; is this the library?
	pop	si
	pop	cx
	jne	nf0a			; no
	test	ax,ax			; does it matter who uses it?
	jz	nf0c			; no (and ZF is set)
	call	ne_user			; does the program use it?
	je	nf0c			; yes
nf0a:	sub	di,di			; ES:DI -> NM_NEXT
	jmp	nf0
nf0b:	inc	di			; (ZF is clear)
nf0c:	ret
ENDPROC	ne_find

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_user
;
; Finds a program's ID among a library's users.
;
; Inputs:
;	AX = program's ID
;	ES = library's record
;
; Outputs:
;	ZF set if found: ES:DI -> the word after it
;
; Modifies:
;	DI
;
; Called by:
;	ne_drop, ne_find, ne_join
;
DEFPROC	ne_user
	push	cx
	mov	di,NM_USERS
	mov	cx,es:[NM_NUSERS]
	jcxz	nu8
	repne	scasw			; (ZF is set if found)
	jmp	short nu9
nu8:	inc	cx			; (ZF is clear)
nu9:	pop	cx
	ret
ENDPROC	ne_user

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_join
;
; Makes a program a user of a library that's loaded, and of each library that
; it uses, unless the program uses it already (eg, a library that's loading
; for the program).  If the program's session has no copy of the library's
; DGROUP yet, it gets one (see ne_inst).
;
; Inputs:
;	AX = program's ID
;	ES = library's record
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, AX = error code
;
; Modifies:
;	AX
;
; Called by:
;	ne_join, ne_lib
;
DEFPROC	ne_join
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	pop	ds			; DS = library's record
	call	ne_user			; does the program use it already?
	je	nj9			; yes (and carry is clear)
	mov	bx,ds:[NM_NUSERS]
	cmp	bx,NM_MAXUSERS		; is there room for another user?
	jae	nj8			; no
	cmp	ds:[NM_TILE],0		; a DGROUP for each session?
	je	nj3			; no
	mov	cx,bx
	mov	si,NM_USERS + 1
nj1:	cmp	[si],ah			; is a user in the same LDT?
	je	nj3			; yes, so the session has a copy
	inc	si
	inc	si
	loop	nj1
	push	ax
	mov	si,ds:[NM_TMPL]
	call	ne_inst			; AX = its copy (this session's)
	pop	cx
	jc	nj9
	xchg	ax,cx			; AX = program's ID
nj3:	mov	bx,ds:[NM_NUSERS]
	add	bx,bx
	mov	ds:[NM_USERS+bx],ax
	inc	ds:[NM_NUSERS]
	mov	cx,ds:[NEBUF].NE_NMODS
	jcxz	nj9			; it uses no other libraries (no carry)
	mov	si,ds:[NEBUF].NE_MODTAB	; DS:SI -> the libraries' records
nj4:	mov	es,[si]
	call	ne_join			; join each one
	jc	nj9
	inc	si
	inc	si
	loop	nj4
	jmp	short nj9
nj8:	mov	ax,ERR_NOMEMORY
	stc
nj9:	push	ds
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	ne_join

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_drop
;
; Removes a program from the users of every library it uses (when it ends, or
; fails to load); its session's copy of a library's DGROUP is freed with its
; last user in the session (see ne_inst), and a library with no users is
; freed, with every block its record owns, and its functions' call gates (see
; ne_imp).  The session must be the active one (its LDT is the one with its
; copies).
;
; Inputs:
;	AX = program's ID
;
; Outputs:
;	None
;
; Modifies:
;	BX, CX, DX, SI, DI, DS, ES (which can't still be a freed record)
;
; Called by:
;	load_ne (via ne_fail), ne_end
;
DEFPROC	ne_drop
	mov	ds,cs:[dos_data]
	mov	bx,offset ne_mods	; DS:BX -> the first record
nd1:	mov	cx,[bx]			; CX = next record
	jcxz	nd9			; there's none
	mov	es,cx
	call	ne_user			; does the program use it?
	je	nd2b			; yes
nd8:	push	es
	pop	ds
	mov	bx,NM_NEXT		; DS:BX -> the next record
	jmp	nd1
nd9:	ret
nd2b:	dec	es:[NM_NUSERS]
	mov	si,es:[NM_NUSERS]
	add	si,si
	mov	dx,es:[NM_USERS+si]
	mov	es:[di-2],dx		; the last user takes this one's place
	mov	dx,es:[NM_TILE]
	test	dx,dx			; a DGROUP for each session?
	jz	nd3			; no
	mov	cx,es:[NM_NUSERS]
	jcxz	nd2a
	mov	si,NM_USERS + 1
nd2:	cmp	es:[si],ah		; is a user in the same LDT?
	je	nd3			; yes, so the session's copy stays
	inc	si
	inc	si
	loop	nd2
nd2a:	push	ax
	push	bx
	mov	cx,dx
	mov	dx,-1			; DX:CX = this session's copy
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU	; free it
	mov	bx,es:[NM_TILE]
	mov	cx,1
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU	; and its tile (here)
	pop	bx
	pop	ax
nd3:	cmp	es:[NM_NUSERS],0	; any users left?
	jne	nd8			; yes
	mov	cx,es:[NM_NEXT]
	mov	[bx],cx			; take the record out of the list
	push	ax
	push	bx
	push	ds
	push	es
	pop	ds
	mov	si,ds:[NEBUF].NE_ENTTAB	; DS:SI -> entry table
	mov	di,si
	add	di,ds:[NEBUF].NE_ENTLEN	; DI -> end of entry table
nd4:	cmp	si,di			; any more bundles?
	jae	nd7			; no
	lodsw				; AL = # of ordinals, AH = their type
	mov	cl,al
	mov	ch,0
	jcxz	nd7			; no more bundles
	test	ah,ah			; are the ordinals unused?
	jz	nd4			; yes
	sub	dx,dx			; DX = 0 for fixed entries
	inc	ah			; moveable entries?
	jnz	nd5			; no
	mov	dl,3			; DX = 3 (see ne_imp)
nd5:	test	byte ptr [si],NEEF_GATE	; does this one have a gate?
	jz	nd6			; no
	push	cx
	push	dx
	mov	bx,dx
	mov	bx,[bx+si+1]
	mov	cx,1
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU	; free it
	pop	dx
	pop	cx
nd6:	add	si,3
	add	si,dx
	loop	nd5
	jmp	nd4
nd7:	pop	ds
	mov	bx,es			; BX = the record
	push	ds
	pop	es
	mov	ah,CPU_FREEALL
	call	far ptr DDINT_CPU	; free the blocks it owns
	mov	cx,bx
	mov	dx,-1
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU	; and the record
	pop	bx
	pop	ax
	jmp	nd1
ENDPROC	ne_drop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_end
;
; When a program ends (see psp_term, which calls it through end_hook in
; protected mode), it stops using its libraries (see ne_drop); a ring 3
; program's RVECs are freed, too (see r3_endvec).
;
; Inputs:
;	DS = DOS
;	ES = PSP
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	psp_term (via end_hook)
;
DEFPROC	ne_end,DOS
	ASSUME	DS:DOS, ES:NOTHING
	pusha
	push	ds
	push	es
	mov	ax,es
	call	ne_who			; AX = the program's ID
	inc	[scb_locked]		; (the list mustn't change under us)
	call	ne_drop
	mov	ds,cs:[dos_data]
	dec	[scb_locked]
	pop	es
	pop	ds
	popa
	cmp	[prog_user],0		; ring 3 programs?
	je	ne9			; no
	jmp	r3_endvec
ne9:	ret
ENDPROC	ne_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_who
;
; Returns a program's ID, which is what CPU stores as the owner of a ring 3
; program's blocks (see enc_owner): 80h plus the active session's LDT # (see
; SCB_LDT), and the PSP's descriptor index, which ring 0 programs (whose PSPs
; are GDT selectors, and whose sessions all have LDT 0) have, too.
;
; Inputs:
;	AX = PSP
;
; Outputs:
;	AX = program's ID
;
; Modifies:
;	AX
;
; Called by:
;	load_ne, ne_end
;
DEFPROC	ne_who
	push	bx
	shr	ax,3			; AL = descriptor index
	mov	bx,cs:[scb_active]
	mov	ah,cs:[bx].SCB_LDT
	or	ah,80h			; AH = 80h + LDT #
	pop	bx
	ret
ENDPROC	ne_who

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_name
;
; Puts the program's name (which load_ne saved in its frame) back in
; SCB_FILENAME.
;
; Inputs:
;	SS:BP -> load_ne's frame
;
; Outputs:
;	None
;
; Modifies:
;	AX, SI, DI, ES
;
; Called by:
;	load_ne
;
DEFPROC	ne_name
	mov	es,cs:[dos_data]
	mov	di,es:[scb_active]
	add	di,SCB_FILENAME + 1	; ES:DI -> the name
	mov	si,-4
nn0:	mov	ax,[bp+si]
	stosw
	dec	si
	dec	si
	cmp	si,-10			; was that the last word?
	jae	nn0			; no
	ret
ENDPROC	ne_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_alloc
;
; Allocates a block for a module's segment: for the program, from DOS (so its
; PSP owns it), and for a library, from CPU, owned by the library's record (so
; that it can free them all; see ne_drop).  A library's code segment gets a
; GDT selector that only the kernel can use (a program uses its code alias;
; see ne_sel), its data segments get GDT selectors that programs can use, and
; a DGROUP marked NEF_MULTIDATA gets a copy for each session (see ne_inst).
;
; Inputs:
;	BX = paras
;	DX = segment #
;	DS:SI -> segment table entry (DS = module's block)
;
; Outputs:
;	Carry clear if successful, AX = selector; otherwise, carry set, AX =
;	error code
;
; Modifies:
;	AX
;
; Called by:
;	ne_load
;
DEFPROC	ne_alloc
	test	byte ptr ds:[NEBUF].NE_FLAGS+1,NEF_LIBRARY SHR 8
	jnz	na1
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_HIGH
	int	21h
	ret
na1:	push	bx
	push	cx
	push	dx
	push	si
	push	di
	mov	al,MEMF_HIGH		; (AL = flags for a code segment)
	test	[si].NES_FLAGS,NESF_DATA
	jz	na3
	cmp	dx,ds:[NEBUF].NE_AUTODATA
	jne	na2
	test	byte ptr ds:[NEBUF].NE_FLAGS,NEF_MULTIDATA
	jz	na2
	sub	si,si
	call	ne_inst			; AX = this session's copy
	jmp	short na9
na2:	or	al,cs:[prog_user]	; (and for a data segment)
na3:	sub	si,si
	call	ne_len			; SI:DI = length
	mov	ah,CPU_ALLOC
	mov	bx,ds			; (the record owns it)
	call	far ptr DDINT_CPU	; AX = selector
na9:	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	ne_alloc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_inst
;
; Gives the active session a copy of a library's DGROUP (when it's marked
; NEF_MULTIDATA): a block owned by the library's record, mapped by the
; library's tile (see MEMF_TILE), an LDT selector reserved in every LDT, so
; that the library's code (which every program shares) finds its session's
; copy of DGROUP at the same selector in every session.  The first copy (with
; no tile yet) is where ne_load loads DGROUP, and it becomes the template for
; the others (see ne_lib).
;
; Inputs:
;	BX = paras (for the first copy)
;	SI = 0 (for the first copy), or the template
;	DS = library's record
;
; Outputs:
;	Carry clear if successful, AX = the tile; otherwise, carry set, AX =
;	error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	ne_alloc, ne_join
;
DEFPROC	ne_inst
	call	ne_len			; SI:DI = length (or the template's)
	push	si
	push	di
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_NONE OR MEMF_HIGH
	mov	bx,ds			; (the record owns it)
	call	far ptr DDINT_CPU	; DX:CX = its address
	pop	di
	pop	si
	jc	ny9
	mov	al,cs:[prog_user]
	or	al,MEMF_TILE OR MEMF_LDT
	mov	bx,ds:[NM_TILE]		; BX = the tile (0 for the first copy)
	mov	ah,CPU_MAP
	push	cx
	push	dx
	call	far ptr DDINT_CPU	; AX = the tile
	pop	dx
	pop	cx
	jc	ny8
	mov	ds:[NM_TILE],ax
	mov	si,ds:[NM_TMPL]		; is there a template?
	test	si,si
	jz	ny9			; no (and carry is clear)
;
; ne_copy copies one segment (SI) to another of the same size (AX).
;
	DEFLBL	ne_copy,near
	push	ax
	push	ds
	push	es
	mov	es,ax
	mov	ds,si
	lsl	cx,si
	shr	cx,1
	inc	cx			; CX = # of words
	sub	si,si
	sub	di,di
	rep	movsw
	pop	es
	pop	ds
	pop	ax
	clc
	ret
ny8:	push	ax
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU	; free the block
	pop	ax
	stc
ny9:	ret
ENDPROC	ne_inst

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_len
;
; Returns the length of a block: of BX paras, or with SI non-zero, of the
; segment that SI is a selector for.
;
; Inputs:
;	BX = paras, SI = 0; or SI = selector
;
; Outputs:
;	SI:DI = length
;
; Modifies:
;	SI, DI
;
; Called by:
;	ne_alloc, ne_inst
;
DEFPROC	ne_len
	test	si,si			; a selector?
	jnz	nn1			; yes
	mov	di,bx
	shl	di,4
	mov	si,bx
	shr	si,12			; SI:DI = BX * 16
	ret
nn1:	lsl	di,si			; DI = its limit
	add	di,1
	mov	si,0
	adc	si,si			; SI:DI = limit + 1
	ret
ENDPROC	ne_len

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_size
;
; Resizes a module's block to DI bytes: the program's (its PSP's) with DOS,
; and a library's record with CPU (since the system owns it).  Any failure
; continues at ne_fail (see load_ne).
;
; Inputs:
;	DI = # bytes
;	DS = module's block
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI, ES
;
; Called by:
;	ne_lib, ne_load
;
DEFPROC	ne_size
	push	bx
	push	cx
	push	dx
	push	si
	test	byte ptr ds:[NEBUF].NE_FLAGS+1,NEF_LIBRARY SHR 8
	jnz	nz1
	mov	bx,di
	shr	bx,4			; BX = paras
	push	ds
	pop	es
	mov	ah,DOS_MEM_REALLOC
	int	21h			; resize ES to BX paras
	jmp	short nz9
nz1:	sub	si,si			; SI:DI = length
	mov	cx,ds
	mov	dx,-1			; DX:CX = the record
	mov	ah,CPU_REALLOC
	call	far ptr DDINT_CPU	; (which can move it, but not DS)
nz9:	pop	si
	pop	dx
	pop	cx
	pop	bx
	jc	nz8
	ret
nz8:	jmp	ne_fail
ENDPROC	ne_size

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_tab
;
; Reads one of a module's tables into its block, and replaces the table's
; offset in the NE header with its offset in the block.  A failure continues
; at ne_fail (see load_ne).
;
; Inputs:
;	BX = file handle
;	CX = size of table
;	DS:SI -> where to read it (DS = module's block)
;	DS:DI -> the table's offset in the NE header
;
; Outputs:
;	SI -> end of the table
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	ne_load
;
DEFPROC	ne_tab
	mov	ax,si
	xchg	ax,[di]			; AX = offset from the NE header
	sub	dx,dx
	add	ax,ds:[NEBUF].NE_CRC._OFF
	adc	dx,ds:[NEBUF].NE_CRC._SEG
	push	cx
	call	ne_read
	pop	cx
	jc	nt9
	add	si,cx
	ret
nt9:	jmp	ne_fail
ENDPROC	ne_tab

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_fix
;
; Applies relocation records to a segment, as ne_load requires: each record's
; target must be an internal reference or a library's function (by ordinal),
; and its source must be a selector, a 32-bit pointer, or an offset.
;
; Inputs:
;	CX = # of records
;	DS:SI -> records (DS = module's block)
;	ES = segment
;
; Outputs:
;	Carry clear if successful, set if not
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	ne_load
;
DEFPROC	ne_fix
	push	bx
	push	bp
	mov	bx,es
	lsl	bx,bx			; BX = limit of segment
;
; A record with both target type bits set is an operating system fixup, which
; marks a floating-point instruction for a system that would replace it with
; a call to an emulator; it's skipped, as OS/2 skips it.
;
nf1:	mov	al,[si].NER_FLAGS
	and	al,NERF_TARGET
	cmp	al,NERF_TARGET		; an operating system fixup?
	je	nf6b			; yes
	mov	al,[si].NER_TYPE
	cmp	al,NERT_SEL
	je	nf2
	cmp	al,NERT_FAR
	je	nf2
	cmp	al,NERT_OFF
	jne	nf8			; unsupported source type
nf2:	mov	al,[si].NER_FLAGS
	and	al,NERF_TARGET
	jz	nf2a			; an internal reference
	cmp	al,NERF_ORDINAL		; a library's function, by ordinal?
	jne	nf8			; no
	call	ne_imp			; AX:DX = target
	jmp	short nf2b
nf2a:	call	ne_own			; AX:DX = target
nf2b:	jc	nf8
	mov	di,[si].NER_SOURCE	; ES:DI -> first source
	mov	bp,8000h		; BP = most sources a segment can have
nf3:	push	cx
	mov	cx,1
	cmp	[si].NER_TYPE,NERT_FAR
	jne	nf4
	mov	cl,3
nf4:	add	cx,di			; CX = offset of source's last byte
	jc	nf7
	cmp	cx,bx			; within the segment?
	ja	nf7			; no
	mov	cx,es:[di]		; CX = offset of next source
	test	[si].NER_FLAGS,NERF_ADDITIVE
	jz	nf5
	add	dx,cx			; add the target offset to the source
	mov	cx,-1			; (and there's no next source)
nf5:	cmp	[si].NER_TYPE,NERT_SEL
	je	nf6
	mov	es:[di],dx		; store the offset
	cmp	[si].NER_TYPE,NERT_OFF
	je	nf6a
	inc	di
	inc	di
nf6:	mov	es:[di],ax		; store the selector
nf6a:	mov	di,cx			; ES:DI -> next source
	pop	cx
	cmp	di,-1			; any more sources?
	je	nf6b			; no
	dec	bp			; too many?
	jnz	nf3			; no
	jmp	short nf8
nf6b:	add	si,size NEREL
	loop	nf1
	jmp	short nf9		; (carry is clear)
nf7:	pop	cx
nf8:	stc
nf9:	pop	bp
	pop	bx
	ret
ENDPROC	ne_fix

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_imp
;
; Returns the address of the library function that a relocation record
; refers to: the record has a module reference # (ne_lib has replaced that
; reference with the library's block) and the function's ordinal, which the
; library's entry table must list as an exported entry.  A function in an
; IOPL segment whose code runs at ring 2 (see ne_sel) gets a call gate, which
; copies the entry's NEEF_WORDS parameter words to the session's ring 2 stack
; (see MEMF_GATE); its selector replaces the entry's offset (NEEF_GATE), for
; any other program that imports it, until ne_drop frees the library.
;
; A moveable entry (in a bundle of type FFh, which LINK produces for an IOPL
; segment, even a FIXED one) has 6 bytes, not 3: its flags, an INT 3Fh, its
; segment #, and its offset, so DI+1 addresses either kind's offset.
;
; ne_own returns the address that an internal reference refers to: a segment
; # and an offset, or segment FFh and the ordinal of one of the module's own
; entries (as LINK refers to a function in an IOPL segment), which needn't be
; exported, and which gets no gate (it's the address that a reference to the
; entry's segment and offset would get; see ne_sel).
;
; Inputs:
;	DS:SI -> record (DS = module's block)
;
; Outputs:
;	Carry clear if successful, AX = selector, DX = offset
;
; Modifies:
;	AX, DX, DI
;
; Called by:
;	ne_fix
;
DEFPROC	ne_own
	mov	ax,[si].NER_SEG
	cmp	al,0FFh			; one of the module's own entries?
	je	no1			; yes
	call	ne_sel			; AX = selector of target segment
	mov	dx,[si].NER_OFFSET	; AX:DX = target
	ret
no1:	push	bx
	push	cx
	push	si
	push	ds
	mov	dx,[si].NER_OFFSET	; DX = ordinal
	jmp	short ni0
	DEFLBL	ne_imp,near
	push	bx
	push	cx
	push	si
	push	ds
	mov	bx,[si].NER_SEG		; BX = module reference #
	mov	dx,[si].NER_OFFSET	; DX = ordinal
	dec	bx
	cmp	bx,ds:[NEBUF].NE_NMODS	; is it a valid reference #?
	jae	ni8			; no
	shl	bx,1
	add	bx,ds:[NEBUF].NE_MODTAB
	mov	ds,[bx]			; DS = library's block
ni0:	mov	si,ds:[NEBUF].NE_ENTTAB	; DS:SI -> entry table
	mov	di,si
	add	di,ds:[NEBUF].NE_ENTLEN	; DI -> end of entry table
	dec	dx			; DX = ordinal - next bundle's first
ni1:	cmp	si,di			; any more bundles?
	jae	ni8			; no
	lodsw				; AL = # of ordinals, AH = their type
	mov	cl,al
	mov	ch,0
	jcxz	ni8			; no more bundles
	cmp	dx,cx			; is the ordinal in this bundle?
	jb	ni2			; yes
	sub	dx,cx
	test	ah,ah			; any entries to skip?
	jz	ni1			; no (the ordinals are unused)
	inc	ah			; moveable entries?
	jnz	ni1a			; no
	shl	cx,1			; yes, and they're twice the size
ni1a:	add	si,cx
	add	si,cx
	add	si,cx
	jmp	ni1
ni8:	stc
	jmp	short ni9
ni2:	test	ah,ah			; is the ordinal unused?
	jz	ni8			; yes
	mov	bx,dx
	shl	bx,1
	add	bx,dx			; BX = size of DX fixed entries
	sub	cx,cx			; CX = 0 for a fixed entry
	cmp	ah,0FFh			; a moveable entry?
	jne	ni2a			; no
	add	si,bx			; yes, so they're twice the size
	mov	cl,3			; CX = 3
ni2a:	add	si,bx			; DS:SI -> entry (flags)
	cmp	si,di			; within the table?
	jae	ni8			; no
	mov	di,si
	jcxz	ni2b
	add	di,cx
	mov	ah,[di]			; AH = segment #
ni2b:	pop	cx
	push	cx			; CX = the module with the record
	mov	bx,ds
	cmp	bx,cx			; is the entry its own (see ne_own)?
	je	ni2c			; yes
	test	byte ptr [si],NEEF_EXPORTED
	jz	ni8			; it isn't exported
	test	byte ptr [si],NEEF_GATE	; is there a gate already?
	jnz	ni3			; yes
ni2c:	mov	dx,[di+1]		; DX = offset
	mov	al,ah
	mov	ah,0			; AX = segment #
	call	ne_sel			; AX = selector
	jc	ni9
	cmp	bx,cx			; its own entry?
	je	ni9			; yes (and carry is clear)
	test	al,1			; RPL 3?
	jnz	ni9			; yes (and carry is clear)
	test	al,2			; RPL 2 (code at ring 2), not 0?
	jz	ni9			; no (and carry is clear)
	xchg	bx,ax			; BX:DX = the function
	mov	cl,[si]
	shr	cl,3			; CL = NEEF_WORDS
	mov	ax,(CPU_ALIAS SHL 8) OR MEMF_GATE OR MEMF_USER
	call	far ptr DDINT_CPU	; AX = its gate
	jc	ni9
	mov	[di+1],ax
	or	byte ptr [si],NEEF_GATE
ni3:	mov	ax,[di+1]		; AX = gate
	sub	dx,dx			; DX = 0 (and carry is clear)
ni9:	pop	ds
	pop	si
	pop	cx
	pop	bx
	ret
ENDPROC	ne_own

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_read
;
; Reads CX bytes into DS:SI, from file offset DX:AX (or from the current file
; position, with ne_next); ne_load makes sure that they fit.
;
; Inputs:
;	BX = file handle
;	DX:AX = file offset (ne_read only)
;	CX = # bytes
;	DS:SI -> buffer
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, AX = error code
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	le_hread, le_page, ne_lib (also via ne_next),
;	ne_load (also via ne_next), ne_tab
;
DEFPROC	ne_read
	push	cx
	xchg	cx,dx
	xchg	dx,ax			; CX:DX = file offset
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	pop	cx
	jc	nr9
ne_next:
	mov	dx,si
	mov	ah,DOS_HDL_READ
	int	21h
	jc	nr9
	cmp	ax,cx			; did we read all the data?
	je	nr9			; yes (and carry is clear)
	mov	ax,ERR_BADFORMAT
	stc
nr9:	ret
ENDPROC	ne_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_sel
;
; Returns the selector of a module's segment (ne_load puts each one in the
; segment table), or for a code segment, its code alias: for a library, a
; conforming GDT alias that programs at any ring can call (see ne_alloc),
; which CPU keeps with the block (see CPU_ALIAS), with RPL 3 if programs run
; at ring 3 (so that a program that starts there runs at ring 3; see ne_os2).
; With programs at ring 3, an IOPL segment's alias is DPL 2 instead (see
; MEMF_RING2), with RPL 2, which programs call through gates (see ne_imp).
;
; Inputs:
;	AX = segment #
;	DS = module's block
;
; Outputs:
;	Carry clear if successful, AX = selector
;
; Modifies:
;	AX
;
; Called by:
;	ne_fix, ne_imp, ne_os2
;
DEFPROC	ne_sel
	push	di
	call	ne_seg			; DS:DI -> segment table entry
	jc	ns9
	mov	ax,[di].NES_SIZE	; AX = selector
	test	[di].NES_FLAGS,NESF_DATA; is it a data segment?
	jnz	ns9			; yes (and carry is clear)
	test	byte ptr ds:[NEBUF].NE_FLAGS+1,NEF_LIBRARY SHR 8
	jnz	ns1			; a library's
	call	mem_alias		; the program's, so AX = its code alias
ns9:	pop	di
	ret
ns1:	push	bx
	push	cx
	push	dx
	xchg	bx,ax			; BX = selector
	mov	ax,(CPU_ALIAS SHL 8) OR MEMF_CODE OR MEMF_CONFORM
	mov	dx,3			; DX = RPL 3 (with ring 3 programs)
	cmp	cs:[prog_user],0	; ring 3 programs?
	je	ns2			; no
	mov	cx,[di].NES_FLAGS
	and	cx,NESF_DPL
	cmp	cx,NESF_IOPL		; an IOPL segment?
	jne	ns2			; no
	dec	dx			; DX = RPL 2
	mov	al,MEMF_CODE OR MEMF_RING2
ns2:	push	dx
	call	far ptr DDINT_CPU	; AX = its code alias
	pop	dx
	jc	ns8
	cmp	cs:[prog_user],0	; ring 3 programs?
	je	ns8			; no (and carry is clear)
	or	ax,dx			; yes, so RPL 3 (or 2)
ns8:	pop	dx
	pop	cx
	pop	bx
	jmp	ns9
ENDPROC	ne_sel

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_seg
;
; Locates the segment table entry for a segment #.
;
; Inputs:
;	AX = segment # (1 or more)
;	DS = module's block
;
; Outputs:
;	Carry clear if valid, DS:DI -> segment table entry
;
; Modifies:
;	AX, DI
;
; Called by:
;	load_ne, ne_sel
;
DEFPROC	ne_seg
	dec	ax
	cmp	ax,ds:[NEBUF].NE_NSEGS	; is it a valid segment #?
	cmc
	jc	ng9			; no
	shl	ax,3
	add	ax,NEBUF + size NEHDR
	xchg	di,ax			; DS:DI -> entry (and carry is clear)
ng9:	ret
ENDPROC	ne_seg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ne_os2
;
; An OS/2 program (one whose NE_OS is NEOS_OS2, or that isn't marked
; NEF_PROTMODE; see ne_load) expects OS/2's starting registers, not ours:
; DS is its automatic data segment, AX is its environment's selector,
; BX is the offset there of its command line, and CX is its data segment's
; size.  Setting those up is the DOSCALLS library's job (see os2start in
; DOSCALLS.ASM), so we make that library's entry point the program's starting
; address, and push the program's own starting address on its stack, where
; the library finds it.  The program must use DOSCALLS, as every OS/2
; program does; otherwise, we continue at ne_err (see load_ne).
;
; Inputs:
;	DS = PSP, with PSP_START and PSP_STACK set (see load_ne)
;	SS:BP -> load_ne's frame
;
; Outputs:
;	None (an OS/2 program's PSP_START and PSP_STACK are updated)
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	load_ne
;
DEFPROC	ne_os2
	cmp	ds:[NEBUF].NE_OS,NEOS_OS2
	je	no0			; it's an OS/2 program
	test	byte ptr ds:[NEBUF].NE_FLAGS,NEF_PROTMODE
	jnz	no9			; it's one of ours
no0:	push	ds
	mov	ds,cs:[dos_data]
	mov	si,offset OS2_LIB	; DS:SI -> "DOSCALLS"
	mov	cx,OS2_LIB_LEN
	mov	ax,[bp-2]		; AX = the program's ID
	call	ne_uses			; ES = its DOSCALLS record
	pop	ds
	jne	no8			; it has none
	push	ds
	push	es
	pop	ds			; DS = library's block
	mov	dx,ds:[NEBUF].NE_START._OFF
	mov	ax,ds:[NEBUF].NE_START._SEG
	call	ne_sel			; AX:DX = library's entry point
	pop	ds
	jc	no8			; it has none
	les	di,ds:[PSP_STACK]
	sub	di,4
	mov	ds:[PSP_STACK]._OFF,di
;
; The stack still needs room for REG_FRAME and a zero (see load_ne).
;
	cmp	di,size REG_FRAME + 4
	jb	no8
	xchg	dx,ds:[PSP_START]._OFF
	xchg	ax,ds:[PSP_START]._SEG
	xchg	ax,dx
	stosw				; push the program's starting IP
	xchg	ax,dx
	stosw				; and CS
no9:	ret
no8:	jmp	ne_err

OS2_LIB	db	8,"DOSCALLS"		; DOSCALLS's module name (see NM_NAME)
OS2_LIB_LEN equ	$ - OS2_LIB
ENDPROC	ne_os2

DOS	ends

	end
