;
; BASIC-DOS File I/O Runtime Functions: Records
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Runtime functions for FIELD, GET #, PUT #, LSET, RSET, and the MID$
; statement (see genfile.asm), and for the CVD, CVI, CVL, MKD$, MKI$, and
; MKL$ functions, which are separate from fileio.asm only because it has no
; symbol space for them.  Like fileio.asm, this is outside COMMAND's core
; (see CMD.LRF).
;
	DOSFUNC equ 1
	include	cmd.inc
	include	fileio.inc

CODE    SEGMENT

	EXTNEAR	<rtError,allocStr,releaseStr,setStr,strIllegal,getFile>

        ASSUME  CS:CODE, DS:NOTHING, ES:NOTHING, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fieldVar
;
; Used by "FIELD #n,width AS var$[,...]" for each field, to record its width
; and variable in the FIELD table, which genField reserves in the code block:
; a count byte, followed by a 5-byte entry (width and far pointer to the
; variable) for each field.  setField then makes it the file's FIELD table.
;
; Inputs:
;	far pointer to the field's entry (popped)
;	32-bit width (popped)
;	far pointer to the variable (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, DI, ES
;
; Called by:
;	genField, setField (via fvX)
;
DEFPROC	fieldVar,FAR
	ARGVAR	pFvEntry,dword
	ARGVAR	lFvWidth,dword
	ARGVAR	pFvVar,dword
	ENTER
	les	di,[pFvEntry]
	mov	ax,[lFvWidth].LW
	cmp	[lFvWidth].HW,0
	jne	fvX
	cmp	ax,255
	ja	fvX
	stosb				; record the width
	mov	ax,[pFvVar]._OFF
	stosw				; and the variable
	mov	ax,[pFvVar]._SEG
	stosw
	LEAVE
	RETURN
fvX:	mov	al,BERR_FIELD		; "FIELD overflow"
	jmp	rtError
ENDPROC	fieldVar

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setField
;
; Used by "FIELD #n,..." (after fieldVar has filled in the FIELD table) to
; make it the FIELD table for random access file n, whose record length must
; be at least as large as all the fields.
;
; Inputs:
;	32-bit file number (popped)
;	far pointer to FIELD table (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	genField
;
DEFPROC	setField,FAR
	ARGVAR	lFldNum,dword
	ARGVAR	pFldTbl,dword
	ENTER
	push	ds
	mov	ax,[lFldNum].LW
	mov	dl,FM_RANDOM
	call	getFile			; SS:BX -> slot
	lds	si,[pFldTbl]
	lodsb
	cbw
	xchg	cx,ax			; CX = # fields
	sub	dx,dx			; DX = total width
	mov	ah,dh
sfd1:	lodsb
	add	dx,ax
	add	si,4
	loop	sfd1
	mov	al,ss:[bx].FS_RLEN
	mov	ah,0
	cmp	dx,ax			; do the fields fit in a record?
	ja	fvX			; no
	mov	ax,[pFldTbl]._OFF
	mov	word ptr ss:[bx].FS_FIELDS,ax
	mov	ax,[pFldTbl]._SEG
	mov	word ptr ss:[bx].FS_FIELDS+2,ax
	pop	ds
	LEAVE
	RETURN
ENDPROC	setField

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileRecord
;
; Used by "GET #n[,rec]" and "PUT #n[,rec]" to read or write a record of
; random access file n (the record after the last one used, if rec is
; omitted, which genRecord indicates with -1).  GET # sets each FIELD variable
; to its part of the record (any part of the record past the end of the file
; is zeros), and PUT # writes each FIELD variable to its part of the record
; (padded with spaces).
;
; DOS failures raise "Device I/O error" ("Permission denied" for a PUT to a
; read-only file); a short PUT raises "Disk full".
; Failed operations preserve the last completed record number.
;
; Inputs:
;	32-bit file number (popped)
;	32-bit record number (popped)
;	16-bit flag (popped): 0 for GET #, 1 for PUT #
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genGetFile, seekRecord (via frX)
;
DEFPROC	fileRecord,FAR
	ARGVAR	lRecNum,dword
	ARGVAR	lRecRec,dword
	ARGVAR	wRecPut,word
	LOCVAR	frLast,word
	ENTER
	push	ds
	mov	ax,[lRecNum].LW
	mov	dl,FM_RANDOM
	call	getFile			; SS:BX -> slot
	mov	dx,word ptr ss:[bx].FS_REC
	mov	[frLast],dx		; retain the last completed record on error
	mov	ax,[lRecRec].LW
	mov	cx,[lRecRec].HW
	inc	cx			; next record?
	jnz	fr1			; no
	sub	ax,ax
	jmp	short fr2
fr1:	dec	cx			; is the record # 1-65535?
	jnz	frX			; no
	test	ax,ax
	jz	frX
fr2:	call	seekRecord		; CX = record length
	jc	frIO
	push	ss
	pop	ds
	push	ss
	pop	es
	mov	di,ds:[PSP_HEAP]
	lea	di,[di].LINEBUF
	mov	dx,di			; DS:DX -> record (in LINEBUF)
	push	cx
	mov	ax,[wRecPut]
	test	al,al			; PUT?
	mov	al,' '
	jnz	fr3			; yes, so fill it with spaces
	mov	al,0			; no, so fill it with zeros
fr3:	rep	stosb
	pop	cx
	mov	ax,[wRecPut]
	push	bx
	push	ax
	mov	ah,DOS_HDL_READ
	test	al,al			; PUT?
	jz	fr4			; no
	call	doFields		; yes, so build the record first
	mov	ah,DOS_HDL_WRITE
fr4:	mov	bl,ss:[bx].FILE_DATA
	mov	bh,0			; BX = handle
	int	21h			; read or write the record
	pop	si			; SI = GET/PUT flag; AX is the DOS result
	pop	bx
	jc	frIO
	test	si,si			; GET?
	jz	fr5			; yes (short reads retain the zero padding)
	cmp	ax,cx			; was the entire PUT record written?
	je	fr9			; yes
	mov	al,BERR_DISKFULL	; "Disk full"
	jmp	short frErr
fr5:	sub	ax,ax			; AL = 0 for GET's doFields
	call	doFields		; yes, so set the variables
fr9:	pop	ds
	LEAVE
	RETURN
frX:	mov	al,BERR_RECNUM		; "Bad record number"
	jmp	rtError
frIO:	cmp	al,ERR_ACCDENIED	; a PUT to a read-only file?
	mov	al,BERR_ACCESS		; "Permission denied"
	je	frErr			; yes
	mov	al,BERR_DEVIO		; "Device I/O error"
frErr:	mov	dx,[frLast]
	mov	word ptr ss:[bx].FS_REC,dx
	jmp	rtError
ENDPROC	fileRecord

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; seekRecord
;
; Positions the slot's file at the specified record (or at the record after the
; last one used) and makes it the last record used; if there's no next record,
; it's a "Bad record number" error.
;
; Inputs:
;	AX = record # (or 0 for the record after the last one used)
;	SS:BX -> slot
;
; Outputs:
;	CX = record length, and the file is positioned at the record
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	fileRecord
;
DEFPROC	seekRecord
	test	ax,ax
	jnz	sr1
	mov	ax,word ptr ss:[bx].FS_REC
	inc	ax
	jz	frX			; there's no next record
sr1:	mov	word ptr ss:[bx].FS_REC,ax
	dec	ax
	mov	cl,ss:[bx].FS_RLEN
	mov	ch,0
	push	cx
	mul	cx
	mov	cx,dx
	xchg	dx,ax			; CX:DX = position of the record
	push	bx
	mov	bl,ss:[bx].FILE_DATA
	mov	bh,0			; BX = handle
	mov	ax,DOS_HDL_SEEKBEG
	int	21h
	pop	bx
	pop	cx
	ret
ENDPROC	seekRecord

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; doFields
;
; For GET #, set each FIELD variable to its part of the record, or for PUT #,
; copy each FIELD variable to its part of the record.
;
; Inputs:
;	AL = 0 for GET #, 1 for PUT #
;	SS:BX -> slot
;	SS:DX -> record (in LINEBUF)
;	DS = ES = SS
;
; Outputs:
;	None
;
; Modifies:
;	AX, SI, DI, ES
;
; Called by:
;	fileRecord
;
DEFPROC	doFields
	push	bx
	push	cx
	push	dx
	les	di,dword ptr ss:[bx].FS_FIELDS
	mov	cx,es
	jcxz	df9			; there's no FIELD table
	mov	cl,es:[di]
	mov	ch,0			; CX = # fields
	inc	di			; ES:DI -> 1st entry
	mov	si,dx			; SS:SI -> 1st field in the record
df1:	push	cx
	push	ax
	push	es
	push	di
	push	si
	mov	cl,es:[di]
	mov	ch,0			; CX = width of the field
	test	al,al			; PUT?
	jnz	df4			; yes
;
; GET #: set the variable to a new string with the field's contents.
;
	sub	ax,ax
	cwd				; DX:AX = empty string
	jcxz	df2
	call	allocStr		; ES:DI -> new string
	mov	ax,di
	mov	dx,es
	inc	di
	rep	movsb			; copy the field to it
df2:	mov	bx,sp
	les	di,ss:[bx+2]		; ES:DI -> entry
	push	word ptr es:[di+3]
	push	word ptr es:[di+1]	; push pointer to the variable
	push	dx
	push	ax			; push the string
	push	cs
	call	setStr
	jmp	short df8
;
; PUT #: copy the variable's string (up to the field's width) to the field.
;
df4:	les	di,es:[di+1]		; ES:DI -> variable
	push	ds
	lds	bx,es:[di]		; DS:BX -> its string
	test	bx,bx			; empty?
	jz	df6			; yes
	mov	al,[bx]
	mov	ah,0			; AX = length
	cmp	ax,cx
	jae	df5
	xchg	cx,ax			; CX = length (shorter than the field)
df5:	mov	di,si
	push	ss
	pop	es			; ES:DI -> field
	lea	si,[bx+1]		; DS:SI -> string
	rep	movsb
df6:	pop	ds
df8:	pop	si
	pop	di
	pop	es
	mov	al,es:[di]
	mov	ah,0
	add	si,ax			; SI -> next field in the record
	add	di,5			; DI -> next entry
	pop	ax
	pop	cx
	loop	df1
df9:	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	doFields
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lsetStr
;
; Used by "LSET var$ = string" and "RSET var$ = string", which set the
; variable to the string, left-justified (LSET) or right-justified (RSET),
; padded with spaces (or truncated) to the variable's FIELD width; if the
; variable isn't a FIELD variable, its current length is used instead.
;
; Inputs:
;	far pointer to variable (popped)
;	string value (popped)
;	16-bit flag (popped): 0 for LSET, 1 for RSET
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	genLset
;
DEFPROC	lsetStr,FAR
	ARGVAR	pLsVar,dword
	ARGVAR	pLsStr,dword
	ARGVAR	wLsRight,word
	ENTER
	push	ds
	mov	cx,FILE_MAX
	mov	bx,ss:[PSP_HEAP]	; look for the variable in FIELD tables
ls1:	push	cx
	cmp	ss:[bx].FILE_DATA,0	; is the file open?
	je	ls3			; no
	les	di,dword ptr ss:[bx].FS_FIELDS
	mov	ax,es
	test	ax,ax			; is there a FIELD table?
	jz	ls3			; no
	mov	cl,es:[di]
	mov	ch,0			; CX = # fields
	inc	di
ls2:	mov	ax,es:[di+1]
	cmp	ax,[pLsVar]._OFF
	jne	ls2a
	mov	ax,es:[di+3]
	cmp	ax,[pLsVar]._SEG
	jne	ls2a
	pop	cx			; found it
	mov	al,es:[di]		; AL = its width
	jmp	short ls5
ls2a:	add	di,5
	loop	ls2
ls3:	add	bx,FILE_SLOT
	pop	cx
	loop	ls1
	lds	si,[pLsVar]
	lds	si,[si]			; DS:SI -> variable's string
	mov	al,0
	test	si,si			; empty?
	jz	ls5			; yes
	mov	al,[si]			; AL = its length
ls5:	mov	ah,0
	xchg	cx,ax			; CX = width
	sub	ax,ax
	cwd				; DX:AX = empty string
	jcxz	ls8
	call	allocStr		; ES:DI -> new string
	push	di
	inc	di
	mov	dx,di			; DX -> its characters
	push	cx
	mov	al,' '
	rep	stosb			; fill it with spaces
	pop	cx			; CX = width
	lds	si,[pLsStr]		; DS:SI -> string
	test	si,si			; empty?
	jz	ls7			; yes
	lodsb
	mov	ah,0			; AX = its length
	mov	di,dx
	cmp	ax,cx			; longer than the width?
	jae	ls6			; yes, so copy only the width
	test	byte ptr [wLsRight],1	; RSET?
	jz	ls5a			; no
	add	di,cx
	sub	di,ax			; DI -> where to right-justify it
ls5a:	xchg	cx,ax			; CX = # characters to copy
ls6:	rep	movsb
ls7:	pop	ax
	mov	dx,es			; DX:AX = new string
ls8:	push	dx
	push	ax
	les	di,[pLsStr]
	call	releaseStr
	pop	ax
	pop	dx
	push	[pLsVar]._SEG
	push	[pLsVar]._OFF
	push	dx
	push	ax
	push	cs
	call	setStr
	pop	ds
	LEAVE
	RETURN
ENDPROC	lsetStr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; midSet
;
; Used by "MID$(var$,start[,length]) = string", which replaces characters of
; the variable, beginning at start, with as many characters of the string as
; fit (but no more than length), without changing the variable's length.  As
; in MSBASIC, start must be 1 to 255 and no more than the variable's length,
; and length must be 0 to 255 (the default is 255).  A variable's string is
; never shared (see setStr), so we can replace its characters in place.
;
; Inputs:
;	far pointer to variable (popped)
;	32-bit start and length (popped)
;	string value (popped)
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	genMidSet
;
DEFPROC	midSet,FAR
	ARGVAR	pMsVar,dword
	ARGVAR	lMsStart,dword
	ARGVAR	lMsLen,dword
	ARGVAR	pMsStr,dword
	ENTER
	mov	ax,[lMsStart].LW
	dec	ax			; AX = offset of start
	mov	cx,[lMsLen].LW		; CX = length
	mov	dx,[lMsStart].HW
	or	dx,[lMsLen].HW		; are both less than 64K?
	jnz	ms9			; no
	cmp	ax,254			; is start 1 to 255?
	ja	ms9			; no
	cmp	cx,255			; is length 0 to 255?
	ja	ms9			; no
	push	ds
	lds	si,[pMsVar]
	les	di,[si]			; ES:DI -> variable's string
	test	di,di			; is it empty?
	jz	ms8			; yes, so start is past the end
	mov	dl,es:[di]		; DX = its length
	sub	dx,ax			; DX = # characters from start on
	jbe	ms8			; start is past the end
	cmp	cx,dx
	jbe	ms1
	mov	cx,dx			; CX = # characters to replace
ms1:	add	di,ax
	inc	di			; ES:DI -> start
	lds	si,[pMsStr]
	test	si,si			; is the string empty?
	jz	ms7			; yes
	lodsb
	mov	ah,0			; AX = its length
	cmp	cx,ax
	jbe	ms2
	xchg	cx,ax			; (it's shorter)
ms2:	rep	movsb
ms7:	pop	ds
	les	di,[pMsStr]
	call	releaseStr
	LEAVE
	RETURN
ms8:	pop	ds
ms9:	jmp	strIllegal
ENDPROC	midSet

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileMkd (MKD$), fileMkl (MKL$), and fileMki (MKI$)
;
; Returns a string with the 8 bytes of a double (in IEEE format, unlike the
; MBF format of MSBASIC), the 4 bytes of a long, or the 2 low bytes of a long,
; for writing to a random access file (see CVD, CVL, and CVI).
;
; Inputs:
;	32-bit return value
;	32-bit long or far pointer to double (popped)
;
; Outputs:
;	32-bit return value updated
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	MID_DATA (also via fileMki, via fileMkl)
;
DEFPROC	fileMkd,FAR
	RETVAR	retMk,dword
	ARGVAR	vMk,dword
	mov	cx,8
	jmp	short mk1
	DEFLBL	fileMkl,near
	mov	cx,4
	jmp	short mk1
	DEFLBL	fileMki,near
	mov	cx,2
mk1:	ENTER
	push	ds
	push	ss
	pop	ds
	lea	si,[vMk]		; DS:SI -> long
	cmp	cl,8			; MKD$?
	jne	mk2			; no
	lds	si,[vMk]		; DS:SI -> double
mk2:	call	allocStr		; ES:DI -> new string
	mov	ax,di
	mov	dx,es			; DX:AX = string value
	inc	di
	rep	movsb
	mov	[retMk]._OFF,ax
	mov	[retMk]._SEG,dx
	pop	ds
	LEAVE
	RETURN
ENDPROC	fileMkd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fileCvd (CVD), fileCvl (CVL), and fileCvi (CVI)
;
; Converts the first 8 bytes of a string to a double, the first 4 bytes to
; a long, or the first 2 bytes to a long (sign-extended); a shorter string
; is an "Illegal function call" error.
;
; Inputs:
;	32-bit return value (or for CVD, a far pointer to the double)
;	string value (popped)
;
; Outputs:
;	32-bit return value (or double) updated
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	PREDEF_VARS (also via fileCvi, via fileCvl)
;
DEFPROC	fileCvd,FAR
	RETVAR	retCv,dword
	ARGVAR	sCv,dword
	mov	cx,8
	jmp	short cv1
	DEFLBL	fileCvl,near
	mov	cx,4
	jmp	short cv1
	DEFLBL	fileCvi,near
	mov	cx,2
cv1:	ENTER
	push	ds
	lds	si,[sCv]		; DS:SI -> string
	test	si,si			; empty?
	jz	cvX			; yes
	lodsb
	cmp	al,cl			; long enough?
	jb	cvX			; no
	push	ss
	pop	es
	lea	di,[retCv]		; ES:DI -> long
	cmp	cl,8			; CVD?
	jne	cv2			; no
	les	di,[retCv]		; ES:DI -> double
cv2:	cmp	cl,2			; CVI?
	jne	cv3			; no
	lodsw
	cwd
	stosw
	xchg	ax,dx
	stosw
	jmp	short cv4
cv3:	rep	movsb
cv4:	les	di,[sCv]
	call	releaseStr
	pop	ds
	LEAVE
	RETURN
cvX:	mov	al,BERR_ILLFUNC		; "Illegal function call"
	jmp	rtError
ENDPROC	fileCvd

CODE    ENDS

	end
