;
; BASIC-DOS SMB Server Commands
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The commands of SMB's core dialect, most of which are requests for a DOS
; function of the same name, and those that LANMAN 1.0 adds (the "X" ones, for
; which we handle the words that all AndX commands have).  Each command's
; procedure (see CMDTBL) gets:
;
;	BP -> CONN
;	SI -> the request's first word (after any AndX words)
;	BX -> its first data byte (inEnd -> the end of them)
;	DI -> the reply's first word (after any AndX words)
;	outEnd -> the end of the longest reply that the client accepts
;	shrPtr -> SHARE (unless it's a command that needs none)
;
; and must preserve BP, and return with either DI -> the end of the reply
; (after calling beginBytes, if it has data bytes), or with carry set and
; AX = error: either a DOS error code (which SMB's codes match), or ERRSRV_*.
;
; A client's path is relative to its share's directory, so getSpec is what
; keeps clients out of the rest of the drive: it resolves "." and ".." itself,
; and refuses to go above the share's directory, or any name with a colon.
;
	DOSFUNC equ 1
	DOSPSP	equ 1
	DOSFFB	equ 1
	include	macros.inc
	include	devapi.inc
	include	dosapi.inc
	include	disk.inc
	include	server.inc

CODE	segment word public 'CODE'

	EXTNEAR	<checkPass,up_case>
	EXTBYTE	<dta,readOnly>
	EXTWORD	<SHARES>

	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; doCommand
;
; Checks the message in inbuf, finds its command in CMDTBL, and builds its
; reply in outbuf: the request's header (marked as a reply, and with the
; command's error, if any), and the command's words and bytes.  An AndX
; command can have another command after it, and so on, until one fails; the
; reply has the words and bytes of each.
;
; Inputs:
;	BP -> CONN
;	CX = the message's length
;
; Outputs:
;	If carry clear, DI -> the end of the reply; otherwise, it isn't a
;	valid SMB message
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	serve
;
DEFPROC	doCommand
	mov	si,offset inbuf + NB_LEN
	mov	bx,cx
	add	bx,si
	mov	[msgEnd],bx		; BX -> the end of the message
	sub	ax,ax
	mov	[bx],ax			; add nulls, so that every string ends
	mov	[bx+2],ax
	cmp	cx,SM_WORDS + 2		; is it long enough?
	jb	dc9			; no
	cmp	word ptr [si],'S' * 256 + 0FFh
	jne	dc8
	cmp	word ptr [si+2],'BM'
	jne	dc8
	mov	di,offset outbuf + NB_LEN
	mov	cx,SM_WC / 2
	rep	movsw			; copy the header
	mov	byte ptr [outbuf + NB_LEN + SM_CLASS],al
	mov	word ptr [outbuf + NB_LEN + SM_CODE],ax
	or	byte ptr [outbuf + NB_LEN + SM_FLAGS],SMF_REPLY
	dec	ax
	mov	[andFile],ax		; (no file opened yet)
	mov	ax,ds:[bp].CN_MAX
	add	ax,offset outbuf + NB_LEN
	mov	[outEnd],ax
	mov	al,byte ptr [inbuf + NB_LEN + SM_CMD]
;
; Do a command: AL = command, and SI and DI -> its number of words in the
; message and in the reply.
;
dc0:	mov	[wcPtr],di
	inc	di			; DI -> the reply's first word
	push	ax
	sub	ax,ax
	mov	[bcPtr],ax
	mov	[andPtr],ax
	lodsb
	mov	cl,al			; CL = words, SI -> the first one
	shl	ax,1
	add	ax,si
	xchg	bx,ax			; BX -> the number of bytes
	inc	bx
	inc	bx			; BX -> the first byte
	mov	ax,[msgEnd]
	sub	ax,bx			; AX = the most there could be
	jae	dc1
	pop	ax			; there isn't even a number
dc8:	stc
dc9:	ret
dc3:	pop	di
dc4:	mov	ax,ERR_INVALID
;
; An error reply has no words or bytes.
;
dc5:	mov	di,[wcPtr]
	inc	di
	mov	[bcPtr],0
	test	ah,ah			; does AX have an error class?
	jnz	dc5b			; yes
	mov	ah,ERRCL_DOS
	cmp	al,ERR_WRPROTECT
	jb	dc5b
	cmp	al,ERR_GENFAIL
	ja	dc5b
	mov	ah,ERRCL_HRD
dc5b:	mov	byte ptr [outbuf + NB_LEN + SM_CLASS],ah
	mov	byte ptr [outbuf + NB_LEN + SM_CODE],al
	DEFLBL	endBytes,near
	cmp	[bcPtr],0		; did it begin the data bytes?
	jne	dc6			; yes
	call	beginBytes
dc6:	mov	bx,[bcPtr]
	lea	ax,[di-2]
	sub	ax,bx
	mov	[bx],ax			; set the number of bytes
	ret				; (carry is clear)
;
; Find the command, and do it.
;
dc1:	cmp	ax,[bx-2]		; are there more than that?
	jb	dc1a			; yes
	mov	ax,[bx-2]
dc1a:	add	ax,bx
	mov	[inEnd],ax
	pop	ax
	push	di
	mov	di,offset CMDTBL - 3
dc2:	add	di,4
	cmp	byte ptr [di-1],-1	; the end of the table?
	je	dc3			; yes
	cmp	al,[di-1]
	jne	dc2
	mov	al,[di]			; AL = CF_* and the fewest words
	mov	dx,[di+1]		; DX = its procedure
	pop	di
	mov	ch,al
	and	ch,CF_WORDS
	cmp	cl,ch			; does it have enough words?
	jb	dc4			; no
	test	al,CF_ANDX
	jz	dc2a
	push	ax
	mov	[andPtr],si
	lodsw
	lodsw				; (skip the AndX words)
	mov	ax,ANDX_NONE
	stosw
	mov	al,0
	stosw
	pop	ax
dc2a:	call	checkShare
	jc	dc2b
	call	dx
dc2b:	jnc	dc2c
	jmp	dc5
dc2c:	call	endBytes
;
; Is there another command?  If so, it must follow this one (so that they do
; end), and there must be room for its reply.
;
	mov	si,[andPtr]
	test	si,si
	jz	dc7			; (carry is clear)
	lodsw
	cmp	al,ANDX_NONE
	je	dc7			; (carry is clear)
	mov	bx,[wcPtr]
	mov	[bx+1],al
	mov	dx,di
	sub	dx,offset outbuf + NB_LEN
	mov	[bx+3],dx		; (from the header's start)
	mov	dx,[outEnd]
	sub	dx,CMD_MAX
	cmp	dx,di			; is there room?
	jb	dc7			; no (carry is set)
	mov	si,[si]
	add	si,offset inbuf + NB_LEN
	jc	dc7
	cmp	si,[andPtr]
	jb	dc7
	cmp	si,[msgEnd]
	cmc
	jc	dc7
	jmp	dc0
dc7:	ret
ENDPROC	doCommand

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; checkShare
;
; Unless a command needs no share (CF_NOSHARE), gets the one for the message's
; tree ID (the share's number, from 1), which the client must have connected
; to, and checks that we allow changes to it, if the command makes any
; (CF_WRITE).
;
; Inputs:
;	AL = CF_*
;	BP -> CONN
;
; Outputs:
;	If carry clear, shrPtr -> SHARE; otherwise, AX = error
;
; Modifies:
;	AX, CX
;
; Called by:
;	doCommand, cmdOpen, cmdOpenX (checkWrite)
;
DEFPROC	checkShare
	test	al,CF_NOSHARE
	jnz	ck9			; (carry is clear)
	push	ax
	mov	cx,word ptr [inbuf + NB_LEN + SM_TID]
	dec	cx
	cmp	cx,SHARE_MAX		; a valid number?
	jae	ck8			; no
	mov	al,size SHARE
	mul	cl
	add	ax,offset SHARES
	mov	[shrPtr],ax
	mov	ax,1
	shl	ax,cl
	test	ds:[bp].CN_SHARES,ax	; has it connected to that one?
	jz	ck8			; no
	pop	cx
	DEFLBL	checkWrite,near		; CL = CF_*
	test	cl,CF_WRITE
	jz	ck9
	cmp	[readOnly],0		; /R?
	je	ck9			; no
	mov	ax,ERR_ACCDENIED
	stc
	ret
ck8:	pop	ax
	mov	ax,ERRSRV_TID
	stc
ck9:	ret
ENDPROC	checkShare

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; beginBytes
;
; Ends the reply's words (by setting their number) and begins its data bytes
; (doCommand sets their number).
;
; Inputs:
;	DI -> the end of the reply's words
;
; Outputs:
;	DI -> the reply's first byte
;
; Modifies:
;	CX, DI
;
; Called by:
;	cmdConnectX, cmdEcho, cmdNegotiate, cmdRead, cmdReadX, cmdSearch,
;	doCommand
;
DEFPROC	beginBytes
	push	bx
	mov	bx,[wcPtr]
	mov	cx,di
	sub	cx,bx
	shr	cx,1			; (the count itself is an odd byte)
	mov	[bx],cl
	pop	bx
	mov	[bcPtr],di
	inc	di
	inc	di
	ret
ENDPROC	beginBytes

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; closeFiles
;
; Closes every file that a connection's client has open.
;
; Inputs:
;	BP -> CONN
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, SI
;
; Called by:
;	closeConn
;
DEFPROC	closeFiles
	sub	bx,bx			; BX = handle
	mov	si,offset OWNERS
cf1:	cmp	[si],bp			; does the connection have it?
	jne	cf2			; no
	mov	word ptr [si],0
	mov	ah,DOS_HDL_CLOSE
	int	21h
cf2:	inc	si
	inc	si
	inc	bx
	cmp	bl,HDL_MAX
	jb	cf1
	ret
ENDPROC	closeFiles

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getFile
;
; Gets a file's handle, which is its file ID, if this connection has it open.
; After an OPEN in the same message (see doCommand), it's that file instead.
;
; Inputs:
;	SI -> file ID
;	BP -> CONN
;
; Outputs:
;	If carry clear, BX = handle, CX = the next word, and SI -> the word
;	after that; otherwise, AX = error
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	cmdClose, cmdInfoX, cmdSeek, cmdSetInfoX, seekFile, seekFileX
;
DEFPROC	getFile
	lodsw
	mov	bx,[andFile]
	inc	bx			; was one just opened?
	xchg	ax,bx
	jz	gf1			; no
	xchg	bx,ax
	dec	bx
gf1:	lodsw
	xchg	cx,ax
	mov	ax,ERR_BADHANDLE
	cmp	bx,HDL_MAX
	cmc
	jc	gf9
	shl	bx,1
	cmp	OWNERS[bx],bp		; is it this connection's?
	stc
	jne	gf9			; no
	shr	bx,1			; (carry is clear)
gf9:	ret
ENDPROC	getFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; newFile
;
; Records that this connection has a handle, and adds its file ID (which is
; the handle) to the reply.
;
; Inputs:
;	AX = handle
;	BP -> CONN
;	DI -> reply
;
; Outputs:
;	BX = handle, and DI advanced
;
; Modifies:
;	AX, BX, DI
;
; Called by:
;	cmdCreate, openFile (also via cmdOpenX)
;
DEFPROC	newFile
	stosw
	mov	[andFile],ax
	xchg	bx,ax
	shl	bx,1
	mov	OWNERS[bx],bp
	shr	bx,1
	ret
ENDPROC	newFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getSpec
;
; Converts a client's path to one of ours, by adding each of its names to the
; share's path; a "." is dropped, and a ".." drops the name before it, if any
; (if not, it's an error).  A name with a colon (eg, a drive or a device), or
; one that begins with a period, is also an error.  A "*" at the end means any
; extension, too (some clients expect that).  Then getPath (which calls
; getSpec) allows no wildcards, and getName (which calls getPath) doesn't
; allow the share's directory itself, either.
;
; Inputs:
;	BX -> path (a null-terminated string, after a format byte)
;	DX -> buffer (PATH_LEN bytes)
;
; Outputs:
;	If carry clear:
;		DX -> our path (null-terminated)
;		BX -> whatever follows the client's path
;		isRoot = nonzero if it's the share's directory
;		inRoot = nonzero if it's in the share's directory
;		isWild = nonzero if it has wildcards
;	Otherwise, AX = error
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	cmdSearch (getSpec), cmdCheck, cmdInfo (getPath), cmdCreate, cmdFile,
;	cmdOpen, cmdRename, cmdSetInfo (getName)
;
DEFPROC	getSpec
	push	si
	push	di
	lea	si,[bx+1]
	mov	di,dx
	sub	ax,ax
	mov	word ptr [isWild],ax	; and inRoot
	mov	bx,[shrPtr]
	mov	bx,[bx].SHR_PATH
gs1:	mov	al,[bx]
	inc	bx
	stosb
	test	al,al
	jnz	gs1
	dec	di
	mov	bx,di			; BX -> the end of the share's path
gs2:	lodsb
	call	isSlash
	je	gs2
	test	al,al			; the end?
	jz	gs8			; yes
	mov	cx,di			; CX -> the name's backslash
	mov	byte ptr [di],'\'
	inc	di
gs3:	cmp	al,' '			; an invalid character?
	jbe	gs7			; yes
	cmp	al,':'
	je	gs7
	cmp	al,'*'
	je	gs3a
	cmp	al,'?'
	jne	gs4
gs3a:	mov	[isWild],al
gs4:	stosb
	mov	ax,di
	sub	ax,dx
	cmp	ax,PATH_LEN - 4		; too long?
	jae	gs7			; yes
	lodsb
	call	isSlash
	je	gs5
	test	al,al			; the end of the name?
	jnz	gs3			; no
gs5:	dec	si
	xchg	bx,cx			; BX -> the name's backslash
	mov	[inRoot],1
	cmp	bx,cx			; is this the first name?
	je	gs5a			; yes
	dec	[inRoot]
gs5a:	cmp	byte ptr [bx+1],'.'
	jne	gs6a
	mov	ax,di
	sub	ax,bx
	cmp	al,2			; "."?
	je	gs6			; yes
	cmp	al,3
	jne	gs7
	cmp	byte ptr [bx+2],'.'	; ".."?
	jne	gs7			; no
	cmp	bx,cx			; is there a name before it?
	je	gs7			; no
gs5b:	dec	bx
	cmp	byte ptr [bx],'\'
	jne	gs5b
gs6:	mov	di,bx			; drop everything from there on
gs6a:	mov	bx,cx
	jmp	gs2
gs7:	mov	ax,ERR_NOPATH
	stc
	jmp	short gs9
gs8:	mov	[isRoot],al
	cmp	di,bx			; any names?
	jne	gs8a			; yes
	inc	[isRoot]
	cmp	byte ptr [di-1],':'	; a drive's root directory?
	jne	gs8a			; no
	mov	byte ptr [di],'\'
	inc	di
gs8a:	cmp	byte ptr [di-1],'*'	; does it end with a "*",
	jne	gs8c			; no
	mov	bx,di
gs8b:	dec	bx
	cmp	byte ptr [bx],'.'	; in a name without an extension?
	je	gs8c			; no
	cmp	byte ptr [bx],'\'
	jne	gs8b
	mov	word ptr [di],'*.'	; yes, so add one
	inc	di
	inc	di
gs8c:	mov	[di],al
	mov	bx,si
	clc
gs9:	pop	di
	pop	si
	ret
ENDPROC	getSpec

DEFPROC	getName
	mov	dx,offset pathBuf
	DEFLBL	getName2,near		; DX -> buffer
	call	getPath
	jc	gn9
	cmp	[isRoot],0
	je	gn9			; (carry is clear)
	mov	ax,ERR_ACCDENIED
	stc
gn9:	ret
ENDPROC	getName

DEFPROC	getPath
	call	getSpec
	jc	gp9
	cmp	[isWild],0
	je	gp9			; (carry is clear)
	mov	ax,ERR_NOPATH
	stc
gp9:	ret
ENDPROC	getPath

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; isSlash
;
; Checks for a backslash or slash.
;
; Inputs:
;	AL = character
;
; Outputs:
;	ZF set if it's either one
;
; Modifies:
;	None
;
; Called by:
;	endPath, getArgs, getSpec
;
DEFPROC	isSlash
	cmp	al,'\'
	je	is9
	cmp	al,'/'
is9:	ret
ENDPROC	isSlash

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; newChal
;
; Makes a connection's challenge (see lm_resp), which must be one that we
; haven't used before, so that a client's answer to another one is no use.
;
; Inputs:
;	BP -> CONN
;
; Outputs:
;	CN_CHAL updated
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	cmdNegotiate, openConn
;
DEFPROC	newChal
	inc	[chalNum]
	mov	ax,[chalNum]
	mov	ds:[bp].CN_CHAL,ax
	DOSUTIL	GETDATE,0		; AX = date
	mov	ds:[bp].CN_CHAL+2,ax
	DOSUTIL	GETTIME,0		; CX and DX = time (AX = packed time)
	mov	ds:[bp].CN_CHAL+4,cx
	mov	ds:[bp].CN_CHAL+6,dx
	ret
ENDPROC	newChal

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdNegotiate (72h)
;
; Chooses a dialect from the client's list (each a 2 and a string): the first
; of DIALECTS that's there, or if there are none, -1.  For LANMAN 1.0 (which
; DOS clients call "MICROSOFT NETWORKS 3.0"), we also tell the client our
; security mode, limits, time, and challenge.  Its passwords belong to shares,
; since the core dialect has no users, and are encrypted (see cmdConnectX).
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdNegotiate
	mov	dx,offset DIALECTS	; DX -> one of our dialects
cn0:	mov	si,bx
	sub	cx,cx			; CX = the client's number for it
cn1:	cmp	si,[inEnd]		; any more?
	jae	cn4			; no
	inc	si
	push	si
	push	di
	mov	di,dx
cn2:	lodsb
	scasb
	jne	cn3
	test	al,al			; the end of both names?
	jnz	cn2			; no
cn3:	pop	di
	pop	si
	je	cn6			; they're the same
cn3a:	lodsb
	test	al,al
	jnz	cn3a
	inc	cx
	jmp	cn1
cn4:	mov	si,dx
cn5:	lodsb
	test	al,al
	jnz	cn5
	mov	dx,si			; DX -> our next one
	cmp	dx,offset DIALECT_END
	jb	cn0
	mov	cx,-1
cn6:	xchg	ax,cx
	stosw
	cmp	dx,offset DIALECT_CORE	; is it LANMAN 1.0?
	jae	cn9			; no (carry is clear)
	mov	si,offset LAN_WORDS
	mov	cx,LAN_COUNT
	rep	movsw
	DOSUTIL	GETTIME,0
	stosw
	DOSUTIL	GETDATE,0
	stosw
	sub	ax,ax			; (our time zone is the client's)
	stosw
	mov	al,size CN_CHAL
	stosw
	mov	al,0
	stosw
	call	beginBytes
	call	newChal
	lea	si,[bp].CN_CHAL
	mov	cx,(size CN_CHAL) / 2
	rep	movsw
	DEFLBL	cmdNone,near		; (a command with nothing to do)
	clc
cn9:	ret
ENDPROC	cmdNegotiate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdSetup (73h, SESSION SETUP ANDX)
;
; LANMAN's login.  Since our shares have the passwords, not users, anyone can
; log in, and all that we need is the longest message that the client accepts.
; The word in the reply is zero.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdSetup
	lodsw
	cmp	ax,MSG_MIN
	jb	cu1
	cmp	ax,MSG_MAX
	ja	cu1
	mov	ds:[bp].CN_MAX,ax
cu1:	mov	cx,1
	jmp	putZeros
ENDPROC	cmdSetup

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdEcho (2Bh)
;
; Returns the request's bytes, once.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdEcho
	mov	ax,1
	stosw
	call	beginBytes
	mov	cx,[inEnd]
	sub	cx,bx			; CX = number of bytes
	mov	dx,di
	call	capCount
	mov	si,bx
	rep	movsb
	clc
	ret
ENDPROC	cmdEcho

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdConnect (70h, TREECONNECT)
;
; Connects to a share, whose name is in the first string (see findShare); the
; others are its password (as is) and the type of share (see useShare).
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdConnect
	lea	si,[bx+1]
	call	findShare		; BX -> SHARE, CX = its number
	jc	ct9
	inc	si
	mov	dx,si			; DX -> password
ct1:	lodsb
	test	al,al
	jnz	ct1
	inc	si			; SI -> type
	mov	ax,[bx].SHR_PASS
	test	ax,ax			; does it have a password?
	jz	ct2			; no
	push	si
	xchg	si,ax
	call	sameName		; yes, so is this the one?
	pop	si
	jne	ct8			; no
ct2:	call	useShare
	jc	ct9
	mov	ax,MSG_MAX
	stosw
	xchg	ax,cx
	stosw				; (carry is clear)
	ret
	DEFLBL	badPass,near
ct8:	mov	ax,ERRSRV_PASSWORD
	stc
ct9:	ret
ENDPROC	cmdConnect

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdConnectX (75h, TREE CONNECT ANDX)
;
; LANMAN's cmdConnect: the words are flags and the password's length, and the
; bytes are the password, the share's name, and the type.  The password is
; the client's answer to our challenge, so we compare it with our own.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdConnectX
	mov	ax,[si+2]		; AX = the password's length
	mov	dx,bx			; DX -> password
	mov	si,bx
	add	si,ax			; SI -> name
	jc	cv1
	cmp	si,[inEnd]
	jbe	cv2
cv1:	mov	ax,ERR_INVALID
	stc
	ret
cv2:	call	findShare		; BX -> SHARE, CX = its number
	jc	cv9
	cmp	[bx].SHR_PASS,0		; does it have a password?
	je	cv3			; no
	call	checkPass		; yes, so is this the answer?
	jne	badPass			; no
cv3:	call	useShare
	jc	cv9
	call	beginBytes
	mov	ax,':A'
	stosw
	mov	al,0
	stosb
	clc
cv9:	ret
ENDPROC	cmdConnectX

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findShare
;
; Finds a share, whose name follows the last backslash in the client's string.
;
; Inputs:
;	SI -> string
;
; Outputs:
;	SI -> whatever follows the string; if carry clear, BX -> SHARE and CX =
;	its number (from 1); otherwise, AX = error
;
; Modifies:
;	BX, CX, SI
;
; Called by:
;	cmdConnect, cmdConnectX
;
DEFPROC	findShare
	push	ax
	push	dx
fs1:	mov	dx,si			; DX -> the share's name
fs2:	lodsb
	cmp	al,'\'
	je	fs1
	test	al,al
	jnz	fs2
	push	si
	mov	bx,offset SHARES
	mov	cx,1
fs3:	mov	si,[bx].SHR_NAME
	cmp	si,1			; any more shares?
	jb	fs4			; no
	call	sameName
	je	fs4			; (carry is clear)
	add	bx,size SHARE
	inc	cx
	jmp	fs3
fs4:	pop	si
	pop	dx
	pop	ax
	jnc	fs9
	mov	ax,ERRSRV_SHARE
fs9:	ret
ENDPROC	findShare

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sameName
;
; Compares a client's share name or password (in any case) with ours (in upper
; case).  A drive's SHR_NAME may be its path (eg, "C:"), but its colon isn't
; part of the share's name.
;
; Inputs:
;	DX -> client's string
;	SI -> ours
;
; Outputs:
;	ZF set (and carry clear) if they're the same
;
; Modifies:
;	AX, SI
;
; Called by:
;	cmdConnect, findShare
;
DEFPROC	sameName
	push	di
	mov	di,dx
sn1:	mov	al,[di]
	inc	di
	call	up_case
	mov	ah,[si]
	inc	si
	cmp	ah,':'			; the end of a drive?
	jne	sn2			; no
	mov	ah,0
sn2:	cmp	al,ah
	jne	sn9
	test	al,al			; the end of both?
	jnz	sn1			; no
sn9:	pop	di
	ret
ENDPROC	sameName

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; useShare
;
; Lets a client use a share, if it wants a disk ("A:") or any type of share
; ("?????"), and puts its tree ID in the reply (and in the request, for any
; command that follows this one).
;
; Inputs:
;	BP -> CONN
;	CX = the share's number
;	SI -> type
;
; Outputs:
;	If carry set, AX = error
;
; Modifies:
;	AX
;
; Called by:
;	cmdConnect, cmdConnectX
;
DEFPROC	useShare
	mov	al,[si]
	cmp	al,'?'
	je	us1
	and	al,NOT 20h
	cmp	al,'A'
	mov	ax,ERRSRV_DEVICE
	stc
	jne	us9
us1:	mov	word ptr [inbuf + NB_LEN + SM_TID],cx
	mov	word ptr [outbuf + NB_LEN + SM_TID],cx
	mov	ax,1
	dec	cx
	shl	ax,cl
	inc	cx
	or	ds:[bp].CN_SHARES,ax	; (carry is clear)
us9:	ret
ENDPROC	useShare

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdMkdir (00h), cmdRmdir (01h), and cmdDelete (06h)
;
; Creates or removes a directory, or deletes a file.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdFile
	DEFLBL	cmdMkdir,near
	mov	ah,DOS_DSK_MKDIR
	jmp	short cl1
	DEFLBL	cmdRmdir,near
	mov	ah,DOS_DSK_RMDIR
	jmp	short cl1
	DEFLBL	cmdDelete,near
	mov	ah,DOS_DSK_DELETE
cl1:	push	ax
	call	getName
	pop	bx
	jc	cl9
	mov	ah,bh
	int	21h
cl9:	ret
ENDPROC	cmdFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdRename (07h)
;
; Renames a file or directory, or moves it to another directory.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdRename
	call	getName
	jc	rn9
	push	dx
	mov	dx,offset pathBuf2
	call	getName2
	pop	bx			; BX -> old name
	jc	rn9
	push	di
	mov	di,dx			; ES:DI -> new name
	mov	dx,bx			; DS:DX -> old name
	mov	ah,DOS_DSK_RENAME
	int	21h
	pop	di
rn9:	ret
ENDPROC	cmdRename

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdOpen (02h)
;
; Opens a file with an access mode (the low byte of the first word), which is
; DOS's, except that access 3 (execute) is another kind of reading, and that
; sharing modes past MODE_DENY_NONE (for FCBs) are MODE_COMPAT.  cmdOpenX uses
; its openFile and openDone entries: openFile needs SI -> the first word and
; DX -> our path, and openDone, AX = handle and SI = the first word.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdOpen
	call	getName			; DX -> our path
	jc	co9
	DEFLBL	openFile,near
	lodsb
	mov	ah,al
	and	al,03h			; AL = access
	cmp	al,3
	jne	co1
	mov	al,MODE_ACC_RO
co1:	mov	cl,CF_WRITE
	test	al,al			; only reading?
	jnz	co2			; no
	mov	cl,al
co2:	and	ah,70h			; AH = sharing mode
	cmp	ah,MODE_DENY_NONE
	jbe	co3
	mov	ah,MODE_COMPAT
co3:	or	al,ah
	push	ax
	call	checkWrite
	pop	bx
	jc	co9
	mov	al,bl
	push	ax
	mov	ah,DOS_HDL_OPEN
	int	21h
	pop	si			; SI = mode (low byte)
	jc	co9
	DEFLBL	openDone,near
	call	newFile			; BX = handle
	mov	ax,DOS_DSK_GETATTR
	int	21h
	xchg	ax,cx
	stosw
	mov	ax,DOS_HDL_GETTIME
	int	21h			; CX = time, DX = date
	call	unixTime
	stosw
	xchg	ax,dx
	stosw
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = size (READ and WRITE seek)
	stosw
	xchg	ax,dx
	stosw
	xchg	ax,si
	mov	ah,0
	stosw
	clc
co9:	ret
ENDPROC	cmdOpen

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdOpenX (2Dh, OPEN ANDX)
;
; LANMAN's cmdOpen, which can also create or empty a file: the words are flags,
; the mode (see cmdOpen), the attributes to search for, the attributes of a
; new file, its time (2 words), what to do (bits 0-1: 0 if it's an error for
; the file to exist, 1 to open it, or 2 to empty it; and bit 4: 1 to create it
; if it doesn't), and others that we don't need.  The path has no format byte,
; and the reply is cmdOpen's and 6 more words, whose third is what we did.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
OPENX_MODE	equ	2		; offsets of those words (after AndX's)
OPENX_ATTR	equ	6
OPENX_FUNC	equ	12

DEFPROC	cmdOpenX
	dec	bx
	call	getName			; DX -> our path
	jc	cq9
	mov	ax,DOS_DSK_GETATTR
	int	21h			; does it exist?
	mov	al,[si+OPENX_FUNC]
	mov	cx,2			; CX = 2 (created)
	jc	cq1			; no
	inc	cx			; CX = 3 (emptied)
	and	al,3
	mov	ah,0
	cmp	al,1
	je	cq2
	ja	cq3
	mov	ax,ERR_EXISTS		; (carry is set)
	ret
cq1:	test	al,10h			; create it?
	jnz	cq3			; yes
cq2:	inc	si
	inc	si
	call	openFile
	mov	cx,1			; CX = 1 (opened)
	jmp	short cq5
cq3:	push	cx
	mov	cl,CF_WRITE
	call	checkWrite
	jc	cq4
	mov	cx,[si+OPENX_ATTR]
	and	cx,ATTR_SET
	mov	ah,DOS_HDL_CREATE
	int	21h
	jc	cq4
	mov	si,[si+OPENX_MODE]
	call	openDone
cq4:	pop	cx
cq5:	jc	cq9
	push	cx
	mov	cx,2
	call	putZeros
	pop	ax
	stosw
	mov	cx,3
	jmp	putZeros
cq9:	ret
ENDPROC	cmdOpenX

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdCreate (03h) and cmdCreateNew (0Fh)
;
; Creates a file with the attributes in the first word (or empties a file that
; already exists, which is an error for cmdCreateNew), and opens it.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdCreate
	call	getName			; DX -> our path
	jc	cr9
cr1:	lodsw
	and	ax,ATTR_SET
	xchg	cx,ax
	mov	ah,DOS_HDL_CREATE
	int	21h
	jc	cr9
	call	newFile
	clc
cr9:	ret
	DEFLBL	cmdCreateNew,near
	call	getName
	jc	cr9
	mov	ax,DOS_DSK_GETATTR
	int	21h			; does it exist?
	jc	cr1			; no
	mov	ax,ERR_EXISTS
	stc
	ret
ENDPROC	cmdCreate

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdClose (04h)
;
; Closes a file, after setting its time, if there is one (see setTime).
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdClose
	push	si
	call	getFile			; BX = handle
	pop	si
	jc	ce9
	inc	si
	inc	si			; SI -> time
	call	setTime
	shl	bx,1
	mov	OWNERS[bx],0
	shr	bx,1
	mov	ah,DOS_HDL_CLOSE
	int	21h
ce9:	ret
ENDPROC	cmdClose

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdRead (0Ah)
;
; Reads from a file: the words are the file ID, a count (which we reduce, if
; that's more than the reply can hold), and an offset.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
READ_DATA	equ	10 + 2 + 3	; from the words to the data

DEFPROC	cmdRead
	call	seekFile		; BX = handle, CX = count
	jc	cd9
	lea	dx,[di+READ_DATA]
	call	capCount
	mov	ah,DOS_HDL_READ
	int	21h
	jc	cd9
	push	ax
	stosw				; the count
	mov	cx,4
	call	putZeros
	call	beginBytes
	mov	al,1			; a data block
	stosb
	pop	ax
	stosw				; and its length
	add	di,ax			; (carry is clear)
cd9:	ret
ENDPROC	cmdRead

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdReadX (2Eh, READ ANDX)
;
; LANMAN's cmdRead: the words are the file ID, an offset, a count, and others
; that we don't need.  The reply's words include the count and where the data
; is (from the header's start).
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
READX_DATA	equ	10 * 2 + 2	; from the words (after AndX's) to the
					; data
DEFPROC	cmdReadX
	call	seekFileX		; BX = handle, SI -> offset
	jc	cb9
	mov	cx,[si+4]
	lea	dx,[di+READX_DATA]
	call	capCount
	mov	ah,DOS_HDL_READ
	int	21h
	jc	cb9
	push	ax
	mov	ax,-1			; (bytes left, only for a pipe)
	stosw
	mov	cx,2
	call	putZeros
	pop	ax
	stosw				; the count
	xchg	ax,dx
	sub	ax,offset outbuf + NB_LEN
	stosw				; where the data is
	mov	cx,5
	call	putZeros
	call	beginBytes
	add	di,dx			; (carry is clear)
cb9:	ret
ENDPROC	cmdReadX

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; capCount
;
; Reduces a count of bytes to what the reply has room for.
;
; Inputs:
;	CX = count
;	DX -> where they go in the reply
;
; Outputs:
;	CX = count
;
; Modifies:
;	AX, CX
;
; Called by:
;	cmdEcho, cmdRead, cmdReadX
;
DEFPROC	capCount
	mov	ax,[outEnd]
	sub	ax,dx
	cmp	cx,ax
	jbe	cc1
	xchg	cx,ax
cc1:	ret
ENDPROC	capCount

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdWrite (0Bh)
;
; Writes to a file: the words are the file ID, a count, and an offset, and the
; bytes are a 1, the count again, and the data.  As in DOS, a count of zero
; sets the file's size.  cmdWriteX uses its writeData entry, with BX = handle,
; CX = count, and DX -> data.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdWrite
	push	bx
	call	seekFile		; BX = handle, CX = count
	pop	dx
	jc	cw9
	add	dx,3			; DX -> the data
	DEFLBL	writeData,near
	mov	ax,[inEnd]
	sub	ax,dx
	jae	cw1
	sub	ax,ax			; AX = bytes of data
cw1:	cmp	ax,cx			; is all of it here?
	mov	ax,ERR_INVALID
	jb	cw9			; no
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	cw9
	stosw				; the bytes written
cw9:	ret
ENDPROC	cmdWrite

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdWriteX (2Fh, WRITE ANDX)
;
; LANMAN's cmdWrite: the words are the file ID, an offset, a time-out (2
; words), the mode, 2 words that we don't need, the count, and where the data
; is (from the header's start).  Here, a count of zero does nothing.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdWriteX
	call	seekFileX		; BX = handle, SI -> offset
	jc	cy9
	mov	cx,[si+14]
	mov	dx,[si+16]
	add	dx,offset inbuf + NB_LEN
	mov	ax,ERR_INVALID
	jc	cy9
	jcxz	cy1
	call	writeData
	jc	cy9
	mov	cx,3
	jmp	short cy2
cy1:	mov	cl,4
cy2:	jmp	putZeros
cy9:	ret
ENDPROC	cmdWriteX

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdSeek (12h)
;
; Changes a file's position, which matters only to a client that wants the
; result (eg, the file's size): the words are the file ID, DOS's method, and
; the distance.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdSeek
	call	getFile			; BX = handle, CX = method
	jc	ck1
	mov	al,cl
	call	seekTo
	jc	ck1
	stosw
	xchg	ax,dx
	stosw
ck1:	ret
ENDPROC	cmdSeek

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; seekFile
;
; Gets the file, count, and offset of a READ or WRITE, and seeks to it; its
; seekFileX entry is for READ ANDX and WRITE ANDX, which have no count before
; the offset, and its seekTo entry seeks with any method.
;
; Inputs:
;	SI -> words (or for seekTo, AL = method, BX = handle, SI -> distance)
;
; Outputs:
;	If carry clear, BX = handle, CX = count (modified by seekFileX and
;	seekTo), DX:AX = position, and SI -> offset; otherwise, AX = error
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	cmdRead, cmdReadX (seekFileX), cmdSeek (seekTo), cmdWrite, cmdWriteX
;	(seekFileX)
;
DEFPROC	seekFile
	call	getFile			; BX = handle, CX = count
	jc	sk9
	push	cx
	mov	al,SEEK_BEG
	call	seekTo
	pop	cx
sk9:	ret
	DEFLBL	seekFileX,near
	call	getFile			; BX = handle
	jc	sk9
	dec	si
	dec	si			; SI -> offset
	mov	al,SEEK_BEG
	DEFLBL	seekTo,near
	mov	dx,[si]
	mov	cx,[si+2]		; CX:DX = distance
	mov	ah,DOS_HDL_SEEK
	int	21h
	ret
ENDPROC	seekFile

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdInfo (08h, QUERY INFORMATION) and cmdCheck (10h, CHECK DIRECTORY)
;
; cmdInfo returns the attributes, time, and size of a file or directory (and
; 5 reserved words), and cmdCheck returns only whether it's a directory.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdInfo
	call	findPath
	jc	ci9
	mov	al,[dta].FFB_ATTR
	mov	ah,0
	stosw
	mov	cx,word ptr [dta].FFB_TIME
	mov	dx,word ptr [dta].FFB_DATE
	call	unixTime
	stosw
	xchg	ax,dx
	stosw
	mov	ax,word ptr [dta].FFB_SIZE
	stosw
	mov	ax,word ptr [dta].FFB_SIZE+2
	stosw
	mov	cx,5
	DEFLBL	putZeros,near		; CX = words
	sub	ax,ax
	rep	stosw			; (carry is clear)
ci9:	ret
	DEFLBL	cmdCheck,near
	call	findPath
	jc	ck7
	test	[dta].FFB_ATTR,DIRATTR_SUBDIR
	jnz	ci9			; (carry is clear)
ck7:	mov	ax,ERR_NOPATH
	stc
	ret
ENDPROC	cmdInfo

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdInfoX (23h, QUERY INFORMATION2) and cmdSetInfoX (22h, SET INFORMATION2)
;
; LANMAN's cmdInfo and cmdSetInfo for an open file: the words are the file ID
; (which is all that cmdInfoX needs), and the dates and times that the file
; was created, last read, and last written (the only one that we have, so it's
; all three in a reply).  A reply also has the file's size, and the same for
; its space, and its attributes, which are zero, since DOS has no function
; that gets an open file's.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdInfoX
	call	getFile			; BX = handle
	jc	cz9
	mov	ax,DOS_HDL_GETTIME
	int	21h			; CX = time, DX = date
	mov	si,3
cz1:	mov	ax,dx
	stosw
	mov	ax,cx
	stosw
	dec	si
	jnz	cz1
	sub	cx,cx
	sub	dx,dx
	mov	ax,DOS_HDL_SEEKEND
	int	21h			; DX:AX = size
	mov	cl,2
cz2:	stosw
	xchg	ax,dx
	stosw
	xchg	ax,dx
	loop	cz2
	mov	cl,1
	jmp	putZeros
	DEFLBL	cmdSetInfoX,near
	call	getFile			; BX = handle, SI -> 3rd word
	jc	cz9
	mov	dx,[si+6]
	mov	cx,[si+8]
	test	dx,dx			; is there a date?
	jz	cz9			; no (carry is clear)
	mov	ax,DOS_HDL_SETTIME
	int	21h
cz9:	ret
ENDPROC	cmdInfoX

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findPath
;
; Finds a path's entry, which for the share's own directory is made up (a
; directory without a time), since a root directory has none.
;
; Inputs:
;	BX -> path
;
; Outputs:
;	If carry clear, dta = the entry; otherwise, AX = error
;
; Modifies:
;	AX, BX, CX, DX
;
; Called by:
;	cmdCheck, cmdInfo
;
DEFPROC	findPath
	mov	dx,offset pathBuf
	call	getPath
	jc	fp9
	cmp	[isRoot],0
	jne	fp1
	mov	cx,ATTR_FIND
	mov	ah,DOS_DSK_FFIRST
	int	21h
	ret
fp1:	push	di
	mov	di,offset dta + FFB_ATTR
	mov	al,DIRATTR_SUBDIR
	stosb
	mov	cx,(FFB_NAME - FFB_TIME) / 2
	call	putZeros
	pop	di
fp9:	ret
ENDPROC	findPath

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdSetInfo (09h)
;
; Sets a file's time, if there is one (see setTime), and its attributes: the
; words are the attributes, the time, and 5 reserved words.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdSetInfo
	call	getName			; DX -> our path
	jc	cs9
	lodsw
	and	ax,ATTR_SET
	push	ax
	mov	ax,[si]
	or	ax,[si+2]		; is there a time?
	jz	cs1			; no
	mov	ax,DOS_HDL_OPENRO
	int	21h
	jc	cs8
	xchg	bx,ax
	call	setTime
	mov	ah,DOS_HDL_CLOSE
	int	21h
	jc	cs8
	mov	dx,offset pathBuf
cs1:	pop	cx
	mov	ax,DOS_DSK_SETATTR
	int	21h
	ret
cs8:	pop	cx
cs9:	ret
ENDPROC	cmdSetInfo

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdSpace (80h, DISK INFORMATION)
;
; Returns the size of the share's drive, and its free space.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdSpace
	mov	bx,[shrPtr]
	mov	bx,[bx].SHR_PATH
	mov	dl,0			; DL = the default drive
	cmp	byte ptr [bx+1],':'	; does it have a drive?
	jne	cp1			; no
	mov	dl,[bx]
	sub	dl,'A' - 1
cp1:	mov	ah,DOS_DSK_GETINFO
	int	21h
	cmp	ax,-1			; did that fail?
	je	cp8			; yes
	xchg	ax,dx
	stosw				; total clusters
	xchg	ax,dx
	stosw				; sectors per cluster
	xchg	ax,cx
	stosw				; bytes per sector
	xchg	ax,bx
	stosw				; free clusters
	sub	ax,ax
	stosw
	ret
cp8:	mov	ax,ERR_NOTREADY
	stc
	ret
ENDPROC	cmdSpace

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; cmdSearch (81h, and LANMAN's 82h, FIND, and 83h, FIND UNIQUE)
;
; Finds files: the words are the most entries to return and the attributes of
; the files to include, and the bytes are a path (with wildcards), and to
; continue a search, the resume key of the last entry that it returned.  A
; search's path isn't needed to continue it (some clients don't send it),
; unless too many other searches have begun since (see FINDS).
;
; With the volume attribute, it finds the volume label of the share's drive.
; In the share's directory, "." and ".." aren't included.
;
; Inputs, Outputs, and Modifies:
;	See CMDTBL
;
DEFPROC	cmdSearch
	lodsw
	mov	[findMax],ax
	lodsw
	and	ax,1Fh
	mov	[findAttr],ax
	mov	dx,offset pathBuf
	call	getSpec
	jc	cx9a
	mov	[findNum],-1
	lea	si,[bx+3]		; SI -> resume key
	cmp	word ptr [bx+1],size SKEY ; is there one?
	jae	cx2			; yes
	mov	si,offset NO_KEY
	test	[findAttr],DIRATTR_VOLUME
	jz	cx1
	mov	[isWild],0		; (there's nothing to continue)
	mov	[inRoot],0
	mov	bx,[shrPtr]
	mov	bx,[bx].SHR_PATH
	mov	dx,offset ROOT_FILES + 2
	cmp	byte ptr [bx+1],':'	; does the path have a drive?
	jne	cx1			; no
	mov	ax,[bx]
	mov	word ptr [ROOT_FILES],ax
	dec	dx
	dec	dx
cx1:	call	findFirst
	jnc	cx4
cx8:	cmp	ax,ERR_NOFILE
	stc
	jne	cx9
cx8a:	mov	ax,ERR_NOMORE
	stc
cx9:	ret
cx9a:	jmp	cx9
;
; Continue a search: get it from FINDS if it's still there, or if not, begin
; it again (if we have its path).
;
cx2:	mov	al,[si].SK_FIND
	cmp	al,FIND_MAX		; is there any more?
	jae	cx8a			; no
	mov	[findNum],al
	call	findPtr			; BX -> FIND
	mov	al,[bx].FN_GEN
	cmp	al,[si].SK_GEN		; is it still the same search?
	jne	cx3			; no
	mov	ax,[bx].FN_SHARE
	cmp	ax,[shrPtr]		; and in the same share?
	jne	cx3			; no
	push	si
	push	di
	mov	al,[bx].FN_ROOT
	mov	[inRoot],al
	lea	si,[bx].FN_FFB
	mov	di,offset dta
	mov	cx,FIND_LEN
	rep	movsb
	pop	di
	pop	si
	jmp	short cx3a
cx3:	cmp	[isRoot],0		; do we have its path?
	jne	cx8a			; no
	call	findFirst
	jc	cx8
cx3a:	mov	ax,[si].SK_DIRNUM
	mov	word ptr [dta].FFB_DIRNUM,ax
	mov	ah,DOS_DSK_FNEXT
	int	21h
	jc	cx8
;
; Add entries to the reply, until there are enough, or no more.
;
cx4:	push	di			; save the number's address
	stosw
	call	beginBytes
	mov	al,5			; a variable block
	stosb
	stosw				; (its length)
	sub	dx,dx			; DX = number of entries
cx5:	cmp	dx,[findMax]
	jae	cx7
	lea	ax,[di+SENTRY_LEN]
	cmp	ax,[outEnd]		; is there room for another?
	ja	cx7			; no
	cmp	[inRoot],0
	je	cx5a
	cmp	[dta].FFB_NAME,'.'	; "." or ".." in the share's root?
	je	cx6			; yes, so skip it
cx5a:	call	putEntry
	inc	dx
cx6:	mov	ah,DOS_DSK_FNEXT
	int	21h
	jnc	cx5
cx7:	pop	bx
	test	dx,dx			; were there any?
	jz	cx7a			; no
	mov	[bx],dx
	mov	bx,[bcPtr]
	lea	ax,[di-5]
	sub	ax,bx
	mov	[bx+3],ax		; the block's length
	ret				; (carry is clear)
cx7a:	jmp	cx8a
	DEFLBL	cmdFindClose,near	; (a count of zero)
	mov	cx,1
	jmp	putZeros
ENDPROC	cmdSearch

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findFirst
;
; Begins a search, and if it has wildcards, adds it to FINDS (in place of the
; oldest one).
;
; Inputs:
;	DX -> path
;	findAttr = attributes
;
; Outputs:
;	If carry clear, dta = the first entry, and findNum = the search (-1 if
;	it isn't in FINDS); otherwise, AX = error
;
; Modifies:
;	AX, BX, CX
;
; Called by:
;	cmdSearch
;
DEFPROC	findFirst
	mov	cx,[findAttr]
	mov	ah,DOS_DSK_FFIRST
	int	21h
	jc	ff9
	cmp	[isWild],0
	je	ff9			; (carry is clear)
	mov	al,[findNext]
	mov	[findNum],al
	call	findPtr			; BX -> FIND
	inc	ax
	and	al,FIND_MAX - 1
	mov	[findNext],al
	inc	[bx].FN_GEN
	mov	al,[inRoot]
	mov	[bx].FN_ROOT,al
	mov	ax,[shrPtr]
	mov	[bx].FN_SHARE,ax
	push	si
	push	di
	mov	si,offset dta
	lea	di,[bx].FN_FFB
	mov	cx,FIND_LEN
	rep	movsb
	pop	di
	pop	si			; (carry is clear)
ff9:	ret
ENDPROC	findFirst

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; findPtr
;
; Returns a search's address.
;
; Inputs:
;	AL = search (less than FIND_MAX)
;
; Outputs:
;	BX -> FIND
;
; Modifies:
;	AH, BX
;
; Called by:
;	cmdSearch, findFirst, putEntry
;
DEFPROC	findPtr
	push	ax
	mov	ah,size FIND
	mul	ah
	add	ax,offset FINDS
	xchg	bx,ax
	pop	ax
	ret
ENDPROC	findPtr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; putEntry
;
; Adds an entry to a SEARCH reply, from dta.
;
; Inputs:
;	SI -> the request's resume key
;	DI -> reply
;
; Outputs:
;	DI advanced
;
; Modifies:
;	AX, BX, CX, DI
;
; Called by:
;	cmdSearch
;
DEFPROC	putEntry
	push	si
	push	si
	mov	al,[findNum]
	stosb
	cbw
	test	ax,ax			; is it in FINDS?
	jl	pe1			; no
	call	findPtr
	mov	ah,[bx].FN_GEN
pe1:	mov	bl,ah			; BL = its generation
	mov	si,offset dta + FFB_FILESPEC
	mov	cl,size SK_SPEC
	mov	ch,0
	rep	movsb
	mov	ax,word ptr [dta].FFB_DIRNUM
	stosw
	mov	al,bl
	stosb
	sub	ax,ax
	stosw
	pop	si
	add	si,SK_CLIENT
	movsw
	movsw
	mov	si,offset dta + FFB_ATTR
	mov	cl,FFB_NAME - FFB_ATTR
	rep	movsb
	mov	cl,size FFB_NAME
pe2:	lodsb
	stosb
	test	al,al			; the end of the name?
	loopnz	pe2			; no
	mov	al,0
	rep	stosb			; (nulls for the rest)
	pop	si
	ret
ENDPROC	putEntry

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; setTime
;
; Sets an open file's time, unless the time is 0 or -1 (no time).  An SMB time
; is the number of seconds since 1970, for which we use local time, as SMB.SYS
; does (see unixTime).
;
; Inputs:
;	BX = handle
;	SI -> SMB time
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	cmdClose, cmdSetInfo
;
DEFPROC	setTime
	lodsw
	mov	dx,[si]			; DX:AX = SMB time
	mov	cx,ax
	or	cx,dx			; 0?
	jz	tm0			; yes
	mov	cx,ax
	and	cx,dx
	inc	cx			; -1?
	jnz	tm0a			; no
tm0:	ret
tm0a:	push	bx
	shr	dx,1			; every DOS time is an even number of
	rcr	ax,1			; seconds, so DX:AX = pairs of seconds
	mov	bx,43200
	div	bx			; AX = days since 1970, DX = pairs left
	push	dx
;
; Get the date: every 4 years since 1980 have 1461 days, and the first of them
; is the leap year.
;
	sub	ax,3652			; AX = days since 1980
	jae	tm1
	sub	ax,ax			; (that's as early as a date can be)
tm1:	sub	dx,dx
	mov	bx,1461
	div	bx			; AX = groups of 4 years, DX = days
	shl	ax,1
	shl	ax,1
	xchg	cx,ax			; CX = years since 1980
	mov	bx,29			; BX = days in February
	xchg	ax,dx
	cmp	ax,366			; in the leap year?
	jb	tm2			; yes
	dec	ax			; (its extra day)
	dec	bx
	cwd
	push	bx
	mov	bx,365
	div	bx
	pop	bx
	add	cx,ax			; CX = years since 1980
	xchg	ax,dx			; AX = day of the year (from 0)
tm2:	push	cx
	mov	byte ptr [MONTHS+1],bl
	mov	si,offset MONTHS
	mov	ch,0
tm3:	mov	cl,[si]
	inc	si
	sub	ax,cx			; in this month?
	jae	tm3			; no
	add	ax,cx
	inc	ax			; AX = day (from 1)
	sub	si,offset MONTHS	; SI = month (from 1)
	pop	dx
	mov	cl,4
	shl	dx,cl
	or	dx,si
	inc	cx
	shl	dx,cl
	or	dx,ax			; DX = DOS date
	pop	ax			; AX = pairs of seconds
	push	dx
	sub	dx,dx
	mov	bx,30
	div	bx			; AX = minutes, DX = pairs left
	mov	cx,dx
	sub	dx,dx
	shl	bx,1
	div	bx			; AX = hours, DX = minutes left
	mov	bx,cx
	mov	cl,6
	shl	ax,cl
	or	ax,dx
	dec	cx
	shl	ax,cl
	or	ax,bx
	xchg	cx,ax			; CX = DOS time
	pop	dx
	pop	bx
	mov	ax,DOS_HDL_SETTIME
	int	21h
	ret
ENDPROC	setTime

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unixTime
;
; Converts a DOS time and date to an SMB time (the opposite of setTime; see
; unix_time in smb.asm, which is the same).
;
; Inputs:
;	CX = time
;	DX = date
;
; Outputs:
;	DX:AX = SMB time (0 if there's no date)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	cmdInfo, cmdOpen
;
DEFPROC	unixTime
	mov	ax,dx
	test	ax,ax			; is there a date?
	jz	ut9			; no (DX:AX = 0)
	push	bx
	push	si
	push	cx			; save the time
	mov	bx,dx			; BX = date
	mov	cl,5
	shr	dx,cl
	and	dx,0Fh			; DX = month (1-12)
	mov	byte ptr [MONTHS+1],28
	test	bh,06h			; a leap year?
	jnz	ut1			; no
	inc	byte ptr [MONTHS+1]
ut1:	and	ax,1Fh			; AX = day (from 1)
	mov	si,offset MONTHS
	mov	ch,0
ut2:	dec	dx			; any more months before it?
	jle	ut3			; no
	mov	cl,[si]
	inc	si
	add	ax,cx
	jmp	ut2
ut3:	xchg	si,ax			; SI = day of the year (from 1)
	mov	cl,9
	shr	bx,cl			; BX = years since 1980
	mov	ax,365
	mul	bx
	add	si,ax
	add	bx,3
	shr	bx,1
	shr	bx,1			; BX = leap days in those years
	lea	ax,[bx+si+3652-1]	; AX = days since 1970
	mov	cx,43200
	mul	cx
	shl	ax,1
	rcl	dx,1			; DX:AX = seconds to the date
	pop	bx			; BX = time
	push	dx
	push	ax
	mov	ax,bx
	mov	cl,11
	shr	ax,cl
	mov	cx,3600
	mul	cx			; DX:AX = seconds to the hour
	xchg	si,ax
	mov	ax,bx
	mov	cl,5
	shr	ax,cl
	and	al,3Fh
	mov	cl,60
	mul	cl			; AX = seconds to the minute
	and	bx,1Fh
	shl	bx,1
	add	ax,bx
	add	ax,si
	adc	dx,0			; DX:AX = seconds in the day
	pop	cx
	add	ax,cx
	pop	cx
	adc	dx,cx
	pop	si
	pop	bx
ut9:	ret
ENDPROC	unixTime

;
; The commands: each has its code, the fewest words that it needs, CF_NOSHARE
; if it doesn't need a share, CF_WRITE if /R doesn't allow it, CF_ANDX if it's
; an AndX command, and its procedure.
;
CF_NOSHARE	equ	80h
CF_WRITE	equ	40h
CF_ANDX		equ	20h
CF_WORDS	equ	1Fh

CMD		macro	code,flags,proc
		db	code,flags
		dw	proc
		endm

CMDTBL		label	byte
		CMD	00h,CF_WRITE,cmdMkdir
		CMD	01h,CF_WRITE,cmdRmdir
		CMD	02h,2,cmdOpen
		CMD	03h,CF_WRITE+3,cmdCreate
		CMD	04h,3,cmdClose
		CMD	05h,1,cmdNone		; FLUSH
		CMD	06h,CF_WRITE+1,cmdDelete
		CMD	07h,CF_WRITE+1,cmdRename
		CMD	08h,0,cmdInfo
		CMD	09h,CF_WRITE+3,cmdSetInfo
		CMD	0Ah,4,cmdRead
		CMD	0Bh,CF_WRITE+4,cmdWrite
		CMD	0Fh,CF_WRITE+3,cmdCreateNew
		CMD	10h,0,cmdCheck
		CMD	11h,CF_NOSHARE,cmdNone	; EXIT
		CMD	12h,4,cmdSeek
		CMD	22h,CF_WRITE+7,cmdSetInfoX
		CMD	23h,1,cmdInfoX
		CMD	2Bh,CF_NOSHARE+1,cmdEcho
		CMD	2Dh,CF_ANDX+15,cmdOpenX
		CMD	2Eh,CF_ANDX+10,cmdReadX
		CMD	2Fh,CF_ANDX+CF_WRITE+12,cmdWriteX
		CMD	70h,CF_NOSHARE,cmdConnect
		CMD	71h,CF_NOSHARE,cmdNone	; TREEDISCONNECT
		CMD	72h,CF_NOSHARE,cmdNegotiate
		CMD	73h,CF_NOSHARE+CF_ANDX+10,cmdSetup
		CMD	75h,CF_NOSHARE+CF_ANDX+4,cmdConnectX
		CMD	80h,0,cmdSpace
		CMD	81h,2,cmdSearch
		CMD	82h,2,cmdSearch		; FIND,
		CMD	83h,2,cmdSearch		; FIND UNIQUE,
		CMD	84h,0,cmdFindClose	; and FIND CLOSE
		db	-1

ATTR_SET	equ	27h	; attributes that can be set: read-only,
				; hidden, system, and archive
ATTR_FIND	equ	16h	; hidden, system, and directories

DIALECTS	db	"LANMAN1.0",0,"MICROSOFT NETWORKS 3.0",0
DIALECT_CORE	db	"PC NETWORK PROGRAM 1.0",0
DIALECT_END	equ	$
;
; The words of a LANMAN NEGOTIATE reply after the dialect's: the security mode
; (2: shares have the passwords, and they're encrypted), the longest message,
; one request and one connection at a time, and no "raw" mode or session key.
;
LAN_WORDS	dw	2,MSG_MAX,1,1,0,0,0
LAN_COUNT	equ	($ - LAN_WORDS) / 2
ROOT_FILES	db	"A:\*.*",0
NO_KEY		db	size SKEY dup (0)
MONTHS		db	31,28,31,30,31,30,31,31,30,31,30,31

findNum		db	0		; the search's number (see FINDS)
findNext	db	0		; the next one to replace
isRoot		db	0		; see getSpec
isWild		db	0		; (isWild and inRoot are cleared
inRoot		db	0		; together)
	even
shrPtr		dw	0		; -> SHARE
msgEnd		dw	0		; -> the end of the message
inEnd		dw	0		; -> the end of the request's bytes
outEnd		dw	0		; -> the most that a reply can have
wcPtr		dw	0		; -> the reply's number of words
bcPtr		dw	0		; -> the reply's number of bytes (or 0)
andPtr		dw	0		; -> the request's AndX words (or 0)
andFile		dw	0		; a file opened by the message (or -1)
chalNum		dw	0		; the number of challenges so far
findMax		dw	0		; the most entries to return
findAttr	dw	0		; attributes to find
OWNERS		dw	HDL_MAX dup (0)	; each file's CONN (0 if it isn't ours)
FINDS		db	FIND_MAX * size FIND dup (0)

	COMHEAP	<BUF_LEN * 2 + PATH_LEN * 2 + 512>

inbuf		equ	$
outbuf		equ	inbuf + BUF_LEN
pathBuf		equ	outbuf + BUF_LEN
pathBuf2	equ	pathBuf + PATH_LEN
	public	inbuf,outbuf,pathBuf

CODE	ends

	end
