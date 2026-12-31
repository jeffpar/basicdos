;
; BASIC-DOS Multiple Session Services
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
	DOSPSP equ 1
	include	macros.inc
	include	8086.inc
	include	dos.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	disk.inc
	include	query.inc
	include	nemod.inc

DOS	segment word public 'CODE'

	EXTNEAR	<get_scb,read_psp,put_name,put_words,sfh_context,mem_pmode>
	EXTNEAR	<chk_devlist,chk_devsfh,chk_devret,ms_parent,ms_done>
	EXTNEAR	<free_own>
	EXTNEAR	<qry_ses,scb_release,get_bpb,drv_type,mem_pmb>
	IFDEF	DOS32
	EXTNEAR	<dsk_getinfo>
	ENDIF
	EXTWORD	<dos_data,ne_mods,dos_len>
	EXTBYTE	<scb_locked,err_active,pmb_buf>
	EXTLONG	<sfb_table,dev_head,bpb_table>

;
; A machine with 64K or less has only one console, and a second session only
; for a pipeline's filter (see def_sessions), so it doesn't keep this module,
; which follows fcb_code (see bdos.lrf), and set_fault makes each jump to it
; fall through instead: in chk_devname, so that a name like "@2" is an
; ordinary name, in mem_session, so that a BASIC program's name stays zero,
; in mcb_free_all, since only one copy of COMMAND lasts, and in utl_qryscb, so
; that every query is about a session (only LIST DRIVES,
; LIST FILES, LIST MODULES, and MEM /D make any others, and they aren't in
; COMMAND's core).
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ses_con
;
; Checks a name that begins with "@" for a session's CON (see chk_devname):
; if only digits follow, it's a session number (1 or 2 digits, since
; MAX_SESSIONS is 32), and the name is that session's CON; otherwise, it's an
; ordinary name (eg, "@X").
;
; Inputs:
;	DS:SI -> name (in SCB_FILENAME)
;	BX, and the stack, as chk_devname has them
;
; Outputs:
;	Continues in chk_devname
;
; Modifies:
;	As for chk_devname (plus AX)
;
; Called by:
;	chk_devname
;
DEFPROC	ses_con,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	push	bx
	push	si
	inc	si			; SI -> 1st digit
	sub	cx,cx			; CL = session #, CH = # of digits
sc1:	lodsb
	sub	al,'0'
	cmp	al,10			; a digit?
	jae	sc2			; no
	mov	ah,cl
	aad				; AL = session # * 10 + digit
	mov	cl,al
	inc	ch
	jmp	sc1
sc2:	cmp	al,-'0'			; did the name end after the digits?
	jne	sc9			; no
	pop	ax			; (discard the saved SI)
	cmp	ch,2			; more digits than a session # has?
	ja	sc8			; yes
	dec	cl			; CL = SCB #
	js	sc8			; "@0" (or "@") isn't a session
	call	get_scb			; BX -> SCB
	jc	sc8			; there's no such session
	sub	si,4			; [SI+3] = null (no descriptor)
	mov	al,SCB_SFHOUT		; AL = SCB offset of the SFH
	jmp	chk_devsfh
sc8:	mov	cx,-1			; CX = -1 (no such device)
	jmp	chk_devret
sc9:	pop	si
	pop	bx
	jmp	chk_devlist
ENDPROC	ses_con

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; con_space
;
; If a CON, AUX, or PRN name has a colon and nothing right after it, checks
; for settings after one or more spaces (eg, "CON: 40,10").  Settings must
; follow the colon, so instead of ignoring them (and opening the session's
; own device), chk_devname reports that there's no such device.  An FCB's
; name starts one character later, so the colon is skipped, too.
;
; Inputs:
;	CX -> SFB
;	BX, and the stack, as chk_devname has them
;
; Outputs:
;	Continues in chk_devname
;
; Modifies:
;	As for chk_devname (plus AX)
;
; Called by:
;	chk_devname
;
DEFPROC	con_space,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	pop	bx
	pop	ds
	pop	si
	push	si			; DS:SI -> original name
	push	ds
	push	bx
	add	si,4			; DS:SI -> what follows the colon
