;
; BASIC-DOS Virtual Disk Driver (VDISK.SYS)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage (in CONFIG.BD):
;
;	DEVICE=BD\SYS\VDISK.SYS [bbb] [sss] [ddd] [/E[:m]] [/V]
;	DEVICE=BD\SYS\VDISK.SYS d:\path\file [/R] [/V]
;
; As with PC DOS's VDISK, each DEVICE= line makes a RAM disk of bbb K (64 by
; default) in conventional memory, leaving at least 64K free, or with /E, in
; extended memory, with ddd root directory entries (64 by default, 2 to 512,
; rounded up to fill a sector), and only the numbers in the arguments count
; (eg, "DEVICE=VDISK.SYS Buffer 160 Size 512 Entries 32" is fine).  Sectors
; are always 512 bytes (the kernel's only sector size), so an sss other than
; 512 (PC DOS's default was 128) is reported as adjusted, and m (the sectors
; per transfer, 1 to 8, or 8 by default) is checked and reported, but isn't
; used, since CPU copies memory with interrupts enabled.  The disk is the
; drive after the others (see load_devices), and its memory is a block from
; CPU, which CPU_MOVE reaches in either mode, so all the driver keeps is its
; request handler and the volume's BPB.  Only with /V does it display its
; size and drive, unless it isn't installed, which it always reports.
;
; An argument that starts with a drive letter and colon is instead a disk image
; on a hard disk, whose sectors are the drive's: no memory is needed for the
; disk, because each request becomes one or more requests of the hard disk's
; driver (see im_rw), using a table of where the image's sectors are (see
; make_image).  The image stays open (for reading), so that nothing can delete,
; replace, or write to the file while its sectors are in the table.  The drive
; is read-only with /R, or if the file is.
;
; With neither a size nor an image, the drive is empty (every request is "Not
; ready") until MOUNT gives it a disk (see vd_ioctl), and MOUNT /D empties any
; VDISK drive.
;
	DOSFUNC equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	disk.inc
	include	cpu.inc
	include	version.inc

DEV	group	CODE
CODE	segment word public 'CODE'

;
; A block driver (DDATTR_BLOCK is zero) named "VDISK".
;
VDISK	DDH	<-1,-1,DDATTR_COLON,offset vdisk_init,0,2020204B53494456h>

	DEFLONG	vd_base,0		; address of the disk's memory
	DEFBYTE	vd_addr,0		; CPU_SEGINFO flags (ADDR_SEL in PM)
;
; The volume's BPB (BPB_DRIVE isn't used), followed by the BPBEX values that
; BUILDBPB also fills in.  vdisk_init sets the rest.
;
vd_bpb	BPB	<"VDISK   ",512,1,1,1,0,0,0FEh,0,8,1,0,0,0,8,0,0>
vd_log2	db	0			; BPB_CLUSLOG2
vd_clb	dw	0			; BPB_CLUSBYTES
vd_cls	dw	0			; BPB_CLUSTERS

;
; The kind of disk (vd_kind).  IOCTL_GETPART returns VK_RAM or VK_IMAGE as
; the drive's type (see vd_ioctl), with the top bit set, so that FORMAT can't
; mistake it for a diskette drive's type (1-4); LIST DRIVES lists them as RAM
; and Image.
;
VK_EMPTY	equ	0
VK_RAM		equ	81h
VK_IMAGE	equ	82h
;
; For a disk image, vd_base is the entry point of the hard disk's driver, and
; im_rsel is the block with the table of RUNs (see make_image).  Everything
; from DDH_NAME through here is the disk's state, which vd_ioctl takes from
; the copy of VDISK.SYS that makes a new disk.
;
vd_kind	db	VK_EMPTY		; VK_*
im_rsel	dw	0			; selector (or segment) of the RUNs
im_hdl	dw	0			; the image's handle
im_ro	db	0			; DDC_WRITE if the drive is read-only
im_unit	db	0			; the hard disk's drive #
im_bpb	dw	0			; and the offset of its BPB
	DEFLBL	vd_state_end
vd_bpbsz db	0			; size of the kernel's BPBs (BPBEX)
vd_path	db	"?:\BD\SYS\VDISK.SYS",0	; (? is the boot drive)

im_host		equ	vd_base

RUN		struc
RUN_SECS	dw	?		; 00h: # of contiguous sectors
RUN_LBA		dd	?		; 02h: LBA of the first one
RUN		ends

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vdisk_req
;
; Handles every request after DDC_INIT (see vdisk_init): MEDIACHK, BUILDBPB,
; READ, WRITE, WRITEV, and IOCTLIN (see vd_ioctl); any other is DDERR_UNKCMD,
; and with no disk, every one but IOCTLIN is DDERR_NOTREADY.  The media
; changes only when vd_ioctl changes the disk, which zeroes the kernel's
; BPB_SECBYTES, so the kernel's BPB is built (from vd_bpb) the first time it's
; checked after that.  A READ or WRITE of a RAM disk is a CPU_MOVE (with a
; MOVEPKT on the stack) between the buffer and the disk's memory at LBA * 512
; + DDPRW_OFFSET (the kernel keeps every transfer within the volume; see
; lim_count), and im_rw handles one of a disk image.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	DDP_STATUS updated
;
; Modifies:
;	Any
;
; Called by:
;	vdisk_init (installs it)
;
DEFPROC	vdisk_req,far
	mov	al,es:[bx].DDP_CMD
	cmp	al,DDC_IOCTLIN
	jne	vq0
	jmp	vd_ioctl
vq0:	mov	dx,DDSTAT_ERROR + DDERR_NOTREADY
	cmp	cs:[vd_kind],VK_EMPTY	; is there a disk?
	je	vq5			; no
	cmp	al,DDC_MEDIACHK
	je	vq1
	cmp	al,DDC_BUILDBPB
	je	vq2
	cmp	al,DDC_READ
	je	vq6
	and	al,NOT 1		; DDC_WRITE or DDC_WRITEV?
	cmp	al,DDC_WRITE
	je	vq6			; yes
	mov	dx,DDSTAT_ERROR + DDERR_UNKCMD
	jmp	short vq5

vq1:	lds	si,es:[bx].DDPRW_BPB	; DS:SI -> BPB
	mov	ax,MC_UNCHANGED
	cmp	[si].BPB_SECBYTES,0	; has the BPB been built yet?
	jne	vq1a			; yes
	ASSERT	<MC_CHANGED>,EQ,<-MC_UNCHANGED>
	neg	ax			; no, so report MC_CHANGED
vq1a:	mov	es:[bx].DDP_CONTEXT,ax
	jmp	short vq4

vq2:	mov	al,es:[bx].DDP_UNIT	; AL = drive #
	push	es
	push	bx
	les	di,es:[bx].DDPRW_BPB	; ES:DI -> BPB
	push	cs
	pop	ds
	mov	si,offset vd_bpb
	mov	cx,size BPB
	rep	movsb
	mov	es:[di-(size BPB)+BPB_DRIVE],al
	add	di,BPB_CLUSLOG2 - size BPB
	mov	cl,BPB_FREECLNS - BPB_CLUSLOG2
	rep	movsb			; BPB_CLUSLOG2 through BPB_CLUSTERS
