;
; BASIC-DOS File System Driver Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFUNC equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTNEAR	<dev_request,dev_xfer,chk_filename,chk_entry,sfb_chkopen>
	EXTNEAR	<get_cdir,get_dirent,get_dirpath,scb_release>
	EXTNEAR	<sfb_rdret,sfb_opret,sfb_clfat,sfb_clret,write_fat,write_ret>
	EXTNEAR	<hdl_tmfat,hdl_tmerr,sfb_crfat,sfb_cropen,sfb_crfail>
	EXTNEAR	<dsk_mkdir,dsk_rmdir,dsk_delete,dsk_attr,dsk_rename>
	EXTWORD	<dos_data,scb_active,cwd_cln>
	EXTBYTE	<scb_locked,bpb_total>
	EXTLONG	<bpb_table,scb_table>

;
; The services for a volume without a FAT (BPB_FATS is zero; eg, a CD-ROM),
; whose driver supplies its DIRENTs and reads its files (see DDC_FINDENT in
; dev.inc), and if the driver has DDATTR_OPEN (eg, a network drive), opens,
; writes, and closes its files and changes its directories (see DDC_FILEOP).
; The DOS functions that change a directory start here (see FUNCTBL), and go
; on to their own versions for every other volume (see fsd_path); opening,
; closing, writing, creating, and setting the time of a file come here from
; sfb_open, sfb_close, write_file, sfb_create, and hdl_time.
;
; A machine with 64K or less doesn't keep this module, which follows multi.asm
; (see basdos.lrf), so set_fault makes each jump to it fall through instead,
; and puts the DOS functions' own versions back in FUNCTBL, so that every
; volume there is treated as having a FAT.
;
	DEFBYTE	fsd_dirent,0,DIRENT_SIZE ; for DDC_FINDENT and DDC_FILEOP

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_dirent
;
; The driver of a volume without a FAT (eg, a CD-ROM) supplies the volume's
; DIRENTs, so we give it the name and attributes to match, and it returns the
; next match in fsd_dirent (see DDC_FINDENT in dev.inc).
;
; Inputs:
;	Same as get_dirent
;
; Outputs:
;	Same as get_dirent
;
; Modifies:
;	AX, BX, CX, SI, DS
;
; Called by:
;	get_dirent
;
DEFPROC	find_dirent,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	push	dx
	push	di
	push	es
	xchg	dx,ax			; DX = 1st DIRENT # (or -1)
	push	es
	pop	ds
	ASSUME	DS:DOS
	push	di			; save the BPB pointer
	mov	si,[scb_active]
	push	[si].SCB_DIRCLN		; save the directory
	lea	si,[si].SCB_FILENAME+1	; DS:SI -> name to match
	mov	di,offset fsd_dirent	; ES:DI -> DIRENT buffer
	mov	cx,size DIR_NAME
	rep	movsb
	mov	[di],bl			; DIR_ATTR = search attributes
	pop	bx			; BX = directory
	pop	di			; DI -> BPB again
	mov	al,[di].BPB_DRIVE
	mov	ah,DDC_FINDENT
	les	di,[di].BPB_DEVICE	; ES:DI -> driver
	mov	cx,size DIRENT
	mov	si,offset fsd_dirent	; DS:SI -> DIRENT buffer
	call	dev_request		; AX = bytes returned, DX = DIRENT #
	jc	fd9
	test	ax,ax			; was a DIRENT returned?
	xchg	ax,dx			; AX = DIRENT #
	jnz	fd9			; yes (and carry is clear)
	mov	ax,ERR_NOFILE
	stc
fd9:	pop	es
	pop	di
	pop	dx
	ret
ENDPROC	find_dirent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_read
;
; The rest of sfb_read, for a file on a volume without a FAT: the driver
; reads the file (see fsd_xfer), unless there's nothing to read (eg, at the
; end of the file), which would cost a network drive a message.
;
; Inputs:
;	BX -> SFB
;	CX = # bytes to read (limited to the file's size)
;	DS:DI -> BPB
;	TMP_ES:TMP_DX -> data buffer
;
; Outputs:
;	Continues in sfb_read (at sfb_rdret), with:
;	On success, carry clear, AX = bytes read
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX, SI, DI, ES
;
; Called by:
;	sfb_read
;
DEFPROC	fsd_read,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	sub	ax,ax			; (and carry clear)
	jcxz	frd9			; nothing to read
	mov	ah,DDC_READ
	call	fsd_xfer		; AX = bytes read
