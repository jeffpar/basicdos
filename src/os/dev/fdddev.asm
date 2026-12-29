;
; BASIC-DOS Floppy Drive Controller Device Driver
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This driver supports diskette drives, by way of the ROM BIOS (INT 13h).  Its
; read and write code (and its sector buffer) are shared with the HDD driver,
; which calls fdd_rw and fdd_rdbuf (see FDDX in dev.inc), since INT 13h
; works the same way for both: the code uses the geometry in the BPB, along
; with BPB_HIDDENSECS as a hard disk volume's first sector (diskettes have
; no hidden sectors), and the caller provides the BIOS drive # (rw_drive).
; Requests are never concurrent (the kernel locks the session while it uses
; a driver), so one buffer suffices.
;
; Two IOCTLs support formatting: IOCTL_SETPARMS gives a volume a BPB (so that
; an unformatted diskette can be written), and IOCTL_FORMAT formats and
; verifies a track (see ddfdd_ioctl).
;
	BIOSAPI equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	8086.inc
	include	bios.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	cpu.inc

DEV	group	CODE,DATA

CODE	segment para public 'CODE'

	public	FDD
FDD 	DDH	<offset DEV:ddfdd_end+16,,DDATTR_COLON+DDATTR_BLOCK+DDATTR_IOCTL,offset ddfdd_init,-1,2020202020444446h>
	dw	offset DEV:fdd_rw, offset DEV:fdd_rdbuf	; FDDX (see dev.inc)
	dw	offset DEV:fdd_mbr

	DEFLBL	CMDTBL,word
	dw	ddfdd_none,  ddfdd_mediachk, ddfdd_buildbpb, ddfdd_ioctl
	dw	ddfdd_rw,    ddfdd_none,     ddfdd_none,     ddfdd_none
	dw	ddfdd_rw,    ddfdd_none,     ddfdd_none,     ddfdd_none
	dw	ddfdd_none,  ddfdd_none,     ddfdd_none,     ddfdd_none
	dw	ddfdd_none,  ddfdd_none,     ddfdd_none,     ddfdd_none
	DEFABS	CMDTBL_SIZE,<($ - CMDTBL) SHR 1>

;
; BPB fields (BPB_SECBYTES through BPB_DRIVEHEADS) for diskettes whose boot
; sector has no BPB (see ddfdd_buildbpb): FEh is 160K and FFh is 320K, and
; the last byte of BPB_160K is the first byte of BPB_320K.
;
BPB_160K	dw	512
		db	1
		dw	1
		db	2
		dw	64,320
		db	0FEh
		dw	1,8
		db	1
BPB_320K	dw	512
		db	2
		dw	1
		db	2
		dw	112,640
		db	0FFh
		dw	1,8,2

	DEFBYTE	rw_drive,0		; BIOS drive # for readwrite_sectors
	DEFBYTE	rw_pio,0		; 80h if hard disks don't use DMA
	even				; (rw_pm through ddbuf_ptr are FDDBUF)
	DEFBYTE	rw_pm,0			; # sectors in ddbuf if pm_rw is used
	DEFBYTE	ddbuf_drv,-1
	DEFWORD	ddbuf_lba,-1
	DEFPTR	ddbuf_ptr,<offset pm_rw>; (see ddfdd_init)
	ASSERT	<(ddbuf_ptr - rw_pm)>,EQ,FB_PTR

        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddfdd_req
;
; Driver request: records the request's unit (BIOS drive #), and calls its
; CMDTBL handler.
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
;	ddfdd_init (sets DDH_REQUEST)
;
        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddfdd_req,far
	mov	di,bx		; ES:DI -> DDP
	mov	bl,es:[di].DDP_CMD
	cmp	bl,CMDTBL_SIZE
	jb	ddq1
	mov	bl,0
