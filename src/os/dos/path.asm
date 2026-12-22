;
; BASIC-DOS Path and Directory Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFFB equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTNEAR	<get_bpb,get_cdir,get_dirent,parse_name,scb_release>
	EXTNEAR	<chk_filename,chk_volopen,sfb_chkopen,flush_drive,flush_dirty>
	EXTNEAR	<free_clns>
	EXTNEAR	<chk_fsd>
	EXTNEAR	<add_dirent,read_buffer>
	EXTBYTE	<bpb_total,scb_locked>
	EXTWORD	<scb_active,cwd_cln,cwd_key>
	EXTBYTE	<cwd_path>
	IFDEF	DOS32
	EXTNEAR	<get_dcln,raw_dcln,chk_dcln,set_dcln>
	EXTNEAR	<del_lfn,lfn_back,lfn_comp,lfn_full,lfn_keep,lfn_path>
	EXTWORD	<lfn_dnum>
	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_delete (REG_AH = 41h)
;
; Deletes a file: its DIRENT is marked deleted and its clusters are freed.
;
; Inputs:
;	REG_DS:REG_DX -> name of file
;	REG_AL = 1 and REG_CX = SIG_BASICDOS to leave the modified DIRENT and
;	FAT in disk buffers (see below)
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Notes:
;	Unlike PC DOS, we refuse to delete a file that is open (ERR_SHARE),
;	since freeing its clusters would corrupt any SFB using them.
;
;	A caller deleting several files (eg, COMMAND's DEL, for a filespec with
;	wildcards) can avoid writing the same sectors for each one, but then it
;	must finish with a disk reset (0Dh), which also reports any failure to
;	write them.  PC DOS has no such option and doesn't define AL or CX, so
;	we require SIG_BASICDOS as well as AL = 1.
;
; Called by:
;	fsd_delete, set_fault
;
DEFPROC	dsk_delete,DOS
	LOCK_SCB
	mov	si,dx
	mov	ds,[bp].REG_DS		; DS:SI -> filename
	ASSUME	DS:NOTHING
	sub	ax,ax			; AH = 0 (filename), AL = 0 (attributes)
	call	chk_filename		; DS:SI -> DIRENT, AL = drive #
	jc	dd8
	ASSUME	DS:BIOS
	call	chk_dirent		; can the file be deleted?
	jc	dd8			; no (AX = error code)
	IFDEF	DOS32
	call	del_lfn			; delete its LFN entries, too
	jc	dd8
	ENDIF
	xchg	dx,ax			; DL = drive #
	call	del_dirent		; delete DIRENT and free its clusters
	jc	dd8
	cmp	byte ptr [bp].REG_AL,DOS_DSK_DELNF AND 0FFh
	jne	dd7
	cmp	[bp].REG_CX,SIG_BASICDOS ; will the caller do a disk reset?
	je	dd9			; yes (and carry is clear)
dd7:	call	flush_drive		; write the modified DIRENT and FAT
	jnc	dd9
dd8:	mov	[bp].REG_AX,ax
dd9:	UNLOCK_SCB_RET
ENDPROC	dsk_delete

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_attr (REG_AH = 43h)
;
; Gets or sets the attributes of a file or directory.  Only the read-only,
; hidden, system, and archive attributes can be set; the directory and volume
; attributes (and the unused bits) in REG_CX are ignored.  As with deleting
; and renaming, attributes can't be set while the volume is open.
;
; Inputs:
;	REG_AL = 0 to get attributes, or 1 to set them
;	REG_CX = attributes (see DIRATTR_*; when REG_AL = 1)
;	REG_DS:REG_DX -> name of file or directory
;
; Outputs:
;	On success, carry clear (and if REG_AL = 0, REG_CX = attributes)
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	fsd_attr, set_fault
;
DEFPROC	dsk_attr,DOS
	LOCK_SCB
	mov	si,dx
	mov	ds,[bp].REG_DS		; DS:SI -> filename
	ASSUME	DS:NOTHING
	sub	ax,ax			; AH = 0 (filename), AL = 0 (attributes)
	call	chk_filename		; DS:SI -> DIRENT, AL = drive #
	jc	da8
	ASSUME	DS:BIOS
	mov	ah,[bp].REG_AL
	dec	ah			; REG_AL = 1 (set)?
	jz	da3			; yes
	jns	da7			; no, and it's not 0 (get) either
	mov	al,[si].DIR_ATTR
	mov	ah,0
	mov	[bp].REG_CX,ax		; REG_CX = attributes (carry is clear)
	jmp	short da9
da7:	mov	ax,ERR_INVALID
	stc
	jmp	short da8
da3:	call	chk_volopen		; is the volume open?
	jc	da8			; yes
	mov	ah,[bp].REG_CL
	and	ah,DIRATTR_SET	; AH = new settable attributes
	mov	cl,[si].DIR_ATTR
	and	cl,DIRATTR_SUBDIR OR DIRATTR_VOLUME
	or	ah,cl			; plus the DIRENT's other attributes
	mov	[si].DIR_ATTR,ah
	call	flush_dirty		; write the modified DIRENT
	jnc	da9
