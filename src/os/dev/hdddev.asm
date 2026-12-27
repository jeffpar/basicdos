;
; BASIC-DOS Hard Drive Controller Device Driver
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This driver supports IBM PC XT (model 5160) and PC AT (model 5170) hard
; disks, by way of the ROM BIOS (INT 13h with drive numbers 80h and up).  At
; initialization, it reads the Master Boot Record (MBR) of every hard disk, and
; every FAT partition becomes a "volume" (ie, a unit of this driver), which
; the kernel presents as drives C:, D:, etc (see sysinit).  FAT32 volumes
; require BASDOS32 (see DOS_CPU), and so do volumes that end beyond cylinder
; 1023, which also require a BIOS with the INT 13h extensions (see edd_rw).
;
; Compared to the FDD driver, this driver is simpler in some respects (eg, no
; media changes), and more complicated in others (eg, every LBA is relative
; to the start of its volume).  Since INT 13h works the same way for hard
; disks as it does for diskettes (including, on an XT, DMA transfers that
; can't cross 64K boundaries), all our reads and writes are done by the FDD
; driver (see FDDX in dev.inc), using the geometry and volume start in our
; BPBs, so the FDD driver must be loaded too.  The exception is any volume that
; needs the INT 13h extensions, whose reads and writes we do (see edd_req).
;
; A hard disk with no FAT partitions (eg, a new disk, with no MBR) is still
; given a unit: the whole disk, whose media is unknown until it's partitioned
; and formatted.  That's what FORMAT uses: IOCTL_GETPART returns a disk's
; geometry and partition table, IOCTL_SETPART writes a new MBR (with our MBR
; code and a partition table) to such a disk and makes the unit its first FAT
; partition, and IOCTL_SETPARMS gives a volume a BPB, so that it can be
; written (see ddhdd_ioctl).
;
	BIOSAPI equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	cpu.inc

DEV	group	CODE,DATA

CODE	segment para public 'CODE'

	public	HDD
HDD 	DDH	<offset DEV:ddhdd_end+16,,DDATTR_COLON+DDATTR_BLOCK+DDATTR_IOCTL,offset ddhdd_init,-1,2020202020444448h>

	DEFLBL	CMDTBL,word
	dw	ddhdd_none,  ddhdd_mediachk, ddhdd_buildbpb, ddhdd_ioctl
	dw	ddhdd_rw,    ddhdd_none,     ddhdd_none,     ddhdd_none
	dw	ddhdd_rw,    ddhdd_none,     ddhdd_none,     ddhdd_none
	dw	ddhdd_none,  ddhdd_none,     ddhdd_none,     ddhdd_none
	dw	ddhdd_none,  ddhdd_none,     ddhdd_none,     ddhdd_none
	DEFABS	CMDTBL_SIZE,<($ - CMDTBL) SHR 1>
;
; The volume table describes each volume (ie, unit) of this driver.
;
VOL		struc
VOL_DRIVE	db	?		; 00h: BIOS drive # (eg, 80h)
VOL_HEADS	db	?		; 01h: # heads
VOL_TRACKSECS	db	?		; 02h: sectors per track
VOL_EDD		db	?		; 03h: non-zero to use edd_rw
VOL_CYLSECS	dw	?		; 04h: sectors per cylinder
VOL_START	dd	?		; 06h: LBA of 1st sector of volume
VOL_CYLS	dw	?		; 0Ah: cylinders (see IOCTL_GETPART)
VOL		ends

MAX_VOLS	equ	8		; max volumes (on any number of disks)
PART_TABLE	equ	1BEh		; offset of partition table in MBR
PART_TYPE	equ	4		; offset of partition type in entry
PART_LBA	equ	8		; offset of partition LBA in entry
PART_SECS	equ	12		; offset of partition size in entry
PART_FAT12	equ	01h		; FAT12 partition type
PART_FAT16	equ	04h		; FAT16 with fewer than 65536 sectors
PART_FAT16B	equ	06h		; FAT16 with 65536 or more
PART_FAT32	equ	0Bh		; FAT32
PART_FAT32L	equ	0Ch		; FAT32 (for LBA requests)
PART_FAT16L	equ	0Eh		; FAT16B (for LBA requests)

	DEFBYTE	hdd_base,2		; drive # of the first volume
	DEFBYTE	hdd_vols,0		; # volumes
	DEFBYTE	hdd_big,0		; non-zero if BASDOS32 (see DOS_CPU)
	DEFLBL	vol_table,byte
	db	(size VOL) * MAX_VOLS dup (0)

	DEFPTR	fdd_rw,0		; FDD driver's FDDX_RW entry
	DEFPTR	fdd_rdbuf,0		; FDD driver's FDDX_RDBUF entry
	DEFPTR	fdd_mbr,0		; FDD driver's FDDX_MBR entry

        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddhdd_req
;
; Driver request: calls the request's CMDTBL handler.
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
;	ddhdd_init (sets DDH_REQUEST)
;
        ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	ddhdd_req,far
	mov	di,bx		; ES:DI -> DDP
	mov	bl,es:[di].DDP_CMD
	cmp	bl,CMDTBL_SIZE
	jb	ddq1
	mov	bl,0
ddq1:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	bh,0
	add	bx,bx
	call	CMDTBL[bx]
	ret
ENDPROC	ddhdd_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddhdd_mediachk
;
; Hard disk media never changes, so the media is "unchanged", unless the BPB
; hasn't been built yet.
;
; Inputs:
;	ES:DI -> DDP
;
; Outputs:
;	DDP_CONTEXT contains the MC (media check) status code
;
; Modifies:
;	AX, SI, DS
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddhdd_mediachk
	lds	si,es:[di].DDPRW_BPB
	ASSUME	DS:NOTHING	; DS:SI -> BPB
	mov	ax,MC_UNCHANGED
	cmp	[si].BPB_SECBYTES,0	; has the BPB been built yet?
	jne	mc9			; yes
	mov	ax,MC_CHANGED
mc9:	mov	es:[di].DDP_CONTEXT,ax
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	ddhdd_mediachk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddhdd_buildbpb
;
; We read the boot sector of the volume, and then init_bpb copies its BPB (up
; to BPB_HIDDENSECS) and fills in the rest of the BPB (and our BPB extensions),
; using the drive geometry and volume location that we found during
; initialization.
;
; BASDOS supports only FAT12/FAT16 volumes with 16-bit sector numbers, so for
; that kernel, any other volume is reported as unknown media.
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
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddhdd_buildbpb
	push	di
	push	es
	mov	al,es:[di].DDP_UNIT	; AL = drive #
	les	di,es:[di].DDPRW_BPB	; ES:DI -> BPB
	ASSUME	ES:NOTHING
	mov	es:[di].BPB_DRIVE,al
	mov	es:[di].BPB_SECBYTES,0	; the BPB isn't valid (yet)
	call	get_vol			; CS:BX -> VOL
	mov	ax,DDERR_UNKUNIT
	jnc	bb1
bb0:	stc
	jmp	bb8
bb1:	call	set_geo			; set the BPB's geometry and location
;
; Read the volume's boot sector (ie, relative LBA 0) into the FDD's buffer.
;
	push	bx
	push	es
	sub	dx,dx			; DX = LBA (0)
	cmp	cs:[bx].VOL_EDD,dl	; does it need the INT 13h extensions?
	je	bb1a			; no
	call	edd_boot		; ES:BP -> FDD's buffer
	jmp	short bb1b
bb1a:	push	es
	pop	ds
	ASSUME	DS:NOTHING
	mov	si,di			; DS:SI -> BPB
	mov	al,cs:[bx].VOL_DRIVE	; AL = BIOS drive #
	call	cs:[fdd_rdbuf]		; ES:BP -> FDD's buffer
bb1b:	push	es
	pop	ds
	pop	es			; ES:DI -> BPB again
	pop	bx			; CS:BX -> VOL again
	jc	bb0
	lea	si,[bp+BOOT_BPB]	; DS:SI -> boot sector's BPB
	call	init_bpb

bb8:	pop	es
	pop	di
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	jnc	bb9
	mov	ah,DDSTAT_ERROR SHR 8
	mov	es:[di].DDP_STATUS,ax
bb9:	ret
ENDPROC	ddhdd_buildbpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; init_bpb
;
; Copies the standard BPB fields (from a boot sector, or from IOCTL_SETPARMS)
; to the BPB provided, restores the geometry and location from the volume
; table, and then fills in the rest of the BPB, after making sure we can
; support the volume (512-byte sectors, and a power-of-two number of sectors
; per cluster).
;
; If it has 32-bit sector numbers and the kernel is BASDOS32, we supply only
; BPB_LARGESECS, BPB_CLUSLOG2, and BPB_CLUSBYTES, and the kernel does the rest
; (see set_bpb32 in fat32.asm).
;
; Inputs:
;	CS:BX -> VOL
;	DS:SI -> BPB data (BPB_HIDDENSECS bytes, or through BPB_LARGESECS)
;	ES:DI -> BPB to initialize
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, AX = DDERR_UNKMEDIA,
;	and BPB_SECBYTES is zero
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	ddhdd_buildbpb, set_parms
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	init_bpb
	push	di
	mov	cx,BPB_HIDDENSECS
	rep	movsb
	pop	di
	call	set_geo
	sub	ax,ax
	mov	es:[di].BPB_LARGESECS.LW,ax
	mov	es:[di].BPB_LARGESECS.HW,ax
	mov	es:[di].BPB_DEVICE._OFF,ax
	mov	es:[di].BPB_DEVICE._SEG,cs
	mov	ah,TIME_GETTICKS
	int	INT_TIME		; CX:DX is current tick count
	mov	es:[di].BPB_TIMESTAMP._OFF,dx
	mov	es:[di].BPB_TIMESTAMP._SEG,cx
;
; Make sure we can support the volume (512-byte sectors, and a power-of-two
; number of sectors per cluster).
;
	cmp	es:[di].BPB_SECBYTES,512
	jne	bb5
	mov	dx,es:[di].BPB_DISKSECS
	test	dx,dx			; more than 65535 sectors?
	jnz	bb5b			; no
;
; Without its extensions, the BIOS can't reach cylinder 1024 or beyond, so make
; sure that the volume ends before that.
;
	mov	ax,[si+BPB_LARGESECS-BPB_HIDDENSECS].LW
	mov	cx,[si+BPB_LARGESECS-BPB_HIDDENSECS].HW
	mov	es:[di].BPB_LARGESECS.LW,ax
	mov	es:[di].BPB_LARGESECS.HW,cx
	cmp	cs:[bx].VOL_EDD,dl	; using the extensions?
	jne	bb5b			; yes (and DX is zero)
	xchg	bx,ax
	add	bx,es:[di].BPB_HIDDENSECS.LW
	adc	cx,es:[di].BPB_HIDDENSECS.HW
	jc	bb5
	mov	ax,1024
	mul	es:[di].BPB_CYLSECS	; DX:AX = # sectors it can reach
	sub	ax,bx
	sbb	dx,cx
	jnc	bb5a
bb5:	jmp	bb7
bb5a:	sub	dx,dx			; DX = 0 (32-bit sector numbers)
bb5b:	sub	cx,cx
	mov	al,es:[di].BPB_CLUSSECS
	test	al,al			; calculate LOG2 of CLUSSECS
	jz	bb5
bb6:	shr	al,1
	jc	bb6a
	inc	cx
	jmp	bb6
bb6a:	jnz	bb7			; CLUSSECS isn't a power-of-two
	mov	es:[di].BPB_CLUSLOG2,cl
	mov	ax,512
	shl	ax,cl			; use CLUSLOG2 to calculate CLUSBYTES
	mov	es:[di].BPB_CLUSBYTES,ax
	test	dx,dx			; 32-bit sector numbers?
	jnz	bb6c			; no
	cmp	cs:[hdd_big],dl		; yes, is the kernel BASDOS32?
	jne	bb6b			; yes, and it does the rest
bb6c:
;
; Calculate the LBAs of the root directory and the first data sector.
;
	mov	ax,es:[di].BPB_FATSECS
	mov	dl,es:[di].BPB_FATS
	mov	dh,0
	mul	dx
	add	ax,es:[di].BPB_RESSECS
	mov	es:[di].BPB_LBAROOT,ax
	xchg	bx,ax			; BX = LBAROOT
	mov	ax,es:[di].BPB_DIRENTS
	add	ax,(512 / size DIRENT) - 1
	mov	dx,512 / size DIRENT
	div	dl			; AL = # root directory sectors
	mov	ah,0
	add	ax,bx
	mov	es:[di].BPB_LBADATA,ax
;
; Finally, calculate total clusters (total data sectors divided by sectors
; per cluster, or just another shift using CLUSLOG2).  The kernel selects
; FAT12 or FAT16 from this count; FAT32 volumes are unsupported.
;
	xchg	bx,ax			; BX = LBADATA
	sub	dx,dx
	mov	ax,es:[di].BPB_DISKSECS
	test	ax,ax
	jnz	bb6d
	mov	ax,es:[di].BPB_LARGESECS.LW
	mov	dx,es:[di].BPB_LARGESECS.HW
bb6d:	sub	ax,bx
	sbb	dx,0			; DX:AX = total data sectors
	jcxz	bb6f
bb6e:	shr	dx,1
	rcr	ax,1
	loop	bb6e			; DX:AX = data clusters
bb6f:	mov	es:[di].BPB_CLUSTERS,ax
	test	dx,dx
	jnz	bb7			; there are far too many
	cmp	ax,CLN_FAT16		; fewer than 65525 clusters means FAT12/FAT16
	jae	bb7			; FAT32 is not supported
	mov	ax,512
	mov	es:[di].BPB_SECBYTES,ax	; the BPB is valid now
bb6b:	clc
	ret
bb7:	mov	es:[di].BPB_SECBYTES,0	; the BPB isn't valid
	mov	ax,DDERR_UNKMEDIA
	stc
	ret
ENDPROC	init_bpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_geo
;
; Sets a BPB's geometry and location from a VOL.
;
; Inputs:
;	CS:BX -> VOL
;	ES:DI -> BPB
;
; Outputs:
;	The BPB's geometry and location (BPB_HIDDENSECS) are set from the VOL
;
; Modifies:
;	AX
;
; Called by:
;	ddhdd_buildbpb, init_bpb
;
DEFPROC	set_geo
	mov	ah,0
	mov	al,cs:[bx].VOL_TRACKSECS
	mov	es:[di].BPB_TRACKSECS,ax
	mov	al,cs:[bx].VOL_HEADS
	mov	es:[di].BPB_DRIVEHEADS,ax
	mov	ax,cs:[bx].VOL_CYLSECS
	mov	es:[di].BPB_CYLSECS,ax
	mov	ax,cs:[bx].VOL_START.LW
	mov	es:[di].BPB_HIDDENSECS.LW,ax
	mov	ax,cs:[bx].VOL_START.HW
	mov	es:[di].BPB_HIDDENSECS.HW,ax
	ret
ENDPROC	set_geo

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddhdd_rw
;
; Reads and writes are done by the FDD driver (see fdd_rw in fdddev.asm),
; using our BPB and the volume's BIOS drive #, unless the volume needs the INT
; 13h extensions (see edd_req).
;
; Inputs:
;	ES:DI -> DDPRW
;
; Outputs:
;	DDPRW updated appropriately
;
; Modifies:
;	AX, BX, CX, DX, BP, SI, DS
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddhdd_rw
	mov	al,es:[di].DDP_UNIT
	call	get_vol			; CS:BX -> VOL
	jc	hrw8
	cmp	cs:[bx].VOL_EDD,0	; does it need the INT 13h extensions?
	jne	hrw1			; yes
	mov	al,cs:[bx].VOL_DRIVE	; AL = BIOS drive #
	call	[fdd_rw]
	ret
hrw1:	jmp	edd_req
hrw8:	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKUNIT
	ret
ENDPROC	ddhdd_rw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddhdd_none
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
;	CMDTBL, ddhdd_ioctl
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddhdd_none
	mov	es:[di].DDP_STATUS,DDSTAT_ERROR + DDERR_UNKCMD
	ret
ENDPROC	ddhdd_none

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddhdd_ioctl
;
; IOCTL_SETPARMS copies a BPB from DDPRW_ADDR to the volume's BPB (see
; init_bpb), IOCTL_GETPART stores a PARTINFO (the disk's geometry, the drive
; letter of each partition, and the partition table) at DDPRW_ADDR (see
; get_part), and IOCTL_SETPART writes a new MBR with the partition table at
; DDPRW_ADDR (see set_part).  Errors are returned to the caller.
;
; Inputs:
;	ES:DI -> DDPRW (DDP_CODE = IOCTL code)
;
; Outputs:
;	DDP_STATUS and DDP_CONTEXT (the # of bytes stored, if any) updated
;
; Modifies:
;	AX, BX, CX, DX, SI, BP, DS
;
; Called by:
;	CMDTBL
;
	ASSUME	CS:CODE, DS:CODE, ES:NOTHING, SS:NOTHING
DEFPROC	ddhdd_ioctl
	mov	al,es:[di].DDP_CODE
	cmp	al,IOCTL_SETPARMS
	je	dio1
	cmp	al,IOCTL_GETPART
	je	dio2
	cmp	al,IOCTL_SETPART
	je	dio3
	jmp	ddhdd_none
dio1:	push	di
	push	es
	call	set_parms
	jmp	short dio7
dio2:	push	di
	push	es
	call	get_part
	jmp	short dio7
dio3:	push	di
	push	es
	call	set_part
dio7:	pop	es
	pop	di
	mov	es:[di].DDP_CONTEXT,dx
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	jnc	dio9
	mov	ah,DDSTAT_ERROR SHR 8
	mov	es:[di].DDP_STATUS,ax
dio9:	ret
ENDPROC	ddhdd_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_parms (IOCTL_SETPARMS)
;
; Sets a volume's BPB from the caller's.
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_ADDR -> BPB data, DDPRW_LENGTH = its length)
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, AX = error code
;	DX = 0
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	ddhdd_ioctl
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_parms
	mov	al,es:[di].DDP_UNIT
	call	get_vol			; CS:BX -> VOL
	mov	ax,DDERR_BADREQ
	jc	sp9
	cmp	es:[di].DDPRW_LENGTH,BPB_HIDDENSECS ; enough for a BPB?
	jb	sp8				    ; no
	lds	si,es:[di].DDPRW_ADDR	; DS:SI -> caller's BPB
	les	di,es:[di].DDPRW_BPB	; ES:DI -> volume's BPB
	call	init_bpb