ddq1:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	al,es:[di].DDP_UNIT
	mov	[rw_drive],al	; (diskette units are BIOS drive #s)
	mov	bh,0
	add	bx,bx
	call	CMDTBL[bx]
	ret
ENDPROC	ddfdd_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddfdd_mediachk
;
; Reports whether the media may have changed: unchanged within 2 seconds of the
; last check, unknown otherwise (or changed, if the BPB hasn't been built).
; With a BIOS that supports change lines, chg_mediachk takes its place.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	DDP_CONTEXT contains the MC (media check) status code (also in AX)
;
; Modifies:
;	AX, BX, CX, DX, SI, DS
;
; Called by:
;	CMDTBL, chg_mediachk
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddfdd_mediachk
	lds	si,es:[di].DDPRW_BPB
	ASSUME	DS:NOTHING	; DS:SI -> BPB
	mov	ah,TIME_GETTICKS
	int	INT_TIME	; CX:DX is current tick count
	push	cx
	push	dx
	mov	ax,[si].BPB_TIMESTAMP._OFF
	mov	bx,[si].BPB_TIMESTAMP._SEG
	or	ax,bx
	mov	ax,MC_UNKNOWN	; default to UNKNOWN
	jz	mc1		; existing timestamp is zero, treat as UNKNOWN
	sub	dx,[si].BPB_TIMESTAMP._OFF
	sbb	cx,bx		; large difference (or underflow)?
	jnz	mc1		; yes, use default
	cmp	dx,38		; more than 2 seconds of ticks?
	jae	mc1		; yes, use default
	inc	ax		; change from UNKNOWN to UNCHANGED
mc1:	cmp	[si].BPB_SECBYTES,0	; has the BPB been built?
	jne	mc2			; yes
	mov	ax,MC_CHANGED		; no, so it must be (re)built
mc2:	pop	[si].BPB_TIMESTAMP._OFF
	pop	[si].BPB_TIMESTAMP._SEG
	mov	es:[di].DDP_CONTEXT,ax
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	ddfdd_mediachk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddfdd_buildbpb
;
; Builds the BPB of the diskette in a drive from its boot sector, or if the
; boot sector has no BPB (eg, a DOS 1.x diskette), from the media byte in its
; FAT's first sector.
;
; Inputs:
;	ES:DI -> DDP (in particular, DDPRW_BPB -> BPB)
;
; Outputs:
;	BPB is updated
;
; Modifies:
;	AX, BX, CX, DX, BP, SI, DS
;
; Called by:
;	CMDTBL, chg_buildbpb
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddfdd_buildbpb
	push	di
	push	es
	lds	si,es:[di].DDPRW_BPB
	ASSUME	DS:NOTHING	; DS:SI -> BPB
	mov	[si].BPB_SECBYTES,0	; the BPB isn't valid (yet)
	sub	dx,dx		; DX = LBA (0)
;
; If this is an uninitialized BPB, then it won't have the geometry that
; readwrite_sectors requires; that's what happens when we use a single
; parameter block to describe everything from volume geometry to media
; geometry to drive geometry.  Oh well.
;
; For now, we resolve this by providing some hard-coded drive geometry,
; which should be good enough for reading the first two sectors.
;
bb1:	mov	[si].BPB_CYLSECS,8
	mov	byte ptr [si].BPB_TRACKSECS,8	; (only its low byte is used)
	call	read_ddbuf	; ES:BP -> our own buffer
	jc	bb8
;
; Our buffer now holds LBA DX of the drive (the boot sector, or if it had no
; BPB, the first FAT sector).
;
	mov	al,[si].BPB_DRIVE
	push	ds
	pop	es
	mov	di,si		; ES:DI -> BPB
	lds	si,cs:[ddbuf_ptr]
	mov	ds:[ddbuf_drv],al	; (DS = CS)
	mov	ds:[ddbuf_lba],dx
	test	dx,dx		; LBA 0?
	jnz	bb2		; no
	add	si,BOOT_BPB	; DS:SI -> BPB in the boot sector
	call	init_bpb
	jnc	bb8
	push	es
	pop	ds
	mov	si,di		; DS:SI -> BPB again
	inc	dx		; DX = LBA 1 (the first FAT sector)
	jmp	bb1
;
; Use the BPB fields that match the FAT's media byte.  init_bpb copies the
; bytes around them, too, but the only ones it uses are BPB_DRIVE (which it
; preserves) and the ones it calculates.  For any other media byte, SI is
; one byte past BPB_320K's fields, whose BPB_SECBYTES (202h) init_bpb rejects.
;
bb2:	lodsb			; AL = media byte
	mov	si,offset BPB_160K - BPB_SECBYTES
	cmp	al,0FEh		; 160K?
	je	bb3		; yes
	add	si,BPB_320K - BPB_160K
	cmp	al,0FFh		; 320K?
	je	bb3		; yes
	inc	si		; neither, so the media is unknown
bb3:	call	init_bpb

bb8:	pop	es
	pop	di
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	jnc	bb9
	mov	ah,DDSTAT_ERROR SHR 8
	mov	es:[di].DDP_STATUS,ax
bb9:	ret
ENDPROC	ddfdd_buildbpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; init_bpb
;
; Copies a BPB (from a boot sector, or from IOCTL_SETPARMS) to a volume's
; BPB, timestamps it, and initializes the rest of the BPB extension data,
; after making sure the BPB is usable (512-byte sectors, a power-of-two
; number of sectors per cluster, and sensible geometry); otherwise (eg, a
; diskette whose boot sector has no BPB, like PC DOS 1.0), the media is
; unknown.
;
; Inputs:
;	DS:SI -> BPB data (at least BPB_DRIVE bytes)
;	ES:DI -> BPB to initialize (BPB_DRIVE is preserved)
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, AX = DDERR_UNKMEDIA,
;	and BPB_SECBYTES is zero
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	ddfdd_buildbpb, ddfdd_ioctl
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	init_bpb
	push	di
	mov	bl,es:[di].BPB_DRIVE
	mov	cx,size BPB SHR 1
	rep	movsw
	mov	ah,TIME_GETTICKS
	int	INT_TIME	; CX:DX is current tick count
	xchg	ax,dx
	stosw			; update BPB_TIMESTAMP._OFF
	xchg	ax,cx
	stosw			; update BPB_TIMESTAMP._SEG
	sub	ax,ax
	stosw			; update BPB_DEVICE._OFF
	mov	ax,cs
	stosw			; update BPB_DEVICE._SEG
	pop	di
	mov	es:[di].BPB_DRIVE,bl

	cmp	es:[di].BPB_SECBYTES,512
	je	bb4a
bb4:	jmp	bb5
bb4a:	mov	al,es:[di].BPB_CLUSSECS
	mov	ah,al
	dec	ah
	test	al,ah			; zero or a power-of-two?
	jnz	bb4			; no
	test	al,al			; zero?
	jz	bb4			; yes
	mov	ax,es:[di].BPB_TRACKSECS
	dec	ax
	cmp	ax,63			; 1-63 sectors per track?
	jae	bb4			; no
	mov	ax,es:[di].BPB_DRIVEHEADS
	dec	ax
	cmp	ax,255			; 1-255 heads?
	jae	bb4			; no
	mov	ax,es:[di].BPB_TRACKSECS
	mul	es:[di].BPB_DRIVEHEADS
	mov	es:[di].BPB_CYLSECS,ax
	mov	ax,es:[di].BPB_FATSECS
	mov	dl,es:[di].BPB_FATS
	mov	dh,0
	mul	dx
	add	ax,es:[di].BPB_RESSECS
	mov	es:[di].BPB_LBAROOT,ax
	mov	ax,es:[di].BPB_DIRENTS
	mov	dx,size DIRENT
	mul	dx
	mov	cx,es:[di].BPB_SECBYTES
	add	ax,cx
	dec	ax
	div	cx
	add	ax,es:[di].BPB_LBAROOT
	mov	es:[di].BPB_LBADATA,ax
	xchg	dx,ax		; save LBADATA in DX

	sub	cx,cx
	mov	al,es:[di].BPB_CLUSSECS
	test	al,al		; calculate LOG2 of CLUSSECS
	ASSERT	NZ		; assert that CLUSSECS is non-zero
bb6:	shr	al,1
	jc	bb7
	inc	cx
	jmp	bb6
bb7:	ASSERT	Z		; assert CLUSSECS was a power-of-two
	mov	es:[di].BPB_CLUSLOG2,cl
	mov	ax,es:[di].BPB_SECBYTES
	shl	ax,cl		; use CLUSLOG2 to calculate CLUSBYTES
	mov	es:[di].BPB_CLUSBYTES,ax
;
; Finally, calculate total clusters on the disk (total data sectors
; divided by sectors per cluster, or just another shift using CLUSLOG2).
;
	mov	ax,es:[di].BPB_DISKSECS
	sub	ax,dx		; AX = DISKSECS - LBADATA = total data sectors
	shr	ax,cl		; AX = data clusters
	mov	es:[di].BPB_CLUSTERS,ax
	clc
	ret

bb5:	mov	es:[di].BPB_SECBYTES,0	; the BPB isn't valid
	mov	ax,DDERR_UNKMEDIA
	stc
	ret
ENDPROC	init_bpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddfdd_rw
;
; Reads or writes a request's sectors.  DOS reads and writes parts of sectors
; through its own buffers (see file_request), so a request is always for whole
; sectors, with an offset of zero; on an error, the packet is unchanged, so
; RETRY simply reissues it.  Since the offset is always zero, the HDD driver's
; requests can use it for the upper half of a 32-bit LBA.
;
; Inputs:
;	ES:DI -> DDPRW (DDC_READ or DDC_WRITE)
;
; Outputs:
;	DDPRW updated appropriately
;
; Modifies:
;	AX, BX, CX, DX, BP, SI, DS
;
; Called by:
;	CMDTBL, fdd_rw
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddfdd_rw
	push	es
	mov	bl,byte ptr es:[di].DDPRW_LENGTH.HB
	shr	bl,1		; BL = # sectors
	mov	bh,FDC_READ
	cmp	es:[di].DDP_CMD,DDC_READ
	je	drw1
;
; Since ddbuf may contain a copy of one of the sectors we're about to write,
; invalidate it.
;
	mov	[ddbuf_lba],-1
	mov	bh,FDC_WRITE
drw1:	lds	si,es:[di].DDPRW_BPB
	ASSUME	DS:NOTHING	; DS:SI -> BPB
	mov	dx,es:[di].DDPRW_LBA
	mov	cx,es:[di].DDPRW_OFFSET	; CX:DX = LBA
	les	bp,es:[di].DDPRW_ADDR
	call	readwrite_sectors
	pop	es
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	jc	drw8
	mov	es:[di].DDPRW_LENGTH,0
	ret
drw8:	mov	ah,DDSTAT_ERROR SHR 8
	mov	es:[di].DDP_STATUS,ax
	ret
ENDPROC	ddfdd_rw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddfdd_none
;
; Handler for unimplemented functions.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	DDP_STATUS = DDERR_UNKCMD error
;
; Modifies:
;	None
;
; Called by:
;	CMDTBL, ddfdd_ioctl
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddfdd_none
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	ret
ENDPROC	ddfdd_none

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddfdd_ioctl
;
; IOCTL_SETPARMS copies a BPB (eg, the one that FORMAT puts in a new boot
; sector) from DDPRW_ADDR to the volume's BPB (see init_bpb), so that the
; volume of an unformatted diskette can be written, and IOCTL_FORMAT formats
; and verifies the track at cylinder DDPRW_LENGTH, head DDPRW_LBA (see
; format_track).  Since diskettes have no partition table, IOCTL_GETPART
; stores only the drive's type, as one byte (1 = 360K, 2 = 1.2M, 3 = 720K,
; or 4 = 1.44M), or nothing if the BIOS can't tell (eg, on a PC or XT), so
; FORMAT can tell a diskette from a hard disk, and choose a diskette size.
; Errors are returned to the caller (see dev_request).
;
; Inputs:
;	ES:DI -> DDPRW (DDP_CODE = IOCTL code)
;
; Outputs:
;	DDP_STATUS updated (and DDP_CONTEXT is zero)
;
; Modifies:
;	AX, BX, CX, DX, SI, DS
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddfdd_ioctl
	mov	es:[di].DDP_CONTEXT,0
	mov	al,es:[di].DDP_CODE
	cmp	al,IOCTL_SETPARMS
	je	dio1
	cmp	al,IOCTL_FORMAT
	je	dio2
	cmp	al,IOCTL_GETPART
	je	dio3
	jmp	ddfdd_none
dio1:	mov	ax,DDERR_BADREQ
	cmp	es:[di].DDPRW_LENGTH,BPB_DRIVE	; enough data for a BPB?
	jb	dio8				; no
	push	di
	push	es
	lds	si,es:[di].DDPRW_ADDR	; DS:SI -> caller's BPB
	les	di,es:[di].DDPRW_BPB	; ES:DI -> volume's BPB
	call	init_bpb
	jmp	short dio7
dio2:	push	di
	push	es
	call	format_track
	jmp	short dio7
dio3:	push	di
	push	es
	lds	si,es:[di].DDPRW_BPB	; DS:SI -> BPB
	mov	dl,[si].BPB_DRIVE	; DL = drive #
	mov	ah,HDC_GETPARMS
	int	INT_FDC			; BL = drive type (AT only)
	pop	es
	pop	di
	jnc	dio4
	mov	bl,0			; no drive type
dio4:	test	bl,bl			; (carry clear)
	jz	dio8			; no drive type, so store nothing
	lds	si,es:[di].DDPRW_ADDR
	mov	[si],bl			; store the drive type
	mov	es:[di].DDP_CONTEXT,1	; (one byte)
	jmp	short dio8
dio7:	pop	es
	pop	di
dio8:	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	jnc	dio9
	mov	ah,DDSTAT_ERROR SHR 8
	mov	es:[di].DDP_STATUS,ax
dio9:	ret
ENDPROC	ddfdd_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; format_track
;
; Formats and verifies one track, with the sectors per track in the volume's
; BPB (which IOCTL_SETPARMS supplied, if the diskette was unformatted).  The
; BIOS formats a track from a table of sector IDs (cylinder, head, sector,
; and size code), which we build in ddbuf, and it takes the number of sectors
; from the DPT (see set_dpt); on a PC AT, the media type must be set first
; (FDC_SETDASD), since the BIOS can't determine it from unformatted media.
; The BPB is timestamped afterward, so that the media check that follows
; (eg, when FORMAT writes the boot sector) treats the media as unchanged.
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_LENGTH = cylinder, DDPRW_LBA = head)
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	ddfdd_ioctl
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	format_track
	lds	si,es:[di].DDPRW_BPB	; DS:SI -> BPB
	mov	ch,byte ptr es:[di].DDPRW_LENGTH; CH = cylinder
	mov	dh,byte ptr es:[di].DDPRW_LBA	; DH = head
	mov	bl,byte ptr [si].BPB_TRACKSECS	; BL = sectors per track
	mov	dl,[si].BPB_DRIVE		; DL = drive #
	mov	al,bl
	call	set_dpt			; set the DPT's sectors per track
	test	cs:[rw_pio],80h		; PC AT?
	jz	ft2			; no
