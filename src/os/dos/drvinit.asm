;
; BASIC-DOS Installable Device Driver Initialization
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	fpu.inc
	include	symapi.inc

	.8087

DOS	segment word public 'CODE'

	EXTNEAR	<next_line,set_ddint,dos_call5>
	EXTBYTE	<bpb_total>
	EXTWORD	<dos_seg,call5_gate,mem_size,init_base,init_len,init_data>
	EXTWORD	<key_boot,dos_code>
	EXTWORD	<fpu_seg,cfg_data>
	EXTLONG	<init_addr>
	EXTLONG	<dev_head,bpb_table>
	EXTWORD	<cbCacheData,cbCacheActive>
	EXTLONG	<pCacheInt21,pCacheData,pCacheFile,pCacheActive>

	ASSUME	CS:DOS, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cnt_devices
;
; Before sysinit builds the tables of BPBs and current directories, which
; can't grow later, reserve a drive for each "DEVICE=" setting (without using
; it up; see find_cfg), in case its driver is a block driver, up to 26 drives
; in all, and record the total in bpb_max (see load_devices).
;
; Inputs:
;	AX = # of drives
;
; Outputs:
;	AX = # of drives, including the reserved drives
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	sysinit
;
DEFPROC	cnt_devices
	push	dx
	push	es
	push	ss			; (our data; see sysinit_high)
	pop	es
	ASSUME	ES:DOS
	xchg	dx,ax			; DX = # of drives
	mov	di,[cfg_data]		; DI -> 1st line
cd1:	mov	si,offset CFG_DEVICE
	call	cmp_cfg
	jne	cd2			; not a DEVICE= line
	cmp	dl,26			; is there a drive letter left?
	jae	cd2			; no
	inc	dx
cd2:	call	next_line
	jnc	cd1
	xchg	ax,dx			; AX = # of drives, including reserved
	mov	es:[bpb_max],al
	pop	es
	ASSUME	ES:NOTHING
	pop	dx
	ret
ENDPROC	cnt_devices

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmp_cfg
;
; Checks whether a BDCONF line starts with a setting.
;
; Inputs:
;	CS:SI -> length-prefixed setting (eg, CFG_DEVICE), ES:DI -> line
;
; Outputs:
;	ZF set if it does (DI -> the setting's value), clear if not (DI
;	unchanged)
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	cnt_devices, load_devices
;
DEFPROC	cmp_cfg
	lods	byte ptr cs:[si]
	cbw
	xchg	cx,ax			; CX = length of the setting
	mov	ax,di
	cli				; avoid 8086 string interrupt errata
	repe	cmps byte ptr cs:[si],es:[di]
	sti
	je	cc9
	xchg	di,ax			; (XCHG preserves ZF)
