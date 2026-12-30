;
; BASIC-DOS Session Manager Library
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The session manager's system calls, for Microsoft C's small model
; (see INC\SM.H for their C declarations).  Ring 3 code can't call the BIOS
; (its interrupts have DPL 0 gates; see CPU_SETSTACK), so the console's IOCTLs
; set the mode, and SM draws with GFX.DLL's functions.
;
	include	macros.inc
	DOSFUNC equ 1
	DOSFFB equ 1
	DOSPSP equ 1
	include	dosapi.inc
	include	devapi.inc
	include	sm.inc

	.286p

_TEXT	segment	byte public 'CODE'
_TEXT	ends
	extrn	__psp:word
_DATA	segment	word public 'DATA'
_DATA	ends
_BSS	segment	word public 'BSS'
_BSS	ends

DGROUP	group	_DATA,_BSS

_TEXT	segment
	assume	cs:_TEXT,ds:DGROUP

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_sysinfo(void *buf)
;
; Fills buf with the system's SYSINFO (see DOS_UTL_QRYSCB), and returns 0,
; or -1 if it can't.
;
	public	_sm_sysinfo
_sm_sysinfo proc near
	mov	bx,sp
	mov	bx,[bx+2]		; BX -> buf
	mov	cl,-1
	call	qry
	sbb	ax,ax			; AX = 0, or -1
	ret
_sm_sysinfo endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_version(int *cx)
;
; Returns the BASIC-DOS version (major # in the LO byte, minor # in the HI
; byte), and in cx, its revision letter, if any (HI), and whether it's a DEBUG
; build (bit 0) (see DOS_MSC_GETVER).
;
	public	_sm_version
_sm_version proc near
	mov	ah,DOS_MSC_GETVER
	int	21h
	mov	bx,sp
	mov	bx,[bx+2]
	mov	[bx],cx
	ret
_sm_version endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_qryscb(int n, char *names, long *mem)
;
; Returns the PSP of session n's program, with its 8-character name, and
; that of the BAS or BAT file it's running (zeros if none), in names, and its
; memory (in bytes) in mem; or 0 if there's no such session or program, or if
; it uses another session's console (see DOS_UTL_QRYSCB).
;
	public	_sm_qryscb
_sm_qryscb proc near
	push	bp
	mov	bp,sp
	mov	cl,[bp+4]
	mov	bx,[bp+6]		; BX -> names
	call	qry
	jc	qs8
	dec	bx
	cmp	bl,[bp+4]		; is the console its own?
	jne	qs8			; no
	mov	bx,[bp+8]
	mov	[bx],dx
	mov	[bx+2],cx
	jmp	short qs9
qs8:	sub	ax,ax
qs9:	pop	bp
	ret
_sm_qryscb endp

;
; QRY calls DOS_UTL_QRYSCB with CL and DS:BX -> buffer (16 bytes for a
; session's names), returning AX, BX, and CX:DX (or carry set).
;
qry	proc	near
	push	si
	push	di
	push	es
	push	ds
	pop	es
	mov	di,bx			; ES:DI -> buffer
	mov	ax,(DOS_UTL_QRYSCB SHL 8) OR 1 ; (for a 16-byte buffer)
	int	INT_DOSUTIL
	mov	cx,si			; CX:DX = memory
	pop	es
	pop	di
	pop	si
	ret
qry	endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_getcsn(void)
;
; Returns the current session # (see DOS_UTL_GETCSN).
;
	public	_sm_getcsn
_sm_getcsn proc near
	mov	ah,DOS_UTL_GETCSN
	int	INT_DOSUTIL
	mov	al,cl
	mov	ah,0
	ret
_sm_getcsn endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_isshell(void)
;
; Returns non-zero if we're the SHELL of a session that sysinit loaded (see
; PSP_SHELL), whose exit would close the session.
;
	public	_sm_isshell
_sm_isshell proc near
	mov	es,[__psp]
	mov	al,es:[PSP_SHELL]
	cbw				; (it's 0 or 1)
	ret
_sm_isshell endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_sysdrive(void)
;
; Returns the letter of the system drive, where COMMAND.COM is (see
; DOS_MSC_GETPCH).
;
	public	_sm_sysdrive
_sm_sysdrive proc near
	mov	ax,DOS_MSC_GETPCH
	int	21h			; DH = system drive
	mov	al,dh
	cbw
	ret
_sm_sysdrive endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_getmode(int cl)
;
; Returns what IOCTL_GETMODE returns in DX for STDOUT's console (CL = 0 for
; its video mode, 1 for its video memory selector), or -1 if it can't.
;
	public	_sm_getmode
