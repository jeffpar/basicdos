;
; BASIC-DOS File Services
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
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTNEAR	<dev_request,scb_release,scb_retax,resize_file,sfb_opret>
	EXTNEAR	<chk_devname,chk_dirent,chk_filename,sfb_open_fcb>
	EXTNEAR	<get_bpb,get_cln,get_dirent,read_buffer,flush_buffers>
	EXTNEAR	<flush_drive,flush_dirty>
	EXTNEAR	<alloc_cln,free_clns,chk_volopen,walk_cln,advance_cln>
	EXTNEAR	<vol_io,drv_flush,fsd_write,fsd_create>
	EXTNEAR	<get_dircln,merge_clns,chk_cln>
	EXTNEAR	<get_cdir,get_dirpath,write_buffer,zap_buffers>
	IFDEF	DOS32
	EXTNEAR	<dir_lba,new_buffer>
	ELSE
	EXTNEAR	<cln_lba,read_dir>
	ENDIF
	EXTNEAR	<sync_buffers>

	EXTBYTE	<scb_locked>
	EXTWORD	<buf_head,scb_active,cwd_cln>
	IFDEF	DOS32
	EXTWORD	<walk_bpb>
	ENDIF
	EXTLONG	<clk_ptr,scb_table>
	IFDEF	DOS32
	EXTNEAR	<get_dcln,raw_dcln,chk_dcln,set_dcln>
	EXTNEAR	<del_lfn,lfn_alias,lfn_write>
	EXTBYTE	<lfn_ents>
	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_commit
;
; Update the DIRENT for a modified file (ie, its time, date, first cluster,
; and size), and then write all modified buffers for the file's drive.  The
; time and date are the current time and date, unless they were set (see
; hdl_time).
;
; Inputs:
;	BX -> SFB
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX
;
; Called by:
;	sfb_close
;
DEFPROC	sfb_commit,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
;
; Copy the SFB's directory, drive #, and filename to SCB_DIRCLN and
; SCB_FILENAME, so that get_dirent can verify the DIRENT at SFB_DIRNUM.
;
	mov	di,[scb_active]
	X32	<mov ax,[bx].SFB_DIRCLN>
	X32	<mov [di].SCB_DIRCLN,ax>
	lea	di,[di].SCB_FILENAME	; ES:DI -> SCB_FILENAME
	mov	al,[bx].SFB_DRIVE
	stosb
	mov	si,bx			; DS:SI -> SFB_NAME
	mov	cx,size SFB_NAME
	rep	movsb
	mov	dl,al			; DL = drive #
	call	get_bpb			; DI -> BPB
	jc	scm9
	push	bx
	mov	ax,[bx].SFB_DIRNUM	; AX = DIRENT #
	mov	bl,0			; BL = attributes (none)
	call	get_dirent		; DS:SI -> DIRENT
	pop	bx
	jc	scm9
	ASSUME	DS:BIOS
	call	get_dtime		; AX = time, DX = date
	test	es:[bx].SFB_FLAGS,SFBF_DTSET
	jz	scm1			; they weren't set
	mov	ax,es:[bx].SFB_TIME
	mov	dx,es:[bx].SFB_DATE
scm1:	mov	es:[bx].SFB_TIME,ax
	mov	es:[bx].SFB_DATE,dx
	mov	[si].DIR_TIME,ax
	mov	[si].DIR_DATE,dx
	IFDEF	DOS32
	X32	<mov dx,es:[bx].SFB_CLN>
	call	set_dcln
	ELSE
	mov	ax,es:[bx].SFB_CLN
	mov	[si].DIR_CLN,ax
	ENDIF
	mov	ax,es:[bx].SFB_SIZE.LW
	mov	[si].DIR_SIZE.LW,ax
	mov	ax,es:[bx].SFB_SIZE.HW
	mov	[si].DIR_SIZE.HW,ax
	or	[si].DIR_ATTR,DIRATTR_ARCHIVE
	call	flush_dirty		; write the DIRENT (and FAT)

scm9:	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	sfb_commit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; write_file
;
; Writes CX bytes from DS:SI to the file at its CURPOS, allocating clusters
; as needed (called by sfb_write for block devices), or on a volume without a
; FAT, has the volume's driver write them (see fsd_write).
;
; Inputs:
;	AL = I/O mode (not used)
;	BX -> SFB
;	CX = byte count
;	DS:SI -> data buffer
;
; Outputs:
;	On success, carry clear, AX = bytes written
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, BX, DX, DI, ES
;
; Notes:
;	Like PC DOS, running out of disk space is not treated as an error;
;	the number of bytes returned will simply be less than requested.
;
;	If a file's first write fails, the clusters we allocated for it are
;	discarded (see drop_buffers), so the SFB must forget them as well.
;
; Called by:
;	fsd_write (via write_fat, via write_ret), sfb_write
;
DEFPROC	write_file,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	cx
	push	si
	push	ds
	mov	word ptr [bp].TMP_AX,0	; use TMP_AX to accumulate bytes written
	mov	[bp].TMP_ES,ds
	mov	[bp].TMP_DX,si		; TMP_ES:TMP_DX -> data buffer
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	LOCK_SCB
	mov	ax,ERR_ACCDENIED
	test	[bx].SFB_MODE,MODE_ACC_WO OR MODE_ACC_RW
	jz	wf7			; file was not opened for writing
	mov	dl,[bx].SFB_DRIVE
	call	get_bpb			; DI -> BPB if no error
	jc	wf9