frd9:	jmp	sfb_rdret
ENDPROC	fsd_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_write
;
; The rest of write_file, which continues at write_fat for a file on a volume
; with a FAT; otherwise, the driver writes the file (see fsd_xfer), and the
; file's size grows to CURPOS, or with a zero-length write, becomes CURPOS.
;
; Inputs:
;	BX -> SFB
;	CX = byte count
;	DS:DI -> BPB
;	TMP_ES:TMP_DX -> data buffer
;
; Outputs:
;	Continues in write_file (at write_ret), with:
;	On success, carry clear, AX = bytes written
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX, SI, DI, ES
;
; Called by:
;	write_file
;
DEFPROC	fsd_write,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	cmp	[di].BPB_FATS,0		; does the volume have a FAT?
	je	fw1			; no
	jmp	write_fat
fw1:	mov	ah,DDC_WRITE
	call	fsd_xfer		; AX = bytes written
	jc	fw9
	mov	dx,[bx].SFB_CURPOS.LW
	mov	si,[bx].SFB_CURPOS.HW	; SI:DX = CURPOS
	jcxz	fw3			; a zero-length write sets the size
	cmp	si,[bx].SFB_SIZE.HW
	jne	fw2
	cmp	dx,[bx].SFB_SIZE.LW
fw2:	jbe	fw8			; CURPOS is within the file
fw3:	mov	[bx].SFB_SIZE.LW,dx
	mov	[bx].SFB_SIZE.HW,si
fw8:	clc
fw9:	jmp	write_ret
ENDPROC	fsd_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_xfer
;
; Asks the driver of a volume without a FAT to read or write a file at the
; file's position on the volume (see sfb_open) plus CURPOS, a 32-bit byte
; position that the driver gets in place of an LBA and offset (see
; DDC_FINDENT), and advances CURPOS.
;
; Inputs:
;	AH = DDC_READ or DDC_WRITE
;	BX -> SFB
;	CX = byte count
;	DS:DI -> BPB
;	TMP_ES:TMP_DX -> data buffer
;
; Outputs:
;	On success, carry clear, AX = bytes transferred
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, DX, SI, DI, ES
;
; Called by:
;	fsd_read, fsd_write
;
DEFPROC	fsd_xfer,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	dx,[bx].SFB_CURPOS.LW
	mov	si,[bx].SFB_CURPOS.HW
	add	dx,[bx+SFB_HINTCLN]
	adc	si,[bx+SFB_HINTIDX]
	push	bx
	mov	bx,si			; BX:DX = position
	call	dev_xfer		; AX = bytes transferred
	pop	bx
	jc	fx9
	add	[bx].SFB_CURPOS.LW,ax
	adc	[bx].SFB_CURPOS.HW,0	; (carry is clear)
fx9:	ret
ENDPROC	fsd_xfer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_open
;
; The rest of sfb_open, for a file: on a volume without a FAT, the file's
; position on the volume (the 1st dword of its DIRENT's DIR_PAD; see
; DDC_FINDENT) goes in the hint fields that only FAT volumes use (see
; fsd_xfer), and a driver that can change the volume opens the file, giving
; it another position (see DDC_FILEOP); if it can't, the SFB is freed.
;
; Inputs:
;	BX -> new SFB
;	SI:CX = 1st dword of the DIRENT's DIR_PAD
;	DS = DOS
;
; Outputs:
;	Continues in sfb_open (at sfb_opret), with:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, CX
;
; Called by:
;	sfb_open
;
DEFPROC	fsd_open,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	al,[bx].SFB_DRIVE
	call	fsd_vol			; does the volume have a FAT?
	jnc	fop9			; yes (and carry is clear)
	mov	[bx+SFB_HINTCLN],cx
	mov	[bx+SFB_HINTIDX],si
	jz	fop8			; the driver can't change it (CD-ROM)
	mov	cl,[bx].SFB_MODE
	and	cx,(NOT MODE_CREATE) AND 0FFh
	mov	ah,DOS_HDL_OPEN
	call	fsd_sfbreq		; the driver opens the file
	jnc	fop9
	sub	cx,cx
	mov	[bx].SFB_REFS,cl	; free the SFB (see sfb_close)
	mov	[bx].SFB_DEVICE._OFF,cx
	mov	[bx].SFB_DEVICE._SEG,cx
	stc
	jmp	short fop9
