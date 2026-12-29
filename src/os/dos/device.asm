;
; BASIC-DOS Device Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSPSP equ 1
	include	macros.inc
	include	bios.inc
	include	disk.inc
	include	dev.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc

DOS	segment word public 'CODE'

	EXTWORD	<dos_data>
	EXTNEAR	<sfb_from_sfh,sfb_read,sfb_write,strlen,upper>
	EXTNEAR	<scb_release,r3_error,ses_con,con_space,get_psp,drop_buffers>
	EXTWORD	<scb_active>
	EXTLONG	<err_stack>
	EXTBYTE	<err_active,scb_locked,prog_user>
	EXTLONG	<bpb_table>
	EXTBYTE	<bpb_total>
	EXTSTR	<FILENAME_CHARS>

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chk_devname
;
; The name is copied to SCB_FILENAME + 1, and the copy ends at its first
; space (if any), so that a padded FCB name (eg, "CON        ") becomes an
; ASCIIZ name that can also be passed to the device's driver (see sfb_open).
;
; A device name ends with a colon (eg, "NUL:" or "PIPE:name"), so that it's
; never the name of a file.  The exceptions are an FCB name (which can't
; contain a colon) and the name from a program that isn't a BASIC-DOS program
; (ie, without COMDATA, and so without a PSP_HEAP) or from no program at all
; (eg, sysinit, for CONFIG.BD devices): as in DOS, those names can omit the
; colon (eg, "NUL"), except for the BASIC-DOS devices (see DDATTR_COLON).
;
; CON, AUX, and PRN aren't drivers, but names for the active session's
; devices (see "CON=", "AUX=", and "PRN=" in sysinit), so for those names,
; CX returns the session's SFB for the device, unless a descriptor follows
; the name (eg, START's "CON:80,25,0,0,1"): then it's an ordinary open of
; that device, whose driver gets the name as is (and decides what "CON" with
; a descriptor means: for VKD and COM, a new console).
;
; "@" and a session number (from 1, as START lists them) is the name of that
; session's CON (eg, PRINT "Hello" > @2 displays it on session 2's console),
; for output only (see sfb_open), except on a machine with 64K or less (which
; has only one console), where it's an ordinary name (see ses_con).
;
; ses_con returns through its entry points: chk_devlist (search the device
; list), chk_devsfh (BX -> SCB, AL = SCB offset of the SFH), and chk_devret
; (return CX), each with BX pushed.
;
; Inputs:
;	AH = 10h if DS:SI -> FCB (whose name follows its drive byte)
;	DS:SI -> name
;
; Outputs:
;	On success, ES:DI -> device driver header (DDH), and CX -> session SFB
;	(CX is zero for any other device, or if a descriptor follows the
;	name, and -1 if the session has no such device, in which case ES:DI
;	is undefined)
;	On failure, carry set
;
; Modifies:
;	CX, DI, ES
;
; Called by:
;	ses_con (via chk_devlist, via chk_devret, via chk_devsfh), sfb_create,
;	sfb_open, utl_getdev
;
DEFPROC	chk_devname,DOS
	ASSUME	DS:NOTHING,ES:NOTHING
	push	ax
	push	dx
	push	si
	push	ds
;
; DX is zero if the name can omit its colon (see above), and otherwise the
; program's PSP_HEAP (which is never zero).
;
	sub	dx,dx			; DX = 0 (the colon is optional)
	cmp	ah,10h			; FCB?
	jne	cd1			; no
	inc	si			; yes, so skip FCB_DRIVE
	jmp	short cd2
cd1:	call	get_psp			; AX = current PSP (ZF set if none)
	jz	cd2			; none
	mov	es,ax
	mov	dx,es:[PSP_HEAP]	; DX = nonzero for a BASIC-DOS program

cd2:	mov	di,[scb_active]
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	ASSERT	STRUCT,es:[di],SCB
	lea	di,[di].SCB_FILENAME + 1
	push	di
	call	copy_name
	pop	si
	push	es
	pop	ds			; DS:SI -> SCB_FILENAME + 1
	mov	di,si
	mov	al,' '
	mov	cx,size SCB_FILENAME - 1
	repne	scasb			; does the copy contain a space?
	jne	cd3			; no
	mov	byte ptr [di-1],0	; yes, so end the copy there
;
; Check for CON, AUX, or PRN, which can be followed by a colon (eg, "PRN:")
; and a descriptor (eg, "CON:80,25"; see cd12).
;
cd3:	mov	al,[si+3]		; AL = 4th character
	cmp	al,':'			; is it a colon?
	je	cd4			; yes
	cbw				; (AH = 0 if AL is)
	or	ax,dx			; the end, and the colon is optional?
	jnz	cd7			; no
cd4:	mov	di,offset DEV_ALIASES	; ES:DI -> DEV_ALIASES
	mov	ax,[si]			; AX = 1st 2 characters
	mov	cl,[si+2]		; CL = 3rd character
	mov	ch,3			; CH = # of names
cd5:	scasw				; do the 1st 2 characters match?
	jne	cd6			; no
	cmp	cl,[di]			; does the 3rd?
	je	cd12			; yes
cd6:	inc	di			; skip the 3rd character
	inc	di			; and the SCB offset
	dec	ch
	jnz	cd5

