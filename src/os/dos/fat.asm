;
; BASIC-DOS FAT Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTNEAR	<read_buffer,get_bpb,get_wcln,scb_release>
	EXTBYTE	<scb_locked>
	IFDEF	DOS32
	EXTNEAR	<get_cln32,set_cln32>
	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fat_pos
;
; Locate a FAT entry for get_cln and set_cln.  FAT12 and FAT16 differ only
; in their entry width and mask; all sector and bit-offset arithmetic is shared.
; Start with CLN * 4 nibbles, then subtract CLN for FAT12's 3-nibble entries.
; Keep the offset in DX:AX so FAT16 entries beyond 64K remain addressable.
;
; Inputs:
;	DX = CLN
;	DI -> BPB
;
; Outputs:
;	DX = FAT LBA
;	BX = byte offset within sector
;	CL = shift within the first byte (0 or 4)
;	BP = entry mask (0FFFh or FFFFh)
;
; Modifies:
;	BX, CX, DX, BP (AX preserved for set_cln)
;
; Called by:
;	get_cln, set_cln
;
DEFPROC	fat_pos,DOS
	push	ax
	mov	bx,dx
	xchg	ax,dx
	sub	dx,dx
	shl	ax,1
	rcl	dx,1
	shl	ax,1
	rcl	dx,1			; DX:AX = CLN * 4 nibbles (FAT16)
	mov	bp,0FFFh
	cmp	cs:[di].BPB_CLUSTERS,CLN_FAT12 ; fewer than 4085 clusters means FAT12
	jb	fp1
	mov	bp,0FFFFh
	sub	bx,bx			; FAT16 keeps all 4 nibbles
fp1:	sub	ax,bx
	sbb	dx,0			; FAT12 subtracts CLN, leaving CLN * 3 nibbles
	mov	bx,ax			; save low offset bits for byte and nibble offsets
	mov	cl,10
	shr	ax,cl			; 1024 nibbles per sector
	mov	cl,6
	shl	dx,cl			; include the offset bits above bit 15
	or	dx,ax			; DX = FAT sector
	add	dx,cs:[di].BPB_RESSECS
	mov	cl,bl
	and	cl,1
	shl	cl,1
	shl	cl,1			; CL = bit offset within first byte (0 or 4)
	and	bx,03FFh		; nibble offset within sector
	shr	bx,1			; BX = byte offset within sector
	pop	ax
	ret
ENDPROC	fat_pos

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_fat
;
; Read a FAT sector, whose LBA always fits in 16 bits (see read_buffer).
;
; Inputs:
;	DX = LBA
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DS:SI -> sector data
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, SI, DS
;
; Called by:
;	get_cln, set_cln
;
DEFPROC	read_fat,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	al,cs:[di].BPB_DRIVE
	mov	ah,0			; (BASDOS32 ignores AH)
	mov	si,offset FAT_BUFHDR
	jmp	read_buffer
ENDPROC	read_fat

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_cln (see also: get_cln)
;
; For the CLN in DX, set its FAT entry to the value in AX, using the BPB at DI.
;
; The FAT sector (or sectors, if the entry straddles a sector boundary) is
; modified in a FAT buffer and marked dirty; it will be written to every FAT copy
; when the buffer is reused or flushed (see write_buffer).
;
; Inputs:
;	AX = new FAT entry value (set_cln masks to 12 bits on FAT12)
;	DX = CLN
;	DI -> BPB
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX
;
; Called by:
;	alloc_cln, free_clns, resize_file
;
DEFPROC	set_cln,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	IFDEF	DOS32
	X32	<cmp word ptr cs:[di].BPB_ROOTCLN,0>
	je	sc1			; not FAT32 (so CLNs are 16 bits)
	jmp	set_cln32
sc1:
	ENDIF
	push	bx
	push	cx
	push	dx
	push	si
	push	bp
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
;
; Invalidate before changing the FAT, including a partially failed update.
;
	X32I	<mov [di].BPB_FREECLNS,-1>,-1
	call	fat_pos			; BX = byte offset, CL = shift, BP = entry mask
	and	ax,bp			; mask the value to the FAT's entry width
	shl	ax,cl			; position its bits within the two bytes
	shl	bp,cl
	not	bp			; bits belonging to adjacent entries
	mov	cx,bp			; CX = bits to preserve in each byte
	xchg	bp,ax			; BP = shifted value
	call	read_fat
	ASSUME	DS:NOTHING
	jc	sc9
	xchg	ax,bp