da8:	mov	[bp].REG_AX,ax
da9:	UNLOCK_SCB_RET
ENDPROC	dsk_attr

;
; A DIRENT with any of these attributes can't be changed (see chk_dirent).
;
ATTR_NOCHG	equ	DIRATTR_RDONLY OR DIRATTR_SUBDIR OR DIRATTR_VOLUME

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_dirent
;
; Checks that the file whose DIRENT is at DS:SI can be deleted, renamed (by
; an FCB), or truncated: it must be on a volume with a FAT (see chk_fsd), it
; must not be read-only, a directory, or a volume label, and it must not be
; open (see sfb_chkopen).  Its chk_entry entry skips the FAT check, for a
; volume that its driver changes (see fsd_create and fsd_delete).
;
; Inputs:
;	AL = drive #
;	CX = DIRENT #
;	DS:SI -> DIRENT
;	SCB_DIRCLN = directory (1st cluster) of DIRENT
;
; Outputs:
;	On success, carry clear (AL = drive # still)
;	On failure, carry set, AX = error code (ERR_ACCDENIED or ERR_SHARE)
;
; Modifies:
;	AX
;
; Called by:
;	dsk_delete, fcb_delete, fsd_create (via chk_entry), fsd_delete (via
;	chk_entry), sfb_create
;
DEFPROC	chk_dirent,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	call	chk_fsd			; does the volume have a FAT?
	jc	cdt9			; no, so its DIRENTs can't be changed here
	DEFLBL	chk_entry,near		; (see fsd_create and fsd_delete)
	test	[si].DIR_ATTR,ATTR_NOCHG
	jnz	cdt8			; it's not a file we can change
	push	bx
	mov	bl,MODE_ACC_RW		; BL = mode (ie, exclusive access)
	call	sfb_chkopen		; is the file open?
	pop	bx
	ret
cdt8:	mov	ax,ERR_ACCDENIED
	stc
cdt9:	ret
ENDPROC	chk_dirent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; del_dirent
;
; Marks the DIRENT at DS:SI deleted and frees its clusters.  The caller must
; flush the DIRENT's buffer (and the FAT) afterward (see flush_drive).
;
; Inputs:
;	DL = drive #
;	DS:SI -> DIRENT (in a directory buffer)
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX, DI
;
; Called by:
;	dsk_delete, fcb_delete
;
DEFPROC	del_dirent,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	byte ptr [si].DIR_NAME,DIRENT_DELETED
	mov	ds:[BUF_DIRTY],1
	IFDEF	DOS32
	mov	ax,dx			; AL = drive #
	call	raw_dcln
	X32	<push dx>		; save the first CLN
	xchg	dx,ax			; DL = drive #
	ELSE
	push	[si].DIR_CLN		; save the first CLN
	ENDIF
	call	get_bpb			; DI -> BPB
	X32	<pop dx>		; DX = first CLN
	jc	ddl9
	IFDEF	DOS32
	call	chk_dcln
	ENDIF
	jmp	free_clns		; free the file's clusters
ddl9:	ret
ENDPROC	del_dirent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_rename (REG_AH = 56h)
;
; Rename a file or directory, including moves on the same drive.
; Existing destinations and open files are rejected.  A directory cannot
; be moved into itself or a descendant; its parent entry is updated.
;
; Inputs:
;	REG_DS:REG_DX -> name of existing file
;	REG_ES:REG_DI -> new name for file
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	fsd_rename, set_fault
;
DEFPROC	dsk_rename,DOS
	LOCK_SCB
	X32I	<mov [cwd_cln],0>,0	; a renamed directory has a new path
	mov	si,di
	mov	ds,[bp].REG_ES		; DS:SI -> new filename
	ASSUME	DS:NOTHING
	sub	ax,ax			; AH = 0 (filename), AL = 0 (attributes)
	call	chk_filename		; does the new filename already exist?
	jc	dr0			; no
dr6:	mov	ax,ERR_ACCDENIED
dr7:	stc
dr8:	mov	[bp].REG_AX,ax
dr9:	UNLOCK_SCB_RET

dr0:	cmp	ax,ERR_NOFILE		; but was the new filename valid?
	jne	dr7			; no
	mov	bx,[scb_active]
	lea	si,[bx].SCB_DIRCLN	; CS:SI -> new directory and filename
	mov	ax,ERR_NOPATH
	cmp	byte ptr cs:[si+CLN_SIZE+1],' '
	je	dr7			; the new filename is blank
	mov	al,ERR_ACCDENIED
	cmp	byte ptr cs:[si+CLN_SIZE+1],'.'
	je	dr7			; it's "." or ".."
	IFDEF	DOS32
	call	lfn_keep		; save the new name if it's an LFN
	ENDIF
;
; Save the new directory, drive #, and filename (from SCB_DIRCLN and
; SCB_FILENAME) on the stack, since the next chk_filename call will
; overwrite them.
;
	ASSERT	<SCB_DIRCLN + CLN_SIZE>,EQ,<SCB_FILENAME>
	add	si,size SCB_FILENAME + CLN_SIZE
	mov	cx,(size SCB_FILENAME + CLN_SIZE) SHR 1