;
; Check for a session's CON (eg, "@2"; see ses_con, which a machine with 64K
; or less, and so one console, doesn't keep: set_fault makes the jump fall
; through), and then the device list.
;
cd7:	cmp	byte ptr [si],'@'	; a session's CON?
	jne	cd8			; no
	jmp	ses_con			; possibly
	DEFLBL	chk_devlist,near
cd8:	mov	di,BIOS
	mov	es,di
	ASSUME	ES:BIOS
	les	di,[DD_LIST]
	ASSUME	ES:NOTHING
cd9:	cmp	di,-1			; end of device list?
	stc
	je	cd15			; yes, search failed
	mov	ax,es:[di].DDH_ATTR
	and	ax,DDATTR_COLON
	or	ax,dx			; AX = 0 if the colon is optional
	mov	cx,8
	push	si
	push	di
	add	di,DDH_NAME
	repe	cmpsb			; compare DS:SI to ES:DI
	je	cd11			; match
;
; This could still be a match if DS:[SI-1] is a colon, or a null where the
; colon is optional, and ES:[DI-1] is a space.
;
	mov	cl,[si-1]
	cmp	cl,':'			; a colon?
	je	cd10			; yes
	or	cx,ax			; (CH = 0) a null where it's optional?
	jnz	cd11			; no
cd10:	cmp	byte ptr es:[di-1],' '
cd11:	pop	di
	pop	si
	je	cd14			; jump if all our compares succeeded
	les	di,es:[di]		; otherwise, on to the next device
	jmp	cd9
;
; The name is one of the session's devices (DI -> its 3rd character in
; DEV_ALIASES, followed by the SCB offset of the device's SFH).
;
cd12:	push	bx
	mov	bx,[scb_active]
	mov	al,[di+1]		; AL = SCB offset of the SFH
	DEFLBL	chk_devsfh,near		; (see ses_con)
	cbw
	add	bx,ax
	mov	bl,[bx]			; BL = session's SFH for the device
	call	sfb_from_sfh		; BX -> SFB
	mov	cx,-1
	jc	cd13			; the session has no such device
	mov	cx,bx			; CX -> SFB
	les	di,[bx].SFB_DEVICE	; ES:DI -> its driver