;
; Both FAT widths use the same byte updates.  Only FAT12 entries can cross
; a sector boundary, in which case read_buffer also writes the first sector.
;
	and	[si+bx],cl
	or	[si+bx],al
	mov	[si-size BUFHDR].BUF_DIRTY,1
	inc	bx
	cmp	bx,512			; does the second byte belong to the next sector?
	jb	sc2
	push	ax
	inc	dx
	call	read_fat
	pop	bx			; BX = shifted value (from AX)
	jc	sc9			; leave the buffer error in AX
	xchg	ax,bx
	sub	bx,bx
sc2:	and	[si+bx],ch
	or	[si+bx],ah
	mov	[si-size BUFHDR].BUF_DIRTY,1
	clc

sc9:	pop	ds
	ASSUME	DS:NOTHING
	pop	bp
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	set_cln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; alloc_cln
;
; Allocate a free cluster, mark it as the end of a chain, and if a previous
; CLN is specified, link the previous CLN to the new CLN.
;
; The search starts at BPB_NEXTCLN (the cluster after the last one allocated),
; wrapping around to the first cluster, so every cluster is still checked
; before the disk is considered full; BPB_NEXTCLN is reset whenever the BPB
; is rebuilt (eg, after a media change).
;
; Inputs:
;	DX = previous CLN (0 if none)
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DX = new CLN
;	On failure, carry set, AX = error code (eg, ERR_DISKFULL)
;
; Modifies:
;	AX, DX
;
; Called by:
;	add_dirent, dsk_mkdir, get_wcln
;
DEFPROC	alloc_cln,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push bx>
	X32	<push cx>
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	X32	<mov bx,dx>		; BX = previous CLN
	X32	<mov cx,[di].BPB_CLUSTERS>	; CX = # clusters to check
	X32	<mov dx,[di+BPB_NEXTCLN]>	; DX = first CLN to check
ac1:	call	chk_cln			; is DX past the end (or unknown)?
	jb	ac1a			; no
	X32I	<mov dx,2>,0		; yes, so wrap around to the first
ac1a:	X32	<push dx>
	call	get_cln			; DX = FAT entry for CLN
	jc	ac7
	X32	<test dx,dx>		; is the cluster free?
	X32	<pop dx>
	jz	ac2			; yes
	X32	<inc dx>		; no, advance to the next CLN
	LOOP32	ac1
	mov	ax,ERR_DISKFULL
	stc
	jmp	short ac9
ac7:	X32	<pop dx>
	jmp	short ac9

ac2:	X32I	<mov ax,CLN_LAST>,0FFFh
	call	set_cln			; mark new CLN as the end of a chain
	jc	ac9
	X32	<inc dx>
	X32	<mov [di+BPB_NEXTCLN],dx>; the next search starts after it
	X32	<dec dx>
	X32	<test bx,bx>		; was a previous CLN specified?
	jz	ac9			; no (and carry is clear)
	X32	<mov ax,dx>		; AX = new CLN
	X32	<xchg dx,bx>		; DX = previous CLN, BX = new CLN
	call	set_cln			; link previous CLN to new CLN
	X32	<xchg dx,bx>		; DX = new CLN

ac9:	pop	ds
	ASSUME	DS:NOTHING
	X32	<pop cx>
	X32	<pop bx>
	ret
ENDPROC	alloc_cln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; free_clns
;
; Free every cluster in the chain beginning with the specified CLN.  We stop
; at a cluster that's already free, without modifying the FAT (eg, dsk_mkdir's
; new cluster, if its allocation was discarded; see drop_buffers).
;
; Inputs:
;	DX = first CLN of chain (0 if none)
;	DI -> BPB
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX
;
; Called by:
;	del_dirent, dsk_mkdir, dsk_rmdir, resize_file, sfb_create
;
DEFPROC	free_clns,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push bx>
	X32	<push cx>
	X32	<mov cx,cs:[di].BPB_CLUSTERS>; CX = limit (for a bad chain)
fc1:	call	chk_cln			; is CLN a valid data cluster?
	jae	fc8			; no, so we're done
	X32	<mov bx,dx>		; BX = current CLN
	call	get_cln			; DX = next CLN
	jc	fc9
	X32	<test dx,dx>		; is the current CLN already free?
	jz	fc9			; yes (and carry is clear)
	X32	<xchg dx,bx>		; DX = current CLN, BX = next CLN
	X32I	<mov ax,CLN_FREE>,0
	call	set_cln			; mark current CLN free
	jc	fc9
	X32	<mov dx,bx>		; DX = next CLN
	LOOP32	fc1
fc8:	clc
fc9:	X32	<pop cx>
	X32	<pop bx>
	ret
