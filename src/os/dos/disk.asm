;
; BASIC-DOS Disk Services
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
	EXTNEAR	<dev_request,name_fcb,get_path,get_cln,chk_cln>
	EXTNEAR	<read_buffer,flush_buffers,zap_buffers,chk_buffers,scb_release>
	EXTBYTE	<scb_locked>

	EXTWORD	<buf_head,scb_active,cwd_cln,cwd_key>
	EXTLONG	<bpb_table,cdir_table>
	EXTBYTE	<bpb_total>
	EXTNEAR	<find_dirent>
	IFDEF	DOS32
	EXTNEAR	<get_dcln,set_bpb32,lfn_init,lfn_mode,lfn_scan>
	EXTWORD	<walk_bpb,walk_idx,walk_dir,walk_cur>
	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_flush (REG_AH = 0Dh)
;
; Writes any modified buffers (for all drives) and then invalidates them.  Its
; drv_flush entry (AL = drive #) invalidates a drive's buffers without writing
; them.
;
; Inputs:
;	None (use drv_flush to flush drive # in AL only)
;
; Outputs:
;	On success, buffers invalidated, carry clear
;	On failure, carry set (see drop_buffers for what's discarded)
;
; Modifies:
;	AX
;
; Notes:
;	dsk_flush writes any modified buffers before invalidating them, and
;	stops if a write fails.  drv_flush (used when the media has changed)
;	simply discards them.
;
; Called by:
;	FUNCTBL, drop_buffers, get_bpb, and write_file (via drv_flush)
;
DEFPROC	dsk_flush,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	al,-1			; by default, flush all drives
	call	flush_buffers		; write any modified buffers first
	jc	df9			; a write failed (if not, AL = -1)
	DEFLBL	drv_flush,near		; otherwise, flush only drive # in AL
	X32	<push cx>
	IFDEF	DOS32
	X32	<push dx>
	X32	<sub dx,dx>		; DX = 1st LBA
	X32I	<mov cx,-1>,-1		; CX = # LBAs (all)
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	[walk_bpb],dx		; dir_lba's last walk may be wrong now
	pop	ds
	ASSUME	DS:NOTHING
	call	zap_buffers
	X32	<pop dx>
	ELSE
	mov	cl,0			; CL = 0 (all LBAs)
	call	zap_buffers
	ENDIF
	X32	<pop cx>
df9:
	ret
ENDPROC	dsk_flush

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_setdrv (REG_AH = 0Eh)
;
; Sets the active session's current drive.
;
; Inputs:
;	REG_DL = drive #
;
; Outputs:
;	REG_AL = # of (logical) drives
;	Carry set if REG_DL isn't a valid drive #
;
; Modifies:
;	AX, BX
;
; Notes:
;	The spec isn't clear if this should return an error (carry set)
;	if REG_DL >= # drives; we assume that we should.
;
; TODO: Add support for logical drives; all we currently support are physical.
;
; Called by:
;	FUNCTBL
;
DEFPROC	dsk_setdrv,DOS
	mov	al,[bpb_total]		; AL = # (physical) drives
	cmp	dl,al			; DL valid?
	cmc
	jc	ds9			; no
	mov	bx,[scb_active]
	mov	[bx].SCB_CURDRV,dl
ds9:	mov	[bp].REG_AL,al
	ret
ENDPROC	dsk_setdrv

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_setdta (REG_AH = 1Ah)
;
; Sets the active session's DTA.
;
; Inputs:
;	REG_DS:REG_DX -> Disk Transfer Area (DTA)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX
;
; Called by:
;	FUNCTBL
;
DEFPROC	dsk_setdta,DOS
	mov	bx,[scb_active]
	mov	[bx].SCB_DTA._OFF,dx
	mov	ax,[bp].REG_DS
	mov	[bx].SCB_DTA._SEG,ax
	ret
ENDPROC	dsk_setdta

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_getdrv (REG_AH = 19h)
;
; Returns the active session's current drive.
;
; Inputs:
;	None
;
; Outputs:
;	REG_AL = current drive #
;
; Modifies:
;	AX, BX
;
; Called by:
;	FUNCTBL
;
DEFPROC	dsk_getdrv,DOS
	mov	bx,[scb_active]
	mov	al,[bx].SCB_CURDRV
	mov	[bp].REG_AL,al
	ret
ENDPROC	dsk_getdrv

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_getdta (REG_AH = 2Fh)
;
; Returns the active session's DTA.
;
; Inputs:
;	None
;
; Outputs:
;	REG_ES:REG_BX -> Disk Transfer Area (DTA)
;
; Modifies:
;	AX, BX
;
; Called by:
;	FUNCTBL
;
DEFPROC	dsk_getdta,DOS
	mov	bx,[scb_active]
	mov	ax,[bx].SCB_DTA._OFF
	mov	[bp].REG_BX,ax
	mov	ax,[bx].SCB_DTA._SEG
	mov	[bp].REG_ES,ax
	ret
ENDPROC	dsk_getdta

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_getinfo (REG_AH = 36h)
;
; Returns cluster info (incl. free space) for the specified disk.
;
; Inputs:
;	REG_DL = drive # (0 for default, 1 for A:, and so on)
;
; Outputs:
;	REG_AX = sectors per cluster (FFFFh if drive number invalid)
;	REG_BX = available clusters
;	REG_CX = bytes per sector
;	REG_DX = clusters per disk
;	DI -> BPB (if carry clear)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	FUNCTBL, item_query (BDOS32 only)
;
DEFPROC	dsk_getinfo,DOS
	LOCK_SCB
	dec	dl			; drive # specified?
	jge	gi1			; yes
	mov	bx,[scb_active]		; no, so get CURDRV
	mov	dl,[bx].SCB_CURDRV	; from the active SCB
gi1:	call	get_bpb			; DL = drive #
	jc	gi8
;
; DS:DI -> fresh BPB for disk in drive.
;
	mov	ax,[di].BPB_SECBYTES
	mov	[bp].REG_CX,ax
;
; Count all the clusters on the disk, using SI.
;
	X32	<sub si,si>		; SI = cluster count
	X32	<mov cx,[di].BPB_CLUSTERS>
	mov	[bp].REG_DX,cx
;
; Only fixed drives may reuse a count from a previous request.
; FAT changes and BPB rebuilds invalidate the cached count.
;
	cmp	[di].BPB_FIXED,0
	je	gi1a
	X32	<mov si,[di].BPB_FREECLNS>
	X32	<cmp si,-1>
	jne	gi4
gi1a:	X32	<sub si,si>
	X32I	<mov bx,2>,0		; BX = starting cluster #
gi2:	X32	<mov dx,bx>		; DX = cluster # for get_cln
	call	get_cln			; get the CLN
	jc	gi8			; error
	X32	<test dx,dx>		; cluster in use?
	jnz	gi3			; yes
	X32	<inc si>		; increment free count
gi3:	X32	<inc bx>		; advance cluster #
	LOOP32	gi2			; loop until all clusters checked
	X32	<mov [di].BPB_FREECLNS,si>
gi4:
	IFDEF	DOS32
;
; The caller gets only 16-bit values, so if there are too many clusters, they
; become larger ones, up to 32K (the most that callers can multiply); if there
; are still too many, we return the most that we can (ie, 2Gb).  A caller that
; wants the actual number uses DOS_UTL_QRYSCB (see item_query).
;
	X32	<mov dx,[di].BPB_CLUSTERS>
	mov	al,[di].BPB_CLUSSECS
	mov	ah,0
gi5:	X32I	<mov cx,0FFFFh>,0
	X32	<cmp dx,cx>
	jbe	gi6
	cmp	al,64
	jae	gi5a
	shl	al,1
	X32	<shr dx,1>
	X32	<shr si,1>
	jmp	gi5
gi5a:	mov	dx,cx
	X32	<cmp si,cx>
	jbe	gi6
	mov	si,cx
gi6:	clc
	mov	[bp].REG_DX,dx
	mov	[bp].REG_BX,si
	ELSE
	clc				; cached-count comparisons may set carry
	mov	[bp].REG_BX,si
	mov	al,[di].BPB_CLUSSECS
	cbw
	ENDIF
	jmp	short gi9

gi8:	sbb	ax,ax			; set AX to FFFFh on error
gi9:	mov	[bp].REG_AX,ax
	UNLOCK_SCB_RET
ENDPROC	dsk_getinfo

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_filename
;
; Finds the DIRENT for a filename, FCB name, or filespec, in its directory on
; its drive.
;
; Inputs:
;	AL = search attributes (0 if none)
;	AH = 00h for filename, 10h for FCB, 80h for filespec (w/wildcards)
;	DS:SI -> filename or filespec
;
; Outputs:
;	On success:
;		AL = drive #
;		CX = DIRENT #
;		DS:SI -> DIRENT
;		ES:DI -> driver header (DDH)
;		DX = context (1st cluster)
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	dsk_attr, dsk_delete, dsk_ffirst, dsk_rename, fcb_size, fsd_create,
;	fsd_file, fsd_rename, rename_fcb, sfb_create, sfb_open
;
DEFPROC	chk_filename,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	push	bx
	push	ax
	mov	bx,[scb_active]
	ASSERT	STRUCT,es:[bx],SCB
	lea	di,[bx].SCB_FILENAME	; ES:DI -> filename buffer
;
; If AH = 10h, then we've already got a "parsed name", so instead
; of calling get_path, let name_fcb copy the name to the FILENAME buffer;
; FCBs always refer to the drive's current directory.
;
	cmp	ah,10h
	jne	cf3
	call	name_fcb		; DL = drive #, DI -> BPB
	jmp	short cf4

cf3:	call	get_path		; DS:SI -> filename or filespec
;
; FILENAME and DIRCLN have been successfully filled in, and DI -> BPB, so
; we're ready to search the directory's sectors for a matching name.
;
cf4:	jc	cf9
	pop	ax
	push	ax
	mov	bl,al			; BL = search attributes
	test	ah,ah
	mov	ax,0
	jnz	cf5
	dec	ax			; AX = DIRENT # (or -1)
cf5:	call	get_dirent
	jc	cf9
;
; DS:SI -> DIRENT.  Get the cluster number as the context for the SFB.
;
	xchg	cx,ax			; CX = DIRENT #
	IFDEF	DOS32
	mov	al,dl			; AL = drive #
	call	get_dcln		; EDX = CLN from DIRENT
	les	di,es:[di].BPB_DEVICE	; ES:DI -> driver
	ELSE
	les	di,es:[di].BPB_DEVICE	; ES:DI -> driver
	mov	al,dl			; AL = drive #
	mov	dx,[si].DIR_CLN		; DX = CLN from DIRENT
	ENDIF

cf9:	inc	sp			; add sp,2 without affecting carry
	inc	sp
	pop	bx
	ret
ENDPROC	chk_filename

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; new_bpb
;
; Same as get_bpb, except that the BPB is always rebuilt (eg, after a volume
; has been written by a program that may have reformatted it).
;
; Inputs:
;	DL = drive # (0-based)
;
; Outputs:
;	On success, DI -> BPB, carry clear
;	On failure, AX = error code (device or ERR_BADDRIVE), carry set
;
; Modifies:
;	AX, DI
;
; Called by:
;	sfb_close
;
DEFPROC	new_bpb,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	cx
	push	dx
	mov	ch,DDC_BUILDBPB		; CH = request
	jmp	short gb0
ENDPROC	new_bpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_bpb
;
; As part of getting the BPB for the specified drive, this function presumes
; that the request is due to an imminent I/O request; therefore, we verify
; that the BPB is "fresh", and if it isn't, we reload it and mark it "fresh".
;
; Inputs:
;	DL = drive # (0-based)
;
; Outputs:
;	On success, DI -> BPB, carry clear
;	On failure, AX = error code (device or ERR_BADDRIVE), carry set
;
; Modifies:
;	AX, DI
;
; Called by:
;	chk_volume, del_dirent, dsk_fnext, dsk_getcwd, dsk_getinfo, get_path,
;	lfn_full, lfn_path, lfn_walk, mv_file, name_fcb, new_bpb (via gb0),
;	resize_file, sfb_commit, sfb_create, sfb_read, write_file
;
DEFPROC	get_bpb,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	cx
	push	dx
	mov	ch,DDC_MEDIACHK		; CH = request
gb0:	mov	al,dl			; AL = drive #
	mov	cl,al			; save it in CL
	mov	ah,size BPBEX
	mul	ah			; AX = BPB offset
	mov	di,[bpb_table]._OFF
	add	di,ax
	mov	ax,ERR_BADDRIVE
	cmp	di,[bpb_table]._SEG
	cmc
	jc	gb9			; we don't have a BPB for the drive
	push	di			; DI -> BPB
	push	es
	ASSERT	STRUCT,cs:[di],BPB
	les	di,cs:[di].BPB_DEVICE
	mov	al,cl			; AL = drive #
	mov	ah,ch			; perform a MEDIACHK request
	cmp	ah,DDC_BUILDBPB		; unless new_bpb wants a new BPB
	je	gb7
	call	dev_request
	jc	gb8
	test	dx,dx			; media unchanged?
	jg	gb8			; yes
	jl	gb7			; no, the media definitely changed
;
; The driver doesn't know if the media changed, but if we have any unwritten
; buffers for the drive, then (like PC DOS) we assume it hasn't.
;
	mov	al,cl			; AL = drive #
	call	chk_buffers		; any modified buffers for the drive?
	jnz	gb8			; yes (and carry is clear)
gb7:	push	ds
	push	bx
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	cmp	cl,byte ptr [cwd_key]	; did dsk_getcwd save a path for this
	jne	gb7a			; drive?
	X32I	<mov [cwd_cln],0>,0	; yes, and it may be for another disk
gb7a:	mov	bx,sp
	mov	bx,ss:[bx+6]		; saved BPB ptr (past BX, DS, and ES)
	IFDEF	DOS32
	mov	[bx].BPB_FREECLNS16,-1	; (see set_bpb32)
	ELSE
	mov	[bx].BPB_FREECLNS,-1
	mov	word ptr [bx+BPB_NEXTCLN],0	; (the media may have changed)
	ENDIF
	pop	bx
	pop	ds
	ASSUME	DS:NOTHING
	mov	al,cl			; AL = drive #
	mov	ah,DDC_BUILDBPB		; ask the driver to rebuild our BPB
	call	dev_request
	jc	gb8
	mov	al,cl			; AL = drive #
	call	drv_flush		; flush any buffers with data from drive
	IFDEF	DOS32
	pop	es
	pop	di			; DI -> BPB
	call	set_bpb32		; set its 32-bit values
	jmp	short gb9
	ENDIF
gb8:	pop	es
	pop	di
gb9:	pop	dx
	pop	cx
	ret
ENDPROC	get_bpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_dirent
;
; Searches the directory in SCB_DIRCLN for the next DIRENT that matches
; SCB_FILENAME and the attributes in BL.
;
; Inputs:
;	AX = next DIRENT #, -1 if don't care
;	BL = file attributes, 0 if don't care
;
;	If BL includes DIRATTR_SEARCH, then the DOS rules for "find first" and
;	"find next" apply: an entry matches only if all its HIDDEN, SYSTEM,
;	VOLUME, and SUBDIR attributes are included in BL, so BL = DIRATTR_SEARCH
;	alone matches only normal files (eg, not volume labels), and as in DOS,
;	BL = DIRATTR_SEARCH OR DIRATTR_VOLUME matches only volume labels.
;	Otherwise, an entry matches if it has any of the attributes in BL.
;	In BDOS32, LFN entries never match, and SCB_FILENAME can hold an
;	LFN or an LFN pattern (see lfn_scan).
;	DI -> BPB
;	SCB_DIRCLN contains the directory (1st cluster, or 0 for the root)
;	SCB_FILENAME contains the filename
;
; Outputs:
;	On success, DS:SI -> DIRENT, AX = DIRENT #, carry clear
;	On failure, AX = error code, carry set
;
; Modifies:
;	AX, BX, CX, SI, DS
;
; Called by:
;	chk_filename, dsk_fnext, dsk_mkdir, dsk_rmdir, find_fcb, fsd_rmdir,
;	get_dir, get_parent, lfn_alias, mv_file, sfb_commit
;
DEFPROC	get_dirent,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	cmp	es:[di].BPB_FATS,0	; does the volume have a FAT?
	jne	gd0			; yes
	IFDEF	DOS32
;
; The driver has no long names to search for an LFN pattern (see lfn_comp),
; so that's an error (which COMMAND's tabFind checks for).
;
	push	bx
	mov	bx,es:[scb_active]
	cmp	word ptr es:[bx].SCB_FILENAME+1,LFN_MARK OR (LFN_MARK SHL 8)
	pop	bx
	jne	gd0a
	mov	ax,ERR_ACCDENIED
	stc
	ret
	ENDIF
gd0a:	jmp	find_dirent		; no, so its driver has the DIRENTs
	DEFLBL	get_fatent,near		; (see set_fault)
gd0:	X32	<push dx>
	push	bp
	IFDEF	DOS32
	call	lfn_init		; set up any LFN pattern
	ENDIF
	sub	bp,bp			; BP = 1st relative sector to search
	sub	cx,cx
	test	ax,ax
	jl	gd1
	mov	dx,DIRENT_SIZE		; AX = DIRENT #
	mul	dx			; DX:AX = DIRENT offset
	div	es:[di].BPB_SECBYTES	; AX = relative sector #
	mov	cx,dx			; CX = offset within sector
	xchg	dx,ax			; DX = relative sector #
	jmp	short gd3
;
; If one of the sectors from the directory we're interested in is already
; in a buffer, and we're not continuing from a specific DIRENT, then a nice
; optimization is to start with that sector (the most recently used one).
; We simply loop around to the top of the directory and stop when we reach
; this same sector again.
;
gd1:
	IFDEF	DOS32
	call	lfn_mode		; are we looking for an LFN?
	je	gd2			; yes, so start at the 1st sector
	call	get_dircln
	xchg	si,ax			; SI = directory
	mov	al,es:[di].BPB_DRIVE	; AL = drive #
	mov	dx,es:[buf_head]
	mov	ds,dx			; DX = head
	ASSUME	DS:NOTHING
gd1a:	cmp	ds:[BUF_TYPE],(offset DIR_BUFHDR - offset FAT_BUFHDR) AND 0FFh
	jne	gd1b			; not a DIR buffer
	cmp	ds:[BUF_DRIVE],al
	jne	gd1b
	X32	<cmp ds:[BUF_LBA],0>	; is the buffer valid?
	je	gd1b			; no
	cmp	ds:[BUF_DIRCLN],si	; is the buffer from this directory?
	jne	gd1b			; no
	mov	bp,ds:[BUF_DIRREL]	; yes, so start with its sector
	jmp	short gd2
gd1b:	cmp	ds:[BUF_NEXT],dx	; looped back around?
	je	gd2			; yes
	mov	ds,ds:[BUF_NEXT]
	jmp	gd1a
	ELSE
	mov	dx,-1			; DX = -1 (any sector)
	call	dir_buf			; DS -> BUFHDR
	jc	gd2			; there isn't one
	mov	bp,ds:[BUF_DIRREL]	; start with its sector
	ENDIF
gd2:	mov	dx,bp
;
; End of initialization code, beginning of main loop.
;
gd3:
	IFNDEF	DOS32
	call	read_dir		; DS:SI -> relative sector DX
	jnc	gd4
	jmp	short gd6a		; (it returns any other error)
	ELSE
	call	dir_lba			; AX = LBA of relative sector DX
	jnc	gd3a
	jmp	gd6a
gd3a:	push	dx
	X32	<xchg dx,ax>		; DX = LBA
	mov	al,es:[di].BPB_DRIVE
	mov	si,offset DIR_BUFHDR
	call	read_buffer		; AL = drive #, DX = LBA
	pop	dx
	jnc	gd4
	jmp	gd9
	ENDIF
	ASSUME	DS:BIOS
gd4:
	IFDEF	DOS32
	call	get_dircln		; record the buffer's directory
	mov	ds:[BUF_DIRCLN],ax	; (as read_dir does in BDOS)
	mov	ds:[BUF_DIRREL],dx
	ENDIF

	mov	ax,es:[di].BPB_SECBYTES
	add	ax,si			; AX -> end of sector data
	add	si,cx			; DS:SI+CX -> DIRENT

gd5:	cmp	byte ptr [si],DIRENT_END
	je	gd6			; 0 indicates end of allocated entries
	IFDEF	DOS32
	call	lfn_scan		; is it an LFN entry?
	jc	gd5e			; yes, so skip it
	ENDIF
	cmp	byte ptr [si],DIRENT_DELETED
	je	gd5e
	test	bl,bl			; any attributes specified?
	jz	gd5a			; no
	mov	cl,[si].DIR_ATTR	; CL = attributes
	test	bl,DIRATTR_SEARCH	; DOS search rules?
	jnz	gd5f			; yes
	test	cl,bl			; any of the attributes we care about?
	jz	gd5e			; no
	jmp	short gd5a
gd5f:	and	cl,DIRATTR_HIDDEN OR DIRATTR_SYSTEM OR DIRATTR_VOLUME OR DIRATTR_SUBDIR
	mov	ch,bl
	not	ch
	test	cl,ch			; any attributes that weren't requested?
	jnz	gd5e			; yes
	cmp	bl,DIRATTR_SEARCH OR DIRATTR_VOLUME
	jne	gd5a			; not a volume label search
	test	cl,DIRATTR_VOLUME	; is this the volume label?
	jz	gd5e			; no

gd5a:	push	di
	mov	cx,size FCB_NAME
	push	bx
	mov	bx,[scb_active]
	lea	di,[bx].SCB_FILENAME + 1; skip drive # for DIRENT comparison
	pop	bx
	IFDEF	DOS32
	cmp	byte ptr es:[di],LFN_MARK ; an LFN pattern (see lfn_scan)?
	jne	gd5b			; no
	pop	di			; yes, and lfn_scan matched it
	jmp	short gd8a
	ENDIF
gd5b:	mov	bh,es:[di]
	inc	di
	cmp	bh,'?'
	je	gd5c
	cmp	bh,[si]
	jne	gd5d
gd5c:	lea	si,[si+1]
	loop	gd5b
gd5d:	pop	di
	je	gd8

	add	si,cx
	sub	si,size FCB_NAME
gd5e:	add	si,size DIRENT
	cmp	si,ax
	jb	gd5

	inc	dx			; advance to the next directory sector
	jmp	short gd7
;
; If the directory has no sector DX, but that's where we started (which can
; happen only if the DIR_BUF hint was stale), then search from the first
; sector instead (unless that's where we started).
;
gd6a:	cmp	ax,ERR_NOFILE		; beyond the end of the directory?
	stc
	jne	gd7a			; no, return the error
	cmp	dx,bp			; was this the first sector searched?
	jne	gd6			; no
	test	bp,bp			; was it sector 0?
	jz	gd7b			; yes, so the directory is empty
	sub	bp,bp
	jmp	gd2

gd6:	cmp	dx,bp			; did we already start over?
	jb	gd7b			; yes, so no match
	sub	dx,dx			; start over at the first sector

gd7:	sub	cx,cx			; start at offset zero of next sector
	cmp	dx,bp			; back to the 1st sector again?
	je	gd7b			; yes
	jmp	gd3			; not yet

gd7b:	mov	ax,ERR_NOFILE		; out of sectors, so no match
	stc
gd7a:	jmp	short gd9

gd8:	lea	si,[si-11]		; rewind SI to matching DIRENT
gd8a:	mov	cx,si
	sub	ax,es:[di].BPB_SECBYTES
	sub	cx,ax			; CX = DIRENT offset
	xchg	ax,dx			; AX = relative sector #
	mul	es:[di].BPB_SECBYTES
	add	ax,cx
	mov	cx,DIRENT_SIZE
	div	cx			; AX = DIRENT #
	clc				; make sure carry is still clear

gd9:	pop	bp
	X32	<pop dx>
	ret
ENDPROC	get_dirent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_dircln
;
; Returns the active session's current directory cluster (SCB_DIRCLN).
;
; Inputs:
;	None
;
; Outputs:
;	AX = SCB_DIRCLN of the active SCB
;
; Modifies:
;	AX
;
; Called by:
;	add_dirent, dir_lba, dsk_mkdir, dsk_rmdir, get_dirent, lfn_ent
;
DEFPROC	get_dircln,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	mov	bx,cs:[scb_active]
	X32	<mov ax,cs:[bx].SCB_DIRCLN>
	pop	bx
	ret
ENDPROC	get_dircln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dir_lba
;
; Get the LBA of a sector of the directory in SCB_DIRCLN.  The root directory
; occupies a fixed range of sectors, whereas a subdirectory is a cluster chain.
;
; BDOS32 continues from the cluster where the last walk ended, if it can,
; because a large volume's directory can have each cluster's FAT entry in a
; different sector, and once there are more of those than buffers, walking the
; entire chain for every DIRENT would read all of them from the disk each time.
;
; Inputs:
;	DX = relative sector # within the directory
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, AX = LBA (in BDOS, DX:AX = LBA)
;	On failure, carry set, AX = error code (ERR_NOFILE if the directory
;	has no such sector)
;
; Modifies:
;	AX (and in BDOS, DX)
;
; Called by:
;	read_dir, or in BDOS32, add_dirent, get_dirent, lfn_ent
;
DEFPROC	dir_lba,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push bx>
	X32	<push cx>
	IFDEF	DOS32
	X32	<push dx>
	ZX32	dx
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	ENDIF
	call	get_dircln		; AX = directory
	X32	<test ax,ax>		; root directory?
	jnz	dl2			; no
	IFDEF	DOS32
	X32	<mov ax,cs:[di].BPB_ROOTCLN>
	X32	<test ax,ax>		; a FAT32 root (ie, a cluster chain)?
	jnz	dl2			; yes
	ENDIF
	X32	<xchg ax,dx>		; AX = relative sector #
	X32	<add ax,cs:[di].BPB_LBAROOT>
	IFNDEF	DOS32
	cwd				; DX:AX = LBA (always below 32K)
	ENDIF
	X32	<cmp ax,cs:[di].BPB_LBADATA>; still within the root?
	jb	dl8			; yes
	jmp	short dl7

dl2:	mov	bx,dx			; BX = relative sector #
	mov	cl,cs:[di].BPB_CLUSLOG2
	shr	dx,cl
	xchg	cx,dx			; CX = cluster index
	X32	<xchg dx,ax>		; DX = 1st cluster
	IFDEF	DOS32
	cmp	di,[walk_bpb]		; same volume as the last walk?
	jne	dl2a			; no
	X32	<cmp dx,[walk_dir]>	; same directory?
	jne	dl2a			; no
	cmp	cx,[walk_idx]		; at or after the last cluster?
	jae	dl2b			; yes
dl2a:	mov	[walk_bpb],di		; no, so start with the 1st cluster
	X32	<mov [walk_dir],dx>
	X32	<mov [walk_cur],dx>
	mov	[walk_idx],0
dl2b:	X32	<mov dx,[walk_cur]>
	sub	cx,[walk_idx]		; CX = # clusters after that one
	ENDIF
dl3:	call	chk_cln			; valid cluster (AX = DX - 2)?
	jae	dl7			; no, so we've reached the end
	jcxz	dl4
	call	get_cln			; DX = next cluster
	jc	dl9
	dec	cx
	jmp	dl3
dl4:
	IFDEF	DOS32
	X32	<mov [walk_cur],dx>	; save where this walk ended
	mov	cl,cs:[di].BPB_CLUSLOG2
	mov	dx,bx
	shr	dx,cl
	mov	[walk_idx],dx
	X32	<shl ax,cl>
	X32	<add ax,cs:[di].BPB_LBADATA>; AX = cluster's 1st LBA
	mov	dl,cs:[di].BPB_CLUSSECS
	dec	dl			; DL = mask for sector within cluster
	and	bl,dl
	mov	bh,0
	ZX32	bx
	X32	<add ax,bx>		; AX = LBA
	jmp	short dl8
	ELSE
	call	cln_lba			; DX:AX = cluster's 1st LBA
	mov	cl,cs:[di].BPB_CLUSSECS
	dec	cx			; CX = mask for sector within cluster
	and	bx,cx
	add	ax,bx
	adc	dx,0			; DX:AX = LBA (and carry is clear)
	jmp	short dl9
	ENDIF

dl7:	mov	ax,ERR_NOFILE
	stc
	jmp	short dl9
dl8:	clc
dl9:
	IFDEF	DOS32
	pop	ds
	ASSUME	DS:NOTHING
	X32	<pop dx>
	ENDIF
	X32	<pop cx>
	X32	<pop bx>
	ret
ENDPROC	dir_lba

	IFNDEF	DOS32
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_dir
;
; Read a sector of the directory in SCB_DIRCLN.  Its read_lba entry reads the
; directory sector at the LBA in DX:AX (and modifies DX).
;
; If a buffer has the sector (see dir_buf), then so is its LBA, and we don't
; have to walk the directory's clusters to find it.  Otherwise, a search would
; walk them for every DIRENT, and a large directory's FAT entries can be in
; more sectors than there are buffers.
;
; Inputs:
;	DX = relative sector # within the directory
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DS:SI -> sector data
;	On failure, carry set, AX = error code (see dir_lba)
;
; Modifies:
;	AX, SI, DS
;
; Called by:
;	add_dirent, get_dirent, mv_par (via read_lba)
;
DEFPROC	read_dir,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	dx
	call	dir_buf			; DS -> BUFHDR
	jc	rd1			; there isn't one
	mov	ax,ds:[BUF_LBA]
	mov	dl,ds:[BUF_LBAHI]	; DX:AX = LBA (read_lba ignores DH)
	jmp	short rd2
rd1:	call	dir_lba			; DX:AX = LBA
	jc	rd3
rd2:	call	read_lba
rd3:	pop	dx
	jc	rd9
	call	get_dircln		; record the buffer's directory
	mov	ds:[BUF_DIRCLN],ax	; (carry is still clear)
	mov	ds:[BUF_DIRREL],dx
rd9:	ret
ENDPROC	read_dir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dir_buf
;
; Finds a buffer with a sector of the directory in SCB_DIRCLN.  read_dir
; records each buffer's directory and relative sector #, and that remains true
; as long as the buffer is valid, because read_buffer clears BUF_DIRCLN when it
; reuses a buffer, a directory's clusters never change (one can only be added),
; and dsk_rmdir discards the drive's buffers.
;
; Inputs:
;	DX = relative sector # within the directory, or -1 for any
;	DI -> BPB
;
; Outputs:
;	Carry clear if there is one, DS -> BUFHDR; otherwise, carry set
;
; Modifies:
;	AX, SI, DS
;
; Called by:
;	get_dirent, read_dir
;
DEFPROC	dir_buf,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	cx
	call	get_dircln		; AX = directory
	mov	cl,cs:[di].BPB_DRIVE	; CL = drive #
	mov	si,cs:[buf_head]
df1:	mov	ds,si
	cmp	ds:[BUF_DIRCLN],ax	; from this directory?
	jne	df2			; no
	cmp	ds:[BUF_DRIVE],cl	; and this drive?
	jne	df2			; no
	cmp	ds:[BUF_LBAHI],0	; is the buffer valid?
	jl	df2			; no
	test	dx,dx			; any sector?
	jl	df3			; yes (and carry is clear)
	cmp	ds:[BUF_DIRREL],dx	; the right sector?
	je	df3			; yes (and carry is clear)
df2:	mov	si,ds:[BUF_NEXT]
	cmp	si,cs:[buf_head]	; looped back around?
	jne	df1			; no
	stc
df3:	pop	cx
	ret
ENDPROC	dir_buf

DEFPROC	read_lba,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	si,offset DIR_BUFHDR
	xchg	dx,ax			; DX = LBA
	mov	ah,al			; AH = its upper bits
	mov	al,cs:[di].BPB_DRIVE
	jmp	read_buffer
ENDPROC	read_lba

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cln_lba
;
; Get a cluster's first LBA.
;
; Inputs:
;	AX = CLN - 2
;	DI -> BPB
;
; Outputs:
;	DX:AX = LBA (and carry is clear)
;
; Modifies:
;	AX, DX
;
; Called by:
;	clns_request, dir_lba, init_cln, mv_par
;
DEFPROC	cln_lba,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	dl,cs:[di].BPB_CLUSSECS
	mov	dh,0
	mul	dx
	add	ax,cs:[di].BPB_LBADATA
	adc	dx,0
	ret
ENDPROC	cln_lba
	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_cdir
;
; Get the address of a session's current directory (1st cluster, or 0 for
; the root) for a drive.  cdir_table contains bpb_total words for each SCB.
;
; Inputs:
;	AL = drive #
;	BX -> SCB
;
; Outputs:
;	BX -> current directory word (in the DOS segment)
;
; Modifies:
;	AX, BX
;
; Called by:
;	dsk_chdir, dsk_getcwd, dsk_rmdir, fsd_rmdir, get_path, init_scb,
;	name_fcb
;
DEFPROC	get_cdir,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	dx
	xchg	dx,ax			; DL = drive #
	mov	al,cs:[bpb_total]
	mul	cs:[bx].SCB_NUM		; AX = SCB's 1st entry #
	add	al,dl
	adc	ah,0			; AX = drive's entry #
	add	ax,ax
	IF	CLN_SIZE EQ 4
	add	ax,ax
	ENDIF
	add	ax,cs:[cdir_table]._OFF
	xchg	bx,ax
	pop	dx
	ret
ENDPROC	get_cdir

DOS	ends

	end