;
; If a descriptor follows the name (ie, its 4th character is a colon and
; its 5th isn't the end), and the session's device is in fact a device, then
; the name is the driver's to open.  con_space, which a machine with 64K or
; less doesn't keep, either (see ses_con), checks for one after a space.
;
	mov	ax,[si+3]		; AL = 4th character, AH = 5th
	test	al,al
	jz	cd13
	cmp	ah,1			; the end?
	jb	cd12a			; yes
	cmp	[bx].SFB_DRIVE,0	; a file (eg, redirected output)?
	jge	cd13			; yes
	sub	cx,cx			; CX = 0 (see sfb_open)
	jmp	short cd13
cd12a:	jmp	con_space
	DEFLBL	chk_devret,near		; (see ses_con)
cd13:	pop	bx
	clc
	jmp	short cd15

cd14:	sub	cx,cx			; CX = 0 (not one of the session's)
cd15:	pop	ds
	pop	si
	pop	dx
	pop	ax
	ret
ENDPROC	chk_devname

DEV_ALIASES	db	"CON",SCB_SFHOUT,"AUX",SCB_SFHAUX,"PRN",SCB_SFHPRN

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copy_name
;
; Copy the eleven-byte FCB name and extension, converting to uppercase.
;
; The name can also be a null-terminated one (see chk_devname), which may be
; less than eleven bytes from the end of a protected-mode caller's segment,
; so the copy ends with a null.
;
; Inputs:
;	DS:SI -> device or filename
;	ES:DI -> filename buffer
;
; Outputs:
;	filename buffer filled in (through any null)
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	chk_devname, name_fcb
;
DEFPROC	copy_name,DOS
	ASSUMES	<DS,NOTHING>,<ES,DOS>
	mov	cx,size FCB_NAME
;
; TODO: Expand this code to a separate function which, like parse_name, upper-
; cases and validates all characters against FILENAME_CHARS.
;
cn2:	lodsb
	call	upper
	stosb
	test	al,al			; end of a null-terminated name?
	loopnz	cn2			; no
	ret
ENDPROC	copy_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; parse_name
;
; Parse a filespec into drive, name, and extension fields.
;
; NOTE: My observations with PC DOS 2.0 are that "ignore leading separators"
; really means "ignore leading whitespace" (ie, spaces or tabs).  This has to
; be one of the more poorly documented APIs in terms of precise behavior.
;
; Inputs:
;	AH = parse flags
;	  01h: ignore leading separators
;	  02h: leave drive in buffer unchanged if unspecified
;	  04h: leave filename in buffer unchanged if unspecified
;	  08h: leave extension in buffer unchanged if unspecified
;	  80h: allow wildcards
;	DS:SI -> string to parse
;	ES:DI -> buffer for filename
;
; Outputs:
;	Carry clear if drive number valid, set otherwise
;	DL = drive number (actual drive number if specified, default if not)
;	DH = wildcards flag (1 if any present, 0 if not)
;	SI -> next unparsed character
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	fcb_parse, parse_comp
;
DEFPROC	parse_name,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
;
; See if the name begins with a drive letter.  If so, convert it to a drive
; number and then skip over it; otherwise, use SCB_CURDRV as the drive number.
;
	mov	bx,[scb_active]
	ASSERT	STRUCT,cs:[bx],SCB
	mov	dl,cs:[bx].SCB_CURDRV	; DL = default drive number
	mov	dh,0			; DH = wildcards flag
	mov	cl,8			; CL is current filename limit
	sub	bx,bx			; BL is current filename position

pf0:	lodsb
	test	ah,01h			; skip leading whitespace?
	jz	pf1			; no
	cmp	al,CHR_SPACE
	je	pf0
	cmp	al,CHR_TAB
	je	pf0			; keep looping until no more whitespace

pf1:	sar	ah,1
	test	al,al			; end of the name?
	jz	pf1e			; yes (so what follows isn't a colon)
	cmp	byte ptr [si],':'	; drive letter?
	je	pf1a			; yes
pf1e:	dec	si
	test	ah,01h			; update drive #?
	jnz	pf1d			; no
	mov	al,0			; yes, specify 0 for default drive
	jmp	short pf1c
pf1a:	inc	si			; skip colon
	sub	al,'A'			; AL = drive number
	cmp	al,20h			; possibly lower case?
	jb	pf1b			; no
	sub	al,20h			; yes
pf1b:	mov	dl,al			; DL = drive number (validate later)
	inc	ax			; store 1-based drive number
pf1c:	mov	es:[di+bx],al
pf1d:	inc	di			; advance DI past FCB_DRIVE
	sar	ah,1
;
; Build filename at ES:DI+BX from the string at DS:SI, making sure that all
; characters exist within FILENAME_CHARS.
;
pf2:	lodsb
pf2a:	cmp	al,' '			; check character validity
	jb	pf4			; invalid character
	cmp	al,'.'
	je	pf4a
	call	upper
	test	ah,80h			; filespec?
	jz	pf2d			; no
	cmp	al,'?'			; wildcard?
	jne	pf2c
	or	dh,1			; wildcard present
	jmp	short pf2e
pf2c:	cmp	al,'*'			; asterisk?
	je	pf3			; yes, fill with wildcards
pf2d:	push	cx
	push	di
	push	es
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	mov	cx,FILENAME_CHARS_LEN
	mov	di,offset FILENAME_CHARS
	repne	scasb
	pop	es
	ASSUME	ES:NOTHING
	pop	di
	pop	cx
	jne	pf4			; invalid character
pf2e:	and	ah,0FEh		; this component was specified
	cmp	bl,cl
	jae	pf2			; valid character but we're at limit
	mov	es:[di+bx],al		; store it
	inc	bx
	jmp	pf2
pf3:	and	ah,0FEh
	or	dh,1			; wildcard present
pf3a:	cmp	bl,cl
	jae	pf2
	mov	byte ptr es:[di+bx],'?'	; store '?' until we reach the limit
	inc	bx
	jmp	pf3a
;
; Advance to next part of filename (filling with blanks as appropriate)
;
pf4:	dec	si
pf4a:	cmp	bl,cl			; are we done with the current portion?
	jae	pf5			; yes
	test	ah,01h			; leave the buffer unchanged?
	jnz	pf4b			; yes
	mov	byte ptr es:[di+bx],' '	; store ' ' until we reach the limit
pf4b:	inc	bx
	jmp	pf4a

pf5:	cmp	cl,size FCB_NAME	; did we just finish the extension?
	je	pf9			; yes
	mov	bl,8			; BL -> extension
	mov	cl,size FCB_NAME	; CL -> extension limit
	sar	ah,1			; shift the parse flags
	jmp	pf2
;
; Last but not least, validate the drive number
;
pf9:	dec	di			; rewind DI to FCB_DRIVE
	cmp	dl,cs:[bpb_total]
	cmc				; carry clear if >= 0 and < bpb_total
	ret
ENDPROC	parse_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; flush_console
;
; Called when DOS acts on a CTRLC: sends DDC_INFLUSH to the active session's
; console input (discarding type-ahead, including the CTRLC itself) and, if
; that succeeds, DDC_OUTFLUSH to its console output (ending any pause), so
; that DOS, rather than each console driver, decides what a CTRLC does.  Only
; devices whose context is the session's console context are flushed (eg, not
; a pipe).
;
; Inputs:
;	None
;
; Outputs:
;	Carry set if the session's input isn't its console (eg, a later
;	command in a pipeline, whose input is a pipe)
;
; Modifies:
;	AX, BX, CX, DX, DI, ES
;
; Called by:
;	msc_sigctrlc, reset_keys (via fc1)
;
DEFPROC	flush_console,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	mov	bx,cs:[scb_active]
	ASSERT	STRUCT,cs:[bx],SCB
	mov	ah,DDC_INFLUSH
	mov	cl,cs:[bx].SCB_SFHIN
	call	fc1			; carry set if not the console
	jc	fc9
;
; Only a session whose input is the console flushes its output; another
; session in the same pipeline (eg, MORE in "TYPE FILE | MORE") may act on
; the CTRLC later, and flushing then would discard the CTRLC echo (and even
; the next prompt).
;
	mov	bx,cs:[scb_active]
	mov	ah,DDC_OUTFLUSH
	mov	cl,cs:[bx].SCB_SFHOUT
	call	fc1
	clc
	ret
;
; Send request AX to the device for SFH CL, if its context is the session's
; console (BX -> SCB).
;
fc1:	mov	dx,cs:[bx].SCB_CONTEXT
	test	dx,dx			; does the session have a console?
	jz	fc8			; no
	cmp	cl,SFH_NONE		; is the SFH valid?
	je	fc8			; no
	push	ax
	mov	bl,cl
	call	sfb_from_sfh		; BX -> SFB
	pop	ax
	jc	fc9
	cmp	cs:[bx].SFB_CONTEXT,dx	; is it the session's console?
	jne	fc8			; no
	les	di,cs:[bx].SFB_DEVICE	; ES:DI -> driver
	sub	cx,cx			; no data
	call	dev_request
	clc
	ret
fc8:	stc
fc9:	ret
ENDPROC	flush_console

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; reset_keys
;
; Called when a program that enabled raw keys (see PSP_RAWKEYS) ends without
; disabling them (eg, after an ABORT): sends IOCTL_SETKEYS with CL = 0 to the
; active session's console input, so the console doesn't stay in raw keys mode.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	psp_term
;
DEFPROC	reset_keys,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	bx
	push	cx
	push	dx
	push	di
	push	es
	mov	bx,cs:[scb_active]
	ASSERT	STRUCT,cs:[bx],SCB
	mov	ax,(DDC_IOCTLIN SHL 8) OR IOCTL_SETKEYS
	mov	cl,cs:[bx].SCB_SFHIN
	call	fc1			; (CX is zeroed for the request)
	pop	es
	pop	di
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	reset_keys

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dev_request
;
; Builds a request packet (DDP) on the stack and calls the driver's DDH_REQUEST
; entry, converting any driver error to a DOS error code; a block device error
; (other than an IOCTL or DDC_SHUTDOWN error) goes to dev_error first, and its
; response decides whether the request is reissued, ignored, or failed.
;
; Inputs:
;	AH = device driver command (DDC)
;	AL = unit # (block devices only)
;	DX = device driver context, zero if none
;	ES:DI -> device driver header (DDH)
;
; Additionally, for read/write requests:
;	BX = LBA (or other position data if not block device)
;	CX = byte count
;	DX = offset within LBA (or other context data if not block device),
;	which on a volume with a FAT is always zero, so in BASDOS, it's the
;	upper half of the LBA (BASDOS32 puts it there from EBX)
;	DS:SI -> read/write data buffer
;
; For IOCTL requests, AL is the IOCTL code, except for block devices, where
; AL is the unit # and DH is the IOCTL code (see hdl_ioctl).
;
; Outputs:
;	If carry set, then AL contains error code
;	If carry clear, then DX contains context data, if any
;
; Modifies:
;	AX, DX
;
; Notes:
;	One of the main differences between our disk drivers and actual
;	MS-DOS disk drivers is that the latter puts the driver in charge of
;	allocating memory for BPBs.  I didn't feel that was appropriate.
;
;	Here, DOS creates the BPBs and requests the driver to check them
;	and rebuild them as needed; READ and WRITE requests also look up the
;	BPB and pass it to the driver via the DDPRW_BPB field.
;
; Called by:
;	file_request, find_dirent, flush_console, get_bpb, get_dtime,
;	hdl_ioctl, msc_getdate, msc_gettime, msc_setdate, msc_settime,
;	read_buffer, sfb_close, sfb_open, sfb_read, sfb_write, stdin_req,
;	utl_getdate, utl_restart, utl_sleep, utl_sound, write_buffer
;
DEFPROC	dev_request,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push bx>
	push	bp
	sub	sp,DDP_MAXSIZE
	mov	bp,sp			; packet created on stack

	DBGINIT	STRUCT,[bp],DDP

	mov	word ptr [bp].DDP_UNIT,ax; set DDP_UNIT (AL) and DDP_CMD (AH)
	mov	[bp].DDP_STATUS,0
	mov	[bp].DDP_CODE,al	; set DDP_CODE for IOCTLs
	mov	[bp].DDP_CONTEXT,dx

	cmp	ah,DDC_OPEN
	jne	dr2
	mov	[bp].DDP_LEN,size DDP
	mov	[bp].DDP_PTR._OFF,si	; use DDP_PTR to pass driver-specific
	mov	[bp].DDP_PTR._SEG,ds	; parameter block, if any
	jmp	short dr5
;
; For now, we're going to treat all other commands, even MEDIACHK (1)
; and BUILDBPB (2), like READ (4) and WRITE (8); that includes IOCTLIN (3)
; and IOCTLOUT (12).
;
dr2:	mov	[bp].DDP_LEN,size DDPRW
	mov	[bp].DDPRW_ADDR._OFF,si
	mov	[bp].DDPRW_ADDR._SEG,ds
	mov	[bp].DDPRW_LBA,bx
	mov	[bp].DDPRW_OFFSET,dx
	mov	[bp].DDPRW_LENGTH,cx
;
; Even though all the above commands get a DDPRW request packet, only block
; devices get certain fields filled in (eg, the BPB pointer).
;
	test	byte ptr es:[di].DDH_ATTR+1,DDATTR_CHAR SHR 8
	jnz	dr5
;
; A block device IOCTL carries its code in DH (see hdl_ioctl), since AL is
; the unit #.
;
	cmp	[bp].DDP_CMD,DDC_IOCTLIN
	jne	dr4
	mov	[bp].DDP_CODE,dh
dr4:	mov	ah,size BPBEX		; AL still contains the unit #
	mul	ah
	add	ax,[bpb_table]._OFF	; AX = BPB address
	mov	[bp].DDPRW_BPB._OFF,ax	; save it in the request packet
	IFDEF	DOS32
;
; On a volume with a FAT, an LBA has 32 bits, and its upper half is where the
; offset would be, which is always zero (the 16-bit drivers of small volumes
; ignore it).  The upper half of EBX isn't valid for anything else.
;
	push	bx
	xchg	bx,ax
	cmp	cs:[bx].BPB_FATS,0
	pop	bx
	je	dr4a
	test	dx,dx
	jnz	dr4a
	X32	<mov [bp].DDPRW_LBA,bx>
dr4a:
	ENDIF
	mov	ax,cs:[dos_data]
	mov	[bp].DDPRW_BPB._SEG,ax

dr5:	push	es			; create far pointer to DDH_REQUEST
	push	es:[di].DDH_REQUEST	; at [bp-4]

	push	ss
	pop	es
	mov	bx,bp			; ES:BX -> packet
;
; To make it easier on drivers, don't force them to preserve all registers;
; there were some they already didn't need to preserve in BASIC-DOS (ie, AX,
; BX, DX, and ES), so by adding 5 more registers, we can simplify the rules.
;
	X32	<push cx>
	X32	<push si>
	X32	<push di>
	push	bp
	push	ds
	IFDEF	DOS32
	X32	<push dx>		; (a BIOS may change the upper half)
	ENDIF

	ASSERT	NZ,<cmp word ptr [bp-2],0>
	call	dword ptr [bp-4]	; far call to DDH_REQUEST

	IFDEF	DOS32
	X32	<pop dx>
	ENDIF
	pop	ds
	pop	bp
	X32	<pop di>
	X32	<pop si>
	X32	<pop cx>

	pop	ax			; toss DDH_REQUEST pointer offset
	pop	es			; ES restored

	mov	ax,[bp].DDP_STATUS
	test	ax,DDSTAT_ERROR
	jnz	dr8
dr6:	mov	bx,[bp].DDPRW_LENGTH	; BX = # bytes remaining
dr7:	mov	dx,[bp].DDP_CONTEXT
	add	sp,DDP_MAXSIZE
	mov	ax,cx			; AX = # bytes originally requested
	sub	ax,bx			; AX = # bytes returned (if read/write)
	clc
	jmp	short dr9
;
; A failed open's error code is a DOS error code already (eg, ERR_NOMEMORY
; from a driver with no memory for another context), which the caller gets
; as is.  A character driver with no opens (DDERR_UNKCMD; eg, MOUSE) still
; opens, without a context, and the requests it doesn't support fail (eg,
; COPY X MOUSE: is "Unable to write file").  A block driver can't be opened
; (ERR_ACCDENIED), since its reads and writes are sector requests.
;
dr8:	cmp	[bp].DDP_CMD,DDC_OPEN
	jne	dr8g
	mov	ah,0			; AX = DOS error code
	cmp	al,DDERR_UNKCMD		; a driver with no opens?
	jne	dr8f			; no
	mov	al,ERR_ACCDENIED
	test	byte ptr es:[di].DDH_ATTR+1,DDATTR_CHAR SHR 8
	jnz	dr6			; it's a character driver, so it's open
	jmp	short dr8f