dr1:	dec	si
	dec	si
	push	word ptr cs:[si]
	loop	dr1

	mov	si,[bp].REG_DX
	mov	ds,[bp].REG_DS		; DS:SI -> existing filename
	sub	ax,ax			; AH = 0 (filename), AL = 0 (attributes)
	call	chk_filename		; DS:SI -> DIRENT, AL = drive #
	jc	dr5
	ASSUME	DS:BIOS
	call	chk_volopen		; is the volume open?
	jc	dr5			; yes
	mov	di,sp			; SS:DI -> new directory, drive #, etc
	cmp	al,ss:[di+CLN_SIZE]	; same drive?
	mov	ax,ERR_NOTSAME
	jne	dr4			; no
	mov	ax,ERR_ACCDENIED
	test	[si].DIR_ATTR,DIRATTR_VOLUME
	jnz	dr4
	cmp	[si].DIR_NAME,'.'	; is it "." or ".."?
	je	dr4			; yes
	test	[si].DIR_ATTR,DIRATTR_SUBDIR
	jnz	dr2			; directories have no open file SFB
	push	bx
	mov	bl,MODE_ACC_RW
	mov	al,ss:[di+CLN_SIZE]
	call	sfb_chkopen		; do not invalidate an open SFB
	pop	bx
	jc	dr4
dr2:
	IFDEF	DOS32
	cmp	byte ptr ss:[di+CLN_SIZE+1],LFN_MARK
	je	dr2a			; a new LFN needs mv_file
	ENDIF
	X32	<mov dx,cs:[bx].SCB_DIRCLN>
	X32	<cmp dx,ss:[di]>	; same parent directory?
	je	dr3
	IFDEF	DOS32
dr2a:
	ENDIF
	mov	al,ss:[di+CLN_SIZE]
	call	mv_file
	jmp	short dr5
dr3:
	IFDEF	DOS32
	mov	al,ss:[di+CLN_SIZE]	; AL = drive #
	push	di
	call	del_lfn			; delete the old name's LFN entries
	pop	di
	jc	dr5
	ENDIF
	push	ds
	pop	es
	ASSUME	ES:BIOS
	xchg	di,si			; ES:DI -> DIRENT, SS:SI -> directory
	add	si,CLN_SIZE+1		; SS:SI -> new filename
	mov	cx,size FCB_NAME
	REPS	MOVS,ES,SS,BYTE		; copy the new filename into the DIRENT
	call	flush_dirty		; write the modified DIRENT
	jmp	short dr5
dr4:	stc
dr5:	mov	cx,(size SCB_FILENAME + CLN_SIZE) SHR 1
dr5a:	pop	dx			; discard the saved filename
	loop	dr5a			; (without affecting carry)
	jnc	dr5b
	mov	[bp].REG_AX,ax
dr5b:	UNLOCK_SCB_RET
ENDPROC	dsk_rename

;
; mv_file's work area (on the stack).
;
MV_DIR	equ	size DIRENT
MV_NUM	equ	MV_DIR+CLN_SIZE
MV_DRV	equ	MV_NUM+2
MV_DST	equ	MV_DRV+2
MV_WORK	equ	MV_DST+2

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mv_file
;
; Move a file or directory entry without copying or freeing its data.
; Check directory ancestry before allocation, and update its ".." entry.
; Current directories and open child files retain their cluster identities.
; Save the complete source entry because directory lookups may reuse buffers.
; Write the destination before deleting the source, preserving file contents
; if allocation or writing the destination fails.
;
; Inputs:
;	AL = drive #, CX = source DIRENT #
;	DS:SI -> source DIRENT
;	SS:DI -> destination SCB_DIRCLN and SCB_FILENAME
;	SCB_DIRCLN = source directory
;
; Outputs:
;	Carry clear on success; otherwise AX = error code, carry set
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	dsk_rename
;
DEFPROC	mv_file,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	sub	sp,MV_WORK
	mov	bx,sp
	mov	ss:[bx+MV_DST],di
	mov	ss:[bx+MV_NUM],cx
	mov	ah,0
	mov	ss:[bx+MV_DRV],ax
	mov	di,cs:[scb_active]
	X32	<mov ax,cs:[di].SCB_DIRCLN>
	X32	<mov ss:[bx+MV_DIR],ax>
	push	ss
	pop	es
	mov	di,bx
	mov	cx,size DIRENT
	rep	movsb			; snapshot source metadata and name
	test	ss:[bx].DIR_ATTR,DIRATTR_SUBDIR
	jz	mva
	mov	dl,ss:[bx+MV_DRV]
	call	get_bpb
	jnc	mvb
	jmp	mv9
mvb:	mov	si,ss:[bx+MV_DST]
	X32	<mov ax,ss:[si]>	; start at the destination parent
	X32	<mov cx,cs:[di].BPB_CLUSTERS>