ENDPROC	free_clns

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_cln
;
; Find the CLN corresponding to CURPOS (see walk_cln).
;
; Inputs:
;	BX -> SFB
;	DI -> BPB
;
; Outputs:
;	On success, DX = CLN, carry clear
;	On failure, AX = error code, carry set
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	resize_file, sfb_read
;
DEFPROC	find_cln,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	X32	<push cx>
	call	walk_cln		; DX = CLN
	X32	<pop cx>
	ret
ENDPROC	find_cln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; walk_cln (for find_cln and get_wcln)
;
; Walk the cluster chain toward the cluster containing CURPOS, starting from
; the SFB's cluster hint, unless the hint is beyond that cluster, in which case
; we start from the file's first cluster (which the caller must ensure exists).
;
; The hint (SFB_HINTCLN) is a CLN known to be at cluster index SFB_HINTIDX in
; the file.  We update it here, and it follows sequential reads and writes (see
; next_hint), so seeks rarely require walking the chain from the beginning.
; Since it doesn't depend on CURPOS, seeks don't affect it, but like SFB_CLN,
; it's only valid as long as the chain isn't shortened (see resize_file).
;
; Inputs:
;	BX -> SFB
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DX = last CLN reached (which is also the new
;	hint), and CX = # clusters past DX still needed to reach CURPOS (zero
;	unless the chain ended first)
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	find_cln, get_wcln
;
DEFPROC	walk_cln,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	IFDEF	DOS32
	X32	<mov ax,[bx].SFB_CURPOS.LW>
	X32	<sub dx,dx>
	mov	cx,[di].BPB_CLUSBYTES
	ZX32	cx
	X32	<div cx>		; AX = cluster index of CURPOS
	ELSE
	mov	ax,[bx].SFB_CURPOS.LW
	mov	dx,[bx].SFB_CURPOS.HW
	cmp	dx,[di].BPB_CLUSBYTES	; would the division overflow?
	jae	wc8			; yes (the position is far too large)
	div	[di].BPB_CLUSBYTES	; AX = cluster index of CURPOS
	ENDIF
	X32	<xchg cx,ax>		; CX = target index
	X32	<mov si,[bx+SFB_HINTIDX]>; SI = hint index
	X32	<mov dx,[bx+SFB_HINTCLN]>; DX = hint CLN
	X32	<test dx,dx>		; is there a hint?
	jz	wc1			; no
	X32	<cmp si,cx>		; is the hint beyond the target?
	jbe	wc2			; no
wc1:	X32	<sub si,si>
	X32	<mov dx,[bx].SFB_CLN>	; start with the first CLN (index 0)
wc2:	X32	<push cx>		; save the target index
	X32	<sub cx,si>		; CX = # clusters to advance
	JCXZ32	wc6
wc3:	X32	<mov si,dx>		; SI = current CLN
	call	get_cln			; DX = next CLN
	jc	wc7
	call	chk_cln			; is the next CLN valid?
	jae	wc5			; no (the chain ended)
	LOOP32	wc3
	jmp	short wc6
wc5:	X32	<mov dx,si>		; DX = last CLN of the chain
wc6:	X32	<pop ax>
	X32	<sub ax,cx>		; AX = index of DX (and carry is clear)
	X32	<mov [bx+SFB_HINTIDX],ax>
	X32	<mov [bx+SFB_HINTCLN],dx>
	ret
wc7:	X32	<pop cx>
	ret
	IFNDEF	DOS32
wc8:	mov	ax,ERR_DISKFULL
	stc
	ret
	ENDIF
ENDPROC	walk_cln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_cln
;
; Checks for a valid data cluster (as opposed to, say, the end of a chain).
;
; Inputs:
;	DX = CLN
;	DI -> BPB
;
; Outputs:
;	Carry set if it's valid ("below"), with AX = CLN - 2 (ie, its index)
;
; Modifies:
;	AX
;
; Called by:
;	add_dirent, alloc_cln, dir_lba, free_clns, get_wcln, walk_cln
;
DEFPROC	chk_cln,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<mov ax,dx>
	X32	<dec ax>
	X32	<dec ax>
	X32	<cmp ax,cs:[di].BPB_CLUSTERS>
	ret
