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
; (see INC\SM.H for their C declarations).  SM runs in real mode, too, so it
; uses only 8086 instructions, and since ring 3 code can't call the BIOS, it
; draws with DOS and the console's IOCTLs (see sm_ioctl) in either mode.
;
	include	macros.inc
	DOSFUNC equ 1
	DOSFFB equ 1
	DOSPSP equ 1
	include	dosapi.inc
	include	devapi.inc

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
	DEFLBL	qry0,near
	push	si
	push	di
	call	qry
	pop	di
	pop	si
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
; int sm_qryscb(int n, struct sesinfo *info)
;
; Returns the PSP of session n's program, with facts about the session in info
; (see INC\SM.H), whose names are zeros if none; or 0 if there's no such
; session or program, or if it uses another session's console (see
; DOS_UTL_QRYSCB).
;
	public	_sm_qryscb
_sm_qryscb proc near
	push	bp
	mov	bp,sp
	push	si
	push	di
	mov	cl,[bp+4]
	mov	bx,[bp+6]		; BX -> info
	mov	al,1			; (for 16 bytes of names)
	call	qry
	jc	qs8
	dec	bx
	cmp	bl,[bp+4]		; is the console its own?
	jne	qs8			; no
	mov	[di+18],ch		; info->waiting (see WAITID_MODE)
	add	dx,1023
	adc	si,0			; (round up to the next K, like START)
	mov	cl,10
	shr	dx,cl
	mov	cl,6
	shl	si,cl
	or	dx,si
	mov	[di+16],dx		; info->kb
	jmp	short qs9
qs8:	sub	ax,ax
qs9:	pop	di
	pop	si
	pop	bp
	ret
_sm_qryscb endp

;
; QRY calls DOS_UTL_QRYSCB with AL, CL, and DS:BX -> buffer, returning what it
; does (and DI -> buffer).
;
qry	proc	near
	push	ds
	pop	es
	mov	di,bx			; ES:DI -> buffer
	mov	ah,DOS_UTL_QRYSCB
	int	INT_DOSUTIL
	ret
qry	endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unsigned sm_memfree(void)
;
; Returns the total size of DOS's free memory blocks, in K (see
; DOS_UTL_QRYMEM), which is what FRE(0) and MEM add up.
;
	public	_sm_memfree
_sm_memfree proc near
	push	bp
	push	si
	push	di
	sub	cx,cx			; CX = free block #
	mov	di,cx
	mov	bp,cx			; BP:DI = total size
mf1:	push	di
	mov	dl,1			; DL = 1 (free blocks)
	mov	ah,DOS_UTL_QRYMEM
	int	INT_DOSUTIL		; SI:DX = its size (modifies ES:DI)
	pop	di
	jc	mf8			; no more
	add	di,dx
	adc	bp,si
	inc	cx
	jmp	mf1
mf8:	mov	ax,di
	mov	dx,bp
	mov	cl,10
	shr	ax,cl
	mov	cl,6
	shl	dx,cl
	or	ax,dx			; AX = BP:DI / 1024
	pop	di
	pop	si
	pop	bp
	ret
_sm_memfree endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_fileinfo(int h, char *buf)
;
; Fills buf with the FILEINFO (see QUERY.INC) of the file or device that
; handle h opened, which starts with its name, and returns 0, or -1 if it
; can't.
;
	public	_sm_fileinfo
_sm_fileinfo proc near
	mov	bx,sp
	push	[bx+4]
	mov	bx,[bx+2]		; BX = handle
	mov	es,[__psp]
	mov	cl,es:[PSP_PFT][bx]	; CL = its SFH
	pop	bx			; BX -> buf
	mov	al,3			; (for a FILEINFO)
	jmp	qry0
_sm_fileinfo endp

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
; int sm_switchar(void)
;
; Returns the switch character (see DOS_MSC_GETSWC).
;
	public	_sm_switchar
_sm_switchar proc near
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch character
	mov	al,dl
	cbw
	ret
_sm_switchar endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; int sm_ioctl(int h, int fn, int cx, int dx)
;
; Sends an IOCTL (IOCTL_*, with CX and DX) to the console that handle h
; opened, and returns DX, or -1 if it fails.
;
	public	_sm_ioctl
_sm_ioctl proc near
	push	bp
	mov	bp,sp
	mov	bx,[bp+4]
	mov	al,[bp+6]
	mov	cx,[bp+8]
	mov	dx,[bp+10]
	mov	ah,DOS_HDL_IOCTL
	int	21h
	xchg	ax,dx
	jnc	io9
	mov	ax,-1
io9:	pop	bp
	ret
_sm_ioctl endp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; void sm_print(char *s)
;
; Writes a string to STDOUT at the cursor.
;
	public	_sm_print
_sm_print proc near
	mov	bx,sp
	mov	bx,[bx+2]
	mov	dx,bx			; DS:DX -> string
	dec	bx
pr1:	inc	bx
	cmp	byte ptr [bx],0
	jne	pr1
	sub	bx,dx
	mov	cx,bx			; CX = its length
	mov	bx,STDOUT
	mov	ah,DOS_HDL_WRITE
	int	21h
	ret
_sm_print endp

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
; unsigned sm_ticks(void)
;
; Returns the low word of the BIOS tick count (see DOS_UTL_GETTIME).
;
	public	_sm_ticks
_sm_ticks proc near
	mov	ax,(DOS_UTL_GETTIME SHL 8) OR 1
	int	INT_DOSUTIL
	ret
_sm_ticks endp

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
; Opens a new console (con, eg, "CON:80,25,0,2,1"; see ddvkd_open), loads a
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
