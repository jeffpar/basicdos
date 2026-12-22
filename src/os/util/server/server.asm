;
; BASIC-DOS SMB Server
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage: SERVER path[=name][,password]... [/N[:name]] [/R]
;
; Shares directories with other computers on the network (eg, BASIC-DOS's
; NET USE, through SMB.SYS), as a server that speaks SMB's original "core"
; dialect ("PC NETWORK PROGRAM 1.0") and LAN Manager's first one ("LANMAN1.0"),
; until CTRLC ends it.  Anyone can use a share that has no password, and with
; /R, only to read it.  It answers at TCP port 445, or with /N, at port 139,
; for clients that need NetBIOS sessions (it accepts a session at either one,
; with any name), and then TCP.SYS answers the network's queries for our
; NetBIOS name, which is BASICDOS unless /N gives another.
;
; Each of its CONN_MAX connections is a "TCP::port,NOWAIT" handle (see
; TCP.SYS), which waits for a client without making us wait, so the main loop
; checks each one in turn, and sleeps for a tick if none of them has anything
; for us.  A request is one message, which we read into inbuf and answer from
; outbuf (see doCommand, in srvcmd.asm).  A request depends on nothing from
; earlier ones but the client's shares (see CONN), its open files, and an
; unfinished search (see FINDS).
;
	DOSFUNC equ 1
	DOSPSP	equ 1
	DOSFFB	equ 1
	include	macros.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	disk.inc
	include	server.inc

CODE	segment word public 'CODE'

	EXTNEAR	<closeFiles,doCommand,isSlash,newChal>
	EXTBYTE	<inbuf,outbuf,pathBuf>

	org	100h

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; main
;
; Gets the arguments (see getArgs), checks that each share's path is a
; directory, opens the connections, displays our address, and then serves
; each connection that has a request, forever.  A connection that ends is
; closed (with its files), and opened again for the next client.
;
; Inputs:
;	DS = ES = SS = CS = PSP
;
; Outputs:
;	None (it exits only on an error, or CTRLC)
;
; Modifies:
;	Any
;
; Called by:
;	DOS (runs the program)
;
	ASSUME	CS:CODE, DS:CODE, ES:CODE, SS:CODE
DEFPROC	main
	include	chkdos.inc
	call	getArgs
;
; A critical error (eg, a drive without a diskette) must fail the client's
; request, not wait for someone to answer a prompt here.
;
	mov	dx,offset critErr
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSERROR
	int	21h
;
; DOS normally acts on a CTRLC only in a console function, and we don't use
; any once the server starts, so have it check in every function.
;
	mov	dx,offset ctrlC
	mov	ax,(DOS_MSC_SETVEC SHL 8) OR INT_DOSCTRLC
	int	21h
	mov	dl,1
	call	setCtrlC
	mov	dx,offset dta
	mov	ah,DOS_DSK_SETDTA
	int	21h
	mov	bx,offset SHARES
m1:	call	checkPath
	add	bx,size SHARE
	cmp	[bx].SHR_NAME,0		; any more shares?
	jne	m1			; yes
	mov	bp,offset CONNS
m2:	call	openConn
	jc	m8
	add	bp,size CONN
	cmp	bp,offset CONNS + CONN_MAX * size CONN
	jb	m2
;
; TCP.SYS has an address now (from a DHCP server, if necessary), which is the
; first thing in its statistics.
;
	mov	bx,[CONNS].CN_HDL
	mov	si,offset inbuf		; (drivers use DS:SI)
	mov	cx,BUF_LEN
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_RCVCDATA
	int	21h
	jc	m8
	mov	cx,4
	add	si,cx
m3:	dec	si
	mov	al,[si]
	mov	ah,0
	push	ax
	loop	m3
	DOSUTIL	PRINTF
	db	"Server is at %d.%d.%d.%d",13,10,0
	add	sp,4 * 2
;
; The main loop: DI counts the connections that had a request.
;
m4:	mov	bp,offset CONNS
	sub	di,di