fop8:	clc
fop9:	jmp	sfb_opret
ENDPROC	fsd_open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_close
;
; The rest of sfb_close, for a file, which continues at sfb_clfat unless a
; driver that can change the file's volume has it open, in which case the
; driver closes the file (see DDC_FILEOP), with its time and date, if they
; were set (see hdl_time).
;
; Inputs:
;	AL = drive #
;	BX -> SFB
;	DX = 0
;	DS = DOS
;
; Outputs:
;	Continues in sfb_close (at sfb_clret), with:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX
;
; Called by:
;	sfb_close
;
DEFPROC	fsd_close,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	call	fsd_vol			; does the volume have a FAT?
	jnc	fcl8			; yes
	jz	fcl8			; the driver can't change it (CD-ROM)
	test	[bx].SFB_FLAGS,SFBF_DTSET
	jnz	fcl1			; the time and date were set
	sub	ax,ax
	mov	[bx].SFB_TIME,ax	; so that the driver leaves them alone
	mov	[bx].SFB_DATE,ax
fcl1:	mov	ah,DOS_HDL_CLOSE
	call	fsd_sfbreq		; the driver closes the file
	jmp	sfb_clret
fcl8:	jmp	sfb_clfat
ENDPROC	fsd_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_time
;
; The rest of hdl_time, for setting a file's time and date, which continues
; at hdl_tmfat (which sets them for the close) unless the file is on a volume
; whose driver can't change it (eg, a CD-ROM).
;
; Inputs:
;	AL = drive #
;	BX -> SFB
;	CX = time, DX = date
;
; Outputs:
;	Continues in hdl_time (at hdl_tmfat, or hdl_tmerr with carry set and
;	AX = ERR_ACCDENIED)
;
; Modifies:
;	AX
;
; Called by:
;	hdl_time
;
DEFPROC	fsd_time,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	call	fsd_vol			; does the volume have a FAT?
	jnc	ftm9			; yes
	jnz	ftm9			; no, but its driver can change it
	mov	ax,ERR_ACCDENIED
	stc
	jmp	hdl_tmerr