;
; Convert the driver's error code (DDERR_*) to a DOS error code: like DOS 3.x,
; we use the critical error codes (19-31), so that "drive not ready" (21) is
; distinguishable from (for example) "file not found".  Any error that isn't
; in the table is a general failure (31).
;
dr8g:	push	si
	mov	si,offset dev_errs - 2
dr8a:	inc	si
	inc	si
	cmp	byte ptr cs:[si],0	; end of table?
	je	dr8b			; yes
	cmp	cs:[si],al		; does the driver error match?
	jne	dr8a			; no
dr8b:	mov	al,cs:[si+1]
	cbw				; AX = DOS error code
	pop	si
;
; Block device errors are hard errors: report the error to the session's
; ERROR handler (see dev_error) and act on its response.  RETRY reissues the
; request (the packet is still on the stack, and the driver has advanced it
; to the failing sector), IGNORE reports the request as complete, and FAIL
; returns the error.  IOCTL errors (eg, a FORMAT failure) are returned to
; the caller, which is presumably prepared to deal with them, and so are
; DDC_SHUTDOWN errors, since few drivers have a use for it (see utl_restart).
;
	test	byte ptr es:[di].DDH_ATTR+1,DDATTR_CHAR SHR 8
	jnz	dr8f			; character device errors just fail
	cmp	[bp].DDP_CMD,DDC_IOCTLIN
	je	dr8f			; as do IOCTL errors
	cmp	[bp].DDP_CMD,DDC_SHUTDOWN
	je	dr8f			; (a driver needn't support it)
	push	ax
	call	dev_error		; AL = response
	mov	dl,al			; DL = response
	pop	ax			; AX = DOS error code again
	cmp	dl,CRERR_RETRY
	jne	dr8c
	mov	[bp].DDP_STATUS,0
	jmp	dr5			; reissue the request
;
; A write that isn't retried (even if it's ignored) is abandoned, along with
; any other unwritten changes to the drive (see drop_buffers).
;
dr8c:	cmp	[bp].DDP_CMD,DDC_WRITE	; was the request a write?
	jne	dr8d			; no
	push	ax
	mov	al,[bp].DDP_UNIT	; AL = drive #
	call	drop_buffers
	pop	ax
