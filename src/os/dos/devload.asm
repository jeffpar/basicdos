;
; BASIC-DOS Device Driver Loading On Demand
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc
	include	cpu.inc
	include	symapi.inc

DOS	segment word public 'CODE'

	EXTNEAR	<chk_devname,sfb_dev,sfb_fail,sfb_nodev>
	EXTWORD	<dos_data,scb_active>
	EXTBYTE	<def_drive,def_pathchar>
	EXTLONG	<dev_head>

;
; Opening a device name that no driver has (eg, "TCP:basicdos.com:80") loads
; the device's driver from the system drive's BD\SYS directory (eg, TCP.SYS),
; if there is one, and it stays loaded.  A machine with 64K or less doesn't
; keep this module, which follows fsd.asm (see basdos.lrf), and set_fault
; makes sfb_open's jump to it fall through instead.  sysinit's load_devices
; (in drvinit.asm, which loads the DEVICE= drivers) can't share this code,
; because sysinit puts its tables where this module was on such a machine.
;
	DEFBYTE	DEV_DIR,<"\BD\SYS\">
	DEFBYTE	dev_path,0,24		; eg, "C:\BD\SYS\TCP.SYS"

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dev_auto
;
; When sfb_open finds no device for a name whose first colon follows its 2nd
; character (eg, "TCP:", but not a drive), and the name before the colon has
; only letters and digits (as chk_devname's copy in SCB_FILENAME upper-cased
; it), we try to load its driver (see dev_load) and check the name again.
; The driver loads with no current PSP, so that its memory, and any handles
; that it opens, are the system's.
;
; Inputs:
;	Same as sfb_open (after chk_devname)
;
; Outputs:
;	Jumps to sfb_dev if the name is now a device (with chk_devname's
;	outputs), sfb_fail if its driver failed to load (AX = error code), or
;	otherwise sfb_nodev
;
; Modifies:
;	CX, DI, ES (if the name is a device), or AX (if a driver failed)
;
; Called by:
;	sfb_open
;
DEFPROC	dev_auto,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	push	ax
	mov	ds,cs:[dos_data]
	push	ds
	pop	es
	ASSUME	DS:DOS,ES:DOS
	mov	si,[scb_active]
	lea	si,[si].SCB_FILENAME + 1
	mov	bx,si			; BX -> name
	mov	cx,9
da1:	lodsb
	cmp	al,':'			; the end of the name?
	je	da2			; yes
	cmp	al,'0'			; a digit or letter?
	jb	da8			; no
	cmp	al,'Z'
	ja	da8			; no
	loop	da1
	jmp	short da8		; no colon after 8 characters
da2:	cmp	cl,7			; at least 2 characters (not a drive)?
	ja	da8			; no
	sub	cl,9
	neg	cl			; CX = length of name
	push	cx
	mov	di,offset dev_path
	mov	al,[def_drive]
	add	al,'A'
	mov	ah,':'
	stosw
	mov	si,offset DEV_DIR
	mov	cl,offset dev_path - offset DEV_DIR
	mov	dl,[def_pathchar]