cc9:	ret
ENDPROC	cmp_cfg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; load_devices
;
; Load the driver in every "DEVICE=" setting, in BDCONF order.  Unlike
; the BDIO drivers, these are single-header device files (with no
; relocations), starting with a DDH whose REQUEST handler also handles
; DDC_INIT; DDH_NEXT_OFF must be FFFFh, or a JMP SHORT in a dual-mode .COM
; file.  DDPI_BUFPTR points to the ASCIIZ arguments after the filename, and
; if INIT fails, it must leave no hooks behind.  A block driver's units are
; the drives after the others (DDPI_DRIVE is the first), as many as it
; returns in DDPI_UNITS, which can't be more than the drives that are left
; (see cnt_devices); if it returns none, it isn't installed (and it has
; reported why).  Each driver is added to the head of the driver list, and
; any failure is reported.
;
; A V (or "?") at the boot message sets every driver's DDPI_VERBOSE, so that
; it acts as if it had a /V argument (a "?" also steps through BDCONF's
; lines before they're used; see multi_cfg).  A "SWITCHES=/V" line does the
; same, but only for the DEVICE= lines after it, so we process both settings
; in one pass through the lines; any other SWITCHES= value is ignored.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX, DX, SI, DI
;
; Called by:
;	sysinit
;
DEFPROC	load_devices
	push	bx
	push	cx
	push	bp
	push	ds
	push	es
	push	ss			; (our data; see sysinit_high)
	pop	ds
	ASSUME	DS:DOS
	push	ds
	pop	es
	ASSUME	ES:DOS
	push	ds
	mov	ds,[dos_seg]
	mov	ax,[key_boot]		; (in the kernel's data)
	pop	ds
	cmp	al,'?'			; was the boot key "?"?
	jne	ld0			; no
	mov	al,'v'			; yes, so act as if it were V
ld0:	or	al,20h			; AL = boot key, in lower-case
	sub	al,'v'			; was it V?
	cmp	al,1			; (carry set if so)
	sbb	al,al			; AL = FFh if so, 0 if not
	mov	[cfg_verbose],al
	mov	di,[cfg_data]		; DI -> 1st line
	jmp	short ld1b

;
; Every DEVICE= driver is loaded, and a debugger may be one of them, so tell
; it where the kernel is (see symapi.inc), and then where each of BDIO's
; drivers is: the driver list is in memory order, a driver can have several
; headers, and DOS follows the last one.
;
ld9:	mov	dx,offset DOS_SYM
	mov	ah,SYMN_FILE
	int	INT_SYM
	mov	cx,[dos_code]
	mov	ds,[dos_seg]
	ASSUME	DS:NOTHING
	mov	ax,(SYMN_SEG SHL 8) OR SYMT_IMAGE
	int	INT_SYM
	push	ss
	pop	ds
	ASSUME	DS:DOS
	mov	dx,offset DEV_SYM
	mov	ah,SYMN_FILE
	int	INT_SYM
	mov	ds,[dos_seg]
	les	di,ds:[dev_head]	; (in the kernel's data)
	ASSUME	DS:NOTHING
ld9a:	mov	cx,es			; CX = a driver's segment
ld9b:	mov	dx,ds
	cmp	word ptr es:[di],-1	; its last header (and the list's)?
	je	ld9c			; yes
	les	di,es:[di]
	mov	dx,es			; DX = the next header's segment
	cmp	dx,cx			; the same driver's?
	je	ld9b			; yes
ld9c:	mov	ax,(SYMN_SEG SHL 8) OR SYMT_DEV
	int	INT_SYM
	mov	ax,es
	cmp	ax,cx			; is there another driver?
	jne	ld9a			; yes
	pop	es
	pop	ds
	pop	bp
	pop	cx
	pop	bx
	ret

	ASSUME	DS:DOS
ld1:	pop	di			; DI -> the last driver's filename
	push	ds
	pop	es
	ASSUME	ES:DOS
ld1a:	call	next_line
	jc	ld9			; no more
ld1b:	mov	si,offset CFG_DEVICE
	call	cmp_cfg			; a DEVICE= line?
	je	ld1c			; yes
	mov	si,offset CFG_SWITCHES
	call	cmp_cfg			; a SWITCHES= line?
	jne	ld1a			; no
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch character
	mov	ax,[di]
	cmp	al,dl			; does it start with a switch?
	jne	ld1a			; no
	or	ah,20h
	cmp	ah,'v'			; /V?
	jne	ld1a			; no
	mov	[cfg_verbose],-1
	jmp	ld1a
ld1c:	push	di
	ASSUME	ES:NOTHING
;
; Null-terminate the filename at DI, and set SI to its arguments, if any.
;
	mov	si,di
ld2:	lodsb
	cmp	al,' '			; space, tab, or null?
	ja	ld2			; no
	dec	si
	test	al,al
	jz	ld3a			; no arguments
	mov	byte ptr [si],0
ld3:	inc	si
	cmp	byte ptr [si],' '
	je	ld3
	cmp	byte ptr [si],CHR_TAB
	je	ld3
ld3a:
;
; Open the file, and allocate enough memory to read all of it.
;
	mov	dx,di
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jnc	ld3b
	jmp	ld8
ld3b:	xchg	bx,ax			; BX = handle
	mov	ah,SYMN_FILE
	int	INT_SYM			; tell a debugger (DS:DX -> its path)
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = file size
	jc	ld7
	test	dx,dx
	jnz	ld6
	cmp	ax,size DDH
	jb	ld6
	mov	cx,ax			; CX = file size
	add	ax,15
	rcr	ax,1			; (including any carry)
	shr	ax,1
	shr	ax,1
	shr	ax,1
	push	bx
	xchg	bx,ax			; BX = paras
	mov	ah,DOS_MEM_ALLOC
	int	21h
	pop	bx
	jc	ld7
	mov	es,ax			; ES = driver segment
	push	cx
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	pop	cx
	jc	ld4
	push	ds
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	mov	ah,DOS_HDL_READ
	int	21h			; read CX bytes into ES:0
	pop	ds
	ASSUME	DS:DOS
ld4:	pushf
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
	popf
	jc	ld5
	cmp	ax,cx			; did we read the entire file?
	jne	ld4a			; no
	cmp	es:[DDH_NEXT_OFF],-1	; a single header?
	je	ld4b			; yes
	cmp	byte ptr es:[DDH_NEXT_OFF],0EBh	; or a .COM's JMP SHORT?
	jne	ld4a			; no
ld4b:	cmp	es:[DDH_REQUEST],cx	; request handler inside the file?
	jb	ld10			; yes
ld4a:	mov	ax,ERR_BADFORMAT
ld5:	push	ax
	mov	ah,DOS_MEM_FREE
	int	21h
	pop	ax
	jmp	short ld8
ld6:	mov	ax,ERR_BADFORMAT
ld7:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
ld8:	mov	dx,offset VERB_FIND
	cmp	ax,ERR_NOFILE		; file not found?
	je	ld8a			; yes
	cmp	ax,ERR_NOPATH		; path not found?
	je	ld8a			; yes
	mov	dx,offset VERB_LOAD
ld8a:	EPRINTF	<"Warning: unable to %ls device %s">,<13,10>,ax,dx,cs,di
	jmp	ld1
;
; Initialize the driver, with a DDPI on the stack.  DDPI_END defaults to the
; end of the file, in case the driver doesn't set it.  The driver's block is
; its data segment (or selector), and we call it (and link it) through a code
; alias from CPU (see CPU_ALIAS), which in real mode is the same segment.  A
; block driver's units would be the next drives, as many as are left, and
; DDPI_VERBOSE (stored with DDPI_DRIVE) is FFh after a V at the boot message
; or a SWITCHES=/V line.
;
ld10:	sub	sp,size DDPI
	mov	bp,sp			; SS:BP -> DDPI
	DBGINIT	STRUCT,[bp],DDP
	mov	[bp].DDP_LEN,size DDPI
	mov	[bp].DDP_CMD,DDC_INIT
	mov	[bp].DDP_STATUS,0
	mov	[bp].DDPI_END._OFF,cx
	mov	[bp].DDPI_BUFPTR._OFF,si
	mov	[bp].DDPI_BUFPTR._SEG,ds
	mov	ah,[cfg_verbose]
	push	ds
	mov	ds,[dos_seg]
	mov	al,[bpb_total]		; (in the kernel's data)
	pop	ds
	ASSERT	<DDPI_DRIVE + 1>,EQ,<DDPI_VERBOSE>
	mov	word ptr [bp].DDPI_DRIVE,ax
	neg	al
	add	al,[bpb_max]
	mov	[bp].DDPI_UNITS,al	; AL = # of drives left
	mov	es:[DDH_DATA],es	; the driver's data segment
	push	cx			; save the file size
	push	es			; and the driver's data segment
	mov	bx,es
	mov	ax,(CPU_ALIAS SHL 8) OR MEMF_CODE
	call	far ptr DDINT_CPU	; AX = code selector (or segment)
	ASSERT	NC
	push	ax			; create far pointer to DDH_REQUEST
	push	es:[DDH_REQUEST]	; at [bp-8]
	push	ss
	pop	es
	mov	bx,bp			; ES:BX -> DDPI
	push	bp
	push	di
	push	ds
	call	dword ptr [bp-8]
	pop	ds
	pop	di
	pop	bp
	pop	ax			; toss DDH_REQUEST offset
	pop	dx			; DX = code selector (or segment)
	pop	es			; ES = driver's data segment
	pop	cx			; CX = file size
	mov	ah,byte ptr [bp].DDP_STATUS+1
	mov	al,[bp].DDPI_UNITS	; AL = # of units (block drivers)
	mov	bx,[bp].DDPI_END._OFF
	add	sp,size DDPI
	test	ah,DDSTAT_ERROR SHR 8
	jz	ld10a
	mov	ax,ERR_GENFAIL		; (freeing the block frees the alias)
	jmp	ld5
;
; A character driver that sets DDPI_END to zero (eg, NE2000.SYS, when it finds
; no adapter) or a block driver with no units isn't installed; otherwise, each
; unit's BPB (which sysinit reserved, zeroed) gets its drive # and the driver
; (and like HDD's, is non-removable), and the drive becomes valid.
;
ld10a:	test	es:[DDH_ATTR],DDATTR_CHAR
	jz	ld10b			; a block driver
	test	bx,bx			; does its end say "not needed"?
	jnz	ld10f			; no
	jmp	short ld10c		; yes, so it isn't installed
ld10b:	test	al,al			; any units?
	jnz	ld10d			; yes
ld10c:	mov	ah,DOS_MEM_FREE		; no, so it isn't installed
	int	21h
	jmp	ld1
ld10d:	push	cx
	push	es
	mov	es,[dos_seg]
	ASSUME	ES:DOS
	cbw
	xchg	cx,ax			; CX = # of units
	mov	al,size BPBEX
	mul	es:[bpb_total]
	add	ax,es:[bpb_table]._OFF
	xchg	di,ax			; DI -> the 1st unit's BPB
	mov	al,es:[bpb_total]	; AL = its drive #
ld10e:	DBGINIT	STRUCT,es:[di],BPB
	mov	es:[di].BPB_DRIVE,al
	mov	es:[di].BPB_DEVICE._SEG,dx
	IFDEF	DOS32
	mov	es:[di].BPB_FREECLNS16,-1
	ELSE
	mov	es:[di].BPB_FREECLNS,-1
	ENDIF
	mov	es:[di].BPB_FIXED,1
	add	di,size BPBEX
	inc	ax
	loop	ld10e
	mov	es:[bpb_total],al
	mov	es:[bpb_table]._SEG,di
	pop	es
	ASSUME	ES:NOTHING
	pop	cx
;
; Release any memory beyond the driver's end, and add it to the driver list
; (with its code selector, in DX).
;
ld10f:	cmp	bx,cx
	jae	ld11
	add	bx,15
	mov	cl,4
	shr	bx,cl
	mov	ah,DOS_MEM_REALLOC
	int	21h
;
; Name the driver's memory block after the device, and have the block own
; itself (like a resident program), so that MEM lists it by name.
;
ld11:	push	dx
	mov	cx,es
	mov	bx,cx			; BX = owner (the block itself)
	mov	dx,-1			; DX:CX = block
	mov	si,DDH_NAME		; ES:SI -> name
	mov	ax,(CPU_SETBLK SHL 8) OR MCBTYPE_NONE
	call	far ptr DDINT_CPU
	pop	dx			; DX = code selector (or segment)
	push	ds
;
; Tell a debugger where the driver is (see symapi.inc).
;
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	mov	cx,dx
	mov	ax,(SYMN_SEG SHL 8) OR SYMT_IMAGE
	int	INT_SYM
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	mov	ax,dx
	xchg	ax,[DD_LIST]._SEG
	mov	es:[DDH_NEXT_SEG],ax
	sub	ax,ax
	xchg	ax,[DD_LIST]._OFF
	mov	es:[DDH_NEXT_OFF],ax
	pop	ds
	ASSUME	DS:DOS
	mov	es,[dos_seg]
	ASSUME	ES:DOS
	mov	es:[dev_head]._OFF,0	; keep dev_head in sync with DD_LIST
	mov	es:[dev_head]._SEG,dx
	ASSUME	ES:NOTHING
	jmp	ld1
ENDPROC	load_devices

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; move_init
;
; Moves sysinit's code and data (everything from SI, rounded down to a
; paragraph, through DI, which includes the stack below sysinit_start) to a
; block that CPU allocates at the top of conventional memory, and returns
; selectors for it, with the same offsets.
;
; Inputs:
;	SI = offset of the start, DI = offset of the end
;	BP = address of the kernel (from devinit; also in dos_addr)
;	DS = kernel's data segment (or selector)
;
; Outputs:
;	AX = code selector (or segment), DX = data selector (or segment)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	sysinit
;
	ASSUME	DS:DOS
DEFPROC	move_init
	and	si,0FFF0h
	mov	[init_base],si
	sub	di,si
	mov	[init_len],di
	mov	[init_pkt].MV_LEN.LW,di
	add	bp,si
	mov	[init_pkt].MV_SRC.LW,bp
	adc	[init_pkt].MV_SRC.HW,0
	push	si
	sub	si,si			; SI:DI = length
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,(CPU_ALLOC SHL 8) OR MEMF_LOW OR MEMF_HIGH OR MEMF_NONE
	call	far ptr DDINT_CPU	; DX:CX = address
	ASSERT	NC
	mov	[init_addr].LW,cx
	mov	[init_addr].HW,dx
	mov	[init_pkt].MV_DST.LW,cx
	mov	[init_pkt].MV_DST.HW,dx
	push	ds
	pop	es
	mov	bx,offset init_pkt	; ES:BX -> MOVEPKT
	mov	ah,CPU_MOVE
	call	far ptr DDINT_CPU
	pop	si
	mov	cx,[init_addr].LW
	mov	dx,[init_addr].HW
	sub	cx,si
	sbb	dx,0			; DX:CX = address of offset 0
	mov	si,1
	sub	di,di			; SI:DI = 64K
	mov	ax,CPU_MAP SHL 8	; AL = 0 (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = data selector
	ASSERT	NC
	mov	es,ax
	mov	es:[init_data],ax	; (in the new copy)
	push	ax
	xchg	bx,ax
	mov	ax,(CPU_ALIAS SHL 8) OR MEMF_CODE
	call	far ptr DDINT_CPU	; AX = code selector
	ASSERT	NC
	pop	dx
	ret
ENDPROC	move_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mem_total
;
; Records the total memory in mem_size (see DV_MEM_SIZE): the conventional
; memory in AX, plus all the memory that CPU describes above 1Mb, other
; than addresses with no memory (eg, below a COMPAQ's built-in memory).
;
; Inputs:
;	AX = Kb of conventional memory
;
; Outputs:
;	None (mem_size is updated)
;
; Modifies:
;	CX, DX
;
; Called by:
;	sysinit
;
	ASSUME	DS:DOS
DEFPROC	mem_total
	push	ax
	push	bx
	push	si
	push	di
	push	es
	sub	sp,size PMB
	mov	di,sp
	push	ss
	pop	es			; ES:DI -> PMB buffer
	xchg	si,ax			; SI = Kb so far
	sub	bx,bx			; BX = PMB #
mt1:	mov	ah,CPU_QUERY
	call	far ptr DDINT_CPU
	jc	mt9			; no more
	cmp	es:[di].PMB_ADDR.HW,10h	; is the block above 1Mb?
	jb	mt2			; no
	cmp	es:[di].PMB_TYPE,PMBTYPE_RSVD
	je	mt2			; (it isn't memory)
	mov	ax,es:[di].PMB_LEN.LW
	mov	dx,es:[di].PMB_LEN.HW
	mov	cx,1024
	div	cx
	add	si,ax			; add its Kb
mt2:	inc	bx
	jmp	mt1
mt9:	mov	[mem_size],si
	add	sp,size PMB
	pop	es
	pop	di
	pop	si
	pop	bx
	pop	ax
	ret
ENDPROC	mem_total

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_size
;
; Changes the length of the kernel's block (from devinit) to BX bytes (ie,
; the offset where its tables end), or with BX = 0, to as much as possible,
; so that sysinit can build its tables after the kernel and then give the
; rest back.
;
; Inputs:
;	BX = length (or zero)
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	sysinit
;
	ASSUME	DS:NOTHING
DEFPROC	dos_size
	push	cx
	push	dx
	push	si
	push	di
	mov	di,bx
	sub	si,si			; SI:DI = length
	test	bx,bx
	jnz	dz1
	dec	si			; (more than there could be)
dz1:	mov	cx,cs:[dos_addr]
	sub	dx,dx			; DX:CX = address of the kernel
	mov	ah,CPU_REALLOC
	call	far ptr DDINT_CPU
	jnc	dz9
	mov	si,dx
	mov	di,cx			; SI:DI = the longest it could be
	mov	cx,cs:[dos_addr]
	sub	dx,dx
	mov	ah,CPU_REALLOC
	call	far ptr DDINT_CPU
	ASSERT	NC
dz9:	pop	di
	pop	si
	pop	dx
	pop	cx
	ret
ENDPROC	dos_size

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; map_dos
;
; Returns a segment (or selector) for a disk buffer (a BUFHDR followed by a
; sector) at offset AX in the kernel's block from CPU (see CPU_MAP), so that
; the BUFHDR is at offset 0.  Its map_buf entry takes the buffer's address
; (in the first 64K) in CX instead.
;
; Inputs:
;	AX = offset of the buffer, or CX = address of the buffer (map_buf)
;
; Outputs:
;	AX = segment (or selector)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	sysinit (also via map_buf)
;
DEFPROC	map_dos
	mov	cx,cs:[dos_addr]
	sub	dx,dx
	add	cx,ax
	adc	dx,dx			; DX:CX = address of the buffer
	jmp	short mb1
	DEFLBL	map_buf,near
	sub	dx,dx			; DX:CX = address of the buffer
mb1:	push	si
	push	di
	sub	si,si
	mov	di,size BUFHDR + 512	; SI:DI = length
	mov	ax,CPU_MAP SHL 8	; AL = 0 (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = selector
	ASSERT	NC
	pop	di
	pop	si
	ret
ENDPROC	map_dos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_call5
;
; INT_DOSCALL5 * 4 holds a far jump to dos_call5 rather than a vector (a
; PSP's CALL 5 reaches it by wrapping around at 1Mb), so we store it through
; a segment (or selector) for the first 64K from CPU (see CPU_MAP), which we
; then give back (CPU_UNMAP).
;
; Inputs:
;	DS = DOS
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, DI, ES
;
; Called by:
;	sysinit
;
DEFPROC	set_call5
	push	bx
	push	si
	sub	cx,cx
	sub	dx,dx			; DX:CX = address 0
	mov	si,1
	sub	di,di			; SI:DI = 64K
	mov	ax,CPU_MAP SHL 8	; AL = 0 (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = selector, CX = # of selectors
	ASSERT	NC
	mov	es,ax
	mov	di,INT_DOSCALL5 * 4
	mov	ax,offset dos_call5
	call	set_ddint
	mov	bx,es			; BX = selector to free
	push	ds
	pop	es			; (ES can't hold the selector we free)
	test	bx,bx			; protected mode?
	jz	sc9			; no (segment 0 needs no CPU_UNMAP)
	mov	ah,CPU_UNMAP
	call	far ptr DDINT_CPU
	ASSERT	NC
;
; In protected mode, a PSP's CALL 5 goes through the SEL_CALL5 call gate to
; the jump we just stored (see psp_setmem).
;
	ASSUME	DS:DOS
	mov	es,[dos_seg]
	ASSUME	ES:DOS
	mov	es:[call5_gate],SEL_CALL5
	ASSUME	DS:NOTHING, ES:NOTHING
sc9:	pop	si
	pop	bx
	ret
ENDPROC	set_call5

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; init_fpu
;
; If FPU uses an FPU, we allocate a block for every session's FPU state
; (FPU_STATE bytes each, in SCB_NUM order), store FNINIT's state in each, and
; record the block's segment (or selector) in fpu_seg, so that scb_switch
; switches FPU states with the sessions.  If the block can't be allocated,
; the sessions share one FPU state (so they could disturb each other's FPU
; operations).
;
; Inputs:
;	AL = # of sessions, DH = FPU type (FPUTYPE_*, from IOCTL_GETFPU)
;	ES = DOS
;
; Outputs:
;	None (fpu_seg is set if the block was allocated)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	init_sess
;
	ASSUME	ES:DOS
DEFPROC	init_fpu
	cmp	dh,FPUTYPE_8087		; does FPU use an FPU?
	jne	if9			; no
	mov	ah,FPU_STATE
	mul	ah
	xchg	di,ax
	sub	si,si			; SI:DI = length of the states
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,CPU_ALLOC SHL 8	; AL = 0 (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = segment (or selector)
	jc	if9
	mov	es:[fpu_seg],ax
	push	es
	mov	es,ax
	ASSUME	ES:NOTHING
	mov	cx,di			; CX = length
	sub	di,di
	fninit
if3:	fsave	es:[di]			; (which also does an FNINIT)
	add	di,FPU_STATE
	cmp	di,cx
	jb	if3
	fwait
	pop	es
if9:	ret
ENDPROC	init_fpu

	DEFWORD	dos_addr,0		; kernel's address (see sysinit)
	DEFBYTE	bpb_max,0		; # of drives, including reserved drives
	DEFBYTE	cfg_verbose,0		; FFh after a V (or ?) or SWITCHES=/V
init_pkt	MOVEPKT	<0,0,0>

CFG_DEVICE	db	7,"DEVICE="
CFG_SWITCHES	db	9,"SWITCHES="
;
; The symbol files of the kernel and of BDIO's drivers (see load_devices),
; which are in the root of the system drive, as they are.
;
	IFDEF	DOS32
DOS_SYM		db	"BDOS32.SYM",0
	ELSE
DOS_SYM		db	"BDOS.SYM",0
	ENDIF
DEV_SYM		db	"BDIO.SYM",0
VERB_FIND	db	"find",0
VERB_LOAD	db	"load",0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cache_int21
;
; The sole purpose of this function is to intercept OPEN and READ requests
; that occur during our DOSUTIL LOAD operations, which we also know will be
; completely sequential (and therefore our caching logic can be very simple).
;
; This allows us to preload multiple copies of COMMAND.COM into memory without
; having to reread the file from disk every time.  Since we run on the caller's
; stack, we get our data segment (or selector) from init_data.
;
; A 64K machine has only one SHELL, and needs all the memory it can get to
; load it, so there, sysinit doesn't install this, and sysinit_tail gives it
; back with the rest of sysinit's code; that's why this must be the last thing
; in this module, which is linked right before systail.asm.
;
; Inputs:
;	AH = DOS function #
;
; Outputs:
;	Varies (function-specific)
;
; Modifies:
;	AX, DX (or what the function passed on modifies)
;
; Called by:
;	sysinit (installs it)
;
	EVEN				; (it's also the top of our stack)
DEFPROC	cache_int21,FAR
	cmp	ah,DOS_HDL_OPEN
	jne	ci2

	push	ax
	push	cx
	push	si
	push	di
	push	es
	mov	si,dx
	DOSUTIL	STRLEN			; AX = length of string at DS:SI
	xchg	cx,ax			; CX = length
	les	di,[pCacheFile]		; ES:DI -> previous filename, if any
	sub	ax,ax			; AX = 0 (no active cache data)
	test	di,di			; is there a previous filename?
	jz	ci1			; no
	repe	cmpsb			; does previous filename match current?
	jne	ci1			; no
	mov	ax,[pCacheData]._OFF	; yes, init active cache data
ci1:	mov	es,cs:[init_data]
	ASSUME	ES:DOS
	mov	[pCacheActive]._OFF,ax
	mov	ax,[pCacheData]._SEG
	mov	[pCacheActive]._SEG,ax
	mov	ax,[cbCacheData]
	mov	[cbCacheActive],ax
	mov	[pCacheFile]._OFF,dx	; in any case, remember this filename
	mov	[pCacheFile]._SEG,ds
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	pop	si
	pop	cx
	pop	ax
	jmp	ci9

ci2:	cmp	ah,DOS_HDL_SEEK
	jne	ci4
	cmp	[pCacheActive]._OFF,0	; is the cached file open?
	je	ci9			; no
;
; Only SEEK_BEG and SEEK_END are supported (with offsets in DX), since those
; are the only methods load_program uses.
;
	push	bx
	push	es
	mov	es,cs:[init_data]
	ASSUME	ES:DOS
	mov	bx,dx			; BX = offset
	sub	al,SEEK_END
	cmp	al,1			; carry set if SEEK_END
	sbb	ax,ax
	and	ax,[cbCacheData]
	add	bx,ax			; BX = new position
	mov	ax,[pCacheData]._OFF
	add	ax,bx
	mov	[pCacheActive]._OFF,ax
	mov	ax,[cbCacheData]
	sub	ax,bx
	mov	[cbCacheActive],ax
	xchg	ax,bx			; DX:AX = new position
	sub	dx,dx
	pop	es
	ASSUME	ES:NOTHING
	pop	bx
	jmp	short ci10		; (carry is clear)

ci4:	cmp	ah,DOS_HDL_READ
	jne	ci9

	push	cx
	push	si
	push	di
	push	ds
	push	es
	push	ds
	pop	es
	mov	di,dx			; ES:DI -> destination
	lds	si,[pCacheActive]	; DS:SI -> source data
	test	si,si			; does any source data exist?
	stc
	jz	ci8			; no
	mov	ax,cx			; AX = # bytes to copy
	cmp	ax,[cbCacheActive]	; do we have as much data as requested?
	jbe	ci3			; yes
	mov	ax,[cbCacheActive]	; no
ci3:	mov	cx,ax
	rep	movsb
	mov	es,cs:[init_data]
	ASSUME	ES:DOS
	sub	[cbCacheActive],ax
	add	[pCacheActive]._OFF,ax
	ASSERT	NC
	ASSUME	ES:NOTHING
ci8:	pop	es
	pop	ds
	pop	di
	pop	si
	pop	cx
	jnc	ci10

ci9:	pushf
	call	[pCacheInt21]
ci10:	ret	2
ENDPROC	cache_int21

DOS	ends

	end