dr8d:	cmp	dl,CRERR_IGNORE
	jne	dr8f
	sub	bx,bx			; nothing remains (all "transferred")
	jmp	dr7
dr8f:	add	sp,DDP_MAXSIZE
	stc

dr9:	pop	bp
	X32	<pop bx>
	ret
ENDPROC	dev_request

dev_errs	db	DDERR_WP,ERR_WRPROTECT, DDERR_UNKUNIT,ERR_BADUNIT
		db	DDERR_NOTREADY,ERR_NOTREADY, DDERR_UNKCMD,ERR_BADCMD
		db	DDERR_CRC,ERR_CRC, DDERR_SEEK,ERR_SEEK
		db	DDERR_UNKMEDIA,ERR_BADMEDIA
		db	DDERR_NOSECTOR,ERR_NOSECTOR
		db	DDERR_NOPAPER,ERR_NOPAPER, DDERR_WRFAULT,ERR_WRFAULT
		db	DDERR_RDFAULT,ERR_RDFAULT, 0,ERR_GENFAIL

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dev_error
;
; Hard (critical) error service, called by dev_request when a block device
; request fails.  The session's ERROR handler (INT 24h; see SCB_ERROR) is
; called with the PC DOS inputs:
;
;	AH = CRERR_WRITE if the request was a write; CRERR_AREA bits = disk
;	     area of the failing sector (0 reserved, 2 FAT, 4 directory, 6
;	     data); CRERR_FAILOK, CRERR_RETRYOK, and CRERR_IGNOREOK = allowed
;	     responses (IGNORE is allowed only for READ and WRITE requests)
;	AL = drive #
;	DI = error code (0-12; ie, the DOS error code minus 19)
;	BP:SI -> device driver header (DDH)
;
; and returns AL = response (CRERR_*), which we return to dev_request.
;
; The handler runs on the hard error stack (see err_stack), since the stack
; of the program that made the DOS call may have little room to spare, with
; the SCB locked, so that no other session can run (and no other hard error
; can occur) until the handler returns.  A hard error inside the handler
; itself (which PC DOS forbids as well) fails immediately (see err_active),
; and a CTRLC signal inside the handler ends it with an ABORT response (see
; msc_sigctrlc and err_jump).
;
; ABORT becomes a FAIL response, plus a pending session ABORT of type
; EXTYPE_ERROR, so that every function on the way back out of DOS unwinds
; (and unlocks) normally, and then dos_leave terminates the program (see
; psp_termcode); any pending CTRLC (eg, typed at the prompt) is consumed.
; IGNORE becomes FAIL if it wasn't allowed, as does any unknown response.
;
; Inputs:
;	AX = DOS error code (19-31)
;	BP -> request packet (DDP)
;	ES:DI -> device driver header (DDH)
;
; Outputs:
;	AL = response (CRERR_IGNORE, CRERR_RETRY, or CRERR_FAIL)
;
; Modifies:
;	AX
;
; Called by:
;	dev_request, msc_sigctrlc (via err_jump)
;
DEFPROC	dev_error,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	X32	<push bx>
	X32	<push cx>
	X32	<push dx>
	X32	<push si>
	X32	<push di>
	push	bp
	push	ds
	push	es
	mov	ds,cs:[dos_data]	; DS = DOS (for the handler as well)
	ASSUME	DS:DOS
	LOCK_SCB
	cmp	[err_active],0		; already handling a hard error?
	je	he0			; no
	jmp	he7			; yes, so fail this one, too
