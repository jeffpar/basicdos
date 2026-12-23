;
; BASIC-DOS Protected-Mode Utility Functions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Only protected mode needs this code, so it follows dos_fault, in the part of
; the kernel's resident code that real mode doesn't keep (see set_fault, which
; installs these functions, and utl_segself, which real mode uses instead).
;
	DOSPSP equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	8086.inc
	include	devapi.inc
	include	dos.inc
	include	dosapi.inc
	include	sm.inc

DOS	segment word public 'CODE'

	EXTWORD	<scb_active,r3_stseg,r3_sfbtab>
	EXTLONG	<sfb_table>
	EXTNEAR	<utl_lock,utl_unlock,utl_wait,utl_endwait,utl_hotkey>
	EXTNEAR	<utl_hprintf,hdl_ioctl,r3_chkstk,r3_chkrd,r3_gpcall>
	EXTNEAR	<hdl_open,hdl_create,hdl_close,hdl_seek,hdl_dup,hdl_time>
	EXTNEAR	<get_psp>

	.286p

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_ulock (AH = 1Dh)
;
; With ring 3 programs, set_fault puts these in UTILTBL, in place of the
; functions they name, which are for drivers and the kernel: a lock stops every
; other session, an end of wait or hotkey affects them, and an SFH could be any
; session's file.  So a ring 3 caller gets ERR_ACCDENIED.  Its r3_uunlock,
; r3_uwait, r3_uendwait, r3_uhotkey, and r3_uhprintf entries stand in for
; utl_unlock, utl_wait, utl_endwait, utl_hotkey, and utl_hprintf the same
; way, as r3_ulock does for utl_lock.
;
; Inputs:
;	As for the function named
;
; Outputs:
;	As for the function named, or for a ring 3 caller, carry set and
;	REG_AX = ERR_ACCDENIED
;
; Modifies:
;	SI, and as for the function named
;
; Called by:
;	r3_funcs (set_fault's table for UTILTBL; also via r3_uendwait, via
;	r3_uhotkey, via r3_uhprintf, via r3_uunlock, via r3_uwait)
;
	ASSUME	DS:DOS
DEFPROC	r3_ulock,DOS
	mov	si,offset utl_lock
	jmp	short ud1
	DEFLBL	r3_uunlock,near
	mov	si,offset utl_unlock
	jmp	short ud1
	DEFLBL	r3_uwait,near
	mov	si,offset utl_wait
	jmp	short ud1
	DEFLBL	r3_uendwait,near
	mov	si,offset utl_endwait
	jmp	short ud1
	DEFLBL	r3_uhotkey,near
	mov	si,offset utl_hotkey
	jmp	short ud1
	DEFLBL	r3_uhprintf,near
	mov	si,offset utl_hprintf
ud1:	test	byte ptr [bp].REG_CS,3	; a ring 3 caller?
	jnz	ud8			; yes
	jmp	si
ud8:	and	[bp].REG_FL,NOT FL_CARRY
	mov	ax,ERR_ACCDENIED
	mov	[bp].REG_AX,ax
	stc
	ret