m5:	mov	bx,ds:[bp].CN_HDL
	test	bx,bx			; is the connection open?
	jz	m6			; no (so try again)
	call	inCount			; AX = bytes waiting
	jc	m6			; it has ended
	test	ax,ax
	jz	m7			; none
	inc	di
	push	di
	call	serve
	pop	di
	jnc	m7
m6:	call	closeConn
	call	openConn		; (if it fails, we'll try again)
m7:	add	bp,size CONN
	cmp	bp,offset CONNS + CONN_MAX * size CONN
	jb	m5
	test	di,di			; was there anything to do?
	jnz	m4			; yes
	call	waitTick
	jmp	m4
;
; Report a connection that we couldn't open (AX = error).
;
m8:	mov	dx,offset FIND_ERR
	cmp	ax,ERR_NOFILE		; no TCP.SYS?
	je	m8a			; yes
	mov	dx,offset LOAD_ERR
	cmp	ax,ERR_NOMEMORY
	je	m8a
	mov	dx,offset OPEN_ERR	; (eg, no DHCP server)
m8a:	EPRINTF	<"Unable to %s">,<13,10>,ax,dx
	DEFLBL	errExit,near
	mov	dl,0
	call	setCtrlC
	mov	ax,(DOS_PSP_RETURN SHL 8) OR 1
	int	21h
ENDPROC	main

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; critErr
;
; Our critical error handler (INT 24h), which fails the DOS function.
;
; Inputs:
;	See dev_error
;
; Outputs:
;	AL = CRERR_FAIL
;
; Modifies:
;	AL
;
; Called by:
;	DOS (see main)
;
DEFPROC	critErr,far
	mov	al,CRERR_FAIL
	iret
ENDPROC	critErr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ctrlC
;
; Our CTRLC handler (INT 23h), which ends the program, after restoring the
; session's normal CTRLC checking (DOS doesn't); setCtrlC (below) sets it.
;
; Inputs:
;	None (setCtrlC: DL = 1 to check for CTRLC in every function, or 0)
;
; Outputs:
;	Carry set, which tells DOS to end the program
;
; Modifies:
;	AX, DL
;
; Called by:
;	DOS (see main), main (setCtrlC)
;
DEFPROC	ctrlC,far
	mov	dl,0
	call	setCtrlC
	stc
	ret
ENDPROC	ctrlC

DEFPROC	setCtrlC
	mov	ax,(DOS_MSC_CTRLC SHL 8) OR 1
	int	21h
	ret
ENDPROC	setCtrlC

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; getArgs
;
; Fills SHARES from the command line's path[=name][,password] arguments (in
; upper case), and handles /N and /R; anything else (or no shares) is a usage
; error.  /N's name goes in nbDesc in its encoded form (see nb_name in
; smb.asm), blank-padded to 15 characters.  The path comes first because
; COMMAND ends a command at a drive's colon unless the drive is the start of
; a word (see chkColon).  Without a name, a share's
; name is the last one in its path, or its drive (see cmdConnect).  A path's
; trailing slash is dropped (so a drive's root directory is just its drive,
; eg, "C:"), since we add one before every name.
;
; Inputs:
;	DS = ES = PSP
;
; Outputs:
;	SHARES, descPtr, nbDesc, and readOnly
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	getArgs
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch character
	mov	si,PSP_CMDTAIL
	lodsb
	cbw
	xchg	bx,ax
	mov	byte ptr [si+bx],0	; end the command line with a null
	sub	cx,cx
	DOSUTIL	STRUPR
	mov	di,offset SHARES
ga1:	lodsb
	test	al,al			; the end?
	jz	ga8			; yes
	cmp	al,' '			; a blank?
	jbe	ga1			; yes
	cmp	al,dl			; a switch?
	jne	ga3			; no
	lodsb
	cmp	al,'N'
	jne	ga2
	mov	[descPtr],offset nbDesc	; port 139
	cmp	byte ptr [si],':'	; our name?
	jne	ga2a			; no
	inc	si
	cmp	byte ptr [si],' '	; is it empty?
	jbe	ga9			; yes
	call	encName
	jmp	short ga2a
ga2:	cmp	al,'R'
	jne	ga9
	mov	[readOnly],al
ga2a:	cmp	byte ptr [si],' '	; the end of the switch?
	ja	ga9			; no
	jmp	ga1