he0:	mov	si,di			; SI = DDH offset (for BP:SI)
	xchg	ax,di
	sub	di,ERR_WRPROTECT	; DI = INT 24h error code (0-12)
	mov	ax,word ptr [bp].DDP_UNIT; AL = drive #, AH = command
	mov	cl,CRERR_FAILOK OR CRERR_RETRYOK
	cmp	ah,DDC_READ		; READ request?
	je	he1			; yes
	cmp	ah,DDC_WRITE		; WRITE (or WRITEV) request?
	jb	he2			; no (eg, MEDIACHK or BUILDBPB)
	cmp	ah,DDC_WRITEV
	ja	he2			; no
	or	cl,CRERR_WRITE
;
; Only READ and WRITE requests allow IGNORE (eg, there's no ignoring a BPB
; the driver couldn't build), and only they have a meaningful disk area.
;
he1:	or	cl,CRERR_IGNOREOK OR CRERR_AREA
	mov	bx,[bp].DDPRW_BPB._OFF	; BX -> BPB (in the DOS segment)
	IFNDEF	DOS32
	cmp	[bp].DDPRW_OFFSET,0	; is the LBA 64K or more?
	jne	he2			; yes, so it's in the data area
	ENDIF
	X32	<mov dx,[bp].DDPRW_LBA>	; DX = LBA of the failing sector
	X32	<cmp dx,[bx].BPB_LBADATA>	; data area?
	jae	he2			; yes
	sub	cl,2			; no, directory?
	X32	<cmp dx,[bx].BPB_LBAROOT>
	jae	he2			; yes
	sub	cl,2			; no, FAT?
	IFDEF	DOS32
	db	66h,0F7h,0C2h		; TEST EDX,0FFFF0000h
	dw	0,-1
	jnz	he2			; yes
	ENDIF
	cmp	dx,[bx].BPB_RESSECS
	jae	he2			; yes
	sub	cl,2			; no, reserved area
he2:	mov	ah,cl			; AH = flags
;
; Switch to the hard error stack, saving the caller's stack, the flags, and
; SCB_INDOS (in case a CTRLC inside the handler ends it early; see err_jump)
; on it.
;
	mov	dx,ss
	mov	cx,sp
	cli
	mov	ss,[err_stack]._SEG
	mov	sp,[err_stack]._OFF
	sti
	mov	bx,[scb_active]
	push	dx
	push	cx			; caller's SS:SP
	push	ax			; AH = flags
	push	word ptr [bx].SCB_INDOS
	ASSERT	ERR_FRAME,EQ,8
	inc	[err_active]
	mov	bp,es			; BP:SI -> DDH
	cmp	[prog_user],0		; ring 3 programs?
	je	he2a			; no
	call	r3_error		; yes (see r3_error)
	jmp	short err_jump
he2a:	pushf
	call	[bx].SCB_ERROR		; call the session's ERROR handler
	DEFLBL	err_jump,near		; (AL = CRERR_ABORT via msc_sigctrlc)
	mov	ds,cs:[dos_data]
	mov	bx,[scb_active]
	mov	[err_active],0
	pop	word ptr [bx].SCB_INDOS
	pop	dx			; DH = flags
	pop	cx
	pop	bx			; BX:CX = caller's SS:SP
	cli
	mov	ss,bx
	mov	sp,cx
	sti
	mov	bx,[scb_active]
	cmp	al,CRERR_RETRY
	je	he8
	cmp	al,CRERR_IGNORE
	jne	he3
	test	dh,CRERR_IGNOREOK	; was IGNORE allowed?
	jnz	he8			; yes
	jmp	short he7		; no
he3:	cmp	al,CRERR_ABORT
	jne	he7
;
; Without a program (eg, sysinit is opening a console, or loading a SHELL),
; there's nothing to abort, so the request just fails.
;
	cmp	[bx].SCB_PSP,0		; is there a program?
	je	he7			; no
	or	[bx].SCB_STATUS,SCSTAT_ABORT
	mov	[bx].SCB_ABTYPE,EXTYPE_ERROR
	mov	[bx].SCB_CTRLC_ACT,0
he7:	mov	al,CRERR_FAIL
he8:	pop	es
	pop	ds
	ASSUME	DS:NOTHING
	pop	bp
	X32	<pop di>
	X32	<pop si>
	X32	<pop dx>
	X32	<pop cx>
	X32	<pop bx>
	UNLOCK_SCB_RET		; unlock the SCB and return
ENDPROC	dev_error

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dos_error (default INT 24h handler)
;
; Displays the traditional PC DOS message on the session's console (eg, "Not
; ready error reading drive A"), followed by "Abort, Retry, Fail? " (or
; "Abort, Retry, Ignore, Fail? " if IGNORE is allowed), and reads the
; response, repeating the prompt until a valid one is typed.  CTRLC (or a
; console read failure, eg, due to a pending ABORT) is treated as ABORT.
; A session whose input isn't its console (eg, a command reading from a pipe)
; can't be prompted, so after the message, its response is FAIL.
;
; Inputs:
;	See dev_error
;
; Outputs:
;	AL = response (CRERR_*)
;
; Modifies:
;	AX
;
; Called by:
;	INT_TABLES, load_program (sets SCB_ERROR), r3_error, the session's
;	SCB_ERROR (which dev_error calls)
;
DEFPROC	dos_error,DOSFAR
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	ds
	push	es
	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	mov	dx,ax			; DH = flags, DL = drive #
	mov	cx,di			; CX = error code
	mov	si,offset ERR_MSGS
	jcxz	ee1
