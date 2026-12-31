;
; BASIC-DOS Handle Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSPSP equ 1
	DOSFUNC equ 1
	include	macros.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTNEAR	<dev_request,scb_release,dev_auto>
	EXTNEAR	<chk_devname,chk_filename>
	EXTNEAR	<get_bpb,get_psp,find_cln,new_bpb>
	EXTNEAR	<clns_request,advance_cln,file_request,fsd_read>
	EXTNEAR	<fsd_open,fsd_close,fsd_time>
	EXTNEAR	<flush_buffers,drop_buffers>
	EXTNEAR	<sfb_create,sfb_commit,write_file>
	EXTNEAR	<msc_sigctrlc,msc_readctrlc,con_read>

	EXTBYTE	<err_active,scb_locked>
	EXTWORD	<sfb_hook>
	EXTWORD	<scb_active>
	EXTLONG	<bpb_table,sfb_table>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_create (REG_AH = 3Ch)
;
; Creates (or truncates) a file, or opens a device, and returns a handle for
; it.
;
; Inputs:
;	REG_CX = attributes (see DIRATTR_*)
;	REG_DS:REG_DX -> name of device/file
;
; Outputs:
;	On success, carry clear, REG_AX = PFH (or SFH if no active PSP)
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	FUNCTBL, r3_open
;
DEFPROC	hdl_create,DOS
	mov	dx,offset sfb_create
	jmp	short ho0
ENDPROC	hdl_create

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_open (REG_AH = 3Dh)
;
; Opens a device or file and returns a handle for it.  Its ho0 label (DX =
; sfb_create or sfb_open) is shared with hdl_create.
;
; Inputs:
;	REG_AL = mode (see MODE_*)
;	REG_DS:REG_DX -> name of device/file
;
; Outputs:
;	On success, carry clear, REG_AX = PFH (or SFH if no active PSP)
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, DS, ES
;
; Called by:
;	FUNCTBL, hdl_close (via ho9), hdl_create (via ho0), hdl_dup (via ho8,
;	via ho9), r3_open
;
DEFPROC	hdl_open,DOS
	mov	dx,offset sfb_open
ho0:	call	pfh_alloc		; ES:DI = free handle entry (DX preserved)
	ASSUME	ES:NOTHING
	jc	ho9
	push	di			; save free handle entry
	mov	bl,[bp].REG_AL
	and	bl,NOT MODE_CREATE	; BL = mode
	mov	cl,[bp].REG_CL		; CL = attributes (create only)
	mov	si,[bp].REG_DX
	mov	ds,[bp].REG_DS		; DS:SI = name of device/file
	ASSUME	DS:NOTHING
	call	dx			; open or create
	pop	di			; restore handle entry
	jc	ho9
ho8:	call	pfh_set			; update handle entry
ho9:	mov	[bp].REG_AX,ax		; update REG_AX and return CARRY
	ret
ENDPROC	hdl_open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_dup (REG_AH = 45h)
;
; The new handle is another reference to the same SFB, so the file stays open
; until the last of its handles is closed (see sfb_close).
;
; Inputs:
;	REG_BX = PFH (Process File Handle)
;
; Outputs:
;	On success, carry clear, REG_AX = new PFH (or SFH if no active PSP)
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DI, ES
;
; Called by:
;	FUNCTBL, r3_close
;
DEFPROC	hdl_dup,DOS
	call	pfh_alloc		; ES:DI = free handle entry
	ASSUME	ES:NOTHING
	jc	ho9
	mov	bx,[bp].REG_BX		; BX = Process File Handle
	call	sfb_get			; BX -> SFB
	jc	ho9
	inc	[bx].SFB_REFS		; add the new handle's reference
	jmp	ho8
ENDPROC	hdl_dup

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_close (REG_AH = 3Eh)
;
; Closes a handle.
;
; Inputs:
;	REG_BX = PFH (Process File Handle)
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	FUNCTBL, r3_close
;
DEFPROC	hdl_close,DOS
	mov	bx,[bp].REG_BX		; BX = Process File Handle
	call	pfh_close
	jc	ho9			; update REG_AX and return CARRY
	ret
ENDPROC	hdl_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_read (REG_AH = 3Fh)
;
; Reads from the device or file open with a handle.
;
; Inputs:
;	REG_BX = handle
;	REG_CX = byte count
;	REG_DS:REG_DX -> data buffer
;
; Outputs:
;	On success, REG_AX = bytes read, carry clear
;	On failure, REG_AX = error code, carry set
;
; Modifies:
;	Any
;
; Called by:
;	FUNCTBL, hdl_write (via hr8), r3_read
;
DEFPROC	hdl_read,DOS
	mov	bx,[bp].REG_BX		; BX = PFH ("handle")
	call	sfb_get			; BX -> SFB
	jc	hr8
	mov	es,[bp].REG_DS
;
; sfb_get preserves the caller's CX (byte count) and DX (buffer offset).
;
; Like DOS, a read from the session's console (eg, "COPY CON: TEST.TXT") is a
; line read: characters are echoed and can be edited until ENTER is pressed,
; and then the line is returned with CR/LF (see con_read).  Since we don't
; buffer partial lines, reads of fewer than 4 bytes go to the device as-is.
;
	cmp	cx,4			; room for a line?
	jb	hr1			; no
	mov	si,[scb_active]
	test	si,si			; is there an active session?
	jz	hr1			; no
	push	bx
	mov	bl,[si].SCB_SFHOUT	; BL = session console SFH
	call	sfb_from_sfh		; BX -> session console SFB
	xchg	ax,bx
	pop	bx
	jc	hr1
	cmp	ax,bx			; reading from the session console?
	jne	hr1			; no
	call	con_read
	jmp	short hr8
hr1:	mov	al,DDPU_HANDLE		; (like IO_COOKED)
	call	sfb_read
hr8:	mov	[bp].REG_AX,ax		; update REG_AX and return CARRY
hr9:	ret
ENDPROC	hdl_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_write (REG_AH = 40h)
;
; Writes to the device or file open with a handle.
;
; Inputs:
;	REG_BX = handle
;	REG_CX = byte count
;	REG_DS:REG_DX -> data buffer
;
; Outputs:
;	On success, REG_AX = bytes written, carry clear
;	On failure, REG_AX = error code, carry set
;
; Modifies:
;	AX, BX, DX, SI, DI, DS, ES
;
; Called by:
;	FUNCTBL, r3_read
;
DEFPROC	hdl_write,DOS
	mov	bx,[bp].REG_BX		; BX = PFH ("handle")
	call	sfb_get			; BX -> SFB
	jc	hw8
	mov	si,dx			; sfb_get preserves CX and DX
	mov	ds,[bp].REG_DS		; DS:SI = data to write
	ASSUME	DS:NOTHING
	mov	al,IO_COOKED
	call	sfb_write
hw8:	jmp	short hr8		; update REG_AX and return CARRY
ENDPROC	hdl_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_seek (REG_AH = 42h)
;
; Moves the file position of the file open with a handle.
;
; Inputs:
;	REG_BX = handle
;	REG_AL = method (ie, SEEK_BEG, SEEK_CUR, or SEEK_END)
;	REG_CX:REG_DX = distance, in bytes
;
; Outputs:
;	On success, carry clear, REG_DX:REG_AX = new file location
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	FUNCTBL, hdl_ioctl (via hs8), r3_close
;
DEFPROC	hdl_seek,DOS
	mov	bx,[bp].REG_BX		; BX = PFH ("handle")
	call	sfb_get
	jc	hs8
	mov	ax,[bp].REG_AX		; AL = method
;
; sfb_get preserves the caller's CX:DX distance.
;
	call	sfb_seek		; BX -> SFB
	jc	hs8
	mov	[bp].REG_DX,cx
	xchg	ax,dx			; REG_DX:REG_AX = new CX:DX