mvc:	mov	bx,sp
	IFDEF	DOS32
	call	mv_cln			; EDX = source's 1st cluster
	X32	<cmp ax,dx>
	ELSE
	cmp	ax,ss:[bx].DIR_CLN	; would this create a directory cycle?
	ENDIF
	je	mve
	X32	<test ax,ax>		; reached the root?
	jz	mva
	X32	<push cx>
	call	mv_par			; DS:SI -> destination ancestor's ".."
	X32	<pop cx>
	jnc	mvd
	jmp	mv9
mvd:
	IFDEF	DOS32
	call	get_dcln
	X32	<mov ax,dx>
	ELSE
	mov	ax,[si].DIR_CLN
	ENDIF
	LOOP32	mvc			; bound traversal of a damaged tree
mve:	mov	ax,ERR_ACCDENIED
	stc
	jmp	mv9
mva:	mov	bx,sp
	mov	si,ss:[bx+MV_DST]
	mov	di,cs:[scb_active]
	lea	di,[di].SCB_DIRCLN
	mov	es,cs:[dos_data]
	mov	cx,size SCB_FILENAME+CLN_SIZE
	REPS	MOVS,ES,SS,BYTE		; select the destination directory
	IFDEF	DOS32
	call	lfn_back		; and restore its name if it's an LFN
	ENDIF
	mov	dl,ss:[bx+MV_DRV]
	call	get_bpb
	jnc	mv0
	jmp	mv9
mv0:	mov	bl,ss:[bx].DIR_ATTR
	call	add_dirent		; allocate a destination entry
	jnc	mv1
	jmp	mv9
mv1:	push	ds
	pop	es
	mov	di,si
	add	di,size FCB_NAME
	mov	si,sp
	add	si,size FCB_NAME
	mov	cx,size DIRENT-size FCB_NAME
	REPS	MOVS,ES,SS,BYTE		; retain all metadata and file clusters
	call	flush_dirty
	jc	mvg			; keep the source on write failure
	mov	bx,sp
	test	ss:[bx].DIR_ATTR,DIRATTR_SUBDIR
	jz	mvf
	mov	dl,ss:[bx+MV_DRV]
	call	get_bpb
mvg:	jc	mv9
	IFDEF	DOS32
	call	mv_cln
	X32	<mov ax,dx>
	ELSE
	mov	ax,ss:[bx].DIR_CLN
	ENDIF
	call	mv_par			; read the moved directory's ".."
	jc	mv9
	mov	bx,sp
	IFDEF	DOS32
	mov	bx,ss:[bx+MV_DST]
	X32	<mov dx,ss:[bx]>
	call	set_dcln		; install its new parent
	ELSE
	mov	di,ss:[bx+MV_DST]
	mov	ax,ss:[di]
	mov	[si].DIR_CLN,ax		; install its new parent
	ENDIF
	call	flush_dirty
	jc	mv9
mvf:
	mov	bx,sp
	mov	es,cs:[dos_data]
	mov	di,cs:[scb_active]
	X32	<mov ax,ss:[bx+MV_DIR]>
	X32	<mov es:[di].SCB_DIRCLN,ax>
	lea	di,[di].SCB_FILENAME
	mov	al,ss:[bx+MV_DRV]
	stosb				; restore source drive and name
	mov	si,bx
	mov	cx,size FCB_NAME
	REPS	MOVS,ES,SS,BYTE
	mov	dl,ss:[bx+MV_DRV]
	call	get_bpb
	jc	mv9
	mov	ax,ss:[bx+MV_NUM]
	mov	bl,0
	call	get_dirent		; reacquire source after buffer reuse
	jc	mv9
	IFDEF	DOS32
	xchg	cx,ax			; CX = DIRENT #
	mov	al,cs:[di].BPB_DRIVE
	call	del_lfn			; delete its LFN entries, too
	jc	mv9
	ENDIF
	mov	byte ptr [si].DIR_NAME,DIRENT_DELETED
	call	flush_dirty
mv9:	mov	cx,MV_WORK SHR 1
mv9a:	pop	dx			; release workspace, preserving carry
	loop	mv9a
	ret
ENDPROC	mv_file

	IFDEF	DOS32
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mv_cln
;
; get_dcln for the DIRENT in mv_file's work area.
;
; Inputs:
;	SS:BX -> DIRENT
;	DI -> BPB
;
; Outputs:
;	EDX = CLN
;
; Modifies:
;	EDX
;
; Called by:
;	mv_file
;
DEFPROC	mv_cln,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	si
	push	ds
	push	ss
	pop	ds
	mov	si,bx
	call	get_dcln
	pop	ds
	pop	si
	ret
