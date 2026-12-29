;
; BASIC-DOS Session Commands
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; KILL, which ends a session, LIST DRIVES, which lists the drives, LIST FILES,
; which lists the open files, LIST MODULES, which lists the loaded libraries,
; and MEM /D, which lists the memory that the drivers, buffers, and files use.
;
; This module is not part of COMMAND's core (see CMD.LRF and HEAP.ASM).
;
	DOSFUNC equ 1
	include	cmd.inc
	include	disk.inc
	include	query.inc
	include	nemod.inc

CODE    SEGMENT

	EXTNEAR	<getToken,usageError,printCRLF,memFree,splitName>
	EXTNEAR	<strFre,transParas>

        ASSUME  CS:CODE, DS:CODE, ES:CODE, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdKill
;
; KILL *n* ends session *n* (a number from START's list; see listSessions),
; by aborting each of its programs, as CTRL-ALT-DEL
; does on its console, which also stops a program that never calls DOS, and
; then closing the session (see scb_end).
;
; Inputs:
;	BX -> CMDHEAP
;
; Outputs:
;	Carry set if error
;
; Modifies:
;	Any
;
; Called by:
;	KEYWORD_TOKENS (KILL)
;
DEFPROC	cmdKill
	mov	dl,[bx].CMD_ARG
	call	getToken		; DS:SI -> argument, CX = length
	jnc	kl2
	jmp	usageError		; there's no session number
kl2:	push	si
	inc	dx
	call	getToken		; any other argument?
	pop	si
	jnc	kl7			; yes
	push	bx
	mov	bl,10			; BL = base 10
	mov	di,-1			; DI = -1 (no validation data)
	DOSUTIL	ATOI16			; AX = session # (from 1)
	pop	bx
	jc	kl7
	cmp	byte ptr [si],' '	; anything after the digits (eg, 1X)?
	ja	kl7			; yes
	test	ah,ah			; could it be a session #?
	jnz	kl7			; no
	xchg	cx,ax			; CX = session # (from 1)
	jcxz	kl7			; (CL -1 would mean any free session)
	dec	cx			; CL = SCB #
	DOSUTIL	END,1			; end the session
	jnc	kl9
kl7:	PRINTF	<"Invalid session",13,10>
	stc
kl9:	ret
ENDPROC	cmdKill

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listDrives
;
; LIST DRIVES lists every drive in the system: its letter, its type (from
; the first letter of its driver's name, or the name itself, for a driver we
; don't know; for a diskette drive, the largest diskette that it takes
; instead, from FD_TYPES), and if there's a disk in it that DOS can
; use, the disk's capacity (all of its sectors, so a 360K diskette is 360K)
; and volume label.  DOS checks for a disk without reporting a hard error
; (see item_query), so an empty drive is listed without a prompt.
;
; Inputs:
;	DS = ES = SS
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	OPTION_TOKENS (through cmdList)
;
LD_BUF		equ	16		; room for a name or a filespec
;
; The diskette drive types that IOCTL_GETPART returns (1-4; see ddfdd_ioctl),
; each named for the largest diskette that the drive takes.  A type that
; isn't known (0, as on a PC or XT) or that we don't know is listed as the
; first (360K).
;
FD_LEN		equ	6
FD_TYPES	db	"360K",0,0
		db	"1.2M",0,0
		db	"720K",0,0
		db	"1.44M",0
FD_TOTAL	equ	($ - FD_TYPES) / FD_LEN
;
; A VDISK drive's types follow: none (an empty drive), a RAM disk, and a disk
; image, which are the low bits of the type that VDISK.SYS returns (0, 81h,
; or 82h; see vd_ioctl).
;
		db	"VDISK",0
		db	"RAM",0,0,0
		db	"Image",0

DEFPROC	listDrives
	push	bp
	sub	sp,LD_BUF
	mov	bp,sp			; BP -> buffer
	PRINTF	<"Drive  Type         Disk  Label",13,10>
	sub	cx,cx			; CX = drive #
ld1:	mov	di,bp			; ES:DI -> where the name goes
	push	cx
	DOSUTIL	QRYSCB,6		; CX = zero if there's a disk, SI:DX =
	pop	ax			; its size (K), BX = the drive's type
	jnc	ld2
	add	sp,LD_BUF		; no more drives
	pop	bp
	clc
	ret
ld2:	push	ax
	push	si
	push	dx
	push	cx
	add	al,'A'
	PRINTF	<"%c:     ">,ax
	mov	al,[bp]			; AL = 1st letter of the driver's name
	cmp	al,'F'			; FDD?
	jne	ld2a
	dec	bx			; BX = the type, from zero
	cmp	bx,FD_TOTAL		; is it one that we know?
	sbb	ax,ax
	and	ax,bx			; AX = the type if so, or else zero
ld2x:	mov	bl,FD_LEN
	mul	bl
	add	ax,offset FD_TYPES	; CS:AX -> the type's name
	PRINTF	<"%-9ls">,ax,cs
	jmp	short ld3
ld2a:	cmp	al,'H'			; HDD?
	jne	ld2b
	PRINTF	<"Fixed    ">
	jmp	short ld3
ld2b:	cmp	al,'C'			; CDD?
	jne	ld2c
	PRINTF	<"CD-ROM   ">
	jmp	short ld3
ld2c:	cmp	al,'V'			; VDISK?
	jne	ld2d
	and	bx,3			; BX = 0 (none), 1 (RAM), or 2 (image)
	lea	ax,[bx+FD_TOTAL]	; AX = the type (after the diskettes')
	jmp	ld2x
ld2d:	cmp	al,'S'			; SMB?
	jne	ld2e
	PRINTF	<"Network  ">
	jmp	short ld3
ld2e:	PRINTF	<"%-9.8s">,bp		; some other driver, so list its name
ld3:	pop	cx
	pop	ax
	pop	dx			; DX:AX = the disk's size
	test	cx,cx			; is there a disk?
	jz	ld3a			; yes
	jmp	ld7
;
; A disk of 1000K or more is listed in M instead, with 2 decimal places,
; where 1M is 1000K, as in the names of the diskette formats (eg, 1440K is
; 1.44M): the size is divided by 10, and then by 100, for the hundredths.
;
ld3a:	test	dx,dx
	jnz	ld4
	cmp	ax,1000			; is it 1M or more?
	jae	ld4			; yes
	PRINTF	<"%7dK  ">,ax
	jmp	short ld5
ld4:	mov	cx,10
ld4a:	push	ax
	xchg	ax,dx
	sub	dx,dx
	div	cx
	xchg	bx,ax			; BX = the quotient's high word
	pop	ax
	div	cx
	xchg	bx,dx			; DX:AX = quotient, BX = remainder
	xor	cl,10 XOR 100		; CX = 100 (or 10 again)
	cmp	cl,100			; one more time?
	je	ld4a			; yes
	PRINTF	<"%4ld.%02dM  ">,ax,dx,bx
ld5:	pop	ax
	push	ax			; AL = drive # again
	mov	di,bp			; ES:DI -> where the filespec goes
	add	al,'A'
	mov	ah,':'
	stosw				; the drive
	mov	bx,ds:[PSP_HEAP]
	mov	al,[bx].PATH_CHAR
	mov	ah,'*'
	stosw				; its root
	mov	ax,'*.'
	stosw				; and every name (ie, "*.*")
	mov	al,0
	stosb
	mov	dx,bp			; DS:DX -> filespec
	mov	cx,DIRATTR_VOLUME
	mov	ah,DOS_DSK_FFIRST
	int	21h			; is there a volume label?
	jc	ld7			; no
	call	splitName		; AX = name length, SI, DI
	PRINTF	<"%-8.*s%s">,ax,si,di
ld7:	call	printCRLF
	pop	cx
	inc	cx			; CX = next drive #
	jmp	ld1
ENDPROC	listDrives

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listFiles
;
; LIST FILES lists every open file and device in the system: its name, how
; it's open (R, W, or RW), and the programs with handles for it (see
; listUsers).  DOS doesn't keep a file's directory, so it's not listed, nor
; which program an FCB belongs to, so that's listed as "FCB".  The last line
; compares the total to FILES=.
;
; Inputs:
;	DS = ES = SS
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	OPTION_TOKENS (through cmdList)
;
LF_FILE		equ	size PROGINFO	; offset of FILEINFO (or NEMOD) from BP
LF_COL		equ	20		; width of a file's first columns
LM_COL		equ	11		; and a library's (see listUsers)

DEFPROC	listFiles
	push	bp
	sub	sp,LF_FILE + size FILEINFO
	mov	bp,sp			; BP -> PROGINFO
	PRINTF	<"Device/File     Mode  Session  Program",13,10>
	sub	bx,bx			; BX = # of open files
	mov	cx,-1
lf1:	inc	cx			; CX = file #
	lea	di,[bp+LF_FILE]		; ES:DI -> FILEINFO
	DOSUTIL	QRYSCB,3
	jnc	lf2
	PRINTF	<"%d of %d files open",13,10>,bx,cx; no more files
	lea	sp,[bp+LF_FILE + size FILEINFO]
	pop	bp
	clc
	ret
lf2:	cmp	[di].FI_REFS,0		; is it open?
	je	lf1			; no
	inc	bx
	push	bx
	push	cx
	ASSERT	FI_NAME,EQ,0
	mov	si,di			; SI -> FI_NAME
	mov	di,bp			; DI -> where the name goes (for now)
	mov	al,[si].FI_DRIVE
	mov	cx,8
	test	al,al			; a device?
	jl	lf3			; yes
	add	al,'A'
	mov	ah,':'
	stosw
	test	[si].FI_ATTR,DIRATTR_VOLUME
	jnz	lf4			; an entire volume (eg, "A:")
	call	copyName
	mov	al,'.'
	stosb
	mov	cl,3
	call	copyName
	cmp	byte ptr [di-1],'.'	; is there an extension?
	jne	lf4			; yes
	dec	di
	jmp	short lf4
lf3:	call	copyName
	mov	al,':'
	stosb
lf4:	mov	al,0
	stosb
	mov	dx,' '
	mov	si,'R'
	mov	al,[bp+LF_FILE].FI_MODE
	test	al,MODE_ACC_RW
	jz	lf5
	mov	dl,'W'			; read-write
lf5:	test	al,MODE_ACC_WO
	jz	lf6
	mov	si,'W'			; write-only
lf6:	PRINTF	<"%-16s%c%c  ">,bp,si,dx; (LF_COL columns)
	pop	dx
	push	dx			; DL = file #
	mov	dh,-LF_COL
	mov	si,offset chkFile
	call	listUsers
	cmp	[bp+LF_FILE].FI_FCB,0	; did an FCB open it?
	je	lf7			; no
	PRINTF	<"           FCB">	; (in the Program column)
lf7:	call	printCRLF
	pop	cx
	pop	bx
	jmp	lf1
ENDPROC	listFiles

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listMods
;
; LIST MODULES lists every library that's loaded, and the programs that use
; it (see listUsers).  Real mode doesn't have any.
;
; Inputs:
;	DS = ES = SS
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	OPTION_TOKENS (through cmdList)
;
DEFPROC	listMods
	push	bp
	sub	sp,LF_FILE + NM_SIZE
	mov	bp,sp			; BP -> PROGINFO
	sub	cx,cx			; CX = library #
lm1:	lea	di,[bp+LF_FILE]		; ES:DI -> NEMOD
	DOSUTIL	QRYSCB,4
	jc	lm9			; no more libraries
	test	cx,cx			; is this the first one?
	jnz	lm2			; no
	PRINTF	<"Module       Session  Program   Path",13,10>
lm2:	push	cx
	add	di,NM_NAME + 1
	PRINTF	<"%-11.8s">,di		; (LM_COL columns)
	mov	dh,-LM_COL
	mov	si,offset chkMod
	call	listUsers
	call	printCRLF
	pop	cx
	inc	cx
	jmp	lm1
lm9:	PRINTF	<"%d modules loaded",13,10>,cx
	lea	sp,[bp+LF_FILE + NM_SIZE]
	pop	bp
	clc
	ret
ENDPROC	listMods

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; listUsers
;
; Lists the programs, in every session, that use something, each with its
; session's number (under the Session heading's end), preceded by "*" if it's
; the current session.  The caller
; has printed the first columns of the first program's line (which, for LIST
; MODULES, we end with the library's path); every other program goes on a line
; of its own, and the caller ends the last one.
;
; Inputs:
;	BP -> PROGINFO buffer
;	DH = -(# of columns that the caller printed)
;	SI = function that checks a program, with BX = its ID, BP -> PROGINFO,
;	and DL = our DL, and returns ZF set if the program uses the thing (it
;	can modify AX, BX, CX, and DI)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	listFiles, listMods
;
DEFPROC	listUsers
	sub	cx,cx			; CL = session #, CH = program #
lu1:	push	dx
	push	si
	mov	di,bp
	DOSUTIL	QRYSCB,2		; AX = session's PSP, BX = program's ID
	pop	si
	pop	dx
	jc	lu9			; no more sessions
	test	ax,ax			; does the session have any programs?
	jz	lu4			; no
	test	bx,bx			; and this one?
	jz	lu4			; no
	push	cx
	call	si			; does the program use it?
	pop	cx
	jne	lu3			; no
	mov	bx,' '			; BL = marker
	mov	al,dh
	cbw
	test	ax,ax			; is it the first one?
	js	lu2			; yes
	PRINTF	<13,10,"%*c">,ax,bx
lu2:	push	cx
	DOSUTIL	GETCSN			; CL = current session #
	mov	al,cl
	pop	cx
	cmp	al,cl			; is it the program's?
	jne	lu2a			; no
	mov	bl,'*'
lu2a:	mov	al,cl
	cbw
	inc	ax			; AX = session # (from 1)
	mov	di,7
	cmp	al,10			; one digit?
	adc	di,0			; DI = marker's width (8 if so)
	PRINTF	<"%*c%d  %.8s">,di,bx,ax,bp
	test	dh,dh			; was it the first one?
	jns	lu3			; no
	neg	dh			; DH = # of columns (so the next isn't)
	cmp	dh,LM_COL		; for a library?
	jne	lu3			; no
	lea	di,[bp+LF_FILE].NM_PATH
	PRINTF	<"  %s">,di
lu3:	inc	ch			; on to the program that ran it
	jmp	lu1
lu4:	mov	ch,0
	inc	cx			; on to the next session
	jmp	lu1
lu9:	ret
ENDPROC	listUsers

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkFile
;
; Checks whether a program has a handle for a file.
;
; Inputs:
;	BP -> PROGINFO
;	DL = file #
;
; Outputs:
;	ZF set if so
;
; Modifies:
;	AL, CX, DI
;
; Called by:
;	listUsers (for listFiles)
;
DEFPROC	chkFile
	lea	di,[bp].PI_PFT
	mov	cx,size PI_PFT
	mov	al,dl
	repne	scasb
	ret
ENDPROC	chkFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; chkMod
;
; Checks whether a program uses a library (which has at least one user).
;
; Inputs:
;	BP -> PROGINFO, followed by the library's NEMOD
;	BX = the program's ID
;
; Outputs:
;	ZF set if so
;
; Modifies:
;	AX, BX, CX, DI
;
; Called by:
;	listUsers (for listMods)
;
DEFPROC	chkMod
	lea	di,[bp+LF_FILE].NM_USERS
	mov	cx,[bp+LF_FILE].NM_NUSERS
	xchg	ax,bx
	repne	scasw
	ret
ENDPROC	chkMod

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; memDetail
;
; MEM /D lists, after MEM's total, the memory that each driver keeps (eg,
; "2288 bytes for FPU:"), in the order of the driver list, and then the
; memory for DOS, the buffers (BUFFERS=), the files (FILES=), COMMAND, and
; everything else, and the sum of them all ("bytes used"); the rest of MEM's
; lines follow (see memFree).
;
; DOS comes after the last driver, without a name (see item_query), and its
; memory includes its tables, so we list it without the buffers and the files
; (all three are less than 64K, since they're in one segment).  A V86 machine's
; memory has none of these, so V86.COM says there aren't any (see uqryscb),
; and we list only the rest.
;
; COMMAND's memory is every block that we own (our resident portion, our data,
; and the loaded program's text, code, and variables), without our transient
; portion, since memFree counts that as available, or with the shared code
; that we use, if it's not in our own block.  "Used" is the total less
; what's available, so that the two add up, which leaves an amount that no
; line above accounts for: the memory below the first driver (the interrupt
; vectors and the BIOS data), the block headers, and other sessions' blocks.
; We call strFre first because it compacts the strings (as memFree does),
; which can free blocks.
;
; Inputs:
;	DS = ES = SS
;
; Outputs:
;	As for memFree
;
; Modifies:
;	Any
;
; Called by:
;	cmdMem (through genUpper)
;
DEFPROC	memDetail
	push	bp
	sub	ax,ax
	push	ax
	push	ax			; the sum of our own blocks' sizes
	push	ax
	push	ax			; the sum of the sizes
	sub	sp,size SYSINFO
	mov	bp,sp			; BP -> buffer (for a name, or SYSINFO)
	sub	cx,cx			; CX = driver #
md1:	mov	di,bp
	DOSUTIL	QRYSCB,5		; SI:DX = driver's size, and its name
	jc	md2			; (there's no last one in V86)
	add	[bp + size SYSINFO].LW,dx
	adc	[bp + size SYSINFO].HW,si
	cmp	byte ptr [di],0		; does it have a name?
	je	md2			; no, it's DOS (and DX = its size)
	push	cx
	push	si
	mov	si,di
	mov	cx,size DDH_NAME
	call	copyName
	mov	ax,':'
	stosw				; end the name with a colon
	pop	si
	PRINTF	<"%10,ld bytes for %s",13,10>,dx,si,bp
	pop	cx
	inc	cx
	jmp	md1
md2:	push	dx			; (carry is clear if DX = DOS's size)
	pushf
	mov	di,bp
	mov	cl,-1
	DOSUTIL	QRYSCB			; get the system's SYSINFO
	popf
	pop	bx			; BX = size of DOS
	jnc	md2b
	jmp	md2a			; there isn't one (see above)
md2b:	mov	cx,[bp].SI_BUFFERS
	mov	ax,[bp].SI_SFBREFS+2	; AX = size of a buffer
	mul	cx
	xchg	si,ax			; SI = size of the buffers
	mov	ax,[bp].SI_SFBREFS+4	; AX = size of an SFB
	mul	[bp].SI_FILES		; (DX = 0)
	xchg	di,ax			; DI = size of the files
	xchg	ax,bx
	sub	ax,si
	sub	ax,di			; AX = size of DOS without them
	PRINTF	<"%10,ld bytes for DOS",13,10>,ax,dx
	PRINTF	<"%10,ld bytes for %d buffers",13,10>,si,dx,cx
	mov	cx,[bp].SI_FILES
	PRINTF	<"%10,ld bytes for %d files",13,10>,di,dx,cx
md2a:	sub	ax,ax
	push	ax
	push	ax			; room for FRE(0)'s result
	push	ax
	push	ax
	push	cs
	call	near ptr strFre
	sub	cx,cx			; CX = block #
md3:	mov	dl,3			; (one of our own)
	DOSUTIL	QRYMEM			; SI:DX = its size
	jc	md4
	add	[bp + size SYSINFO + 4].LW,dx
	adc	[bp + size SYSINFO + 4].HW,si
	inc	cx
	jmp	md3
md4:	push	ss
	pop	es			; (QRYMEM changed ES)
	call	transParas		; AX = paras of COMMAND's transient
	mov	cx,16
	mul	cx			; DX:AX = its size in bytes
	mov	si,[bp + size SYSINFO + 4].LW
	mov	di,[bp + size SYSINFO + 4].HW
	sub	si,ax
	sbb	di,dx			; DI:SI = our blocks, without it
;
; Shared code (eg, in protected mode, or another copy's) isn't in our
; blocks (see main), and it's not available, either, so add its size.
;
	cmp	word ptr ds:[PSP_HEAP],size PSP
	jne	md5			; the code is in our own block
	add	si,ds:[PSP_CODESIZE]
	adc	di,0
md5:
	pop	bx
	pop	cx			; CX:BX = free memory
	add	bx,ax
	adc	cx,dx			; CX:BX = available memory
	mov	ax,1024
	mul	[bp].SI_MEMSIZE		; DX:AX = total memory
	sub	ax,bx
	sbb	dx,cx			; DX:AX = used memory
	push	dx
	push	ax
	sub	ax,[bp + size SYSINFO].LW
	sbb	dx,[bp + size SYSINFO].HW
	sub	ax,si
	sbb	dx,di			; DX:AX = what's used by anything else
	push	dx
	push	ax
	PRINTF	<"%10,ld bytes for COMMAND",13,10>,si,di
	PRINTF	<"%10,ld bytes for other uses",13,10>
	pop	ax
	pop	ax
	PRINTF	<"%10,ld bytes used",13,10>
	add	sp,size SYSINFO + 12
	pop	bp
	jmp	memFree
ENDPROC	memDetail

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; copyName
;
; Copies part of a file's name, without its padding.
;
; Inputs:
;	DS:SI -> name
;	ES:DI -> where it goes
;	CX = its length
;
; Outputs:
;	SI and DI advanced, and CX = 0
;
; Modifies:
;	AL, CX, SI, DI
;
; Called by:
;	listFiles, memDetail
;
DEFPROC	copyName
cn1:	lodsb
	cmp	al,' '
	je	cn2
	stosb
cn2:	loop	cn1
	ret
ENDPROC	copyName

CODE	ENDS

	end