_sm_getmode proc near
	mov	bx,sp
	mov	cl,[bx+2]
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_GETMODE
	mov	bx,STDOUT
	int	21h
	xchg	ax,dx
	jnc	gm9
	mov	ax,-1
gm9:	ret
_sm_getmode endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_setmode(int mode)
;
; Sets STDOUT's console to a video mode (IOCTL_SETMODE, since ring 3 can't
; call the BIOS), and returns 0, or -1 if its adapter doesn't have the mode.
;
	public	_sm_setmode
_sm_setmode proc near
	mov	bx,sp
	mov	cl,[bx+2]
	mov	ch,0			; (the mode's usual rows)
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETMODE
	mov	bx,STDOUT
	int	21h
	sbb	ax,ax
	ret
_sm_setmode endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_mouse(int fn, int *bx, int *cx, int *dx)
;
; Calls the mouse driver (INT_MOUSE) with AX = fn and the BX, CX, and DX
; that the pointers point to, which get the driver's BX, CX, and DX; returns
; the driver's AX.
;
	public	_sm_mouse
_sm_mouse proc near
	push	bp
	mov	bp,sp
	push	si
	push	di
	mov	si,[bp+6]
	mov	bx,[si]
	mov	si,[bp+8]
	mov	cx,[si]
	mov	si,[bp+10]
	mov	dx,[si]
	mov	ax,[bp+4]
	int	INT_MOUSE
	mov	si,[bp+6]
	mov	[si],bx
	mov	si,[bp+8]
	mov	[si],cx
	mov	si,[bp+10]
	mov	[si],dx
	pop	di
	pop	si
	pop	bp
	ret
_sm_mouse endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_key(void)
;
; Returns the next key from STDIN (0 for an extended key, whose scan code is
; the next "key"), or -1 if there's none (DOS function 06h).
;
	public	_sm_key
_sm_key	proc	near
	mov	ah,06h
	mov	dl,0FFh
	int	21h
	mov	ah,0
	jnz	ky9
	mov	ax,-1
ky9:	ret
_sm_key	endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; void sm_sleep(int ms)
;
	public	_sm_sleep
_sm_sleep proc near
	mov	bx,sp
	mov	dx,[bx+2]
	sub	cx,cx			; CX:DX = milliseconds
	mov	ah,DOS_UTL_SLEEP
	int	INT_DOSUTIL
	ret
_sm_sleep endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_tick(void)
;
; Returns the seconds (HI) and hundredths (LO) of the time of day, which
; change with each timer tick (about 18 times a second).
;
	public	_sm_tick
_sm_tick proc near
	mov	ah,DOS_MSC_GETTIME
	int	21h
	xchg	ax,dx
	ret
_sm_tick endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_open(char *name)
;
; Opens a device for writing (eg, "@2", session 2's console, which can't be
; opened for reading), and returns its handle, or -1 if it can't.
;
	public	_sm_open
_sm_open proc	near
	mov	bx,sp
	mov	dx,[bx+2]		; DS:DX -> name
	mov	ax,DOS_HDL_OPENWO
	int	21h
	jnc	op9
	mov	ax,-1
op9:	ret
_sm_open endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; void sm_close(int h)
;
	public	_sm_close
_sm_close proc	near
	mov	bx,sp
	mov	bx,[bx+2]
	mov	ah,DOS_HDL_CLOSE
	int	21h
	ret
_sm_close endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_haskeys(int h)
;
; Returns 1 if the console that handle h opened has the keyboard (see
; GETWINDOW), or 0 if not.
;
	public	_sm_haskeys
_sm_haskeys proc near
	mov	bx,sp
	mov	bx,[bx+2]
	mov	cx,(GETWINDOW SHL 8) OR SETKEYS_WINDOW
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETKEYS
	int	21h
	mov	al,dh
	mov	ah,0
	jnc	hk9
	mov	al,ah
hk9:	ret
_sm_haskeys endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_setkeys(int h)
;
; Gives the console that handle h opened the keyboard, without the screen
; (or for the console on the screen, takes it back; see SETKEYS_FOCUS), and
; returns 0, or -1 if it can't.
;
	public	_sm_setkeys
_sm_setkeys proc near
	mov	bx,sp
	mov	bx,[bx+2]
	mov	cl,SETKEYS_FOCUS
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETKEYS
	int	21h
	sbb	ax,ax
	ret
_sm_setkeys endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_trapkeys(int n, int *keys)
;
; If n is nonzero, has STDOUT's console trap n keys, each one a scan code
; (LO) and SHIFT states (HI), or zero for none (see IOCTL_TRAPKEYS); returns
; the number of a trapped key that was pressed (1 for the first), or 0.
;
	public	_sm_trapkeys
_sm_trapkeys proc near
	push	bp
	mov	bp,sp
	push	si
	mov	cx,[bp+4]
	mov	si,[bp+6]		; DS:SI -> keys
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_TRAPKEYS
	mov	bx,STDOUT
	int	21h
	xchg	ax,dx
	jnc	tr9
	sub	ax,ax
tr9:	pop	si
	pop	bp
	ret
_sm_trapkeys endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_find(char *spec, char *ffb, int next)
;
; Finds the first file that matches spec (or if next is nonzero, the next
; one), with its name in the FFB at ffb (FFB_NAME), and returns 0, or -1 if
; there are no more.
;
	public	_sm_find
_sm_find proc	near
	push	bp
	mov	bp,sp
	mov	dx,[bp+6]		; DS:DX -> FFB
	mov	ah,DOS_DSK_SETDTA
	int	21h
	mov	dx,[bp+4]		; DS:DX -> spec
	sub	cx,cx			; CX = 0 (no hidden or system files)
	mov	ah,DOS_DSK_FFIRST
	cmp	[bp+8],cx		; the first?
	je	fd1			; yes
	mov	ah,DOS_DSK_FNEXT
fd1:	int	21h
	sbb	ax,ax
	pop	bp
	ret
_sm_find endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_start(char *con, char *cmdline)
;
; Opens a new console (con, eg, "CON:40,25,0,2,0"; see ddvkd_open), loads a
; program into a new session on it (cmdline is the entire command line, as
; for DOS_UTL_LOAD), and starts it, as START does, and returns the session #,
; or the negative of an error code if it can't.
;
	public	_sm_start
_sm_start proc	near
	push	bp
	mov	bp,sp
	push	si
	push	di
	mov	dx,[bp+4]		; DS:DX -> con
	mov	ax,DOS_HDL_OPENRW
	int	21h			; AX = handle
	jc	ss9
	xchg	si,ax			; SI = handle
	mov	es,[__psp]
	mov	al,es:[PSP_PFT][si]	; AL = its SFH
	mov	dx,word ptr es:[PSP_PFT][STDAUX]
	push	ss
	pop	es
	sub	sp,size SPB
	mov	di,sp			; ES:DI -> SPB on the stack
	mov	bx,di
	cld
	push	ax
	sub	ax,ax
	stosw				; SPB_ENVSEG <- 0
	mov	ax,[bp+6]
	stosw				; SPB_CMDLINE._OFF
	mov	ax,ds
	stosw				; SPB_CMDLINE._SEG
	pop	ax
	stosb				; SPB_SFHIN
	stosb				; SPB_SFHOUT
	stosb				; SPB_SFHERR
	xchg	ax,dx
	stosw				; SPB_SFHAUX and SPB_SFHPRN
	sub	cx,cx			; CH = 0 (no programs follow)
	mov	ax,(DOS_UTL_LOAD SHL 8) OR 1
	int	INT_DOSUTIL		; load it (CL = its session #)
	jc	ss8
	push	cx
	mov	ah,DOS_UTL_START
	int	INT_DOSUTIL		; start the session (CL)
	pop	ax
	mov	ah,0			; AX = the session #
ss8:	lea	sp,[bx + size SPB]
	pushf
	push	ax
	mov	bx,si
	mov	ah,DOS_HDL_CLOSE
	int	21h			; close our handle for the console
	pop	ax
	popf
ss9:	jnc	ss10
	neg	ax			; AX = -error code
ss10:	pop	di
	pop	si
	pop	bp
	ret
_sm_start endp

_TEXT	ends

	end