cs1:	lodsb				; (or in an FCB, the colon)
	cmp	al,':'
	je	cs1
	cmp	al,' '
	je	cs1
	jb	cs9			; the end, so there are no settings
	mov	cx,-1			; CX = -1 (no such device)
cs9:	jmp	chk_devret
ENDPROC	con_space

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; bas_name
;
; mem_session jumps here for each of a session's programs.  With REG_AL = 1,
; the caller's buffer has room for the name of the BASIC program that the
; session's (first) program is running, if any (see PSP_BASIC), and REG_BX
; returns the session whose console it uses; with REG_AL = 2, the caller wants
; program # REG_CH instead (see utl_qryscb).
;
; Inputs:
;	DL = MAX_PARENTS for the session's program, less 1 for its parent, etc
;	DS:DI -> the PSP block's PMB, and everything else as mem_session has it
;
; Outputs:
;	Continues in mem_session
;
; Modifies:
;	As for mem_session
;
; Called by:
;	mem_session
;
DEFPROC	bas_name,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	mov	ch,MAX_PARENTS
	sub	ch,dl			; CH = program #
	mov	al,byte ptr [bp].REG_AL
	cmp	al,2			; does the caller want one program?
	je	bn2			; yes
	dec	ax
	or	al,ch			; AL = 1, and the session's program?
	jne	bn9			; no
	call	ses_home		; REG_BX = the console's session #
	mov	ax,PSP_BASIC
	mov	cx,PSP_FCB1 + 9 - PSP_BASIC
	call	read_psp		; DS:SI -> PSP_BASIC through its name
	jc	bn8
	cmp	byte ptr [si],0		; is it running a BASIC program?
	je	bn9			; no
	add	si,PSP_FCB1 + 1 - PSP_BASIC
	mov	bx,8
	call	put_name
	jmp	short bn9
bn3:	mov	[bp].REG_BX,0		; no such program (yet)
bn9:	jmp	ms_parent
bn2:	cmp	ch,byte ptr [bp].REG_CH	; is it the program?
	jne	bn3			; no
	mov	ax,[di].PMB_SEL
	mov	cl,3
	shr	ax,cl
	mov	ah,dh
	or	ah,80h			; AX = its ID (see ne_who)
	mov	[bp].REG_BX,ax
	lea	si,[di].PMB_NAME
	sub	bx,bx
	call	put_name
	mov	ax,PSP_PFT
	mov	cx,size PSP_PFT
	call	read_psp		; DS:SI -> PSP_PFT
	jc	bn8
	mov	bx,PI_PFT
	mov	cx,(size PSP_PFT) / 2
	call	put_words
bn8:	jmp	ms_done
ENDPROC	bas_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ses_home
;
; Finds the session that a session's console belongs to: its own, unless its
; parent (the session that loaded it) has the same console, as in a pipeline,
; and so on.  A console is identified by STDERR's context, not SCB_CONTEXT,
; which is a pipe's for a filter in the middle of a pipeline.
;
; Inputs:
;	REG_CL = SCB #
;
; Outputs:
;	REG_BX = the console's session # (from 1, as users see them)
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	bas_name
;
DEFPROC	ses_home,DOS
	mov	cl,byte ptr [bp].REG_CL
	call	get_scb			; BX -> SCB (scb_query checked CL)
	mov	al,[bx].SCB_SFHERR
	call	sfh_context
	xchg	si,ax			; SI = its console
	mov	cx,MAX_PARENTS		; (in case a reused SCB makes a loop)