;
; Set the media type: 1 (360K in a 360K drive), 2 (360K in a 1.2M drive),
; 3 (1.2M), or 4 (720K), from the drive type that HDC_GETPARMS returns in BL
; (1 = 360K, 2 = 1.2M, 3 = 720K, 4 = 1.44M); that function also returns the
; DPT address in ES:DI, which ft2 reloads.  FDC_SETDASD has no media type
; for 1.44M (18 sectors), which a later BIOS sets with FDC_SETMEDIA instead,
; from the last cylinder (79) and sectors per track in CX.
;
	push	bx
	push	cx
	push	dx
	mov	ah,HDC_GETPARMS
	int	INT_FDC			; BL = drive type
	mov	al,bl			; AL = drive type
	pop	dx
	pop	cx
	pop	bx
	jc	ft2			; no drive type, so leave it alone
	cmp	al,3			; 3.5" drive?
	jb	ft1			; no
	mov	al,4			; yes, so the media type is 720K
ft1:	mov	ah,FDC_SETDASD
	push	cx
	cmp	bl,15			; 1.2M or 1.44M media?
	jb	ft1a			; no
	mov	al,3
	je	ft1a			; 1.2M
	mov	ch,79
	mov	cl,bl			; CX = last cylinder, sectors
	mov	ah,FDC_SETMEDIA