ENDPROC	mv_cln
	ENDIF

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mv_par
;
; Read a subdirectory's parent entry without changing the SCB filename.
;
; Inputs:
;	AX = subdirectory cluster, DI -> BPB
;
; Outputs:
;	DS:SI -> ".." DIRENT, carry clear
;	On failure, AX = error code, carry set
;
; Modifies:
;	AX, CX, DX, SI, DS
;
; Called by:
;	mv_file
;
DEFPROC	mv_par,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32I	<cmp ax,2>,0
	jb	mp8
	X32I	<sub ax,2>,0
	X32	<cmp ax,cs:[di].BPB_CLUSTERS>
	jae	mp8
	mov	cl,cs:[di].BPB_CLUSLOG2
	X32	<shl ax,cl>
	X32	<add ax,cs:[di].BPB_LBADATA>
	X32	<mov dx,ax>
	mov	al,cs:[di].BPB_DRIVE
	mov	si,offset DIR_BUFHDR
	call	read_buffer
	jc	mp9
	add	si,size DIRENT
	cmp	word ptr [si].DIR_NAME,'..'
	jne	mp8
	test	[si].DIR_ATTR,DIRATTR_SUBDIR
	jz	mp8
	clc
	ret
mp8:	mov	ax,ERR_ACCDENIED
	stc
mp9:	ret
ENDPROC	mv_par

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_path
;
; Parse the drive, directory names (separated by path separators; see
; chk_sep), and filename at DS:SI, walking the directories as we go.  A path
; that begins with a separator starts at the root directory; otherwise, it
; starts at the drive's current directory.
;
; Inputs:
;	AH = parse flags (00h for a filename, 80h for a filespec w/wildcards)
;	BX -> active SCB
;	DS:SI -> path
;	ES:DI -> SCB_FILENAME
;
; Outputs:
;	On success, carry clear:
;		DL = drive #
;		DI -> BPB
;		SCB_DIRCLN = directory containing the filename
;		SCB_FILENAME = drive # and filename (which may be blank)
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	chk_filename, get_dirpath
;
DEFPROC	get_path,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	push	ax			; save parse flags
	push	bx
	call	parse_comp		; parse the drive and 1st name
	pop	bx
	mov	es:[di],dl		; store a 0-based drive # (parse_name
	mov	ax,ERR_BADDRIVE		; stores 1-based), unless it's invalid
	jc	gp9
	call	get_bpb			; DI -> BPB
	jc	gp9
	push	bx
	mov	al,dl
	call	get_cdir		; BX -> drive's current directory
	X32	<mov ax,es:[bx]>
	pop	bx
	call	chk_sep			; is there a directory to walk?
	jne	gp7			; no
	cmp	es:[bx].SCB_FILENAME+1,' '
	jne	gp2			; the path doesn't start at the root
	X32	<sub ax,ax>
gp2:	X32	<mov es:[bx].SCB_DIRCLN,ax>
	inc	si			; skip the separator
	mov	ax,ERR_NOPATH
	test	dh,dh			; any wildcards in the directory name?
	stc
	jnz	gp9			; yes
	call	get_dir			; AX = directory
	jc	gp9
	X32	<mov es:[bx].SCB_DIRCLN,ax>
	pop	ax			; restore parse flags (AH)
	push	ax
	or	ah,02h			; leave the drive # unchanged
	push	dx
	push	di
	lea	di,[bx].SCB_FILENAME
	push	bx
	call	parse_comp		; parse the next name
	pop	bx
	pop	di
	mov	al,dh			; AL = wildcards flag
	pop	dx			; DL = drive # again
	mov	dh,al			; DH = wildcards flag
	X32	<mov ax,es:[bx].SCB_DIRCLN>
	call	chk_sep			; another directory?
	je	gp2			; yes
	jmp	short gp8
gp7:	X32	<mov es:[bx].SCB_DIRCLN,ax>
;
; parse_name stops at the first invalid character, so if anything follows the
; last name (eg, "A.TXT+B.TXT"), the path contains an invalid character.
;
gp8:	cmp	byte ptr [si],0		; did the path end here?
	je	gp9			; yes (and carry is clear)
	mov	ax,ERR_NOPATH		; no
	stc
gp9:	inc	sp			; discard parse flags
	inc	sp			; without affecting carry
	ret
ENDPROC	get_path

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_sep
;
; Checks for a path separator: '\' or '/', whatever SCB_PATHCHAR is, since
; DOS accepts both in paths (eg, MS Library adds "/" and a filename to its
; directory, as in "C:\MSLIB/BOOKVIRT.MEM").
;
; Inputs:
;	DS:SI -> character
;
; Outputs:
;	ZF set if it's a path separator
;
; Modifies:
;	CL
;
; Called by:
;	get_path
;
DEFPROC	chk_sep,DOS
	mov	cl,[si]
	cmp	cl,'/'			; DOS's other path separator?
	je	cs9			; yes
	cmp	cl,'\'			; or the usual one?
cs9:	ret
ENDPROC	chk_sep

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parse_comp
;
; Use parse_name to parse one component of a path, and then fix up any "."
; or ".." component, which parse_name would otherwise leave blank.
;
; Inputs:
;	AH = parse flags (see parse_name)
;	DS:SI -> component (optionally preceded by a drive)
;	ES:DI -> filename buffer
;
; Outputs:
;	Same as parse_name
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	get_path
;
DEFPROC	parse_comp,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	si
	IFDEF	DOS32
	push	ax			; save the parse flags (for lfn_comp)
	ENDIF
	call	parse_name
	IFDEF	DOS32
	pop	cx			; CH = parse flags
	ENDIF
	pop	bx			; BX -> start of component
	pushf
	cmp	byte ptr [bx+1],':'	; does it start with a drive?
	jne	pc1			; no
	inc	bx
	inc	bx