ga3:	cmp	di,offset SHARES + SHARE_MAX * size SHARE
	je	ga9			; too many
	dec	si
	mov	[di].SHR_PATH,si
	mov	[di].SHR_NAME,si
ga4:	lodsb
	cmp	al,' '			; the end of the argument?
	jbe	ga6			; yes
	cmp	al,','
	je	ga5b
	cmp	al,'='
	je	ga5
	cmp	al,':'
	je	ga4a
	call	isSlash
	jne	ga4
ga4a:	mov	al,[si]
	cmp	al,' '			; is it the end of the path?
	jbe	ga4			; yes
	cmp	al,','
	je	ga4
	cmp	al,'='
	je	ga4
	call	isSlash			; (eg, "C:\" has only its drive)
	je	ga4
	mov	[di].SHR_NAME,si	; no, so this may be the last name
	jmp	ga4
ga5:	call	endPath			; end the path
	mov	[di].SHR_NAME,si	; and use the name after it
ga5a:	lodsb
	cmp	al,','
	je	ga5b
	cmp	al,' '
	ja	ga5a
ga6:	call	endPath
	jmp	short ga6a
ga8:	cmp	di,offset SHARES	; any shares?
	je	ga9			; no
	ret
ga9:	mov	ax,(DOS_PSP_RETURN SHL 8) OR ERR_USAGE
	int	21h
;
; A password can't have a colon, which COMMAND (usually) and sameName take as
; the end of something.
;
ga5b:	call	endPath			; end the path (or the name)
	mov	[di].SHR_PASS,si	; and use the password after it
ga5c:	lodsb
	cmp	al,':'
	je	ga9
	cmp	al,' '
	ja	ga5c
	mov	byte ptr [si-1],0
	lea	bx,[si-2]
	sub	bx,[di].SHR_PASS	; BX = its length - 1
	cmp	bx,PASS_MAX
	jae	ga9			; none, or it's too long
ga6a:	mov	bx,[di].SHR_NAME
	cmp	byte ptr [bx],0		; is there a name?
	je	ga9			; no
	add	di,size SHARE
	test	al,al			; the end of the command line?
	jz	ga8			; yes
	jmp	ga1
;
; End a path (or a name) at SI-1 with a null, in place of any slash there.
;
endPath:lea	bx,[si-1]
	push	ax
	mov	al,[bx-1]
	call	isSlash
	jne	ga7
	dec	bx
ga7:	mov	byte ptr [bx],0
	pop	ax
	ret
;
; Encode the name at SI in nbName, blank-padded to 15 characters.
;
encName:push	di
	mov	di,offset nbName
	mov	cx,15
en1:	mov	al,' '
	cmp	al,[si]			; the end of the name?
	jae	en2			; yes
	lodsb
	cmp	al,dl			; a switch that needs a blank first?
	je	ga9			; yes
en2:	db	0D4h,10h		; AAM 16 (AH = AL / 16, AL = the rest)
	xchg	ah,al
	add	ax,'AA'
	stosw
	loop	en1
	pop	di
	ret
ENDPROC	getArgs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; checkPath
;
; Checks that a share's path is a directory (an empty one is fine), and exits
; with an error if it isn't.
;
; Inputs:
;	BX -> SHARE
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	checkPath
	mov	si,[bx].SHR_PATH
	mov	di,offset inbuf
cp1:	lodsb
	stosb
	test	al,al
	jnz	cp1
	dec	di
	mov	si,offset ALL_FILES
	movsw
	movsw
	movsb				; add "\*.*" and a null
	mov	dx,offset inbuf
	mov	cx,DIRATTR_SUBDIR
	mov	ah,DOS_DSK_FFIRST
	int	21h
	jnc	cp9
	cmp	ax,ERR_NOFILE		; just empty?
	je	cp9			; yes
	mov	dx,[bx].SHR_PATH
	cmp	ax,ERR_BADDRIVE
	je	cp8
	EPRINTF	<"Unable to find %s">,<13,10>,ax,dx
	jmp	errExit
cp8:	PRINTF	<"Invalid drive",13,10>
	jmp	errExit
cp9:	ret
ENDPROC	checkPath

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; openConn
;
; Opens a connection, which waits for a client (see tcp_open in TCP.SYS), and
; which no shares are open to yet.
;
; Inputs:
;	BP -> CONN
;
; Outputs:
;	CONN updated; carry set if it couldn't be opened (AX = error)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	main
;
DEFPROC	openConn
	mov	ds:[bp].CN_SHARES,0
	mov	ds:[bp].CN_MAX,MSG_MAX
	call	newChal
	mov	dx,[descPtr]
	mov	ax,DOS_HDL_OPENRW
	int	21h
	mov	ds:[bp].CN_HDL,ax
	jnc	oc9
	mov	ds:[bp].CN_HDL,0
oc9:	ret
ENDPROC	openConn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; closeConn
;
; Closes a connection (if it's open), and the files that its client had open.
;
; Inputs:
;	BP -> CONN
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, SI
;
; Called by:
;	main
;
DEFPROC	closeConn
	call	closeFiles
	mov	bx,ds:[bp].CN_HDL
	test	bx,bx
	jz	cc9
	mov	ah,DOS_HDL_CLOSE
	int	21h
cc9:	ret
ENDPROC	closeConn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; serve
;
; Reads a message from a connection, and if it's a request, answers it.
;
; Inputs:
;	BP -> CONN
;
; Outputs:
;	Carry set if the connection should be closed (eg, it has ended, or the
;	message isn't valid)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	main
;
DEFPROC	serve
	mov	dx,offset inbuf
	mov	cx,NB_LEN
	call	readAll
	jc	sv9
	mov	ax,word ptr [inbuf]	; AL = type, AH = length's high bits
	mov	cx,word ptr [inbuf+2]
	xchg	ch,cl			; CX = length
	cmp	ah,1			; more than 64K?
	cmc
	jc	sv9			; yes
	cmp	cx,MSG_MAX + 1		; or more than we have room for?
	cmc
	jc	sv9			; yes
	push	ax
	push	cx
	call	readAll			; DX -> the end of the message
	pop	cx
	pop	ax
	jc	sv9
	cmp	al,NB_KEEPALIVE
	je	sv9			; (carry is clear)
	mov	di,offset outbuf
	cmp	al,NB_REQUEST		; a session request?
	jne	sv1			; no
	mov	ax,NB_ACCEPT
	stosw
	sub	ax,ax
	stosw
	jmp	short sv2
sv1:	cmp	al,NB_MESSAGE		; a message?
	stc
	jne	sv9			; no
	call	doCommand		; DI -> the end of the reply
	jc	sv9			; it wasn't valid
	lea	ax,[di-NB_LEN]
	sub	ax,offset outbuf	; AX = its length
	xchg	ah,al
	mov	word ptr [outbuf],NB_MESSAGE
	mov	word ptr [outbuf+2],ax
sv2:	mov	dx,offset outbuf
	mov	cx,di
	sub	cx,dx
	mov	bx,ds:[bp].CN_HDL
	mov	ah,DOS_HDL_WRITE
	int	21h
	jc	sv9
	cmp	ax,cx			; carry set if it wasn't all sent
sv9:	ret
ENDPROC	serve

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; readAll
;
; Reads bytes from a connection, waiting for them to arrive, but only for
; READ_TICKS without any, since every other client is waiting, too.
;
; Inputs:
;	BP -> CONN
;	CX = count
;	DX -> buffer
;
; Outputs:
;	Carry clear if successful, with DX advanced; otherwise, carry set
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	serve
;
DEFPROC	readAll
	mov	bx,ds:[bp].CN_HDL
ra1:	mov	si,READ_TICKS
ra2:	test	cx,cx			; any more to read?
	jz	ra9			; no (carry is clear)
	call	inCount			; AX = bytes waiting
	jc	ra9			; the connection has ended
	test	ax,ax
	jnz	ra3
	call	waitTick
	sbb	si,0			; count the ticks
	jnz	ra2
	stc				; we've waited too long
ra9:	ret
ra3:	push	cx
	cmp	cx,ax
	jb	ra4
	xchg	cx,ax			; CX = bytes to read now
ra4:	mov	ah,DOS_HDL_READ
	int	21h
	pop	cx
	jc	ra9
	add	dx,ax
	sub	cx,ax
	jmp	ra1
ENDPROC	readAll

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; inCount
;
; Returns the number of bytes waiting to be read from a connection.  If there
; are any, waitTick will poll for a while (see polls).
;
; Inputs:
;	BX = handle
;
; Outputs:
;	If carry clear, AX = bytes; otherwise, the connection has ended
;
; Modifies:
;	AX
;
; Called by:
;	main, readAll
;
DEFPROC	inCount
	push	dx
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_INSTATUS
	int	21h
	xchg	ax,dx
	pop	dx
	jc	ic9
	test	ax,ax			; any bytes? (carry is clear)
	jz	ic9			; no
	mov	[polls],POLL_TICKS
ic9:	ret
ENDPROC	inCount

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; waitTick
;
; Sleeps until the next tick (a sleep of 55ms would end at the one after it;
; see IOCTL_WAIT in clkdev.asm), unless a client sent something within the last
; POLL_TICKS: its next request usually arrives long before a sleep would end,
; so then we return at once, and our caller checks for it again.
;
; Inputs:
;	None
;
; Outputs:
;	Carry set if a tick has passed
;
; Modifies:
;	AX
;
; Called by:
;	main, readAll
;
DEFPROC	waitTick
	push	cx
	push	dx
	cmp	[polls],0		; should we poll?
	je	wt1			; no
	DOSUTIL	GETTIME,1		; DX:AX = tick count
	cmp	al,[pollTick]		; has it changed?
	je	wt9			; no (and carry is clear)
	mov	[pollTick],al
	dec	[polls]
	jmp	short wt8
wt1:	sub	cx,cx
	mov	dx,cx			; CX:DX = 0ms
	DOSUTIL	SLEEP
wt8:	stc
wt9:	pop	dx
	pop	cx
	ret
ENDPROC	waitTick

LM_KEY		equ	pathBuf		; lm_resp's work area (see lmresp.inc)

	include	lmresp.inc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; checkPass
;
; Checks a LANMAN client's answer to its connection's challenge, by comparing
; it with ours.
;
; Inputs:
;	AX = the answer's length
;	BP -> CONN
;	BX -> SHARE (with a password)
;	DX -> answer
;
; Outputs:
;	ZF set if it's right
;
; Modifies:
;	AX, DX
;
; Called by:
;	cmdConnectX
;
DEFPROC	checkPass
	cmp	ax,LM_LEN
	jne	kp9
	push	bx
	push	cx
	push	si
	push	di
	push	bp
	push	dx
	lea	si,[bp].CN_CHAL
	mov	bx,[bx].SHR_PASS
	call	lm_resp
	pop	si
	mov	di,offset LM_OUT
	mov	cx,LM_LEN
	repe	cmpsb
	pop	bp
	pop	di
	pop	si
	pop	cx
	pop	bx
kp9:	ret
ENDPROC	checkPass

READ_TICKS	equ	182		; 10 seconds
POLL_TICKS	equ	3		; ticks to poll before sleeping (the
					; first can end at once)

	DEFBYTE	readOnly,0		; nonzero for /R
polls		db	0		; ticks left to poll (see waitTick),
pollTick	db	0		; and the last one (its low byte)
	DEFWORD	descPtr,<offset tcpDesc>
tcpDesc		db	"TCP::445,NOWAIT",0
nbDesc		db	"TCP:: "		; (for /N)
nbName		db	"ECEBFDEJEDEEEPFDCACACACACACACACA" ; BASICDOS
		db	":139,NOWAIT",0
FIND_ERR	db	"find TCP.SYS",0
LOAD_ERR	db	"load TCP.SYS",0
OPEN_ERR	db	"open TCP:",0
ALL_FILES	db	"\*.*",0
	even
CONNS		db	CONN_MAX * size CONN dup (0)
SHARES		dw	SHARE_MAX * size SHARE / 2 + 1 dup (0)
	public	SHARES
dta		db	size FFB dup (0)
	public	dta

CODE	ends

	end	main