vq3:	pop	bx
	pop	es
vq4:	mov	dx,DDSTAT_DONE
vq5:	mov	es:[bx].DDP_STATUS,dx
	ret

vq6:	cmp	cs:[vd_kind],VK_IMAGE	; a disk image?
	je	im_rw			; yes
	push	es
	push	bx
	mov	ax,512
	mul	es:[bx].DDPRW_LBA
	add	ax,es:[bx].DDPRW_OFFSET
	adc	dx,0
	add	ax,cs:[vd_base].LW
	adc	dx,cs:[vd_base].HW
	xchg	di,ax
	mov	bp,dx			; BP:DI = disk address
	sub	cx,cx
	push	cx			; MV_LEN.HW
	xchg	cx,es:[bx].DDPRW_LENGTH	; CX = length (and none will remain)
	push	cx			; MV_LEN.LW
	mov	cl,es:[bx].DDP_CMD
	push	cx			; save the command
	push	es:[bx].DDPRW_ADDR._OFF
	mov	bx,es:[bx].DDPRW_ADDR._SEG
	mov	al,cs:[vd_addr]
	mov	ah,CPU_SEGINFO
	call	far ptr DDINT_CPU	; DX:CX = the buffer segment's address
	pop	ax
	add	cx,ax
	adc	dx,0			; DX:CX = buffer address
	pop	ax			; AL = command
	cmp	al,DDC_READ		; reading?
	jne	vq7			; no
	xchg	dx,bp			; yes, so the disk is the source
	xchg	cx,di
vq7:	push	bp
	push	di			; MV_DST
	push	dx
	push	cx			; MV_SRC
	mov	bx,sp
	push	ss
	pop	es			; ES:BX -> MOVEPKT
	mov	ah,CPU_MOVE
	call	far ptr DDINT_CPU
	add	sp,size MOVEPKT
	jmp	vq3
ENDPROC	vdisk_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; im_rw
;
; Handles a READ or WRITE for a disk image: for each RUN that the request's
; sectors are in, the packet becomes a request of the hard disk's driver (its
; unit, BPB, and LBA, whose upper half is in DDPRW_OFFSET).  Afterward, or on
; an error, the packet is restored, since the kernel reissues it if the user
; chooses Retry.
;
; Inputs:
;	AL = DDC_READ or DDC_WRITE
;	ES:BX -> DDPRW
;
; Outputs:
;	DDP_STATUS updated (and DDPRW_LENGTH, if successful)
;
; Modifies:
;	Any
;
; Called by:
;	vdisk_req
;
DEFPROC	im_rw,far
	mov	dx,DDSTAT_ERROR + DDERR_WP
	cmp	al,cs:[im_ro]		; a write to a read-only drive?
	jne	im0			; no
im7:	mov	es:[bx].DDP_STATUS,dx
	ret
im0:	mov	si,es:[bx].DDPRW_LBA	; SI = LBA within the image
	mov	cl,byte ptr es:[bx].DDPRW_LENGTH+1
	shr	cl,1
	mov	ch,0			; CX = # sectors
;
; If the image's FAT is damaged, a cluster # can be beyond the end of the
; volume, and that mustn't become a request for some other file's sectors.
;
	mov	dx,DDSTAT_ERROR + DDERR_NOSECTOR
	mov	ax,si
	add	ax,cx
	jc	im7
	cmp	ax,cs:vd_bpb.BPB_DISKSECS
	ja	im7
	push	si
	push	word ptr es:[bx].DDP_UNIT
	push	es:[bx].DDPRW_BPB._OFF
	push	es:[bx].DDPRW_ADDR._OFF
	push	es:[bx].DDPRW_LENGTH
	mov	al,cs:[im_unit]
	mov	es:[bx].DDP_UNIT,al	; the hard disk's drive #
	mov	ax,cs:[im_bpb]
	mov	es:[bx].DDPRW_BPB._OFF,ax ; and its BPB
im1:	mov	ds,cs:[im_rsel]
	mov	di,-size RUN
	mov	dx,si
im2:	add	di,size RUN		; DS:DI -> next RUN
	mov	ax,[di].RUN_SECS
	sub	dx,ax			; is the LBA in it?
	jnc	im2			; no
	add	ax,dx			; AX = sector within the RUN
	neg	dx			; DX = sectors left in the RUN
	cmp	dx,cx			; more than we need?
	jbe	im3			; no
	mov	dx,cx
im3:	add	ax,[di].RUN_LBA.LW
	mov	es:[bx].DDPRW_LBA,ax
	mov	ax,[di].RUN_LBA.HW
	adc	ax,0
	mov	es:[bx].DDPRW_OFFSET,ax
	mov	ah,dl
	mov	al,0
	shl	ax,1
	mov	es:[bx].DDPRW_LENGTH,ax
	push	ax
	push	cx
	push	dx
	push	si
	push	bx
	push	es
	call	cs:[im_host]
	pop	es
	pop	bx
	pop	si
	pop	dx
	pop	cx
	pop	ax
	test	byte ptr es:[bx].DDP_STATUS+1,DDSTAT_ERROR SHR 8
	jnz	im4
	add	es:[bx].DDPRW_ADDR._OFF,ax
	add	si,dx
	sub	cx,dx			; any sectors left?
	jnz	im1			; yes
im4:	pop	ax			; AX = original length
	jcxz	im5			; (DDPRW_LENGTH is zero if successful)
	mov	es:[bx].DDPRW_LENGTH,ax
im5:	pop	es:[bx].DDPRW_ADDR._OFF
	pop	es:[bx].DDPRW_BPB._OFF
	pop	word ptr es:[bx].DDP_UNIT
	pop	es:[bx].DDPRW_LBA
	mov	es:[bx].DDPRW_OFFSET,0
	ret