sp9:	mov	dx,0			; (flags are unaffected)
	ret
sp8:	stc
	jmp	short sp9
ENDPROC	set_parms

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_part (IOCTL_GETPART)
;
; Reads the MBR of the unit's disk and stores a PARTINFO at DDPRW_ADDR.
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_ADDR -> buffer, DDPRW_LENGTH = its length)
;
; Outputs:
;	Carry clear if successful (DX = size PARTINFO); otherwise, carry set,
;	AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, DS, ES
;
; Called by:
;	ddhdd_ioctl
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	get_part
	mov	al,es:[di].DDP_UNIT
	call	get_vol			; CS:BX -> VOL
	mov	ax,DDERR_BADREQ
	jc	gp9
	cmp	es:[di].DDPRW_LENGTH,size PARTINFO ; enough room?
	jb	gp8				   ; no
	push	bx
	push	di
	push	es
	mov	al,cs:[bx].VOL_DRIVE
	mov	ah,FDC_READ
	call	cs:[fdd_mbr]		; ES:BP -> MBR
	push	es
	pop	ds
	mov	si,bp			; DS:SI -> MBR
	pop	es
	pop	di			; ES:DI -> DDPRW again
	pop	bx			; CS:BX -> VOL again
	jc	gp9
	les	di,es:[di].DDPRW_ADDR	; ES:DI -> PARTINFO
	mov	ax,cs:[bx].VOL_CYLS
	stosw				; PI_CYLS
	mov	ax,word ptr cs:[bx].VOL_HEADS
	stosw				; PI_HEADS, PI_TRACKSECS
	mov	al,cs:[bx].VOL_DRIVE
	mov	ah,0
	cmp	word ptr [si+510],0AA55h; valid MBR?
	jne	gp1			; no
	inc	ah			; yes