hs8:	mov	[bp].REG_AX,ax		; update REG_AX and return CARRY
	ret
ENDPROC	hdl_seek

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_time (REG_AH = 57h)
;
; Gets or sets the time and date of the file open with the handle.  A time
; and date that are set are written to the file's DIRENT when it's closed,
; in place of the time of its last write (see sfb_commit), or passed to the
; driver of a volume without a FAT (see fsd_close), unless the driver can't
; change the volume (eg, a CD-ROM; see fsd_time).  Setting the time and date
; of a device or volume does nothing.
;
; Inputs:
;	REG_AL = 0 to get the time and date, or 1 to set them
;	REG_BX = handle
;	REG_CX = time, REG_DX = date (see DIRENT; when REG_AL = 1)
;
; Outputs:
;	On success, carry clear (and if REG_AL = 0, REG_CX = time and
;	REG_DX = date)
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX
;
; Called by:
;	fsd_time (via hdl_tmerr, via hdl_tmfat), FUNCTBL, hdl_ioctl (via ht8),
;	r3_close
;
DEFPROC	hdl_time,DOS
	mov	bx,[bp].REG_BX		; BX = PFH ("handle")
	call	sfb_get			; BX -> SFB (CX and DX preserved)
	jc	ht8
	mov	al,[bp].REG_AL
	dec	al			; REG_AL = 1 (set)?
	jz	ht2			; yes
	jns	ht7			; no, and it's not 0 (get) either
	mov	ax,[bx].SFB_TIME
	mov	[bp].REG_CX,ax
	mov	ax,[bx].SFB_DATE
	mov	[bp].REG_DX,ax		; (carry is clear)
	ret
ht2:	mov	al,[bx].SFB_DRIVE
	test	al,al			; is it a device?
	jl	ht9			; yes (carry clear)
	test	[bx].SFB_ATTR,DIRATTR_VOLUME
	jnz	ht9			; it's a volume (carry clear)
	jmp	fsd_time		; can the volume be changed?
	DEFLBL	hdl_tmfat,near		; (see set_fault)
	mov	[bx].SFB_TIME,cx
	mov	[bx].SFB_DATE,dx
	or	[bx].SFB_FLAGS,SFBF_DIRTY OR SFBF_DTSET
	ret
ht7:	mov	ax,ERR_INVALID
	stc
	DEFLBL	hdl_tmerr,near		; (see fsd_time)
ht8:	mov	[bp].REG_AX,ax		; update REG_AX and return CARRY
ht9:	ret
ENDPROC	hdl_time

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; hdl_ioctl (REG_AH = 44h)
;
; Sends an IOCTL request to the device (or volume) open with a handle.
;
; Inputs:
;	REG_AL = sub-function code (see IOCTL_* in devapi.inc)
;	REG_BX = handle
;	REG_CX = IOCTL-specific data
;	REG_DX = IOCTL-specific data
;	REG_DS:REG_SI -> optional IOCTL-specific data
;
; Outputs:
;	On success, carry clear, REG_DX = result
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, BX, DX, DI, DS, ES
;
; For a volume handle (see chk_volume), the request goes to the drive's
; block driver, with the drive # as the unit (and the IOCTL code in DH, which
; dev_request moves to DDP_CODE); block driver IOCTL errors (eg, a FORMAT
; failure) are returned to the caller instead of the critical error handler.
;
; Called by:
;	FUNCTBL, r3_ioctl
;
DEFPROC	hdl_ioctl,DOS
	mov	bx,[bp].REG_BX		; BX = PFH ("handle")
	call	sfb_get
	jc	hs8			; return error in REG_AX
	mov	ax,[bp].REG_AX		; recover request only after validating the handle
;
; Like DOS, we handle IOCTL_GETDATA ourselves: REG_DX bit 7 is set for a
; device; otherwise, bits 0-5 contain the file's (0-based) drive #.
;
	cmp	al,IOCTL_GETDATA	; get device data?
	jne	hi1			; no
	mov	al,[bx].SFB_DRIVE	; AL = drive # (-1 if device)
	cbw
	test	ax,ax			; device?
	jge	hi0			; no (and carry is clear)
	mov	ax,80h			; yes
hi0:	mov	[bp].REG_DX,ax
	ret

;
; For a file, IOCTL_OUTSTATUS fails with the error that write_handle recorded,
; if any, and clears it, as a printer's driver does for its last write error.
;
hi1:
	IFDEF	DOS32
;
; For a volume, IOCTL_SETDATA makes sector CX:DX its new origin (SFB_CLN):
; the handle's positions and size are then relative to it, so that sectors
; beyond the first 4GB can be read (and written).
;
	cmp	al,IOCTL_SETDATA	; set device data?
	jne	hi1d			; no
	test	[bx].SFB_ATTR,DIRATTR_VOLUME
	jz	hi1d			; not a volume
	mov	[bx].SFB_CLN.LW,dx
	mov	[bx].SFB_CLN.HW,cx
	X32I	<mov [bx].SFB_CURPOS.LW,0>,0
	call	vol_init		; set the size from there
	clc
	ret
hi1d:
	ENDIF
	cmp	al,IOCTL_OUTSTATUS	; check output status?
	jne	hi1c			; no
	cmp	[bx].SFB_DRIVE,0	; device?
	jl	hi2			; yes
	sub	ax,ax
	xchg	al,[bx].SFB_WRERR	; AX = error code (zero if none)
	cmp	al,1			; any error?
	cmc				; carry is set if so
	jc	hi8			; return error in REG_AX
	ret

hi1c:	cmp	al,IOCTL_COMDEBUG	; requires an exclusive handle
	jne	hi2
	mov	ah,[bx].SFB_MODE
	and	ah,MODE_DENY_RD OR MODE_DENY_NONE ; AH = sharing mode
	cmp	ah,MODE_DENY_RW
	je	hi1a
	mov	ax,ERR_ACCDENIED
	stc
hi8:	jmp	short ht8		; return error in REG_AX
;
; The driver frees the port's context, so the handle no longer has one (and
; closing it, which ends the reservation, leaves the port alone).
;
hi1a:	push	bx
	push	ds			; (hi3 changes DS)
	call	hi2
	pop	ds
	pop	bx
	jc	hi1b
	mov	[bx].SFB_CONTEXT,0
hi1b:	ret

hi2:	les	di,[bx].SFB_DEVICE	; ES:DI -> driver
	mov	ah,[bx].SFB_DRIVE	; AH = drive # (-1 if device)
	mov	bx,[bx].SFB_CONTEXT	; BX = context
	xchg	bx,dx			; DX = context, BX = REG_DX
	test	ah,ah			; is the handle a volume?
	js	hi3			; no
	mov	dh,al			; yes, so pass the code in DH
	mov	al,ah			; and the drive # as the unit (AL)
hi3:	mov	ah,DDC_IOCTLIN
	mov	ds,[bp].REG_DS		; in case DS:SI is required as well
	ASSUME	DS:NOTHING
	call	dev_request
	jc	hi8			; return error in REG_AX
	mov	[bp].REG_DX,dx		; REG_DX = result
;
; Record whether the process has raw keys enabled, so that if it ends without
; disabling them, psp_termcode can do it (see reset_keys).
;
	cmp	byte ptr [bp].REG_AL,IOCTL_SETKEYS
	jne	hi9
	call	get_psp
	jz	hi9
	mov	es,ax
	mov	al,[bp].REG_CL
	mov	es:[PSP_RAWKEYS],al
;
; TODO: PC DOS 2.00 apparently returns the result in REG_AX as well as REG_DX.
; If we wish to do the same, then xchg ax,dx and jmp hs8.  However, there's no
; need if no one depended on that behavior.
;
hi9:	clc
	ret