ft1a:	int	INT_FDC
	pop	cx
;
; Build the table of sector IDs in ddbuf, which no longer holds a sector.
;
ft2:	les	di,cs:[ddbuf_ptr]	; ES:DI -> ddbuf
	mov	es:[ddbuf_lba],-1
	push	di
	mov	bh,1			; BH = sector ID
ft3:	mov	al,ch
	mov	ah,dh
	stosw				; cylinder, head
	mov	al,bh
	mov	ah,2			; (the size code for 512-byte sectors)
	stosw				; sector, size code
	inc	bh
	cmp	bh,bl
	jbe	ft3
	mov	al,bl			; AL = # sectors
	pop	bx			; ES:BX -> sector IDs
	mov	cl,1			; (CL bits 6-7 = cylinder bits 8-9)
	mov	ah,FDC_FORMAT
	push	ax
	call	bios_rw			; format the track
	pop	ax
	jc	ft8
	mov	ah,FDC_VERIFY
	call	bios_rw			; verify the track
	jc	ft8
	mov	ah,TIME_GETTICKS
	int	INT_TIME		; CX:DX is current tick count
	mov	[si].BPB_TIMESTAMP._OFF,dx
	mov	[si].BPB_TIMESTAMP._SEG,cx
	clc
	ret
;
; BIOS error codes (in AH) are also driver error codes (see DDERR in dev.inc).
;
ft8:	mov	al,ah
	mov	ah,0			; AX = driver error code
	stc
	ret
ENDPROC	format_track

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_dpt
;
; Sets the DPT's sectors per track (its "end of track" sector, which the
; BIOS needs for every diskette transfer, as well as for formatting) and
; its format gap length.  The boot code moved the DPT to RAM (DPT_ACTIVE, at
; 40:122h; see boot.asm), so it can be changed, and since BIOS is also a
; selector (SEL_BIOS), this works in either mode.
;
; Inputs:
;	AL = sectors per track
;
; Outputs:
;	None
;
; Modifies:
;	AH
;
; Called by:
;	format_track, readwrite_sectors
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_dpt
	push	ds
	push	bx
	mov	bx,BIOS
	mov	ds,bx
	ASSUME	DS:BIOS
	mov	[DPT_ACTIVE].DP_SPT,al
	mov	ah,50h			; gap length for 8 or 9 sectors
	cmp	al,9
	jbe	sd1
	mov	ah,54h			; gap length for 15 sectors
	cmp	al,15
	jbe	sd1
	mov	ah,6Ch			; gap length for 18 sectors
sd1:	mov	[DPT_ACTIVE].DP_GAP3,ah
	pop	bx
	pop	ds
	ASSUME	DS:NOTHING
	ret