pc1:
	IFDEF	DOS32
	call	lfn_comp		; is the component an LFN?
	jc	pc9			; yes
	ENDIF
	mov	al,'.'
	cmp	[bx],al			; does the component start with a dot?
	jne	pc9			; no
	cmp	byte ptr es:[di+9],' '	; and have no extension?
	jne	pc9			; no
	lea	si,[bx+1]		; it's "." (or "..")
	mov	es:[di+1],al
	cmp	[si],al
	jne	pc9
	inc	si
	mov	es:[di+2],al
pc9:	popf
	ret
ENDPROC	parse_comp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_dir
;
; Get the directory for the name in SCB_FILENAME, which must be either a
; subdirectory of SCB_DIRCLN, or blank or "." (ie, SCB_DIRCLN itself).
;
; Inputs:
;	DI -> BPB
;	SCB_DIRCLN and SCB_FILENAME
;
; Outputs:
;	On success, carry clear, AX = directory (1st cluster, or 0 for root)
;	On failure, carry set, AX = error code (ERR_NOPATH if not found)
;
; Modifies:
;	AX, CX
;
; Called by:
;	dsk_chdir, get_path
;
DEFPROC	get_dir,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	push	bx
	push	si
	push	ds
	mov	bx,[scb_active]
	X32	<mov ax,es:[bx].SCB_DIRCLN>
	mov	cx,word ptr es:[bx].SCB_FILENAME+1
	cmp	cl,' '			; blank?
	je	gr9			; yes (and carry is clear)
	cmp	cx,' .'			; "."?
	je	gr9			; yes (and carry is clear)
	mov	ax,-1
	mov	bl,DIRATTR_SUBDIR
	call	get_dirent		; DS:SI -> DIRENT
	jc	gr8
	IFDEF	DOS32
	X32	<push dx>
	call	get_dcln
	X32	<xchg ax,dx>
	X32	<pop dx>
	ELSE
	mov	ax,[si].DIR_CLN
	ENDIF
	jmp	short gr9
gr8:	cmp	ax,ERR_NOFILE
	stc
	jne	gr9
	mov	ax,ERR_NOPATH
gr9:	pop	ds
	pop	si
	pop	bx
	ret
ENDPROC	get_dir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_parent
;
; Get the parent of a subdirectory, along with the subdirectory's name, by
; reading its ".." entry and then finding its entry in the parent.
;
; Inputs:
;	DX = subdirectory (1st cluster)
;	DI -> BPB
;
; Outputs:
;	On success, carry clear:
;		AX = parent directory (1st cluster, or 0 for the root)
;		SCB_FILENAME = subdirectory name (eg, "NAME.EXT")
;		CX = length of name
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, CX, SCB_DIRCLN (and in BASDOS32, lfn_dnum: the DIRENT # of the
;	subdirectory in its parent)
;
; Called by:
;	dsk_getcwd, lfn_path
;
DEFPROC	get_parent,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	push	bx
	push	si
	push	ds
	push	di
	mov	bx,[scb_active]
	X32	<mov es:[bx].SCB_DIRCLN,dx>
	lea	di,[bx].SCB_FILENAME+1
	mov	ax,'..'
	stosw
	mov	al,' '
	mov	cx,size FCB_NAME - 2
	rep	stosb
	pop	di
	sub	ax,ax			; start with DIRENT # 0
	mov	bl,DIRATTR_SUBDIR
	call	get_dirent		; DS:SI -> ".." DIRENT
	jc	gt8
	IFDEF	DOS32
	X32	<mov cx,dx>
	call	get_dcln
	X32	<xchg dx,cx>
	X32	<xchg ax,cx>		; EAX = parent
	ELSE
	mov	ax,[si].DIR_CLN		; AX = parent
	ENDIF
	mov	bx,[scb_active]
	X32	<mov es:[bx].SCB_DIRCLN,ax>
	push	di
	lea	di,[bx].SCB_FILENAME+1
	mov	al,'?'
	mov	cx,size FCB_NAME
	rep	stosb
	pop	di
	sub	ax,ax