da3:	lodsb
	cmp	al,'\'
	jne	da4
	mov	al,dl			; (the system's path character)
da4:	stosb
	loop	da3
	pop	cx
	mov	si,bx
	rep	movsb
	mov	ax,'S.'
	stosw
	mov	ax,'SY'
	stosw
	mov	[di],ch			; (eg, "C:\BD\SYS\TCP.SYS")
	mov	dx,offset dev_path
	mov	bx,[scb_active]
	sub	ax,ax
	xchg	ax,[bx].SCB_PSP		; no PSP while the driver loads
	push	ax
	call	dev_load
	mov	bx,[scb_active]
	pop	[bx].SCB_PSP
	jc	da6
	cmp	ax,ax			; ZF set: check the name again
	jmp	short da9
da6:	cmp	ax,ERR_NOFILE		; no driver file?
	je	da9			; right (ZF set, carry clear)
	cmp	ax,ERR_NOPATH
	je	da9
	pop	bx			; the error replaces the saved AX
	push	ax
	stc
	jmp	short da9
da8:	or	sp,sp			; ZF and carry clear: not a device
da9:	pop	ax
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	ASSUME	DS:NOTHING,ES:NOTHING
	jc	da10
	jnz	da11
	call	chk_devname		; is it a device name now?
	jc	da11			; no
	jmp	sfb_dev
da10:	jmp	sfb_fail
da11:	jmp	sfb_nodev
ENDPROC	dev_auto

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dev_load
;
; Loads a character device driver file, as load_devices does for a DEVICE=
; line (whose description this follows), with no arguments, and adds it to
; the head of the driver list.  A block driver can't be loaded this way,
; since the tables of drives can't grow after sysinit.
;
; Inputs:
;	DS:DX -> filename, and DS:DI -> its null (ie, no arguments)
;
; Outputs:
;	Carry clear if the driver was loaded; otherwise, carry set, AX = error
;
; Modifies:
;	AX, BX, CX, DX, SI, ES
;
; Called by:
;	dev_auto
;
DEFPROC	dev_load,DOS
	mov	ah,SYMN_FILE
	int	INT_SYM			; tell a debugger (DS:DX -> its path)
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	dl9
	xchg	bx,ax			; BX = handle
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = file size
	jc	dl7
	test	dx,dx
	jnz	dl6
	cmp	ax,size DDH
	jb	dl6
	mov	cx,ax			; CX = file size
	add	ax,15
	rcr	ax,1			; (including any carry)
	shr	ax,1
	shr	ax,1
	shr	ax,1
	push	bx
	xchg	bx,ax			; BX = paras
	mov	ax,(DOS_MEM_ALLOC SHL 8) OR MCBTYPE_HIGH
	int	21h
	pop	bx
	jc	dl7
	mov	es,ax			; ES = driver segment
	push	cx
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	pop	cx
	jc	dl4
	push	ds
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	mov	ah,DOS_HDL_READ
	int	21h			; read CX bytes into ES:0
	pop	ds
	ASSUME	DS:DOS
dl4:	pushf
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
	popf
	jc	dl5
	cmp	ax,cx			; did we read the entire file?
	jne	dl4a			; no
	cmp	es:[DDH_NEXT_OFF],-1	; a single header?
	jne	dl4a			; no
	test	es:[DDH_ATTR],DDATTR_CHAR ; a character device?
	jz	dl4a			; no
	cmp	es:[DDH_REQUEST],cx	; request handler inside the file?
	jb	dl10			; yes
dl4a:	mov	ax,ERR_BADFORMAT
dl5:	push	ax
	mov	ah,DOS_MEM_FREE
	int	21h
	pop	ax
	stc
	ret
dl6:	mov	ax,ERR_BADFORMAT
dl7:	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
	stc
dl9:	ret
;
; Initialize the driver, with a DDPI on the stack, through a code alias (see
; load_devices); a V at the boot message doesn't apply here (DDPI_VERBOSE is
; for DEVICE= drivers).
;
dl10:	push	bp
	sub	sp,size DDPI
	mov	bp,sp			; SS:BP -> DDPI
	DBGINIT	STRUCT,[bp],DDP
	mov	[bp].DDP_LEN,size DDPI
	mov	[bp].DDP_CMD,DDC_INIT
	mov	[bp].DDP_STATUS,0
	mov	[bp].DDPI_VERBOSE,0
	mov	[bp].DDPI_END._OFF,cx
	mov	[bp].DDPI_BUFPTR._OFF,di
	mov	[bp].DDPI_BUFPTR._SEG,ds
	mov	es:[DDH_DATA],es	; the driver's data segment
	push	cx			; save the file size
	push	es			; and the driver's data segment
	mov	bx,es
	mov	ax,(CPU_ALIAS SHL 8) OR MEMF_CODE
	call	far ptr DDINT_CPU	; AX = code selector (or segment)
	push	ax			; create far pointer to DDH_REQUEST
	push	es:[DDH_REQUEST]	; at [bp-8]
	push	ss
	pop	es
	mov	bx,bp			; ES:BX -> DDPI
	push	bp
	push	ds
	call	dword ptr [bp-8]
	pop	ds
	pop	bp
	pop	ax			; toss DDH_REQUEST offset
	pop	dx			; DX = code selector (or segment)
	pop	es			; ES = driver's data segment
	pop	cx			; CX = file size
	mov	ah,byte ptr [bp].DDP_STATUS+1
	mov	bx,[bp].DDPI_END._OFF
	add	sp,size DDPI
	pop	bp
	test	ah,DDSTAT_ERROR SHR 8
	mov	ax,ERR_GENFAIL		; (freeing the block frees the alias)
	jnz	dl5
;
; Release any memory beyond the driver's end, name the block after the device
; and have it own itself (see load_devices), and add it to the driver list.
;
	cmp	bx,cx
	jae	dl11
	add	bx,15
	mov	cl,4
	shr	bx,cl
	mov	ah,DOS_MEM_REALLOC
	int	21h
dl11:	push	dx
	mov	cx,es
	mov	bx,cx			; BX = owner (the block itself)
	mov	dx,-1			; DX:CX = block
	mov	si,DDH_NAME		; ES:SI -> name
	mov	ax,(CPU_SETBLK SHL 8) OR MCBTYPE_NONE
	call	far ptr DDINT_CPU
	pop	dx			; DX = code selector (or segment)
	push	ds
;
; Tell a debugger where the driver is (see symapi.inc).
;
	push	es
	pop	ds
	ASSUME	DS:NOTHING
	mov	cx,dx
	mov	ax,(SYMN_SEG SHL 8) OR SYMT_IMAGE
	int	INT_SYM
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	mov	ax,dx
	xchg	ax,[DD_LIST]._SEG
	mov	es:[DDH_NEXT_SEG],ax
	sub	ax,ax			; (and carry clear)
	xchg	ax,[DD_LIST]._OFF
	mov	es:[DDH_NEXT_OFF],ax
	pop	ds
	ASSUME	DS:DOS
	mov	[dev_head]._OFF,0	; keep dev_head in sync with DD_LIST
	mov	[dev_head]._SEG,dx
	ret
ENDPROC	dev_load

DOS	ends

	end