sh1:	mov	ax,[bx].SCB_PARENT
	test	ax,ax			; is there a parent?
	jz	sh3			; no
	xchg	bx,ax			; BX -> parent, AX -> session
	test	[bx].SCB_STATUS,SCSTAT_LOAD
	jz	sh2			; (it's gone)
	push	ax
	mov	al,[bx].SCB_SFHERR
	call	sfh_context
	cmp	ax,si			; does it have the same console?
	pop	ax
	jne	sh2			; no
	loop	sh1			; yes, so check its parent, too
	jmp	short sh3
sh2:	xchg	bx,ax			; BX -> session
sh3:	mov	al,[bx].SCB_NUM
	mov	ah,0
	inc	ax
	mov	[bp].REG_BX,ax
	ret
ENDPROC	ses_home

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; item_query
;
; utl_qryscb jumps here first, for the queries (REG_AL = 3 and up) that
; aren't about a session; the rest go back to it (qry_ses).
;
; Inputs:
;	AL, CL, and REG_ES:REG_DI as utl_qryscb has them
;
; Outputs:
;	On success, carry clear, and the caller's buffer is filled
;	With REG_AL = 5, REG_SI:REG_DX = the driver's size (in bytes), and
;	the number after the last driver's is DOS's own, which has no name
;	(the caller's buffer starts with a zero)
;	With REG_AL = 6, REG_CX = zero if the drive's disk is ready, or the
;	error code if not (eg, ERR_NOTREADY), REG_SI:REG_DX = the disk's
;	size (in K), REG_AX = its cluster size (in bytes), REG_BH = its FAT
;	type (12, 16, or 32, or zero if it doesn't have a FAT), and REG_BL =
;	the drive's type, if its driver has one (see ddfdd_ioctl), or zero
;	(if the disk isn't ready, REG_AX and REG_BH mean nothing)
;	With REG_AL = 7 (BDOS32 only), REG_SI:REG_DX = the drive's available
;	clusters, and REG_AX = its cluster size (in bytes); the buffer isn't
;	used, and REG_BX and REG_CX mean nothing
;	On failure, carry set, AX = error code (ie, no such file, library,
;	driver, or drive)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	utl_qryscb
;
DEFPROC	item_query,DOS
	ASSUMES	<DS,DOS>,<ES,DOS>
	cmp	cl,-1			; the system's SYSINFO (any AL)?
	je	iq0			; yes
	cmp	al,3			; a file, library, or driver?
	jae	iq1			; yes
iq0:	jmp	qry_ses
iq1:	LOCK_SCB
	cmp	al,3			; a file?
	jne	iq4			; no, a library
;
; An SFB that isn't open has no references (FI_REFS is zero).
;
	les	di,dword ptr [bp].REG_DI; ES:DI -> the caller's buffer
	ASSUME	ES:NOTHING
	mov	al,size SFB
	mul	cl
	add	ax,[sfb_table]._OFF
	xchg	si,ax			; SI -> SFB
	cmp	si,[sfb_table]._SEG	; is there one?
	jae	iq8			; no
	ASSERT	FI_REFS,EQ,SFB_REFS
	ASSERT	FI_MODE,EQ,SFB_MODE
	ASSERT	FI_FCB,EQ,<SFB_REFS + 1>
	mov	al,[si].SFB_FLAGS
	mov	cx,FI_FCB
	rep	movsb
	and	al,SFBF_FCB
	stosb				; FI_FCB (and carry is clear)
	jmp	short iq9
;
; Only protected mode has libraries, and keeps nelib.asm (see set_fault).
;
iq4:	cmp	al,5			; a driver?
	je	iqd			; yes
	jb	iq4a			; no, a library
	jmp	iqv			; no, a drive
iq4a:	mov	bl,cl
	call	mem_pmode		; protected mode?
	jnc	iq8			; no
	les	di,dword ptr [bp].REG_DI; ES:DI -> the caller's buffer
	mov	cl,bl
	mov	ch,0			; CX = library #
	mov	si,offset ne_mods
iq5:	mov	ax,[si]			; AX = the next one's record
	test	ax,ax			; is there one?
	jz	iq7			; no
	mov	ds,ax
	ASSUME	DS:NOTHING
	sub	si,si			; DS:SI -> its NM_NEXT
	ASSERT	NM_NEXT,EQ,0
	dec	cx			; is it the one?
	jns	iq5			; no
	mov	cx,NM_SIZE / 2
	rep	movsw
	mov	ds,cs:[dos_data]	; (carry is still clear)
	jmp	short iq9
iq7:	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
iq8:	mov	ax,ERR_BADHANDLE
	stc
iq9:	UNLOCK_SCB_RET
;
; A driver's number is its position in the driver list (DEVICE= drivers come
; first), and the caller's buffer gets its DDH_NAME (8 characters).
;
	ASSUME	DS:DOS
iqd:	mov	ch,0			; CX = driver #
	lds	si,[dev_head]		; DS:SI -> 1st driver
	ASSUME	DS:NOTHING
iqd1:	cmp	si,-1			; end of the list?
	je	iqd7			; yes
	jcxz	iqd2			; this is the one
	dec	cx
	lds	si,[si]			; on to the next one
	jmp	iqd1
iqd2:	les	di,dword ptr [bp].REG_DI; ES:DI -> the caller's buffer
	push	si
	add	si,DDH_NAME
	mov	cx,size DDH_NAME / 2
	rep	movsw
	pop	si
	test	byte ptr [bp].REG_AL,1	; a drive (whose size is its disk's)?
	jz	iqd8			; yes (and carry is clear)
	call	drv_size		; DX:AX = its size
	mov	[bp].REG_DX,ax
	mov	[bp].REG_SI,dx
	clc
iqd8:	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	jnc	iq9
iqd9:	jmp	iq8
;
; The number after the last driver's is our own: our block has our code and
; data and every table that sysinit built (eg, the buffers and the files).
;
	ASSUME	DS:NOTHING
iqd7:	mov	ds,cs:[dos_data]
	ASSUME	DS:DOS
	test	cx,cx			; the number after the last driver's?
	jnz	iqd9			; no, so there's no such driver
	les	di,dword ptr [bp].REG_DI; ES:DI -> the caller's buffer
	ASSUME	ES:NOTHING
	mov	es:[di],cl		; (no name)
	mov	ax,[dos_len]
	mov	[bp].REG_DX,ax
	mov	[bp].REG_SI,cx		; (and carry is clear)
	jmp	iq9
;
; A drive's number is zero for A:, and the caller gets its driver's name, as
; for a driver, after we check for a disk (with a media check, as any other
; request for the drive would start with), without reporting an error as a
; hard error (see dev_error), since the caller just wants to know.  The size
; is the disk's instead of the driver's: all of its sectors (eg, 360K for a
; 360K diskette), in K, since a large disk has too many bytes to count.
;
; We also ask the driver for the drive's type (see drv_type), which doesn't
; need a disk in the drive.
;
iqv:
	IFDEF	DOS32
	cmp	al,7			; the drive's available clusters?
	jne	iqv0			; no
;
; Function 36h counts them, but it returns only 16-bit values, so the caller
; gets the BPB's own count instead.
;
	mov	dl,cl
	inc	dx			; DL = 1-based drive #
	call	dsk_getinfo		; DI -> the drive's BPB
	jc	iqv0a
	mov	ax,[di].BPB_FREECLNS
	mov	[bp].REG_DX,ax
	mov	ax,[di].BPB_FREECLNS+2
	mov	[bp].REG_SI,ax
	mov	ax,[di].BPB_CLUSBYTES
	mov	[bp].REG_AX,ax		; (carry is still clear)
iqv0a:	jmp	iq9
iqv0:
	ENDIF
	mov	al,size BPBEX
	mul	cl
	mov	si,[bpb_table]._OFF
	add	si,ax			; SI -> the drive's BPB
	cmp	si,[bpb_table]._SEG	; is there one?
	jae	iqd9			; no
	inc	[err_active]		; treat hard errors as FAIL
	mov	dl,cl
	call	get_bpb			; AX = error code if carry set
	dec	[err_active]		; (carry is unchanged)
	jc	iqv1
	sub	ax,ax
iqv1:	push	ax			; (REG_CL is still the drive #)
	IFDEF	DOS32
	mov	ax,[si].BPB_DISKSECS
	mov	dx,[si].BPB_DISKSECS+2	; DX:AX = # of sectors
	ELSE
	sub	dx,dx
	mov	ax,[si].BPB_DISKSECS	; DX:AX = # of sectors
	test	ax,ax			; more than 65535 of them?
	jnz	iqv2			; no
	mov	ax,[si].BPB_LARGESECS.LW
	mov	dx,[si].BPB_LARGESECS.HW
	ENDIF
iqv2:	mov	cl,byte ptr [si].BPB_SECBYTES+1
	shr	dx,1			; CL = 2 if a sector is 512 bytes
	rcr	ax,1			; DX:AX = K if so
iqv3:	shr	cl,1
	cmp	cl,1			; is a sector larger than that?
	jbe	iqv4			; no
	shl	ax,1			; yes, so double the size
	rcl	dx,1
	jmp	iqv3
iqv4:	mov	[bp].REG_DX,ax
	mov	[bp].REG_SI,dx
	les	di,[si].BPB_DEVICE	; ES:DI -> the drive's driver
	mov	al,[bp].REG_CL		; AL = drive #
	call	drv_type		; AX = the drive's type, if any
	sub	cx,cx			; CH = no FAT
	cmp	[si].BPB_FATS,cl	; does the volume have one?
	je	iqv6			; no
	IFDEF	DOS32
	mov	ch,32
	X32	<cmp word ptr [si].BPB_ROOTCLN,0>
	jne	iqv5
	ENDIF
	mov	ch,12
	cmp	[si].BPB_CLUSTERS,CLN_FAT12
	jb	iqv5
	mov	ch,16			; CH = size of a FAT entry (in bits)
iqv5:	mov	cl,al
	xchg	ax,cx			; AH = CH, and AL = the drive's type
iqv6:	mov	[bp].REG_BX,ax
	mov	ax,[si].BPB_CLUSBYTES
	mov	[bp].REG_AX,ax		; (AL is zero, so it's not 5; see iqd2)
	pop	[bp].REG_CX		; zero, or the disk's error code
	lds	si,[si].BPB_DEVICE	; DS:SI -> the drive's driver
	ASSUME	DS:NOTHING
	jmp	iqd2
ENDPROC	item_query

	.286p				; (for LSL, in protected mode only)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; drv_size
;
; Returns the memory that a driver keeps.  In protected mode, that's the limit
; of its selector (+1), which devinit fits to what the driver keeps (see
; fit_sels), and a DEVICE= driver's alias covers its block.  In real mode, a
; DEVICE= driver has a block that owns itself (see load_devices), and any
; other driver ends where the next one in the list begins, or where DOS does,
; since devinit puts them in memory order, followed by DOS.  Either way, we
; add every other block that the driver's data segment (or selector) owns
; (eg, a RAM disk's memory).
;
; Inputs:
;	DS:SI -> driver (DS = its segment or selector)
;
; Outputs:
;	DX:AX = size (in bytes)
;
; Modifies:
;	AX, BX, DX, ES
;
; Called by:
;	item_query
;
DEFPROC	drv_size,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	mov	bx,ds			; BX = segment (or selector)
	call	mem_pmode		; protected mode?
	jnc	ds2			; no
	lsl	ax,bx			; AX = limit
	sub	dx,dx
	add	ax,1
	adc	dx,dx			; DX:AX = size
	jmp	short ds4
ds2:	lea	ax,[bx-1]
	mov	es,ax			; ES:0 -> its MCB, if any
	mov	ax,es:[MCB_PARAS]
	cmp	es:[MCB_OWNER],bx	; does the block own itself?
	je	ds3			; yes, so AX = its size
	mov	ax,cs			; AX = DOS (after the last driver)
	cmp	[si].DDH_NEXT_OFF,-1	; is this the last one?
	je	ds2a			; yes
	mov	ax,[si].DDH_NEXT_SEG
ds2a:	sub	ax,bx			; AX = # of paragraphs
ds3:	mov	dx,16
	mul	dx			; DX:AX = size (in bytes)
ds4:	push	cx
	push	di
	mov	cx,[si].DDH_DATA	; CX = owner of the driver's blocks
	cmp	cx,MCBOWNER_SYSTEM	; a real owner (not free or system)?
	jbe	ds9			; no
	mov	es,cs:[dos_data]
	mov	di,offset pmb_buf	; ES:DI -> PMB buffer
	sub	bx,bx			; BX = PMB #
ds5:	call	mem_pmb
	jc	ds9			; no more
	cmp	es:[di].PMB_OWNER,cx	; is the block the driver's?
	jne	ds6			; no
	cmp	es:[di].PMB_SEL,cx	; and not the driver itself?
	je	ds6			; no
	add	ax,es:[di].PMB_LEN.LW
	adc	dx,es:[di].PMB_LEN.HW
ds6:	inc	bx
	jmp	ds5
ds9:	pop	di
	pop	cx
	ret
ENDPROC	drv_size

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; keep_code
;
; Frees a program's blocks (see mcb_free_all), except any code that another
; program is still using.
;
; In real mode, the first copy of a program with shared code (see COMHEAP) has
; the code in its PSP block, so if another copy is still using it (ie, has it
; in PSP_START), that block stays, with a zero PSP_TERMCALL, until the last
; copy ends.  It still owns itself, so that new copies can use it, too (see
; mcb_findpsp).  In protected mode, the code has a block of its own (see
; r3_share).
;
; Inputs:
;	BX = owner (PSP)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, DX
;
; Called by:
;	mcb_free_all
;
DEFPROC	keep_code,DOS
	ASSUME	DS:NOTHING, ES:NOTHING
	push	cx
	call	mem_pmode		; protected mode?
	pop	cx
	jnc	kc0			; no
	jmp	free_own
kc0:	push	cx
	push	si
	push	di
	push	es
	xchg	ax,bx			; AX = owner
	mov	es,ax
	mov	si,es:[PSP_START]._SEG	; SI = its code segment
	mov	es,cs:[dos_data]
	ASSUME	ES:DOS
	inc	es:[scb_locked]		; LOCK_SCB (through ES)
	mov	di,offset pmb_buf	; ES:DI -> PMB buffer
	ASSUME	ES:NOTHING
	sub	bx,bx			; BX = PMB #
kc1:	call	mem_pmb
	jc	kc2			; no more
	inc	bx
	mov	cx,es:[di].PMB_SEL
	jcxz	kc1			; (no segment)
	cmp	cx,es:[di].PMB_OWNER	; is it a program's PSP block?
	jne	kc1			; no
	cmp	cx,ax			; ours?
	je	kc1			; yes
	cmp	cx,si			; or the one with the code?
	je	kc1			; yes
	mov	es,cx
	cmp	es:[PSP_START]._SEG,si	; is that program using the code?
	mov	es,cs:[dos_data]
	jne	kc1			; no
	cmp	ax,si			; yes, but is the code in our block?
	jne	kc3			; no
	mov	es,ax
	mov	es:[PSP_TERMCALL],0
	dec	ax
	mov	es,ax			; ES -> our block's MCB
	mov	es:[MCB_OWNER],ax	; (an owner with no other blocks)
	inc	ax
	xchg	bx,ax
	call	free_own		; free our other blocks
	inc	es:[MCB_OWNER]		; and that one owns itself again
	jmp	short kc4
kc2:	xchg	bx,ax
	call	free_own
	mov	es,si
	cmp	es:[PSP_TERMCALL],0	; did the code's own program end first?
	jne	kc4			; no
	xchg	ax,si			; yes, and now no one's using it
kc3:	xchg	bx,ax
	call	free_own
kc4:	pop	es
	pop	di
	pop	si
	pop	cx
	UNLOCK_SCB_RET
ENDPROC	keep_code

DOS	ends

	end