ENDPROC	r3_ulock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_ioctl (REG_AH = 44h)
;
; With ring 3 programs, set_fault puts this in FUNCTBL, in place of hdl_ioctl:
; a driver uses the data at REG_DS:REG_SI directly, and a fault in a driver is
; fatal, so before a ring 3 caller's IOCTL reaches one, all of the data that
; the driver could use has to be in the caller's memory (see r3_read).  A
; length of zero still counts as one byte, since a driver may store a result
; regardless.
;
; Inputs:
;	As for hdl_ioctl
;
; Outputs:
;	As for hdl_ioctl, or for a ring 3 caller's handle that its session may
;	not use, carry set and REG_AX = ERR_BADHANDLE
;
; Modifies:
;	As for hdl_ioctl
;
; Called by:
;	r3_funcs (set_fault's table for FUNCTBL)
;
	ASSUME	DS:DOS
DEFPROC	r3_ioctl,DOS
	test	byte ptr [bp].REG_CS,3	; a ring 3 caller?
	jz	ri9			; no
	pusha
	mov	bx,[bp].REG_BX
	call	r3_pfhok		; may it use the handle?
	jnc	ri1			; yes
	popa
	jmp	rh7
ri8:	popa
ri9:	jmp	hdl_ioctl
ri1:	mov	cx,[bp].REG_CX		; CX = # of bytes, for most of them
	sub	bx,bx			; BX = 0 (it will write the data)
	cmp	al,IOCTL_RCVCDATA
	je	ri2
	cmp	al,IOCTL_GETPART
	je	ri2
	cmp	al,IOCTL_GETFPU
	jne	ri0
	mov	cx,4			; (a far pointer)
	jmp	short ri2
ri0:	inc	bx			; BX = 1 (it will read the data)
	cmp	al,IOCTL_TRAPKEYS
	jne	ri0a
	add	cx,cx			; (words)
	jmp	short ri2
ri0a:	cmp	al,IOCTL_SETPARMS
	je	ri2
	cmp	al,IOCTL_SETPART
	je	ri2
	cmp	al,IOCTL_SETFONT
	jne	ri0b
	jcxz	ri8			; (the adapter's own font has no data)
	jmp	short ri2
ri0b:	cmp	al,IOCTL_GETLEN
	jne	ri6
	mov	ch,0			; (just CL)
ri2:	cmp	cx,1
	adc	cx,0			; (0 becomes 1)
	mov	dx,[bp].REG_DS
	mov	di,[bp].REG_SI		; DX:DI -> data
	test	bx,bx			; will it read the data?
	jnz	ri3			; yes
	call	r3_chkstk		; can it write the data?
	jmp	short ri4
ri3:	call	r3_chkrd		; can it read the data?
ri4:	jnc	ri8			; yes
ri5:	jmp	r3_gpcall
;
; VKD$ will call the code at REG_DS:REG_SI at ring 0 for WINDOW_TEXT, so it
; has to be a library's (ie, conforming code that isn't in the LDT); any other
; IOCTL doesn't use the data.
;
ri6:	cmp	al,IOCTL_SETKEYS
	jne	ri7
	test	cl,SETKEYS_WINDOW
	jz	ri8
	cmp	ch,GETWINDOW		; just a query?
	je	ri8			; yes
	test	ch,WINDOW_TEXT
	jz	ri8
	mov	dx,[bp].REG_DS
	test	dl,4			; an LDT selector?
	jnz	ri5			; yes
	lar	ax,dx
	jnz	ri5
	and	ah,9Ch
	cmp	ah,9Ch			; present, conforming code?
	jne	ri5			; no
	jmp	ri8
;
; With DRAW_GFX, the data is WGFX, which can have the address of more data,
; and since VKD$ can get the caller's selector for that from WGFX, it has to be
; one that the caller could use.
;
ri7:	cmp	al,IOCTL_GETCHAR
	jne	ri7a
	cmp	ch,DRAW_GFX
	je	ri7b
ri7a:	jmp	ri8
ri7b:	mov	cx,size WGFX
	mov	dx,[bp].REG_DS
	mov	di,[bp].REG_SI
	call	r3_chkstk		; can we write it, too?
	jc	ri7c			; no
	push	ds
	mov	ds,dx
	ASSUME	DS:NOTHING
	or	[di].WG_DATA._SEG,3	; (its RPL is the caller's)
	mov	cx,[di].WG_LEN
	mov	dx,[di].WG_DATA._SEG
	mov	di,[di].WG_DATA._OFF
	pop	ds
	ASSUME	DS:DOS
	jcxz	ri7a			; (there's no more)
	call	r3_chkstk		; can it read and write the data?
	jnc	ri7a			; yes
ri7c:	jmp	r3_gpcall
ENDPROC	r3_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_close (REG_AH = 3Eh)
;
; With ring 3 programs, set_fault puts these in FUNCTBL, in place of the
; functions they name: a program can write anything in its PSP_PFT, so a ring 3
; caller's handle has to lead to an SFB that its session may use (see
; r3_sfhok).  Its r3_seek (REG_AH = 42h), r3_dup (REG_AH = 45h), and r3_time
; (REG_AH = 57h) entries stand in for hdl_seek, hdl_dup, and hdl_time the
; same way, as r3_close does for hdl_close; its rh7 entry (used by r3_ioctl)
; returns ERR_BADHANDLE.
;
; Inputs:
;	As for the function named
;
; Outputs:
;	As for the function named, or for a ring 3 caller's handle that its
;	session may not use, carry set and REG_AX = ERR_BADHANDLE
;
; Modifies:
;	SI, and as for the function named
;
; Called by:
;	r3_funcs (set_fault's table for FUNCTBL; also via r3_dup, via r3_seek,
;	via r3_time), r3_ioctl (via rh7)
;
	ASSUME	DS:DOS
DEFPROC	r3_close,DOS
	mov	si,offset hdl_close
	jmp	short rh1
	DEFLBL	r3_seek,near
	mov	si,offset hdl_seek
	jmp	short rh1
	DEFLBL	r3_dup,near
	mov	si,offset hdl_dup
	jmp	short rh1
	DEFLBL	r3_time,near
	mov	si,offset hdl_time
rh1:	test	byte ptr [bp].REG_CS,3	; a ring 3 caller?
	jz	rh8			; no
	mov	bx,[bp].REG_BX
	call	r3_pfhok		; may it use the handle?
	jnc	rh8			; yes
	DEFLBL	rh7,near
	mov	ax,ERR_BADHANDLE
	mov	[bp].REG_AX,ax
	stc
	ret
rh8:	jmp	si
ENDPROC	r3_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_open (REG_AH = 3Dh)
;
; With ring 3 programs, set_fault puts these in FUNCTBL, in place of hdl_open
; and hdl_create, to record that a ring 3 caller's session may use the SFB that
; it just opened (see r3_sfhok).  Its r3_create (REG_AH = 3Ch) entry does the
; same for hdl_create.
;
; Inputs:
;	As for hdl_open (or hdl_create)
;
; Outputs:
;	As for hdl_open (or hdl_create)
;
; Modifies:
;	AX, BX, CX, SI, DI, ES, and as for hdl_open (or hdl_create)
;
; Called by:
;	r3_funcs (set_fault's table for FUNCTBL; also via r3_create)
;
	ASSUME	DS:DOS
DEFPROC	r3_open,DOS
	mov	si,offset hdl_open
	jmp	short ro1
	DEFLBL	r3_create,near
	mov	si,offset hdl_create
ro1:	test	byte ptr [bp].REG_CS,3	; a ring 3 caller?
	jnz	ro2			; yes
	jmp	si
ro2:	call	si
	ASSUME	DS:NOTHING
	jc	ro9
	call	get_psp
	mov	es,ax
	mov	bx,[bp].REG_AX		; BX = its handle
	mov	al,es:[PSP_PFT][bx]	; AL = its SFH
	call	r3_sfhbit
	or	es:[di+bx],ah		; (and clears carry)
ro9:	ret
ENDPROC	r3_open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_sfhbit
;
; Finds a session's bit in the table that says who may use an SFB (see
; init_sess), for the current session.
;
; Inputs:
;	AL = SFH (which must be valid)
;
; Outputs:
;	ES:DI+BX -> the byte, AH = the bit
;
; Modifies:
;	AX, BX, CX, DI, ES
;
; Called by:
;	r3_open, r3_sfhok
;
DEFPROC	r3_sfhbit,DOS
	ASSUME	DS:NOTHING
	mov	es,cs:[r3_stseg]
	mov	ah,0
	shl	ax,2
	add	ax,cs:[r3_sfbtab]
	xchg	di,ax			; ES:DI -> the SFB's doubleword
	mov	bx,cs:[scb_active]
	mov	al,cs:[bx].SCB_NUM
	mov	cl,al
	and	cl,7
	mov	ah,1
	shl	ah,cl			; AH = the session's bit
	shr	al,3
	mov	bl,al
	mov	bh,0			; BX = the session's byte
	ret
ENDPROC	r3_sfhbit

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_sfhok
;
; Checks that the current session may use an SFB: it's one of the session's
; own SFHs (from its SCB), or the session opened it while it's been open.  A
; session that shares an SFB (eg, a pipe) can still close its references to it,
; but no other session's file or device can be reached.  Anything that isn't an
; SFB is fine here, since the kernel rejects it.
;
; Inputs:
;	AL = SFH
;
; Outputs:
;	Carry clear if so
;
; Modifies:
;	None
;
; Called by:
;	r3_pfhok, r3_pftfix, r3_uload
;
DEFPROC	r3_sfhok,DOS
	ASSUME	DS:NOTHING
	pusha
	push	es
	mov	dl,al			; DL = SFH
	mov	ah,size SFB
	mul	ah
	add	ax,cs:[sfb_table]._OFF
	cmp	ax,cs:[sfb_table]._SEG	; is it an SFB?
	jae	so8			; no
	mov	bx,cs:[scb_active]
	lea	si,[bx].SCB_SFHIN
	mov	cx,5
so1:	cmp	cs:[si],dl		; one of the session's own?
	je	so8			; yes
	inc	si
	loop	so1
	mov	al,dl
	call	r3_sfhbit
	test	es:[di+bx],ah		; has the session opened it?
	jnz	so8			; yes
	stc
	jmp	short so9
so8:	clc
so9:	pop	es
	popa
	ret
ENDPROC	r3_sfhok

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_pfhok
;
; Checks that the current session may use the SFB of a handle in the current
; PSP.
;
; Inputs:
;	BX = handle (PFH)
;
; Outputs:
;	Carry clear if the current session may use its SFB (see r3_sfhok)
;
; Modifies:
;	None
;
; Called by:
;	r3_close, r3_ioctl, r3_read
;
DEFPROC	r3_pfhok,DOS
	ASSUME	DS:NOTHING
	push	ax
	push	ds
	call	get_psp
	jz	ph8			; (the kernel will reject it)
	cmp	bx,size PSP_PFT
	jae	ph8			; (and this, too)
	mov	ds,ax
	mov	al,ds:[PSP_PFT][bx]
	call	r3_sfhok
	jmp	short ph9
ph8:	clc
ph9:	pop	ds
	pop	ax
	ret
ENDPROC	r3_pfhok

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_pftfix
;
; Removes any handle from a PSP's PSP_PFT whose SFB the current session may not
; use (see r3_sfhok), before the kernel copies or closes them.
;
; Inputs:
;	AX = PSP
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	r3_chkterm, r3_exec, r3_pspcopy
;
DEFPROC	r3_pftfix,DOS
	ASSUME	DS:NOTHING
	pusha
	push	es
	mov	es,ax
	mov	di,offset PSP_PFT
	mov	cx,size PSP_PFT
pf1:	mov	al,es:[di]
	call	r3_sfhok
	jnc	pf2
	mov	byte ptr es:[di],SFH_NONE
pf2:	inc	di
	loop	pf1
	pop	es
	popa
	ret
ENDPROC	r3_pftfix

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; r3_sfbfree
;
; With ring 3 programs, sfb_close calls this (through sfb_hook) when an SFB
; closes, since no session may use the next file that it holds, until it opens
; that file itself.
;
; Inputs:
;	BX -> SFB
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	init_sess (sets sfb_hook), through sfb_hook (from sfb_close)
;
DEFPROC	r3_sfbfree,DOS
	ASSUME	DS:NOTHING
	pusha
	push	es
	xchg	ax,bx
	sub	ax,cs:[sfb_table]._OFF
	mov	cl,size SFB
	div	cl			; AL = its SFH
	mov	ah,0
	shl	ax,2
	add	ax,cs:[r3_sfbtab]
	xchg	di,ax			; DI -> its doubleword
	mov	es,cs:[r3_stseg]
	sub	ax,ax
	cld
	stosw
	stosw
	pop	es
	popa
	ret
ENDPROC	r3_sfbfree

DOS	ends

	end