ee0:	call	err_skip		; skip CX messages
	loop	ee0
;
; The message is found before the CR/LF is printed, since err_print modifies
; CX and DI (and advances SI, so SI is saved).
;
ee1:	push	si
	mov	si,offset ERR_CRLF
	call	err_print
	pop	si
	call	err_print		; eg, "Not ready"
	mov	si,offset ERR_ERROR
	call	err_print		; " error "
	test	dh,CRERR_WRITE		; was the request a write?
	jz	ee2			; no
	call	err_skip		; yes, skip "reading"
ee2:	call	err_print		; "reading" or "writing"
	mov	si,offset ERR_DRIVE
	call	err_print		; " drive "
	mov	al,dl
	add	al,'A'
	call	err_char		; drive letter
	mov	bx,[scb_active]
	mov	al,[bx].SCB_SFHIN
	cmp	al,[bx].SCB_SFHERR	; is the session's input its console?
	jne	ee8			; no, so FAIL
ee4:	mov	si,offset ERR_PROMPT
	call	err_print		; "Abort, Retry, "
	test	dh,CRERR_IGNOREOK	; is IGNORE allowed?
	jz	ee5			; no
	mov	si,offset ERR_IGNORE
	call	err_print		; "Ignore, "
	mov	si,offset ERR_FAIL