ftm9:	jmp	hdl_tmfat
ENDPROC	fsd_time

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_create
;
; The rest of sfb_create, for a filename (not an FCB), which continues at
; sfb_crfat unless the name's volume has a driver that can change it, in
; which case the driver creates the file, or truncates a file that can be
; changed (see chk_dirent), and sfb_create opens it (at sfb_cropen).
;
; Inputs:
;	BL = attributes
;	DS:SI -> name
;	SS:SP -> saved AX (AH = name type), ES, DS, and SI (see sfb_create)
;
; Outputs:
;	Continues in sfb_create (at sfb_crfat, sfb_cropen, or sfb_crfail
;	with carry set and AX = error code)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	sfb_create
;
DEFPROC	fsd_create,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	pop	ax
	push	ax
	test	ah,ah			; is it a filename?
	jnz	fcr8			; no (FCBs can't change these volumes)
	call	fsd_drive		; can the name's volume be changed?
	jnc	fcr8			; no, it has a FAT
	jz	fcr8			; no, its driver can't change it
	sub	ax,ax			; AH = 0 (filename), AL = 0 (attrs)
	call	chk_filename		; does the file already exist?
	jnc	fcr1			; yes
	cmp	ax,ERR_NOFILE		; no, but was the name valid?
	stc
	jne	fcr9			; no
	call	fsd_name		; can a file have the name?
	jc	fcr9			; no
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	si,[scb_active]
	add	si,SCB_FILENAME+1	; DS:SI -> name (as a DIRENT)
	jmp	short fcr2
fcr1:	call	chk_entry		; can the file be truncated?
	jc	fcr9			; no
fcr2:	mov	cl,bl
	mov	ch,0			; CX = attributes
	mov	ah,DOS_HDL_CREATE
	call	fsd_change		; the driver creates the file
	jc	fcr9
	jmp	sfb_cropen
fcr8:	jmp	sfb_crfat
fcr9:	jmp	sfb_crfail
ENDPROC	fsd_create

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_mkdir (REG_AH = 39h)
;
; Creates a directory on a volume whose driver can change it (see
; DDC_FILEOP); for any other volume, dsk_mkdir does it.  Its fsd_chg and
; fsd_ret labels are the end of every DOS function here: fsd_chg has the
; driver make a change (see fsd_change), and fsd_ret returns the result.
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
;	FUNCTBL, fsd_attr (via fsd_chg, via fsd_ret), fsd_delete (via fsd_chg,
;	via fsd_ret), fsd_rename (via fsd_ret), fsd_rmdir (via fsd_chg, via
;	fsd_ret)
;
DEFPROC	fsd_mkdir,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	mov	bx,offset dsk_mkdir
	call	fsd_path		; (returns only if a driver changes it)
	LOCK_SCB
	call	fsd_dirpath		; BX -> SCB, ES = DOS
	jc	fsd_ret
	push	es
	pop	ds
	lea	si,[bx].SCB_FILENAME+1	; DS:SI -> name (as a DIRENT)
	mov	ah,DOS_DSK_MKDIR
	DEFLBL	fsd_chg,near
	call	fsd_change		; the driver makes the change
	DEFLBL	fsd_ret,near
	jnc	fmk9
	mov	[bp].REG_AX,ax
fmk9:	UNLOCK_SCB_RET
ENDPROC	fsd_mkdir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_rmdir (REG_AH = 3Ah)
;
; Removes a directory from a volume whose driver can change it (see
; DDC_FILEOP), unless it's a session's current directory (the driver checks
; that it's empty); for any other volume, dsk_rmdir does it.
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
; Called by:
;	FUNCTBL
;
DEFPROC	fsd_rmdir,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	mov	bx,offset dsk_rmdir
	call	fsd_path		; (returns only if a driver changes it)
	LOCK_SCB
	X32I	<mov [cwd_cln],0>,0	; (a removed directory's ID is reused)
	call	fsd_dirpath		; DL = drive #, DI -> BPB, ES = DOS
	jc	frm9
	mov	ax,-1
	mov	bl,DIRATTR_SUBDIR
	call	get_dirent		; DS:SI -> DIRENT
	jc	frm8
	mov	cx,[si].DIR_CLN		; CX = directory
	mov	bx,cs:[scb_table]._OFF
frm1:	push	bx
	mov	al,dl			; AL = drive #
	call	get_cdir		; BX -> session's current directory
	cmp	cs:[bx],cx		; is it the directory?
	pop	bx
	mov	ax,ERR_CURDIR
	stc
	je	frm9			; yes
	add	bx,size SCB
	cmp	bx,cs:[scb_table]._SEG
	jb	frm1
	mov	ah,DOS_DSK_RMDIR
	jmp	fsd_chg
frm8:	cmp	ax,ERR_NOFILE		; is there no such directory?
	stc
	jne	frm9			; no, it's another error
	mov	ax,ERR_NOPATH
frm9:	jmp	fsd_ret
ENDPROC	fsd_rmdir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_delete (REG_AH = 41h)
;
; Deletes a file from a volume whose driver can change it (see DDC_FILEOP),
; if the file can be changed (see chk_dirent); for any other volume,
; dsk_delete does it.
;
; Inputs:
;	REG_DS:REG_DX -> name of file
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	FUNCTBL
;
DEFPROC	fsd_delete,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	mov	bx,offset dsk_delete
	call	fsd_path		; (returns only if a driver changes it)
	LOCK_SCB
	call	fsd_file		; DS:SI -> DIRENT, AL = drive #
	jc	fdl9
	call	chk_entry		; can the file be deleted?
	jc	fdl9			; no
	mov	ah,DOS_DSK_DELETE
	jmp	fsd_chg
fdl9:	jmp	fsd_ret
ENDPROC	fsd_delete

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_attr (REG_AH = 43h)
;
; Sets the attributes of a file or directory on a volume whose driver can
; change it (see DDC_FILEOP); for anything else (including getting them, from
; the DIRENTs that the driver supplies), dsk_attr does it.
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
;	FUNCTBL
;
DEFPROC	fsd_attr,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	mov	bx,offset dsk_attr
	cmp	byte ptr [bp].REG_AL,1	; setting attributes?
	jne	fa8			; no
	call	fsd_path		; (returns only if a driver changes it)
	LOCK_SCB
	call	fsd_file		; DS:SI -> DIRENT
	jc	fa9
	mov	cx,[bp].REG_CX
	and	cx,DIRATTR_SET		; CX = attributes (that can be set)
	mov	ah,DOS_DSK_SETATTR SHR 8
	jmp	fsd_chg
fa8:	jmp	bx
fa9:	jmp	fsd_ret
ENDPROC	fsd_attr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_rename (REG_AH = 56h)
;
; Renames (or moves) a file or directory on a volume whose driver can change
; it (see DDC_FILEOP), as dsk_rename does on any other volume: the new name
; must be on the same volume, it must not exist, and a file must not be open.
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
;	FUNCTBL
;
DEFPROC	fsd_rename,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	mov	bx,offset dsk_rename
	call	fsd_path		; (returns only if a driver changes it)
	LOCK_SCB
	X32I	<mov [cwd_cln],0>,0	; a renamed directory has a new path
	mov	si,di
	mov	ds,[bp].REG_ES		; DS:SI -> new name
	ASSUME	DS:NOTHING
	sub	ax,ax			; AH = 0 (filename), AL = 0 (attrs)
	call	chk_filename		; does the new name already exist?
	jc	frn1			; no
	mov	ax,ERR_ACCDENIED
	stc
	jmp	short frn9
frn1:	cmp	ax,ERR_NOFILE		; but was the new name valid?
	stc
	jne	frn9			; no
	call	fsd_name		; can a file have the name?
	jc	frn9			; no
;
; Save the new directory, drive #, and name (from SCB_DIRCLN and SCB_FILENAME)
; on the stack, since the next chk_filename call will overwrite them.
;
	mov	bx,cs:[scb_active]
	lea	si,[bx].SCB_DIRCLN + size SCB_FILENAME + CLN_SIZE
	mov	cx,(size SCB_FILENAME + CLN_SIZE) SHR 1
frn2:	dec	si
	dec	si
	push	word ptr cs:[si]
	loop	frn2
	call	fsd_file		; DS:SI -> DIRENT, AL = drive #
	jc	frn8
	mov	di,sp			; SS:DI -> new directory, drive #, etc
	cmp	al,ss:[di+CLN_SIZE]	; same drive?
	mov	ax,ERR_NOTSAME
	jne	frn7			; no
	mov	al,ERR_ACCDENIED
	test	[si].DIR_ATTR,DIRATTR_VOLUME
	jnz	frn7			; it's a volume label
	cmp	[si].DIR_NAME,'.'	; is it "." or ".."?
	je	frn7			; yes
	test	[si].DIR_ATTR,DIRATTR_SUBDIR
	jnz	frn3			; directories have no open file SFB
	mov	bl,MODE_ACC_RW
	mov	al,ss:[di+CLN_SIZE]
	call	sfb_chkopen		; is the file open?
	jc	frn8			; yes
frn3:	mov	al,ss:[di+CLN_SIZE]	; AL = drive #
	mov	ah,DOS_DSK_RENAME
	mov	dx,ss:[di]		; DX = new directory
	push	ss
	pop	es
	add	di,CLN_SIZE+1		; ES:DI -> new name
	mov	bx,cs:[scb_active]
	mov	bx,cs:[bx].SCB_DIRCLN	; BX = existing directory
	call	fsd_request		; the driver renames it
	jmp	short frn8
frn7:	stc
frn8:	mov	cx,(size SCB_FILENAME + CLN_SIZE) SHR 1
frn8a:	pop	dx			; discard the saved name
	loop	frn8a			; (without affecting carry)
frn9:	jmp	fsd_ret
ENDPROC	fsd_rename

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_path
;
; Starts each DOS function here: if the path at REG_DS:REG_DX isn't on a
; volume whose driver can change it, it goes to the DOS function's own
; version instead of returning (with every register it got from dos_func).
;
; Inputs:
;	BX -> the DOS function's own version
;	DX = REG_DX
;	DS = ES = DOS
;
; Outputs:
;	Returns only if the path's volume has a driver that can change it
;
; Modifies:
;	None (but if it doesn't return, its caller's BX)
;
; Called by:
;	fsd_attr, fsd_delete, fsd_mkdir, fsd_rename, fsd_rmdir
;
DEFPROC	fsd_path,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	push	ax
	push	si
	push	ds
	mov	si,dx
	mov	ds,[bp].REG_DS		; DS:SI -> path
	ASSUME	DS:NOTHING
	call	fsd_drive		; can the path's volume be changed?
	pop	ds
	ASSUME	DS:DOS
	pop	si
	pop	ax
	jnc	fpt8			; no, it has a FAT
	jz	fpt8			; no, its driver can't change it
	ret
fpt8:	inc	sp			; discard our return address
	inc	sp
	jmp	bx
ENDPROC	fsd_path

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_drive
;
; The same as fsd_vol, for the drive that a path starts with (or the current
; drive), without parsing the rest of the path.  Anything that isn't a drive
; is treated as having a FAT, so the DOS function's own version reports it.
;
; Inputs:
;	DS:SI -> path
;
; Outputs:
;	Same as fsd_vol
;
; Modifies:
;	AX
;
; Called by:
;	fsd_create, fsd_path
;
DEFPROC	fsd_drive,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	ax,[si]			; AL = 1st character, AH = 2nd
	and	al,NOT 20h		; (upper-case)
	sub	al,'A'			; AL = drive # (if AH is a colon)
	cmp	ah,':'			; does the path start with a drive?
	je	fdr1			; yes
	push	bx
	mov	bx,cs:[scb_active]
	mov	al,cs:[bx].SCB_CURDRV	; AL = current drive #
	pop	bx
fdr1:	cmp	al,cs:[bpb_total]	; is it a drive?
	jb	fsd_vol			; yes
	ret				; no (carry clear)
ENDPROC	fsd_drive

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_vol
;
; Checks whether a drive's volume has a FAT, and if not, whether its driver
; can change it (ie, has DDATTR_OPEN; see DDC_FILEOP).  A BPB that hasn't
; been built yet has no FAT.
;
; Inputs:
;	AL = drive #
;
; Outputs:
;	If the volume has a FAT, carry clear
;	Otherwise, carry set, and ZF set if its driver can't change it
;
; Modifies:
;	None
;
; Called by:
;	fsd_close, fsd_drive, fsd_open, fsd_time
;
DEFPROC	fsd_vol,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	ax
	push	bx
	push	es
	mov	ah,size BPBEX
	mul	ah
	xchg	bx,ax
	add	bx,cs:[bpb_table]._OFF	; BX -> BPB
	cmp	cs:[bx].BPB_FATS,1	; does the volume have a FAT?
	jnc	fv9			; yes (and carry is clear)
	les	bx,cs:[bx].BPB_DEVICE	; ES:BX -> driver
	test	byte ptr es:[bx].DDH_ATTR+1,DDATTR_OPEN SHR 8
	stc				; (ZF set if it can't change it)
fv9:	pop	es
	pop	bx
	pop	ax
	ret
ENDPROC	fsd_vol

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_file
;
; Finds the DIRENT for the filename at REG_DS:REG_DX (see chk_filename).
;
; Inputs:
;	REG_DS:REG_DX -> filename
;
; Outputs:
;	Same as chk_filename
;
; Modifies:
;	AX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	fsd_attr, fsd_delete, fsd_rename
;
DEFPROC	fsd_file,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	si,[bp].REG_DX
	mov	ds,[bp].REG_DS		; DS:SI -> filename
	sub	ax,ax			; AH = 0 (filename), AL = 0 (attrs)
	jmp	chk_filename
ENDPROC	fsd_file

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_dirpath
;
; Parses the path at REG_DS:REG_DX for fsd_mkdir or fsd_rmdir, whose final
; name can't be blank, ".", or ".." (as in chk_dirname).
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
;	fsd_mkdir, fsd_rmdir
;
DEFPROC	fsd_dirpath,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	call	get_dirpath		; DL = drive #, DI -> BPB
	jc	fdp9
	call	fsd_name		; can a directory have the name?
	jnc	fdp9			; yes
	mov	al,ERR_ACCDENIED	; (even if it's blank)
fdp9:	ret
ENDPROC	fsd_dirpath

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_name
;
; Checks that the name in SCB_FILENAME (eg, for a new file) isn't blank, ".",
; or "..".
;
; Inputs:
;	SCB_FILENAME = drive # and name
;
; Outputs:
;	If the name can be given, carry clear
;	Otherwise, carry set, AX = ERR_NOPATH (blank) or ERR_ACCDENIED
;
; Modifies:
;	AX
;
; Called by:
;	fsd_create, fsd_dirpath, fsd_rename
;
DEFPROC	fsd_name,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	mov	bx,cs:[scb_active]
	mov	bl,cs:[bx].SCB_FILENAME+1
	mov	ax,ERR_NOPATH
	cmp	bl,' '			; is the name blank?
	je	fnm8			; yes
	mov	al,ERR_ACCDENIED
	IFDEF	DOS32
	cmp	bl,LFN_MARK		; an LFN (only FAT volumes have them)?
	je	fnm8			; yes
	ENDIF
	cmp	bl,'.'			; is it "." or ".."?
	clc
	jne	fnm9			; no
fnm8:	stc
fnm9:	pop	bx
	ret
ENDPROC	fsd_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_sfbreq
;
; Asks the driver to open or close an SFB's file (see DDC_FILEOP), with a copy
; of the SFB's DIRENT whose DIR_PAD has the file's position on the volume
; (from the SFB's hint fields, which get the position the driver returns).
;
; Inputs:
;	AH = DOS_HDL_OPEN or DOS_HDL_CLOSE
;	BX -> SFB
;	CX = MODE_* (for DOS_HDL_OPEN)
;	DS = DOS
;
; Outputs:
;	Same as fsd_request
;
; Modifies:
;	AX
;
; Called by:
;	fsd_close, fsd_open
;
DEFPROC	fsd_sfbreq,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	cx
	push	dx
	push	si
	push	di
	push	es
	push	ds
	pop	es
	ASSUME	ES:DOS
	push	cx
	mov	si,bx			; DS:SI -> SFB (a superset of DIRENT)
	mov	di,offset fsd_dirent
	mov	cx,size DIRENT SHR 1
	rep	movsw			; copy the DIRENT
	pop	cx
	mov	si,offset fsd_dirent	; DS:SI -> the copy
	mov	dx,[bx+SFB_HINTCLN]
	mov	word ptr [si].DIR_PAD,dx
	mov	dx,[bx+SFB_HINTIDX]
	mov	word ptr [si].DIR_PAD+2,dx
	mov	al,[bx].SFB_DRIVE
	push	bx
	mov	bx,[bx].SFB_DIRCLN	; BX = directory
	call	fsd_request
	pop	bx
	mov	dx,word ptr [si].DIR_PAD
	mov	[bx+SFB_HINTCLN],dx
	mov	dx,word ptr [si].DIR_PAD+2
	mov	[bx+SFB_HINTIDX],dx
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	pop	si
	pop	dx
	pop	cx
	ret
ENDPROC	fsd_sfbreq

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_change
;
; The same as fsd_request, for a name in the directory and on the drive that
; the active SCB's SCB_DIRCLN and SCB_FILENAME hold (eg, from chk_filename).
;
; Inputs:
;	AH = DOS function
;	CX = attributes (for DOS_HDL_CREATE or 43h)
;	DS:SI -> DIRENT
;
; Outputs:
;	Same as fsd_request
;
; Modifies:
;	AX, BX
;
; Called by:
;	fsd_create, fsd_mkdir (also via fsd_chg)
;
DEFPROC	fsd_change,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	bx,cs:[scb_active]
	mov	al,cs:[bx].SCB_FILENAME	; AL = drive #
	mov	bx,cs:[bx].SCB_DIRCLN	; BX = directory
ENDPROC	fsd_change			; (falls into fsd_request)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fsd_request
;
; Builds a DDC_FILEOP request packet (DDPRW) on the stack and calls the
; driver of a volume without a FAT; unlike dev_request, an error isn't a hard
; error, since its code is already a DOS error code (eg, ERR_NOFILE).
;
; Inputs:
;	AL = drive #
;	AH = DOS function (DDP_CODE)
;	BX = directory (DDPRW_LBA)
;	CX = attributes or MODE_* (DDPRW_LENGTH)
;	DX = new directory (DDP_CONTEXT, for DOS_DSK_RENAME)
;	DS:SI -> DIRENT (DDPRW_ADDR)
;	ES:DI -> new name (DDP_PTR, for DOS_DSK_RENAME)
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, BX, DX, ES
;
; Called by:
;	fsd_change (falls into it), fsd_rename, fsd_sfbreq
;
DEFPROC	fsd_request,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bp
	sub	sp,DDP_MAXSIZE
	mov	bp,sp			; packet created on stack
	DBGINIT	STRUCT,[bp],DDP
	mov	[bp].DDP_LEN,size DDPRW
	mov	[bp].DDP_STATUS,0
	mov	[bp].DDP_CODE,ah
	mov	ah,DDC_FILEOP
	mov	word ptr [bp].DDP_UNIT,ax; set DDP_UNIT (AL) and DDP_CMD (AH)
	mov	[bp].DDP_CONTEXT,dx
	mov	[bp].DDP_PTR._OFF,di
	mov	[bp].DDP_PTR._SEG,es
	mov	[bp].DDPRW_ADDR._OFF,si
	mov	[bp].DDPRW_ADDR._SEG,ds
	mov	[bp].DDPRW_LBA,bx
	mov	[bp].DDPRW_LENGTH,cx
	mov	ah,size BPBEX		; AL still contains the drive #
	mul	ah
	add	ax,cs:[bpb_table]._OFF
	xchg	bx,ax			; BX -> BPB
	mov	[bp].DDPRW_BPB._OFF,bx
	mov	ax,cs:[dos_data]
	mov	[bp].DDPRW_BPB._SEG,ax
	les	bx,cs:[bx].BPB_DEVICE	; ES:BX -> driver
	push	es			; create far pointer to DDH_REQUEST
	push	es:[bx].DDH_REQUEST	; at [bp-4]
	push	ss
	pop	es
	mov	bx,bp			; ES:BX -> packet
	push	cx			; (see dev_request)
	push	si
	push	di
	push	bp
	push	ds
	call	dword ptr [bp-4]	; far call to DDH_REQUEST
	pop	ds
	pop	bp
	pop	di
	pop	si
	pop	cx
	mov	ax,[bp].DDP_STATUS
	add	sp,DDP_MAXSIZE + 4	; discard the packet and the driver
	pop	bp
	shl	ah,1			; carry set if DDSTAT_ERROR
	mov	ah,0			; AX = error code (if any)
	ret
ENDPROC	fsd_request

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; drv_type
;
; Asks a drive's driver for the drive's type, with an IOCTL_GETPART that has
; room for only one byte, which is all that a diskette driver stores (see
; ddfdd_ioctl; a hard disk's needs more, and stores nothing).  The request
; doesn't need a disk in the drive, and whatever a driver does with it (eg,
; return an error), the byte stays zero unless the driver stores a type.
;
; Inputs:
;	AL = drive # (0 for A:)
;	ES:DI -> the drive's driver
;
; Outputs:
;	AX = drive type (zero if none)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	item_query
;
DEFPROC	drv_type,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	si
	push	ds
	sub	cx,cx
	push	cx			; the type (zero, so far)
	mov	si,sp
	push	ss
	pop	ds			; DS:SI -> where the type goes
	inc	cx			; CX = room for one byte
	mov	ah,DDC_IOCTLIN		; (AL = the unit, which is the drive #)
	mov	dh,IOCTL_GETPART	; (a block device's code goes in DH)
	call	dev_request
	pop	ax			; AX = the type
	pop	ds
	pop	si
	ret
ENDPROC	drv_type

DOS	ends

	end
