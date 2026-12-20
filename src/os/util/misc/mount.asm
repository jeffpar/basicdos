;
; BASIC-DOS Mount Utility
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: MOUNT drive: size [sectorsize] [entries] [/E[:max]] [/V]
;        MOUNT drive: file [/R] [/V]
;        MOUNT drive: /D
;
; MOUNT gives a VDISK drive (see VDISK.SYS) a new disk, a RAM disk or a disk
; image, which the rest of the arguments describe as they would on its DEVICE=
; line, or with /D, empties one.  We open the drive's volume for writing,
; which fails if any file on the drive is open (and keeps any from being
; opened), and send its driver IOCTL_SETPARMS with the arguments after the
; drive (or none, for /D), which the driver checks again (see vd_ioctl); its
; result comes back in DX.
;
	DOSPSP equ 1
	DOSFUNC equ 1
	DISKIOCTL equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc

;
; Each switch's bit is 1 SHL its distance from the end of SW_CHARS.
;
SW_E		equ	01h	; /E
SW_D		equ	02h	; /D
SW_V		equ	04h	; /V
SW_R		equ	08h	; /R

CODE    SEGMENT

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; Checks the arguments: a drive (whose letter and colon are then blanked, so
; that the driver sees only the rest), and either a file (any argument that
; isn't all digits) or one to three numbers, and the switches that go with
; them, or /D alone.  Anything else is a usage error (ERR_USAGE, so that
; COMMAND displays our usage).
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None (it exits)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (runs the program)
;
        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	include	chkdos.inc
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	si,PSP_CMDTAIL+1
	sub	bx,bx			; BL = drive letter, BH = switches
	sub	di,di			; DI -> file (none yet)
	sub	bp,bp			; BP = file or numbers (none yet)
m1:	lodsb
	cmp	al,' '			; whitespace?
	je	m1
	cmp	al,9
	je	m1
	cmp	al,CHR_RETURN		; the end?
	je	m4			; yes
	cmp	al,dl			; a switch?
	jne	m3			; no
	call	get_switch
	jmp	m1
;
; An argument that isn't a switch: the drive, if it's the first, and then a
; file or a number.
;
m3:	cmp	byte ptr [si],':'	; a drive letter and colon?
	jne	m3b			; no
	test	bl,bl			; the drive?
	jnz	m3a			; no, a file
	and	al,NOT 20h
	mov	bl,al			; BL = drive letter
	mov	word ptr [si-1],'  '	; (blanked for the driver)
	inc	si
	call	delim
	jmp	m1
m3a:	test	di,di			; a second file?
	jnz	m9			; yes
	test	bp,bp			; after a number?
	jnz	m9			; yes
	lea	di,[si-1]		; DI -> file
m3c:	lodsb
	cmp	al,' '			; the end of the file?
	ja	m3c			; no
	dec	si
	inc	bp			; (so that no number can follow it)
	jmp	m1
;
; An argument of only digits is a number, and anything else is a file.
;
m3b:	dec	si			; SI -> the argument
	call	digits			; does it start with digits?
	je	m3f			; no
	mov	al,[si]
	cmp	al,' '			; and end with them?
	jbe	m3g			; yes
	cmp	al,dl			; (a switch can follow them)
	je	m3g			; yes
m3f:	mov	si,cx
	inc	si			; SI -> the argument's 2nd character
	jmp	m3a
m3g:	test	di,di			; a number after a file?
	jnz	m9			; yes
	inc	bp
	cmp	bp,3			; more than three numbers?
	jbe	m1			; no
m9:	mov	ax,(DOS_PSP_RETURN SHL 8) OR ERR_USAGE
	int	21h			; (COMMAND displays our usage)
;
; There must be a drive, and a file or a number, or /D with neither (and no
; other switch).  /R goes only with a file, and /E only with numbers.
;
m4:	test	bl,bl			; a drive?
	jz	m9			; no
	cmp	bh,SW_D			; /D alone?
	jne	m4a			; no
	test	bp,bp			; with no file or number?
	jz	m4c			; yes
m4a:	test	bp,bp			; a file or a number?
	jz	m9			; no
	test	di,di			; a file?
	mov	al,SW_E OR SW_D		; (not allowed with a file)
	jnz	m4b			; yes
	mov	al,SW_R OR SW_D		; (not allowed with numbers)
m4b:	test	bh,al
	jnz	m9
m4c:	push	bx
	mov	cl,bl
	sub	cl,'A'
	mov	ch,0			; CX = drive #
	push	di
	mov	di,PSP_FCB1		; (a buffer for the driver's name)
	DOSUTIL	QRYSCB,6		; get the drive's driver
	pop	di
	pop	bx
	jc	m4d			; no such drive
	mov	ax,word ptr ds:[PSP_FCB1]
	cmp	ax,'DV'			; VDISK?
	je	m5			; yes
m4d:	jmp	m8
;
; Open the volume for writing, and send IOCTL_SETPARMS.
;
m5:	mov	dx,PSP_FCB2
	mov	si,dx
	mov	[si],bl
	mov	word ptr [si+1],':'	; DS:DX -> "d:"
	mov	ax,DOS_HDL_OPENWO
	int	21h
	jc	m7
	xchg	bx,ax			; BX = handle (and AX = old BX)
	push	ax
	sub	cx,cx			; /D sends nothing
	mov	si,PSP_CMDTAIL+1	; DS:SI -> arguments
	test	ah,SW_D			; /D?
	jnz	m5a			; yes
	mov	cl,ds:[PSP_CMDTAIL]	; no, so send the whole command tail
	test	di,di			; with a file?
	jz	m5a			; no
	call	full_path		; yes, so it needs its full path
m5a:	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_SETPARMS
	int	21h			; DX = result
	jnc	m6
	xchg	dx,ax			; DX = error code
m6:	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	bx			; BL = drive letter
	test	dx,dx			; did it fail?
	jnz	m6a			; yes
	int	20h
;
; Report the failure: VDISK.SYS or the file couldn't be found or loaded.
;
m6a:	mov	si,offset VDISK_SYS
	test	dh,dh			; VDISK.SYS itself?
	jnz	m6b			; yes
	test	di,di			; a file?
	jz	m6b			; no
	mov	si,di			; SI -> file
m6c:	lodsb
	cmp	al,' '
	ja	m6c
	mov	byte ptr [si-1],0	; null-terminate it
	mov	si,di
m6b:	mov	cx,offset FIND_VERB
	cmp	dl,ERR_NOFILE
	je	m6d
	cmp	dl,ERR_NOPATH
	je	m6d
	mov	cx,offset LOAD_VERB
m6d:	mov	dh,0
	EPRINTF	<"Unable to %s %s">,<13,10>,dx,cx,si
	jmp	short m8a
;
; The volume couldn't be opened, so some file on the drive is open.
;
m7:	mov	cx,offset VERB
	test	bh,SW_D			; /D?
	jz	m7a			; no
	mov	cx,offset UN_VERB
m7a:	EPRINTF	<"Cannot %s drive %c: (files are open)">,<13,10>,ax,cx,bx
	jmp	short m8a
m8:	PRINTF	<"Invalid drive",13,10>
m8a:	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; full_path
;
; Copies the arguments to our buffer, with the file's full path (eg, BEPS.IMG
; becomes C:\IMAGES\BEPS.IMG), since the driver needs a drive letter and colon
; to tell a file from a number, and it opens the file with no PSP (so not
; from the current directory).
;
; Inputs:
;	DS:SI -> arguments
;	CX = length of the arguments
;	DS:DI -> file (within the arguments)
;
; Outputs:
;	DS:SI -> arguments (in our buffer)
;	CX = length of the arguments
;	DS:DI -> file (within them)
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	full_path
	push	bx
	mov	bx,si
	add	bx,cx			; BX -> end of the arguments
	mov	cx,di
	sub	cx,si			; CX = length before the file
	mov	di,offset buffer
	rep	movsb			; (and now SI -> file)
	push	di			; save the file's offset in the buffer
	lodsw
	cmp	ah,':'			; does the file start with a drive?
	je	fp1			; yes
	dec	si
	dec	si
	mov	ah,DOS_DSK_GETDRV
	int	21h			; AL = current drive #
	add	al,'A'
	mov	ah,':'
fp1:	stosw
	mov	dl,al
	and	dl,1Fh			; DL = drive # (1 for A:)
	mov	al,[si]
	cmp	al,'\'			; a path from the root?
	je	fp3			; yes
	cmp	al,'/'
	je	fp3			; yes
	mov	al,'\'
	stosb
	push	si
	mov	si,di
	mov	byte ptr [si],0		; (in case the drive doesn't exist)
	mov	ah,DOS_DSK_GETCWD
	int	21h			; current directory to DS:SI
	pop	si
	mov	al,0
fp2:	scasb				; DI -> past the null
	jne	fp2
	dec	di
	cmp	byte ptr [di-1],'\'	; the root directory?
	je	fp3			; yes
	mov	al,'\'
	stosb
fp3:	mov	cx,bx
	sub	cx,si
	rep	movsb			; copy the rest of the arguments
	mov	cx,di
	mov	si,offset buffer	; DS:SI -> arguments
	sub	cx,si			; CX = their length
	pop	di			; DI -> file
	pop	bx
	ret
ENDPROC	full_path

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; digits
;
; Skips any digits.
;
; Inputs:
;	DS:SI -> next character
;
; Outputs:
;	CX -> next character (as it was), DS:SI -> 1st non-digit, and ZF set
;	if there were no digits
;
; Modifies:
;	AL, CX, SI
;
; Called by:
;	main, get_switch
;
DEFPROC	digits
	mov	cx,si
dg1:	lodsb
	sub	al,'0'
	cmp	al,9			; a digit?
	jbe	dg1			; yes
	dec	si
	cmp	si,cx			; any digits?
	ret
ENDPROC	digits

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_switch
;
; Checks a switch (/D, /E[:max], /R, or /V), and adds its bit to BH.
;
; Inputs:
;	DS:SI -> switch letter
;	BH = switches (so far)
;	DL = switch char
;
; Outputs:
;	BH updated, and DS:SI -> past the switch (or it's a usage error)
;
; Modifies:
;	AX, CX, SI
;
; Called by:
;	main
;
DEFPROC	get_switch
	lodsb
	and	al,NOT 20h
	push	di
	mov	di,offset SW_CHARS
	mov	cx,SW_COUNT
	repne	scasb
	pop	di
	jne	dl9			; not one of ours
	mov	ah,1
	shl	ah,cl			; AH = the switch's bit
	or	bh,ah
	cmp	al,'E'			; /E?
	jne	delim			; no
	cmp	byte ptr [si],':'	; /E:max?
	jne	delim			; no
	inc	si
	call	digits			; (the number isn't checked here)
	je	dl9			; but there must be one
ENDPROC	get_switch			; (and it must end there)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; delim
;
; Checks that an argument ends here: with whitespace, the end, or a switch.
;
; Inputs:
;	DS:SI -> next character
;	DL = switch char
;
; Outputs:
;	Returns if so (or it's a usage error)
;
; Modifies:
;	AL
;
; Called by:
;	main, get_switch
;
DEFPROC	delim
	mov	al,[si]
	cmp	al,' '			; whitespace or the end?
	jbe	dl8			; yes
	cmp	al,dl			; a switch?
	jne	dl9			; no
dl8:	ret
dl9:	jmp	m9
ENDPROC	delim

SW_CHARS	db	"RVDE"	; (in the order of SW_R through SW_E)
SW_COUNT	equ	$ - SW_CHARS
VDISK_SYS	db	"VDISK.SYS",0
FIND_VERB	db	"find",0
LOAD_VERB	db	"load",0
UN_VERB		db	"un"
VERB		db	"mount",0

BUF_LEN		equ	256	; the arguments, with the file's full path
	COMHEAP	<BUF_LEN+512>	; COMHEAP (heap size) must be the last item
buffer		equ	$

CODE	ENDS

	end	main
