;
; BASIC-DOS Disk Buffer Services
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
	include	dev.inc
	include	devapi.inc
	include	dos.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTNEAR	<dev_request,drv_flush>
	EXTWORD	<buf_head>
	EXTLONG	<bpb_table,sfb_table>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; zap_buffers
;
; Discard any buffers containing data for the specified drive and range of
; LBAs, without writing them (eg, when the media has changed, or when the
; sectors are about to be overwritten; see init_cln).
;
; Inputs:
;	AL = drive # (-1 for all drives)
;	DX = 1st LBA
;	CX = # of LBAs (in BDOS, CL = # of LBAs, or 0 for all of them, and
;	CH = upper bits of the 1st LBA)
;
; sync_buffers prepares the buffers for a request that bypasses them: with
; AH = DDC_READ, any unwritten data in the range is written first, so that the
; request reads it; otherwise, it's the same as zap_buffers.
;
; Outputs:
;	Carry clear; or for sync_buffers, carry set if a write failed (AX =
;	device error code)
;
; Modifies:
;	AH (or for sync_buffers, AX if a write failed)
;
; Called by:
;	dsk_flush (and drv_flush), file_request (via sync_buffers), init_cln
;
DEFPROC	zap_buffers,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	ah,DDC_WRITE
	DEFLBL	sync_buffers,near
	X32	<push si>
	push	ds
	mov	si,[buf_head]
zb1:	mov	ds,si
	test	al,al
	jl	zb2
	cmp	ds:[BUF_DRIVE],al
	jne	zb3
zb2:
	IFDEF	DOS32
	X32	<mov si,ds:[BUF_LBA]>
	X32	<sub si,dx>
	X32	<cmp si,cx>		; is the LBA within the range?
	jae	zb3			; no
;
; We use zero to zap BUF_LBA because we never read LBA 0 into our buffers;
; the disk driver will read LBA 0, but only when it needs to rebuild the BPB.
;
	X32	<sub si,si>		; DS:SI -> BUFHDR
	ELSE
	test	cl,cl			; all LBAs?
	jz	zb2a			; yes
	mov	si,ds:[BUF_LBA]
	sub	si,dx
	push	ax
	mov	al,ds:[BUF_LBAHI]
	sbb	al,ch
	pop	ax
	jnz	zb3			; the LBA isn't within the range
	push	cx
	mov	ch,0
	cmp	si,cx
	pop	cx
	jae	zb3			; nor is this one
zb2a:	sub	si,si			; DS:SI -> BUFHDR
	ENDIF
	cmp	ah,DDC_READ		; keep the buffer?
	je	zb4			; yes
	IFDEF	DOS32
	X32	<mov [si].BUF_LBA,si>	; use 0 to invalidate the LBA
	ELSE
	mov	[si].BUF_LBAHI,-1	; invalidate the buffer
	ENDIF
	mov	[si].BUF_DIRTY,0	; and discard any unwritten data
zb3:	mov	si,ds:[BUF_NEXT]
	cmp	si,[buf_head]		; looped back around?
	jne	zb1			; no (if so, carry is clear)
zb9:	pop	ds
	X32	<pop si>
	ret
zb4:	call	write_buffer		; write the buffer if it's dirty
	jnc	zb3
	jmp	zb9
