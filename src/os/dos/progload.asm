;
; BASIC-DOS Program Loading
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc
	include	symapi.inc

	.8087

DOS	segment word public 'CODE'

	EXTBYTE	<prog_user,scb_locked>
	EXTWORD	<dos_data,scb_active,load_reserve>
	EXTLONG	<scb_table>
	EXTNEAR	<mcb_free_all,mcb_findpsp,mem_alias,mem_pmode,load_ne>
	EXTNEAR	<r3_share,mcb_findsize,dos_check,dos_ctrlc,dos_error>
	EXTNEAR	<mcb_setname,mcb_setenv,psp_close,psp_setmem,get_psp,set_psp>
	EXTNEAR	<scb_release>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_command
;
; This is a wrapper around load_program, which takes care of splitting a
; command line into a program name and a command tail, as well as creating
; the (up to) two initial FCBs.
;
; Inputs:
;	DS:SI -> command line
;	DX = environment to copy (0 for the caller's; see load_program)
;
; Outputs:
;	If successful, carry clear, DX:AX -> new stack (from load_args)
;	If error, carry set, AX = error code (ERR_BADFORMAT if the tail is
;	longer than the 126 characters that PSP_CMDTAIL can hold)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	scb_load
;
DEFPROC	load_command,DOS
	ASSUME	DS:NOTHING,ES:NOTHING

	push	si			; save starting point
lc1:	lodsb
	cmp	al,CHR_SPACE
	ja	lc1
	dec	si
	mov	bx,si			; BX -> separator
	DOSUTIL	STRLEN			; AX = length of the tail at DS:SI
	pop	si
	cmp	ax,127			; does the tail fit in PSP_CMDTAIL?
	jae	lc8			; no
	mov	ah,[bx]			; AL = length, AH = separator
	mov	byte ptr [bx],0

	push	ax
	push	bx
	push	ds
	push	si
	xchg	ax,dx			; AX = environment to copy
	call	load_program		; DS:SI -> program name
	pop	si
	pop	ds
	pop	bx
	pop	cx
	jc	lc9			; if carry set, AX is error code
;
; DS:SI -> command line, CL = tail length, CH = separator, BX = separator
; address, and ES:DI -> new program's stack.
;
	push	ds
	push	bp
	sub	sp,size EPB
	mov	bp,sp			; BP -> EPB followed by two FCBs
	mov	[bp].EPB_ENVSEG,0
	mov	[bx],ch			; restore separator
	dec	bx
	xchg	[bx],cl			; set length
	mov	[bp].EPB_CMDTAIL._OFF,bx
	mov	[bp].EPB_CMDTAIL._SEG,ds
	mov	[bp].EPB_FCB1._OFF,-1	; tell load_args to build the FCBs
	push	bx
	mov	bx,bp
	push	ss
	pop	ds			; DS:BX -> EBP
	call	load_args
	pop	bx
	add	sp,size EPB
	pop	bp
	pop	ds
	mov	[bx],cl			; restore byte overwritten by length
	ASSERT	NC
	ret

lc8:	mov	ax,ERR_BADFORMAT
	stc
lc9:	ret
ENDPROC	load_command

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_args
;
; NOTE: If EPB_FCB1._OFF is -1, then this function will build both FCBs
; from the command tail at EPB_CMDTAIL (and EPB_FCB1._SEG is ignored).
;
; NOTE: While EPB_CMDTAIL normally ends with a CHR_RETURN, load_command
; doesn't bother, because it knows load_args will copy only the specified
; number of tail characters and then output CHR_RETURN.
;
; load_program has already given the new PSP its environment (a copy of
; EPB_ENVSEG's), so EPB_ENVSEG is ignored here.
;
; Inputs:
;	DS:BX -> EPB
;	ES:DI -> new stack
;
; Outputs:
;	ES -> PSP
;	DX:AX -> new stack
;
; Modifies:
;	AX, DX, DI, ES
;
; Called by:
;	load_command, psp_exec
;
DEFPROC	load_args,DOS
	ASSUME	DS:NOTHING,ES:NOTHING

	push	es			; save ES:DI (new program's stack)
	push	di
	push	cx
	push	si
	call	get_psp
	mov	es,ax			; ES -> PSP
	push	ds			; DS:BX -> EPB again
	mov	di,PSP_FCB1		; ES:DI -> PSP_FCB1
;
; Check EPB_FCB1's offset before loading the pointer, since with -1 there,
; its segment can be anything (eg, an invalid selector in protected mode).
;
	cmp	[bx].EPB_FCB1._OFF,-1	; build the FCBs?
	jne	la1			; no
	lds	si,[bx].EPB_CMDTAIL
	inc	si
	mov	ax,(DOS_FCB_PARSE SHL 8) or 01h
	int	21h
	mov	ax,(DOS_FCB_PARSE SHL 8) or 01h
	mov	di,PSP_FCB2
	int	21h
	jmp	short la2

la1:	lds	si,[bx].EPB_FCB1
	mov	cx,size FCB
	rep	movsb			; fill in PSP_FCB1
	pop	ds
	push	ds			; DS:BX -> EPB again
	lds	si,[bx].EPB_FCB2
	mov	di,PSP_FCB2
	mov	cx,size FCB
	rep	movsb			; fill in PSP_FCB2

la2:	pop	ds
	push	ds			; DS:BX -> EPB again
	lds	si,[bx].EPB_CMDTAIL
	mov	di,PSP_CMDTAIL
	mov	cl,[si]
	mov	ch,0
	inc	cx
	rep	movsb			; fill in PSP_CMDTAIL
	mov	al,CHR_RETURN
	stosb
	pop	ds			; DS:BX -> EPB again

	pop	si
	pop	cx
	pop	ax
	pop	dx			; recover new program's stack in DX:AX
	ret
ENDPROC	load_args

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_program
;
; Loads a program into a new PSP block (see load_args for its command tail and
; FCBs).
;
; Inputs:
;	AX = environment to copy (zero for the caller's, if any)
;	DS:SI -> name of program
;
; Outputs:
;	If successful, carry clear, ES:DI -> new stack
;	If error, carry set, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	load_command, load_le (via load_done, via load_fail),
;	load_ne (via load_done, via load_fail), psp_exec
;
DEFPROC	load_program,DOS
	ASSUME	DS:NOTHING,ES:NOTHING
;
; We used to start off with a small allocation (10h paras), since that's
; all we initially need for the PSP, but that can get us into trouble later
; if there isn't enough free space after the block.  So it's actually best
; to allocate the largest possible block now.  We'll shrink it down once
; we know how large the program is.
;
; TODO: Allocating all memory can get us into trouble with other sessions,
; if they need any memory while this function is running.  So, while we
; originally didn't want to wrap this entire operation with LOCK_SCB, because
; 1) it's lengthy and 2) everything it does other than the memory allocations
; is session-local, that's the only solution we have available at the moment.
;
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	LOCK_SCB
	ASSUME	ES:NOTHING
;
; As PC DOS does, give the program a copy of its environment (AX, or if that's
; zero, the caller's), since a program may resize or free its environment (eg,
; a bound OS/2 program's DOS stub does), and the caller's may not even be a
; block of its own (eg, CL386 builds one in its data segment).  The copy goes
; at the top of memory, out of the program's way, and the new PSP owns it (see
; lp1); DI = its segment, or zero if there's no environment.  The copy ends
; with 3 more nulls, a count (0) and an empty string, where DOS 3.0 and up put
; a count (1) and the program's full name, so that a program that expects its
; name there finds none, rather than garbage (MSDOS.COM provides the name).
;
	sub	di,di			; DI = 0 (no environment)
	test	ax,ax			; environment specified?
	jnz	lpe1			; yes
	call	get_psp			; no, so the caller's
	jz	lpe9			; there's no caller
	mov	es,ax
	mov	ax,es:[PSP_ENVSEG]
	test	ax,ax			; does the caller have one?
	jz	lpe9			; no
lpe1:	mov	es,ax			; ES:DI -> environment
	mov	cx,8000h		; (an environment can be up to 32K)
	mov	al,0
lpe2:	scasb				; the empty string (its end)?
	je	lpe4			; yes, so DI = its length
	repne	scasb			; no, so skip the rest of the string
	je	lpe2
	mov	ax,ERR_BADFORMAT	; there's no end within 32K
	stc
lpe3:	jmp	lp9
lpe4:	mov	bx,di
	add	bx,3+15
	mov	cl,4
	shr	bx,cl			; BX = paras
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_EBLK OR MCBTYPE_HIGH
	int	21h			; AX = segment for the copy
	jc	lpe3
	mov	cx,di			; CX = length
	push	ds
	push	si
	push	es
	pop	ds
	sub	si,si			; DS:SI -> environment
	mov	es,ax
	sub	di,di			; ES:DI -> copy
	rep	movsb
	xchg	cx,ax			; AX = 0, CX = the copy's segment
	stosw				; no count
	stosb				; and no name
	mov	di,cx			; DI = the copy's segment
	pop	si
	pop	ds			; DS:SI -> name of program again
lpe9:	mov	bx,0FFFFh		; alloc a PSP segment
	mov	ax,DOS_MEM_ALLOC SHL 8	; with the largest size possible,
	int	21h			; or failing that, get max paras avail
	jnc	lp1			; (a block that big may be free)
	cmp	bx,11h			; enough memory to do anything useful?
	jb	lp0			; no
	mov	ax,DOS_MEM_ALLOC SHL 8	; BX = max paras avail
	int	21h			; returns a new segment in AX
	jnc	lp1
lp0:	push	ax			; abort
	mov	es,di
	mov	ah,DOS_MEM_FREE		; free the environment's copy, if any
	test	di,di
	jz	lp0a
	int	21h
lp0a:	pop	ax			; AX = error code
	stc
	jmp	lp9

lp1:	mov	[bp].TMP_DX,bx		; TMP_DX = size of segment (in paras)
	xchg	dx,ax			; DX = segment for new PSP
	mov	ah,DOS_PSP_CREATE
	int	21h			; create new PSP at DX
	mov	es,dx
	mov	es:[PSP_ENVSEG],di	; its environment (or zero)
	mov	cx,di
	jcxz	lp1a
	call	mcb_setenv		; which the new PSP owns
lp1a:
;
; Let's update the PSP_STACK field in the current PSP before we switch to
; the new PSP, since we rely on it to gracefully return to the caller when
; this new program terminates.  PC DOS updates PSP_STACK on every DOS call,
; because it loves switching stacks; we do not.
;
	call	get_psp
	jz	lp2			; jump if no PSP exists yet
	mov	es,ax
	ASSUME	ES:NOTHING
	mov	bx,bp
	IF REG_CHECK
	sub	bx,2
	ENDIF
	mov	es:[PSP_STACK]._OFF,bx
	mov	es:[PSP_STACK]._SEG,ss

lp2:	push	ax			; save original PSP
	xchg	ax,dx			; AX = new PSP
	call	set_psp

	mov	dx,si			; DS:DX -> name of program
	mov	ax,DOS_HDL_OPENRO
	int	21h			; open the file
	jc	lpf1
	xchg	bx,ax			; BX = file handle
;
; Tell a debugger which file is being loaded (see symapi.inc).
;
	mov	ah,SYMN_FILE
	int	INT_SYM

	call	get_psp
	mov	ds,ax			; DS = segment of new PSP
	mov	ax,[bp].REG_IP
	mov	ds:[PSP_EXIT]._OFF,ax	; update the PSP's exit address
	mov	ax,[bp].REG_CS
	mov	ds:[PSP_EXIT]._SEG,ax

	sub	cx,cx
	sub	dx,dx
	mov	[bp].TMP_CX,cx
	mov	[bp].TMP_AX,cx		; end of a core, if any (see lpm)
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_END
	int	21h			; returns new file position in DX:AX
	jc	lpc1
	test	dx,dx
	jnz	lp3
	mov	[bp].TMP_CX,ax		; record size ONLY if < 64K
;
; Now that we have a file size, verify that the PSP segment is large enough.
; We don't know EXACTLY how much we need yet, because there might be a COMHEAP
; signature if it's a COM file, and EXE files have numerous unknowns at this
; point.  But having at LEAST as much memory as there are bytes in the file
; (plus a little extra) is necessary for the next stage of the loading process.
;
; How much is "a little extra"?  Currently, it's 40h paragraphs (1Kb).  See
; the discussion below ("Determine a reasonable amount to add to the minimum").
;
lp3:	add	ax,15
	adc	dx,0			; round DX:AX to next paragraph
	mov	cx,16
	cmp	dx,cx			; can we safely divide DX:AX by 16?
	ja	lpc2			; no, the program is much too large
	div	cx			; AX = # paras
	mov	si,ax			; SI = # paras in file
	add	ax,50h			; AX = min paras (10h for PSP + 40h)
	cmp	ax,[bp].TMP_DX		; can the segment accommodate that?
	jbe	lp3a			; yes
	jmp	lpm			; no, but the code may be shared
lpne:	jmp	load_ne			; (see lp6a)
lp3a:
	sub	cx,cx
	sub	dx,dx
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_BEG
	int	21h			; reset file position to beginning
	jc	lpc1
;
; Regardless whether this is a COM or EXE file, we're going to read the first
; 512 bytes (or less if that's all there is) and decide what to do next.
;
	push	ds
	pop	es			; DS = ES = PSP segment
	mov	dx,size PSP
	mov	[bp].TMP_ES,ds
	mov	[bp].TMP_BX,dx
	mov	cx,200h
	mov	ah,DOS_HDL_READ		; BX = file handle, CX = # bytes
	int	21h
	jnc	lp6
lpc1:	jmp	lpc
lpc2:	mov	ax,ERR_NOMEMORY
	jmp	short lpc1

lp6:	mov	di,dx			; DS:DI -> end of PSP
	cmp	[di].EXE_SIG,SIG_EXE
	je	lp6a
	jmp	lp7
lpf1:	jmp	lpf

lp6a:	cmp	ax,size EXEHDR
	jb	lpc2			; file too small
;
; In protected mode, an MZ program's relocations can't work, but an NE
; program's can, so load_ne loads it instead, and then continues at
; load_done (or load_fail).
;
	call	mem_pmode		; protected mode?
	jc	lpne			; yes (see neload.asm)
;
; The file can be longer than its image (eg, the NE image after a dual MZ/NE
; program's MZ image, or a program's overlays), so we load no more than the
; header's whole blocks.  DX is unused at this point.
;
	mov	dx,[di].EXE_NBLOCKS
	mov	cl,5
	shl	dx,cl			; DX = # paras in those blocks
	cmp	dx,si			; fewer than are in the file?
	jae	lp6a1			; no
	mov	si,dx			; yes, so that's how many we load
lp6a1:
;
; Load the EXE file.  First, we move all the header data we've already read
; to the top of the allocated memory, then determine how much more header data
; there is to read, read that as well, and then read the rest of the file
; into the bottom of the allocated memory.
;
	mov	dx,ds
	add	dx,si
	add	dx,10h
	sub	dx,[di].EXE_PARASHDR

	push	si			; save allocated paras
	push	es
	mov	si,di			; DS:SI -> actual EXEHDR
	sub	di,di
	mov	es,dx			; ES:DI -> space for EXEHDR
	mov	cx,ax			; CX = # of bytes read so far
	shr	cx,1
	rep	movsw			; move them into place
	jnc	lp6b
	movsb
lp6b:	mov	ds,dx
	mov	dx,di			; DS:DX -> space for remaining hdr data
	pop	es
	pop	si

	mov	cl,4
	shr	ax,cl			; AX = # paras read
	mov	di,ds:[0].EXE_PARASHDR
	sub	di,ax			; DI = # paras left to read
	jb	lp6b1			; header is smaller than what we read
	shl	di,cl			; DI = # bytes left to read
	mov	cx,di			; CX = # bytes
	jcxz	lp6c
	mov	ah,DOS_HDL_READ		; BX = file handle, CX = # bytes
	int	21h
	jc	lpc1
	jmp	short lp6c
;
; The header is smaller than the 512 bytes we read (eg, LZEXE-compressed
; programs have a 32-byte header), so seek to the start of the load image.
;
lp6b1:	mov	dx,ds:[0].EXE_PARASHDR
	shl	dx,cl			; CX:DX = header size in bytes
	sub	cx,cx
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_BEG
	int	21h
	jc	lpc1

lp6c:	push	es
	push	ds
	pop	es			; ES = header segment
	pop	dx			; DX = PSP segment
	add	dx,10h
	sub	si,es:[EXE_PARASHDR]	; SI = # paras left to read
lp6d:	mov	ds,dx
	sub	dx,dx			; DS:DX -> next read location
	mov	ax,800h			; read 32K at a time
	cmp	si,ax
	jae	lp6d1
	mov	ax,si			; or whatever's left
lp6d1:	sub	si,ax
	mov	cl,4
	shl	ax,cl
	xchg	cx,ax			; CX = # bytes
	mov	ah,DOS_HDL_READ		; BX = file handle
	int	21h
	jc	lp6d2
	mov	dx,ds
	cmp	ax,cx			; done?
	jb	lp6e			; presumably
	test	si,si			; any left?
	jz	lp6e			; no
	add	dx,800h			; add 32K of paras to segment
	jmp	lp6d
lp6d2:	jmp	lpc
;
; Time to start working through the relocation entries in the ES segment.
;
lp6e:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the file
	pop	ax
	jc	lp6d2			; (closing it again does no harm)
	add	ax,15
	mov	cl,4
	shr	ax,cl
	add	dx,ax			; DX = next available segment
	call	get_psp
	add	ax,10h			; AX = base segment of EXE
	mov	cx,es:[EXE_NRELOCS]
	mov	di,es:[EXE_OFFRELOC]	; ES:DI -> first relocation entry
	jcxz	lp6g			; it's always possible there are none
lp6f:	mov	bx,es:[di]._OFF		; BX = offset
	mov	si,es:[di]._SEG		; SI = segment
	add	si,ax
	mov	ds,si
	add	[bx],ax			; add base segment to DS:[BX]
	add	di,4
	loop	lp6f
;
; DX - (AX - 10h) is the base # of paragraphs required for the EXE.  Add the
; minimum specified in the EXEHDR, plus whatever more the maximum asks for, up
; to 64K (see below).
;
lp6g:	push	es:[EXE_START_SEG]
	push	es:[EXE_START_OFF]
	mov	si,es:[EXE_STACK_SEG]
	mov	di,es:[EXE_STACK_OFF]
	push	si
;
; The stub that LINK gives an NE program with no STUB has its code, message,
; and stack in one segment, and its stack (EXE_STUBSP) is too small for our
; DOS functions, which would overwrite the message and then the code.  Raising
; SP by 300h is safe, since every EXE gets at least 1Kb beyond its image.
; Other small stacks are left alone, because they usually have data above them.
;
	test	si,si			; stack in the image's first segment?
	jnz	lp6g1			; no
	cmp	di,EXE_STUBSP		; LINK's default stub?
	jne	lp6g1			; no
	mov	di,EXE_STUBSP + 300h	; yes
lp6g1:	push	di
	mov	si,es:[EXE_PARASMIN]
	mov	di,es:[EXE_PARASMAX]
	sub	ax,10h
	mov	es,ax			; ES = PSP segment
	sub	dx,ax			; DX = base # paras
;
; TODO: Determine a reasonable amount to add to the minimum.  SYMDEB.EXE 4.0
; was the first non-BASIC-DOS EXE I tried to load, and if I provided only its
; minimum of 11h paragraphs (for a total of 90Bh), it would trash the memory
; pool when creating a PSP, so it's unclear the minimum, at least in SYMDEB's
; case, can be fully trusted.
;
; More info on SYMDEB.EXE 4.0 and PC DOS 2.00: it seems the smallest amount of
; free memory where DOS 2.0 will still load SYMDEB is when COMMAND.COM "owns"
; at least 967h paras in the final memory segment (CHKDSK reports 38336 bytes
; free at that point; SYMDEB.EXE is 37021 bytes).
;
; The PSP that SYMDEB created under those conditions was located at 7FAFh
; (this was on a 512K machine so the para limit was 8000h), so the PSP had 51h
; paragraphs available to it.  However, SYMDEB could not load even a tiny
; (11-byte) COM file; it would report "EXEC failure", which seems odd with 51h
; paragraphs available.  Also, the word at 7FAF:0006 (memory size) contained
; 8460h, which seems way too large.
;
; I also discovered that if I tried to load "SYMDEB E.COM" (where E.COM was an
; 11-byte COM file) with 8 more paras available (96Fh total), the system would
; crash while trying to load E.COM.  I haven't investigated further, so it's
; unclear if the cause is a DOS/EXEC bug or a SYMDEB bug.
;
; Anyway, since BASIC-DOS can successfully load SYMDEB.EXE 4.0 with only 92Bh
; paras (considerably less than 967h), either we're being insufficiently
; conservative, or PC DOS had some EXEC overhead (perhaps in the transient
; portion of COMMAND.COM) that it couldn't eliminate.
;
	cmp	si,40h			; is additional minimum at least 1Kb?
	jae	lp6h			; yes
	mov	si,40h			; no, set minimum to 1Kb (in paras)
;
; The maximum is usually FFFFh ("give me all the memory"), so we honor it,
; as DOS does, up to a fair share of what's available: 1/N, where N is one
; plus the number of other sessions that have loaded a program, plus the
; number of programs the caller will load next (load_reserve; eg, the rest
; of a pipeline), so that they can all run something.  Some programs need all
; they can get (eg, WOLF3D.EXE sizes its far heap from PSP_PARAS and requires
; roughly 528K), while others merely size their stack or heap from it (eg,
; LINK.EXE 3.x puts its stack at the top of its 64K data segment, and if the
; stack ends up smaller than 25K, it fails with "Insufficient stack space").
;
lp6h:	mov	bx,di			; BX = maximum
	mov	cx,[bp].TMP_DX
	sub	cx,dx			; CX = paras available beyond base
	push	si
	push	dx
	mov	dx,[load_reserve]
	inc	dx			; DX = N (this session plus those to come)
	mov	si,[scb_table]._OFF
lp6j:	cmp	si,[scb_active]		; is this the session we're loading?
	je	lp6j2			; yes, it's already counted
	test	cs:[si].SCB_STATUS,SCSTAT_LOAD
	jz	lp6j2			; nothing loaded in this session
	inc	dx			; count it
lp6j2:	add	si,size SCB
	cmp	si,[scb_table]._SEG
	jb	lp6j
	push	ax
	xchg	ax,cx			; AX = paras available
	mov	cx,dx			; CX = N
	sub	dx,dx
	div	cx
	xchg	cx,ax			; CX = our share (AX = N, discarded)
	pop	ax
	pop	dx
	pop	si
	cmp	bx,cx
	jbe	lp6k
	mov	bx,cx			; BX = smaller of that and our share
lp6k:	cmp	bx,si
	jae	lp6l
	mov	bx,si			; but never less than the minimum
;
; A minimum that can never be met (eg, FFFFh in the MZ stub that LINK 5.00
; gives an NE program with no STUB) mustn't wrap around to a small size, so DX
; becomes FFFFh, which lp8 can't allocate, as DOS reports a program too big
; to fit in memory.
;
lp6l:	add	dx,bx			; DX = base + additional
	sbb	cx,cx			; did it overflow?
	or	dx,cx			; if so, DX = FFFFh

	mov	ds,ax			; DS = PSP segment
	add	ax,10h			; AX = EXE base segment (again)
	pop	ds:[PSP_STACK]._OFF
	pop	ds:[PSP_STACK]._SEG
	add	ds:[PSP_STACK]._SEG,ax
	pop	ds:[PSP_START]._OFF
	pop	ds:[PSP_START]._SEG
	add	ds:[PSP_START]._SEG,ax

	IFDEF	MAXDEBUG
	DPRINTF	<"New PSP %04x, %04x paras, min,max=%04x,%04x\r\n">,ds,dx,si,di
	ENDIF

	mov	bx,dx			; BX = realloc size (in paras)
	sub	dx,dx			; no heap
	jmp	lp8			; realloc the PSP segment
lpf2:	jmp	lpf
lpc4:	mov	ax,ERR_NOMEMORY
lpc3:	jmp	lpc
;
; Load the COM file.  All we have to do is finish reading it, unless it's too
; large for one segment: anything past 64K would wrap around to its PSP and
; the start of its code, and so would its stack, if there's no room for one.
;
; NOTE: DEBUG.COM from PC DOS 2.00 has a file size of 11904 bytes (image size
; 2F80h) and resets its stack pointer to 2AE2h, which is an area that's too
; small to safely run in BASIC-DOS:
;
;	083B:011C BCE22A           MOV      SP,2AE2
;	...
;	083B:0211 BCE22A           MOV      SP,2AE2
;
; If we want to run such apps (which we don't), we'll have to detect them and
; implement stack switching (which we won't).
;
; DEBUG.COM from PC DOS 1.00 has a file size of 6049 bytes (image size 18A1h)
; and resets its stack pointer to 17F8h, but it's less susceptible to problems
; since copyright and error message strings are located below the stack.
;
lp7:	add	dx,ax
	cmp	ax,cx
	jb	lp7a			; we must have already finished
	mov	cx,[bp].TMP_CX
	sub	cx,200h			; CX = # bytes left to read
	cmp	cx,-(size PSP + 200h + COM_STACK)
	ja	lpc4			; too many (or TMP_CX was zero)
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lpc3
	add	dx,ax			; DX -> end of program image
	cmp	word ptr [bp].TMP_AX,0	; did we load only the core (see lpmc)?
	je	lp7a			; no
	mov	word ptr [bp].TMP_CX,0	; yes, so this image can't be cached
lp7a:	mov	ah,DOS_HDL_CLOSE
	int	21h			; close the file
	jc	lpf2
	mov	ds:[PSP_START]._OFF,100h
	mov	ds:[PSP_START]._SEG,ds
	mov	di,dx			; DI -> uninitialized heap space
	mov	dx,MINHEAP SHR 4	; DX = additional space (1Kb in paras)
;
; Check the word at [DI-2]: if it contains SIG_BASICDOS ("BD"), then the
; image ends with COMDATA, where the preceding word (CD_HEAPSIZE) specifies
; the program's desired additional memory (in paras).
;
	cmp	word ptr [di - 2],SIG_BASICDOS
	jne	lp7e
	mov	ax,[di - size COMDATA].CD_HEAPSIZE; AX = heap size, in paras
	cmp	ax,dx			; larger than our minimum?
	jbe	lp7c			; no
	xchg	dx,ax			; yes, set DX to the larger value
;
; Since there's a COMDATA structure, fill in the relevant PSP fields.
; In addition, if a code size is specified, checksum the code (skipping any
; heap inside the image), and then see if there's another block with the same
; code.
;
lp7c:	lea	si,[di - size COMDATA]
	call	psp_heaprange		; (for psp_calcsum)
	mov	cx,[si].CD_CODESIZE
	mov	ds:[PSP_CODESIZE],cx	; record end of code
	call	psp_calcsum		; calc checksum for code
	mov	ds:[PSP_CHECKSUM],ax	; record checksum (zero if unspecified)
	mov	ds:[PSP_HEAPSIZE],dx	; record heap size
	mov	ax,ds:[PSP_CODESIZE]	; heap starts at the end of the code
	test	ax,ax			; if a code size was specified
	jnz	lp7d
	mov	ax,di			; and otherwise after COMDATA
lp7d:	mov	ds:[PSP_HEAP],ax
	jcxz	lp7g			; no other copy of the code
;
; We found another copy of the code segment (CX), so we can move everything
; from PSP_CODESIZE to DI down to 100h, and then set DI to the new program end.
;
; The bytes, if any, between PSP_CODESIZE and the end of the COMDATA structure
; (which is where DI is now pointing) represent statically initialized data
; that is also considered part of the program's "heap".
;
	mov	ds:[PSP_START]._SEG,cx
	mov	si,ds:[PSP_CODESIZE]
	mov	cx,di
	sub	cx,si
	mov	di,100h
	mov	ds:[PSP_HEAP],di	; record the new heap offset
	rep	movsb			; DI -> uninitialized heap space
	mov	[bp].TMP_CX,cx		; this program image can't be cached
	jmp	short lp7e
;
; If the program has a heap inside its image (and this isn't a copy of
; another program's code), it needs no memory beyond its image, and its stack
; starts at the top of that heap.
;
lp7g:	mov	ax,[di - size COMDATA].CD_HEAPOFF
	test	ax,ax			; heap inside the image?
	jz	lp7e			; no
	mov	ds:[PSP_HEAP],ax
	mov	cx,[di - size COMDATA].CD_HEAPSIZE
	mov	ds:[PSP_HEAPSIZE],cx
	push	ax
	xchg	ax,cx
	mov	cl,4
	shl	ax,cl
	pop	cx
	add	ax,cx			; DS:AX -> top of the heap
	mov	ds:[PSP_STACK]._OFF,ax
	mov	ds:[PSP_STACK]._SEG,ds
	mov	bx,di
	add	bx,15
	mov	cl,4
	shr	bx,cl			; BX = size of program (in paras)
	sub	dx,dx			; DX = additional space (none)
	jmp	short lp8

lp7e:	mov	bx,di			; BX = size of program image
	add	bx,15
	mov	cl,4
	shr	bx,cl			; BX = size of program (in paras)
	add	bx,dx			; add additional space (in paras)
;
; A COM file without COMDATA (ie, not a BASIC-DOS program) may size its
; workspace from PSP_PARAS (eg, Turbo Pascal 2.00 fails with "File too big"
; otherwise), so give it at least half of the available memory.  None of it is
; zeroed, since PC DOS doesn't zero memory either.
;
	cmp	word ptr [di - 2],SIG_BASICDOS
	je	lp7h			; BASIC-DOS program
	sub	dx,dx			; DX = 0 (nothing to zero at lp8a)
	mov	ax,[bp].TMP_DX
	shr	ax,1			; AX = half of available paras
	cmp	bx,ax			; is BX already at least that?
	jae	lp7h			; yes
	xchg	bx,ax			; no, so use AX instead
lp7h:	mov	ax,bx
	cmp	ax,1000h
	jb	lp7f
	mov	ax,1000h
lp7f:	shl	ax,cl			; DS:AX -> top of the segment
	mov	ds:[PSP_STACK]._OFF,ax
	mov	ds:[PSP_STACK]._SEG,ds

	IFDEF	MAXDEBUG
	DPRINTF	<"New PSP %04x, %04x paras, stack @%08lx\r\n">,ds,bx,ax,ds
	ENDIF

	DEFLBL	load_done,near
lp8:	mov	ah,DOS_MEM_REALLOC	; resize ES memory block to BX paras
	int	21h
	jnc	lp8a
	jmp	lpf
;
; If there's additional heap (DX), zero it, from ES:DI to the program's stack
; pointer, which is at the top of the heap or of the first 64K, whichever is
; lower, so a heap that doesn't fit in the segment (eg, because the image ends
; less than MINHEAP bytes below 64K) can't wrap around to the PSP.
;
lp8a:	test	dx,dx			; additional heap?
	jz	lp8b			; no
	mov	cx,ds:[PSP_STACK]._OFF
	sub	cx,di			; CX = # bytes
	shr	cx,1
	sub	ax,ax
	rep	stosw			; zero the words

lp8b:	mov	dx,es
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	call	psp_setmem		; DX = PSP segment, BX = PSP paras
	mov	si,[scb_active]
	add	si,SCB_FILENAME + 1	; DS:SI -> the program's name
	call	mcb_setname		; DX = PSP segment
;
; Since we're past the point of no return now, let's take care of some
; initialization outside of the program segment; namely, resetting the CTRLC
; and ERROR handlers to their default values.  And as always, we set these
; handlers inside the SCB rather than the IVT (exactly as DOS_MSC_SETVEC does).
;
	mov	bx,[scb_active]
	mov	[bx].SCB_CTRLC._OFF,offset dos_ctrlc
	mov	[bx].SCB_CTRLC._SEG,cs
	mov	[bx].SCB_ERROR._OFF,offset dos_error
	mov	[bx].SCB_ERROR._SEG,cs
;
; Initialize the DTA to its default (PSP:80h), while simultaneously preserving
; the previous DTA in the new PSP.
;
	mov	ax,80h
	xchg	[bx].SCB_DTA._OFF,ax
	mov	es:[PSP_DTAPREV]._OFF,ax
	mov	ax,es
	xchg	[bx].SCB_DTA._SEG,ax
	mov	es:[PSP_DTAPREV]._SEG,ax
;
; Create an initial REG_FRAME at the top of the stack segment.  A program
; whose code is in its PSP's segment starts with a code alias of its block
; instead (see mem_alias), since in protected mode, that's a data selector.
;
; TODO: Verify that we're setting proper initial values for all the registers.
;
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	mov	ax,ds
	cmp	ds:[PSP_START]._SEG,ax	; is the code in the PSP's segment?
	jne	lpx2			; no (eg, another copy's, or an EXE's)
	call	mem_alias		; AX = code alias
	jnc	lpx1			; (it can fail only in protected mode)
	jmp	lpf
lpx1:	mov	ds:[PSP_START]._SEG,ax
;
; The program is loaded, and whatever memory it doesn't need is free again,
; so tell a debugger where it is (DS = its PSP, and CX = its CS).
;
lpx2:	mov	cx,ds:[PSP_START]._SEG
	mov	ax,(SYMN_SEG SHL 8) OR SYMT_IMAGE
	int	INT_SYM
	les	di,ds:[PSP_STACK]	; ES:DI -> stack (NOT PSP)
	dec	di
	dec	di
	std
	mov	dx,ds:[PSP_START]._OFF	; CX:DX = start address
;
; NOTE: Pushing a zero on the top of the program's stack is expected by
; COM files, but what about EXE files?  Do they have the same expectation
; or are we just wasting a word (or worse, confusing them)?
;
	sub	ax,ax
	stosw				; store a zero at the top of the stack

	mov	ax,FL_DEFAULT
	stosw				; REG_FL (with interrupts enabled)
	xchg	ax,cx
	stosw				; REG_CS
	xchg	ax,dx
	stosw				; REG_IP
	sub	ax,ax
	REPT (size WS_TEMP) SHR 1
	stosw				; REG_WS
	ENDM
;
; TODO: Set AL to 0FFh if the 1st filespec drive is invalid; ditto for AH
; if the 2nd filespec drive is invalid.  I don't believe any of the other
; general-purpose registers have any special predefined values, so zero is OK.
;
	stosw				; REG_AX
	stosw				; REG_BX
	stosw				; REG_CX
	stosw				; REG_DX
	mov	ax,ds			; DS = PSP segment
	stosw				; REG_DS
	sub	ax,ax
	stosw				; REG_SI
	mov	ax,ds			; DS = PSP segment
	stosw				; REG_ES
	sub	ax,ax
	stosw				; REG_DI
	stosw				; REG_BP
	IF REG_CHECK
	mov	ax,offset dos_check
	stosw
	ENDIF
	inc	di
	inc	di			; ES:DI -> REG_BP
	cld
	add	sp,2			; discard original PSP
	jmp	short lp9
;
; Error paths (eg, close the file handle, free the memory for the new PSP)
;
	DEFLBL	load_fail,near
lpc:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax

lpf:	push	ax
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	call	psp_close
	call	get_psp
	push	ds
	pop	es			; (ES can't hold a selector we free)
	call	mcb_free_all		; free its block (and any NE segments)
	pop	ax
	pop	dx			; DX = original PSP
	xchg	ax,dx			; AX = original PSP, DX = error code
	call	set_psp			; update PSP
	xchg	ax,dx			; AX = error code
	stc

lp9:	UNLOCK_SCB_RET

;
; There's not enough memory to read the entire file, but if it's an EXE file,
; its image may be all that we need to load (see lp6a).
;
lpm:	push	ds
	pop	es			; DS = ES = PSP segment
	cmp	word ptr [bp].TMP_DX,30h; room for PSP + 512-byte buffer?
	jb	lpm9			; no
	sub	cx,cx
	sub	dx,dx
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_BEG
	int	21h
	jc	lpm8
	mov	dx,100h			; DS:DX -> buffer
	mov	cx,EXE_NBLOCKS + 2
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lpm8
	mov	si,dx
	cmp	[si].EXE_SIG,SIG_EXE
	jne	lpm0
	mov	si,[si].EXE_NBLOCKS
	mov	cl,5
	shl	si,cl			; SI = # paras in those blocks
	lea	ax,[si+50h]		; AX = min paras (see lp3)
	cmp	ax,[bp].TMP_DX		; can the segment accommodate that?
	ja	lpm9			; no
	jmp	lp3a			; yes
lpm6:	mov	ax,ERR_BADFORMAT
lpm7:	pop	si
lpm8:	jmp	lpc
lpm9:	jmp	lpc2
;
; Or if it's a COM file whose shared code (see COMHEAP) is already in memory,
; we only need memory for the rest of the file.  So we read its COMDATA,
; checksum its code in 512-byte chunks, and if a matching copy exists, read the
; rest of the file at 100h (the same result as lp7d, which moves the rest of
; the file down after the fact).
;
lpm0:	mov	cx,-1
	mov	dx,-(size COMDATA)	; CX:DX = -(size COMDATA)
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_END
	int	21h
	jc	lpm8
	mov	dx,100h			; DS:DX -> buffer
	mov	cx,size COMDATA
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lpm8
	mov	si,dx
	cmp	[si].CD_SIG,SIG_BASICDOS
	jne	lpm9
	mov	ax,[si].CD_CORESIZE
	mov	[bp].TMP_AX,ax		; TMP_AX = end of the core (see lpmc)
	call	psp_heaprange		; (for psp_addsum)
	mov	si,[si].CD_CODESIZE
	sub	si,100h			; SI = # bytes of shared code
	jbe	lpm9			; none
;
; The checksum pass reads all the shared code, so skip it unless some
; program in memory has code of the same size (eg, never for the first SHELL).
;
	lea	ax,[si+100h]		; AX = end of code
	call	mcb_findsize		; CX = candidate segment, if any
	jcxz	lpm4a			; none, but maybe the core fits
	push	si
	sub	cx,cx
	sub	dx,dx
	mov	ax,(DOS_HDL_SEEK SHL 8) OR SEEK_BEG
	int	21h
	jc	lpm7
	sub	di,di			; DI = checksum
lpm1:	mov	cx,200h
	cmp	cx,si
	jbe	lpm2
	mov	cx,si			; CX = # bytes to read
lpm2:	jcxz	lpm4
	mov	dx,100h
	mov	ah,DOS_HDL_READ
	int	21h
	jc	lpm7
	cmp	ax,cx
	jne	lpm6			; file is too short
	pop	ax
	push	ax			; AX = # bytes of shared code
	sub	ax,si
	add	ax,dx			; AX = image offset of these bytes
	sub	si,cx
	push	si
	mov	si,dx			; DS:SI -> bytes (CX)
	xchg	dx,di			; DX = checksum so far
	call	psp_addsum		; (as in psp_calcsum)
	xchg	dx,di			; DI = checksum, DX = 100h
	pop	si
	jmp	lpm1
lpm4:	pop	ax
	add	ax,100h			; AX = end of code
	mov	dx,di			; DX = checksum
	push	ax
	push	dx
	call	psp_findsum		; CX = matching segment, if any
	pop	dx
	pop	ax
lpm4a:	jcxz	lpmc			; no match, but maybe the core fits
	mov	ds:[PSP_START]._OFF,100h
	mov	ds:[PSP_START]._SEG,cx
	mov	ds:[PSP_CODESIZE],ax
	mov	ds:[PSP_CHECKSUM],dx
	mov	ds:[PSP_HEAP],100h
	mov	word ptr [bp].TMP_CX,0	; this image can't be cached
	mov	ax,[bp].TMP_DX
	sub	ax,10h			; AX = paras available after PSP
	cmp	ax,0FF0h
	jb	lpm5
	mov	ax,0FF0h
lpm5:	mov	cl,4
	shl	ax,cl
	xchg	cx,ax			; CX = max bytes to read
	mov	dx,100h
	mov	ah,DOS_HDL_READ
	int	21h			; read the rest of the file at 100h
	jnc	lpm5b
	jmp	lpc
lpm5b:	add	ax,dx
	xchg	di,ax			; DI -> end of program image
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jnc	lpm5c
	jmp	lpf
lpm5c:	mov	dx,MINHEAP SHR 4	; DX = additional space (1Kb in paras)
	mov	ax,[di - size COMDATA].CD_HEAPSIZE
	cmp	ax,dx			; larger than our minimum?
	jbe	lpm5a			; no
	xchg	dx,ax			; yes, set DX to the larger value
lpm5a:	mov	ds:[PSP_HEAPSIZE],dx
	jmp	lp7e
;
; There's no copy of the shared code, but if the program has a core (see
; CD_CORESIZE in the COMDATA we read above, and COMHEAP in dosapi.inc) that
; fits, load that instead, by going back to lp3a with the core's size as the
; file size: the core ends with a COMDATA of its own, so the rest of the load
; proceeds as usual, except that the image can't be cached (see lp7).  The
; program can tell that only its core was loaded from PSP_CODESIZE.
;
; Unlike lp3, we don't require MINHEAP beyond the PSP and the core, since a
; core's heap is inside its image (eg, COMMAND.COM's RES_HEAP), so it needs
; no memory beyond its image (see lp7g).
;
lpmc:	mov	ax,[bp].TMP_AX		; AX = end of the core (0 if none)
	sub	ax,100h			; AX = size of the core
	jbe	lpmc9			; there isn't one
	mov	[bp].TMP_CX,ax		; TMP_CX = file size (now the core's)
	add	ax,15
	mov	cl,4
	shr	ax,cl
	add	ax,10h			; AX = paras the core needs (with PSP)
	cmp	ax,[bp].TMP_DX		; does it fit?
	ja	lpmc9			; no
	jmp	lp3a
lpmc9:	jmp	lpm9
ENDPROC	load_program

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_heaprange
;
; Records the range of the heap inside the image, if any (see COMHEAP), in
; the new PSP's PSP_HEAP and PSP_HEAPSIZE fields, for psp_addsum (which skips
; that range); the caller sets their final values afterward.
;
; Inputs:
;	DS:SI -> COMDATA
;
; Outputs:
;	PSP_HEAP = start of heap, PSP_HEAPSIZE = end of heap (zero if none)
;
; Modifies:
;	None
;
; Called by:
;	load_program
;
DEFPROC	psp_heaprange
	ASSUME	DS:NOTHING, ES:NOTHING
	push	ax
	push	cx
	mov	ax,[si].CD_HEAPOFF
	mov	ds:[PSP_HEAP],ax
	test	ax,ax			; heap inside the image?
	jz	phr9			; no
	mov	ax,[si].CD_HEAPSIZE
	mov	cl,4
	shl	ax,cl
	add	ax,[si].CD_HEAPOFF	; AX = end of heap
phr9:	mov	ds:[PSP_HEAPSIZE],ax
	pop	cx
	pop	ax
	ret
ENDPROC	psp_heaprange

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_addsum
;
; Adds the words of a portion of a program image to a checksum, skipping any
; that are inside the image's heap (see psp_heaprange), since the heap's
; contents change (and a copy of the image may be read from memory).
;
; Inputs:
;	DS:SI -> bytes (CX = # bytes, which must be even)
;	AX = offset of those bytes in the image
;	DX = checksum
;	PSP_HEAP and PSP_HEAPSIZE set by psp_heaprange
;
; Outputs:
;	DX = updated checksum
;
; Modifies:
;	DX
;
; Notes:
;	Rather than checking every word against the heap, we sum (or skip)
;	runs of words: those before the heap, those inside it, and the rest.
;
; Called by:
;	load_program, psp_calcsum
;
DEFPROC	psp_addsum
	ASSUME	DS:NOTHING, ES:NOTHING
	push	ax
	push	bx
	push	cx
	push	si
	mov	bx,ax			; BX = offset of next word in the image
	add	cx,ax			; CX = offset of the end
pas1:	cmp	bx,cx			; any words left?
	jae	pas9			; no
	mov	ax,ds:[PSP_HEAP]
	cmp	bx,ax			; is the next word before the heap?
	jb	pas2			; yes, so sum the words before it
	mov	ax,ds:[PSP_HEAPSIZE]
	cmp	bx,ax			; is it inside the heap?
	jb	pas4			; yes, so skip the words inside it
	mov	ax,cx			; no, so sum the rest
pas2:	cmp	ax,cx			; does the run extend past the end?
	jbe	pas3			; no
	mov	ax,cx
pas3:	push	cx
	call	pas8			; CX = # words in the run
pas3a:	lodsw
	add	dx,ax
	loop	pas3a
	pop	cx
	jmp	pas1
pas4:	push	cx
	call	pas8			; CX = # words in the run
	add	si,cx
	add	si,cx			; skip them
	pop	cx
	jmp	pas1
;
; Convert the run from BX to AX into a word count in CX, and advance BX
; past the run (any word that begins before AX belongs to the run).
;
pas8:	sub	ax,bx
	inc	ax
	shr	ax,1
	xchg	cx,ax			; CX = # words
	add	bx,cx
	add	bx,cx
	ret
pas9:	pop	si
	pop	cx
	pop	bx
	pop	ax
	ret
ENDPROC	psp_addsum

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; psp_calcsum
;
; Checksums the program's code and looks for a PSP block with the same code
; (see mcb_findpsp), whose code the program can share (at ring 3, a code block;
; see r3_share).  Its psp_findsum entry takes the checksum in DX of code that
; isn't in memory (ending at AX).
;
; Inputs:
;	DS:100h -> bytes to checksum
;	CX = end of region to checksum
;	PSP_HEAP and PSP_HEAPSIZE set by psp_heaprange
;
; Outputs:
;	AX = 16-bit checksum
;	CX = segment with matching checksum (zero if none)
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	load_program (also via psp_findsum)
;
DEFPROC	psp_calcsum
	ASSUME	DS:NOTHING, ES:NOTHING

	push	dx
	sub	dx,dx
	jcxz	crc8
	push	cx
	mov	si,100h			; SI -> 1st byte to sum
	sub	cx,si			; CX = # bytes to checksum
	mov	ax,si			; AX = offset of 1st byte in the image
	call	psp_addsum		; DX = checksum
	pop	ax
;
; Look for a PSP block with the same code (see mcb_findpsp).
;
crc1a:	call	mcb_findpsp		; CX = matching segment (zero if none)
;
; A ring 3 program can't run another program's code, so what matches is a
; code block, and CX becomes the program's own alias of it (see r3_share).
;
	cmp	cs:[prog_user],0	; ring 3 programs?
	je	crc8			; no
	call	r3_share

crc8:	xchg	ax,dx			; AX = checksum
	pop	dx
	ret
;
; psp_findsum is the same as psp_calcsum, but with the checksum (DX) of the
; code (ending at AX) already calculated, and the code not in memory (for
; psp_calcsum, SI is still 100h, where the code is; see r3_share).
;
	DEFLBL	psp_findsum,near
	push	dx
	sub	si,si			; SI = 0 (the code isn't in memory)
	jmp	crc1a
ENDPROC	psp_calcsum

DOS	ends

	end