ENDPROC	chk_cln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; next_hint
;
; Called whenever a file's current CLN advances to the next CLN in its chain,
; so that the SFB's cluster hint (see walk_cln) can follow it.
;
; Inputs:
;	AX = next CLN (from get_cln)
;	DX = current CLN
;	BX -> SFB
;	DI -> BPB
;
; Outputs:
;	AX = next CLN, or zero if it's not a valid data cluster (eg, the end
;	of the chain); carry clear
;
; Modifies:
;	AX
;
; Called by:
;	advance_cln, merge_clns
;
DEFPROC	next_hint,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	X32	<push ax>
	X32I	<sub ax,2>,0
	X32	<cmp ax,[di].BPB_CLUSTERS>; is the next CLN valid?
	X32	<pop ax>
	jb	nh1			; yes
	X32	<sub ax,ax>		; no (and carry is clear)
	ret
nh1:	X32	<cmp [bx+SFB_HINTCLN],dx>	; is the hint the current CLN?
	jne	nh9			; no
	X32	<mov [bx+SFB_HINTCLN],ax>	; yes, so advance it
	X32	<inc word ptr [bx+SFB_HINTIDX]>
nh9:	clc
	ret
ENDPROC	next_hint

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; advance_cln
;
; Advance SFB_CURCLN and its hint if CURPOS is at a cluster boundary.  Clear
; CURCLN before the FAT lookup, leaving it invalid if the lookup fails.
;
; Inputs:
;	DS:BX -> SFB
;	DS:DI -> BPB
;
; Outputs:
;	On success, carry clear, SFB_CURCLN and its hint updated if CURPOS
;	is at a cluster boundary (SFB_CURCLN is zero at the end of the chain)
;	On failure, carry set, AX = error code, SFB_CURCLN = 0
;
; Modifies:
;	AX
;
; Called by:
;	sfb_read, write_file
;
DEFPROC	advance_cln,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	ax,[di].BPB_CLUSBYTES
	dec	ax
	test	[bx].SFB_CURPOS.LW,ax	; is CURPOS at a cluster boundary?
	jnz	anc9			; no (and carry is clear)
	X32	<push dx>
	X32	<sub dx,dx>
	X32	<xchg dx,[bx].SFB_CURCLN>; DX = current CLN (and zero CURCLN)
	X32	<push dx>
	call	get_cln
	jc	anc7			; keep the error code in AX
	X32	<xchg ax,dx>		; AX = next CLN
anc7:	X32	<pop dx>		; DX = current CLN
	jc	anc8
	call	next_hint		; AX = next CLN (zero if none)
	X32	<mov [bx].SFB_CURCLN,ax>
anc8:	X32	<pop dx>
anc9:	ret
ENDPROC	advance_cln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; merge_clns (for sfb_read)
;
; Limit a read beginning in SFB_CURCLN to the bytes available in that cluster
; and in any clusters of the chain that immediately follow it on disk, so that
; a single request can read them all.
;
; Inputs:
;	BX -> SFB
;	CX = # bytes requested
;	DX = offset within SFB_CURCLN
;	DI -> BPB
;
; Outputs:
;	CX = # bytes to read
;	SI = CLN containing the last byte to read
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	clns_request
;
DEFPROC	merge_clns,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	X32	<push dx>
	X32	<mov si,[bx].SFB_CURCLN>	; SI = current CLN
	mov	ax,[di].BPB_CLUSBYTES
	sub	ax,dx			; AX = bytes available through SI