ENDPROC	zap_buffers

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_buffer
;
; Finds the buffer containing the requested sector (reading the sector into
; the least recently used buffer if necessary), and makes it the most recently
; used buffer.  SI says what kind of data the sector contains (FAT or DIR),
; and to ensure that a caller can keep using the most recent sector of one
; kind while reading sectors of the other kind (eg, keeping a DIRENT while
; reading the FAT), the most recently used buffer of the other kind is never
; reused (so there must be at least two buffers).  File data (see file_request)
; is a third kind, so the buffers can hold a mix of all three.
;
; LBA 0 can be read (eg, through a volume handle), but no buffer keeps it,
; since zero means that a buffer is invalid (see zap_buffers).
;
; new_buffer is the same, except that the sector is not read (the caller is
; going to fill the buffer and mark it dirty).  BDOS doesn't have it: bit 7
; of read_buffer's AH does the same thing, and since it has another way to mark
; a buffer invalid (see BUF_LBAHI), it can keep LBA 0.
;
; Inputs:
;	AL = drive #
;	AH = upper bits of LBA (BDOS only), plus 80h to skip the read
;	DX = LBA
;	SI = offset FAT_BUFHDR, offset DIR_BUFHDR, or (for file data)
;	offset FAT_BUFHDR + 1
;	DI -> BPB
;
; Outputs:
;	On success, DS:SI -> buffer with requested data, carry clear
;	(the buffer's BUFHDR is at DS:0)
;	On failure, AX = device error code, carry set
;
; Modifies:
;	AX, SI, DS
;
; Notes:
;	If the buffer being reused contains modified data for another LBA,
;	that data is written (see write_buffer) before the buffer is reused.
;
; Called by:
;	add_dirent, file_request (via new_buffer), get_cln, get_dirent,
;	init_cln (via new_buffer), lfn_ent, mv_par, set_cln
;
DEFPROC	read_buffer,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	IFDEF	DOS32
	mov	ah,DDC_READ
	DEFLBL	new_buffer,near		; (AH = 0 to skip the read)
	ENDIF
	X32	<push bx>
	push	cx
	push	bp
	IFNDEF	DOS32
	push	ax			; save the request
	and	ah,7Fh			; AH = upper bits of LBA
	ENDIF
	xchg	cx,si
	sub	cx,offset FAT_BUFHDR
	mov	ch,0			; CL = type, CH = # of other type seen
	mov	bp,cs:[buf_head]	; BP = head (most recently used)
	mov	si,bp
rb1:	mov	ds,si
	IFDEF	DOS32
	cmp	ds:[BUF_DRIVE],al
	jne	rb2
	X32	<test dx,dx>		; LBA 0?
	jz	rb2			; yes, so no buffer has it
	X32	<cmp ds:[BUF_LBA],dx>
	je	rb6			; we found the sector
rb2:	X32	<cmp ds:[BUF_LBA],0>	; an invalid buffer
	je	rb3			; can always be reused
	ELSE
	cmp	word ptr ds:[BUF_DRIVE],ax
	jne	rb2			; (that included BUF_LBAHI)
	cmp	ds:[BUF_LBA],dx
	je	rb6			; we found the sector
rb2:	cmp	ds:[BUF_LBAHI],0	; an invalid buffer
	jl	rb3			; can always be reused
	ENDIF
	cmp	ds:[BUF_TYPE],cl	; and so can a buffer of the same type
	je	rb3
	inc	ch			; but the first buffer of the other
	cmp	ch,1			; type can't be
	je	rb4
rb3:	mov	bx,si			; BX = least recent reusable buffer
rb4:	mov	si,ds:[BUF_NEXT]
	cmp	si,bp			; looped back around?
	jne	rb1			; no
	mov	ds,bx
	sub	si,si			; DS:SI -> BUFHDR to reuse
	call	write_buffer		; write the buffer first if it's dirty
	IFDEF	DOS32
	jc	rb9
	mov	[si].BUF_DRIVE,al
	ELSE
	jc	rb8a
	mov	word ptr [si].BUF_DRIVE,ax
	mov	[si].BUF_DIRCLN,-1	; not from any directory (see dir_buf)
	ENDIF
	X32	<mov [si].BUF_LBA,dx>
	mov	ch,-1			; CH = -1 (read the sector)
	jmp	short rb7
	IFNDEF	DOS32
rb8a:	pop	cx			; discard the request
	ENDIF
rb9:	pop	bp
	pop	cx
	X32	<pop bx>
	ret
rb6:	mov	bx,si			; BX = buffer with the sector
	mov	ch,0			; CH = 0 (no read required)
;
; Make the buffer in BX the most recently used buffer (ie, the head).
;
rb7:	mov	ds,bx
	mov	ds:[BUF_TYPE],cl
	cmp	bx,bp			; already the head?
	je	rb8			; yes
	IFDEF	DOS32
	push	ax
	ENDIF
	push	dx
	mov	ax,ds:[BUF_PREV]	; unlink the buffer
	mov	dx,ds:[BUF_NEXT]
	mov	ds,ax
	mov	ds:[BUF_NEXT],dx
	mov	ds,dx
	mov	ds:[BUF_PREV],ax
	mov	ds,bp			; and insert it before the head
	mov	ax,ds:[BUF_PREV]
	mov	ds:[BUF_PREV],bx
	mov	ds,ax
	mov	ds:[BUF_NEXT],bx
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	[buf_head],bx		; the buffer is now the head
	mov	ds,bx
	ASSUME	DS:NOTHING
	mov	ds:[BUF_PREV],ax
	mov	ds:[BUF_NEXT],bp
	pop	dx
	IFDEF	DOS32
	pop	ax
	ENDIF
rb8:	mov	si,size BUFHDR		; DS:SI -> data buffer
	IFDEF	DOS32
	and	ch,ah			; read the sector?
	jz	rb9			; no (and carry is clear)
	push	cx
	ELSE
	pop	ax			; AH = request
	test	ch,ch			; do we have the sector already?
	jz	rb9			; yes (and carry is clear)
	test	ah,ah			; does the caller want it read?
	js	rb9			; no (and carry is clear)
	ENDIF
	X32	<push dx>
	push	di
	push	es
	ASSERT	Z,<cmp al,cs:[di].BPB_DRIVE>
	mov	cx,512			; CX = byte count
	X32	<mov bx,dx>		; BX = LBA
	IFDEF	DOS32
	sub	dx,dx			; DX = offset (0)
	ELSE
	mov	dl,ah
	mov	dh,0			; DX:BX = LBA
	mov	ah,DDC_READ
	ENDIF
	les	di,cs:[di].BPB_DEVICE
	call	dev_request		; AH = DDC_READ, AL = drive #
	pop	es
	pop	di
	X32	<pop dx>
	IFDEF	DOS32
	pop	cx
	jnc	rb9
	X32I	<mov [si-size BUFHDR].BUF_LBA,0>,0 ; invalidate it on error
	stc
	ELSE
	jnc	rb9
	mov	[si-size BUFHDR].BUF_LBAHI,-1 ; invalidate it (carry is set)
	ENDIF
	jmp	rb9
ENDPROC	read_buffer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_buffer
;
; Writes the buffer's data to disk if the buffer is dirty (ie, BUF_DIRTY is
; set).  If the buffer contains a sector from the first FAT, then the data is
; also written to the corresponding sector of every other FAT.
; If a write fails, dev_request discards the drive's buffers, but if an open
; file still needs them (see drop_buffers), this buffer remains dirty, so the
; next flush or eviction will try to write it again.
;
; A buffer can also be discarded while its user is still modifying it (if a
; write is ignored), so a dirty buffer without an LBA isn't written.
;
; Inputs:
;	DS:SI -> BUFHDR
;
; Outputs:
;	On success, carry clear (AX preserved)
;	On failure, carry set, AX = device error code
;
; Modifies:
;	AX
;
; Called by:
;	flush_buffers, init_cln, read_buffer, sync_buffers
;
DEFPROC	write_buffer,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	cmp	[si].BUF_DIRTY,0	; any modified data?
	je	wb9a			; no (and carry is clear)
	push	ax
	X32	<push bx>
	push	cx
	push	dx
	push	di
	push	bp
	push	es
	mov	al,[si].BUF_DRIVE
	mov	ah,size BPBEX
	mul	ah			; AX = BPB offset
	mov	di,cs:[bpb_table]._OFF
	add	di,ax			; DI -> BPB
	ASSERT	STRUCT,cs:[di],BPB
	X32	<mov bx,[si].BUF_LBA>	; BX = LBA
	mov	bp,1			; BP = # copies to write (default is 1)
	IFDEF	DOS32
	X32	<test bx,bx>		; was the buffer discarded?
	jz	wb8			; yes
	mov	ax,cs:[di].BPB_RESSECS
	ZX32	ax
	X32	<sub ax,bx>
	X32	<neg ax>
	ELSE
	cmp	[si].BUF_LBAHI,0	; was the buffer discarded?
	jl	wb8			; yes
	jne	wb2			; the LBA is well past the FATs
	mov	ax,bx
	sub	ax,cs:[di].BPB_RESSECS
	ENDIF
	X32	<cmp ax,cs:[di].BPB_FATSECS>; is the LBA within the first FAT?
	jae	wb2			; no
	mov	al,cs:[di].BPB_FATS	; yes, so write every copy of the FAT
	cbw
	xchg	bp,ax