;
; Writes to a volume (see chk_volume) go straight to its sectors, and then
; any buffers for the drive are discarded (since they may now be stale), and
; the SFB is marked dirty, so that the BPB is rebuilt on close.
;
	test	[bx].SFB_ATTR,DIRATTR_VOLUME
	jz	wf0a			; not a volume
	mov	ah,DDC_WRITE
	call	vol_io
	jc	wf9
	push	ax
	mov	al,[bx].SFB_DRIVE
	call	drv_flush
	pop	ax
	or	[bx].SFB_FLAGS,SFBF_DIRTY ; (and carry is clear)
	jmp	short wf9
;
; The write failed (AX = error code), so forget any clusters we allocated.
;
wf6:	X32	<sub dx,dx>
	X32	<mov [bx].SFB_CURCLN,dx>
	X32	<mov word ptr [bx+SFB_HINTCLN],dx>
	cmp	[bx].SFB_SIZE.LW,dx
	jne	wf7
	cmp	[bx].SFB_SIZE.HW,dx	; is the file empty?
	jne	wf7			; no
	X32	<mov [bx].SFB_CLN,dx>	; yes, so it has no clusters
	mov	[bx].SFB_CONTEXT,dx
wf7:	stc
	jmp	short wf9
wf8:	mov	ax,[bp].TMP_AX		; AX = total bytes written
	clc
	DEFLBL	write_ret,near		; (see fsd_write)
wf9:	pop	ds
	ASSUME	DS:NOTHING
	pop	si
	pop	cx
	UNLOCK_SCB_RET

	ASSUME	DS:DOS
;
; As in PC DOS, a zero-length write truncates (or extends) the file to CURPOS.
; The driver of a volume without a FAT writes the file itself (see fsd_write).
;
wf0a:	jmp	fsd_write		; does the volume have a FAT?
	DEFLBL	write_fat,near		; (see set_fault)
	test	cx,cx			; zero-length write?
	jnz	wf1			; no
	call	resize_file		; yes, so set the file's size to CURPOS
	jnc	wf8			; (with 0 bytes written)
	jmp	wf6

wf1:	jcxz	wf8			; nothing (more) to write
	call	get_wcln		; DX = CLN for CURPOS
	jnc	wf2
	cmp	ax,ERR_DISKFULL		; out of disk space?
	je	wf8			; yes, return the bytes written so far
	jmp	wf6
;
;
; Like PC DOS, allocate any clusters the rest of the request needs first (by
; finding the CLN of its last byte), so that the ones that are next to each
; other on disk can be written with one request (see clns_request).  Running
; out of space isn't reported until we need the missing cluster (see wf1).
;
wf2:	X32	<push dx>		; save CLN for CURPOS
	push	[bx].SFB_CURPOS.LW
	push	[bx].SFB_CURPOS.HW
	mov	ax,cx
	dec	ax
	add	[bx].SFB_CURPOS.LW,ax
	adc	[bx].SFB_CURPOS.HW,0
	X32I	<mov [bx].SFB_CURCLN,0>,0
	call	get_wcln
	pop	[bx].SFB_CURPOS.HW
	pop	[bx].SFB_CURPOS.LW
	X32	<pop [bx].SFB_CURCLN>
	jnc	wf3
	cmp	ax,ERR_DISKFULL		; out of disk space?
	jne	wf6			; no, so a FAT request failed
wf3:	push	cx			; save byte count
	mov	ah,DDC_WRITE
	call	clns_request		; DX = bytes written (if no error)
	pop	cx			; restore byte count
	jc	wf6
;
; Time for some bookkeeping: adjust the SFB's CURPOS by DX, and if CURPOS
; is now beyond SIZE, then update SIZE as well.
;
	add	[bx].SFB_CURPOS.LW,dx
	adc	[bx].SFB_CURPOS.HW,0
	add	[bp].TMP_AX,dx		; update accumulation of bytes written
	add	[bp].TMP_DX,dx		; update data buffer offset
	or	[bx].SFB_FLAGS,SFBF_DIRTY
	mov	ax,[bx].SFB_CURPOS.LW
	mov	si,[bx].SFB_CURPOS.HW
	cmp	si,[bx].SFB_SIZE.HW
	jb	wf5
	ja	wf4
	cmp	ax,[bx].SFB_SIZE.LW
	jbe	wf5
wf4:	mov	[bx].SFB_SIZE.LW,ax
	mov	[bx].SFB_SIZE.HW,si
;
; As in sfb_read, if CURPOS is now at a cluster boundary, advance SFB_CURCLN
; to the next cluster, or zero it if there is no next cluster (get_wcln will
; extend the chain if and when another write occurs).
;
wf5:	call	advance_cln
	sub	cx,dx			; reduce the write count
	jmp	wf1			; and keep writing clusters
ENDPROC	write_file

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; clns_request
;
; Issue a read or write request for a file's next bytes, up to CX: whatever's
; in the current cluster, and in any clusters that immediately follow it on
; disk, so that one request can transfer them all (see merge_clns).
;
; Inputs:
;	AH = DDC_READ or DDC_WRITE
;	BX -> SFB (SFB_CURCLN = CLN for CURPOS)
;	CX = byte count
;	DI -> BPB
;	TMP_ES:TMP_DX -> data buffer
;
; Outputs:
;	On success, carry clear, DX = bytes transferred, SFB_CURCLN = last CLN
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	sfb_read, write_file
;
DEFPROC	clns_request,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	X32	<push bx>
	push	di
	push	es
	push	ax			; save the request
	mov	dx,[bx].SFB_CURPOS.LW
	mov	ax,[di].BPB_CLUSBYTES
	dec	ax
	and	dx,ax			; DX = offset within current cluster
	call	merge_clns		; CX = bytes to transfer, SI = last CLN
	pop	ax
	X32	<push si>		; save last CLN
