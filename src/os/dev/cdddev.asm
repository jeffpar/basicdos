;
; BASIC-DOS CD-ROM Drive (CDD) Device Driver
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This driver supports a CD-ROM drive, which becomes the drive after any
; hard disk volumes, using a CD-ROM controller driver (CDC, which must be
; loaded first) to read the disc (see CDCX in cdc.inc).  Its volume has no
; FAT (BPB_FATS is zero), so the driver supplies the volume's DIRENTs itself
; (see DDC_FINDENT in dev.inc), from the disc's ISO 9660 or High Sierra file
; system, and the volume is read-only.
;
; CDC has no sector buffer: it reads each 2K sector as a stream of bytes (see
; rd_start), of which we keep only the bytes we want (eg, a file's whole
; sectors go straight to the caller's buffer).  But we have one (cd_buf), for
; reads of part of a sector (see ddcdd_read).
;
; A directory (the "cluster" in a subdirectory's DIRENT) is its path table
; number minus 1, so the root is 0, as it is on a FAT volume.  And since the
; path table lists every directory's subdirectories in the same order as the
; directory's records, a directory's Nth subdirectory is its 1st child in the
; path table plus N (see set_dir and get_ent).
;
	BIOSAPI equ 1
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	cdc.inc

DEV	group	CODE,DATA

CODE	segment para public 'CODE'

	public	CDD
CDD 	DDH	<offset DEV:ddcdd_end+16,,DDATTR_COLON+DDATTR_BLOCK,offset ddcdd_init,-1,2020202020444443h>

CD_CLUSLOG2	equ	4		; log2 of sectors per "cluster"
SIG_LEN		equ	6		; length of a descriptor's signature
;
; Volume descriptor fields (ISO 9660 offsets; High Sierra's are 8 more).
;
PVD_LBA		equ	16		; the primary volume descriptor's LBA
PVD_LABEL	equ	40		; volume identifier
PVD_VOLSECS	equ	80		; volume space size (logical blocks)
PVD_BLKSIZE	equ	128		; logical block size (bytes)
PVD_PTSIZE	equ	132		; path table size (bytes)
PVD_PTLBA	equ	140		; (type L) path table's block
;
; Directory record fields (the flags are at cd_flags).
;
DR_LEN		equ	0		; record length
DR_XATTR	equ	1		; extended attribute record length
DR_EXTENT	equ	2		; 1st logical block
DR_SIZE		equ	10		; data length
DR_DATE		equ	18		; year-1900, month, day, hour, min, sec
DR_NAMELEN	equ	32		; name length
DR_NAME		equ	33		; name

DRF_HIDDEN	equ	01h		; flags: hidden ("existence") file
DRF_DIR		equ	02h		; flags: directory
DRF_ASSOC	equ	04h		; flags: associated file

ATTR_HSV	equ	DIRATTR_HIDDEN OR DIRATTR_SYSTEM OR DIRATTR_VOLUME

	DEFPTR	cd_ddp			; request packet (see ddcdd_req)
	DEFPTR	cdc_start		; CDC driver's CDCX_START entry
	DEFPTR	cdc_xfer		; CDC driver's CDCX_XFER entry
	DEFPTR	cdc_end			; CDC driver's CDCX_END entry
	DEFPTR	cdc_status		; CDC driver's CDCX_STATUS entry
	DEFLONG	cd_lba,0		; LBA of the sector being read
	DEFLONG	cb_lba,-1		; LBA of the sector in cd_buf
	DEFLONG	dc_lba,0		; current directory's 1st block
	DEFLONG	pt_lba,0		; path table's 1st block
	DEFWORD	mc_tick,-1		; tick of the last good media check
	DEFWORD	pt_len,0		; path table's length (bytes)
	DEFWORD	cd_left,0		; bytes of the sector not read yet
	DEFWORD	dc_id,-1		; current directory (-1 if none)
	DEFWORD	dc_secs,0		; its length (sectors)
	DEFWORD	dc_par,0		; its parent
	DEFWORD	dc_kid,0		; its 1st subdirectory
	DEFWORD	fd_num,0		; 1st DIRENT # wanted (see ddcdd_find)
	DEFWORD	rh_num,0		; DIRENT # of the next record to read
	DEFWORD	rh_sec,0		; its sector (in the directory)
	DEFWORD	rh_off,0		; its offset (in the sector)
	DEFWORD	rh_kids,0		; # subdirectories before it
	DEFBYTE	mc_new,0		; nonzero if the disc may have changed
	DEFBYTE	cd_byte,0		; byte read (see rd_byte)
	DEFBYTE	cd_hs,0			; 8 for High Sierra, 0 for ISO 9660
	DEFBYTE	cd_flags,25		; offset of a directory record's flags
	DEFBYTE	cd_shift,0		; log2(CD_SECBYTES / block size)
	DEFBYTE	cd_label,' ',11		; volume label
	DEFBYTE	cd_pat,0,12		; name and attributes to match
	DEFBYTE	cd_rec,0,DR_NAME	; record (or other data) being read
	DEFBYTE	sig_iso,<1,"CD001">	; ISO 9660 volume descriptor
	DEFBYTE	sig_hs,<1,"CDROM">	; High Sierra volume descriptor
;
; The primary volume descriptor fields that ddcdd_buildbpb reads: each one's
; offset (for ISO 9660), where it goes, and its length.
;
	even
	DEFLBL	pvd_fields,word
	dw	PVD_LABEL,offset cd_label,size cd_label
	dw	PVD_VOLSECS,offset cd_rec,4
	dw	PVD_BLKSIZE,offset cd_rec+8,2
	dw	PVD_PTSIZE,offset cd_rec+4,4
	dw	PVD_PTLBA,offset pt_lba,4
PVD_NFIELDS	equ	5

        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdd_req
;
; Driver request: saves the request packet (in cd_ddp) and calls the handler
; for the request, if any, which returns carry set and AL = DDERR_* error
; code if the request fails.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	DDP updated
;
; Modifies:
;	Any
;
; Called by:
;	ddcdd_init (sets DDH_REQUEST)
;
DEFPROC	ddcdd_req,far
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[cd_ddp]._OFF,bx
	mov	[cd_ddp]._SEG,es
	mov	al,es:[bx].DDP_CMD
	mov	si,offset ddcdd_read
	cmp	al,DDC_READ
	je	dq1
	mov	si,offset ddcdd_find
	cmp	al,DDC_FINDENT
	je	dq1
	mov	si,offset ddcdd_mediachk
	cmp	al,DDC_MEDIACHK
	je	dq1
	mov	si,offset ddcdd_buildbpb
	cmp	al,DDC_BUILDBPB
	je	dq1
	mov	al,DDERR_UNKCMD		; no other request is supported
	stc
	jmp	short dq2
dq1:	call	si			; AL = error code if carry set
dq2:	mov	ah,DDSTAT_ERROR SHR 8
	jc	dq9
	mov	ax,DDSTAT_DONE
dq9:	les	di,[cd_ddp]
	mov	es:[di].DDP_STATUS,ax
	ret
ENDPROC	ddcdd_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdd_mediachk
;
; Asks the CDC driver whether the drive is ready (and whether the disc has
; changed); if the drive is ready, the media is unchanged, unless the BPB
; hasn't been built yet.
;
; DOS asks before every read, and asking the drive takes a command, so if the
; drive was ready earlier in the same timer tick, we don't ask it again.  Only
; PCjs can change a disc that quickly, and since that matters most when a file
; is looked up, ddcdd_find always asks (and mc_new tells us what it found).
;
; Inputs:
;	cd_ddp -> DDPRW
;
; Outputs:
;	If carry clear, DDP_CONTEXT contains the MC (media check) status code
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DX, DI, ES
;
; Called by:
;	ddcdd_req
;
DEFPROC	ddcdd_mediachk
	mov	ah,TIME_GETTICKS
	int	INT_TIME		; DX = low word of the tick count
	mov	ax,MC_UNCHANGED
	cmp	dx,[mc_tick]		; was it ready earlier in this tick?
	je	mc1			; yes
	call	[cdc_status]		; AX = MC_UNCHANGED or MC_CHANGED
	jc	mc9
	mov	[mc_tick],dx
mc1:	les	di,[cd_ddp]
	cmp	[mc_new],0		; did we already find a new disc?
	mov	[mc_new],0
	jne	mc7			; yes
	cmp	ax,MC_CHANGED		; has the disc changed?
	je	mc8			; yes
	les	di,es:[di].DDPRW_BPB	; ES:DI -> BPB
	cmp	es:[di].BPB_SECBYTES,0	; has the BPB been built yet?
	les	di,[cd_ddp]
	jne	mc8			; yes
mc7:	mov	ax,MC_CHANGED
mc8:	mov	es:[di].DDP_CONTEXT,ax
	clc
mc9:	ret
ENDPROC	ddcdd_mediachk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdd_buildbpb
;
; Reads the disc's volume descriptor (ISO 9660 or High Sierra), and builds a
; BPB for a volume without a FAT: 2K sectors (whatever the volume's logical
; block size: 512, 1024, or 2048 bytes; see cd_shift), a "cluster" of 16
; sectors (so that a cluster count fits in 16 bits for any CD-ROM file,
; directory, or disc; eg, see DIR's totals), and no free space.
;
; Inputs:
;	cd_ddp -> DDPRW (in particular, DDPRW_BPB -> BPB)
;
; Outputs:
;	If carry clear, the BPB is built (and its BPB_SECBYTES is nonzero)
;	If carry set, AL = DDERR_* error code (and BPB_SECBYTES is zero)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ddcdd_find, ddcdd_req
;
DEFPROC	ddcdd_buildbpb
	mov	ax,-1
	mov	[dc_id],ax		; forget the current directory
	mov	[cb_lba].HW,ax		; and the sector in cd_buf
	les	di,[cd_ddp]
	mov	al,es:[di].DDP_UNIT	; AL = drive #
	les	di,es:[di].DDPRW_BPB	; ES:DI -> BPB
	mov	es:[di].BPB_DRIVE,al
	add	di,BPB_SECBYTES
	mov	cx,BPB_LARGESECS + 4 - BPB_SECBYTES
	mov	al,0
	rep	stosb			; zero BPB_SECBYTES (invalid) on
	mov	[cd_lba].LW,PVD_LBA
	mov	[cd_lba].HW,0
	call	rd_start
	jc	bb9
	push	ds
	pop	es
	mov	di,offset cd_rec
	mov	cx,16
	call	rd_copy			; read the descriptor's signatures
	jc	bb9
	mov	bx,(25 SHL 8) OR 0	; ISO 9660: flags at 25, no PVD bias
	mov	si,offset sig_iso
	mov	di,offset cd_rec
	mov	cx,SIG_LEN
	repe	cmpsb
	je	bb1
	mov	bx,(24 SHL 8) OR 8	; High Sierra: flags at 24, bias 8
	mov	si,offset sig_hs
	mov	di,offset cd_rec+8
	mov	cx,SIG_LEN
	repe	cmpsb
	je	bb1
	call	rd_end			; neither, so the media is unknown
bb0:	mov	al,DDERR_UNKMEDIA
	stc
bb9:	ret
;
; Read the label, the volume's # blocks, the block size, and the path table's
; length and 1st block (see pvd_fields).  Note that an error from any of the
; rd_* functions means that the sector has already been read (or the read
; failed).
;
bb1:	mov	word ptr [cd_hs],bx	; set cd_hs and cd_flags
	mov	bh,0			; BX = PVD bias
	mov	si,offset pvd_fields
bb2:	lodsw
	add	ax,bx			; AX = field's offset
	mov	di,[si]			; DI -> where it goes
	mov	cx,[si+2]		; CX = its length
	add	si,4
	call	rd_field
	jc	bb9
	cmp	si,offset pvd_fields + PVD_NFIELDS * 6
	jb	bb2
	call	rd_end
	jc	bb9
	cmp	word ptr [cd_rec+6],0	; is the path table under 64K?
	jne	bb0			; no, so we don't support it
	mov	ax,word ptr [cd_rec+4]
	mov	[pt_len],ax
;
; Convert the logical block size to cd_shift, the # of times a block # must
; be shifted right to make it a sector #.
;
	mov	ax,word ptr [cd_rec+8]	; AX = logical block size
	sub	cx,cx
bb2a:	cmp	ax,CD_SECBYTES		; is it a sector now?
	je	bb2b			; yes
	shl	ax,1
	inc	cx
	cmp	cl,2			; is it 512 bytes or more?
	jbe	bb2a			; so far
	jmp	bb0			; no, so we don't support it
bb2b:	mov	[cd_shift],cl
	les	di,[cd_ddp]
	les	di,es:[di].DDPRW_BPB	; ES:DI -> BPB again
	mov	ax,word ptr [cd_rec]
	mov	dx,word ptr [cd_rec+2]	; DX:AX = volume's # blocks
	call	cd_scale		; DX:AX = volume's # sectors
	mov	es:[di].BPB_LARGESECS.LW,ax
	mov	es:[di].BPB_LARGESECS.HW,dx
	mov	cx,CD_CLUSLOG2
bb3:	shr	dx,1
	rcr	ax,1
	loop	bb3
	mov	es:[di].BPB_CLUSTERS,ax	; AX = # of "clusters"
	mov	es:[di].BPB_FREECLNS,cx	; no free space (CX is zero)
	mov	es:[di].BPB_CLUSSECS,1 SHL CD_CLUSLOG2
	mov	es:[di].BPB_CLUSLOG2,CD_CLUSLOG2
	mov	es:[di].BPB_CLUSBYTES,CD_SECBYTES SHL CD_CLUSLOG2
	mov	es:[di].BPB_MEDIA,MEDIA_HARD
	mov	es:[di].BPB_SECBYTES,CD_SECBYTES ; the BPB is valid now
	clc
	ret
ENDPROC	ddcdd_buildbpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdd_read
;
; Reads DDPRW_LENGTH bytes at the volume's byte position DDPRW_LBA:DDPRW_OFFSET
; (see DDC_FINDENT in dev.inc) into DDPRW_ADDR, advancing all three as each
; sector is read, so that a RETRY resumes at the sector that failed.
;
; A whole sector goes straight to the caller's buffer, but part of a sector
; comes from cd_buf, so that a series of small reads (eg, a BASIC program's
; GET #) reads each sector from the disc only once.
;
; Inputs:
;	cd_ddp -> DDPRW
;
; Outputs:
;	If carry clear, DDPRW_LENGTH is zero
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ddcdd_req
;
DEFPROC	ddcdd_read
cr1:	les	di,[cd_ddp]		; ES:DI -> DDPRW
	cmp	es:[di].DDPRW_LENGTH,0	; anything (more) to read?
	jne	cr1a			; yes
	ret				; no (and carry is clear)
cr1a:	mov	ax,es:[di].DDPRW_OFFSET
	mov	dx,es:[di].DDPRW_LBA	; DX:AX = position
	mov	bx,ax
	and	bx,CD_SECBYTES-1	; BX = offset within the sector
	mov	cl,11
	shr	ax,cl
	mov	si,dx
	shr	si,cl
	mov	[cd_lba].HW,si
	mov	cl,5
	shl	dx,cl
	or	ax,dx
	mov	[cd_lba].LW,ax		; cd_lba = position / CD_SECBYTES
	mov	cx,CD_SECBYTES
	sub	cx,bx			; CX = bytes left in the sector
	cmp	cx,es:[di].DDPRW_LENGTH
	jbe	cr2
	mov	cx,es:[di].DDPRW_LENGTH
cr2:	les	di,es:[di].DDPRW_ADDR	; ES:DI -> caller's buffer
	push	cx			; save the # of bytes
	test	ch,CD_SECBYTES SHR 8	; a whole sector?
	jz	cr3			; no
	call	rd_sector
	pop	cx
	jc	cr9
	jmp	short cr5
cr3:	push	di
	push	es
	push	ds
	pop	es
	mov	si,offset cd_lba
	mov	di,offset cb_lba
	mov	cx,2
	repe	cmpsw			; is the sector in cd_buf?
	je	cr4			; yes (and carry is clear)
	mov	[cb_lba].HW,-1		; no, and now nothing is
	mov	di,offset cd_buf
	call	rd_sector
	jc	cr4
	mov	si,offset cd_lba
	mov	di,offset cb_lba
	movsw
	movsw				; now it is (and carry is clear)
cr4:	pop	es
	pop	di
	pop	cx
	jc	cr9
	lea	si,cd_buf[bx]
	push	cx
	rep	movsb
	pop	cx
cr5:	les	di,[cd_ddp]
	add	es:[di].DDPRW_ADDR._OFF,cx
	add	es:[di].DDPRW_OFFSET,cx
	adc	es:[di].DDPRW_LBA,0
	sub	es:[di].DDPRW_LENGTH,cx
	jmp	cr1
cr9:	ret
ENDPROC	ddcdd_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdd_find
;
; DDC_FINDENT: finds the next DIRENT in a directory that matches a name and
; attributes (see dev.inc), reading the directory's records from where the
; last request left off (see rh_num), if it's for the same directory and a
; DIRENT # at or after that point.
;
; First, we ask the CDC driver whether the disc has changed, since the media
; check before this request may not have (see ddcdd_mediachk); if it has, we
; rebuild the BPB, and the next media check tells DOS.
;
; Inputs:
;	cd_ddp -> DDPRW
;
; Outputs:
;	If carry clear, DDPRW updated (see dev.inc)
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ddcdd_req
;
DEFPROC	ddcdd_find
	call	[cdc_status]		; AX = MC_UNCHANGED or MC_CHANGED
	jc	fdx
	cmp	ax,MC_CHANGED		; has the disc changed?
	jne	fda			; no
	mov	[mc_new],al		; yes
	call	ddcdd_buildbpb
	jnc	fda
fdx:	ret
fda:	les	di,[cd_ddp]
	mov	bx,es:[di].DDPRW_LBA	; BX = directory
	mov	dx,es:[di].DDPRW_OFFSET	; DX = 1st DIRENT # (or -1 for 0)
	inc	dx
	jz	fd0
	dec	dx
fd0:	mov	[fd_num],dx
	push	ds
	lds	si,es:[di].DDPRW_ADDR	; DS:SI -> name and attributes
	pop	es
	ASSUME	DS:NOTHING
	mov	di,offset cd_pat
	mov	cx,size cd_pat
	rep	movsb
	push	es
	pop	ds
	ASSUME	DS:CODE
	call	set_dir
	jc	fd9
	mov	ax,[fd_num]
	cmp	ax,[rh_num]		; before the last request's end?
	jae	fd1			; no
	call	rh_init			; yes, so start over
fd1:	stc				; start reading the directory
fd2:	call	next_rec		; read the next record
	jc	fd9
	jz	fd9			; there are no more (no match)
	les	di,[cd_ddp]
	les	di,es:[di].DDPRW_ADDR	; ES:DI -> DIRENT buffer
	call	get_ent			; build its DIRENT
	jc	fd9
	mov	ax,[rh_num]		; AX = its DIRENT #
	jz	fd5			; it can't be matched
	cmp	ax,[fd_num]		; is it one of the DIRENTs wanted?
	jb	fd5			; no
	push	ax
	call	chk_ent			; does it match?
	pop	ax
	je	fd7			; yes
fd5:	inc	[rh_num]
	clc				; continue reading it
	jmp	fd2
;
; Found it: return its DIRENT #, and remember where the next record is.
;
fd7:	inc	[rh_num]
	mov	cx,CD_SECBYTES
	sub	cx,[cd_left]
	mov	[rh_off],cx
	push	ax
	call	rd_end
	pop	cx			; CX = DIRENT #
	jc	fd9
	les	di,[cd_ddp]
	mov	es:[di].DDP_CONTEXT,cx
	mov	es:[di].DDPRW_LENGTH,0
fd9:	ret
ENDPROC	ddcdd_find

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; next_rec
;
; Reads the 1st DR_NAME bytes of the current directory's next record into
; cd_rec, starting at rh_sec and rh_off, or continuing with the sector being
; read (and then the directory's next sector).  Note that an error from any
; of the rd_* functions means that the sector has already been read (or the
; read failed).
;
; Inputs:
;	Carry set to start reading at rh_sec and rh_off, clear to continue
;
; Outputs:
;	If carry clear, ZF clear if the record was read (ZF set if there are
;	no more records)
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	ddcdd_find
;
DEFPROC	next_rec
	jnc	nr2			; continue reading the sector
nr1:	mov	ax,[dc_lba].LW
	mov	dx,[dc_lba].HW
	call	cd_scale		; DX:AX = directory's 1st sector
	mov	cx,[rh_sec]
	cmp	cx,[dc_secs]		; past the end of the directory?
	jae	nr8			; yes
	add	ax,cx
	adc	dx,0
	mov	[cd_lba].LW,ax
	mov	[cd_lba].HW,dx
	call	rd_start
	jc	nr9
	mov	cx,[rh_off]
	call	rd_skip			; skip to the next record
	jc	nr9
nr2:	cmp	[cd_left],0		; any more of the sector?
	je	nr3			; no
	call	rd_byte			; AL = record length
	jc	nr9
	test	al,al			; any more records in the sector?
	jnz	nr4			; yes
nr3:	call	rd_end			; finish the sector
	jc	nr9
	inc	[rh_sec]
	mov	[rh_off],0
	jmp	nr1
nr4:	mov	[cd_rec],al
	push	ds
	pop	es
	mov	di,offset cd_rec+1
	mov	cx,DR_NAME-1
	call	rd_copy			; read the rest of its header
	jc	nr9
	or	sp,sp			; ZF clear (and carry clear)
	ret
nr8:	sub	ax,ax			; ZF set (and carry clear)
nr9:	ret
ENDPROC	next_rec

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_dir
;
; Makes BX the current directory (unless it already is), getting its 1st LBA,
; its parent, and its 1st subdirectory from the path table, and starting at
; its 1st record.
;
; Inputs:
;	BX = directory
;
; Outputs:
;	If carry clear, the directory is current (or if there's no such
;	directory, dc_secs is zero)
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	ddcdd_find
;
DEFPROC	set_dir
	cmp	bx,[dc_id]		; is it the current directory?
	jne	sd0			; no
	ret				; yes (and carry is clear)
sd0:	call	rh_init
	mov	[dc_id],ax		; no current directory (AX is -1)
	inc	ax
	mov	[dc_secs],ax		; and no records (yet)
	mov	[dc_kid],ax
	mov	ax,[pt_lba].LW
	mov	dx,[pt_lba].HW
	call	cd_scale		; DX:AX = path table's 1st sector
	mov	[cd_lba].LW,ax
	mov	[cd_lba].HW,dx
	call	rd_start
	jc	sd8a
	push	ds
	pop	es
	mov	bp,[pt_len]		; BP = bytes left in the path table
	sub	dx,dx			; DX = directory of the next entry
sd1:	cmp	bp,8			; is there another entry?
	jb	sd8			; no
	mov	di,offset cd_rec
	mov	cx,8
	call	rd_copy			; read the entry's 1st 8 bytes
	jc	sd8a
;
; In an ISO 9660 path table entry, the name length is at 0 and the LBA at 2;
; in High Sierra, the LBA is at 0 and the name length at 5.  In both, the
; parent's number is at 6, and the name (padded to an even length) at 8.
;
	mov	si,offset cd_rec+2
	mov	cl,[cd_rec]
	cmp	[cd_hs],0
	je	sd2
	mov	si,offset cd_rec
	mov	cl,[cd_rec+5]
sd2:	mov	ch,0
	inc	cx
	and	cl,NOT 1		; CX = name length, padded
	sub	bp,8
	sub	bp,cx			; BP = bytes left after the entry
	mov	ax,word ptr [cd_rec+6]
	dec	ax			; AX = parent directory
	cmp	dx,bx			; is this the directory?
	jne	sd3			; no
	mov	[dc_par],ax
	mov	ax,[si]
	mov	[dc_lba].LW,ax
	mov	ax,[si+2]
	mov	[dc_lba].HW,ax
	mov	[dc_id],bx		; found it
	inc	[dc_secs]		; (at least one sector; see get_ent)
	jmp	short sd4
sd3:	jb	sd4			; it's before the directory
	cmp	ax,bx			; is this the directory's 1st child?
	jb	sd4			; not yet
	ja	sd8			; no, there are no children
	mov	[dc_kid],dx
	jmp	short sd8
sd4:	call	rd_skip			; skip the name
	jc	sd8a
	inc	dx
	jmp	sd1
sd8:	call	rd_end
	jnc	sd9
sd8a:	mov	[dc_id],-1		; (after an error, it's not current)
sd9:	ret
ENDPROC	set_dir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rh_init
;
; Starts reading the current directory at its 1st record.
;
; Inputs:
;	None
;
; Outputs:
;	AX = -1
;
; Modifies:
;	AX
;
; Called by:
;	ddcdd_find, set_dir
;
DEFPROC	rh_init
	sub	ax,ax
	mov	[rh_num],ax
	mov	[rh_sec],ax
	mov	[rh_off],ax
	mov	[rh_kids],ax
	dec	ax
	ret
ENDPROC	rh_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_ent
;
; Reads the rest of a directory record (its name and any other data), and
; builds its DIRENT.  The current directory's 1st record (#0) is the root's
; volume label, or a subdirectory's "." entry (and its length tells us how
; many sectors the directory has), and its 2nd record (#1) is a subdirectory's
; ".." entry (the root has none).  Every file is read-only, its DIR_PAD has
; its position on the volume, and since an ISO 9660 name has a version (eg,
; "README.TXT;1"), the name ends at the ";".
;
; Inputs:
;	cd_rec = 1st DR_NAME bytes of the record
;	rh_num = record #
;	ES:DI -> DIRENT buffer
;
; Outputs:
;	If carry clear, ZF clear if the DIRENT can be matched (ZF set if the
;	record is skipped; eg, the root's 2nd record, or an associated file)
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, BX, CX, DX, SI, BP
;
; Called by:
;	ddcdd_find
;
DEFPROC	get_ent
	push	di
	mov	al,' '
	mov	cx,size DIR_NAME
	rep	stosb
	mov	al,0
	mov	cl,size DIRENT - size DIR_NAME
	rep	stosb
	pop	di
	mov	al,[cd_rec+DR_LEN]
	mov	ah,0
	sub	ax,DR_NAME
	jnb	ge0
	sub	ax,ax
ge0:	xchg	bp,ax			; BP = bytes left in the record
	mov	al,[cd_rec+DR_DATE]	; AL = year - 1900
	sub	al,80
	jnb	ge0a
	mov	al,0			; (1980 is the earliest DOS year)
ge0a:	mov	ah,0
	mov	cl,4
	shl	ax,cl
	or	al,[cd_rec+DR_DATE+1]	; month
	inc	cx
	shl	ax,cl
	or	al,[cd_rec+DR_DATE+2]	; day
	mov	es:[di].DIR_DATE,ax
	mov	al,[cd_rec+DR_DATE+3]	; hour
	mov	ah,0
	inc	cx
	shl	ax,cl
	or	al,[cd_rec+DR_DATE+4]	; minute
	dec	cx
	shl	ax,cl
	mov	dl,[cd_rec+DR_DATE+5]	; second
	shr	dl,1
	or	al,dl
	mov	es:[di].DIR_TIME,ax
	mov	dl,1			; DL = nonzero if it can be matched
	mov	ax,[dc_id]		; AX = current directory
	mov	bx,[rh_num]
	cmp	bx,1
	ja	ge3			; a file or subdirectory
	je	ge2			; the parent
	mov	si,word ptr [cd_rec+DR_SIZE]
	mov	bx,word ptr [cd_rec+DR_SIZE+2]
	add	si,CD_SECBYTES-1
	adc	bx,0
	mov	cl,11
	shr	si,cl
	mov	cl,5
	shl	bx,cl
	or	si,bx
	mov	[dc_secs],si		; the directory's length (sectors)
	test	ax,ax			; is it the root?
	jnz	ge1			; no
	push	di
	mov	si,offset cd_label
	mov	cx,size cd_label
	rep	movsb
	pop	di
	mov	es:[di].DIR_ATTR,DIRATTR_VOLUME
	jmp	ge8
ge1:	mov	es:[di].DIR_NAME,'.'
	jmp	short ge2a
ge2:	test	ax,ax			; is it the root?
	jz	ge2b			; yes, so it has no parent entry
	mov	word ptr es:[di].DIR_NAME,'..'
	mov	ax,[dc_par]
ge2a:	mov	es:[di].DIR_CLN,ax
	mov	es:[di].DIR_ATTR,DIRATTR_SUBDIR
	jmp	ge8
ge2b:	mov	dl,0			; it can't be matched
	jmp	ge8
ge3:	mov	bl,[cd_flags]
	mov	bh,0
	mov	al,[cd_rec+bx]		; AL = flags
	test	al,DRF_ASSOC		; is it an associated file?
	jnz	ge2b			; yes, so skip it
	mov	ah,0
	test	al,DRF_HIDDEN
	jz	ge4
	mov	ah,DIRATTR_HIDDEN
ge4:	test	al,DRF_DIR		; is it a subdirectory?
	jz	ge5			; no
	or	ah,DIRATTR_SUBDIR
	mov	es:[di].DIR_ATTR,ah
	mov	ax,[dc_kid]
	add	ax,[rh_kids]
	inc	[rh_kids]
	mov	es:[di].DIR_CLN,ax	; the directory's Nth subdirectory
	jmp	short ge6
ge5:	or	ah,DIRATTR_RDONLY
	mov	es:[di].DIR_ATTR,ah
	mov	ax,word ptr [cd_rec+DR_SIZE]
	mov	es:[di].DIR_SIZE.LW,ax
	mov	ax,word ptr [cd_rec+DR_SIZE+2]
	mov	es:[di].DIR_SIZE.HW,ax
	mov	ax,word ptr [cd_rec+DR_EXTENT]
	mov	cx,word ptr [cd_rec+DR_EXTENT+2]
	add	al,[cd_rec+DR_XATTR]	; the data follows any extended
	adc	ah,0			; attribute record
	adc	cx,0			; CX:AX = 1st block of the data
	mov	ch,cl
	mov	cl,ah
	mov	ah,al
	mov	al,0			; CX:AX = 1st block * 256
	mov	bl,3
	sub	bl,[cd_shift]		; BL = log2(block size) - 8
ge5a:	shl	ax,1
	rcl	cx,1
	dec	bl
	jnz	ge5a			; CX:AX = 1st block * block size
	mov	word ptr es:[di].DIR_PAD,ax
	mov	word ptr es:[di].DIR_PAD+2,cx
;
; Copy the name into DIR_NAME, which holds up to 8 characters of the name and
; 3 of the extension (any more are dropped), in upper case.
;
ge6:	mov	cl,[cd_rec+DR_NAMELEN]
	mov	ch,0
	sub	bp,cx			; BP = bytes left after the name
	jnb	ge6a
	add	cx,bp			; (the name is only what's left)
	sub	bp,bp
ge6a:	sub	bx,bx			; BX = DIR_NAME position
	mov	dh,8			; DH = DIR_NAME limit
ge6b:	jcxz	ge8
	call	rd_byte
	jc	ge9
	dec	cx
	cmp	al,';'			; the version follows?
	je	ge6e			; yes
	cmp	al,'.'			; the extension follows?
	jne	ge6c			; no
	cmp	dh,8			; are we still in the name?
	jne	ge6c			; no
	mov	bl,dh
	mov	dh,size DIR_NAME
	jmp	ge6b
ge6c:	cmp	bl,dh			; is there room for it?
	jae	ge6b			; no
	cmp	al,'a'
	jb	ge6d
	cmp	al,'z'
	ja	ge6d
	sub	al,'a'-'A'
ge6d:	mov	es:[di+bx],al
	inc	bx
	jmp	ge6b
ge6e:	add	bp,cx			; skip the rest of the name, too
ge8:	mov	cx,bp
	call	rd_skip			; skip the rest of the record
	jc	ge9
	test	dl,dl			; can it be matched (and carry clear)?
ge9:	ret
ENDPROC	get_ent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_ent
;
; Checks whether a DIRENT matches cd_pat, using the same rules as get_dirent
; in the kernel: if the search attributes include DIRATTR_SEARCH, then the
; DIRENT's hidden, system, volume, and subdirectory attributes must all be
; included (and DIRATTR_SEARCH OR DIRATTR_VOLUME alone matches only a volume
; label); otherwise, the DIRENT must have one of them (if there are any).
; A "?" in the name matches any character.
;
; Inputs:
;	cd_pat = name and attributes to match
;	ES:DI -> DIRENT
;
; Outputs:
;	ZF set if the DIRENT matches
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	ddcdd_find
;
DEFPROC	chk_ent
	mov	bl,[cd_pat+DIR_ATTR]	; BL = search attributes
	mov	cl,es:[di].DIR_ATTR	; CL = DIRENT's attributes
	test	bl,bl			; any search attributes?
	jz	ce2			; no
	test	bl,DIRATTR_SEARCH	; DOS search rules?
	jnz	ce1			; yes
	test	cl,bl			; any of the attributes we care about?
	jz	ce8			; no
	jmp	short ce2
ce1:	and	cl,ATTR_HSV OR DIRATTR_SUBDIR
	mov	ch,bl
	not	ch
	test	cl,ch			; any that weren't requested?
	jnz	ce9			; yes (ZF clear)
	cmp	bl,DIRATTR_SEARCH OR DIRATTR_VOLUME
	jne	ce2			; not a volume label search
	test	cl,DIRATTR_VOLUME	; is this the volume label?
	jz	ce8			; no
ce2:	sub	bx,bx
ce3:	mov	al,[cd_pat+bx]
	cmp	al,'?'
	je	ce4
	cmp	al,es:[di+bx]
	jne	ce9			; no match (ZF clear)
ce4:	inc	bx
	cmp	bx,size DIR_NAME	; (ZF set at the end)
	jb	ce3
	ret
ce8:	or	sp,sp			; no match (ZF clear)
ce9:	ret
ENDPROC	chk_ent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cd_scale
;
; Converts a number of logical blocks (eg, a logical block #) to sectors.
;
; Inputs:
;	DX:AX = # blocks
;
; Outputs:
;	DX:AX = # sectors
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	ddcdd_buildbpb, next_rec, set_dir
;
DEFPROC	cd_scale
	mov	cl,[cd_shift]
	mov	ch,0
	jcxz	cs9
cs1:	shr	dx,1
	rcr	ax,1
	loop	cs1
cs9:	ret
ENDPROC	cd_scale

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_start
;
; Starts reading the sector at cd_lba (see CDCX_START).  A failure may mean
; that the disc has changed, so the next media check says so.
;
; Inputs:
;	cd_lba = LBA
;
; Outputs:
;	If carry clear, cd_left = # bytes in the sector
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	ddcdd_buildbpb, next_rec, rd_sector, set_dir
;
DEFPROC	rd_start
	mov	ax,[cd_lba].LW
	mov	dx,[cd_lba].HW
	call	[cdc_start]		; CX = # bytes in the sector
	jc	rs8
	mov	[cd_left],cx
	ret
rs8:	mov	[mc_new],1		; (carry is still set)
	ret
ENDPROC	rd_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_sector
;
; Reads all of the sector at cd_lba to a buffer.
;
; Inputs:
;	cd_lba = LBA
;	ES:DI -> buffer (CD_SECBYTES)
;
; Outputs:
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DX, DI
;
; Called by:
;	ddcdd_read
;
DEFPROC	rd_sector
	call	rd_start		; CX = # bytes in the sector
	jc	re9
	call	rd_copy
	jc	re9
ENDPROC	rd_sector			; (falls into rd_end)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_end
;
; Finishes reading the sector (see CDCX_END).
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear, cd_left is zero
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX
;
; Called by:
;	ddcdd_buildbpb, ddcdd_find, next_rec, rd_sector (falls into it),
;	set_dir
;
DEFPROC	rd_end
	call	[cdc_end]
	mov	[cd_left],0
re9:	ret
ENDPROC	rd_end

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_byte
;
; Reads the next byte of the sector, continuing with the next sector if the
; sector has been read (see CDCX_XFER).
;
; Inputs:
;	None
;
; Outputs:
;	If carry clear, AL = byte
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX
;
; Called by:
;	get_ent, next_rec
;
DEFPROC	rd_byte
	push	cx
	push	di
	push	es
	push	ds
	pop	es
	mov	di,offset cd_byte
	mov	cx,1
	call	rd_copy
	pop	es
	pop	di
	pop	cx
	jc	rb9
	mov	al,[cd_byte]
rb9:	ret
ENDPROC	rd_byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_skip
;
; Skips bytes of the sector (or sectors).
;
; Inputs:
;	CX = # bytes
;
; Outputs:
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX
;
; Called by:
;	get_ent, next_rec, rd_field, set_dir
;
DEFPROC	rd_skip
	push	es
	sub	ax,ax
	mov	es,ax			; ES = 0 (skip the bytes)
	call	rd_copy
	pop	es
	ret
ENDPROC	rd_skip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_field
;
; Skips to an offset in the sector, and then reads bytes into our data.
;
; Inputs:
;	AX = offset
;	CX = # bytes
;	DS:DI -> our data (ES = DS)
;
; Outputs:
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	ddcdd_buildbpb
;
DEFPROC	rd_field
	push	cx
	add	ax,[cd_left]
	sub	ax,CD_SECBYTES
	xchg	cx,ax			; CX = # bytes to skip
	call	rd_skip
	pop	cx
	jnc	rd_copy
	ret
ENDPROC	rd_field

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rd_copy
;
; Copies bytes of the sector (or sectors) to a buffer (see CDCX_XFER).
;
; Inputs:
;	CX = # bytes
;	ES:DI -> buffer (or ES = 0 to skip the bytes)
;
; Outputs:
;	If carry clear, cd_left = # bytes left in the sector, and DI advanced
;	If carry set, AL = DDERR_* error code
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	ddcdd_buildbpb, next_rec, rd_byte, rd_field (falls into it),
;	rd_sector, rd_skip, set_dir
;
DEFPROC	rd_copy
	call	[cdc_xfer]		; AX = # bytes left in the sector
	jc	rc9
	mov	[cd_left],ax
rc9:	ret
ENDPROC	rd_copy

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddcdd_init
;
; Driver initialization: finds the CDC driver (which found a CD-ROM drive) in
; DD_LIST, and gets its entry points (see CDCX); if there's none, the driver
; isn't needed.
;
; Inputs:
;	ES:BX -> DDPI
;
; Outputs:
;	DDPI's DDPI_UNITS and DDPI_END updated
;
; Modifies:
;	Any
;
; Called by:
;	CDD
;
; cd_buf overlays this code, which is discarded once it returns, so the buffer
; doesn't take up room in CDDDEV.COM (DDPI_END includes it, and devinit makes
; sure there's room for it; see chk_cpu).
;
	DEFLBL	cd_buf,byte
DEFPROC	ddcdd_init,far
	push	es
	push	bx
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ds:[0].DDH_REQUEST,offset DEV:ddcdd_req
	sub	bx,bx			; BX = end of driver (none)
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	lea	di,[DD_LIST]		; ES:DI -> the first link
	ASSUME	ES:NOTHING
ci1:	cmp	es:[di].DDH_NEXT_OFF,-1	; end of the list?
	je	ci8			; yes, so there's no CDC driver
	les	di,es:[di]
	mov	dx,es			; DX:DI -> next driver (code)
	mov	es,es:[di].DDH_DATA	; ES:DI -> next driver (data)
	cmp	word ptr es:[di].DDH_NAME,'DC'
	jne	ci1
	cmp	word ptr es:[di].DDH_NAME+2,' C'
	jne	ci1
	mov	si,offset cdc_start	; DS:SI -> our CDCX pointers
	mov	cx,(size CDCX) SHR 1
ci2:	mov	ax,es:[di + size DDH]
	mov	[si]._OFF,ax
	mov	[si]._SEG,dx
	inc	di
	inc	di
	add	si,size FARPTR
	loop	ci2
	mov	bx,offset cd_buf + CD_SECBYTES
ci8:	mov	cx,bx
	pop	bx
	pop	es
	mov	es:[bx].DDPI_END._OFF,cx
	mov	al,0
	jcxz	ci9
	inc	ax			; one unit
ci9:	mov	es:[bx].DDPI_UNITS,al
	ret
ENDPROC	ddcdd_init

CODE	ends

DATA	segment para public 'DATA'

ddcdd_end	db	16 dup(0)

DATA	ends

	end