wb2:
	IFDEF	DOS32
	mov	al,[si].BUF_DRIVE
	sub	dx,dx			; DX = offset (0)
	ELSE
	mov	ax,word ptr [si].BUF_DRIVE
	mov	dl,ah
	mov	dh,0			; DX:BX = LBA
	ENDIF
	mov	ah,DDC_WRITE
	mov	cx,512			; CX = byte count
	push	si
	push	di
	add	si,size BUFHDR		; DS:SI -> data buffer
	les	di,cs:[di].BPB_DEVICE
	call	dev_request
	pop	di
	pop	si
	jc	wb9
	X32	<add bx,cs:[di].BPB_FATSECS>; advance LBA to the next FAT copy
	dec	bp			; any more copies?
	jnz	wb2			; yes
wb8:	and	[si].BUF_DIRTY,0	; every copy was written (carry clear)

wb9:	pop	es
	pop	bp
	pop	di
	pop	dx
	pop	cx
	X32	<pop bx>
	jc	wb9b
	pop	ax			; restore AX on success
wb9a:	ret
wb9b:	inc	sp			; discard AX without affecting carry
	inc	sp
	ret
ENDPROC	write_buffer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; drop_buffers
;
; Called when a write to a drive fails: discards all the drive's buffers, so
; that unwritten changes don't appear to be on the disk (or get written later,
; perhaps to another disk), unless the drive has an open file that's been
; modified.  That file's clusters may exist only in the buffers, so they're
; kept until sfb_close has tried (once) to update its DIRENT.
;
; Inputs:
;	AL = drive #
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	dev_request, sfb_close
;
DEFPROC	drop_buffers,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	mov	bx,[sfb_table]._OFF
db1:	cmp	cs:[bx].SFB_DRIVE,al	; is this SFB for the drive?
	jne	db2			; no
	test	cs:[bx].SFB_FLAGS,SFBF_DIRTY
	jnz	db9			; yes, and its file was modified