gp1:	stosw				; PI_DRIVE, PI_VALID
	push	si
	add	si,PART_TABLE		; DS:SI -> partition table
	mov	cx,4
gp2:	mov	al,[si+PART_TYPE]
	test	al,al			; no drive letter if it's unused
	jz	gp4
	call	find_vol		; AL = drive letter, if any
gp4:	stosb				; PI_LETTERS
	add	si,16
	loop	gp2
	pop	si
	add	si,PART_TABLE
	mov	cx,32
	rep	movsw			; PI_TABLE
	mov	dx,size PARTINFO	; DX = # bytes stored (carry clear)
	ret
gp8:	stc
gp9:	ret
ENDPROC	get_part

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_vol
;
; Finds the volume (drive letter) that begins at a partition.
;
; Inputs:
;	CS:BX -> a VOL on the disk
;	DS:SI -> a partition entry on the same disk
;
; Outputs:
;	AL = drive letter of the volume that begins at the partition (0 if none)
;
; Modifies:
;	AX
;
; Called by:
;	get_part
;
DEFPROC	find_vol
	push	bx
	push	cx
	push	dx
	mov	dl,cs:[bx].VOL_DRIVE	; DL = BIOS drive #
	mov	cl,cs:[hdd_vols]
	mov	ch,0			; CX = # volumes
	mov	bx,offset vol_table
	mov	al,cs:[hdd_base]
	add	al,'A'			; AL = drive letter of the first volume
	jcxz	fv8
