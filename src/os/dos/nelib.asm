;
; BASIC-DOS NE Library Support
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The libraries that NE programs use (see ne_load, in neload.asm, which this
; code follows, in the part of the kernel's resident code that real mode
; doesn't keep; see set_fault).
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
	include	symapi.inc

DOS	segment word public 'CODE'

	EXTNEAR	<ne_copy,ne_err,ne_fail,ne_inst,ne_load,ne_next,ne_read>
	EXTNEAR	<ne_size,r3_endvec>
	EXTWORD	<dos_data,scb_active>
	EXTBYTE	<def_drive,def_pathchar,prog_user,scb_locked>

	.286p
	ASSUME	CS:DOS, DS:NOTHING, ES:NOTHING, SS:NOTHING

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
	mov	ah,SYMN_FILE
	int	INT_SYM			; tell a debugger (DS:DX -> its path)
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
	mov	ah,SYMN_FREE
	int	INT_SYM			; tell a debugger (see symapi.inc)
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

DOS	ends

	end