ENDPROC	im_rw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vd_ioctl
;
; Handles IOCTL_GETPART, which returns the drive's type (vd_kind) as one byte
; (or with no disk, DDERR_UNKCMD; see drv_type), and IOCTL_SETPARMS, which
; MOUNT sends through a volume handle (so no file on the drive is open): with
; no data, it empties the drive, and otherwise, the data is a DEVICE= line's
; arguments for a new disk.  The code that makes a disk was discarded after
; initialization, so we load another copy of VDISK.SYS (vd_path), whose
; vdisk_init makes the disk for us (its vd_owner tells it whose memory the
; disk is), and if it succeeds, we empty the drive and take the new disk's
; state (DDH_NAME through vd_state_end).
; Either way, the copy is freed, and the kernel's BPB_SECBYTES is zeroed, so
; that the next MEDIACHK reports a change.  We run with the session locked,
; so that one disk is made at a time (see make_image), and with no PSP, so
; that the memory and handles are the system's, as for a DEVICE= driver.
;
; Inputs:
;	ES:BX -> DDPRW (DDPRW_ADDR -> data, DDPRW_LENGTH = its length)
;
; Outputs:
;	DDP_STATUS updated, and DDP_CONTEXT = zero, or a DOS error code (plus
;	100h if VDISK.SYS itself couldn't be loaded)
;
; Modifies:
;	Any
;
; Called by:
;	vdisk_req
;
DEFPROC	vd_ioctl
	mov	dx,DDSTAT_ERROR + DDERR_UNKCMD
	mov	al,es:[bx].DDP_CODE
	cmp	al,IOCTL_SETPARMS
	je	vo0
	cmp	al,IOCTL_GETPART
	jne	vo0a
	mov	al,cs:[vd_kind]
	cmp	al,VK_EMPTY		; is there a disk?
	je	vo0a			; no
	lds	si,es:[bx].DDPRW_ADDR
	mov	[si],al			; store the drive's type
	mov	es:[bx].DDP_CONTEXT,1	; (one byte)
	jmp	vq4
vo0a:	jmp	vq5
vo0:	push	es
	push	bx
	DOSUTIL	LOCK
	mov	ah,DOS_PSP_GET
	int	21h
	push	bx			; save the current PSP
	sub	bx,bx
	mov	ah,DOS_PSP_SET
	int	21h			; and use none
	mov	bp,sp
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	les	di,[bp+2]		; ES:DI -> DDPRW
	mov	cx,es:[di].DDPRW_LENGTH	; CX = length of the arguments
	sub	ax,ax			; AX = result (zero, so far)
	test	cx,cx			; any arguments?
	jnz	vo1			; yes
	jmp	vo8			; no, so just empty the drive
;
; Load VDISK.SYS (less than 64K), followed by a DDPI, and the arguments (less
; than 256 bytes, and then a null).
;
vo1:	push	cx			; [bp-2] = length of the arguments
	mov	dx,offset vd_path
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	vo5
	xchg	bx,ax			; BX = handle
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = file size
	jc	vo4
	push	ax			; [bp-4] = file size (offset of DDPI)
	mov	cx,[bp-2]
	or	dh,dl
	or	dh,ch			; DX and CH zero (sizes we allow)?
	jnz	vo3			; no
	add	ax,cx
	add	ax,size DDPI + 16	; (the null, and rounding up)
	jc	vo3
	mov	cl,4
	shr	ax,cl
	push	bx
	xchg	bx,ax			; BX = paras
	mov	ax,DOS_MEM_ALLOC SHL 8	; (MCBTYPE_NONE)
	int	21h
	pop	bx
	jc	vo4
	push	ax			; [bp-6] = the copy's segment
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	jc	vo2
	mov	cx,[bp-4]
	push	ds
	mov	ds,[bp-6]
	ASSUME	DS:NOTHING
	mov	ah,DOS_HDL_READ
	int	21h			; read CX bytes into the copy at 0
	pop	ds
	ASSUME	DS:CODE
	jc	vo2
	cmp	ax,cx			; did we read the entire file?
	je	vo6			; yes
	mov	ax,ERR_BADFORMAT
vo2:	pop	es			; ES = the copy
	push	ax
	mov	ah,DOS_MEM_FREE
	int	21h
	pop	ax
	jmp	short vo4
vo3:	mov	ax,ERR_BADFORMAT
vo4:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
vo5:	mov	ah,1			; (VDISK.SYS couldn't be loaded)
	jmp	vo9
;
; Fill in the DDPI, copy the arguments after it, and call the copy's
; vdisk_init through a code alias (as load_devices does).
;
vo6:	mov	ah,DOS_HDL_CLOSE
	int	21h
	les	di,[bp+2]
	mov	al,es:[di].DDP_UNIT	; AL = our drive #
	lds	si,es:[di].DDPRW_ADDR	; DS:SI -> arguments
	ASSUME	DS:NOTHING
	mov	es,[bp-6]
	mov	di,[bp-4]		; ES:DI -> DDPI
	mov	es:[di].DDPI_DRIVE,al
	mov	es:[di].DDPI_VERBOSE,0
	mov	es:[di].DDPI_UNITS,1
	mov	es:[DDH_DATA],es
	mov	ax,cs:[0].DDH_DATA
	mov	word ptr es:[vd_owner],ax ; (the disk's memory will be ours)
	mov	al,cs:[vd_bpbsz]
	mov	es:[vd_bpbsz],al
	mov	bx,di			; ES:BX -> DDPI
	add	di,size DDPI
	mov	es:[bx].DDPI_BUFPTR._OFF,di
	mov	es:[bx].DDPI_BUFPTR._SEG,es
	mov	cx,[bp-2]
	rep	movsb
	mov	es:[di],cl
	push	bx
	mov	bx,es
	mov	ax,(CPU_ALIAS SHL 8) OR MEMF_CODE
	call	far ptr DDINT_CPU	; AX = code selector (or segment)
	pop	bx
	push	ax
	push	es:[DDH_REQUEST]
	mov	si,sp
	push	bp
	call	dword ptr ss:[si]
	pop	bp
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	es,[bp-6]
	mov	di,[bp-4]		; ES:DI -> DDPI
	mov	ax,es:[di].DDP_CONTEXT	; AX = error code (if any)
	cmp	es:[di].DDPI_UNITS,0	; did it fail?
	je	vo7			; yes
	call	vd_free
	mov	ds,[bp-6]
	ASSUME	DS:NOTHING
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	si,DDH_NAME
	mov	di,si
	mov	cx,offset vd_state_end - DDH_NAME
	rep	movsb			; take the new disk's state
	push	ds
	pop	es
	ASSUME	ES:NOTHING
	sub	ax,ax
vo7:	push	ax
	mov	ah,DOS_MEM_FREE		; free the copy (and its code alias)
	int	21h
	pop	ax
	jmp	short vo9
vo8:	call	vd_free
vo9:	mov	sp,bp
	les	bx,[bp+2]
	les	bx,es:[bx].DDPRW_BPB
	mov	es:[bx].BPB_SECBYTES,0	; (the disk changed)
	xchg	si,ax			; SI = result
	pop	bx
	mov	ah,DOS_PSP_SET
	int	21h			; restore the PSP
	DOSUTIL	UNLOCK
	pop	bx
	pop	es			; ES:BX -> DDPRW
	mov	es:[bx].DDP_CONTEXT,si
	jmp	vq4
ENDPROC	vd_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vd_free
;
; Empties the drive: frees a RAM disk's memory, or closes a disk image and
; frees its RUNs.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	vd_kind = VK_EMPTY
;
; Modifies:
;	BX, CX, DX
;
; Called by:
;	vd_ioctl
;
DEFPROC	vd_free
	ASSUME	DS:CODE
	push	ax
	mov	al,VK_EMPTY
	xchg	al,[vd_kind]
	cmp	al,VK_RAM		; what was there?
	jb	vf9			; nothing
	mov	cx,[vd_base].LW
	mov	dx,[vd_base].HW		; DX:CX = a RAM disk's memory
	je	vf1
	mov	bx,[im_hdl]
	mov	ah,DOS_HDL_CLOSE
	int	21h
	mov	cx,[im_rsel]
	mov	dx,-1			; DX:CX = a disk image's RUNs
vf1:	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU
vf9:	pop	ax
	ret
	ASSUME	DS:NOTHING
ENDPROC	vd_free

	DEFLBL	resident_end

;
; Everything from here on is discarded after initialization.  make_image uses
; everything from im_runs to im_limit (ie, what only a RAM disk needs) for the
; image's first sector and then for its RUNs, so nothing that a disk image
; needs can be between them.
;
im_runs		equ	resident_end
IM_BUFLEN	equ	512 + 1	; 1st sector and the next one's 1st byte

F_BSIZE		equ	80h	; buffer size adjusted
F_SSIZE		equ	40h	; sector size adjusted
F_DIRN		equ	20h	; directory entries adjusted
F_XFER		equ	10h	; transfer size adjusted
F_SWITCH	equ	08h	; invalid switch character
F_NOMEM		equ	04h	; not installed (insufficient memory)
F_VERBOSE	equ	02h	; /V (display the results)
F_MOUNT		equ	01h	; loaded by vd_ioctl (see vd_owner)

em_sw		db	0		; -1 for /E (extended memory)
sw_char		db	'/'		; switch char
vd_xfer		dw	0		; transfer size (/E:m)
vd_ours		dd	0		; address of our memory
vd_pkt		MOVEPKT	<0,0,0>

FAT_HDR		db	0FEh,0FFh,0FFh	; FAT entries 0 and 1
;
; The volume label, which has the same time and date as PC DOS's VDISK.
;
VD_LABEL	db	"VDISK      ",DIRATTR_VOLUME OR DIRATTR_ARCHIVE
		db	10 dup (0)
		dw	6000h		; 12:00
		dw	0986h		; 12-06-84
		dw	0,0,0

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; make_disk
;
; Sizes the volume (see VALIDATE in PC DOS's VDISK): one boot sector, one FAT
; (a FAT12, doubling the cluster size until there are at most 0FE0h clusters),
; and the root directory, which shrinks a sector at a time until a cluster
; fits.  Then it allocates the disk's memory (a block that vd_owner owns,
; named after us) and formats it.
;
; Inputs:
;	DS = our data (vd_bsize, vd_bpb, etc)
;
; Outputs:
;	Carry clear if successful, set if the disk doesn't fit
;
; Modifies:
;	Any
;
; Called by:
;	vdisk_init
;
	ASSUME	DS:CODE, ES:NOTHING
DEFPROC	make_disk
	mov	ax,word ptr ds:[vd_bsize]
	shl	ax,1
	mov	vd_bpb.BPB_DISKSECS,ax
md1:	mov	ax,vd_bpb.BPB_DIRENTS
	mov	cl,4
	shr	ax,cl			; AX = directory sectors
	mov	dx,ax
	add	dx,3			; plus a boot, FAT, and data sector
	cmp	dx,vd_bpb.BPB_DISKSECS	; do they fit?
	jbe	md1a			; yes
	mov	ax,1			; no, so use one directory sector
	mov	vd_bpb.BPB_DIRENTS,512 / size DIRENT
	or	byte ptr ds:[vd_flags],F_DIRN
md1a:	xchg	bx,ax			; BX = directory sectors
	mov	ax,vd_bpb.BPB_DISKSECS
	sub	ax,bx
	dec	ax			; AX = sectors for the FAT and data
	sub	dx,dx
	mov	cl,vd_bpb.BPB_CLUSSECS
	mov	ch,0
	div	cx
	neg	dx			; carry set if there's a remainder
	adc	ax,0			; AX = clusters (rounded up)
	cmp	ax,0FE0h		; too many?
	jbe	md1b			; no
	shl	vd_bpb.BPB_CLUSSECS,1
	jmp	md1
md1b:	mov	dx,ax
	shl	ax,1
	add	ax,dx
	shr	ax,1			; AX = bytes of FAT entries (rounded
	adc	ax,3+511		; up), plus the first two, and rounding
	mov	cl,9
	shr	ax,cl			; AX = FAT sectors
	mov	vd_bpb.BPB_FATSECS,ax
	inc	ax
	add	ax,bx			; AX = 1st data sector
	mov	cl,vd_bpb.BPB_CLUSSECS
	mov	ch,0
	add	cx,ax
	cmp	cx,vd_bpb.BPB_DISKSECS	; room for a cluster?
	jbe	md2			; yes
	dec	bx			; any directory sector to spare?
	jnz	md1d			; yes
	stc				; no
md1c:	ret
md1d:	sub	vd_bpb.BPB_DIRENTS,512 / size DIRENT
	or	byte ptr ds:[vd_flags],F_DIRN
	jmp	md1
md2:	call	set_vol
;
; Allocate the disk's memory, which vd_owner owns, and name it after us.
; It comes from the top of free memory, so that our initialization code
; rejoins the free memory below it when DOS shrinks our block.
;
	mov	ax,word ptr ds:[vd_bsize]
	mov	si,ax
	mov	di,ax
	mov	cl,6
	shr	si,cl
	mov	cl,10
	shl	di,cl			; SI:DI = bytes
	mov	al,[em_sw]
	not	al
	and	al,MEMF_LOW		; (below 1Mb unless /E)
	or	al,MEMF_NONE OR MEMF_HIGH
	mov	bx,[vd_owner]		; BX = owner
	mov	ah,CPU_ALLOC
	call	far ptr DDINT_CPU	; DX:CX = address
	jc	md1c
	mov	[vd_base].LW,cx
	mov	[vd_base].HW,dx
	push	ds
	pop	es
	mov	si,DDH_NAME		; ES:SI -> "VDISK"
	mov	bx,[vd_owner]
	mov	ax,(CPU_SETBLK SHL 8) OR MCBTYPE_NONE
	call	far ptr DDINT_CPU
	mov	al,[vd_addr]
	mov	ah,CPU_SEGINFO
	mov	bx,ds
	call	far ptr DDINT_CPU	; DX:CX = our address
	mov	[vd_ours].LW,cx
	mov	[vd_ours].HW,dx
;
; Format it: zero the boot sector, FAT, and directory (starting with the
; label's 10 zeros, and doubling from there), and then add the boot sector's
; BPB, the FAT's first two entries, and the label.
;
	mov	si,offset VD_LABEL + DIR_PAD
	mov	cx,DIR_TIME - DIR_PAD
	sub	di,di
	call	mv_init
	mov	di,DIR_TIME - DIR_PAD	; DI = bytes zeroed
md2b:	mov	ch,byte ptr vd_bpb.BPB_LBADATA
	shl	ch,1
	mov	cl,0			; CX = bytes before the data
	sub	cx,di			; CX = bytes left to zero
	jbe	md2d			; none
	cmp	cx,di			; more than we've zeroed?
	jbe	md2c			; no
	mov	cx,di			; yes, so that many
md2c:	push	cx
	push	di
	mov	ax,[vd_base].LW
	mov	dx,[vd_base].HW
	call	mv_disk			; copy the zeros after themselves
	pop	di
	pop	cx
	add	di,cx
	jmp	md2b
md2d:	mov	[vd_kind],VK_RAM
	mov	si,offset vd_bpb
	mov	cx,BPB_DRIVE		; (through BPB_LARGESECS)
	mov	di,BOOT_BPB
	call	mv_init
	mov	si,offset FAT_HDR
	mov	cx,3
	mov	di,512
	call	mv_init
	mov	si,offset VD_LABEL
	mov	cx,size DIRENT
	mov	ah,byte ptr vd_bpb.BPB_LBAROOT
	shl	ah,1
	mov	al,0
	xchg	di,ax			; DI = offset of the root directory
	jmp	mv_init			; (which returns carry clear)
ENDPROC	make_disk

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_num
;
; Converts the digits at DS:SI to a number, replacing them with spaces (so
; that a transfer size isn't mistaken for another number).
;
; Inputs:
;	DS:SI -> digits (if any)
;
; Outputs:
;	DX = number (0 if there are no digits, or if it's more than 65535)
;	SI -> 1st non-digit
;
; Modifies:
;	AX, BX, DX, SI
;
; Called by:
;	vdisk_init
;
DEFPROC	get_num
	push	cx
	sub	dx,dx			; DX = number
	sub	bx,bx			; BX = nonzero if it overflows
gn1:	lodsb
	sub	al,'0'
	cmp	al,9			; another digit?
	ja	gn8			; no
	mov	byte ptr [si-1],' '
	cbw
	xchg	ax,dx			; AX = number, DX = digit
	mov	cx,10
	push	dx
	mul	cx
	or	bx,dx
	pop	dx
	add	ax,dx
	adc	bx,0
	xchg	dx,ax			; DX = number
	jmp	gn1
gn8:	dec	si
	test	bx,bx			; did it overflow?
	jz	gn9			; no
	sub	dx,dx
gn9:	pop	cx
	ret
ENDPROC	get_num

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_avail
;
; Returns the K available for the disk: the largest free block above 1Mb for
; /E, or below 1Mb less 64K otherwise (or 0, if that's all there is), and no
; more than 32767K (65534 sectors, as a BPB's 16-bit sector count allows).
; CPU_ALLOC with MEMF_HIGH takes the last free block that's long enough, so
; it's on the same side of 1Mb as the largest.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	DX = K available
;
; Modifies:
;	AX, BX, CX, DX, DI, BP, ES
;
; Called by:
;	vdisk_init
;
	ASSUME	DS:CODE, ES:NOTHING
DEFPROC	get_avail
	sub	sp,size PMB
	sub	dx,dx			; DX = largest so far
	sub	bx,bx			; BX = PMB #
ga1:	mov	di,sp
	push	ss
	pop	es			; ES:DI -> PMB
	push	bx
	push	dx
	push	ds
	mov	ah,CPU_QUERY
	call	far ptr DDINT_CPU
	pop	ds
	pop	dx
	pop	bx
	jc	ga8			; no more blocks
	mov	bp,sp			; SS:BP -> PMB
	cmp	[bp].PMB_TYPE,PMBTYPE_FREE
	jne	ga3
	cmp	[bp].PMB_ADDR.HW,10h	; below 1Mb?
	sbb	al,al			; AL = -1 if so, 0 if not
	cmp	al,[em_sw]		; the other kind of memory?
	je	ga3			; yes
	mov	ax,7FFFh
	mov	cx,[bp].PMB_LEN.HW
	cmp	cx,200h			; 32Mb or more?
	jae	ga2			; yes
	push	dx
	mov	ax,[bp].PMB_LEN.LW
	mov	dx,cx
	mov	cx,1024
	div	cx			; AX = K
	pop	dx
ga2:	cmp	ax,dx			; larger?
	jbe	ga3			; no
	xchg	dx,ax
ga3:	inc	bx
	jmp	ga1
ga8:	add	sp,size PMB
	cmp	[em_sw],0		; extended memory?
	jne	ga9			; yes
	sub	dx,64			; leave 64K of conventional memory
	jnc	ga9
	sub	dx,dx
ga9:	ret
ENDPROC	get_avail

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; mv_init
;
; Copies CX bytes from DS:SI (our memory) to offset DI of the disk, or with
; the mv_disk entry, from address DX:AX.
;
; Inputs:
;	CX = length
;	DI = offset within the disk
;	DS:SI -> source (or for mv_disk, DX:AX = its address)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, ES
;
; Called by:
;	make_disk (also via mv_disk)
;
DEFPROC	mv_init
	mov	ax,[vd_ours].LW
	mov	dx,[vd_ours].HW
	add	ax,si
	adc	dx,0
	DEFLBL	mv_disk,near
	mov	[vd_pkt].MV_SRC.LW,ax
	mov	[vd_pkt].MV_SRC.HW,dx
	mov	ax,[vd_base].LW
	mov	dx,[vd_base].HW
	add	ax,di
	adc	dx,0
	mov	[vd_pkt].MV_DST.LW,ax
	mov	[vd_pkt].MV_DST.HW,dx
	mov	[vd_pkt].MV_LEN.LW,cx
	push	ds
	push	ds
	pop	es
	mov	bx,offset vd_pkt	; ES:BX -> MOVEPKT
	mov	ah,CPU_MOVE
	call	far ptr DDINT_CPU
	pop	ds
	ret
ENDPROC	mv_init

	DEFLBL	im_limit
	ASSERT	<im_limit - im_runs>,GE,<IM_BUFLEN>

vd_flags	db	0		; F_* bits
;
; The three numbers that vdisk_init stores (so they must be consecutive).
;
vd_bsize	dw	0		; buffer size (K)
vd_ssize	dw	0		; sector size (bytes)
vd_dirn		dw	0		; directory entries
im_rend		dw	offset im_runs	; end of the table of RUNs
vd_owner	dw	0		; owner of the disk's memory
im_name		dw	0		; offset of the disk image's filename
im_next		dd	-1		; LBA after the last RUN
IM_FIND		db	"find",0
IM_LOAD		db	"load",0
	IFDEF	VDISK_DETAILS
;
; The adjustment messages, in the same order as their F_* bits.
;
ADJ_MSGS	db	"Buffer size adjusted",0
		db	"Sector size adjusted",0
		db	"Directory entries adjusted",0
		db	"Transfer size adjusted",0
		db	"Invalid switch character",0
ADJ_END		equ	$
	ENDIF
;
; The BPB fields (BPB_SECBYTES through BPB_DRIVEHEADS) of a disk image whose
; boot sector has no BPB, as in fdddev.asm: the media byte in its FAT is FEh
; for 160K or FFh for 320K, and the last byte of IM_160K is the first byte of
; IM_320K.
;
IM_160K		dw	512
		db	1
		dw	1
		db	2
		dw	64,320
		db	0FEh
		dw	1,8
		db	1
IM_320K		dw	512
		db	2
		dw	1
		db	2
		dw	112,640
		db	0FFh
		dw	1,8,2

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_vol
;
; Sets the BPB values that depend on where the data sectors begin.
;
; Inputs:
;	AX = LBA of the 1st data sector
;	BX = # root directory sectors
;	DS = our data (vd_bpb)
;
; Outputs:
;	BPB_LBAROOT, BPB_LBADATA, vd_log2, vd_clb, and vd_cls set
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	make_disk, make_image
;
	ASSUME	DS:CODE, ES:NOTHING
DEFPROC	set_vol
	mov	vd_bpb.BPB_LBADATA,ax
	sub	ax,bx
	mov	vd_bpb.BPB_LBAROOT,ax
	mov	dx,vd_bpb.BPB_DISKSECS
	sub	dx,vd_bpb.BPB_LBADATA	; DX = data sectors
	mov	al,vd_bpb.BPB_CLUSSECS
	mov	cl,-1
sv1:	inc	cl
	shr	al,1
	jnc	sv1			; CL = log2 of the sectors per cluster
	mov	[vd_log2],cl
	shr	dx,cl
	mov	[vd_cls],dx
	mov	ax,512
	shl	ax,cl
	mov	[vd_clb],ax
	ret
ENDPROC	set_vol

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; im_hook
;
; Handles every request of the hard disk's driver while make_image reads the
; disk image.  A request to read into our own segment is for the image, so we
; add its sectors to the table of RUNs (extending the last RUN if they follow
; it), and don't read anything; the rest (eg, for a sector of the FAT) go to
; the driver.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	DDP updated; F_NOMEM is set in vd_flags if the table is full
;
; Modifies:
;	Any
;
; Called by:
;	make_image (installs it)
;
	ASSUME	DS:NOTHING, ES:NOTHING
DEFPROC	im_hook,far
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ax,ds
	cmp	es:[bx].DDPRW_ADDR._SEG,ax ; is it for the image?
	je	ih1			; yes
	jmp	[im_host]
ih1:	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	sub	ax,ax
	xchg	ax,es:[bx].DDPRW_LENGTH
	mov	al,ah
	shr	al,1
	cbw				; AX = # sectors
	mov	dx,es:[bx].DDPRW_LBA
	mov	cx,es:[bx].DDPRW_OFFSET	; CX:DX = LBA
	mov	di,[im_rend]		; DI -> end of the table
	cmp	dx,[im_next].LW		; do they follow the last RUN?
	jne	ih2			; no
	cmp	cx,[im_next].HW
	jne	ih2			; no
	add	[di-size RUN].RUN_SECS,ax
	jmp	short ih3
ih2:	cmp	di,offset im_limit - size RUN ; room for another RUN?
	ja	ih8			; no
	mov	[di].RUN_SECS,ax
	mov	[di].RUN_LBA.LW,dx
	mov	[di].RUN_LBA.HW,cx
	add	[im_rend],size RUN
ih3:	add	dx,ax
	adc	cx,0
	mov	[im_next].LW,dx
	mov	[im_next].HW,cx
	ret
ih8:	or	[vd_flags],F_NOMEM
	ret
ENDPROC	im_hook

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; make_image
;
; Opens a disk image, builds the volume's BPB from the image's first sector (or
; from the media byte in its second, if the first has no BPB; see IM_160K), and
; builds the table of RUNs that im_rw uses.
;
; DOS does the hard part: we read the entire image while im_hook handles its
; drive's requests, so DOS follows the file's cluster chain, whatever kind of
; FAT the hard disk has, and im_hook only records where the sectors are.
;
; The image must be on a hard disk (or another fixed drive with a FAT), since
; we'd write to the wrong disk if the disk in the drive were changed.
;
; Inputs:
;	DS:DX -> filename
;	ES = our data
;	SS:BP -> address of the DDPI
;
; Outputs:
;	If successful, carry clear, and the image stays open
;	Otherwise, carry set, AX = error code
;
; Modifies:
;	Any but BP
;
; Called by:
;	vdisk_init
;
	ASSUME	DS:NOTHING, ES:CODE
DEFPROC	make_image
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	mi9
	xchg	bx,ax			; BX = handle
	mov	ax,DOS_DSK_GETATTR
	int	21h			; CX = attributes
	jc	mi8
	test	cl,DIRATTR_RDONLY
	jz	mi1
	mov	[im_ro],DDC_WRITE	; (see im_rw)
mi1:	mov	si,dx
	lodsb
	and	al,NOT 20h
	sub	al,'A'
	mov	[im_unit],al		; AL = the image's drive #
	push	es
	pop	ds
	ASSUME	DS:CODE
	mov	dx,offset im_runs
	mov	cx,IM_BUFLEN
	mov	ah,DOS_HDL_READ
	int	21h
	jc	mi8
	cmp	ax,cx			; are there at least two sectors?
	jne	mi7			; no
	mov	si,dx
	add	si,BOOT_BPB
	call	get_bpb			; is there a BPB in the first sector?
	jnc	mi2			; yes
	mov	al,byte ptr ds:[im_runs+512]	; AL = media byte
	mov	si,offset IM_160K - BPB_SECBYTES
	cmp	al,0FEh			; 160K?
	je	mi1a			; yes
	add	si,IM_320K - IM_160K
	cmp	al,0FFh			; 320K?
	jne	mi7			; no
mi1a:	call	get_bpb
	jmp	short mi2
mi7:	mov	ax,ERR_BADFORMAT
mi8:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
	stc
mi9:	ret
;
; Make sure the file has all of the volume's sectors, because DOS would copy
; part of a sector to our segment, instead of passing the read to im_hook.
;
mi2:	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = file size
	mov	cx,512
	cmp	dx,cx			; more than any volume we support?
	jae	mi2a			; yes
	div	cx			; AX = # sectors
	cmp	ax,vd_bpb.BPB_DISKSECS
	jb	mi7			; not enough
;
; Find the BPB of the image's drive in the kernel's table, whose limit covers
; only the drives before ours (so that tells us how large a BPBEX is, which
; depends on the kernel).
;
mi2a:	push	bx
	mov	dx,SIG_BASICDOS		; (not MSDOS's version of them)
	mov	ah,DOS_MSC_GETVARS
	int	21h			; ES:BX -> DOSVARS (at DV_MEM_SIZE)
	ASSUME	ES:NOTHING
	mov	di,es:[bx+DV_BPB_TABLE-DV_MEM_SIZE]._OFF
	pop	bx
	mov	al,[vd_bpbsz]
	mul	[im_unit]
	add	di,ax			; ES:DI -> BPB
	mov	[im_bpb],di
	cmp	es:[di].BPB_FATS,0	; does the volume have a FAT?
	je	mi7			; no
	cmp	es:[di].BPB_FIXED,0	; is it a hard disk?
	je	mi7			; no
;
; Put im_hook in front of the drive's driver, and read the image.
;
	push	es:[di].BPB_DEVICE._SEG
	push	es:[di].BPB_DEVICE._OFF
	push	es
	push	di
	les	di,es:[di].BPB_DEVICE
	mov	ax,es:[di].DDH_REQUEST
	mov	[im_host]._OFF,ax
	mov	[im_host]._SEG,es
	pop	di
	pop	es
	mov	word ptr ds:[DDH_REQUEST],offset im_hook
	mov	es:[di].BPB_DEVICE._OFF,0
	mov	es:[di].BPB_DEVICE._SEG,cs
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	mov	si,vd_bpb.BPB_DISKSECS	; SI = # sectors left
mi4:	mov	ax,127			; (the most that fit in a request)
	cmp	ax,si
	jbe	mi4a
	mov	ax,si
mi4a:	sub	si,ax
	mov	ch,al
	mov	cl,0
	shl	cx,1			; CX = # bytes
	sub	dx,dx
	mov	ah,DOS_HDL_READ
	int	21h
	jc	mi5
	test	si,si			; any sectors left (and carry clear)?
	jnz	mi4			; yes
	test	[vd_flags],F_NOMEM	; did the RUNs fit (and carry clear)?
	jz	mi5			; yes
	mov	ax,ERR_BADFORMAT
	stc
mi5:	pop	es:[di].BPB_DEVICE._OFF
	pop	es:[di].BPB_DEVICE._SEG
	jnc	mi6
	jmp	mi8
mi6:	mov	word ptr ds:[DDH_REQUEST],offset vdisk_req
	mov	[im_hdl],bx
;
; Move the RUNs to a block of their own (named after us, and owned by
; vd_owner), since our initialization code is discarded.
;
	mov	di,[im_rend]
	sub	di,offset im_runs
	sub	si,si			; SI:DI = length
	mov	al,MEMF_HIGH
	mov	bx,[vd_owner]
	mov	ah,CPU_ALLOC
	call	far ptr DDINT_CPU	; AX = selector, DX:CX = address
	mov	bx,[im_hdl]
	jnc	mi6a
	jmp	mi8
mi6a:	push	ax
	push	ds
	pop	es
	mov	si,DDH_NAME		; ES:SI -> "VDISK"
	mov	bx,[vd_owner]
	mov	ax,(CPU_SETBLK SHL 8) OR MCBTYPE_NONE
	call	far ptr DDINT_CPU
	pop	es
	mov	[im_rsel],es
	mov	si,offset im_runs
	mov	cx,[im_rend]
	sub	cx,si
	sub	di,di
	rep	movsb
	mov	[vd_kind],VK_IMAGE
	mov	ax,vd_bpb.BPB_DISKSECS
	shr	ax,1
	mov	[vd_bsize],ax
	clc
	ret
ENDPROC	make_image

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_bpb
;
; Copies the BPB fields that describe the disk image's volume to vd_bpb, if
; they're valid (512-byte sectors, a power-of-two number of sectors per
; cluster, a FAT12 or FAT16, and room for at least one data sector), and sets
; the rest.
;
; Inputs:
;	DS:SI -> BPB
;
; Outputs:
;	Carry clear if successful, set if the BPB isn't valid
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	make_image
;
	ASSUME	DS:CODE, ES:CODE
DEFPROC	get_bpb
	push	bx
	cmp	[si].BPB_SECBYTES,512
	jne	gb8
	mov	al,[si].BPB_CLUSSECS
	dec	ax
	test	[si].BPB_CLUSSECS,al	; zero, or a power of two?
	jnz	gb8			; no
	inc	al			; zero?
	jz	gb8			; yes
	mov	al,[si].BPB_FATS
	cbw
	mul	[si].BPB_FATSECS	; DX:AX = sectors in the FATs
	test	ax,ax			; none (eg, FAT32)?
	jz	gb8			; yes
	test	dx,dx
	jnz	gb8
	mov	bx,[si].BPB_DIRENTS
	add	bx,512 / size DIRENT - 1
	mov	cl,4
	shr	bx,cl			; BX = directory sectors
	add	ax,bx
	jc	gb9
	add	ax,[si].BPB_RESSECS	; AX = 1st data sector
	jc	gb9
	cmp	ax,[si].BPB_DISKSECS	; is it on the disk?
	jae	gb8			; no
	push	es
	push	ds
	pop	es
	add	si,BPB_SECBYTES
	mov	di,offset vd_bpb + BPB_SECBYTES
	mov	cx,BPB_HIDDENSECS - BPB_SECBYTES
	rep	movsb
	pop	es
	call	set_vol
	clc
	jmp	short gb9
gb8:	stc
gb9:	pop	bx
	ret
ENDPROC	get_bpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vdisk_init
;
; Parses the arguments as PC DOS's VDISK did (switches first, blanking any
; transfer size's digits, and then up to three numbers, ignoring anything
; else), applies the defaults and limits, and sizes the volume: one boot
; sector, one FAT (a FAT12, doubling the cluster size until there are at most
; 0FE0h clusters), and the root directory, which shrinks a sector at a time
; until a cluster fits.  Then it allocates and formats the disk's memory, and
; with /V (or DDPI_VERBOSE, from a V boot key), reports the size and drive.
; If the disk doesn't fit (or there's no drive left; see load_devices), that's
; reported, too, with or without /V, and there are no units, so that DOS
; discards the driver.  An argument that starts with a drive letter and colon
; is a disk image, which make_image handles instead, and only /R and /V matter
; then.  The details (each value adjusted, and the sizes) are
; reported only if VDISK_DETAILS is defined.
;
; Inputs:
;	ES:BX -> DDPI (DDPI_BUFPTR -> arguments)
;
; Outputs:
;	DDPI updated
;
; Modifies:
;	Any
;
; Called by:
;	VDISK (DDH_REQUEST)
;
	ASSUME	DS:NOTHING, ES:NOTHING
DEFPROC	vdisk_init,far
	push	es
	push	bx			; save the DDPI pointer
	mov	ah,CPU_GETINFO
	call	far ptr DDINT_CPU	; AH = CPUF_* flags
	and	ah,CPUF_PM
	ASSERT	<CPUF_PM>,EQ,<ADDR_SEL>
	push	ax
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	pop	ax
	mov	dh,es:[bx].DDPI_VERBOSE	; DH = FFh for a V boot key
	lds	si,es:[bx].DDPI_BUFPTR	; DS:SI -> arguments
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	word ptr es:[DDH_REQUEST],offset vdisk_req
	mov	[vd_addr],ah
	mov	[sw_char],dl
	and	dh,F_VERBOSE		; which acts as /V
	or	[vd_flags],dh
;
; A copy that vd_ioctl loaded has vd_owner set.  Otherwise, we're a DEVICE=
; driver, which owns its disk's memory, and which needs the boot drive (for
; vd_path) and the size of the kernel's BPBs (BPBEX): the length of their
; table so far (which covers only the drives before ours) divided by our
; drive #.
;
	cmp	word ptr es:[vd_owner],0
	je	vi0
	or	[vd_flags],F_MOUNT
	jmp	short vi0a
vi0:	mov	word ptr es:[vd_owner],es
	push	ds
	push	es
	mov	ah,DOS_DSK_GETDRV
	int	21h
	add	al,'A'
	mov	[vd_path],al
	mov	bp,sp
	les	bx,[bp+4]		; ES:BX -> DDPI
	mov	cl,es:[bx].DDPI_DRIVE
	mov	ah,DOS_MSC_GETVARS
	int	21h			; ES:BX -> DOSVARS (at DV_MEM_SIZE)
	mov	ax,es:[bx+DV_BPB_TABLE-DV_MEM_SIZE]._SEG
	sub	ax,es:[bx+DV_BPB_TABLE-DV_MEM_SIZE]._OFF
	div	cl
	pop	es
	pop	ds
	mov	[vd_bpbsz],al
vi0a:	push	si			; save the arguments for the numbers
;
; Look for switches: /E (with an optional :m), /R, /V, or anything else, and
; for a disk image's filename, which we null-terminate.
;
vi1:	lodsb
vi1a:	test	al,al			; end of the arguments?
	jz	vi2			; yes
	cmp	al,[sw_char]		; a switch?
	je	vi1d			; yes
	cmp	byte ptr [si],':'	; a drive letter and colon
	jne	vi1
	cmp	byte ptr [si-2],' '	; at the start of an argument?
	ja	vi1			; no
	mov	[im_name],si
	dec	[im_name]
vi1e:	lodsb
	cmp	al,' '			; the end of the argument?
	ja	vi1e			; no
	mov	byte ptr [si-1],0
	jmp	vi1a
vi1d:	lodsb
	mov	ah,al
	or	al,20h
	cmp	al,'e'			; /E?
	je	vi1c			; yes
	cmp	al,'r'			; /R?
	jne	vi1f			; no
	mov	[im_ro],DDC_WRITE	; (see im_rw)
	jmp	vi1
vi1f:	cmp	al,'v'			; /V?
	mov	al,F_VERBOSE
	je	vi1b			; yes
	mov	al,F_SWITCH
vi1b:	or	[vd_flags],al
	mov	al,ah
	jmp	vi1a
vi1c:	mov	[em_sw],-1
	lodsb
	cmp	al,':'			; a transfer size?
	jne	vi1a			; no
	call	get_num
	mov	[vd_xfer],dx
	jmp	vi1
;
; Then the numbers: buffer size, sector size, and directory entries.
;
vi2:	pop	si
	mov	dx,[im_name]
	test	dx,dx			; a disk image?
	jnz	vi2a			; yes
	jmp	vi2c
vi2a:	mov	bp,sp
	les	di,[bp]			; ES:DI -> DDPI
	ASSUME	ES:NOTHING
	cmp	es:[di].DDPI_UNITS,1	; is there a drive left?
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	ax,ERR_NOMEMORY
	jb	vi2b			; no
	call	make_image
vi2b:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	jc	vi2d
	jmp	vi8
vi2d:	pop	bx
	pop	es			; ES:BX -> DDPI
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	mov	es:[bx].DDPI_UNITS,0	; not installed
	mov	es:[bx].DDP_CONTEXT,ax	; (for vd_ioctl)
	test	[vd_flags],F_MOUNT	; did vd_ioctl load us?
	jz	vi2g			; no
	ret				; yes, so it reports the error
vi2g:	mov	cx,es:[bx].DDPI_BUFPTR._SEG
	mov	si,[im_name]
	mov	dx,offset IM_FIND
	cmp	ax,ERR_NOFILE
	je	vi2e
	cmp	ax,ERR_NOPATH
	je	vi2e
	mov	dx,offset IM_LOAD
vi2e:	EPRINTF	<"Warning: unable to %s image %ls">,<7,13,10>,ax,dx,si,cx
	jmp	vi9d
	ASSUME	DS:NOTHING,ES:CODE
vi2c:	mov	di,offset vd_bsize
	mov	cx,3
vi2f:	lodsb
	test	al,al			; end of the arguments?
	jz	vi3			; yes
	sub	al,'0'
	cmp	al,9			; a digit?
	ja	vi2f			; no
	dec	si
	call	get_num			; DX = number
	xchg	ax,dx
	stosw
	loop	vi2f
vi3:	push	es
	pop	ds
	ASSUME	DS:CODE
vi3a:	cmp	[vd_ssize],512		; the only sector size?
	je	vi3b			; yes
	or	[vd_flags],F_SSIZE
vi3b:	mov	ax,[vd_dirn]
	cmp	ax,2			; too few directory entries?
	jb	vi3c			; yes
	cmp	ax,512			; or too many?
	jbe	vi3d			; no
vi3c:	mov	ax,64
	or	[vd_flags],F_DIRN
vi3d:	mov	dx,ax
	add	ax,15
	and	al,0F0h			; round up to a sector's 16 entries
	cmp	ax,dx
	je	vi3e
	or	[vd_flags],F_DIRN
vi3e:	mov	vd_bpb.BPB_DIRENTS,ax
	cmp	[em_sw],0		; extended memory?
	je	vi4			; no
	mov	ax,[vd_xfer]
	dec	ax
	cmp	ax,8-1			; 1 to 8 sectors?
	jbe	vi4			; yes
	mov	[vd_xfer],8
	or	[vd_flags],F_XFER
;
; Limit the buffer size to the memory available (if there's a drive for it).
;
vi4:	mov	bp,sp
	les	di,[bp]			; ES:DI -> DDPI
	ASSUME	ES:NOTHING
	cmp	es:[di].DDPI_UNITS,0	; is there a drive left?
	je	vi7			; no
	cmp	[vd_bsize],0		; a buffer size?
	je	vi8			; no, so the drive is empty
	call	get_avail		; DX = K available
	test	dx,dx			; any memory?
	jz	vi7			; no
	cmp	dx,[vd_bsize]
	jae	vi4a
	mov	[vd_bsize],dx
	or	[vd_flags],F_BSIZE
vi4a:	call	make_disk
	jnc	vi8
;
; Update the DDPI, and with /V or a failure, report the size and drive (and
; the failure, if any).
;
vi7:	or	[vd_flags],F_NOMEM
vi8:	pop	bx
	pop	es			; ES:BX -> DDPI
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	mov	es:[bx].DDPI_END._OFF,offset resident_end
	mov	es:[bx].DDP_CONTEXT,ERR_NOMEMORY ; (if not installed)
	mov	ah,[vd_flags]
	mov	al,1
	test	ah,F_NOMEM		; installed?
	jz	vi8a			; yes
	dec	ax
	mov	es:[bx].DDPI_UNITS,al	; no units
	test	ah,F_MOUNT		; did vd_ioctl load us?
	jz	vi8c			; no
	ret				; yes, so it reports the error
vi8a:	mov	es:[bx].DDPI_UNITS,al	; 1 unit
	test	ah,F_VERBOSE		; anything to report?
	jz	vi9e			; no
vi8c:	mov	al,es:[bx].DDPI_DRIVE
	add	al,'A'
	push	ax
	push	[vd_bsize]
	DOSUTIL	PRINTF
	db	"VDISK "
	VERSION_STR
	db	" %dK virtual disk %c:",13,10,0
	add	sp,4
	test	[vd_flags],F_NOMEM	; installed?
	jz	vi8b			; yes
	PRINTF	<"VDISK not installed - insufficient memory",7,13,10>
	jmp	short vi9d
vi8b:
	IFDEF	VDISK_DETAILS
	mov	si,offset ADJ_MSGS
	mov	bl,[vd_flags]
vi9:	shl	bl,1			; is the next message needed?
	jnc	vi9b			; no
	PRINTF	<"   %s",13,10>,si
vi9b:	lodsb
	test	al,al
	jnz	vi9b
	cmp	si,offset ADJ_END
	jb	vi9
	PRINTF	<"   Buffer size:       %4d KB",13,10>,[vd_bsize]
	PRINTF	<"   Sector size:        512",13,10>
	PRINTF	<"   Directory entries: %4d",13,10>,vd_bpb.BPB_DIRENTS
	cmp	[em_sw],0		; extended memory?
	je	vi9d			; no
	PRINTF	<"   Transfer size:     %4d",13,10>,[vd_xfer]
	ENDIF
vi9d:	PRINTF	<13,10>
vi9e:	ret
ENDPROC	vdisk_init

CODE	ends

	end