ENDPROC	set_dpt

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_buffer
;
; Reads 1 sector into our internal buffer.
;
; Inputs:
;	DX = LBA
;	DS:SI -> BPB (drive to read is BPB_DRIVE)
;
; Outputs:
;	Carry clear if successful
;
; Modifies:
;	AX, BX, CX, DX, BP
;
; Called by:
;	fdd_rdbuf
;
DEFPROC	read_buffer
	ASSUME	DS:NOTHING
	mov	al,[si].BPB_DRIVE
	cmp	al,[ddbuf_drv]
	jne	rb1
	cmp	dx,[ddbuf_lba]
	je	rb9		; skipping the read (we've already got it)
rb1:	push	es
	call	read_ddbuf	; ES:BP -> our own buffer
	jc	rb8		; TODO: can errors damage the buffer contents?
	mov	al,[si].BPB_DRIVE
	mov	es:[ddbuf_drv],al
	mov	es:[ddbuf_lba],dx
rb8:	pop	es
rb9:	ret
ENDPROC	read_buffer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_ddbuf
;
; Reads 1 sector into our own buffer, with readwrite_sectors.
;
; Inputs:
;	DX = LBA (the upper half is zero)
;	DS:SI -> BPB
;
; Outputs:
;	Same as readwrite_sectors, and ES:BP -> our own buffer
;
; Modifies:
;	AX, BX, CX, BP, ES
;
; Called by:
;	ddfdd_buildbpb, read_buffer
;
DEFPROC	read_ddbuf
	ASSUME	DS:NOTHING
	sub	cx,cx
	mov	bx,(FDC_READ SHL 8) OR 1
	les	bp,[ddbuf_ptr]
ENDPROC	read_ddbuf			; (falls into readwrite_sectors)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readwrite_sectors
;
; Calls the BIOS to read/write sectors.
;
; There are several annoying problems that the IBM PC disk system suffers
; from, which you'll be happy to know this function (finally) addresses:
;
;    1)	Multi-sector requests that cross track boundaries
;    2)	Requests that cross 64K memory boundaries (since disks use DMA)
;
; We break every request into one or more single-track requests, and within
; each single-track request, we transfer all sectors that precede a 64K
; boundary, then the next sector, if any, by way of our own buffer, and then
; any remaining sectors on the track.  The DPT's sectors per track is set
; from the BPB first, since the BIOS stops a transfer at that sector (and the
; ROM's value may not match the media, eg, 8-sector diskettes).
;
; PC AT hard disks are the exception: the AT fixed disk BIOS uses programmed
; I/O rather than DMA, and it normalizes ES:BX, so a single-track request can
; never cross a boundary it cares about (see rw_pio).  In protected mode,
; pm_dma supplies the buffer's address, and a buffer that the diskette BIOS
; can't reach (see pm_rw) goes through our own buffer, which holds a track
; (see ddfdd_init), since a BIOS call per sector could cost a disk revolution
; per sector.
;
; Inputs:
;	BH = BIOS cmd (FDC_READ or FDC_WRITE)
;	BL = # sectors
;	CX:DX = LBA (relative to the volume; see BPB_HIDDENSECS)
;	DS:SI -> BPB
;	ES:BP -> buffer
;	CS:[rw_drive] = BIOS drive #
;
; Outputs:
;	If carry clear, success (AX is whatever the BIOS returned)
;	If carry set, AX is a driver error code (ie, the BIOS error code)
;
; Modifies:
;	AX
;
; NOTE: We advance the transfer address by adding to BP, not ES, so that ES
; can be a selector; requests never extend beyond offset FFFFh, since DOS
; advances only the offsets of its buffers, too (and the program loader reads
; at most FF00h bytes at offset 100h).
;
; Called by:
;	ddfdd_rw, read_ddbuf (falls into it)
;
DEFPROC	readwrite_sectors
	ASSUME	DS:NOTHING
	push	bx
	push	cx
	push	dx
	push	bp
	test	cs:[rw_drive],80h	; hard disk?
	jnz	rw1			; yes (the DPT is only for diskettes)
	mov	al,byte ptr [si].BPB_TRACKSECS
	call	set_dpt			; set the DPT's sectors per track

rw1:	push	cx			; save LBA
	push	dx
	push	bx			; save BIOS cmd and # sectors
	mov	ax,dx
	mov	dx,cx
	test	cs:[rw_drive],80h	; hard disk?
	jz	rw1a			; no (diskettes have no hidden sectors)
	add	ax,[si].BPB_HIDDENSECS.LW
	adc	dx,[si].BPB_HIDDENSECS.HW; DX:AX = absolute LBA
rw1a:	div	[si].BPB_CYLSECS	; AX = cylinder, DX = cylinder sector
	mov	cx,ax			; CX = cylinder
	xchg	ax,dx
	div	byte ptr [si].BPB_TRACKSECS
	mov	dh,al			; DH = head, AH = sector in track
	mov	al,byte ptr [si].BPB_TRACKSECS
	sub	al,ah			; AL = # sectors left on the track
	cmp	al,bl			; more than requested?
	jbe	rw2			; no
	mov	al,bl			; yes, so use the # requested
rw2:	inc	ah			; AH = sector ID
	xchg	ch,cl			; CH = cylinder bits 0-7
	ror	cl,1
	ror	cl,1			; CL bits 6-7 = cylinder bits 8-9
	or	cl,ah			; CL bits 0-5 = sector ID
	mov	dl,cs:[rw_drive]	; DL = BIOS drive #
	mov	ah,bh			; AH = BIOS cmd, AL = # sectors
;
; Reduce AL to the # sectors that precede the next 64K boundary, unless
; this is a PC AT hard disk (DL bit 7 set and rw_pio is 80h).
;
	test	dl,cs:[rw_pio]		; hard disk without DMA?
	jnz	rw2c			; yes, so no boundary to worry about
	push	cx
	mov	bx,es
	mov	cl,4
	shl	bx,cl
	add	bx,bp			; BX = low 16 bits of physical address
	cmp	cs:[rw_pm],0		; protected mode?
	je	rw2d			; no
	call	pm_dma			; yes, so BX comes from ES's base
	jne	rw3a			; the BIOS can't reach ES:BP
rw2d:	mov	cl,al			; CL = # sectors
	mov	al,0			; AL = # sectors before the boundary
rw2a:	add	bx,512
	jc	rw2b
	inc	ax
	cmp	al,cl
	jb	rw2a
rw2b:	pop	cx
	test	al,al			; any sectors before the boundary?
	jnz	rw2c			; yes
	inc	ax			; no, so AL = 1 sector
	jmp	short rw4
rw2c:	push	ax
	mov	bx,bp			; ES:BX -> buffer
	call	bios_rw			; AX and carry are from the ROM
rw3:	pop	cx
	mov	ch,0			; CX = # sectors this iteration
	pop	bx			; BL = total # sectors
	pop	dx			; DX = lower half of LBA again
	jc	rw8
	sub	bl,cl			; any sectors remaining?
	jbe	rw9			; no
	add	dx,cx			; advance LBA in CX:DX
	xchg	ax,cx
	pop	cx
	adc	cx,0
	xchg	ah,al
	shl	ax,1			; AX = # bytes in request
	add	bp,ax			; advance transfer address in BP
	jmp	rw1
;
; Either the BIOS can't reach the caller's buffer, so we transfer as much of
; the track as our own buffer holds (see pm_dma), or the next sector crosses a
; 64K boundary, so we transfer just that sector (AL = 1), through our own
; buffer (which no longer matches ddbuf_lba afterward).
;
rw3a:	pop	cx			; CX = cylinder and sector ID again
rw4:	push	ax			; save BIOS cmd and # sectors
	push	si
	push	di
	push	ds
	push	es
	push	cx
	mov	ch,al
	mov	cl,0			; CX = # words in AL sectors
	push	es
	pop	ds
	mov	si,bp			; DS:SI -> caller's buffer
	les	di,cs:[ddbuf_ptr]	; ES:DI -> our own buffer
	mov	es:[ddbuf_lba],-1	; which won't match ddbuf_lba
	cmp	ah,FDC_READ		; reading?
	je	rw4a			; yes
	rep	movsw			; no, so copy the sectors to our buffer
rw4a:	pop	cx			; CX = cylinder and sector ID again
	mov	bx,cs:[ddbuf_ptr]._OFF	; ES:BX -> our own buffer
	call	bios_rw			; AX and carry are from the ROM
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	bx			; BH = BIOS cmd, BL = # sectors
	jc	rw4c
	cmp	bh,FDC_READ		; reading?
	jne	rw4c			; no (and carry is clear)
	push	si
	push	di
	push	ds
	push	cx
	lds	si,cs:[ddbuf_ptr]	; DS:SI -> our own buffer
	mov	di,bp			; ES:DI -> caller's buffer
	mov	ch,bl
	mov	cl,0			; CX = # words in BL sectors
	rep	movsw			; copy the sectors to the caller
	pop	cx
	pop	ds
	pop	di
	pop	si			; (carry is still clear)
rw4c:	push	bx
	jmp	rw3
;
; BIOS error codes (in AH) are also driver error codes (see DDERR in dev.inc).
;
rw8:	mov	al,ah
	mov	ah,0			; AX = driver error code
	stc

rw9:	pop	cx			; discard upper half of LBA
	pop	bp
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	readwrite_sectors

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fdd_rw (far entry for the HDD driver)
;
; Performs a read or write request for another block driver (ie, the HDD),
; whose BPB describes the volume's geometry.
;
; Inputs:
;	AL = BIOS drive #
;	ES:DI -> DDPRW (DDC_READ or DDC_WRITE)
;
; Outputs:
;	DDPRW updated appropriately
;
; Modifies:
;	AX, BX, CX, DX, BP, SI, DS
;
; Called by:
;	FDD
;
DEFPROC	fdd_rw,far
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[rw_drive],al
	call	ddfdd_rw
	ret
ENDPROC	fdd_rw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fdd_mbr (far entry for the HDD driver)
;
; Reads or writes a hard disk's MBR (cylinder 0, head 0, sector 1) using our
; buffer, or with no command, simply returns the buffer (eg, for the HDD
; driver to build an MBR in before writing it).
;
; Inputs:
;	AL = BIOS drive #
;	AH = FDC_READ, FDC_WRITE, or 0 (just return the buffer)
;
; Outputs:
;	Carry clear if successful (AX = driver error code otherwise)
;	ES:BP -> our buffer
;
; Modifies:
;	AX, BX, CX, DX, BP, ES
;
; Called by:
;	FDD
;
DEFPROC	fdd_mbr,far
	ASSUME	DS:NOTHING
	les	bp,cs:[ddbuf_ptr]	; ES:BP -> ddbuf
	mov	es:[ddbuf_lba],-1	; which won't hold a volume sector
	test	ah,ah			; any transfer?
	jz	fm9			; no
	mov	bx,bp			; ES:BX -> ddbuf
	mov	dl,al			; DL = drive #
	mov	al,1			; AL = 1 sector
	mov	cx,1			; CH = cylinder 0, CL = sector 1
	mov	dh,0			; DH = head 0
	call	bios_rw			; AX and carry are from the ROM
	jc	fm8
fm9:	ret
fm8:	mov	al,ah
	mov	ah,0			; AX = driver error code
	stc
	ret
ENDPROC	fdd_mbr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fdd_rdbuf (far entry for the HDD driver)
;
; Reads a sector into our buffer for another block driver (eg, to read the
; boot sector of a volume while building its BPB).
;
; Inputs:
;	AL = BIOS drive #
;	DX = LBA
;	DS:SI -> BPB
;
; Outputs:
;	Carry clear if successful (AX = driver error code otherwise)
;	ES:BP -> our buffer
;
; Modifies:
;	AX, BX, BP, ES
;
; Called by:
;	FDD
;
DEFPROC	fdd_rdbuf,far
	ASSUME	DS:NOTHING
	les	bp,cs:[ddbuf_ptr]	; ES:BP -> ddbuf (read_buffer keeps it)
	mov	es:[rw_drive],al
	call	read_buffer
	ret
ENDPROC	fdd_rdbuf

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bios_rw
;
; Calls the BIOS to read/write sectors, retrying once on a media change.
;
; On a PC AT, if a drive's change line is active, the BIOS resets the line
; and fails the request with FDCERR_CHANGED, so the request must be retried.
; We retry only once, because the line stays active if the drive is empty.
; With a BIOS that supports change lines, chg_retry does the retry instead
; (see ddfdd_init), so that the next media check knows about the change.
; In protected mode, requests go to pm_rw first (see int_rw).
;
; Inputs:
;	Same as INT_FDC
;
; Outputs:
;	Same as INT_FDC
;
; Modifies:
;	AX
;
; Called by:
;	fdd_mbr, format_track, pm_rw (via int_rw), readwrite_sectors
;
DEFPROC	bios_rw
	cmp	cs:[rw_pm],0		; protected mode?
	jne	pm_rw			; yes
	DEFLBL	int_rw,near
	push	di
	mov	di,ax			; DI = BIOS cmd and # sectors
	int	INT_FDC			; AX and carry are from the ROM
	jnc	if9
	cmp	ah,FDCERR_CHANGED	; media changed?
	stc
	jne	if9			; no
	DEFLBL	chg_jmp,near		; (ddfdd_init may store a JMP here)
	xchg	ax,di
	int	INT_FDC			; yes, so try again
if9:	pop	di
	ret
ENDPROC	bios_rw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chg_mediachk
;
; ddfdd_mediachk for a BIOS that supports change lines (ie, a PC AT or later;
; see ddfdd_init).  When ddfdd_mediachk doesn't know (it's been 2 seconds or
; more) and the drive has a change line, the media is unchanged unless the
; line is active.  The BIOS resets an active line on the next read or write
; (and the line stays active while the drive is empty), so if that wasn't
; ddfdd_buildbpb's read, chg_retry sets the drive's bit in fdd_chg, and then
; the drive's BPB must be rebuilt, however recent the last check was.
;
; Without that support, all the code from fdd_chg to pm_rw is part of ddbuf
; in real mode.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	DDP_CONTEXT contains the MC (media check) status code
;
; Modifies:
;	AX, BX, CX, DX, SI, DS
;
; Called by:
;	CMDTBL (see ddfdd_init)
;
	DEFBYTE	fdd_chg,0		; bit 0: A: has changed, bit 1: B:

	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	chg_mediachk
	mov	al,[rw_drive]
	inc	ax			; AL = the drive's bit in fdd_chg
	test	[fdd_chg],al		; has bios_rw seen its media change?
	jz	cm1			; no
	lds	si,es:[di].DDPRW_BPB
	ASSUME	DS:NOTHING		; DS:SI -> BPB
	mov	[si].BPB_SECBYTES,0	; yes, so the BPB must be rebuilt
