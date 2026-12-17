;
; BASIC-DOS Session Commands
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; KILL, which ends a session, LIST FILES, which lists the open files, and LIST
; MODULES, which lists the loaded libraries.
;
; This module is not part of COMMAND's core (see CMD.LRF and HEAP.ASM).
;
	DOSFUNC equ 1
	include	cmd.inc
	include	disk.inc
	include	query.inc
	include	nemod.inc

CODE    SEGMENT

	EXTNEAR	<getToken,usageError,printCRLF>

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

DEFPROC	listFiles
	push	bp
	sub	sp,LF_FILE + size FILEINFO
	mov	bp,sp			; BP -> PROGINFO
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
	mov	dx,'W'
	mov	si,'R'
	mov	al,[bp+LF_FILE].FI_MODE
	test	al,MODE_ACC_WO OR MODE_ACC_RW
	jnz	lf5
	mov	dl,' '			; read-only
lf5:	test	al,MODE_ACC_WO
	jz	lf6
	mov	si,' '			; write-only
lf6:	PRINTF	<"%-15s%c%c">,bp,si,dx
	pop	dx
	push	dx			; DL = file #
	mov	si,offset chkFile
	call	listUsers
	cmp	[bp+LF_FILE].FI_FCB,0	; did an FCB open it?
	je	lf7			; no
	PRINTF	<" FCB">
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
	push	cx
	add	di,NM_PATH
	PRINTF	<"%-23s">,di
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
; session's number (eg, " 1:COMMAND 3:SM").
;
; Inputs:
;	BP -> PROGINFO buffer
;	SI = function that checks a program, with BX = its ID, BP -> PROGINFO,
;	and DX = our DX, and returns ZF set if the program uses the thing (it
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
	push	cx
	mov	di,bp
	mov	al,' '
	mov	cx,size PI_NAME
	repne	scasb			; find the end of its name
	pop	cx
	jne	lu2
	dec	di
lu2:	sub	di,bp			; DI = length of its name
	mov	al,cl
	cbw
	inc	ax
	PRINTF	<" %d:%.*s">,ax,di,bp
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
;	listFiles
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