fv1:	cmp	cs:[bx].VOL_DRIVE,dl	; same disk?
	jne	fv2			; no
	push	ax
	mov	ax,[si+PART_LBA]
	cmp	cs:[bx].VOL_START.LW,ax
	jne	fv1a
	mov	ax,[si+PART_LBA+2]
	cmp	cs:[bx].VOL_START.HW,ax
fv1a:	pop	ax			; (flags are unaffected)
	je	fv9			; same start, so it's the volume
fv2:	inc	ax			; next drive letter
	add	bx,size VOL
	loop	fv1
fv8:	mov	al,0
fv9:	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	find_vol

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_part (IOCTL_SETPART)
;
; Writes a new MBR, consisting of our MBR code (see mbr_code), the caller's
; partition table, and the signature, to a disk that has no partitions (ie,
; the unit is the whole disk; see add_vols), and then makes the unit the first
; FAT partition in the table, which IOCTL_SETPARMS can then initialize.
;
; Inputs:
;	ES:DI -> DDPRW (DDPRW_ADDR -> 64-byte partition table)
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, AX = error code
;	DX = 0
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, DS, ES
;
; Called by:
;	ddhdd_ioctl
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	set_part
	mov	al,es:[di].DDP_UNIT
	call	get_vol			; CS:BX -> VOL
	mov	ax,DDERR_BADREQ
	jnc	stp0
