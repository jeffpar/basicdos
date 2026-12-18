;
; BASIC-DOS FAT32 Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; This module is only in BASDOS32.COM, the kernel for 80386 systems, whose
; cluster and sector numbers are 32-bit values (see X32 in dos.inc); below,
; "DX" in an X32 instruction is EDX, and so on.  The other modules call these
; functions for whatever FAT32 volumes do differently.
;
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTNEAR	<read_buffer>

CLN_MASKHI	equ	0FFFh		; upper half of a FAT32 entry's CLN

	ASSERT	<size SCB>,EQ,SCB_SIZE32
	ASSERT	<size SFB>,EQ,SFB_SIZE32
	ASSERT	<size BPBEX>,EQ,BPBEX_SIZE32

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_cln32
;
; get_cln for a FAT32 volume.
;
; Inputs:
;	EDX = CLN
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, EDX = next CLN
;	On failure, carry set, AX = error code
;
; Modifies:
;	EAX, EDX
;
; Called by:
;	get_cln
;
DEFPROC	get_cln32,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	push	si
	push	ds
	call	read_fat32		; DS:SI+BX -> FAT entry
	jc	gcl9
	X32	<mov dx,[si+bx]>
	db	66h,81h,0E2h		; AND EDX,0FFFFFFFh (and clear carry)
	dw	-1,CLN_MASKHI
gcl9:	pop	ds
	pop	si
	pop	bx
	ret
ENDPROC	get_cln32

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; read_fat32
;
; Reads the FAT sector with a CLN's entry.
;
; Inputs:
;	EDX = CLN
;	DI -> BPB
;
; Outputs:
;	On success, carry clear, DS:SI -> FAT sector, BX = entry's offset
;	On failure, carry set, AX = error code
;
; Modifies:
;	EAX, BX, EDX, SI, DS
;
; Called by:
;	get_cln32, set_cln32
;
DEFPROC	read_fat32,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	bx,dx
	and	bx,127			; 128 entries per sector
	shl	bx,1
	shl	bx,1			; BX = entry's offset
	db	66h,0C1h,0EAh,7		; SHR EDX,7
	X32	<sub ax,ax>
	mov	ax,cs:[di].BPB_RESSECS
	X32	<add dx,ax>		; EDX = LBA
	mov	al,cs:[di].BPB_DRIVE
	mov	si,offset FAT_BUFHDR
	jmp	read_buffer