;
; If CURPOS is at or beyond the end of the file, then any sector that starts
; within the request contains nothing yet, so it needn't be read first.
;
	mov	si,[bx].SFB_CURPOS.LW
	cmp	si,[bx].SFB_SIZE.LW
	mov	si,[bx].SFB_CURPOS.HW
	sbb	si,[bx].SFB_SIZE.HW
	sbb	al,al			; AL = 0 if so, -1 if not
	and	al,DDC_READ
	X32	<mov bx,[bx].SFB_CURCLN>

	IFDEF	MAXDEBUG
	DPRINTF	<"Accessing cluster %#05x...\r\n">,bx
	ENDIF

	X32	<sub bx,2>
	jb	cq8			; invalid cluster #
	IFDEF	DOS32
	push	cx
	mov	cl,[di].BPB_CLUSLOG2
	X32	<shl bx,cl>
	pop	cx
	X32	<add bx,[di].BPB_LBADATA>	; BX = LBA
	ELSE
	push	ax
	push	dx
	xchg	ax,bx
	call	cln_lba
	xchg	bx,ax
	mov	[bp].TMP_CX,dx		; TMP_CX:BX = LBA
	pop	dx
	pop	ax
	ENDIF
	call	file_request
	mov	dx,cx			; DX = bytes transferred (if no error)
cq8:	X32	<pop si>
	pop	es
	pop	di
	X32	<pop bx>
	jc	cq9
	X32	<mov [bx].SFB_CURCLN,si>