stp0a:	jmp	stp8
stp0:	cmp	es:[di].DDPRW_LENGTH,64	; a whole partition table?
	jb	stp0a			; no
	mov	cx,cs:[bx].VOL_START.LW
	or	cx,cs:[bx].VOL_START.HW	; is the unit the whole disk?
	jnz	stp0a			; no
	push	bx
	push	di
	push	es
	mov	ah,0
	call	cs:[fdd_mbr]		; ES:BP -> FDD buffer
	mov	di,bp
	push	cs
	pop	ds
	mov	si,offset mbr_code	; DS:SI -> our MBR code
	mov	cx,MBR_SIZE
	rep	movsb
	sub	ax,ax
	mov	cx,PART_TABLE - MBR_SIZE
	rep	stosb			; zero the rest of the code area
	pop	ds
	pop	si			; DS:SI -> DDPRW
	push	si
	push	ds
	lds	si,[si].DDPRW_ADDR	; DS:SI -> partition table
	mov	cx,32
	rep	movsw			; copy the partition table
	mov	ax,0AA55h
	stosw				; and add the signature
	pop	es
	pop	di			; ES:DI -> DDPRW again
	pop	bx			; CS:BX -> VOL again
	mov	al,cs:[bx].VOL_DRIVE
	mov	ah,FDC_WRITE
	push	bx
	push	di
	push	es
	call	cs:[fdd_mbr]		; write the MBR (modifies BX, ES:BP)
	pop	es
	pop	di			; ES:DI -> DDPRW again
	pop	bx			; CS:BX -> VOL again
	jc	stp9
;
; Make the unit the first partition in the table (the only one FORMAT creates,
; which is always a FAT partition); if there isn't one, the unit remains the
; whole disk.
;
	lds	si,es:[di].DDPRW_ADDR
	mov	cx,4
stp3:	cmp	byte ptr [si+PART_TYPE],ch ; (CH is zero)
	jne	stp4
	add	si,16
	loop	stp3
	jmp	short stp7		; (carry is clear)
stp4:	mov	es,cs:[0].DDH_DATA
	mov	ax,[si+PART_LBA]
	mov	es:[bx].VOL_START.LW,ax
	mov	ax,[si+PART_LBA+2]
	mov	es:[bx].VOL_START.HW,ax
stp7:	sub	dx,dx			; (carry is clear)
	ret
stp8:	stc
stp9:	mov	dx,0			; (flags are unaffected)
	ret
ENDPROC	set_part

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; The MBR that set_part writes, modeled on the pc.js MBR (tools/pc/mbr.asm in
; the PCjs repository) without its drive tables: it moves itself from 7C00h to
; MBR_ORG (7E00h), finds the active partition (rejecting a table with more
; than one, or with any status other than active or inactive), loads the
; partition's boot sector at 7C00h, and jumps to it with SI -> the partition
; entry (which some boot sectors rely on).  Since it runs at MBR_ORG, the
; addresses of its messages are computed from there.
;
MBR_ORG		equ	7E00h

	DEFLBL	mbr_code,byte
	cli
	xor	ax,ax
	mov	ss,ax
	mov	sp,7C00h		; stack below 7C00h
	mov	ds,ax
	mov	es,ax
	sti
	cld
	mov	si,sp			; DS:SI -> 7C00h
	mov	di,MBR_ORG		; ES:DI -> MBR_ORG
	mov	cx,100h
	rep	movsw			; move the MBR to MBR_ORG
	mov	bx,MBR_ORG + (mbr1 - mbr_code)
	jmp	bx			; continue at MBR_ORG
mbr1:	mov	cl,4			; CX = # entries (CH is zero)
	xor	di,di			; DI -> active entry, if any
	mov	si,MBR_ORG + PART_TABLE	; DS:SI -> partition table
mbr2:	cmp	byte ptr [si],80h	; active?
	je	mbr3			; yes
	cmp	byte ptr [si],0		; inactive?
	jne	mbr7			; no, the table is invalid
mbr2a:	add	si,16
	loop	mbr2
	test	di,di			; was there an active entry?
	jnz	mbr4			; yes
	int	18h			; no, so start ROM BASIC
mbr3:	test	di,di			; a second active entry?
	jnz	mbr7			; yes, the table is invalid
	mov	dx,[si]			; DL = drive # (80h), DH = head
	mov	ax,[si+2]		; AL = sector, AH = cylinder
	mov	di,si			; DI -> active entry
	jmp	mbr2a
mbr4:	mov	bp,5			; BP = retries
	mov	bx,sp			; ES:BX -> 7C00h
	xchg	cx,ax			; CH = cylinder, CL = sector
mbr5:	mov	ax,0201h		; AH = read, AL = 1 sector
	int	13h
	jnc	mbr6
	xor	ax,ax
	int	13h			; reset the drive and retry
	dec	bp
	jnz	mbr5
	mov	si,MBR_ORG + (mbr_err - mbr_code)
;
; Display the message at DS:SI and stop.
;
mbr8:	lodsb
	test	al,al
mbr9:	jz	mbr9			; end of message, so stop here
	mov	ah,0Eh
	mov	bx,7			; BH = page 0, BL = attribute 07h
	int	10h
	jmp	mbr8
mbr7:	mov	si,MBR_ORG + (mbr_inv - mbr_code)
	jmp	mbr8