cm1:	call	ddfdd_mediachk		; AX = MC status code
	ASSERT	<MC_UNKNOWN>,EQ,0
	test	ax,ax			; unknown?
	jnz	cm9			; no
;
; Both of these functions change only AH and the flags.
;
	mov	dl,es:[di].DDP_UNIT	; DL = BIOS drive #
	mov	ah,FDC_GETTYPE
	int	INT_FDC
	cmp	ah,FDCTYPE_CHGLINE	; does the drive have a change line?
	jne	cm9			; no (eg, a 360K drive)
	mov	ah,FDC_CHANGE
	int	INT_FDC			; carry set if the line is active
	ASSERT	<MC_CHANGED>,EQ,<-MC_UNCHANGED>
	sbb	ax,ax
	or	al,MC_UNCHANGED		; AX = MC_UNCHANGED or MC_CHANGED
	mov	es:[di].DDP_CONTEXT,ax
cm9:	ret
ENDPROC	chg_mediachk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chg_buildbpb
;
; ddfdd_buildbpb for a BIOS that supports change lines: once the BPB has been
; rebuilt, any change that bios_rw saw (including one that it just saw) is
; old news.
;
; Inputs:
;	ES:DI -> DDP (in particular, DDPRW_BPB -> BPB)
;
; Outputs:
;	BPB is updated
;
; Modifies:
;	AX, BX, CX, DX, BP, SI, DS
;
; Called by:
;	CMDTBL (see ddfdd_init)
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	chg_buildbpb
	call	ddfdd_buildbpb
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	al,[rw_drive]
	inc	ax
	not	al			; AL = every bit but the drive's
	and	[fdd_chg],al
	ret