gt2:	mov	bl,DIRATTR_SUBDIR
	call	get_dirent		; AX = DIRENT #, DS:SI -> DIRENT
	jc	gt8
	IFDEF	DOS32
	mov	es:[lfn_dnum],ax	; (for lfn_path)
	ENDIF
	inc	ax			; AX = next DIRENT # (if no match)
	IFDEF	DOS32
	X32	<mov cx,dx>
	call	get_dcln
	X32	<xchg dx,cx>
	X32	<cmp cx,dx>		; is this the subdirectory?
	ELSE
	cmp	[si].DIR_CLN,dx		; is this the subdirectory?
	ENDIF
	jne	gt2			; no
	cmp	[si].DIR_NAME,'.'	; ("." and ".." don't count)
	je	gt2
	mov	bx,[scb_active]
	push	di
	lea	di,[bx].SCB_FILENAME
	call	fmt_name		; copy the name to SCB_FILENAME
	xchg	cx,di
	pop	di
	lea	ax,[bx].SCB_FILENAME
	sub	cx,ax			; CX = length of name
	X32	<mov ax,es:[bx].SCB_DIRCLN>; AX = parent (and carry is clear)
	jmp	short gt9
gt8:	cmp	ax,ERR_NOFILE
	stc
	jne	gt9
	mov	ax,ERR_NOPATH
gt9:	pop	ds
	pop	si
	pop	bx
	ret
ENDPROC	get_parent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fmt_name
;
; Format the name of a DIRENT as "NAME.EXT" (no null terminator).  Only
; trailing spaces are removed, so a volume label like "MY DISK" keeps its
; embedded space.
;
; Inputs:
;	DS:SI -> DIRENT
;	ES:DI -> buffer
;
; Outputs:
;	ES:DI -> end of name in buffer
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	dsk_ffirst, get_parent, lfn_full, lfn_path, lfn_scan
;
DEFPROC	fmt_name,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	cx,8
	rep	movsb
	call	fn8			; remove the name's trailing spaces
	cmp	byte ptr [si],' '	; is there an extension?
	je	fn9			; no
	mov	al,'.'
	stosb
	mov	cl,3
	rep	movsb
fn8:	dec	di
	cmp	byte ptr es:[di],' '
	je	fn8
	inc	di
fn9:	ret
ENDPROC	fmt_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_chdir (REG_AH = 3Bh)
;
; Changes the current directory of the path's drive.
;
; Inputs:
;	REG_DS:REG_DX -> path of new current directory
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code (eg, ERR_NOPATH)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	dsk_chdir,DOS
	LOCK_SCB
	call	get_dirpath		; DL = drive #, DI -> BPB
	jc	cd8
	call	get_dir			; AX = directory
	jc	cd8
	X32	<xchg cx,ax>		; CX = directory
	mov	al,dl
	call	get_cdir		; BX -> drive's current directory
	X32	<mov es:[bx],cx>
	jmp	short cd9
cd8:	mov	[bp].REG_AX,ax
cd9:	UNLOCK_SCB_RET
ENDPROC	dsk_chdir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_dirpath
;
; Use get_path to parse the path at REG_DS:REG_DX (eg, for dsk_chdir).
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
;	chk_dirname, dsk_chdir, fsd_dirpath
;
DEFPROC	get_dirpath,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	mov	si,[bp].REG_DX
	mov	ds,[bp].REG_DS		; DS:SI -> path
	mov	bx,[scb_active]
	lea	di,[bx].SCB_FILENAME
	mov	ah,0			; AH = 0 (no wildcards)
	jmp	get_path		; DL = drive #, DI -> BPB
ENDPROC	get_dirpath

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dsk_getcwd (REG_AH = 47h)
;
; Returns the path of a drive's current directory (or of the directory that the
; DTA's last search used).
;
; Inputs:
;	REG_DL = drive # (0 for default, 1 for A:, and so on), or 0FFh for
;	the directory searched by the DTA's last FFIRST or FNEXT (a BASIC-DOS
;	extension, so that DIR can display a canonical path); in BASDOS32,
;	7Fh gets the full name of the file that the FFB found (see lfn_full),
;	0FFh gets a path with LFNs, if it fits (see lfn_path), and a drive #
;	plus 80h does too (BASDOS ignores 80h); that path is saved, with 80h
;	in the high byte of cwd_key
;	REG_DS:REG_SI -> 64-byte buffer
;
; Outputs:
;	On success, carry clear, and the buffer contains the path of the
;	current (or searched) directory, without a drive or leading
;	SCB_PATHCHAR (so the root directory is an empty string)
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Notes:
;	We don't store paths, just the 1st cluster of each current directory,
;	so we rebuild the path (from the end of the buffer back) by walking
;	".." entries up to the root, finding each subdirectory's name in its
;	parent along the way.
;
; Called by:
;	FUNCTBL
;
DEFPROC	dsk_getcwd,DOS
	LOCK_SCB
	IFDEF	DOS32
	cmp	dl,7Fh			; the FFB's file's full name?
	jne	cw0e			; no
	jmp	lfn_full		; yes
cw0e:
	ENDIF
	mov	bx,[scb_active]
	cmp	dl,0FFh			; FFB directory requested?
	je	cw0			; yes
	IFDEF	DOS32
	mov	dh,dl
	and	dh,80h			; DH = 80h for a path with LFNs
	ENDIF
	and	dl,7Fh			; (80h requests LFNs in BASDOS32)
	dec	dl			; drive # specified?
	jge	cw1			; yes
	mov	dl,cs:[bx].SCB_CURDRV
cw1:	mov	ax,ERR_BADDRIVE
	cmp	dl,[bpb_total]		; valid drive #?
	cmc
	jc	cw0c			; no
	mov	al,dl
	call	get_cdir		; BX -> drive's current directory
	X32	<mov cx,cs:[bx]>	; CX = current directory
	jmp	short cw0a