ENDPROC	hdl_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_open
;
; Opens a device, volume, or file, returning a new SFB (or for CON, AUX, or
; PRN, the session's SFB for it).  Its sfb_open_fcb entry takes an FCB.
;
; Inputs:
;	BL = mode (see MODE_*)
;	DS:SI -> name of device/file (sfb_open)
;	DS:SI -> FCB (sfb_open_fcb with AH = 10h, AL = search attributes)
;
; Outputs:
;	On success, BX -> SFB, DX = context (if any), carry clear
;	On failure, AX = error code, carry set
;
; Modifies:
;	AX, BX, CX, DX, DI
;
; Called by:
;	dev_auto (via sfb_dev, via sfb_fail, via sfb_nodev), fcb_open (via
;	sfb_open_fcb), fsd_open (via sfb_opret), hdl_open, sfb_create (via
;	sfb_open_fcb, via sfb_opret)
;
DEFPROC	sfb_open,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	sub	ax,ax			; AH = 0 (filename), AL = attributes
	DEFLBL	sfb_open_fcb,near
	push	si
	push	ds
	push	es
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	LOCK_SCB
	ASSUME	ES:NOTHING
	call	chk_devname		; is it a device name?
	jnc	so0			; yes
	jmp	dev_auto		; maybe its driver can be loaded
	DEFLBL	sfb_nodev,near		; (see set_fault)
	call	chk_volume		; is it a volume name (eg, "C:")?
	jc	so9b			; yes, but it can't be opened
	jz	so1a			; yes
	call	chk_filename		; is it a disk filename?
	jc	so9b			; no (AX = error code)
	ASSUME	DS:NOTHING		; DS:SI -> DIRENT
	test	[si].DIR_ATTR,DIRATTR_SUBDIR OR DIRATTR_VOLUME
	jnz	so9a			; it's not a file (eg, a subdirectory)
;
; A read-only file can't be opened for writing, unless we're opening the file
; that sfb_create just created (or truncated).
;
	test	[si].DIR_ATTR,DIRATTR_RDONLY
	jz	so0r			; the file isn't read-only
	test	bl,MODE_CREATE		; was it just created?
	jnz	so0r			; yes
	test	bl,MODE_ACC_WO OR MODE_ACC_RW
	jnz	so9r			; it's being opened for writing
so0r:	call	sfb_chkopen		; can the file be opened in this mode?
	jnc	so1a			; yes
	jmp	short so9b		; no (AX = error code)
so9r:	mov	ax,ERR_ACCDENIED
	jmp	short so9b
so9a:	mov	ax,ERR_NOFILE
	DEFLBL	sfb_fail,near		; (see dev_auto)
so9b:	stc
	jmp	so9
;
; If the name is CON, AUX, or PRN, then share the session's SFB for that
; device (see chk_devname), which may be any device (eg, COM1 for CON).
;
; A session's CON by number (eg, "@2") is for output only, so that another
; session can't read its console's input.
;
	DEFLBL	sfb_dev,near		; (see dev_auto)
so0:	jcxz	so0b			; not one of the session's devices
	inc	cx			; does the session have the device?
	jz	so9a			; no
	dec	cx
	mov	ds,cs:[dos_data]	; (so9 restores DS)
	ASSUME	DS:DOS
	mov	di,[scb_active]
	cmp	[di].SCB_FILENAME+1,'@'
	jne	so0a			; not a session's CON by number
	test	bl,MODE_ACC_WO OR MODE_ACC_RW
	jz	so9r			; it's being opened for reading only
so0a:	xchg	bx,cx			; BX -> session's SFB
	inc	[bx].SFB_REFS		; add a reference
	mov	dx,[bx].SFB_CONTEXT	; DX = context (and carry is clear)
	jmp	so9
	ASSUME	DS:NOTHING

so0b:	call	chk_devopen		; can it be opened in this mode?
	jc	so9b			; no (AX = error code)
	cmp	ah,10h			; FCB?
	jne	so1			; no
	mov	si,cs:[scb_active]
	lea	si,[si].SCB_FILENAME + 1
	mov	ds,cs:[dos_data]	; DS:SI -> name (see chk_devname)

so1:	mov	ax,DDC_OPEN SHL 8	; ES:DI -> driver
	sub	dx,dx			; no initial context
	call	dev_request		; issue the DDC_OPEN request
	jc	so9b			; failed (AX = the driver's error code)
	mov	al,-1			; no drive # for devices

so1a:	push	cx			; save DIRENT # (if any)
	push	ds			;
	push	si			; save DIRENT at DS:SI (if any)
;
; Although the primary goal here is to find a free SFB, a matching SFB
; will suffice if it's for a context-less device (ie, not a file).
;
so2:	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	ah,bl			; save mode in AH
	mov	cx,es			; CX:DI is driver, DX is context
	mov	si,[sfb_table]._OFF
	sub	bx,bx			; use BX to remember a free SFB
so3:	test	al,al			; is this a file (ie, a drive #)?
	jge	so4			; yes, files never share SFBs
	test	[si].SFB_FLAGS,SFBF_ALIAS ; FCB aliases are never shared
	jnz	so4
	test	dx,dx			; any context?
	jnz	so4			; yes, check next SFB
	cmp	[si].SFB_DEVICE._SEG,cx
	jne	so4			; check next SFB
	cmp	[si].SFB_DEVICE._OFF,di
	jne	so4			; check next SFB
	cmp	[si].SFB_CONTEXT,dx	; context-less device?
	jne	so4			; no
	pop	ax			; yes, this SFB will suffice, so throw
	pop	ax			; away any DIRENT on the stack
	pop	ax			; and any DIRENT #
	mov	bx,si			; return matching SFB
	inc	[bx].SFB_REFS
	jmp	so9
so4:	test	bx,bx			; are we still looking for a free SFB?
	jnz	so5			; no
	cmp	[si].SFB_REFS,bl	; is this one free?
	jne	so5			; no
	mov	bx,si			; yes, remember it
so5:	add	si,size SFB
	cmp	si,[sfb_table]._SEG
	jb	so3			; keep checking

	pop	si
	pop	ds
	pop	cx			; CX = DIRENT # (if any)
	test	bx,bx			; was there a free SFB?
	JNEAR	z,so8			; no, tell the driver sorry
	push	di
	push	es
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	mov	es:[bx].SFB_DIRNUM,cx
	push	si
	mov	si,es:[scb_active]
	X32	<mov cx,es:[si].SCB_DIRCLN>
	X32	<mov es:[bx].SFB_DIRCLN,cx>
	pop	si
	mov	di,bx			; ES:DI -> SFB (a superset of DIRENT)
	test	al,al			; was a DIRENT provided?
	jl	so5a			; no
	mov	cx,size DIRENT SHR 1
	rep	movsw			; copy the DIRENT into the SFB
	jmp	short so5b
;
; There's no DIRENT for a device, so let's copy DDH.DDH_NAME to SFB_NAME
; and zero the rest of the DIRENT space in the SFB.
;
so5a:	pop	ds
	pop	si			; DS:SI -> DDH
	push	si
	push	ds
	add	si,DDH_NAME
	mov	cx,size DDH_NAME SHR 1
	rep	movsw
	push	ax
	xchg	ax,cx
	mov	cx,(size DIRENT - size DDH_NAME) SHR 1
	rep	stosw
	pop	ax

so5b:	push	es
	pop	ds
	ASSUME	DS:DOS
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	DBGINIT	STRUCT,[bx],SFB
	mov	cx,[bx].SFB_DEVICE._OFF	; SI:CX = DIR_PAD dword (see so8c)
	mov	si,[bx].SFB_DEVICE._SEG
	mov	[bx].SFB_DEVICE._OFF,di
	mov	[bx].SFB_DEVICE._SEG,es
	mov	[bx].SFB_CONTEXT,dx	; set DRIVE (AL) and MODE (AH) next
	mov	word ptr [bx].SFB_DRIVE,ax
	X32	<sub ax,ax>
	mov	[bx].SFB_REFS,1		; one handle reference initially
	mov	[bx].SFB_CURPOS.LW,ax	; zero the initial file position
	mov	[bx].SFB_CURPOS.HW,ax
	IFDEF	DOS32
	X32	<mov [bx].SFB_CLN,dx>	; (the DIRENT has only half of it)
	ENDIF
	X32	<mov [bx].SFB_CURCLN,dx>; initial position cluster
	X32	<mov [bx+SFB_HINTCLN],dx>; which is also the initial hint
	X32	<mov [bx+SFB_HINTIDX],ax>; (at cluster index 0)
	mov	word ptr [bx].SFB_FLAGS,ax ; zero FLAGS and WRERR
	cmp	[bx].SFB_DRIVE,al	; is it a device?
	jl	so9			; yes, return new SFB (carry clear)
	mov	ax,[bx].SFB_DIRNUM
	inc	ax			; is it a volume (see chk_volume)?
	jz	so8b			; yes
	jmp	short so8c		; no, it's a file

so8:	test	al,al			; did we issue DDC_OPEN?
	jge	so8a			; no
	mov	ax,DDC_CLOSE SHL 8	; ES:DI -> driver, DX = context
	call	dev_request		; issue the DDC_CLOSE request
so8a:	mov	ax,ERR_NOHANDLE
	stc				; return no SFB (and BX is zero)
	jmp	short so9
;
; A volume's SFB is marked with DIRATTR_VOLUME, and its size is the size of
; the entire volume (whose origin, in BDOS32, is sector 0; see hdl_ioctl).
;
so8b:	mov	[bx].SFB_ATTR,DIRATTR_VOLUME
	IFDEF	DOS32
	X32I	<mov [bx].SFB_CLN.LW,0>,0
	ENDIF
	call	vol_init		; (chk_volume checked its BPB)
	clc				; return new SFB
	jmp	short so9
;
; A file on a volume without a FAT has its position on the volume in the 1st
; dword of its DIRENT's DIR_PAD (see DDC_FINDENT), which fsd_open keeps in the
; hint fields that only FAT volumes use (see sfb_read), after asking a driver
; that can change the volume to open the file.
;
so8c:	jmp	fsd_open		; (SI:CX = DIR_PAD dword; carry clear)
	DEFLBL	sfb_opret,near		; (see set_fault)

so9:	pop	es
	pop	ds
	pop	si
	ASSUME	DS:NOTHING,ES:NOTHING
	UNLOCK_SCB_RET
ENDPROC	sfb_open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_volume
;
; Check for a volume name (ie, a drive letter and colon only, eg, "C:"),
; which opens the entire volume, so that its sectors can be read (or written)
; at offsets of LBA * BPB_SECBYTES.  Like any file, a volume can be opened by
; any number of readers (if no one has any file on the volume open for
; writing), or by a single writer (if no one has any file on it open at all).
;
; A volume whose media is unknown (eg, an unformatted diskette) can still be
; opened (eg, by FORMAT), so the media check is done with hard errors treated
; as FAIL (as if a handler were already active), and only an invalid drive
; is an error; the volume's size is then zero (see vol_size) until the driver
; is given valid parameters (eg, with IOCTL_SETPARMS).
;
; Inputs:
;	BL = mode (see MODE_*)
;	DS:SI -> name
;
; Outputs:
;	If not a volume name, carry clear, ZF clear (inputs preserved)
;	If a volume name that can be opened, carry clear, ZF set, and:
;		AL = drive #
;		CX = -1 (in lieu of a DIRENT #)
;		DS:SI -> BPB (in lieu of a DIRENT)
;		ES:DI -> driver header (DDH)
;		DX = context (zero)
;	Otherwise, carry set, AX = error code
;
; Modifies:
;	AX, CX, DX, SI, DI, DS, ES (only if a volume name)
;
; Called by:
;	sfb_open
;
DEFPROC	chk_volume,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	cmp	word ptr [si+1],':'	; ':' followed by a null?
	je	cv1			; yes
	or	sp,sp			; no (carry clear, ZF clear)
	ret
cv1:	mov	dl,[si]
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	and	dl,NOT 20h		; DL = upper-case drive letter
	sub	dl,'A'			; DL = drive #
	inc	[err_active]		; treat hard errors as FAIL
	call	get_bpb			; DI -> BPB
	dec	[err_active]
	jnc	cv1a
	cmp	ax,ERR_BADDRIVE		; is there a drive?
	stc
	je	cv9			; no
	jmp	short cv2
cv1a:	cmp	[di].BPB_FATS,0		; does the volume have a FAT?
	mov	ax,ERR_ACCDENIED
	stc
	je	cv9			; no, so it can't be opened
cv2:	mov	al,dl			; AL = drive #
	mov	cx,-1
	call	sfb_chkopen		; can the volume be opened in this mode?
	jc	cv9			; no
	call	flush_buffers		; write any modified buffers first
	jc	cv9
	mov	si,di			; DS:SI -> BPB
	les	di,[di].BPB_DEVICE	; ES:DI -> driver
	X32	<sub dx,dx>		; DX = 0 (carry clear, ZF set)
cv9:	ret
	ASSUME	DS:NOTHING
ENDPROC	chk_volume

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_volopen
;
; The same as sfb_chkopen, except that it checks only whether the volume is
; open (eg, before a directory is modified), and that a volume without a FAT
; (which can't be modified here; see chk_fsd) fails.
;
; Inputs:
;	AL = drive #
;
; Outputs:
;	On success, carry clear
;	On failure, AX = ERR_SHARE (or ERR_ACCDENIED), carry set
;
; Modifies:
;	AX
;
; Called by:
;	chk_dirname, dsk_attr, dsk_rename, sfb_create
;
DEFPROC	chk_volopen,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	call	chk_fsd			; does the volume have a FAT?
	jc	cvo9			; no, so it can't be modified
	push	bx
	push	cx
	mov	bl,MODE_ACC_RW
	mov	cx,-2			; (matches only a volume SFB)
	call	sfb_chkopen
	pop	cx
	pop	bx
cvo9:	ret
ENDPROC	chk_volopen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_fsd
;
; Checks whether a drive's volume has a FAT; a volume without one (eg, a
; CD-ROM, whose driver supplies its DIRENTs; see DDC_FINDENT) can't be
; modified here, though its driver may change it (see fsd.asm).  The drive's
; BPB must be current (eg, from get_bpb).
;
; Inputs:
;	AL = drive #
;
; Outputs:
;	If the volume has a FAT, carry clear (AX preserved)
;	Otherwise, carry set, AX = ERR_ACCDENIED
;
; Modifies:
;	AX
;
; Called by:
;	chk_dirent, chk_volopen
;
DEFPROC	chk_fsd,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	ax
	push	bx
	mov	ah,size BPBEX
	mul	ah
	xchg	bx,ax
	add	bx,[bpb_table]._OFF	; BX -> BPB
	cmp	cs:[bx].BPB_FATS,0	; does the volume have a FAT?
	pop	bx
	pop	ax
	jne	cfs9			; yes (and carry is clear)
	mov	ax,ERR_ACCDENIED
	stc
cfs9:	ret
ENDPROC	chk_fsd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_chkopen
;
; Check whether a file is already open, and if so, whether it can be opened
; again with the specified mode.  Any number of SFBs may have a file open for
; reading, but an SFB with write access must be the only SFB for that file.
; A volume (see chk_volume) counts as every file on the volume, except that it
; can be opened for reading while files on it are open for writing (it just
; may not show their changes until they're closed).
;
; Inputs:
;	AL = drive #
;	BL = mode (see MODE_*)
;	CX = DIRENT # (-1 for the volume itself, -2 for only a volume SFB)
;	SCB_DIRCLN = directory (1st cluster) of DIRENT
;
; Outputs:
;	On success, carry clear
;	On failure, AX = ERR_SHARE, carry set
;
; Modifies:
;	AX
;
; Called by:
;	chk_dirent, chk_volopen, chk_volume, dsk_rename, fsd_rename, sfb_open,
;	write_fcb
;
DEFPROC	sfb_chkopen,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push dx>
	push	si
	mov	si,cs:[scb_active]
	X32	<mov dx,cs:[si].SCB_DIRCLN>	; DX = directory of DIRENT
	mov	si,cs:[sfb_table]._OFF
sco1:	cmp	cs:[si].SFB_REFS,0	; is this SFB open?
	je	sco2			; no
	cmp	cs:[si].SFB_DRIVE,al	; (devices never match, since -1)
	jne	sco2
	test	cs:[si].SFB_ATTR,DIRATTR_VOLUME
	jnz	sco1a			; the volume is open, so we match
	cmp	cx,-1			; are we opening the volume?
	je	sco1b			; yes (every file matches a writer)
	cmp	cs:[si].SFB_DIRNUM,cx
	jne	sco2
	X32	<cmp cs:[si].SFB_DIRCLN,dx>
	jne	sco2			; not the same file
sco1a:	test	cs:[si].SFB_MODE,MODE_ACC_WO OR MODE_ACC_RW
	jnz	sco8			; the file is open for writing
sco1b:	test	bl,MODE_ACC_WO OR MODE_ACC_RW
	jnz	sco8			; we want write access, so deny it
sco2:	add	si,size SFB
	cmp	si,cs:[sfb_table]._SEG
	jb	sco1			; keep checking (carry clear when done)
	jmp	short sco9
sco8:	mov	ax,ERR_SHARE
	stc
sco9:	pop	si
	X32	<pop dx>
	ret
ENDPROC	sfb_chkopen
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_devopen
;
; Devices can be opened any number of times, unless an open requests
; MODE_DENY_RW, which succeeds only if the device isn't already open, and
; makes every other open fail until that handle is closed.
;
; Inputs:
;	BL = mode (see MODE_*)
;	ES:DI -> driver
;
; Outputs:
;	On success, carry clear
;	On failure, AX = ERR_SHARE, carry set
;
; Modifies:
;	AX
;
; Called by:
;	sfb_open
;
DEFPROC	chk_devopen,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	si
	push	ax
	mov	si,cs:[sfb_table]._OFF
cdo1:	cmp	cs:[si].SFB_REFS,0	; is this SFB open?
	je	cdo2			; no
	cmp	cs:[si].SFB_DEVICE._OFF,di
	jne	cdo2
	mov	ax,es
	cmp	cs:[si].SFB_DEVICE._SEG,ax
	jne	cdo2			; not the same device
	mov	ah,bl
	mov	al,cs:[si].SFB_MODE
	and	ax,(MODE_DENY_RD OR MODE_DENY_NONE) * 101h ; sharing modes
	cmp	ah,MODE_DENY_RW		; do we want exclusive access?
	je	cdo8			; yes, so deny it
	cmp	al,MODE_DENY_RW		; does someone else have it?
	je	cdo8			; yes
cdo2:	add	si,size SFB
	cmp	si,cs:[sfb_table]._SEG
	jb	cdo1			; keep checking (carry clear when done)
	pop	ax
	jmp	short cdo9
cdo8:	pop	ax
	mov	ax,ERR_SHARE
	stc
cdo9:	pop	si
	ret
ENDPROC	chk_devopen


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_read
;
; Reads from an SFB's device or file.
;
; Inputs:
;	AL = I/O mode
;	BX -> SFB
;	CX = byte count
;	ES:DX -> data buffer
;
; Outputs:
;	On success, carry clear, AX = bytes read
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	aux_read, dos_error, fsd_read (via sfb_rdret), hdl_read, read_char,
;	read_fcb, scb_endio
;
DEFPROC	sfb_read,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	ah,[bx].SFB_DRIVE
	test	ah,ah
	jge	sr0
	jmp	sr8			; character device

sr0:	LOCK_SCB
	mov	word ptr [bp].TMP_AX,0	; use TMP_AX to accumulate bytes read
	mov	[bp].TMP_ES,es
	mov	[bp].TMP_DX,dx
	mov	dl,ah			; DL = drive #
	mov	ax,ERR_ACCDENIED
	test	[bx].SFB_MODE,MODE_ACC_WO ; file or volume opened write-only?
	jnz	sr0e			; yes, reject before reading or advancing CURPOS
	call	get_bpb			; DI -> BPB if no error
	jnc	sr0a
sr0e:	stc
	jmp	short sr6

sr0a:	test	[bx].SFB_ATTR,DIRATTR_VOLUME
	jz	sr0b			; not a volume
	mov	ah,DDC_READ
	call	vol_io
	jmp	short sr6
sr0b:	call	lim_count		; limit CX to the current file size
;
; The driver of a volume without a FAT reads the file itself (see fsd_read).
;
	cmp	[di].BPB_FATS,0		; does the volume have a FAT?
	jne	sr1			; yes
	jmp	fsd_read		; no (see fsd.asm)
	DEFLBL	sfb_rdfat,near		; (see set_fault)
;
; Next, convert CURPOS into cluster # and cluster offset.  That's simplified
; if there's a valid CURCLN (which must be in sync with CURPOS if present);
; otherwise, we'll have to walk the cluster chain to find the correct cluster #.
;
sr1:	test	cx,cx			; anything to read (and carry clear)?
	jnz	sr1b			; yes
	jmp	short sr5		; no (eg, an empty file)
sr1b:	X32	<mov dx,[bx].SFB_CURCLN>
	X32	<test dx,dx>
	jnz	sr1a
	call	find_cln		; find cluster # for CURPOS
	jc	sr0e			; return the lookup error before using DX
	X32	<mov [bx].SFB_CURCLN,dx>

sr1a:	push	cx			; save byte count
	mov	ah,DDC_READ
	call	clns_request		; DX = bytes read (assuming no error)
	pop	cx			; restore byte count
	jc	sr6
;
; Time for some bookkeeping: adjust the SFB's CURPOS by DX.
;
	add	[bx].SFB_CURPOS.LW,dx
	adc	[bx].SFB_CURPOS.HW,0
	add	[bp].TMP_AX,dx		; update accumulation of bytes read
	add	[bp].TMP_DX,dx		; update data buffer offset
	ASSERT	NC
;
; We're now obliged to determine whether or not we've exhausted the current
; cluster, because if we have, then we MUST zero SFB_CURCLN.
;
	call	advance_cln
	jc	sr6
	sub	cx,dx			; have we exhausted the read count yet?
	jbe	sr5
	jmp	sr1a			; no, keep reading clusters

sr5:	ASSERT	NC
	mov	ax,[bp].TMP_AX

	DEFLBL	sfb_rdret,near		; (see fsd_read)
sr6:	UNLOCK_SCB_RET
sr7:	jmp	msc_sigctrlc

sr8:	push	ds
	push	es

	mov	ah,DDC_READ
	push	es
	mov	si,dx
	les	di,[bx].SFB_DEVICE
	mov	dx,[bx].SFB_CONTEXT
	pop	ds
	ASSUME	DS:NOTHING		; DS:SI -> data buffer (from ES:DX)
	mov	bl,al			; BL = I/O mode
	call	dev_request		; issue the DDC_READ request
	sbb	cx,cx			; CX = -1 if the read failed
;
; If a CTRLC is pending (eg, from a COM driver serving as the console, which
; buffers CTRLC and also delivers it as a HOTKEY), then signal it now, whether
; the read failed because the HOTKEY interrupted its wait, or succeeded anyway
; (eg, the driver satisfied the read with that CTRLC), so that the caller
; (eg, read_line) never sees the CTRLC as data.  We use msc_sigctrlc rather
; than msc_readctrlc, because the latter may try to read CTRLC from STDIN, and
; if that read also failed, we would end up back here.
;
	ASSERT	IO_RAW,EQ,0
	test	bl,bl			; IO_RAW (or IO_DIRECT) request?
	jle	sr8b			; yes
	mov	bx,cs:[scb_active]
	cmp	cs:[bx].SCB_CTRLC_ACT,0	; CTRLC pending?
	jne	sr7			; yes (does not return)
	jcxz	sr8c			; the read succeeded
sr8b:	shr	cx,1			; carry set if the read failed
	jmp	short sr8a
;
; If the driver is a STDIN device, then we also check the returned data for
; CTRLC and signal it appropriately.
;
sr8c:	test	ax,ax			; any bytes returned?
	jz	sr8a			; no
	test	es:[di].DDH_ATTR,DDATTR_STDIN
	jz	sr8a
	cmp	byte ptr [si],CHR_CTRLC
	je	sr7
	clc

sr8a:	pop	es
	pop	ds
	ASSUME	DS:DOS

	ret
ENDPROC	sfb_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vol_io
;
; Read or write the sectors of a volume (see chk_volume) at CURPOS.
;
; Inputs:
;	AH = DDC_READ or DDC_WRITE
;	BX -> SFB
;	CX = byte count
;	DI -> BPB
;	TMP_ES:TMP_DX -> data buffer
;
; Outputs:
;	On success, carry clear, AX = bytes transferred
;	On failure, carry set, AX = error code
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	sfb_read, write_file
;
DEFPROC	vol_io,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	ax
	call	vol_size		; (the BPB may have changed; eg, FORMAT)
	call	lim_count		; limit CX to the volume size
	pop	si			; SI = request (in high byte)
	sub	ax,ax			; AX = 0 (and carry clear)
	jcxz	vi9			; nothing to transfer
	IFDEF	DOS32
	X32	<mov ax,[bx].SFB_CURPOS.LW>
	mov	dx,ax
	and	dx,511			; DX = offset
	db	66h,0C1h,0E8h,9		; SHR EAX,9
	X32	<add ax,[bx].SFB_CLN.LW>; EAX = LBA (from the origin)
	ELSE
	mov	ax,word ptr [bx].SFB_CURPOS+1
	mov	dl,byte ptr [bx].SFB_CURPOS+3
	mov	dh,0
	shr	dx,1
	rcr	ax,1
	mov	[bp].TMP_CX,dx		; TMP_CX:AX = LBA (CURPOS / 512)
	mov	dx,[bx].SFB_CURPOS.LW
	and	dx,511			; DX = offset
	ENDIF
	X32	<push bx>
	X32	<xchg bx,ax>		; BX = LBA
	xchg	ax,si			; AH = request
	mov	al,DDC_READ OR 80h	; AL = 80h for a volume (see
	call	file_request		; file_request)
	X32	<pop bx>
	jc	vi9
	add	[bx].SFB_CURPOS.LW,cx
	adc	[bx].SFB_CURPOS.HW,0
	xchg	ax,cx			; AX = bytes transferred
vi9:	ret
ENDPROC	vol_io

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; vol_size
;
; Sets the size of a volume's SFB from its BPB; the size is zero if the
; media is unknown (BPB_SECBYTES is zero).  BDOS32 uses the BPB's original
; fields, since IOCTL_SETPARMS doesn't set the 32-bit ones (see set_bpb32),
; and only the first 4GB from the volume's origin (see hdl_ioctl) can be read
; (or written).  vol_init, which finds the volume's BPB, falls into it.
;
; Inputs:
;	BX -> SFB
;	DI -> BPB (vol_size only)
;
; Outputs:
;	SFB_SIZE set
;
; Modifies:
;	AX, DX (and DI, for vol_init)
;
; Called by:
;	hdl_ioctl (via vol_init), sfb_open (via vol_init), vol_io
;
DEFPROC	vol_init,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	al,[bx].SFB_DRIVE
	mov	ah,size BPBEX
	mul	ah
	add	ax,[bpb_table]._OFF
	xchg	di,ax			; DI -> BPB
	DEFLBL	vol_size,near
	IFDEF	DOS32
	X32	<sub ax,ax>
	X32	<sub dx,dx>
	mov	ax,[di].BPB_DISKSECS16
	test	ax,ax
	jnz	vs1
	X32	<mov ax,[di].BPB_LARGESECS.LW>
vs1:	X32	<sub ax,[bx].SFB_CLN.LW>; subtract the origin
	jnb	vs1a
	X32	<sub ax,ax>		; (it's beyond the end)
vs1a:	mov	dx,[di].BPB_SECBYTES
	X32	<mul dx>
	jnc	vs2
	X32I	<mov ax,-512>,-1	; it's 4GB or more
vs2:	X32	<mov [bx].SFB_SIZE.LW,ax>
	ELSE
	mov	ax,[di].BPB_DISKSECS
	sub	dx,dx
	test	ax,ax			; more than 65535 sectors?
	jnz	vs1			; no
	mov	ax,[di].BPB_LARGESECS.HW
	mul	[di].BPB_SECBYTES
	xchg	dx,ax			; DX = upper half of the size
	mov	ax,[di].BPB_LARGESECS.LW
vs1:	push	dx
	mul	[di].BPB_SECBYTES
	pop	[bx].SFB_SIZE.HW
	add	dx,[bx].SFB_SIZE.HW
	mov	[bx].SFB_SIZE.LW,ax
	mov	[bx].SFB_SIZE.HW,dx
	ENDIF
	ret
ENDPROC	vol_init

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lim_count
;
; Limits the byte count in CX to the bytes between CURPOS and SIZE.
;
; Inputs:
;	BX -> SFB
;	CX = byte count
;
; Outputs:
;	CX = byte count (limited)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	sfb_read, vol_io
;
DEFPROC	lim_count,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	ax,[bx].SFB_SIZE.LW
	mov	dx,[bx].SFB_SIZE.HW
	sub	ax,[bx].SFB_CURPOS.LW
	sbb	dx,[bx].SFB_CURPOS.HW
	jnb	lc1
	sub	ax,ax			; no data available
	cwd
lc1:	test	dx,dx			; lots of data ahead?
	jnz	lc9			; yes
	cmp	cx,ax
	jbe	lc9
	mov	cx,ax			; CX reduced
lc9:	ret
ENDPROC	lim_count

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_seek
;
; Moves an SFB's file position.
;
; Inputs:
;	AL = SEEK method (ie, SEEK_BEG, SEEK_CUR, or SEEK_END)
;	BX -> SFB
;	CX:DX = distance, in bytes
;
; Outputs:
;	On success, carry clear, new position in CX:DX
;
; Modifies:
;	AX, CX, DX (although technically SEEK_BEG doesn't change CX:DX)
;
; Called by:
;	fcb_sread, hdl_seek
;
DEFPROC	sfb_seek,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	si
	sub	si,si
	IFDEF	DOS32			; invalidate SFB_CURCLN
	X32I	<mov [bx].SFB_CURCLN,0>,0
	ELSE
	mov	[bx].SFB_CURCLN,si
	ENDIF
;
; Check the method against the middle value (SEEK_CUR).  It's presumed to
; be SEEK_BEG if less than and SEEK_END if greater than.  Unlike PC DOS, we
; don't return an error if the method isn't EXACTLY one of those values.
;
	cmp	al,SEEK_CUR
	mov	ax,si			; SI:AX = offset for SEEK_BEG
	jl	ss7
	mov	ax,[bx].SFB_CURPOS.LW
	mov	si,[bx].SFB_CURPOS.HW	; SI:AX = offset for SEEK_CUR
	je	ss7
	mov	ax,[bx].SFB_SIZE.LW
	mov	si,[bx].SFB_SIZE.HW	; SI:AX = offset for SEEK_END
ss7:	add	dx,ax
	adc	cx,si
	mov	[bx].SFB_CURPOS.LW,dx
	mov	[bx].SFB_CURPOS.HW,cx
;
; Carry from the addition is NOT an error, since negative offsets (eg, -1:-6
; for 6 bytes before the end) always produce one, so make sure it's clear.
;
	pop	si
	clc
	ret
ENDPROC	sfb_seek

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_write
;
; Writes to an SFB's device or file.
;
; Inputs:
;	AL = I/O mode
;	BX -> SFB
;	CX = byte count
;	DS:SI -> data buffer
;
; Outputs:
;	On success, carry clear, AX = bytes written
;	On failure, AX = error code, carry set
;
; Modifies:
;	AX, BX, DX, DI, ES
;
; Called by:
;	err_print, hdl_write, prn_write, scb_endio, utl_printf, write_fcb,
;	write_handle
;
DEFPROC	sfb_write,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	cmp	cs:[bx].SFB_DRIVE,0
	jl	sw7
	jmp	write_file		; block devices (ie, files) are handled here

sw7:	mov	ah,DDC_WRITE
	les	di,cs:[bx].SFB_DEVICE
	mov	dx,cs:[bx].SFB_CONTEXT
	call	sfb_lock		; wait for other sessions' writes
	push	bx			; (for sfb_unlock)
;
; If the driver is a character device (eg, STDOUT or a pipe), and the I/O
; request was not "raw", then we need to check for a CTRLC signal.  Checking
; only STDOUT devices isn't enough, because a program writing to a pipe (eg,
; the first command in "DIR | SORT") would never notice a CTRLC.
;
	test	es:[di].DDH_ATTR,DDATTR_CHAR
	jz	sw7a
	ASSERT	IO_RAW,EQ,0
	test	al,al			; IO_RAW (or IO_DIRECT) request?
	jle	sw7a			; yes
	mov	bx,cs:[scb_active]
	ASSERT	STRUCT,cs:[bx],SCB
	cmp	cs:[bx].SCB_CTRLC_ACT,0
	jne	sw7b
	call	dev_request		; issue the DDC_WRITE request
	jnc	sw7d
;
; If the write failed because its wait was interrupted by a CTRLC (eg, MORE
; writing to a full COM console), then signal it now (as sfb_read does);
; otherwise, a program that ends on the error (eg, MORE) leaves the CTRLC
; pending in its SCB, where it stops the next program in that session.
;
	cmp	cs:[bx].SCB_CTRLC_ACT,0	; CTRLC pending (BX -> SCB)?
	stc				; (carry set for the write error)
	je	sw7d			; no
sw7b:	pop	si			; SI -> SFB
	mov	ds,cs:[dos_data]
	mov	[si].SFB_WRITER,0	; (see sfb_unlock)
	jmp	msc_readctrlc
sw7a:	call	dev_request		; issue the DDC_WRITE request
sw7d:	pop	bx
	jmp	short sfb_unlock
ENDPROC	sfb_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_lock
;
; Each write to a device (eg, a console that several sessions share) is
; whole, as long as it's one write request: sfb_lock waits (yielding) until no
; other session is writing to the SFB (see SFB_WRITER), and then makes it this
; session's, until its sfb_unlock entry.  A writer that has left DOS (eg, one
; that a fault ended mid-write) no longer counts, and a pending CTRLC or ABORT
; (which the write then acts on) ends the wait, as it does in scb_wait.
;
; Inputs:
;	BX -> SFB
;
; Outputs:
;	None (sfb_unlock leaves the flags unchanged)
;
; Modifies:
;	None
;
; Called by:
;	sfb_write (also via sfb_unlock)
;
DEFPROC	sfb_lock,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	ax
	push	si
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
sl1:	mov	si,[scb_active]
	cli
	mov	ax,[bx].SFB_WRITER
	test	ax,ax			; is a session writing to it?
	jz	sl8			; no
	cmp	ax,si			; is it this session?
	je	sl8			; yes (eg, a fault ended its write)
	xchg	ax,si
	cmp	[si].SCB_INDOS,0	; is the writer still in DOS?
	xchg	ax,si
	je	sl8			; no
	sti
	test	[si].SCB_STATUS,SCSTAT_ABORT
	jnz	sl8			; an ABORT or CTRLC ends the wait
	cmp	[si].SCB_CTRLC_ACT,0
	jne	sl8
	DOSUTIL	YIELD			; let the writer finish
	jmp	sl1
sl8:	mov	[bx].SFB_WRITER,si
	sti
	pop	ds
	ASSUME	DS:NOTHING
	pop	si
	pop	ax
	ret
	DEFLBL	sfb_unlock,near
	push	ds
	mov	ds,cs:[dos_data]
	mov	[bx].SFB_WRITER,0
	pop	ds
	ret
ENDPROC	sfb_lock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_close
;
; Decrement the handle reference count, and if zero, close the device
; (if it's a device handle) or file (see sfb_commit and fsd_close), mark the
; SFB unused, and mark any PFH as unused.
;
; Inputs:
;	BX -> SFB
;	SI = PFH, -1 if none
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, AX = error code (eg, if a modified file's
;	DIRENT could not be updated, or write_handle recorded an error; the
;	SFB is closed regardless)
;
; Modifies:
;	AX, DX, DI, ES
;
; Called by:
;	fcb_close, fcb_open, fsd_close (via sfb_clfat, via sfb_clret),
;	psp_close, sfh_close
;
DEFPROC	sfb_close,DOS
	LOCK_SCB
	sub	dx,dx			; DX = error code (zero if none)
	dec	[bx].SFB_REFS
	jnz	sc8
	test	[bx].SFB_FLAGS,SFBF_ALIAS ; is this an FCB alias?
	jz	sc0			; no
	push	bx
	mov	bl,[bx].SFB_ALIAS	; yes, release its underlying SFB ref
	call	sfh_close
	pop	bx
	jmp	short sc5
sc0:	mov	al,[bx].SFB_DRIVE	; did we issue a DDC_OPEN?
	test	al,al			; for this SFB?
	jge	sc6			; no
	les	di,[bx].SFB_DEVICE	; ES:DI -> driver
	mov	dx,[bx].SFB_CONTEXT	; DX = context
	mov	ax,DDC_CLOSE SHL 8	;
	call	dev_request		; issue the DDC_CLOSE request
sc5:	sub	dx,dx
	jmp	short sc7
sc6:	jmp	fsd_close		; (AL = drive #, DX = 0)
	DEFLBL	sfb_clfat,near		; (see set_fault)
	test	[bx].SFB_FLAGS,SFBF_DIRTY
	jz	sc6c			; file was not modified
	and	[bx].SFB_FLAGS,NOT SFBF_DIRTY
	test	[bx].SFB_ATTR,DIRATTR_VOLUME
	jz	sc6a			; not a volume
	xchg	dx,ax			; DL = drive #
	call	new_bpb			; rebuild the volume's BPB
	jmp	short sc6b
sc6a:	call	sfb_commit		; update the file's DIRENT
	DEFLBL	sfb_clret,near		; (see fsd_close)
sc6b:	jnc	sc6c
	mov	[bx].SFB_WRERR,al
	mov	al,[bx].SFB_DRIVE
	call	drop_buffers		; discard what we couldn't write
sc6c:	mov	dl,[bx].SFB_WRERR	; DX = error code (zero if none)
	mov	dh,0
sc7:	sub	ax,ax
	mov	[bx].SFB_DEVICE._OFF,ax
	mov	[bx].SFB_DEVICE._SEG,ax	; mark SFB as unused
	call	cs:[sfb_hook]		; (see r3_sfbfree)
sc8:	test	si,si			; valid PFH?
	jl	sc9			; no
	call	get_psp			; if we're called by sysinit
	jz	sc9			; there may be no valid PSP yet
	push	ds
	mov	ds,ax
	ASSUME	DS:NOTHING
	mov	ds:[PSP_PFT][si],SFH_NONE
	pop	ds
	ASSUME	DS:DOS
sc9:	xchg	ax,dx			; AX = error code (zero if none)
	cmp	ax,1			; any error?
	cmc				; carry is set if so
	UNLOCK_SCB_RET
ENDPROC	sfb_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_get
;
; Returns the SFB for a handle (PFH).  Its sfb_from_sfh entry returns the SFB
; for an SFH in BL instead, and its sfb_nohook entry is just a RET (the default
; sfb_hook).
;
; Inputs:
;	BX = handle (PFH)
;
; Outputs:
;	On success, BX -> SFB, carry clear
;	On failure, AX = ERR_BADHANDLE, carry set
;
; Modifies:
;	AX, BX
;
; Called by:
;	aux_read, chk_devname (via sfb_from_sfh), dos_error (via sfb_from_sfh),
;	end_io (via sfb_from_sfh), err_print (via sfb_from_sfh), flush_console
;	(via sfb_from_sfh), hdl_dup, hdl_ioctl, hdl_read (also via
;	sfb_from_sfh), hdl_seek, hdl_time, hdl_write, pfh_close, prn_write,
;	read_char, sfb_hook (its default is sfb_nohook), sfh_add_ref (via
;	sfb_from_sfh), sfh_close (via sfb_from_sfh), sfh_context (via
;	sfb_from_sfh), stdin_req, utl_printf (via sfb_from_sfh), write_handle
;
DEFPROC	sfb_get,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	call	get_psp			; if there's no PSP yet
	jz	sg1			; then BX must an SFH, not a PFH
	cmp	bx,size PSP_PFT		; is the full PFH within PFT bounds?
	jae	sg8			; no
	push	ds
	mov	ds,ax
	mov	bl,ds:[PSP_PFT][bx]	; BL = SFH
	pop	ds

	DEFLBL	sfb_from_sfh,near
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
sg1:	mov	al,size SFB		; convert SFH to SFB
	mul	bl
	add	ax,[sfb_table]._OFF
	cmp	ax,[sfb_table]._SEG	; is the SFB valid?
	xchg	bx,ax			; BX -> SFB
	jae	sg8
	cmp	cs:[bx].SFB_REFS,0	; is the SFB open?
	jne	sg9			; yes (carry clear)
sg8:	mov	ax,ERR_BADHANDLE
	stc
sg9:
	DEFLBL	sfb_nohook,near
	ret
ENDPROC	sfb_get

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfb_find_fcb
;
; Finds the open SFB for an FCB.
;
; Inputs:
;	CX:DX = address of FCB (CX from ldt_tag)
;
; Outputs:
;	On success, carry clear, BX -> SFB
;	On failure, carry set
;
; Modifies:
;	BX
;
; Called by:
;	get_fcb
;
DEFPROC	sfb_find_fcb,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	mov	bx,[sfb_table]._OFF
sff1:	cmp	[bx].SFB_REFS,0
	je	sff8
	test	[bx].SFB_FLAGS,SFBF_FCB
	jz	sff8
	cmp	[bx].SFB_FCB._OFF,dx
	jne	sff8
	cmp	[bx].SFB_FCB._SEG,cx
	je	sff9
sff8:	add	bx,size SFB
	cmp	bx,[sfb_table]._SEG
	jb	sff1
	stc
sff9:	ret
ENDPROC	sfb_find_fcb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pfh_alloc
;
; Finds a free entry in the current PSP's PFT.
;
; Inputs:
;	None
;
; Outputs:
;	On success, ES:DI -> PFT, carry clear (DI will be zero if no PSP)
;	On failure, AX = ERR_NOHANDLE, carry set
;
; Modifies:
;	AX, BX, CX, DI, ES
;
; Called by:
;	hdl_dup, hdl_open
;
DEFPROC	pfh_alloc,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	call	get_psp			; get the current PSP
	xchg	di,ax			; if we're called by sysinit
	jz	pa9			; there may be no valid PSP yet
	mov	es,di			; find a free handle entry
	mov	al,SFH_NONE		; AL = 0FFh (indicates unused entry)
	mov	cx,size PSP_PFT
	mov	di,offset PSP_PFT
	repne	scasb
	jne	pa8			; if no entry, return error w/carry set
	dec	di			; rewind to entry
	jmp	short pa9
pa8:	mov	ax,ERR_NOHANDLE
	stc
pa9:	ret
ENDPROC	pfh_alloc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pfh_set
;
; This returns a PFT # (aka PFH or Process File Handle) if pfh_alloc found
; a valid PSP; otherwise, it returns the SFB # (aka SFH or System File Handle).
;
; Inputs:
;	BX -> SFB
;	ES:DI -> PFT
;
; Outputs:
;	FT updated, AX = PFH or SFH (see above), carry clear
;
; Modifies:
;	AX, BX, CX, DI
;
; Called by:
;	hdl_open
;
DEFPROC	pfh_set,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	xchg	ax,bx			; AX = SFB address
	sub	ax,[sfb_table]._OFF
	mov	cl,size SFB
	div	cl			; AL = SFB # (from SFB address)
	ASSERT	Z,<test ah,ah>		; assert that the remainder is zero
	test	di,di			; did we find a free PFT entry?
	jz	ps9			; no
	stosb				; yes, store SFB # in the PFT entry
	sub	di,PSP_PFT + 1		; convert PFT entry into PFH
	xchg	ax,di			; AX = handle
ps9:	ret
ENDPROC	pfh_set

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pfh_close
;
; Close the process file handle in BX.
;
; Inputs:
;	BX = handle (PFH)
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, DX
;
; Called by:
;	hdl_close, psp_close
;
DEFPROC	pfh_close,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	bx
	push	si
	mov	si,bx			; SI = PFH
	call	sfb_get
	jmp	short close_sfb
ENDPROC	pfh_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfh_add_ref
;
; Adds AH references to the SFB for SFH AL.
;
; Inputs:
;	AL = SFH
;	AH = # refs
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	init_scb, psp_create
;
DEFPROC	sfh_add_ref,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	mov	bl,al
	push	ax
	call	sfb_from_sfh
	pop	ax
	jc	sha9
	push	ds
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	add	[bx].SFB_REFS,ah
	pop	ds
	ASSUME	DS:NOTHING
	ASSERT	NC
sha9:	pop	bx
	ret
ENDPROC	sfh_add_ref

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfh_close
;
; Close the system file handle in BX.
;
; Inputs:
;	BX = handle (SFH)
;
; Outputs:
;	On success, carry clear
;	On failure, carry set, REG_AX = error code
;
; Modifies:
;	AX, DX
;
; Called by:
;	pfh_close (via close_sfb), scb_endio, sfb_close
;
DEFPROC	sfh_close,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	bx
	push	si
	mov	si,-1			; no PFH
	call	sfb_from_sfh
	DEFLBL	close_sfb,near
	jc	shc9
	push	di
	push	es
	call	sfb_close		; BX -> SFB
	pop	es
	pop	di
shc9:	pop	si
	pop	bx
	ret
ENDPROC	sfh_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sfh_context
;
; Returns an SFB's context.
;
; Inputs:
;	AL = SFH
;
; Outputs:
;	AX = context (carry clear), zero if none (carry set)
;
; Modifies:
;	AX
;
; Called by:
;	init_scb
;
DEFPROC	sfh_context,DOS
	ASSUMES	<DS,DOS>,<ES,NOTHING>
	push	bx
	mov	bl,al
	call	sfb_from_sfh
	mov	ax,0
	jc	shx9
	mov	ax,[bx].SFB_CONTEXT
shx9:	pop	bx
	ret
ENDPROC	sfh_context

DOS	ends

	end