mbr6:	mov	si,MBR_ORG + (mbr_mis - mbr_code)
	cmp	word ptr [bx+1FEh],0AA55h
	jne	mbr8			; no boot sector signature
	mov	si,di			; SI -> active entry
	jmp	sp			; jump to 7C00h
mbr_inv	db	"Invalid partition table",0
mbr_err	db	"Error loading operating system",0
mbr_mis	db	"Missing operating system",0
	DEFABS	MBR_SIZE,<$ - mbr_code>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_vol
;
; Returns the VOL of a drive #.
;
; Inputs:
;	AL = drive #
;
; Outputs:
;	If carry clear, CS:BX -> VOL
;
; Modifies:
;	AX, BX
;
; Called by:
;	ddhdd_buildbpb, ddhdd_rw, get_part, set_parms, set_part
;
	ASSUME	DS:NOTHING
DEFPROC	get_vol
	sub	al,cs:[hdd_base]	; AL = unit #
	jb	gv9
	cmp	al,cs:[hdd_vols]
	cmc
	jc	gv9			; unit # too large
	mov	ah,size VOL
	mul	ah
	xchg	bx,ax
	add	bx,offset vol_table	; (carry clear)
gv9:	ret
ENDPROC	get_vol

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; edd_req
;
; Performs a read or write request for a volume that needs the INT 13h
; extensions.  A request is at most 127 sectors (see DDPRW_LENGTH), which is
; also the most that the extensions allow.
;
; We keep this code (through edd_rw) only if there's such a volume (see
; ddhdd_init).
;
; Inputs:
;	CS:BX -> VOL
;	ES:DI -> DDPRW (DDC_READ or DDC_WRITE)
;
; Outputs:
;	DDPRW updated appropriately
;
; Modifies:
;	AX, CX, DX, BP, SI, DS
;
; Called by:
;	ddhdd_rw
;
	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING
DEFPROC	edd_req
	push	es
	mov	cl,byte ptr es:[di].DDPRW_LENGTH.HB
	shr	cl,1			; CL = # sectors
	mov	ah,HDC_EXTREAD
	cmp	es:[di].DDP_CMD,DDC_READ
	je	er1
	inc	ah			; AH = HDC_EXTWRITE
er1:	mov	dx,es:[di].DDPRW_LBA
	mov	si,es:[di].DDPRW_OFFSET	; SI:DX = LBA
	les	bp,es:[di].DDPRW_ADDR
	call	edd_rw
	pop	es
	mov	es:[di].DDP_STATUS,DDSTAT_DONE
	jc	er8
	mov	es:[di].DDPRW_LENGTH,0
	ret
er8:	mov	ah,DDSTAT_ERROR SHR 8
	mov	es:[di].DDP_STATUS,ax
	ret
	ASSERT	HDC_EXTWRITE,EQ,<HDC_EXTREAD + 1>
ENDPROC	edd_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; edd_boot
;
; Reads the boot sector of a volume that needs the INT 13h extensions into the
; FDD driver's buffer.
;
; Inputs:
;	CS:BX -> VOL
;	DX = 0
;
; Outputs:
;	Same as edd_rw, and ES:BP -> FDD driver's buffer
;
; Modifies:
;	AX, CX, DX, BP, SI, DS, ES
;
; Called by:
;	ddhdd_buildbpb
;
DEFPROC	edd_boot
	mov	ah,dl
	call	cs:[fdd_mbr]		; ES:BP -> FDD's buffer (AH is zero)
	mov	ah,HDC_EXTREAD
	mov	cl,1			; CL = # sectors
	mov	si,dx			; SI:DX = LBA (0)