cq9:	ret
ENDPROC	clns_request

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; file_request
;
; Issue a file or volume read/write request using the drive and device from
; the BPB and the data buffer saved in the caller's temporary workspace.
;
; Whole sectors go straight to the driver (which supports only whole sectors),
; after writing (or if we're about to overwrite them, discarding) any buffered
; copies.  Parts of sectors go through the disk buffers (as file data, so that
; they can't be mistaken for directory sectors; see read_buffer), so a series
; of small writes to a sector is written only once: when the buffer is reused,
; or when a file on the drive is closed (see flush_buffers).
;
; Part of a volume's sector is written immediately, because a buffer can't
; keep LBA 0, and because write_buffer writes every copy of a FAT sector.
;
; Inputs:
;	AH = DDC_READ or DDC_WRITE
;	AL = DDC_READ, or zero if any sector that starts within the request
;	is beyond the end of the file (so there's no need to read it); bit 7
;	is also set for a volume
;	BX = LBA (in BDOS, TMP_CX:BX = LBA)
;	CX = byte count
;	DX = offset within LBA
;	DS:DI -> BPB
;	TMP_ES:TMP_DX -> data buffer
;
; dev_xfer is the same, except that the request goes straight to the driver
; (as a request to a volume without a FAT must, with BX:DX = position; see
; fsd_xfer), AL isn't used, and on success, AX = bytes transferred.
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX, SI, DI, ES (and TMP_CX)
;
; Called by:
;	clns_request, fsd_xfer (via dev_xfer), vol_io
;
DEFPROC	file_request,DOS
	ASSUME	DS:NOTHING,ES:NOTHING
	push	ds
	X32	<push bx>
	push	cx
	push	[bp].TMP_DX
	push	ax			; save the request
	mov	al,dh
	shr	al,1
	cbw
	ZX32	ax
	X32	<add bx,ax>		; BX = LBA of the first sector
	IFNDEF	DOS32
	adc	word ptr [bp].TMP_CX,0
	ENDIF
	and	dh,1			; DX = offset within it
fq3:	jcxz	fq9			; nothing left (and carry is clear)
	test	dx,dx			; at the start of a sector?
	jnz	fq4			; no
	cmp	ch,512 SHR 8		; at least one whole sector?
	jb	fq4			; no
	pop	ax
	push	ax			; AH = request
	push	cx
	push	di
	and	cx,NOT 511		; CX = bytes in whole sectors
	push	cx
	xchg	cl,ch
	shr	cx,1			; CX = # LBAs
	ZX32	cx
	IFNDEF	DOS32
	mov	ch,byte ptr [bp].TMP_CX	; CL = # LBAs, CH = upper bits of LBA
	ENDIF
	X32	<mov dx,bx>		; DX = 1st LBA
	mov	al,cs:[di].BPB_DRIVE
	call	sync_buffers
	pop	cx
	IFDEF	DOS32
	mov	dx,0			; DX = offset (preserving carry)
	ELSE
	mov	dx,[bp].TMP_CX		; DX:BX = LBA (preserving carry)
	ENDIF
	jc	fq3a
	call	fq1
fq3a:	pop	di
	mov	si,cx			; SI = bytes in whole sectors
	pop	cx
	jc	fq9			; (AX = error code)
	add	[bp].TMP_DX,si
	sub	cx,si
	xchg	ax,si
	mov	al,ah
	shr	al,1
	cbw
	ZX32	ax
	X32	<add bx,ax>		; BX = LBA of the next sector
	IFDEF	DOS32
	jmp	fq3			; (DX is still 0)
	ELSE
	jmp	fq7a			; (which updates TMP_CX and zeroes DX)
	ENDIF

	DEFLBL	dev_xfer,near
fq1:	mov	al,cs:[di].BPB_DRIVE
	les	di,cs:[di].BPB_DEVICE
	push	ds
	mov	si,[bp].TMP_DX
	mov	ds,[bp].TMP_ES		; DS:SI -> data buffer
	call	dev_request
	pop	ds
	ret

fq9:	pop	dx			; discard the request
	pop	[bp].TMP_DX
	pop	cx
	X32	<pop bx>
	pop	ds
	ret

fq4:	mov	ax,512
	sub	ax,dx			; AX = bytes left in the sector
	cmp	ax,cx
	jbe	fq5
	mov	ax,cx			; AX = bytes to copy
fq5:	pop	si
	push	si			; SI = request
	push	cx
	push	ax
	push	dx
	IFDEF	DOS32
	mov	ah,DDC_READ
	test	dx,dx			; does the sector start in the request?
	jnz	fq5a			; no
	xchg	ax,si
	mov	ah,al
	and	ah,7Fh			; AH = DDC_READ, or 0 (see new_buffer)
fq5a:	X32	<mov dx,bx>		; DX = LBA
	mov	al,cs:[di].BPB_DRIVE
	mov	si,offset FAT_BUFHDR + 1
	call	new_buffer		; DS:SI -> sector data
	ELSE
	mov	ah,byte ptr [bp].TMP_CX	; AH = upper bits of LBA
	test	dx,dx			; does the sector start in the request?
	jnz	fq5a			; no
	xchg	ax,si
	test	al,7Fh			; does it need to be read?
	xchg	ax,si
	jnz	fq5a			; yes
	or	ah,80h			; no (see read_buffer)
fq5a:	mov	dx,bx			; DX = LBA
	mov	al,cs:[di].BPB_DRIVE
	mov	si,offset FAT_BUFHDR + 1
	call	read_buffer		; DS:SI -> sector data
	ENDIF
	pop	dx
	pop	cx			; CX = bytes to copy
	jc	fq8			; (AX = error code)
	pop	ax
	sub	ax,cx			; AX = bytes left
	add	si,dx
	pop	dx
	push	dx			; DX = request
	push	ax
	push	di
;
; If this is the end of the sector, then we're probably done with it, so make
; the buffer (which is now the head) the next one to be reused, by advancing
; the head past it.
;
	mov	ax,si
	add	ax,cx
	cmp	ax,size BUFHDR + 512	; end of sector?
	jb	fq5c			; no
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	mov	ax,ds:[BUF_NEXT]
	mov	[buf_head],ax
	ASSUME	ES:NOTHING
fq5c:	les	di,dword ptr [bp].TMP_DX
	add	[bp].TMP_DX,cx
	cmp	dh,DDC_READ		; reading?
	je	fq6			; yes
	test	dl,dl			; writing a volume?
	js	fq5b			; yes
	mov	ds:[BUF_DIRTY],1	; no, so write the buffer later
fq5b:	push	ds
	push	es
	pop	ds
	pop	es
	xchg	si,di
fq6:	rep	movsb
	pop	di
	cmp	dx,(DDC_WRITE SHL 8) OR 80h
	jb	fq7			; it's not a volume write
	push	di
	push	[bp].TMP_ES
	push	[bp].TMP_DX
	mov	[bp].TMP_ES,es		; TMP_ES:TMP_DX -> sector data
	mov	word ptr [bp].TMP_DX,size BUFHDR
	mov	ch,512 SHR 8		; CX = 512
	mov	ah,dh
	IFDEF	DOS32
	sub	dx,dx
	ELSE
	mov	dx,[bp].TMP_CX		; DX:BX = LBA
	ENDIF
	call	fq1			; write the sector
	pop	[bp].TMP_DX
	pop	[bp].TMP_ES
	pop	di
	jc	fq8			; (AX = error code)
fq7:	pop	cx			; CX = bytes left
	IFDEF	DOS32
	X32	<inc bx>		; BX = LBA of the next sector
	ELSE
	add	bx,1
fq7a:	adc	word ptr [bp].TMP_CX,0	; TMP_CX:BX = LBA of the next sector
	ENDIF
	sub	dx,dx			; DX = offset within it (carry clear)
	jmp	fq3

fq8:	pop	cx
	jmp	fq9
ENDPROC	file_request

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_wcln (see also: find_cln in fat.asm)
;
; Find the CLN corresponding to CURPOS for writing, which means allocating
; the file's first cluster and/or extending its cluster chain as needed.
;
; Inputs:
;	BX -> SFB
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DX = CLN
;	On failure, carry set, AX = error code (eg, ERR_DISKFULL)
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	resize_file, write_file
;
DEFPROC	get_wcln,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	X32	<mov dx,[bx].SFB_CURCLN>
	call	chk_cln			; is CURCLN a valid data cluster?
	jae	gw1			; no
	clc
	ret
;
; We have to walk the cluster chain (see walk_cln), allocating the file's
; first cluster beforehand if necessary, and then extending the chain if it
; ends before CURPOS.
;
gw1:	X32	<push cx>
	X32	<mov dx,[bx].SFB_CLN>	; DX = first CLN
	X32	<test dx,dx>		; does the file have any clusters yet?
	jnz	gw2			; yes
	call	alloc_cln		; DX = new CLN (with no previous CLN)
	jc	gw8
	X32	<mov [bx].SFB_CLN,dx>
	mov	[bx].SFB_CONTEXT,dx
gw2:	call	walk_cln		; DX = last CLN reached
	jc	gw8
	JCXZ32	gw8			; DX is CURPOS's CLN (carry clear)
	X32	<push cx>		; CX = # CLNs to add
gw3:	call	alloc_cln		; DX = new CLN (linked to DX)
	jc	gw7
	LOOP32	gw3
	X32	<pop cx>
	X32	<add [bx+SFB_HINTIDX],cx>	; the new CLN is the new hint
	X32	<mov [bx+SFB_HINTCLN],dx>	; (and carry is clear)
	jmp	short gw8
gw7:	X32	<pop cx>
gw8:	X32	<pop cx>
	ret
ENDPROC	get_wcln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; add_dirent
;
; Find a free (ie, unused or deleted) DIRENT in the SCB_DIRCLN directory, and
; initialize it with the name in SCB_FILENAME, the specified attributes, the
; current time and date, and zero for both the first cluster and file size.
; The caller must mark the buffer dirty and write it (see flush_dirty).
;
; Inputs:
;	BL = attributes
;	DI -> BPB
;	SCB_FILENAME contains the filename
;
; Outputs:
;	On success, carry clear, DS:SI -> DIRENT, AX = DIRENT #
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, CX, DX, SI, DS
;
; Called by:
;	dsk_mkdir, mv_file, sfb_create
;
DEFPROC	add_dirent,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	IFDEF	DOS32
	call	lfn_alias		; BH = DIRENTs needed (in a row)
	jnc	ad0
	ret
ad0:
	ENDIF
	sub	dx,dx			; DX = relative directory sector #
	sub	cx,cx			; CX = DIRENT #
ad1:
	IFNDEF	DOS32
	call	read_dir		; DS:SI -> directory sector
	jc	ad7			; (which returns any other error)
	ELSE
	call	dir_lba			; AX = LBA
	jc	ad7
	push	dx
	X32	<xchg dx,ax>		; DX = LBA
	mov	al,cs:[di].BPB_DRIVE
	mov	si,offset DIR_BUFHDR
	call	read_buffer		; DS:SI -> directory sector
	pop	dx
	jnc	ad1a
	ret
ad1a:
	ENDIF
	mov	ax,cs:[di].BPB_SECBYTES
	add	ax,si			; AX -> end of sector data
ad2:	cmp	byte ptr [si],DIRENT_END
	IFDEF	DOS32
	je	ad2a
	cmp	byte ptr [si],DIRENT_DELETED
	je	ad2a
	mov	bh,cs:[lfn_ents]	; it's in use, so start a new run
	jmp	short ad2b
ad2a:	dec	bh			; one more free DIRENT in a row
	jz	ad2c			; and that's enough
ad2b:
	ELSE
	je	ad8
	cmp	byte ptr [si],DIRENT_DELETED
	je	ad8
	ENDIF
	add	si,size DIRENT
	inc	cx
	cmp	si,ax
	jb	ad2
	inc	dx			; advance to the next directory sector
	jmp	ad1
;
; The directory is full, so if it's a subdirectory, extend it with another
; cluster (DX is already the relative sector # of the new cluster).
;
ad7:	cmp	ax,ERR_NOFILE		; is the directory full?
	stc
	jne	ad9			; no, it's some other error
	call	get_dircln
	X32	<test ax,ax>		; is it the root directory?
	IFDEF	DOS32
	jnz	ad7d			; no
	X32	<mov ax,cs:[di].BPB_ROOTCLN>
	X32	<test ax,ax>		; (which can grow on a FAT32 volume)
	ENDIF
	jz	ad7c			; yes, so it can't grow
ad7d:	push	dx
	X32	<xchg dx,ax>		; DX = 1st cluster
ad7a:	X32	<mov si,dx>		; SI = current cluster
	call	get_cln			; DX = next cluster
	jc	ad7b
	call	chk_cln			; is the next cluster valid?
	jb	ad7a			; yes
	X32	<mov dx,si>		; DX = last cluster
	call	alloc_cln		; DX = new cluster (linked to the last)
	jc	ad7b
	call	init_cln		; zero the new cluster
ad7b:	pop	dx
	jnc	ad1			; search the new cluster
	ret
ad7c:	mov	ax,ERR_ACCDENIED
	stc
	ret
	IFDEF	DOS32
ad2c:	call	lfn_write		; write any LFN entries before it
	jc	ad9
	ENDIF

ad8:	push	cx			; save DIRENT #
	push	si			; save DIRENT address
	push	di
	push	es
	push	ds
	pop	es
	ASSUME	ES:BIOS
	mov	di,si			; ES:DI -> DIRENT
	mov	si,[scb_active]
	lea	si,[si].SCB_FILENAME+1	; CS:SI -> filename
	mov	cx,size FCB_NAME
	REPS	MOVS,ES,CS,BYTE		; DIR_NAME
	mov	al,bl
	stosb				; DIR_ATTR
	sub	ax,ax
	mov	cx,size DIR_PAD SHR 1
	rep	stosw			; DIR_PAD
	call	get_dtime		; AX = time, DX = date
	stosw				; DIR_TIME
	xchg	ax,dx
	stosw				; DIR_DATE
	sub	ax,ax
	stosw				; DIR_CLN
	stosw				; DIR_SIZE.LW
	stosw				; DIR_SIZE.HW
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	pop	si			; DS:SI -> DIRENT
	pop	ax			; AX = DIRENT # (and carry is clear)
ad9:	ret
ENDPROC	add_dirent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; init_cln
;
; Zero every sector of a new directory cluster, using a single DIR buffer (see
; new_buffer): the buffer is zeroed once and then written to each sector after
; the first by changing only its LBA, so that no other buffers are evicted
; (any old copies of the sectors are discarded first; see zap_buffers).
; The buffer is left holding the cluster's first sector (marked dirty).
;
; Inputs:
;	DX = CLN
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DS:SI -> the 1st sector's data
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, SI, DS
;
; Called by:
;	add_dirent, dsk_mkdir
;
DEFPROC	init_cln,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push cx>
	X32	<push dx>
	push	di
	push	es
	X32	<xchg ax,dx>
	X32I	<sub ax,2>,0
	IFDEF	DOS32
	mov	cl,cs:[di].BPB_CLUSLOG2
	X32	<shl ax,cl>
	X32	<add ax,cs:[di].BPB_LBADATA>; AX = cluster's 1st LBA
	X32	<xchg dx,ax>		; DX = LBA
	mov	al,cs:[di].BPB_DRIVE
	mov	cl,cs:[di].BPB_CLUSSECS
	mov	ch,0			; CX = # sectors
	ZX32	cx
	call	zap_buffers		; discard any old copies of the sectors
	mov	si,offset DIR_BUFHDR
	mov	ah,0
	call	new_buffer		; DS:SI -> buffer for LBA
	ELSE
	call	cln_lba			; DX:AX = cluster's 1st LBA
	xchg	dx,ax			; DX = LBA
	mov	ch,al			; CH = its upper bits
	mov	cl,cs:[di].BPB_CLUSSECS	; CL = # sectors
	mov	al,cs:[di].BPB_DRIVE
	call	zap_buffers		; discard any old copies of the sectors
	mov	si,offset DIR_BUFHDR
	mov	ah,ch
	or	ah,80h			; (we don't need the sector read)
	call	read_buffer		; DS:SI -> buffer for LBA
	ENDIF
	jc	ic9
	ASSUME	DS:NOTHING
	push	di
	push	ds
	pop	es
	mov	di,si
	mov	cx,512 SHR 1
	sub	ax,ax			; (and carry is clear)
	rep	stosw
	pop	di
	mov	cl,cs:[di].BPB_CLUSSECS	; CX = # sectors
	sub	si,si			; DS:SI -> BUFHDR
	X32	<push dx>		; save 1st LBA
	IFDEF	DOS32
	jmp	short ic2
ic1:	X32	<inc dx>
	X32	<mov [si].BUF_LBA,dx>
	ELSE
	push	word ptr [si].BUF_DRIVE	; (including its upper bits)
	jmp	short ic2
ic1:	add	[si].BUF_LBA,1
	adc	[si].BUF_LBAHI,0
	ENDIF
	call	write_buffer		; write the zeroed sector
	jc	ic8
ic2:	mov	[si].BUF_DIRTY,1
	loop	ic1
ic8:
	IFNDEF	DOS32
	pop	cx
	ENDIF
	X32	<pop dx>
	jc	ic9
	X32	<mov [si].BUF_LBA,dx>	; buffer is the 1st sector again
	IFNDEF	DOS32
	mov	word ptr [si].BUF_DRIVE,cx
	ENDIF
	mov	si,size BUFHDR		; DS:SI -> data
ic9:	pop	es
	pop	di
	X32	<pop dx>
	X32	<pop cx>
	ret
ENDPROC	init_cln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_mkdir (REG_AH = 39h)
;
; Creates a new directory.
;
; Inputs:
;	REG_DS:REG_DX -> path of new directory
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	fsd_mkdir, set_fault
;
DEFPROC	dsk_mkdir,DOS
	LOCK_SCB
	call	chk_dirname		; DL = drive #, DI -> BPB
	jc	md0
	push	bx
	mov	ax,-1
	mov	bl,0			; BL = 0 (any attributes)
	call	get_dirent		; does the name already exist?
	pop	bx
	jnc	md0a			; yes
	cmp	ax,ERR_NOFILE
	je	md1
md6:	stc
md0:	jmp	md8
md0a:	mov	ax,ERR_ACCDENIED
	jmp	md6
;
; Allocate a cluster for the new directory, initialize it (with "." and ".."
; entries), and write it and the FAT, before adding the new directory's DIRENT
; to the parent directory, so that a crash can't leave a DIRENT that refers to
; a free (or uninitialized) cluster; at worst, the cluster will be lost.  If we
; can't add the DIRENT, the cluster is released.
;
md1:	X32	<sub dx,dx>
	call	alloc_cln		; DX = new CLN
	jc	md8
	X32	<push dx>		; save the new CLN
	X32	<mov bx,dx>		; BX = new CLN
	call	get_dircln
	X32	<xchg cx,ax>		; CX = parent CLN
	call	init_cln		; DS:SI -> new directory's 1st sector
	jc	md7
;
; Fill in the "." entry (with the new CLN) and ".." entry (with the
; parent CLN).
;
	push	di
	push	es
	push	ds
	pop	es
	ASSUME	ES:BIOS
	mov	di,si			; ES:DI -> 1st DIRENT
	call	get_dtime		; AX = time, DX = date
	mov	si,1			; SI = # dots in the name
md3:	push	ax
	push	cx
	mov	cx,si
	mov	al,'.'
	rep	stosb
	mov	cx,size FCB_NAME
	sub	cx,si
	mov	al,' '
	rep	stosb			; DIR_NAME
	mov	al,DIRATTR_SUBDIR
	stosb				; DIR_ATTR
	add	di,size DIR_PAD
	pop	cx
	pop	ax
	stosw				; DIR_TIME
	xchg	ax,dx
	stosw				; DIR_DATE
	xchg	ax,dx
	xchg	ax,bx
	stosw				; DIR_CLN
	xchg	ax,bx
	IFDEF	DOS32
	X32	<push bx>
	inc	sp			; (skip the lower half)
	inc	sp
	pop	word ptr es:[di-(DIR_CLN+2)+DIR_CLNHI]
	ENDIF
	add	di,size DIR_SIZE
	X32	<mov bx,cx>		; BX = parent CLN (for "..")
	inc	si
	cmp	si,2
	jbe	md3
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	mov	al,cs:[di].BPB_DRIVE
	call	flush_buffers		; write the new directory and the FAT
	jc	md7
;
; Now add the new directory's DIRENT to the parent directory.
;
	mov	bl,DIRATTR_SUBDIR
	call	add_dirent		; DS:SI -> new DIRENT
	jc	md7
	ASSUME	DS:BIOS
	X32	<pop dx>		; DX = new CLN
	IFDEF	DOS32
	call	set_dcln
	ELSE
	mov	[si].DIR_CLN,dx
	ENDIF
	call	flush_dirty		; write the parent directory
	jmp	short md8
md7:	X32	<pop dx>		; DX = new CLN
	push	ax
	call	free_clns		; release the new cluster
	pop	ax
	stc
md8:	UNLOCK_SCB_RET AX
ENDPROC	dsk_mkdir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_rmdir (REG_AH = 3Ah)
;
; Removes an empty directory.
;
; Inputs:
;	REG_DS:REG_DX -> path of directory to remove
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Notes:
;	The directory must be empty, and it can't be the current directory
;	of any session.
;
; Called by:
;	fsd_rmdir, set_fault
;
DEFPROC	dsk_rmdir,DOS
	LOCK_SCB
	X32I	<mov [cwd_cln],0>,0	; a removed directory's cluster is reused
	call	chk_dirname		; DL = drive #, DI -> BPB
	jc	rd0
	push	bx
	mov	ax,-1
	mov	bl,DIRATTR_SUBDIR
	call	get_dirent		; DS:SI -> DIRENT, AX = DIRENT #
	pop	bx
	jnc	rd1
	cmp	ax,ERR_NOFILE
	stc
	jne	rd0
	mov	ax,ERR_NOPATH
rd0:	jmp	rd8
	ASSUME	DS:BIOS
rd1:
	IFDEF	DOS32
	push	dx
	call	get_dcln
	X32	<mov cx,dx>
	pop	dx			; DL = drive #
	X32	<push cx>		; save the directory
	ELSE
	push	[si].DIR_CLN		; save the directory
	ENDIF
	push	ax			; save its DIRENT #
	call	get_dircln
	X32	<push ax>		; save its parent
	mov	si,sp
	X32	<mov cx,ss:[si+CLN_SIZE+2]>; CX = directory
;
; Make sure the directory isn't the current directory of any session.
;
	mov	bx,[scb_table]._OFF
rd2:	push	bx
	mov	al,dl			; AL = drive #
	call	get_cdir		; BX -> session's current directory
	X32	<cmp cs:[bx],cx>
	pop	bx
	mov	ax,ERR_CURDIR
	stc
	je	rd7
	add	bx,size SCB
	cmp	bx,[scb_table]._SEG
	jb	rd2
;
; Make sure the directory is empty (except for "." and "..").
;
	mov	bx,[scb_active]
	X32	<mov es:[bx].SCB_DIRCLN,cx>
	push	di
	lea	di,[bx].SCB_FILENAME+1
	mov	al,'?'
	mov	cx,size FCB_NAME
	rep	stosb
	pop	di
	sub	ax,ax			; start with DIRENT # 0
rd3:	mov	bl,0			; BL = 0 (any attributes)
	call	get_dirent		; DS:SI -> DIRENT, AX = DIRENT #
	jc	rd4
	inc	ax			; AX = next DIRENT #
	cmp	[si].DIR_NAME,'.'	; "." or ".."?
	je	rd3			; yes
	mov	ax,ERR_ACCDENIED	; no, so the directory isn't empty
	stc
	jmp	short rd7
rd4:	cmp	ax,ERR_NOFILE		; did we run out of entries?
	stc
	jne	rd7			; no, some other error
;
; Find its DIRENT in the parent again (using the "?" name and its DIRENT #),
; delete it, and then free the directory's clusters.
;
	X32	<pop ax>		; AX = parent
	mov	bx,[scb_active]
	X32	<mov es:[bx].SCB_DIRCLN,ax>
	pop	ax			; AX = DIRENT #
	mov	bl,DIRATTR_SUBDIR
	call	get_dirent		; DS:SI -> DIRENT
	X32	<pop dx>		; DX = directory
	jc	rd8
	IFDEF	DOS32
	xchg	cx,ax			; CX = DIRENT #
	mov	al,cs:[di].BPB_DRIVE
	call	del_lfn			; delete its LFN entries, too
	jc	rd8
	mov	es:[walk_bpb],0		; dir_lba can't continue in it, either
	ENDIF
	mov	[si].DIR_NAME,DIRENT_DELETED
	mov	ds:[BUF_DIRTY],1
	call	free_clns		; free the directory's clusters
	jc	rd8
	call	flush_drive		; write the modified DIRENT and FAT
	IFNDEF	DOS32
	jc	rd8
	call	drv_flush		; dir_buf can't use its sectors anymore
	ENDIF
	jmp	short rd8
rd7:	X32	<pop cx>		; discard the saved values
	pop	cx			; (without affecting carry)
	X32	<pop cx>
rd8:	UNLOCK_SCB_RET AX
ENDPROC	dsk_rmdir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_dirname
;
; Parse the path at REG_DS:REG_DX for dsk_mkdir or dsk_rmdir, whose final
; name can't be blank, ".", or "..".
;
; Inputs:
;	REG_DS:REG_DX -> path
;
; Outputs:
;	Same as get_path (and BX -> active SCB, ES = DOS)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	dsk_mkdir, dsk_rmdir
;
DEFPROC	chk_dirname,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	call	get_dirpath		; DL = drive #, DI -> BPB
	jc	cn9
	ASSUME	ES:DOS
	mov	al,dl
	call	chk_volopen		; is the volume open?
	jc	cn9			; yes
	mov	al,es:[bx].SCB_FILENAME+1
	cmp	al,' '			; blank?
	je	cn8			; yes
	cmp	al,'.'			; "." or ".."?
	clc
	jne	cn9			; no
cn8:	mov	ax,ERR_ACCDENIED
	stc
cn9:	ret
ENDPROC	chk_dirname

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_dtime
;
; Get the current time and date in "packed" DIRENT format (see DIR_TIME and
; DIR_DATE in disk.inc).
;
; Inputs:
;	None
;
; Outputs:
;	AX = time
;	DX = date
;
; Modifies:
;	AX, DX
;
; Called by:
;	add_dirent, dsk_mkdir, sfb_commit, sfb_create
;
DEFPROC	get_dtime,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	di
	push	es
	les	di,cs:[clk_ptr]
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_GETTIME
	call	dev_request		; DX = time
	push	dx
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_GETDATE
	call	dev_request		; DX = date
	pop	ax			; AX = time
	pop	es
	pop	di
	ret
ENDPROC	get_dtime

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_create
;
; Creates a new file, or truncates an existing file, and then opens it for
; reading and writing (even if it was created read-only; see MODE_CREATE).
; If the name is a device or volume name, the device or volume is simply
; opened (there's nothing to truncate).  A file on a volume without a FAT
; whose driver can change it is created by the driver (see fsd_create).  Its
; sfb_create_fcb entry takes an FCB (AX = 1000h), which can't create a file
; on such a volume.
;
; Inputs:
;	CL = attributes (see DIRATTR_*)
;	DS:SI -> name of device/file (sfb_create)
;	DS:SI -> normal FCB (sfb_create_fcb with AX = 1000h)
;
; Outputs:
;	On success, BX -> SFB, DX = context (if any), carry clear
;	On failure, AX = error code, carry set
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	fcb_create (via sfb_create_fcb), fsd_create (via sfb_crfail, via
;	sfb_crfat, via sfb_cropen), hdl_create
;
DEFPROC	sfb_create,DOS
	sub	ax,ax			; AH = 0 (filename), AL = 0 (attrs)
	DEFLBL	sfb_create_fcb,near
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	si
	push	ds
	push	es
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	LOCK_SCB
	ASSUME	ES:NOTHING
	push	ax
	and	cl,DIRATTR_SET	; (the only ones a file can be given)
	mov	bl,cl			; BL = attributes
	call	chk_devname		; is it a device name?
	jnc	sc0			; yes
	cmp	word ptr [si+1],':'	; is it a volume name (see chk_volume)?
	jne	sc1			; no
sc0:	jmp	sc6			; yes, so just open it
sc1:	jmp	fsd_create		; is it on a volume that can change?
	DEFLBL	sfb_crfat,near		; (see set_fault)
	pop	ax
	push	ax			; AH = name type, AL = 0 (attributes)
	call	chk_filename		; does the file already exist?
	jnc	sc3			; yes
	cmp	ax,ERR_NOFILE		; no, but was the filename valid?
	jne	sc7			; no
;
; The file doesn't exist, and SCB_FILENAME contains the drive # and name of
; the new file, so add a DIRENT for it.
;
	mov	di,[scb_active]
	mov	dl,cs:[di].SCB_FILENAME	; DL = drive #
	mov	ax,ERR_NOPATH
	cmp	byte ptr cs:[di].SCB_FILENAME+1,' '
	je	sc7			; the filename is blank
	mov	al,ERR_ACCDENIED
	cmp	byte ptr cs:[di].SCB_FILENAME+1,'.'
	je	sc7			; the filename is "." or ".."
	call	get_bpb			; DI -> BPB
	jc	sc8
	xchg	ax,dx			; AL = drive #
	call	chk_volopen		; is the volume open?
	jc	sc8			; yes
	call	add_dirent		; DS:SI -> new DIRENT
	jc	sc8
	ASSUME	DS:BIOS
	jmp	short sc5
;
; The file already exists (DS:SI -> DIRENT, AL = drive #), so truncate it,
; unless it can't be changed (eg, it's read-only or open).
;
sc3:	call	chk_dirent		; can the file be truncated?
	jc	sc8			; no (AX = error code)
	mov	cl,al			; CL = drive #
	mov	[si].DIR_ATTR,bl
	call	get_dtime		; AX = time, DX = date
	mov	[si].DIR_TIME,ax
	mov	[si].DIR_DATE,dx
	sub	bx,bx
	mov	[si].DIR_SIZE.LW,bx
	mov	[si].DIR_SIZE.HW,bx
	IFDEF	DOS32
	call	raw_dcln
	mov	[si].DIR_CLN,bx
	mov	word ptr [si].DIR_CLNHI,bx
	X32	<mov bx,dx>		; BX = first CLN
	ELSE
	xchg	bx,[si].DIR_CLN		; BX = first CLN (and zero DIR_CLN)
	ENDIF
	mov	ds:[BUF_DIRTY],1
	mov	dl,cl			; DL = drive #
	call	get_bpb			; DI -> BPB
	jc	sc8
	X32	<mov dx,bx>		; DX = first CLN
	IFDEF	DOS32
	call	chk_dcln
	ENDIF
	call	free_clns		; free the file's clusters
	jc	sc8
;
; Write the new (or updated) DIRENT (and FAT, if modified), and then open it.
;
sc5:	call	flush_dirty
	jc	sc8
	DEFLBL	sfb_cropen,near		; (see fsd_create)
sc6:	pop	ax
	pop	es
	pop	ds
	pop	si
	ASSUME	DS:NOTHING, ES:NOTHING
	mov	bl,MODE_ACC_RW OR MODE_CREATE
	call	sfb_open_fcb		; open it (BL = mode)
	UNLOCK_SCB_RET
sc7:	stc
	DEFLBL	sfb_crfail,near		; (see fsd_create)
sc8:	pop	dx			; discard the saved AX
	jmp	sfb_opret		; (which pops the rest)
ENDPROC	sfb_create

DOS	ends

	end