db2:	add	bx,size SFB
	cmp	bx,[sfb_table]._SEG	; checked every SFB?
	jb	db1			; no
	call	drv_flush
	IFDEF	DOS32
	push	ax
	push	ds
	mov	ds,[dos_data]
	ASSUME	DS:DOS
	mov	ah,size BPBEX
	mul	ah
	add	ax,[bpb_table]._OFF
	xchg	bx,ax			; BX -> BPB
	X32I	<mov [bx].BPB_FREECLNS,-1>,-1 ; its FAT isn't what we counted
	pop	ds
	ASSUME	DS:NOTHING
	pop	ax
	ENDIF
db9:	pop	bx
	ret
ENDPROC	drop_buffers

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; flush_buffers
;
; Writes all dirty buffers containing data for the specified drive.  The
; flush_drive entry point uses the drive of the caller's buffer, and so does
; flush_dirty, after marking that buffer dirty.
;
; The least recently used buffers are written first, so that changes reach the
; disk in the order they were made: closing a file writes its data and the FAT
; before the DIRENT that refers to them, and deleting a file writes its DIRENT
; before the FAT that frees its clusters.  If we're interrupted (eg, by a power
; failure), that can lose clusters, but it won't leave a DIRENT with clusters
; that another file can be given.
;
; Inputs:
;	AL = drive # (-1 for all drives), or for flush_drive and flush_dirty,
;	DS:0 -> BUFHDR
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = device error code
;
; Modifies:
;	AX (only on failure, if AL was specified)
;
; Called by:
;	chk_volume, dsk_flush, dsk_mkdir, utl_restart; via flush_drive:
;	dsk_delete, dsk_rmdir; via flush_dirty: dsk_attr, dsk_mkdir,
;	dsk_rename, fcb_delete, mv_file, sfb_commit, sfb_create
;
DEFPROC	flush_dirty,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	ds:[BUF_DIRTY],1
	DEFLBL	flush_drive,near
	mov	al,ds:[BUF_DRIVE]
	DEFLBL	flush_buffers,near
	push	cx
	push	dx
	push	si
	push	ds
	mov	cl,al			; CL = drive #
	mov	dx,cs:[buf_head]
	mov	ds,dx			; DX = head
	sub	si,si			; DS:SI -> BUFHDR
fb1:	mov	ds,[si].BUF_PREV
	test	cl,cl
	jl	fb2
	cmp	[si].BUF_DRIVE,cl
	jne	fb3
fb2:	call	write_buffer
	jc	fb9
fb3:	push	ax
	mov	ax,ds
	cmp	ax,dx			; was that the head?
	pop	ax
	jne	fb1			; no (if so, carry is clear)
fb9:	pop	ds
	pop	si
	pop	dx
	pop	cx
	ret
ENDPROC	flush_dirty

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_buffers
;
; Checks for any dirty buffers containing data for the specified drive.
;
; Inputs:
;	AL = drive #
;
; Outputs:
;	ZF clear if there are dirty buffers for the drive, set if not
;	(carry is always clear)
;
; Modifies:
;	None
;
; Called by:
;	get_bpb
;
DEFPROC	chk_buffers,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	dx
	push	ds
	mov	dx,cs:[buf_head]
	mov	ds,dx			; DX = head
cb1:	cmp	ds:[BUF_DRIVE],al
	jne	cb2
	test	ds:[BUF_DIRTY],0FFh	; is this buffer dirty?
	jnz	cb9			; yes (ZF clear, carry clear)
cb2:	cmp	ds:[BUF_NEXT],dx	; looped back around?
	je	cb8			; yes
	mov	ds,ds:[BUF_NEXT]
	jmp	cb1
cb8:	test	al,0			; set ZF and clear carry
cb9:	pop	ds
	pop	dx
	ret
ENDPROC	chk_buffers

DOS	ends

	end