cw0:	les	di,cs:[bx].SCB_DTA	; ES:DI -> DTA (FFB)
	mov	dl,es:[di].FFB_DRIVE	; DL = drive #
	X32	<mov cx,es:[di].FFB_DIRCLN>	; CX = directory searched
	IFDEF	DOS32
	mov	dh,0			; (it isn't saved with LFNs)
	call	lfn_path		; does the path with LFNs fit?
	jnc	cw0d			; yes
	ENDIF
cw0a:	JCXZ32	cw1b			; the root doesn't require a fresh BPB
;
; If this is the directory whose path we built last (with the same drive #
; and path char), then we return that path without a fresh BPB, because on a
; diskette, that would usually mean reading the disk (eg, for every prompt).
; get_bpb, dsk_rename, and dsk_rmdir zero cwd_cln whenever the path might not
; be valid, so if the diskette was changed, the next real request (eg, DIR)
; discards the path.
;
	mov	bx,[scb_active]
	mov	al,dl
	mov	ah,[bx].SCB_PATHCHAR	; AX = drive # and path char
	IFDEF	DOS32
	or	ah,dh			; (and 80h for LFNs)
	ENDIF
	X32	<cmp cx,[cwd_cln]>	; same directory?
	jne	cw1a			; no
	cmp	ax,[cwd_key]		; same drive # and path char?
	jne	cw1a			; no
	mov	si,offset cwd_path	; DS:SI -> saved path
	mov	di,[bp].REG_SI
	mov	es,[bp].REG_DS		; ES:DI -> start of buffer
	ASSUME	ES:NOTHING
	mov	cx,64			; (the caller's buffer is 64 bytes)
cw0b:	rep	movsb
cw0d:	jmp	short cw9		; (carry is clear)
cw1a:	push	ax
	call	get_bpb			; DI -> BPB (this may zero cwd_cln)
	pop	bx			; BX = drive # and path char
cw0c:	jc	cw8
	X32	<mov [cwd_cln],cx>	; cw6 saves this directory's path
	mov	[cwd_key],bx		; (and cw8 zeros cwd_cln on failure)
	IFDEF	DOS32
	test	bh,80h			; a path with LFNs requested?
	jz	cw1b			; no
	jmp	cw10			; yes
	ENDIF
cw1b:	X32	<mov dx,cx>		; DX = current directory
	mov	bx,[bp].REG_SI
	add	bx,63			; BX -> last byte of buffer
	mov	es,[bp].REG_DS
	ASSUME	ES:NOTHING
	mov	byte ptr es:[bx],0
cw2:	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	X32	<test dx,dx>		; at the root yet?
	jz	cw6			; yes
	call	get_parent		; AX = parent, CX = length of name
	jc	cw8
	sub	bx,cx
	dec	bx			; BX -> room for SCB_PATHCHAR and name
	cmp	bx,[bp].REG_SI		; is there enough room?
	jb	cw7			; no
	X32	<xchg dx,ax>		; DX = parent
	push	di
	mov	di,bx
	mov	es,[bp].REG_DS
	ASSUME	ES:NOTHING
	mov	si,[scb_active]
	mov	al,cs:[si].SCB_PATHCHAR
	stosb
	lea	si,[si].SCB_FILENAME
	REPS	MOVS,ES,CS,BYTE
	pop	di
	jmp	cw2

cw7:	mov	ax,ERR_NOPATH
	stc
cw8:	X32I	<mov [cwd_cln],0>,0	; (this doesn't affect carry)
	mov	[bp].REG_AX,ax
cw9:	UNLOCK_SCB_RET

cw6:	mov	es,[bp].REG_DS		; ES:BX -> path
	mov	di,[bp].REG_SI		; ES:DI -> start of buffer
	cmp	es:[bx],dl		; empty (DL is 0)?
	jne	cw6a			; no
	mov	es:[di],dl		; yes, and the root's path isn't saved
	jmp	short cw9		; (carry is clear)
cw6a:	inc	bx			; skip the leading SCB_PATHCHAR
	lea	cx,[di+64]
	sub	cx,bx			; CX = length of path (incl. null)
	mov	si,bx
	push	es
	pop	ds			; DS:SI -> path
	ASSUME	DS:NOTHING
	push	cx
	rep	movsb			; (carry is clear)
	pop	cx
cw6b:	mov	si,[bp].REG_SI		; DS:SI -> start of buffer
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	mov	di,offset cwd_path	; ES:DI -> saved path
	jmp	cw0b			; save it (just the CX bytes of path)

	IFDEF	DOS32
	ASSUME	DS:DOS
cw10:	call	lfn_path		; does the path with LFNs fit?
	jc	cw11			; no
	mov	ds,[bp].REG_DS
	ASSUME	DS:NOTHING
	mov	cx,64
	jmp	cw6b			; yes, so save it
	ASSUME	DS:DOS
cw11:	jmp	cw1b			; save the short path instead
	ENDIF
ENDPROC	dsk_getcwd

DOS	ends

	end
