;
; BASIC-DOS Virtual Disk Driver (VDISK.SYS)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage (in CONFIG.SYS):
;
;	DEVICE=EXT\SYS\VDISK.SYS [bbb] [sss] [ddd] [/E[:m]] [/V]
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
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	disk.inc
	include	cpu.inc
	include	version.inc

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

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vdisk_req
;
; Handles every request after DDC_INIT (see vdisk_init): MEDIACHK, BUILDBPB,
; READ, WRITE, and WRITEV; any other is DDERR_UNKCMD.  The media never
; changes, but the kernel's BPB is built (from vd_bpb) the first time it's
; checked.  A READ or WRITE is a CPU_MOVE (with a MOVEPKT on the stack)
; between the buffer and the disk's memory at LBA * 512 + DDPRW_OFFSET
; (the kernel keeps every transfer within the volume; see lim_count).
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

vq6:	push	es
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

	DEFLBL	resident_end

;
; Everything from here on is discarded after initialization.
;
F_BSIZE		equ	80h	; buffer size adjusted
F_SSIZE		equ	40h	; sector size adjusted
F_DIRN		equ	20h	; directory entries adjusted
F_XFER		equ	10h	; transfer size adjusted
F_SWITCH	equ	08h	; invalid switch character
F_NOMEM		equ	04h	; not installed (insufficient memory)
F_VERBOSE	equ	02h	; /V (display the results)

vd_flags	db	0		; F_* bits
em_sw		db	0		; -1 for /E (extended memory)
sw_char		db	'/'		; switch char
vd_bsize	dw	0		; buffer size (K)
vd_ssize	dw	0		; sector size (bytes)
vd_dirn		dw	0		; directory entries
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
; discards the driver.  The details (each value adjusted, and the sizes) are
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
	push	si			; save the arguments for the numbers
;
; Look for switches: /E (with an optional :m), /V, or anything else.
;
vi1:	lodsb
vi1a:	test	al,al			; end of the arguments?
	jz	vi2			; yes
	cmp	al,[sw_char]		; a switch?
	jne	vi1			; no
	lodsb
	mov	ah,al
	or	al,20h
	cmp	al,'e'			; /E?
	je	vi1c			; yes
	cmp	al,'v'			; /V?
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
	mov	di,offset vd_bsize
	mov	cx,3
vi2a:	lodsb
	test	al,al			; end of the arguments?
	jz	vi3			; yes
	sub	al,'0'
	cmp	al,9			; a digit?
	ja	vi2a			; no
	dec	si
	call	get_num			; DX = number
	xchg	ax,dx
	stosw
	loop	vi2a
vi3:	push	es
	pop	ds
	ASSUME	DS:CODE
	cmp	[vd_bsize],0		; buffer size given?
	jne	vi3a			; yes
	mov	[vd_bsize],64
	or	[vd_flags],F_BSIZE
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
vi4:	call	get_avail		; DX = K available
	mov	bp,sp
	les	di,[bp]			; ES:DI -> DDPI
	ASSUME	ES:NOTHING
	cmp	es:[di].DDPI_UNITS,0	; is there a drive left?
	je	vi7			; no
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
	mov	al,1
	test	[vd_flags],F_NOMEM
	jz	vi8a
	dec	ax
vi8a:	mov	es:[bx].DDPI_UNITS,al	; 1 unit (or 0 if not installed)
	test	[vd_flags],F_NOMEM OR F_VERBOSE ; anything to report?
	jz	vi9e			; no
	mov	al,es:[bx].DDPI_DRIVE
	add	al,'A'
	push	ax
	push	[vd_bsize]
	DOSUTIL	PRINTF
	db	"VDISK "
	VERSION_STR
	db	" %dKb virtual disk %c:",13,10,0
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

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; make_disk
;
; Sizes the volume (see VALIDATE in PC DOS's VDISK): one boot sector, one FAT
; (a FAT12, doubling the cluster size until there are at most 0FE0h clusters),
; and the root directory, which shrinks a sector at a time until a cluster
; fits.  Then it allocates the disk's memory (a block that our block owns,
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
DEFPROC	make_disk
	mov	ax,[vd_bsize]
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
	or	[vd_flags],F_DIRN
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
	or	[vd_flags],F_DIRN
	jmp	md1
md2:	mov	vd_bpb.BPB_LBADATA,ax
	sub	ax,bx
	mov	vd_bpb.BPB_LBAROOT,ax
	mov	dx,vd_bpb.BPB_DISKSECS
	sub	dx,vd_bpb.BPB_LBADATA	; DX = data sectors
	mov	al,vd_bpb.BPB_CLUSSECS
	mov	cl,-1
md2a:	inc	cl
	shr	al,1
	jnc	md2a			; CL = log2 of the sectors per cluster
	mov	[vd_log2],cl
	shr	dx,cl
	mov	[vd_cls],dx
	mov	ax,512
	shl	ax,cl
	mov	[vd_clb],ax
;
; Allocate the disk's memory, which our block owns, and name it after us.
; It comes from the top of free memory, so that our initialization code
; rejoins the free memory below it when DOS shrinks our block.
;
	mov	ax,[vd_bsize]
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
	mov	bx,ds			; BX = owner (our block)
	mov	ah,CPU_ALLOC
	call	far ptr DDINT_CPU	; DX:CX = address
	jc	md1c
	mov	[vd_base].LW,cx
	mov	[vd_base].HW,dx
	push	ds
	pop	es
	mov	si,DDH_NAME		; ES:SI -> "VDISK"
	mov	bx,ds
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
md2d:	mov	si,offset vd_bpb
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

CODE	ends

	end