ENDPROC	edd_boot			; (falls into edd_rw)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; edd_rw
;
; Reads or writes sectors with the INT 13h extensions, which use an LBA, so
; they aren't limited to 1024 cylinders.
;
; In protected mode, the BIOS gets a selector of the buffer's own, with an
; offset of zero, for the same reason as in the FDD driver's pm_rw (the BIOS
; may normalize the address).  The packet is on the stack, so its segment is a
; valid selector already.
;
; Inputs:
;	AH = HDC_EXTREAD or HDC_EXTWRITE
;	CL = # sectors
;	SI:DX = LBA (relative to the volume)
;	CS:BX -> VOL
;	ES:BP -> buffer
;
; Outputs:
;	Carry clear if successful; otherwise, carry set, AX = driver error
;	code (ie, the BIOS error code)
;
; Modifies:
;	AX, CX, DX, SI, DS
;
; Called by:
;	edd_req, edd_boot (falls into it)
;
DEFPROC	edd_rw
	push	bx
	push	di
	push	bp
	push	es
	add	dx,cs:[bx].VOL_START.LW
	adc	si,cs:[bx].VOL_START.HW	; SI:DX = absolute LBA
	mov	ch,0
	push	ax
	push	cx
	push	dx
	push	si
	db	0Fh,01h,0E0h		; SMSW AX (BASDOS32 has an 80386)
	test	al,1			; protected mode?
	jz	ew1			; no
	push	bx
	mov	bx,es
	mov	ax,(CPU_SEGINFO SHL 8) OR ADDR_SEL
	call	far ptr DDINT_CPU	; DX:CX = base of ES
	add	cx,bp
	adc	dx,0			; DX:CX = address of ES:BP
	sub	si,si
	mov	di,0FFFFh		; SI:DI = length (any transfer fits)
	mov	ax,CPU_MAP SHL 8	; (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = selector
	pop	bx
	jc	ew7			; no selector
	mov	es,ax
	sub	bp,bp			; ES:BP -> buffer
ew1:	pop	si
	pop	dx
	pop	cx
	pop	ax
	mov	di,sp			; DI = SP without the packet
	push	ax			; save the function
	sub	ax,ax
	push	ax
	push	ax			; bits 32-63 of the LBA
	push	si
	push	dx			; bits 0-31 of the LBA
	push	es
	push	bp			; buffer
	push	cx			; # sectors
	mov	al,16
	push	ax			; size of the packet
	mov	si,sp
	push	ss
	pop	ds			; DS:SI -> packet
	mov	dl,cs:[bx].VOL_DRIVE
	mov	ah,ss:[di-1]		; AH = function (AL bit 0 clear means
	mov	al,0			; that a write isn't verified)
	int	INT_FDC			; AH and carry are from the ROM
	mov	sp,di			; (flags are unaffected)
	mov	bx,es			; BX = selector
	pop	es			; (ES can't hold a freed selector)
	pushf
	push	ax
	sub	cx,cx			; CX = 0 (one selector)
	mov	ah,CPU_UNMAP		; (does nothing in real mode)
	call	far ptr DDINT_CPU
	pop	ax
	popf
	mov	al,ah
	mov	ah,0			; AX = driver error code, if any
ew6:	pop	bp
	pop	di
	pop	bx
	ret
ew7:	add	sp,8			; discard SI, DX, CX, and AX
	pop	es
	mov	ax,DDERR_GENFAIL
	stc
	jmp	ew6
ENDPROC	edd_rw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ddhdd_init
;
; Driver initialization.
;
; For every hard disk, get the drive geometry, read the MBR (with fdd_mbr,
; so that the FDD driver's INT 13h work-arounds apply, and copy it to the
; scratch buffer that devinit provides at DDPI_BUFPTR, since add_vol reads
; boot sectors into the FDD driver's buffer), and add a volume for every FAT
; partition.  If there are no volumes, the driver isn't needed.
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
;	HDD
;
DEFPROC	ddhdd_init,far
	push	es
	push	bx
	mov	ds,cs:[0].DDH_DATA
	mov	ds:[0].DDH_REQUEST,offset DEV:ddhdd_req
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
;
; Get the FDD driver's entry points for reading and writing (see FDDX); if
; there's no FDD driver, then we can't support any volumes.
;
	push	ds
	lds	si,[FDD_DEVICE]		; DS:SI -> FDD driver header
	ASSUME	DS:NOTHING
	mov	ax,ds
	test	ax,ax
	jz	hi0
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE			; (ES:BX -> DDPI is on the stack)
	mov	ax,[si + size DDH].FDDX_RW
	mov	[fdd_rw]._OFF,ax
	mov	ax,[si + size DDH].FDDX_RDBUF
	mov	[fdd_rdbuf]._OFF,ax
	mov	ax,[si + size DDH].FDDX_MBR
	mov	[fdd_mbr]._OFF,ax
	mov	[fdd_rw]._SEG,ds
	mov	[fdd_rdbuf]._SEG,ds
	mov	[fdd_mbr]._SEG,ds
hi0:	pop	ds
	ASSUME	DS:BIOS
	jz	hi8
;
; Like PC DOS, drives A: and B: are reserved for diskettes, so the first
; volume is C: (or later, if there are more than 2 diskette drives).
;
	mov	al,[FDD_UNITS]
	cmp	al,2
	jae	hi1
	mov	al,2
hi1:	mov	[hdd_base],al
	mov	al,[DOS_CPU]
	mov	[hdd_big],al
	ASSUME	ES:NOTHING
	mov	bp,sp
	mov	es,[bp+2]		; ES:BX -> DDPI again
	les	bp,es:[bx].DDPI_BUFPTR	; ES:BP -> scratch buffer
	mov	ah,HDC_GETPARMS
	mov	dl,80h
	int	INT_FDC			; DL = # hard disks
	jc	hi8
	mov	cl,dl
	mov	ch,0
	jcxz	hi8
	mov	dl,80h			; DL = BIOS drive #
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	di,offset vol_table	; DS:DI -> next VOL
hi3:	push	cx
	push	dx
	call	add_vols		; add volumes for drive DL
	pop	dx
	pop	cx
	inc	dx
	loop	hi3

hi8:	pop	bx
	pop	es
	mov	al,cs:[hdd_vols]
	mov	es:[bx].DDPI_UNITS,al
;
; We're not keeping any of this code (and the FDD driver's buffer serves as
; ours), or the code for the INT 13h extensions if no volume needs it, and if
; there are no volumes, we're not keeping anything.
;
	sub	cx,cx
	test	al,al
	jz	hi9
	mov	cx,offset edd_req
	cmp	cs:[hdd_edd],0		; does any volume need the extensions?
	je	hi9			; no
	mov	cx,offset ddhdd_init
hi9:	mov	es:[bx].DDPI_END._OFF,cx
	ret
ENDPROC	ddhdd_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; add_vols
;
; Adds a volume for each FAT primary partition of a hard disk (or one for the
; whole disk, if it has none).  A partition that only BASDOS32 supports is
; skipped if the kernel is BASDOS.
;
; Inputs:
;	DL = BIOS drive #
;	ES:BP -> scratch buffer
;	DS:DI -> next VOL (DS = CS)
;
; Outputs:
;	DS:DI -> next VOL (and hdd_vols updated)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	ddhdd_init
;
DEFPROC	add_vols
	mov	ah,HDC_GETPARMS
	push	dx
	int	INT_FDC			; DH = max head, CX = max cyl/sector
	pop	ax			; AL = BIOS drive #
	jnc	av0
av0a:	jmp	av9
av0:	inc	dh			; DH = # heads
	mov	bl,cl
	and	cl,3Fh			; CL = sectors per track
	jz	av0a
	mov	dl,al			; DL = BIOS drive # again
	mov	al,bl
	and	al,0C0h			; AL = cylinder bits 8-9 (in bits 6-7)
	mov	ah,0
	shl	ax,1
	shl	ax,1
	add	al,ch
	adc	ah,0
	inc	ax			; AX = # cylinders
	mov	bx,ax
	mov	ds:[di].VOL_CYLS,ax	; (for a whole-disk unit, if any)
	push	dx
	push	cx
	push	bx
	push	di
	push	ds
	push	es
	push	bp
	mov	al,dl			; AL = BIOS drive #
	mov	ah,FDC_READ
	call	cs:[fdd_mbr]		; ES:BP -> MBR (in the FDD's buffer)
	push	es
	pop	ds
	mov	si,bp			; DS:SI -> MBR
	pop	di
	pop	es			; ES:DI -> scratch buffer
	mov	bp,di
	mov	cx,256
	rep	movsw			; copy the MBR (carry is unchanged)
	pop	ds
	pop	di
	pop	bx
	pop	cx
	pop	dx
	jc	av9
	mov	al,ds:[hdd_vols]	; AL = # volumes before this disk
	cmp	word ptr es:[bp+510],0AA55h
	jne	av7			; not a valid MBR
	lea	si,[bp+PART_TABLE]	; ES:SI -> first partition entry
	mov	ah,4			; AH = # partition entries
av1:	mov	ch,es:[si+PART_TYPE]
	cmp	ch,PART_FAT12
	je	av2			; every kernel supports FAT12
	cmp	ch,PART_FAT16		; and FAT16
	je	av2
	cmp	ch,PART_FAT16B
	je	av2
	cmp	ch,PART_FAT16L
	je	av2
	cmp	ds:[hdd_big],0		; is the kernel BASDOS32?
	je	av8			; no
	cmp	ch,PART_FAT32
	je	av2
	cmp	ch,PART_FAT32L
	jne	av8			; skip other partition types
av2:	push	ax
	mov	ax,es:[si+PART_LBA]
	mov	ds:[di].VOL_START.LW,ax
	mov	ax,es:[si+PART_LBA+2]
	mov	ds:[di].VOL_START.HW,ax
	call	chk_edd			; does it need the INT 13h extensions?
	call	add_vol			; add a volume for the partition
	pop	ax
	jc	av9
av8:	add	si,16
	dec	ah
	jnz	av1
;
; If the disk has no FAT partitions (eg, no MBR), add a unit for the whole
; disk, so that it has a drive letter (and FORMAT can partition it).
;
av7:	cmp	al,ds:[hdd_vols]	; were any volumes added?
	jne	av9			; yes
	sub	ax,ax
	mov	ds:[di].VOL_START.LW,ax
	mov	ds:[di].VOL_START.HW,ax
	call	add_vol
av9:	ret
ENDPROC	add_vols

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_edd
;
; Sets a VOL's VOL_EDD if its partition ends beyond cylinder 1023 and the BIOS
; has the INT 13h extensions for its disk (and the kernel is BASDOS32, since
; edd_rw needs an 80286 or later).
;
; Inputs:
;	CL = sectors per track
;	DH = # heads
;	DL = BIOS drive #
;	DS:DI -> VOL (with VOL_START already set; DS = CS)
;	ES:SI -> partition entry
;
; Outputs:
;	VOL_EDD and hdd_edd set if the extensions are needed
;
; Modifies:
;	AX
;
; Called by:
;	add_vols
;
DEFPROC	chk_edd
	cmp	ds:[hdd_big],0		; is the kernel BASDOS32?
	je	ce9			; no
	push	bx
	push	cx
	push	dx
	push	dx
	mov	al,cl
	mul	dh			; AX = sectors per cylinder
	mov	bx,1024
	mul	bx			; DX:AX = # sectors within reach
	sub	ax,ds:[di].VOL_START.LW
	sbb	dx,ds:[di].VOL_START.HW
	jc	ce1			; the partition begins beyond them
	sub	ax,es:[si+PART_SECS]
	sbb	dx,es:[si+PART_SECS+2]
ce1:	pop	dx			; DL = BIOS drive # (carry unchanged)
	jnc	ce8			; it ends within them
	mov	ah,HDC_CHKEXT
	mov	bx,55AAh
	int	INT_FDC
	jc	ce8			; no extensions
	cmp	bx,0AA55h		; are they really there?
	jne	ce8			; no
	test	cl,1			; with reads and writes?
	jz	ce8			; no
	mov	ds:[di].VOL_EDD,cl
	mov	ds:[hdd_edd],cl
ce8:	pop	dx
	pop	cx
	pop	bx
ce9:	ret
ENDPROC	chk_edd

	DEFBYTE	hdd_edd,0		; non-zero if any VOL_EDD is set

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; add_vol
;
; Fills in a VOL for a volume of a hard disk, and counts it.
;
; Inputs:
;	BX = # cylinders
;	CL = sectors per track
;	DH = # heads
;	DL = BIOS drive #
;	DS:DI -> VOL (with VOL_START already set; DS = CS)
;
; Outputs:
;	Carry clear if added (DS:DI -> next VOL, hdd_vols updated); otherwise,
;	carry set (there's no room for more)
;
; Modifies:
;	AX, DI
;
; Called by:
;	add_vols
;
DEFPROC	add_vol
	cmp	ds:[hdd_vols],MAX_VOLS
	cmc
	jc	avl9
	mov	ds:[di].VOL_DRIVE,dl
	mov	ds:[di].VOL_HEADS,dh
	mov	ds:[di].VOL_TRACKSECS,cl
	mov	ds:[di].VOL_CYLS,bx
	mov	al,cl
	mul	dh
	mov	ds:[di].VOL_CYLSECS,ax
	add	di,size VOL
	inc	ds:[hdd_vols]		; (carry is clear)
avl9:	ret
ENDPROC	add_vol

CODE	ends

DATA	segment para public 'DATA'

ddhdd_end	db	16 dup(0)

DATA	ends

	end