ee5:	call	err_print		; "Fail? "
	mov	bx,[scb_active]
	mov	bl,[bx].SCB_SFHIN
	call	sfb_from_sfh		; BX -> SFB for the console
	push	dx
	push	ax			; make room for the response
	mov	dx,sp
	push	ss
	pop	es			; ES:DX -> response
	mov	cx,1
	mov	al,IO_RAW
	call	sfb_read		; read one character (no CTRLC checks)
	pop	ax			; AL = response
	pop	dx
	jc	ee7			; read failure (eg, ABORT pending)
	and	al,0DFh			; upper-case the response
	cmp	al,CHR_CTRLC
	je	ee7			; CTRLC means ABORT
	mov	dl,al			; DL = response character
	call	err_char		; echo it
	mov	si,offset ERR_KEYS
ee6:	lodsw				; AL = key, AH = response
	test	al,al			; end of table?
	jz	ee4			; yes, so repeat the prompt
	cmp	al,dl			; match?
	jne	ee6			; no
	mov	dl,ah			; DL = response
	jmp	short ee9

ee7:	mov	dl,CRERR_ABORT
	jmp	short ee9
ee8:	mov	dl,CRERR_FAIL
ee9:	mov	si,offset ERR_CRLF
	call	err_print
	mov	al,dl			; AL = response
	pop	es
	pop	ds
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	iret
ENDPROC	dos_error

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; err_char
;
; Prints the character in AL on the session's console (see err_print).
;
; Inputs:
;	AL = character
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DI, ES
;
; Called by:
;	dos_error
;
DEFPROC	err_char,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	si
	push	ds
	mov	ah,0
	push	ax			; AX = one-character string
	mov	si,sp
	push	ss
	pop	ds			; DS:SI -> string
	call	err_print
	pop	ax
	pop	ds
	pop	si
	ret
ENDPROC	err_char

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; err_print
;
; Prints the null-terminated string at DS:SI on the session's console (via
; its STDERR SFB, with a raw write, so there are no CTRLC checks), and
; advances SI past the string, so that consecutive strings can be printed
; with consecutive calls.
;
; Inputs:
;	DS:SI -> string
;
; Outputs:
;	SI -> byte after the string's terminator
;
; Modifies:
;	AX, BX, CX, DI, ES
;
; Called by:
;	dos_error, err_char
;
DEFPROC	err_print,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
	push	dx
	mov	al,0
	call	strlen			; AX = length of string at DS:SI
	xchg	cx,ax			; CX = length
	mov	bx,[scb_active]
	mov	bl,cs:[bx].SCB_SFHERR
	call	sfb_from_sfh		; BX -> SFB for the console
	mov	al,IO_RAW
	call	sfb_write
	add	si,cx
	inc	si			; SI -> next string
	pop	dx
	ret
ENDPROC	err_print

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; err_skip
;
; Advances SI past the null-terminated string at DS:SI.
;
; Inputs:
;	DS:SI -> string
;
; Outputs:
;	SI -> byte after the string's terminator
;
; Modifies:
;	AL
;
; Called by:
;	dos_error
;
DEFPROC	err_skip,DOS
	ASSUMES	<DS,NOTHING>,<ES,NOTHING>
sk1:	lodsb
	test	al,al			; end of string?
	jnz	sk1			; no
	ret
ENDPROC	err_skip

;
; Messages for INT 24h error codes 0-12 (codes 5 and 9 are never produced by
; dev_request, so their messages are empty), followed by the other strings
; that dos_error prints, in the order it prints them (see err_print).
;
ERR_MSGS	db	"Write protect",0
		db	"Unknown unit",0
		db	"Not ready",0
		db	"Unknown command",0
		db	"Data",0
		db	0
		db	"Seek",0
		db	"Unknown media",0
		db	"Sector not found",0
		db	0
		db	"Write fault",0
		db	"Read fault",0
		db	"General failure",0
ERR_ERROR	db	" error ",0
		db	"reading",0
		db	"writing",0
ERR_DRIVE	db	" drive ",0
ERR_PROMPT	db	13,10,"Abort, Retry, ",0
ERR_FAIL	db	"Fail? ",0
ERR_IGNORE	db	"Ignore, ",0
ERR_CRLF	db	13,10,0
ERR_KEYS	db	'A',CRERR_ABORT,'R',CRERR_RETRY,'I',CRERR_IGNORE
		db	'F',CRERR_FAIL,0,0

DOS	ends

	end