ENDPROC	chg_buildbpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chg_retry
;
; bios_rw's retry of a request that failed with FDCERR_CHANGED, for a BIOS
; that supports change lines: it also sets the drive's bit in fdd_chg (see
; chg_mediachk), unless the request is from format_track, since the BPB of
; a diskette that's being formatted has just been set (see IOCTL_SETPARMS),
; and its boot sector can't rebuild it.
;
; Inputs:
;	DI = BIOS cmd and # sectors (the caller's DI is on the stack)
;	Otherwise, same as INT_FDC
;
; Outputs:
;	Same as INT_FDC
;
; Modifies:
;	AX
;
; Called by:
;	bios_rw (see chg_jmp)
;
DEFPROC	chg_retry
	ASSUME	DS:NOTHING
	cmp	di,FDC_VERIFY SHL 8	; reading or writing?
	jae	cr1			; no
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	inc	dx			; (DL is drive 0 or 1)
	or	[fdd_chg],dl		; set the drive's bit
	dec	dx
	pop	ds
	ASSUME	DS:NOTHING
cr1:	xchg	ax,di
	int	INT_FDC			; try again
	pop	di
	ret
ENDPROC	chg_retry

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pm_rw
;
; INT 13h work-arounds for protected mode, where ES is a selector:
;
; 1) The diskette BIOS turns ES:BX into a DMA address (ES * 16 + BX), so
;    ES:BX becomes BIOS (SEL_BIOS, whose base is 400h) and the buffer's
;    offset from 400h, which must be less than 64K (see pm_dma).
; 2) The AT fixed disk BIOS normalizes ES:BX by adding BX / 16 to ES, which
;    makes ES an invalid selector unless BX is less than 16, so ES:BX becomes
;    a selector of the buffer's own (CPU_MAP) and zero.
;
; In real mode, this code is part of ddbuf (see ddfdd_init).
;
; Inputs:
;	Same as INT_FDC
;
; Outputs:
;	Same as INT_FDC
;
; Modifies:
;	AX
;
; Called by:
;	bios_rw, ddbuf_ptr
;
DEFPROC	pm_rw
	push	bx
	push	si
	push	di
	push	es
	push	cx
	push	dx
	push	ax
	mov	di,dx			; DI = drive # (in the low byte)
	call	pm_addr			; DX:CX = address of ES:BX
	test	di,80h			; a hard disk?
	jnz	pr2			; yes
	sub	cx,BIOS_DATA
	sbb	dx,0			; DX:CX = buffer's offset from 400h
	mov	bx,BIOS
	jz	pr3			; it's within 64K of 400h
	mov	ah,DDERR_DMA64K		; (BIOS errors are driver errors)