mc1:	cmp	cx,ax			; are enough bytes available?
	jbe	mc9			; yes
	push	ax
	X32	<mov dx,si>
	call	get_cln			; DX = next CLN
	X32	<xchg ax,dx>		; AX = next CLN
	X32	<mov dx,si>		; DX = current CLN
	X32	<inc si>		; SI = next cluster on disk
	jc	mc6			; stop at a FAT error (reported later)
	call	next_hint		; AX = next CLN (zero if none)
	X32	<cmp ax,si>		; is the next CLN next on disk too?
	jne	mc6			; no
	pop	ax
	add	ax,[di].BPB_CLUSBYTES	; AX = bytes available through SI
	jnc	mc1			; (unless that's too many bytes)
	sub	ax,[di].BPB_CLUSBYTES
	push	ax
mc6:	pop	ax
	X32	<dec si>		; SI = last CLN that can be read
	xchg	cx,ax			; CX = bytes available
mc9:	X32	<pop dx>
	ret
ENDPROC	merge_clns

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_cln (see also: read_fat in boot.asm)
;
; For the CLN in DX, get the next CLN in DX, using the BPB at DI.
;
; Inputs:
;	DX = CLN
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DX = CLN
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX
;
; Called by:
;	add_dirent, advance_cln, alloc_cln, dir_lba, dsk_getinfo, free_clns,
;	merge_clns, resize_file, walk_cln
;
DEFPROC	get_cln,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	IFDEF	DOS32
	X32	<cmp word ptr cs:[di].BPB_ROOTCLN,0>
	je	gc1			; not FAT32 (so CLNs are 16 bits)
	jmp	get_cln32
gc1:
	ENDIF
	push	bx
	push	cx
	push	si
	push	bp
	push	ds
	call	fat_pos			; BX = byte offset, CL = shift, BP = entry mask
	call	read_fat
	jc	gc9
;
; Read both bytes, including the FAT12 sector-boundary case, then extract
; the entry's bits using the shift and mask supplied by fat_pos.
;
	mov	ah,[si+bx]		; AH = first byte
	inc	bx
	cmp	bx,512			; does the second byte belong to the next sector?
	jb	gc2
	push	ax
	inc	dx
	call	read_fat
	pop	bx			; BH = first byte (saved in AH)
	jc	gc9			; leave the buffer error in AX
	mov	ah,bh
	sub	bx,bx
gc2:	mov	dl,ah
	mov	dh,[si+bx]
	shr	dx,cl
	and	dx,bp			; mask to 12 or 16 bits, and clear carry

gc9:	pop	ds
	pop	bp
	pop	si
	pop	cx
	pop	bx
	ret
ENDPROC	get_cln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; resize_file
;
; Sets a file's size to its current position (CURPOS), freeing any clusters
; past the new end of the file or allocating clusters up to it, and marks the
; SFB dirty, so that its DIRENT is updated when it's closed (see sfb_commit).
; CURPOS is unchanged, but CURCLN is zeroed, since the cluster it refers to
; may no longer belong to the file.
;
; Inputs:
;	BX -> SFB
;
; Outputs:
;	On success, carry clear, SFB_SIZE updated
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX, DI
;
; Called by:
;	write_file
;
DEFPROC	resize_file,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	LOCK_SCB
	X32	<push cx>
	X32	<push si>
	mov	dl,[bx].SFB_DRIVE
	call	get_bpb			; DI -> BPB
	mov	ax,[bx].SFB_CURPOS.LW
	mov	cx,[bx].SFB_CURPOS.HW	; CX:AX = new size
	push	cx
	push	ax
	jc	rz8
	X32	<sub dx,dx>
	X32	<mov [bx].SFB_CURCLN,dx>
	or	dx,ax
	or	dx,cx			; is the new size zero?
	jz	rz3			; yes, so free every cluster
;
; Back CURPOS up to the new last byte, so that find_cln (or get_wcln) will
; return the new last cluster.
;
	sub	[bx].SFB_CURPOS.LW,1
	sbb	[bx].SFB_CURPOS.HW,0
	cmp	cx,[bx].SFB_SIZE.HW
	ja	rz2
	jb	rz1
	cmp	ax,[bx].SFB_SIZE.LW
	ja	rz2			; the file is growing
;
; The file is shrinking (or staying the same size), so end the cluster chain
; at the new last cluster, and free the rest.
;
rz1:	call	find_cln		; DX = new last CLN
	jc	rz8
	X32	<push dx>
	call	get_cln			; DX = next CLN
	X32	<pop si>		; SI = new last CLN
	jc	rz8
	X32	<push dx>
	X32	<mov dx,si>
	X32I	<mov ax,CLN_LAST>,0FFFh
	call	set_cln			; end the chain at the new last CLN
	X32	<pop dx>		; DX = 1st CLN to free
	jc	rz8
	call	free_clns
	jmp	short rz8
;
; The file is growing, so let get_wcln allocate clusters through CURPOS.
;
rz2:	call	get_wcln
	jmp	short rz8
;
; The new size is zero (and so is DX), so the file no longer has clusters.
;
rz3:	mov	[bx].SFB_CONTEXT,dx
	X32	<xchg dx,[bx].SFB_CLN>	; DX = 1st CLN (and zero SFB_CLN)
	call	free_clns
rz8:	pop	cx
	pop	dx			; DX:CX = new size
	mov	[bx].SFB_CURPOS.LW,cx	; restore CURPOS
	mov	[bx].SFB_CURPOS.HW,dx
	X32I	<mov [bx].SFB_CURCLN,0>,0
	X32I	<mov word ptr [bx+SFB_HINTCLN],0>,0 ; (it may be shorter now)
	jc	rz9
	mov	[bx].SFB_SIZE.LW,cx
	mov	[bx].SFB_SIZE.HW,dx
	or	[bx].SFB_FLAGS,SFBF_DIRTY ; (and carry is clear)
rz9:	X32	<pop si>
	X32	<pop cx>
	UNLOCK_SCB_RET
ENDPROC	resize_file

DOS	ends

	end