ENDPROC	read_fat32

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_cln32
;
; set_cln for a FAT32 volume, which preserves the upper 4 bits of the entry
; (they're reserved), and keeps the volume's free cluster count current (see
; fat_count), since counting a large volume's free clusters takes a while.
;
; Inputs:
;	EAX = new FAT entry value
;	EDX = CLN
;	DI -> BPB
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	EAX
;
; Called by:
;	set_cln
;
DEFPROC	set_cln32,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push bx>
	X32	<push cx>
	X32	<push dx>
	push	si
	push	ds
	X32	<mov cx,ax>
	db	66h,81h,0E1h		; AND ECX,0FFFFFFFh
	dw	-1,CLN_MASKHI
	call	read_fat32		; DS:SI+BX -> FAT entry
	jc	scl9
	X32	<mov dx,[si+bx]>
	X32	<mov ax,dx>
	db	66h,25h			; AND EAX,0FFFFFFFh (the old value)
	dw	-1,CLN_MASKHI
	X32	<xor dx,ax>		; EDX = only the reserved bits
	X32	<or dx,cx>
	X32	<mov [si+bx],dx>
	mov	[si-size BUFHDR].BUF_DIRTY,1
	X32	<neg cx>
	sbb	bx,bx			; BX = -1 if the cluster is now used
	X32	<neg ax>
	adc	bx,0			; plus 1 if it was used before
	clc				; (a sum of zero sets carry)
	jz	scl9			; no change
	call	fat_count
scl9:	pop	ds
	pop	si
	X32	<pop dx>
	X32	<pop cx>
	X32	<pop bx>
	ret
ENDPROC	set_cln32

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fat_count
;
; Adjusts a FAT32 volume's free cluster count, and copies it to the volume's
; FSINFO sector, so that the count needn't be taken again the next time the
; volume is used.  If the count is unknown (-1), it already is there, too (see
; set_bpb32).
;
; Inputs:
;	BX = 1 or -1
;	DI -> BPB
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code
;
; Modifies:
;	EAX, EBX, EDX, SI, DS
;
; Called by:
;	set_cln32
;
DEFPROC	fat_count,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	X32	<cmp [di].BPB_FREECLNS,-1>
	je	fct9			; (and carry is clear)
	db	66h,0Fh,0BFh,0DBh	; MOVSX EBX,BX
	X32	<add bx,[di].BPB_FREECLNS>
	X32	<mov [di].BPB_FREECLNS,bx>
	mov	dx,[di].BPB_FSINFO
	test	dx,dx			; is there an FSINFO sector?
	jz	fct9			; no (and carry is clear)
	ZX32	dx
	mov	al,[di].BPB_DRIVE
	mov	si,offset FAT_BUFHDR
	call	read_buffer		; DS:SI -> FSINFO
	ASSUME	DS:NOTHING
	jc	fct9
	X32	<mov [si].FSI_FREE,bx>
	X32	<mov bx,cs:[di].BPB_NEXTCLN>
	X32	<mov [si].FSI_NEXT,bx>
	mov	[si-size BUFHDR].BUF_DIRTY,1
fct9:	ret
ENDPROC	fat_count

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_dcln
;
; Returns a DIRENT's first cluster.  Its upper half is valid only on a FAT32
; volume, and since a caller may not have the volume's BPB yet, raw_dcln
; returns both halves as they are, for chk_dcln to check later.
;
; Inputs:
;	DS:SI -> DIRENT (get_dcln and raw_dcln)
;	DI -> BPB (get_dcln and chk_dcln)
;	EDX = value from raw_dcln (chk_dcln)
;
; Outputs:
;	EDX = CLN, carry clear
;
; Modifies:
;	EDX
;
; Called by:
;	chk_filename, dsk_rmdir, get_dir, get_parent, mv_file, sfb_create;
;	via raw_dcln and chk_dcln: del_dirent
;
DEFPROC	get_dcln,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	call	raw_dcln
	DEFLBL	chk_dcln,near
	X32	<cmp cs:[di].BPB_ROOTCLN,0>
	jne	gdc9			; FAT32 (and carry is clear)
	ZX32	dx
gdc9:	ret
	DEFLBL	raw_dcln,near
	mov	dx,word ptr [si].DIR_CLNHI
	db	66h,0C1h,0E2h,16	; SHL EDX,16
	mov	dx,[si].DIR_CLN
	ret
ENDPROC	get_dcln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_dcln
;
; Sets a DIRENT's first cluster, leaving its upper half alone unless it's on a
; FAT32 volume.
;
; Inputs:
;	DS:SI -> DIRENT
;	DI -> BPB
;	EDX = CLN
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	dsk_mkdir, mv_file, sfb_commit, sfb_create
;
DEFPROC	set_dcln,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	[si].DIR_CLN,dx
	X32	<cmp cs:[di].BPB_ROOTCLN,0>
	je	sdc9			; not FAT32
	X32	<push dx>
	inc	sp			; (skip the lower half)
	inc	sp
	pop	word ptr [si].DIR_CLNHI
sdc9:	ret
ENDPROC	set_dcln

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_bpb32
;
; Sets a BPB's 32-bit fields (see BPBEX) once its driver has built the rest.
; They're copies of the 16-bit ones if the volume is small enough for those
; (or has no FAT); otherwise, the driver leaves it to us to find the volume's
; parts, and if BPB_FATSECS16 is zero, it's a FAT32 volume, so we read the rest
; of what we need from its boot sector.
;
; Inputs:
;	DI -> BPB
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code, and BPB_SECBYTES is zero
;
; Modifies:
;	EAX
;
; Called by:
;	get_bpb, hdl_ioctl, sysinit
;
DEFPROC	set_bpb32,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push cx>
	X32	<push dx>
	push	si
	push	ds
	push	es
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	X32	<sub ax,ax>
	X32	<mov es:[di].BPB_ROOTCLN,ax>
	X32	<mov es:[di].BPB_NEXTCLN,ax>
	mov	es:[di].BPB_FSINFO,ax
	mov	ax,es:[di].BPB_FATSECS16
	X32	<mov es:[di].BPB_FATSECS,ax>
	mov	ax,es:[di].BPB_LBAROOT16
	X32	<mov es:[di].BPB_LBAROOT,ax>
	mov	ax,es:[di].BPB_LBADATA16
	X32	<mov es:[di].BPB_LBADATA,ax>
	mov	ax,es:[di].BPB_CLUSTERS16
	X32	<mov es:[di].BPB_CLUSTERS,ax>
	mov	ax,es:[di].BPB_FREECLNS16
	inc	ax
	X32	<dec ax>		; (so that 0FFFFh becomes -1)
	X32	<mov es:[di].BPB_FREECLNS,ax>
	X32	<sub ax,ax>
	mov	ax,es:[di].BPB_DISKSECS16
	test	ax,ax
	jnz	sb1
	X32	<mov ax,es:[di].BPB_LARGESECS.LW>
sb1:	X32	<mov es:[di].BPB_DISKSECS,ax>
	cmp	es:[di].BPB_FATS,0	; does the volume have a FAT?
	je	sb8			; no
	cmp	es:[di].BPB_FATSECS16,0
	je	sb2			; it's FAT32
	cmp	es:[di].BPB_DISKSECS16,0
	jne	sb8			; the driver did it all
	jmp	short sb3
sb8:	clc
sb9:	pop	es
	ASSUME	ES:NOTHING
	pop	ds
	pop	si
	X32	<pop dx>
	X32	<pop cx>
	ret
	ASSUME	ES:DOS
;
; We support FAT32's only version (0), and volumes that keep every FAT the same
; (bit 7 of the word before the version is clear).
;
sb2:	X32	<sub dx,dx>		; EDX = LBA (0)
	mov	al,es:[di].BPB_DRIVE
	mov	si,offset FAT_BUFHDR
	call	read_buffer		; DS:SI -> boot sector
	JNEAR	b,sb7a
	mov	ax,[si+BS_ROOTCLN-4]
	and	ax,80h
	or	ax,[si+BS_ROOTCLN-2]
	JNEAR	nz,sb7
	X32	<mov ax,[si+BS_FATSECS32]>
	X32	<mov es:[di].BPB_FATSECS,ax>
	X32	<mov ax,[si+BS_ROOTCLN]>
	X32	<mov es:[di].BPB_ROOTCLN,ax>
	X32I	<sub ax,2>,0
	JNEAR	b,sb7			; the root has no cluster
	mov	ax,[si+BS_FSINFO]
	cmp	ax,es:[di].BPB_RESSECS	; (it may be -1 if there's none)
	jae	sb3
	mov	es:[di].BPB_FSINFO,ax
;
; Find the parts of the volume, make sure there's a FAT entry for every
; cluster, and that a cluster's size fits in BPB_CLUSBYTES.
;
sb3:	X32	<sub ax,ax>
	X32	<sub cx,cx>
	mov	al,es:[di].BPB_FATS
	X32	<mul es:[di].BPB_FATSECS>
	mov	cx,es:[di].BPB_RESSECS
	X32	<add ax,cx>
	X32	<mov es:[di].BPB_LBAROOT,ax>
	mov	cx,es:[di].BPB_DIRENTS
	add	cx,15
	shr	cx,1
	shr	cx,1
	shr	cx,1
	shr	cx,1			; CX = # sectors (16 DIRENTs each)
	X32	<add ax,cx>
	X32	<mov es:[di].BPB_LBADATA,ax>
	X32	<mov dx,es:[di].BPB_DISKSECS>
	X32	<sub dx,ax>
	jbe	sb7
	mov	cl,es:[di].BPB_CLUSLOG2
	X32	<shr dx,cl>
	X32	<mov es:[di].BPB_CLUSTERS,dx>
	mov	cl,8			; FAT16 has 256 entries per sector
	X32	<cmp es:[di].BPB_ROOTCLN,0>
	je	sb4
	dec	cx			; FAT32 has 128
sb4:	X32	<mov ax,es:[di].BPB_FATSECS>
	X32	<shl ax,cl>
	X32	<inc dx>		; (the first 2 entries aren't used)
	X32	<cmp ax,dx>
	jbe	sb7
	cmp	es:[di].BPB_CLUSBYTES,0
	jne	sb5
sb7:	mov	ax,ERR_BADMEDIA
sb7a:	mov	es:[di].BPB_SECBYTES,0	; the BPB isn't valid
	stc
	jmp	sb9
;
; The FSINFO sector's free cluster count is valid unless it's too large.
;
sb5:	X32I	<mov es:[di].BPB_FREECLNS,-1>,-1
	mov	dx,es:[di].BPB_FSINFO
	test	dx,dx
	jz	sb8a
	ZX32	dx
	mov	al,es:[di].BPB_DRIVE
	mov	si,offset FAT_BUFHDR
	call	read_buffer		; DS:SI -> FSINFO
	jc	sb6
	cmp	word ptr [si].FSI_SIG1,'RR'
	jne	sb6
	cmp	word ptr [si].FSI_SIG2,'rr'
	jne	sb6
	X32	<mov ax,[si].FSI_NEXT>
	X32	<mov es:[di].BPB_NEXTCLN,ax>
	X32	<mov ax,[si].FSI_FREE>
	X32	<cmp ax,es:[di].BPB_CLUSTERS>
	ja	sb8a
	X32	<mov es:[di].BPB_FREECLNS,ax>
	jmp	short sb8a
sb6:	mov	es:[di].BPB_FSINFO,0	; it isn't an FSINFO sector
sb8a:	jmp	sb8
ENDPROC	set_bpb32

DOS	ends

	end