pr1:	pop	dx			; (discard the caller's AX)
	pop	dx
	pop	cx
	pop	es
	stc
	jmp	short pr9
pr2:	sub	si,si
	mov	di,0FFFFh		; SI:DI = length (any transfer fits)
	mov	ax,CPU_MAP SHL 8	; (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = selector
	xchg	bx,ax			; BX = selector
	mov	ah,DDERR_GENFAIL
	jc	pr1			; no selector
	sub	cx,cx			; CX = offset (zero)
pr3:	mov	es,bx
	mov	bx,cx			; ES:BX -> buffer
	pop	ax
	pop	dx
	pop	cx			; AX, CX, and DX for INT_FDC again
	mov	si,cx
	mov	di,dx			; (SI and DI keep CX and DX)
	push	es
	call	int_rw			; AX and carry are from the ROM
	pop	bx			; BX = selector (or BIOS)
	pop	es			; (ES can't hold a freed selector)
	pushf				; (TEST would clear the ROM's carry)
	test	di,80h			; a hard disk?
	jz	pr8			; no
	push	ax
	mov	ah,CPU_UNMAP
	sub	cx,cx			; CX = 0 (one selector)
	call	far ptr DDINT_CPU
	pop	ax
pr8:	popf
	mov	cx,si
	mov	dx,di			; CX and DX again
pr9:	pop	di
	pop	si
	pop	bx
	ret
ENDPROC	pm_rw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pm_dma
;
; Gets the address of ES:BP for readwrite_sectors' DMA boundary check, which
; in protected mode can't be computed from ES.
;
; Inputs:
;	AL = # sectors
;
; Outputs:
;	BX = low 16 bits of ES:BP's address
;	ZF set if the diskette BIOS can reach it (see pm_rw); otherwise,
;	ZF clear, AL = # sectors that fit in ddbuf
;
; Modifies:
;	AL, BX
;
; Called by:
;	readwrite_sectors
;
DEFPROC	pm_dma
	push	ax
	push	cx
	push	dx
	mov	bx,bp
	call	pm_addr			; DX:CX = address of ES:BP
	mov	bx,cx
	sub	cx,BIOS_DATA
	sbb	dx,0			; ZF set if it's within 64K of 400h
	pop	dx
	pop	cx
	pop	ax
	jz	pd9
	cmp	al,cs:[rw_pm]		; do they all fit in our buffer?
	jbe	pd8			; yes
	mov	al,cs:[rw_pm]		; no, so AL = as many as do
pd8:	test	al,al			; (AL is non-zero, so ZF is clear)
pd9:	ret
ENDPROC	pm_dma

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pm_addr
;
; Returns the address of a buffer (in protected mode, from its selector's
; base).
;
; Inputs:
;	ES:BX -> buffer
;
; Outputs:
;	DX:CX = address of ES:BX
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	pm_dma, pm_rw
;
DEFPROC	pm_addr
	push	bx
	mov	bx,es
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL
	call	far ptr DDINT_CPU	; DX:CX = base of ES
	pop	bx
	add	cx,bx
	adc	dx,0
	ret
ENDPROC	pm_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddfdd_init
;
; Driver initialization.
;
; Inputs:
;	ES:BX -> DDPI
;
; Outputs:
;	DDPI's DDPI_UNITS and DDPI_END updated, and DDP_CONTEXT = offset of
;	our FDDBUF
;
; Modifies:
;	Any
;
; Called by:
;	FDD
;
DEFPROC	ddfdd_init,far
;
; PC AT-class machines (model byte FCh at F000:FFFEh) have a fixed disk
; BIOS that uses programmed I/O, so hard disk transfers aren't subject to
; 64K DMA boundaries (see readwrite_sectors).
;
	mov	ax,0F000h
	mov	ds,ax
	ASSUME	DS:NOTHING
	cmp	byte ptr ds:[0FFFEh],0FCh	; PC AT model byte?
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	mov	ax,[EQUIP_FLAG]
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	jne	ddin0				; not a PC AT
	mov	[rw_pio],80h
;
; We're not keeping any of this code, but we are reserving 512 bytes
; for an internal sector buffer (ddbuf), which begins at pm_rw (and
; overlays the code that only protected mode needs), or at fdd_chg (see
; below), unless we're in protected mode (AH is unchanged, ie, zero, if
; there's no CPU).
;
; In protected mode, ddbuf follows the last driver instead, and it holds a
; track of the drive with the most sectors per track, since most buffers go
; through it (see readwrite_sectors); a drive that isn't there has no sectors,
; so it always holds at least one.  devinit provides it (see set_ddbuf), below
; 64K, so the diskette BIOS can reach all of it (see pm_rw).
;
ddin0:	push	ax
;
; If the BIOS has FDC_GETTYPE (ie, a PC AT or later), its drives may have
; change lines, so install the handlers that use them (see chg_mediachk);
; otherwise, in real mode, ddbuf begins with their code.
;
	mov	ah,FDC_GETTYPE
	mov	dl,0			; DL = BIOS drive #
	int	INT_FDC			; carry set if there's no such function
	jnc	ddin0a
	mov	[ddbuf_ptr]._OFF,offset fdd_chg
	jmp	short ddin0b
ddin0a:	mov	CMDTBL[DDC_MEDIACHK * 2],offset chg_mediachk
	mov	CMDTBL[DDC_BUILDBPB * 2],offset chg_buildbpb
	mov	byte ptr ds:[chg_jmp],OP_JMP
	mov	word ptr ds:[chg_jmp+1],offset chg_retry - offset chg_jmp - 3
ddin0b:	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU	; AH = CPUF_* flags
	mov	cx,[ddbuf_ptr]._OFF
	add	cx,512			; CX = end of ddbuf in real mode
	test	ah,CPUF_PM		; protected mode?
	jz	ddin4			; no
	push	bx
	push	es
	mov	si,1			; SI = # sectors in ddbuf
	mov	dx,si			; DL = BIOS drive #
ddin1:	push	dx
	mov	ah,HDC_GETPARMS
	int	INT_FDC			; CL bits 0-5 = sectors per track
	pop	dx
	jc	ddin2
	and	cx,3Fh
	cmp	si,cx			; more than any other drive so far?
	jae	ddin2			; no
	mov	si,cx
ddin2:	dec	dx
	jns	ddin1
	pop	es
	pop	bx
	cmp	si,FDD_BUFSECS		; more than we allow?
	jbe	ddin3			; no
	mov	si,FDD_BUFSECS
ddin3:	mov	ax,si
	mov	[rw_pm],al
	mov	cx,offset ddfdd_init	; keep pm_rw (etc)
ddin4:	pop	ax
	mov	es:[bx].DDPI_END._OFF,cx
	mov	es:[bx].DDP_CONTEXT,offset rw_pm
	mov	ds:[0].DDH_REQUEST,offset DEV:ddfdd_req
	mov	[ddbuf_ptr]._SEG,ds	; (our data segment)
;
; Determine how many floppy disk drives are in the system.
;
	sub	cx,cx
	test	al,EQ_IPL_DRIVE
	jz	ddin9
	and	ax,EQ_NUM_DRIVES
	mov	cl,6
	shr	ax,cl
	inc	ax
	xchg	cx,ax
ddin9:	mov	es:[bx].DDPI_UNITS,cl
	ret
ENDPROC	ddfdd_init

CODE	ends

DATA	segment para public 'DATA'

ddfdd_end	db	16 dup(0)

DATA	ends

	end
