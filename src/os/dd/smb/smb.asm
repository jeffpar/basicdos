;
; BASIC-DOS Network Drive Driver (SMB.SYS)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Usage (in CONFIG.BD):
;
;	DEVICE=BD\SYS\SMB.SYS [/N] [/V]
;
; SMB.SYS is a block driver named SMB whose one drive (the drive after the
; others; see load_devices) is a network drive: a share on a server that
; speaks SMB's original "core" dialect ("PC NETWORK PROGRAM 1.0") or LAN
; Manager's ("LANMAN1.0", whose only differences for us are how a connection
; begins, with a user and an encrypted password; see lan_connect), which it
; reaches through the TCP driver (see TCP.SYS) at port 445, or with /N, in a
; NetBIOS session at port 139 (see NB_REQ).  Opening the driver by name
; connects the drive ("SMB:E:\\host\share", and then if the server needs
; them, a blank, a user, a tab, and a password), disconnects it ("SMB:E:"), or
; reports its connection (reading "SMB:" returns a line like
; "E: \\HOST\SHARE"); NET USE does all three.  A connection needs TCP.SYS
; loaded already (NET opens "TCP:" first), and it replaces the drive's
; current connection, if no file on it is open.
;
; The drive's volume has no FAT (BPB_FATS is zero), so the kernel asks us for
; its DIRENTs (DDC_FINDENT), and since we have DDATTR_OPEN, to change it
; (DDC_FILEOP); see dev.inc.  A directory's number (its DIR_CLN, which the
; kernel gives back as the directory of a request) has its entry in dir_tbl,
; which holds each directory's parent and name, so that put_path can build
; any directory's path for the server; a full table's entries are recycled
; (see dt_new), except for those still in use.  An open file's position on the
; volume has its slot in fid_tbl in its top 4 bits, so a READ or WRITE finds
; the file's SMB file ID (FID) there, and the rest is its offset in the file.
;
; Each request is one SMB message and its reply (see transact), and SEARCH
; replies are kept in sr_buf, so that most DDC_FINDENT requests (eg, from DIR)
; don't need one; any request for the first match starts over.
;
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	disk.inc
	include	version.inc

DEV	group	CODE
CODE	segment word public 'CODE'

;
; A block driver named "SMB" (whose name, when it's opened, needs a colon)
; that opens and closes (see DDC_FILEOP).
;
SMB DDH <-1,-1,DDATTR_COLON+DDATTR_OPEN,offset smb_init,0,2020202020424D53h>

NB_LEN		equ	4	; a message's session header (0, then length)
NB_REQUEST	equ	81h	; its 1st byte for a session request,
NB_ACCEPT	equ	82h	; a positive response,
NB_KEEPALIVE	equ	85h	; and a keepalive (which has only a header)
SH_CMD		equ	4	; offsets in the SMB header: command
SH_CLASS	equ	5	; error class (0 if none)
SH_CODE		equ	7	; error code
SH_TID		equ	24	; tree ID (from TREECONNECT)
SH_UID		equ	28	; user ID (from SESSSETUP)
SH_WC		equ	32	; word count (after the 32-byte header)
RX_WORDS	equ	NB_LEN + SH_WC + 1 ; offset of a message's 1st word

SC_MKDIR	equ	00h
SC_RMDIR	equ	01h
SC_OPEN	equ	02h
SC_CREATE	equ	03h
SC_CLOSE	equ	04h
SC_DELETE	equ	06h
SC_RENAME	equ	07h
SC_SETINFO	equ	09h
SC_READ	equ	0Ah
SC_WRITE	equ	0Bh
SC_TCON	equ	70h	; TREECONNECT
SC_NEGOTIATE	equ	72h
SC_SESSSETUP	equ	73h	; SESSION SETUP ANDX (LANMAN's login)
SC_TCONX	equ	75h	; TREE CONNECT ANDX (LANMAN's TREECONNECT)
SC_DISKINFO	equ	80h
SC_SEARCH	equ	81h

ERRSRV		equ	2	; the error class whose codes aren't DOS's
ERR_INVNETNAME	equ	6	; its code for no such share
ERR_BADNETNAME	equ	67	; and the DOS class's code
SEC_USER	equ	01h	; a server's security: users have passwords
SEC_ENCRYPT	equ	02h	; (not shares), and they're encrypted
SA_FILES	equ	06h	; search attributes: hidden and system files
SA_ALL		equ	16h	; (and directories)

FID_MAX		equ	15	; open files (slots 1-15)
DT_MAX		equ	32	; directories
SR_MAX		equ	8	; entries per SEARCH
TX_MAX		equ	256	; size of tx_buf
RX_WC_MAX	equ	16	; most words in a reply
UNC_MAX		equ	48	; size of unc (eg, "\\HOST\SHARE")

;
; A dir_tbl entry (free if DT_NAME is zero).  A directory # is its entry's
; position in the table (from 1) and DT_GEN (in the high byte), which changes
; whenever another directory gets the entry, so that a number the kernel or a
; program still has for the old one (eg, in an FFB) isn't valid.
;
DTE		struc
DT_PARENT	dw	?	; 00h: parent directory (0 for the root)
DT_NAME		db	11 dup (?) ; 02h: name (as in a DIRENT)
DT_GEN		db	?	; 0Dh: generation
DT_USED		dw	?	; 0Eh: dt_clock when it was last used
DTE		ends
;
; An open file's key (its directory and name, as k_dir and ent hold them) and
; number (see file_num), in fk_tbl
;
FKEY		struc
FK_DIR		dw	?	; 00h: directory
FK_NAME		db	11 dup (?) ; 02h: name (as in a DIRENT)
FK_NUM		db	?	; 0Dh: number
FKEY		ends

;
; A SEARCH reply's entry
;
SENTRY		struc
SE_KEY		db	21 dup (?) ; 00h: resume key
SE_ATTR		db	?	; 15h: attributes
SE_TIME		dw	?	; 16h: time
SE_DATE		dw	?	; 18h: date
SE_FSIZE	dd	?	; 1Ah: size
SE_NAME		db	13 dup (?) ; 1Eh: name (eg, "README.TXT", null-padded)
SENTRY		ends

	DEFBYTE	smb_drive,0		; our drive #
	DEFBYTE	smb_new,0		; nonzero until smb_bpb runs
	DEFWORD	tcp_conn,0		; TCP's context (0 if not connected)
	DEFLONG	tcp_entry,0		; TCP's request handler
	DEFWORD	smb_chunk,0		; most data bytes in a READ or WRITE
	DEFBYTE	sec_mode,0		; SEC_*
	DEFWORD	pw_ptr,0		; the password (see smb_connect)
	DEFWORD	pw_len,0		; and its length (with its null)
	DEFWORD	q_pos,0			; position in the connection's line
	DEFLONG	req_pkt,0		; the current request's packet
	DEFLONG	x_ptr,0			; data to send or receive
	DEFWORD	x_max,0			; data bytes to receive (see transact)
	DEFWORD	rx_want,0		; (x_max during transact)
	DEFWORD	rx_left,0		; bytes of the reply still to receive
	DEFWORD	bc_ptr,0		; the message's byte count
	DEFBYTE	rw_cmd,0		; SC_READ or SC_WRITE
	DEFWORD	rw_fid,0		; the file's FID
	DEFLONG	rw_pos,0		; position in the file
	DEFWORD	dos_vars,0		; DOS_MSC_GETVARS's BX
	DEFWORD	dos_scb,0		; DOS_MSC_GETVARS's DX
	DEFWORD	dt_clock,0		; uses of dir_tbl (see dt_ptr)
	DEFWORD	new_dir,0		; a rename's new directory
	DEFBYTE	new_name,0,11		; and its new name
;
; A FINDENT request's directory, followed by its DIRENT (for its name and
; attributes), so that the 14 bytes from k_dir are a search's key; the
; DIRENT is also where a request's DIRENT is copied (see get_ent).
;
k_dir		dw	0
ent		DIRENT	<>
KEY_LEN		equ	2 + size DIR_NAME + 1
;
; Everything from conn_beg to conn_end is zeroed when a connection ends
; (see smb_drop).
;
conn_beg	equ	$
smb_tid		dw	0		; the share's tree ID
smb_uid		dw	0		; our user ID (zero for the core)
fid_tbl		dw	FID_MAX dup (0)	; FIDs of open files (0 if free)
fk_tbl		db	FID_MAX * size FKEY dup (0) ; and their keys
sr_key		db	KEY_LEN dup (0)	; the key of the search in sr_buf
sr_base		dw	0		; DIRENT # of sr_buf's 1st entry
sr_count	dw	0		; entries in sr_buf
sr_done		db	0		; nonzero if there are no more
dir_tbl		db	DT_MAX * size DTE dup (0)
conn_end	equ	$

sr_buf		db	SR_MAX * size SENTRY dup (0)
LM_KEY		equ	sr_buf		; lm_resp's work area (see lmresp.inc)

lk_buf		db	size SENTRY dup (0) ; a search for one name (and for
					; smb_connect, a user and password)
tcp_pkt		db	size DDPRW,DDPU_FINISH,(size DDPRW - 2) dup (0)
unc		db	UNC_MAX dup (0)	; the share's name (eg, "\\HOST\SHARE")
tx_buf		db	TX_MAX dup (0)	; a message to send
tx_end		equ	$
rx_buf		db	RX_WORDS + RX_WC_MAX * 2 + 2 dup (0) ; a reply's start

REQ_CMDS	db	DDC_MEDIACHK,DDC_BUILDBPB,DDC_READ,DDC_WRITE,DDC_WRITEV
		db	DDC_OPEN,DDC_CLOSE,DDC_FINDENT,DDC_FILEOP
REQ_CMDS_LEN	equ	$ - REQ_CMDS
REQ_PROCS	dw	smb_media,smb_bpb,smb_read,smb_write,smb_write
		dw	smb_open,smb_close,smb_find,smb_fileop
;
; DDC_FILEOP's DOS functions, and for each, its SMB command, word count, and
; search attributes (if any), which go in its last word (see smb_fileop).
;
FO_TABLE	db	DOS_DSK_MKDIR,SC_MKDIR,0,0
		db	DOS_DSK_RMDIR,SC_RMDIR,0,0
		db	DOS_HDL_CREATE,SC_CREATE,3,0
		db	DOS_HDL_OPEN,SC_OPEN,2,SA_FILES
		db	DOS_DSK_DELETE,SC_DELETE,1,SA_FILES
		db	DOS_DSK_SETATTR SHR 8,SC_SETINFO,8,0
		db	DOS_DSK_RENAME,SC_RENAME,1,SA_ALL
		db	DOS_HDL_CLOSE,SC_CLOSE,3,0
FO_END		equ	$

DIALECT		db	2,"PC NETWORK PROGRAM 1.0",0
		db	2,"LANMAN1.0",0
DIALECT_LEN	equ	$ - DIALECT
DISK_STR	db	"A:",0		; (a disk share)
GUEST_STR	db	"GUEST",0	; (the user, if none is given)
PORT_STR	db	":445",0	; (":139" with /N; see smb_init)
PORT_LEN	equ	$ - PORT_STR
;
; The request that begins a NetBIOS session (with /N), whose names (see
; nb_name) are the server's (which smb_open sets) and ours ("BASICDOS").
; Before port 445, SMB's messages needed a session, and it's their only
; difference (RFC 1001 and 1002).  A server with a name that has a dot (a DNS
; name or an address) is ANY_SERVER, which NT 4.0 and Samba accept as theirs;
; older servers accept only their own.
;
NB_REQ		db	NB_REQUEST,0,0,NB_REQ_LEN - NB_LEN
nb_server	db	34 dup (0)
		db	32,"ECEBFDEJEDEEEPFDCACACACACACACAAA",0
NB_REQ_LEN	equ	$ - NB_REQ
ANY_SERVER	db	"*SMBSERVER\"
;
; Days before each month (in a year that isn't a leap year)
;
MONTH_DAYS	dw	0,31,59,90,120,151,181,212,243,273,304,334

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_req
;
; Handles every request after DDC_INIT (see smb_init): MEDIACHK, BUILDBPB,
; READ, WRITE, WRITEV, FINDENT, and FILEOP for our drive, and OPEN, CLOSE,
; and READ for the device (see smb_open); any other is DDERR_UNKCMD.  The
; request's packet is saved in req_pkt, and the session is locked, so that
; one message and its reply finish before another session's begins.
;
; Inputs:
;	ES:BX -> DDP
;
; Outputs:
;	DDP_STATUS updated
;
; Modifies:
;	Any
;
; Called by:
;	smb_init (installs it)
;
DEFPROC	smb_req,far
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[req_pkt]._OFF,bx
	mov	[req_pkt]._SEG,es
	DOSUTIL	LOCK
	mov	al,es:[bx].DDP_CMD
	push	ds
	pop	es
	mov	di,offset REQ_CMDS
	mov	cx,REQ_CMDS_LEN
	repne	scasb
	mov	ax,DDERR_UNKCMD
	stc
	jne	sq8			; not a request we handle
	sub	di,offset REQ_CMDS + 1
	shl	di,1
	les	bx,[req_pkt]
	call	REQ_PROCS[di]		; carry set if AX = error code
sq8:	les	bx,[req_pkt]
	mov	dx,DDSTAT_DONE
	jnc	sq9
	mov	dh,(DDSTAT_DONE + DDSTAT_ERROR) SHR 8
	mov	dl,al
sq9:	mov	es:[bx].DDP_STATUS,dx
	DOSUTIL	UNLOCK
	ret
ENDPROC	smb_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_media
;
; Reports the media changed after a new connection (until smb_bpb builds the
; BPB), and otherwise unchanged; without a connection, the drive isn't ready.
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	If carry clear, DDP_CONTEXT = MC_CHANGED or MC_UNCHANGED
;	Otherwise, AX = error code
;
; Modifies:
;	AX
;
; Called by:
;	REQ_PROCS
;
DEFPROC	smb_media
	ASSUME	DS:CODE
	call	need_conn
	jc	sm9
	mov	ax,MC_UNCHANGED
	cmp	[smb_new],0		; a new connection?
	je	sm1			; no
	ASSERT	<MC_CHANGED>,EQ,<MC_UNCHANGED-2>
	dec	ax			; yes, so report MC_CHANGED
	dec	ax			; (without changing carry)
sm1:	mov	es:[bx].DDP_CONTEXT,ax	; (and carry is clear)
sm9:	ret
ENDPROC	smb_media

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_bpb
;
; Builds the volume's BPB from the server's DISKINFO reply (the total units,
; blocks per unit, block size, and free units), where a unit is a cluster and
; a block is a sector.  The volume has no FAT (and no sectors to read).
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	If carry clear, the BPB at DDPRW_BPB is built
;	Otherwise, AX = error code
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	REQ_PROCS
;
DEFPROC	smb_bpb
	ASSUME	DS:CODE
	call	need_conn
	jc	sb9
	mov	ax,SC_DISKINFO
	call	start_msg		; (no words
	call	begin_bytes		; and no bytes)
	sub	cx,cx
	call	transact
	mov	ax,DDERR_NOTREADY
	jc	sb9
	les	di,[req_pkt]
	les	di,es:[di].DDPRW_BPB	; ES:DI -> BPB
	mov	cx,size BPB
	mov	al,0
	rep	stosb
	sub	di,size BPB
	mov	si,offset rx_buf + RX_WORDS
	lodsw
	mov	es:[di].BPB_CLUSTERS,ax
	xchg	dx,ax			; DX = total units
	lodsw
	mov	es:[di].BPB_CLUSSECS,al
	mov	cx,ax			; CX = blocks per unit
	mul	dx
	mov	es:[di].BPB_LARGESECS.LW,ax
	mov	es:[di].BPB_LARGESECS.HW,dx
	lodsw
	mov	es:[di].BPB_SECBYTES,ax
	xchg	dx,ax			; DX = block size
	mov	al,cl
	mov	cl,-1
sb1:	inc	cl
	shr	al,1
	jnc	sb1			; CL = log2 of the blocks per unit
	mov	es:[di].BPB_CLUSLOG2,cl
	shl	dx,cl
	mov	es:[di].BPB_CLUSBYTES,dx
	lodsw
	cmp	ax,-1			; as many free units as it can report?
	cmc
	sbb	ax,0			; yes, so report 1 less (to the kernel,
	mov	es:[di].BPB_FREECLNS,ax	; -1 is unknown, and it reads the FAT)
	mov	es:[di].BPB_MEDIA,MEDIA_HARD
	mov	al,[smb_drive]
	mov	es:[di].BPB_DRIVE,al
	mov	[smb_new],0		; (and carry is clear)
sb9:	ret
ENDPROC	smb_bpb

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; q_read
;
; Reads the connection's line (eg, "E: \\HOST\SHARE", or just "E:" with no
; connection, and CR,LF) from where the last read of the device ended.
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	DDPRW_LENGTH = bytes not read (and carry clear)
;
; Modifies:
;	AX, CX, SI, DI, ES
;
; Called by:
;	smb_read
;
DEFPROC	q_read
	ASSUME	DS:CODE
	push	ds
	pop	es
	mov	di,offset tx_buf
	mov	al,[smb_drive]
	add	al,'A'
	mov	ah,':'
	stosw
	cmp	[tcp_conn],0		; connected?
	je	qr2			; no
	mov	al,' '
	mov	si,offset unc
qr1:	stosb
	lodsb
	test	al,al
	jnz	qr1
qr2:	mov	ax,0A0Dh
	stosw				; (CR,LF)
	mov	si,offset tx_buf
	add	si,[q_pos]
	mov	cx,di
	sub	cx,si			; CX = bytes left
	jbe	qr9			; none
	les	bx,[req_pkt]
	cmp	cx,es:[bx].DDPRW_LENGTH
	jbe	qr3
	mov	cx,es:[bx].DDPRW_LENGTH
qr3:	sub	es:[bx].DDPRW_LENGTH,cx
	add	[q_pos],cx
	les	di,es:[bx].DDPRW_ADDR
	rep	movsb
qr9:	clc
	ret
ENDPROC	q_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_read
;
; Reads from an open file on our drive (see smb_rw), or the connection's
; line for an open of the device (see q_read).
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	Same as smb_rw
;
; Modifies:
;	Any
;
; Called by:
;	REQ_PROCS
;
DEFPROC	smb_read
	ASSUME	DS:CODE
	mov	al,[smb_drive]
	cmp	es:[bx].DDP_UNIT,al	; our drive?
	jne	q_read			; no, an open of the device
	mov	al,SC_READ
	jmp	short smb_rw
ENDPROC	smb_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_write
;
; Writes to an open file on our drive (see smb_rw); an open of the device
; can't be written.
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	Same as smb_rw
;
; Modifies:
;	Any
;
; Called by:
;	REQ_PROCS, smb_rw (via sw8, via sw9)
;
DEFPROC	smb_write
	ASSUME	DS:CODE
	mov	ah,[smb_drive]
	mov	al,SC_WRITE
	cmp	es:[bx].DDP_UNIT,ah	; our drive?
	je	smb_rw			; yes
sw8:	mov	ax,DDERR_UNKCMD
	stc
sw9:	ret
ENDPROC	smb_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_rw
;
; Reads or writes an open file, at the position in DDPRW_LBA:DDPRW_OFFSET
; (whose top 4 bits are the file's slot in fid_tbl; see smb_fileop), in
; messages of at most smb_chunk bytes.  A short READ reply is the end of the
; file, and a short WRITE reply means the server's disk is full, so either
; ends the request; a WRITE of no bytes sets the file's size.  Any other
; position (eg, a sector of the volume) is an unknown command.  A CTRLC ends
; the request after the current message, as a read or write fault, if there
; are more to send.
;
; Inputs:
;	AL = SC_READ or SC_WRITE
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	If carry clear, DDPRW_LENGTH = bytes not transferred
;	Otherwise, AX = error code
;
; Modifies:
;	Any
;
; Called by:
;	smb_read, smb_write
;
DEFPROC	smb_rw
	ASSUME	DS:CODE
	mov	[rw_cmd],al
	call	need_conn
	jc	sw9
	mov	ax,es:[bx].DDPRW_LBA
	mov	si,ax
	and	ah,0Fh
	mov	[rw_pos].HW,ax
	mov	ax,es:[bx].DDPRW_OFFSET
	mov	[rw_pos].LW,ax
	mov	cl,12
	shr	si,cl
	dec	si
	shl	si,1			; SI = the slot's index in fid_tbl
	cmp	si,FID_MAX * 2		; one of our files?
	jae	sw8			; no
	mov	ax,fid_tbl[si]
	mov	[rw_fid],ax
	les	si,es:[bx].DDPRW_ADDR
	mov	[x_ptr]._OFF,si
	mov	[x_ptr]._SEG,es
rw1:	les	bx,[req_pkt]
	mov	cx,es:[bx].DDPRW_LENGTH
	cmp	cx,[smb_chunk]
	jbe	rw2
	mov	cx,[smb_chunk]		; CX = bytes in this message
rw2:	mov	al,[rw_cmd]
	mov	ah,5
	call	start_msg		; ES:DI -> 1st word
	mov	ax,[rw_fid]
	stosw
	xchg	ax,cx
	stosw				; the count
	xchg	ax,cx
	mov	ax,[rw_pos].LW
	stosw
	mov	ax,[rw_pos].HW
	stosw				; the offset (and 0 bytes remaining)
	call	begin_bytes
	push	cx
	cmp	[rw_cmd],SC_READ
	jne	rw3
	mov	[x_max],cx		; the data received goes to x_ptr
	sub	cx,cx			; and none is sent
	jmp	short rw4
rw3:	mov	al,1			; a data block
	stosb
	xchg	ax,cx
	stosw				; of CX bytes (sent from x_ptr)
	xchg	ax,cx
rw4:	call	transact		; AX = data bytes received
	pop	cx			; CX = bytes requested
	jc	rw8
	cmp	[rw_cmd],SC_READ
	je	rw5
	mov	ax,word ptr [rx_buf + RX_WORDS] ; AX = bytes written
rw5:	les	bx,[req_pkt]
	sub	es:[bx].DDPRW_LENGTH,ax
	add	[x_ptr]._OFF,ax
	add	[rw_pos].LW,ax
	adc	[rw_pos].HW,0
	cmp	ax,cx			; were they all transferred?
	jb	rw7			; no
	cmp	es:[bx].DDPRW_LENGTH,0	; any left?
	je	rw7			; no
	mov	es,es:[bx].DDPRW_BPB._SEG ; ES = the kernel's data
	mov	di,[dos_scb]
	mov	di,es:[di]		; ES:DI -> active SCB
	cmp	byte ptr es:[di+DDSCB_CTRLC],0 ; was there a CTRLC?
	jne	rw8			; yes
	jmp	rw1
rw7:	clc
	ret
rw8:	mov	ax,DDERR_RDFAULT
	cmp	[rw_cmd],SC_READ
	je	rw9
	mov	al,DDERR_WRFAULT
rw9:	stc
	ret
ENDPROC	smb_rw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_open
;
; Opens the device: "SMB:" to read the connection's line (see q_read),
; "SMB:E:" (with our drive's letter) to end the drive's connection, or
; "SMB:E:\\host\share" to connect the drive to a share (see smb_connect).
; A connection can't end or change while a file on the drive is open.  After
; the share, there can be a blank and a user, and then a tab and a password.
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP (DDP_PTR -> descriptor)
;
; Outputs:
;	If carry clear, DDP_CONTEXT = 0
;	Otherwise, AX = error code (a DOS error code)
;
; Modifies:
;	Any
;
; Called by:
;	REQ_PROCS
;
DEFPROC	smb_open
	ASSUME	DS:CODE
	mov	[q_pos],0
	push	ds
	lds	si,es:[bx].DDP_PTR	; DS:SI -> descriptor
	ASSUME	DS:NOTHING
	pop	es
	ASSUME	ES:CODE
so1:	lodsb
	cmp	al,':'			; (the name has one; see chk_devname)
	jne	so1
	lodsb
	cmp	al,' '			; is that all?
	jbe	so9			; yes
	and	al,NOT 20h
	sub	al,'A'
	cmp	al,es:[smb_drive]	; our drive?
	jne	so8			; no
	lodsb
	cmp	al,':'
	jne	so8
	mov	di,offset fid_tbl
	mov	cx,FID_MAX
	sub	ax,ax
	repe	scasw			; are any files open?
	mov	ax,ERR_SHARE
	jne	so7			; yes
	lodsb
	cmp	al,' '			; is that all?
	ja	so2			; no
	push	es
	pop	ds
	ASSUME	DS:CODE
	jmp	smb_drop		; yes, so end the connection
	ASSUME	DS:NOTHING
so6:	mov	ax,ERR_NOPATH
	jmp	short so7
so8:	mov	ax,ERR_BADDRIVE
so7:	stc
	jmp	short so10
so9:	clc
so10:	push	es
	pop	ds
	ret
;
; Copy "\\host\share" (upper-cased) to tx_buf+64, and DX -> the share.
;
so2:	mov	ah,al
	lodsb
	cmp	ax,'\\'
	jne	so6
	mov	di,offset tx_buf + 64
	stosw
	mov	cx,UNC_MAX - 3
	sub	dx,dx
so3:	lodsb
	cmp	al,' '			; the end?
	jbe	so4			; yes
	call	up_case
	stosb
	cmp	al,'\'			; the share's backslash?
	jne	so3b			; no
	test	dx,dx			; a second one?
	jnz	so6			; yes
	mov	dx,di
so3b:	loop	so3
	jmp	short so6		; too long
so4:	mov	ah,al
	mov	al,0
	stosb
;
; Copy the user and password (either of which may be missing) to lk_buf, each
; with a null.
;
	mov	di,offset lk_buf
	mov	cx,size SENTRY - 1
	test	ah,ah			; is that all?
	jz	so4c			; yes
so4a:	lodsb
	test	al,al			; the end?
	jz	so4c			; yes
	cmp	al,CHR_TAB
	jne	so4b
	mov	al,0
so4b:	stosb
	loop	so4a
	jmp	so6			; too long
so4c:	stosb
	stosb
	push	es
	pop	ds
	ASSUME	DS:CODE
	mov	bx,dx
	test	bx,bx			; a share?
	jz	so6			; no
	cmp	[bx],al			; an empty one?
	je	so6			; yes
	cmp	bx,offset tx_buf + 64 + 3 ; an empty host?
	jbe	so6			; yes
;
; Make "TCP:host:445" in tx_buf, and connect to it.  With /N, it's
; "TCP:host:139", and the host is its encoded NetBIOS name if it has no dot
; (see dns_lookup in tcp.asm).
;
	mov	di,offset tx_buf
	mov	ax,'CT'
	stosw
	mov	ax,':P'
	stosw
	mov	si,offset tx_buf + 64 + 2
	mov	cx,bx
	sub	cx,si
	dec	cx			; CX = length of host
	cmp	[PORT_STR+3],'9'	; with /N?
	jne	so5			; no
	push	cx
	push	si
	push	di
	mov	di,si
	mov	al,'.'
	repne	scasb			; a dot in the host?
	pushf
	jne	so5a			; no
	mov	si,offset ANY_SERVER
so5a:	mov	di,offset nb_server
	call	nb_name
	popf
	pop	di
	pop	si
	pop	cx
	je	so5			; yes
	mov	si,offset nb_server	; no, so use the encoded name
	mov	cl,33
so5:	rep	movsb
	mov	si,offset PORT_STR
	mov	cl,PORT_LEN
	rep	movsb
	jmp	smb_connect
ENDPROC	smb_open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_close
;
; Closes an open of the device (which has nothing to do).
;
; Inputs:
;	None
;
; Outputs:
;	Carry clear
;
; Modifies:
;	None
;
; Called by:
;	REQ_PROCS
;
DEFPROC	smb_close
	clc
	ret
ENDPROC	smb_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_connect
;
; Connects to the server (through TCP, which must be loaded), begins a NetBIOS
; session (with /N), negotiates a dialect, and connects to the share, which
; gives us its tree ID: with TREECONNECT (which also gives us its largest
; message) for the core dialect, or else see lan_connect.  The core dialect
; has no users, and doesn't encrypt a share's password.  The current
; connection (if any) ends once the server answers, and any failure after that
; ends the new one.
;
; Inputs:
;	DS = our data
;	tx_buf = TCP descriptor (eg, "TCP:host:445")
;	tx_buf+64 = share's name (eg, "\\HOST\SHARE")
;	lk_buf = user and password (each null-terminated)
;
; Outputs:
;	If carry clear, connected (and smb_new and unc set)
;	Otherwise, AX = error code (a DOS error code)
;
; Modifies:
;	Any
;
; Called by:
;	smb_open
;
DEFPROC	smb_connect
	ASSUME	DS:CODE
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	lea	di,[DD_LIST]		; ES:DI -> the first link
	ASSUME	ES:NOTHING
sc1:	cmp	es:[di].DDH_NEXT_OFF,-1	; end of the list?
	jne	sc1a			; no
	mov	ax,ERR_NOTREADY		; yes, so TCP isn't loaded
	stc
	ret
sc1a:	les	di,es:[di]
	mov	dx,es			; DX:DI -> next driver (code)
	mov	es,es:[di].DDH_DATA	; ES:DI -> next driver (data)
	cmp	word ptr es:[di].DDH_NAME,'CT'
	jne	sc1
	cmp	word ptr es:[di].DDH_NAME+2,' P'
	jne	sc1
	mov	ax,es:[di].DDH_REQUEST
	mov	[tcp_entry]._OFF,ax
	mov	[tcp_entry]._SEG,dx
	mov	ah,DDC_OPEN
	mov	dx,ds
	mov	si,offset tx_buf	; DX:SI -> descriptor
	sub	cx,cx
	call	tcp_call		; AX = context
	jnc	sc1b
	cmp	al,ERR_NOFILE		; no such host?
	je	sc1d			; yes
	mov	al,ERR_NOTREADY		; no, it refused or didn't answer
sc1d:	stc
	ret
sc1b:	push	ax
	call	smb_drop
	pop	[tcp_conn]
	push	ds
	pop	es
	mov	si,offset tx_buf + 64
	mov	di,offset unc
	mov	cx,UNC_MAX
	rep	movsb
	cmp	[PORT_STR+3],'9'	; with /N?
	jne	sc1c			; no
	mov	cx,NB_REQ_LEN
	mov	si,offset NB_REQ
	mov	ah,DDC_WRITE
	call	tcp_call
	jc	sc1e
	call	get_head
	jc	sc1e
	cmp	al,NB_ACCEPT		; did it accept the session?
	je	sc1c			; yes
sc1e:	mov	ax,ERR_NOTREADY
	jmp	sc8
sc1c:	mov	ax,SC_NEGOTIATE
	call	start_msg
	call	begin_bytes
	mov	si,offset DIALECT
	mov	cx,DIALECT_LEN
	rep	movsb
	call	transact
	jc	sc1e
	push	ds
	pop	es
	mov	di,offset lk_buf
	mov	cx,size SENTRY
	mov	al,0
	repne	scasb			; find the password
	mov	[pw_ptr],di
	mov	bx,di
	repne	scasb			; and its end
	sub	di,bx
	mov	[pw_len],di
	cmp	word ptr [rx_buf + RX_WORDS],1 ; which dialect?
	jb	sc2			; the core
	mov	ax,ERR_GENFAIL
	ja	sc8			; neither
	call	lan_connect		; LANMAN
	jnc	sc4			; AX = tree ID
	jmp	short sc7
sc2:	mov	ax,SC_TCON
	call	start_msg
	call	begin_bytes
	mov	si,offset unc
	call	put_block
	mov	si,[pw_ptr]
	call	put_block
	mov	si,offset DISK_STR
	call	put_block
	sub	cx,cx
	call	transact
	jc	sc7
	mov	si,offset rx_buf + RX_WORDS
	lodsw
	sub	ax,64			; (room for the header)
	mov	[smb_chunk],ax
	lodsw
sc4:	mov	[smb_tid],ax
	mov	[smb_new],1
	clc
	ret
sc7:	cmp	[tcp_conn],1		; did the connection fail?
	jb	sc9			; yes (AX = ERR_NOTREADY)
	cmp	ax,ERR_NOPATH		; no, so is there no such share?
	jbe	sc7a			; yes
	mov	al,[rx_buf + NB_LEN + SH_CODE]
	cmp	al,ERR_INVNETNAME
	je	sc7a			; yes
	cmp	al,ERR_BADNETNAME
	je	sc7a			; yes
	mov	ax,ERR_ACCDENIED	; no, so it needs another password
	jmp	short sc8
sc7a:	mov	ax,ERR_NOPATH
sc8:	push	ax
	call	smb_drop
	pop	ax
	stc
sc9:	ret
ENDPROC	smb_connect

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; lan_connect
;
; The rest of smb_connect, for a server that speaks LANMAN 1.0: logs in (with
; the user and password in lk_buf), and connects to the share.  The server
; wants the password in one request or the other: either it has users (who
; log in with their own passwords) or its shares have passwords.
;
; Inputs:
;	DS = ES = our data
;	rx_buf and tx_buf = NEGOTIATE reply (its words, and the challenge)
;
; Outputs:
;	If carry clear, smb_chunk and smb_uid set, and AX = tree ID
;	Otherwise, a request failed (see transact), and if it was the login,
;	rx_buf's SH_CODE is ERR_ACCDENIED
;
; Modifies:
;	Any
;
; Called by:
;	smb_connect
;
DEFPROC	lan_connect
	ASSUMES	<DS,CODE>,<ES,CODE>
	mov	al,[rx_buf + RX_WORDS + 2]
	mov	[sec_mode],al
	mov	ax,word ptr [rx_buf + RX_WORDS + 4]
	mov	[smb_chunk],ax		; the server's largest message
	test	[sec_mode],SEC_ENCRYPT	; must the password be encrypted?
	jz	lc1			; no
	cmp	[pw_len],1		; is there one?
	je	lc1			; no
	mov	si,offset tx_buf	; SI -> challenge
	mov	bx,[pw_ptr]
	call	lm_resp
	mov	[pw_ptr],offset LM_OUT
	mov	[pw_len],LM_LEN
lc1:	mov	ax,(10 SHL 8) OR SC_SESSSETUP
	call	start_msg
	mov	byte ptr [di],0FFh	; (no request follows this one)
	mov	ax,[smb_chunk]
	mov	[di+4],ax		; our largest message (the same)
	mov	byte ptr [di+6],1	; one request at a time
	lea	bx,[di+14]
	mov	al,SEC_USER		; (the password goes here for a user)
	call	put_pw
	mov	si,offset lk_buf
	cmp	byte ptr [si],0		; a user?
	jne	lc2			; yes
	mov	si,offset GUEST_STR
lc2:	call	put_str
	sub	ax,ax
	stosw				; (no domain, or names for our system
	stosb				; or software)
	call	transact
	mov	byte ptr [rx_buf + NB_LEN + SH_CODE],ERR_ACCDENIED
	jc	lc9			; (a login fails for only one reason)
	mov	ax,word ptr [rx_buf + NB_LEN + SH_UID]
	mov	[smb_uid],ax
	mov	ax,(4 SHL 8) OR SC_TCONX
	call	start_msg
	mov	byte ptr [di],0FFh
	lea	bx,[di+6]
	mov	al,0			; (or here for a share)
	call	put_pw
	mov	si,offset unc
	call	put_str
	mov	si,offset DISK_STR
	call	put_str
	call	transact
	jc	lc9
	sub	[smb_chunk],64		; (room for the header)
	mov	ax,word ptr [rx_buf + NB_LEN + SH_TID]
	clc
lc9:	ret
ENDPROC	lan_connect

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_pw
;
; Begins a LANMAN request's bytes with the password, if this is the request
; that the server wants it in, and otherwise with an empty one (a null).
;
; Inputs:
;	AL = SEC_USER for the login's request, or 0 for the share's
;	BX -> the request's word for the password's length
;	DS = ES = our data
;
; Outputs:
;	DI -> the byte after the password, CX = 0
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	lan_connect
;
DEFPROC	put_pw
	ASSUMES	<DS,CODE>,<ES,CODE>
	mov	si,[pw_ptr]
	mov	cx,[pw_len]
	xor	al,[sec_mode]
	test	al,SEC_USER		; is this the request?
	jz	pp1			; yes
	mov	si,offset DISK_STR + 2	; no, so just a null
	mov	cx,1
pp1:	mov	[bx],cx
	call	begin_bytes
	rep	movsb
	ret
ENDPROC	put_pw

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_block and put_str
;
; put_str adds a null-terminated string to a request, and put_block adds a
; core request's string, which follows a byte with its type (4).
;
; Inputs:
;	DS:SI -> string
;	ES:DI -> request's next byte
;
; Outputs:
;	SI and DI advanced past the null
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	lan_connect, smb_connect (via put_block)
;
DEFPROC	put_block
	mov	al,4
	stosb
	DEFLBL	put_str,near
ps1:	lodsb
	stosb
	test	al,al
	jnz	ps1
	ret
ENDPROC	put_block

;
; A password's encryption (lm_resp), and up_case.  Its work area is sr_buf,
; which is free, since a new connection has no searches yet.
;
	include	lmresp.inc

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_drop
;
; Ends the connection, if any: TCP closes it, and everything about it (open
; files, searches, and directories) is forgotten.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	Carry clear
;
; Modifies:
;	AX, CX, DI, ES
;
; Called by:
;	smb_connect, smb_open, transact
;
DEFPROC	smb_drop
	ASSUME	DS:CODE
	cmp	[tcp_conn],0		; connected?
	je	sd9			; no
	mov	ah,DDC_CLOSE
	call	tcp_call
	mov	[tcp_conn],0
	push	ds
	pop	es
	mov	di,offset conn_beg
	mov	cx,conn_end - conn_beg
	mov	al,0
	rep	stosb
sd9:	clc
	ret
ENDPROC	smb_drop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_find
;
; Finds the next DIRENT (at or after DIRENT # DDPRW_OFFSET, -1 for 0) in the
; directory DDPRW_LBA that matches DDPRW_ADDR's name and attributes, where a
; DIRENT # is the match's position in the server's SEARCH replies.  A name
; without wildcards has only one match (see search), whose DIRENT # is its
; number instead (see file_num), since the kernel tells open files apart by
; their DIRENT #s, and a position changes as files come and go.  Other
; searches are kept in sr_buf, from DIRENT # sr_base, until another search (or
; the first DIRENT # of any search) replaces them; past the end of sr_buf, the
; search continues from the resume key of sr_buf's last entry.
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	If carry clear, a match (if any) at DDPRW_ADDR, its DIRENT # in
;	DDP_CONTEXT, and DDPRW_LENGTH zero
;	Otherwise, AX = error code
;
; Modifies:
;	Any
;
; Called by:
;	REQ_PROCS
;
DEFPROC	smb_find
	ASSUME	DS:CODE
	call	need_conn
	jc	sf9
	mov	ax,es:[bx].DDPRW_LBA
	mov	[k_dir],ax
	mov	dx,es:[bx].DDPRW_OFFSET	; DX = DIRENT #
	cmp	dx,-1
	jne	sf1
	inc	dx
sf1:	call	get_ent			; ES = our data
	ASSUME	ES:CODE
	mov	di,offset ent.DIR_NAME
	mov	cx,size DIR_NAME
	mov	al,'?'
	repne	scasb			; any wildcards?
	je	sf3			; yes
	test	dx,dx			; no, so is it the first DIRENT #?
	jnz	sf8			; no
	mov	cl,1
	sub	si,si
	mov	di,offset lk_buf
	call	search			; AX = entries
	jc	sf9
	test	ax,ax
	jz	sf8
;
; For the ".." of a directory in the root, Samba returns the name ".", so use
; the name we asked for instead.
;
	mov	si,offset lk_buf
	mov	ax,word ptr [ent.DIR_NAME]
	cmp	al,'.'			; "." or ".."?
	jne	sf2			; no
	mov	word ptr [si].SE_NAME,ax
sf2:	call	conv_ent
	jc	sf8			; it doesn't have the attributes
	call	file_num		; DX = the file's number
	jmp	short sf7a
sf7:	call	conv_ent
	jnc	sf7a
	inc	dx			; it doesn't have the attributes
	jmp	short sf5
sf7a:	call	put_ent
	les	bx,[req_pkt]
	mov	es:[bx].DDP_CONTEXT,dx
	mov	es:[bx].DDPRW_LENGTH,0
sf8:	clc
sf9:	ret
;
; Is the DIRENT # in sr_buf's search (or can that search continue to it)?
;
sf3:	mov	si,offset k_dir
	mov	di,offset sr_key
	mov	cx,KEY_LEN
	repe	cmpsb			; the same search?
	jne	sf4			; no
	test	dx,dx			; from the start?
	jz	sf4			; yes
	cmp	dx,[sr_base]		; before sr_buf's entries?
	jae	sf5			; no
sf4:	mov	si,offset k_dir
	mov	di,offset sr_key
	mov	cl,KEY_LEN
	rep	movsb
	sub	ax,ax
	mov	[sr_base],ax
	mov	[sr_count],ax
	mov	[sr_done],al
sf5:	mov	ax,dx
	sub	ax,[sr_base]
	cmp	ax,[sr_count]		; is it in sr_buf?
	jb	sf6			; yes
	cmp	[sr_done],0		; are there more?
	jne	sf8			; no
	mov	ax,[sr_count]
	add	[sr_base],ax
	sub	si,si			; SI = 0 (no resume key)
	test	ax,ax
	jz	sf5a
	dec	ax
	mov	cl,size SENTRY
	mul	cl
	add	ax,offset sr_buf
	xchg	si,ax			; SI -> the last entry's resume key
sf5a:	mov	cl,SR_MAX
	mov	di,offset sr_buf
	call	search			; AX = entries
	jc	sf9
	mov	[sr_count],ax
	cmp	al,SR_MAX		; were there fewer?
	jae	sf5			; no
	mov	[sr_done],1
	jmp	sf5
sf6:	mov	cl,size SENTRY
	mul	cl
	add	ax,offset sr_buf
	xchg	si,ax			; SI -> the entry
	jmp	sf7
ENDPROC	smb_find

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; search
;
; Sends a SEARCH for up to CX entries in directory k_dir that match the name
; and attributes in ent, after a resume key (if any), and receives them; an
; error reply (eg, no more files) is no entries, but a failed connection is
; an error.
;
; Inputs:
;	CL = most entries
;	SI -> resume key (0 if none)
;	DI -> buffer for the entries
;	DS = ES = our data
;
; Outputs:
;	If carry clear, AX = entries
;	Otherwise, AX = error code
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	smb_find
;
DEFPROC	search
	ASSUMES	<DS,CODE>,<ES,CODE>
	push	dx
	mov	[x_ptr]._OFF,di
	mov	[x_ptr]._SEG,ds
	mov	al,size SENTRY
	mul	cl
	mov	[x_max],ax
	push	si
	mov	ax,(2 SHL 8) OR SC_SEARCH
	call	start_msg		; ES:DI -> 1st word
	mov	al,cl
	cbw
	stosw				; the most entries
	mov	al,[ent.DIR_ATTR]
	test	al,al			; any attributes?
	jnz	se0			; yes
	mov	al,SA_ALL		; no, so any entry matches (see REN)
se0:	stosw				; and the attributes
	call	begin_bytes
	mov	bx,[k_dir]
	mov	si,offset ent
	call	put_path
	pop	si
	jc	se7
	mov	al,5			; a variable block
	stosb
	sub	ax,ax
	test	si,si			; a resume key?
	jz	se1			; no
	mov	al,size SE_KEY
se1:	stosw
	xchg	cx,ax
	rep	movsb
	call	transact		; AX = data bytes received
	jc	se8
	mov	ax,word ptr [rx_buf + RX_WORDS]
	jmp	short se9
se7:	sub	ax,ax			; (no such directory)
	jmp	short se9
se8:	cmp	[tcp_conn],1		; did the connection fail?
	mov	ax,DDERR_NOTREADY
	jb	se9			; yes
	sub	ax,ax			; no, so there are no entries
se9:	pop	dx
	ret
ENDPROC	search

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; conv_ent
;
; Converts a SEARCH entry to a DIRENT (in ent), whose DIR_CLN, for a
; directory, is its directory # (see dt_get).  The server includes entries
; with the attributes in ent, but without DIRATTR_SEARCH (see get_dirent in
; the kernel), an entry must have one of them (eg, be a directory).
;
; Inputs:
;	SI -> SENTRY
;	DS = ES = our data
;
; Outputs:
;	If carry clear, ent = DIRENT
;	Otherwise, the entry doesn't match (and ent is unchanged)
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	smb_find
;
DEFPROC	conv_ent
	ASSUMES	<DS,CODE>,<ES,CODE>
	mov	al,[ent.DIR_ATTR]
	test	al,al			; DOS search rules (DIRATTR_SEARCH), or
	jle	cv0			; no attributes?  yes
	test	al,[si].SE_ATTR		; does it have one of them?
	stc
	jz	cv9			; no
cv0:	mov	di,offset ent
	mov	cx,size DIR_NAME
	mov	al,' '
	rep	stosb
	mov	cl,size DIRENT - size DIR_NAME
	mov	al,0
	rep	stosb
	push	si
	lea	si,[si].SE_NAME
	mov	di,offset ent.DIR_NAME
	mov	bl,[si]			; BL = 1st character
cv1:	lodsb
	test	al,al			; the end of the name?
	jz	cv3			; yes
	cmp	al,'.'			; the extension?
	jne	cv2			; no
	cmp	bl,al			; "." or ".."?
	je	cv2			; yes
	mov	di,offset ent.DIR_NAME + 8
	jmp	cv1
cv2:	stosb
	jmp	cv1
cv3:	pop	si
	mov	al,[si].SE_ATTR
	mov	[ent.DIR_ATTR],al
	mov	ax,[si].SE_TIME
	mov	[ent.DIR_TIME],ax
	mov	ax,[si].SE_DATE
	mov	[ent.DIR_DATE],ax
	mov	ax,word ptr [si].SE_FSIZE
	mov	word ptr [ent.DIR_SIZE],ax
	mov	ax,word ptr [si].SE_FSIZE+2
	mov	word ptr [ent.DIR_SIZE+2],ax
	test	[ent.DIR_ATTR],DIRATTR_SUBDIR
	jz	cv8
	call	dt_get
	mov	[ent.DIR_CLN],ax
cv8:	clc
cv9:	ret
ENDPROC	conv_ent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dt_get
;
; Returns the directory # of a subdirectory (ent's name) of directory k_dir:
; the same directory for ".", its parent for "..", and otherwise its entry in
; dir_tbl.  If it doesn't have one, only an exact name (eg, in a path) gets a
; new entry (see dt_new), since a search for wildcards (eg, DIR) could match
; any number of directories, and the kernel doesn't use their numbers (except
; to find one that it already has; see get_parent); the others, and any
; directory when there's no entry for it, are 0FFFFh, which no request can
; use.
;
; Inputs:
;	SI -> SENTRY (lk_buf for an exact name)
;	DS = ES = our data
;
; Outputs:
;	AX = directory #
;
; Modifies:
;	AX, BX, CX, SI, DI
;
; Called by:
;	conv_ent
;
DEFPROC	dt_get
	ASSUMES	<DS,CODE>,<ES,CODE>
	mov	ax,[k_dir]
	cmp	word ptr [ent.DIR_NAME],202Eh ; "."?
	je	dg9			; yes
	cmp	word ptr [ent.DIR_NAME],2E2Eh ; ".."?
	jne	dg1			; no
	call	dt_ptr			; BX -> directory's entry
	jc	dg9			; (the root is its own parent)
	mov	ax,[bx].DT_PARENT
	ret
dg1:	push	dx
	push	bp
	mov	dx,si			; DX -> SENTRY
	mov	bx,offset dir_tbl
	mov	cx,DT_MAX
dg2:	cmp	[bx].DT_NAME,0		; a free entry?
	je	dg3			; yes
	cmp	[bx].DT_PARENT,ax	; the same parent?
	jne	dg3			; no
	push	cx
	call	dt_regs
	repe	cmpsb			; the same name?
	pop	cx
	je	dg5			; yes
dg3:	add	bx,size DTE
	loop	dg2
	cmp	dx,offset lk_buf	; an exact name?
	jne	dg4			; no
	call	dt_new			; BX -> entry
	jc	dg4			; (none)
	mov	ax,[k_dir]
	mov	[bx].DT_PARENT,ax
	inc	[bx].DT_GEN
	call	dt_regs
	rep	movsb			; DT_NAME
dg5:	call	dt_num			; AX = directory #
	call	dt_ptr			; (it's been used now)
	jmp	short dg8
dg4:	mov	ax,-1
dg8:	pop	bp
	pop	dx
dg9:	ret
ENDPROC	dt_get

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dt_regs
;
; Sets up the registers to compare or copy ent's name with an entry's.
;
; Inputs:
;	BX -> DTE
;
; Outputs:
;	SI -> ent's name, DI -> the entry's name, CX = length
;
; Modifies:
;	CX, SI, DI
;
; Called by:
;	dt_get
;
DEFPROC	dt_regs
	lea	di,[bx].DT_NAME
	mov	si,offset ent.DIR_NAME
	mov	cx,size DIR_NAME
	ret
ENDPROC	dt_regs

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dt_new
;
; Finds a dir_tbl entry for another directory: a free one, or else the least
; recently used one that isn't in use (see dt_inuse).
;
; Inputs:
;	k_dir = the new directory's parent
;	DS = our data
;
; Outputs:
;	If carry clear, BX -> DTE
;	Otherwise, every entry is in use
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP
;
; Called by:
;	dt_get
;
DEFPROC	dt_new
	ASSUME	DS:CODE
	sub	bp,bp			; BP -> the best entry so far (if any)
	sub	dx,dx			; DX = its age
	mov	bx,offset dir_tbl
	mov	cx,DT_MAX
dn1:	cmp	[bx].DT_NAME,0		; a free entry?
	je	dn9			; yes (and carry is clear)
	mov	ax,[dt_clock]
	sub	ax,[bx].DT_USED		; AX = the entry's age
	cmp	ax,dx			; older than the best entry?
	jbe	dn2			; no
	push	ax
	call	dt_inuse		; is it in use?
	pop	ax
	je	dn2			; yes
	xchg	dx,ax
	mov	bp,bx
dn2:	add	bx,size DTE
	loop	dn1
	mov	bx,bp
	cmp	bx,1			; carry set if there's no such entry
dn9:	ret
ENDPROC	dt_new

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dt_inuse
;
; Checks whether a directory's number must remain valid: it's the directory
; being searched (k_dir), another entry's parent (and so, part of its path),
; an open file's directory (see file_num), or a session's current directory.
; The last is any word in the kernel's table of them, which holds every
; drive's (as words, or in BASDOS32, dwords), so another drive's directory
; can only keep an entry that could have been recycled.
;
; Inputs:
;	BX -> DTE
;	DS = our data
;
; Outputs:
;	ZF set if the directory is in use
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	dt_new
;
DEFPROC	dt_inuse
	ASSUME	DS:CODE
	push	cx
	call	dt_num			; AX = directory #
	cmp	ax,[k_dir]		; is it being searched?
	je	du9			; yes
	mov	di,offset dir_tbl
	mov	cx,DT_MAX
du1:	cmp	[di].DT_PARENT,ax	; is it this entry's parent?
	je	du9			; yes
	add	di,size DTE
	loop	du1
	mov	si,offset fid_tbl
	mov	di,offset fk_tbl
	mov	cl,FID_MAX
du2:	cmp	word ptr [si],0		; is the slot's file open?
	je	du3			; no
	cmp	[di].FK_DIR,ax		; is this its directory?
	je	du9			; yes
du3:	inc	si
	inc	si
	add	di,size FKEY
	loop	du2
	push	es
	les	di,[req_pkt]
	mov	es,es:[di].DDPRW_BPB._SEG ; ES = the kernel's data
	ASSUME	ES:NOTHING
	mov	di,[dos_vars]
	mov	cx,es:[di+DV_CDIR_TABLE-DV_MEM_SIZE]._SEG
	mov	di,es:[di+DV_CDIR_TABLE-DV_MEM_SIZE]._OFF
	sub	cx,di
	shr	cx,1			; CX = words in the table
	repne	scasw			; is it a current directory?
	pop	es
du9:	pop	cx
	ret
ENDPROC	dt_inuse

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dt_num
;
; Returns the directory # of a dir_tbl entry.
;
; Inputs:
;	BX -> DTE
;	DS = our data
;
; Outputs:
;	AX = directory #
;
; Modifies:
;	AX
;
; Called by:
;	dt_get, dt_inuse
;
DEFPROC	dt_num
	ASSUME	DS:CODE
	push	cx
	lea	ax,[bx+size DTE]
	sub	ax,offset dir_tbl
	ASSERT	<size DTE>,EQ,<16>
	mov	cl,4
	shr	ax,cl			; AL = position in the table (from 1)
	mov	ah,[bx].DT_GEN
	pop	cx
	ret
ENDPROC	dt_num

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dt_ptr
;
; Returns a directory's entry in dir_tbl, and records its use (for dt_new).
;
; Inputs:
;	AX = directory #
;	DS = our data
;
; Outputs:
;	If carry clear, BX -> DTE
;	Otherwise, it's the root or not a directory in dir_tbl
;
; Modifies:
;	BX
;
; Called by:
;	dt_get, put_dir, smb_fileop
;
DEFPROC	dt_ptr
	ASSUME	DS:CODE
	push	ax
	dec	al
	cmp	al,DT_MAX		; is it in dir_tbl?
	cmc
	jc	dp9			; no
	mov	bl,size DTE
	xchg	bl,ah			; BL = generation
	mul	ah
	add	ax,offset dir_tbl
	xchg	bx,ax			; BX -> entry, AL = generation
	cmp	[bx].DT_GEN,al		; does it have another directory now?
	stc
	jne	dp9			; yes
	cmp	[bx].DT_NAME,1		; is the entry free?
	jc	dp9			; yes
	inc	[dt_clock]		; (INC doesn't change carry)
	mov	ax,[dt_clock]
	mov	[bx].DT_USED,ax
dp9:	pop	ax
	ret
ENDPROC	dt_ptr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_path
;
; Adds a path to a message: a 4 (an ASCII string), the directory's path (eg,
; "\SRC\DOS"), a backslash and name (if any; eg, "\README.TXT"), and a null.
;
; Inputs:
;	BX = directory #
;	SI -> name (as in a DIRENT; 0 if none)
;	DS = ES = our data
;	DI -> next byte of the message
;
; Outputs:
;	If carry clear, DI -> next byte of the message
;	Otherwise, the directory doesn't exist (or its path is too long)
;
; Modifies:
;	AX, BX, CX, DI
;
; Called by:
;	search, smb_fileop
;
DEFPROC	put_path
	ASSUMES	<DS,CODE>,<ES,CODE>
	mov	al,4
	stosb
	xchg	ax,bx			; AX = directory #
	mov	cx,DT_MAX + 1		; CX = most directories in a path
	call	put_dir
	jc	pp9
	test	si,si			; a name?
	jz	pp8			; no
	push	si
	call	put_name
	pop	si
	jc	pp9
pp8:	mov	al,0
	stosb				; (carry is clear)
pp9:	ret
ENDPROC	put_path

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_dir
;
; Adds a directory's path (eg, "\SRC\DOS", or nothing for the root) to a
; message, by adding its parent's path, and then its own name.
;
; Inputs:
;	AX = directory #
;	CX = most directories left in the path
;	DS = ES = our data
;	DI -> next byte of the message
;
; Outputs:
;	If carry clear, DI -> next byte of the message
;	Otherwise, the directory doesn't exist (or its path is too long)
;
; Modifies:
;	AX, BX, CX, DI
;
; Called by:
;	put_path
;
DEFPROC	put_dir
	ASSUMES	<DS,CODE>,<ES,CODE>
	test	ax,ax			; the root?
	jz	pd9			; yes (carry is clear)
	dec	cx			; too many directories?
	stc
	jz	pd9			; yes
	call	dt_ptr			; BX -> DTE
	jc	pd9
	push	si
	push	bx
	mov	ax,[bx].DT_PARENT
	call	put_dir
	pop	si
	jc	pd8
	add	si,DT_NAME
	call	put_name
pd8:	pop	si
pd9:	ret
ENDPROC	put_dir

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_name
;
; Adds a backslash and a name (eg, "\README.TXT" for "README  TXT") to a
; message, if there's room.
;
; Inputs:
;	SI -> name (as in a DIRENT)
;	DS = ES = our data
;	DI -> next byte of the message
;
; Outputs:
;	If carry clear, DI -> next byte of the message
;	Otherwise, there's no room
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	put_dir, put_path
;
DEFPROC	put_name
	ASSUMES	<DS,CODE>,<ES,CODE>
	cmp	di,offset tx_end - 32	; room for a name (and the rest)?
	cmc
	jc	pn9			; no
	mov	al,'\'
	stosb
	mov	cx,size DIR_NAME
pn1:	cmp	cl,3			; at the extension?
	jne	pn2			; no
	cmp	byte ptr [si],' '	; is there one?
	je	pn8			; no
	mov	al,'.'
	stosb
pn2:	lodsb
	cmp	al,' '
	je	pn3
	stosb
pn3:	loop	pn1
pn8:	clc
pn9:	ret
ENDPROC	put_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_fileop
;
; Asks the server to make a change (see DDC_FILEOP in dev.inc): a DOS
; function's request in FO_TABLE becomes its SMB command, whose 1st word
; (with 2 or more) is DDPRW_LENGTH (the attributes or MODE_*), whose last word
; is the command's search attributes (if any), and whose bytes are the
; DIRENT's path (and for a rename, the new path).  Then a new file (CREATE)
; is closed, an open file (OPEN) gets a slot in fid_tbl (see smb_rw), and a
; directory that's removed or renamed changes in dir_tbl.  CLOSE frees the
; file's slot, and sets its time and date (if they're not zero).
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	If carry clear, the change is made
;	Otherwise, AX = error code (a DOS error code)
;
; Modifies:
;	Any
;
; Called by:
;	REQ_PROCS
;
DEFPROC	smb_fileop
	ASSUME	DS:CODE
	mov	ax,ERR_NOTREADY
	cmp	[tcp_conn],1		; connected?
	jb	fo1b			; no
	mov	ax,es:[bx].DDPRW_LBA
	mov	[k_dir],ax
	mov	ax,es:[bx].DDP_CONTEXT
	mov	[new_dir],ax
	mov	dx,es:[bx].DDPRW_LENGTH	; DX = attributes or MODE_*
	mov	al,es:[bx].DDP_CODE
	cmp	al,DOS_DSK_RENAME	; a rename?
	jne	fo0			; no
	push	ds
	lds	si,es:[bx].DDP_PTR	; DS:SI -> new name
	ASSUME	DS:NOTHING
	pop	es
	ASSUME	ES:CODE
	mov	di,offset new_name
	mov	cx,size DIR_NAME
	rep	movsb
	push	es
	pop	ds
	ASSUME	DS:CODE
	les	bx,[req_pkt]
fo0:	call	get_ent			; ES = our data
	mov	bp,offset FO_TABLE
fo1:	cmp	al,ds:[bp]
	je	fo2
	add	bp,4
	cmp	bp,offset FO_END
	jb	fo1
	mov	ax,ERR_INVALID
fo1a:	stc
fo1b:	ret
fo2:	cmp	al,DOS_HDL_CLOSE
	jne	fo2a
	jmp	fo10
fo2a:	cmp	al,DOS_HDL_OPEN
	jne	fo3
	call	get_slot		; is there a slot for the file?
	jc	fo1b			; no
fo3:	mov	ax,ds:[bp+1]		; AL = command, AH = word count
	call	start_msg		; ES:DI -> 1st word
	cmp	ah,2			; 2 or more words?
	jb	fo4			; no
	xchg	ax,dx
	stosw				; the attributes or MODE_*
fo4:	mov	al,ds:[bp+3]
	test	al,al			; search attributes?
	jz	fo5			; no
	cbw
	stosw				; (the last word)
fo5:	call	begin_bytes
	mov	bx,[k_dir]
	mov	si,offset ent.DIR_NAME
	call	put_path
	jc	fo8
	cmp	byte ptr ds:[bp],DOS_DSK_RENAME
	jne	fo6
	mov	bx,[new_dir]
	mov	si,offset new_name
	call	put_path
	jc	fo8
fo6:	sub	cx,cx
	call	transact
	jc	fo1b
	mov	bx,word ptr [rx_buf + RX_WORDS] ; BX = FID (CREATE or OPEN)
	mov	al,ds:[bp]
	cmp	al,DOS_HDL_CREATE
	jne	fo7
	sub	cx,cx
	sub	dx,dx
	jmp	short fo11		; close the new file
fo7:	cmp	al,DOS_HDL_OPEN
	jne	fo7a
	jmp	new_slot
fo7a:	cmp	al,DOS_DSK_RMDIR
	je	fo7b
	cmp	al,DOS_DSK_RENAME
	jne	fo7c
	test	[ent.DIR_ATTR],DIRATTR_SUBDIR
	jz	fo7c
fo7b:	mov	ax,[ent.DIR_CLN]
	call	dt_ptr			; BX -> the directory's DTE
	jc	fo7c
	mov	[bx].DT_NAME,0		; (removed)
	cmp	byte ptr ds:[bp],DOS_DSK_RMDIR
	je	fo7c
	mov	ax,[new_dir]
	mov	[bx].DT_PARENT,ax
	push	ds
	pop	es
	lea	di,[bx].DT_NAME
	mov	si,offset new_name
	mov	cx,size DIR_NAME
	rep	movsb			; (renamed)
fo7c:	clc
	ret
fo8:	mov	ax,ERR_NOPATH
	stc
fo9:	ret
;
; Close an open file: free its slot, and send its FID, time, and date.
;
fo10:	mov	al,byte ptr [ent.DIR_PAD+3]
	mov	cl,4
	shr	al,cl
	cbw
	dec	ax
	mov	si,ax
	shl	si,1			; SI = the slot's index in fid_tbl
	mov	ax,ERR_BADHANDLE
	cmp	si,FID_MAX * 2		; one of our files?
	cmc
	jc	fo9			; no
	sub	bx,bx
	xchg	bx,fid_tbl[si]		; BX = FID
	mov	cx,[ent.DIR_TIME]
	mov	dx,[ent.DIR_DATE]
fo11:	call	unix_time		; DX:AX = time
	push	ax
	mov	ax,(3 SHL 8) OR SC_CLOSE
	call	start_msg		; ES:DI -> 1st word
	xchg	ax,bx
	stosw				; the FID
	pop	ax
	stosw
	xchg	ax,dx
	stosw				; and the time
	call	begin_bytes
	sub	cx,cx
	jmp	transact
ENDPROC	smb_fileop

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_slot
;
; Finds a free slot in fid_tbl.
;
; Inputs:
;	DS = ES = our data
;
; Outputs:
;	If carry clear, DI -> slot, AX = slot # (1-15)
;	Otherwise, AX = ERR_NOHANDLE
;
; Modifies:
;	AX, CX, DI
;
; Called by:
;	new_slot, smb_fileop
;
DEFPROC	get_slot
	ASSUMES	<DS,CODE>,<ES,CODE>
	mov	di,offset fid_tbl
	mov	cx,FID_MAX
	sub	ax,ax
	repne	scasw
	mov	ax,ERR_NOHANDLE
	stc
	jne	gs9
	dec	di
	dec	di
	mov	ax,di
	sub	ax,offset fid_tbl - 2
	shr	ax,1			; (and carry is clear)
gs9:	ret
ENDPROC	get_slot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; new_slot
;
; Gives a file that OPEN opened a free slot in fid_tbl (which smb_fileop
; checked there was), with its key and number in fk_tbl, and returns its
; position on the volume, whose top 4 bits are the slot # (see smb_rw).
;
; Inputs:
;	BX = FID
;	k_dir and ent = the file's directory and DIRENT
;	DS = ES = our data
;
; Outputs:
;	The DIRENT's 1st dword of DIR_PAD = the file's position (see put_ent)
;	Carry clear
;
; Modifies:
;	AX, CX, DX, SI, DI, ES
;
; Called by:
;	smb_fileop
;
DEFPROC	new_slot
	ASSUMES	<DS,CODE>,<ES,CODE>
	call	file_num		; DL = the file's number
	call	get_slot		; DI -> slot, AX = slot #
	mov	[di],bx
	push	ax
	dec	ax
	mov	cl,size FKEY
	mul	cl
	add	ax,offset fk_tbl
	xchg	di,ax			; DI -> the slot's key
	mov	si,offset k_dir
	mov	cx,FK_NUM
	rep	movsb
	mov	[di],dl			; and number
	pop	ax
	mov	cl,12
	shl	ax,cl
	mov	word ptr [ent.DIR_PAD],0
	mov	word ptr [ent.DIR_PAD+2],ax ; the file's position on the volume
	jmp	put_ent
ENDPROC	new_slot

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; file_num
;
; Returns the number of the file in k_dir and ent, which an exact name's
; DDC_FINDENT returns as its DIRENT #, since the kernel tells open files apart
; by their directories and DIRENT #s: an open file's number (see fk_tbl), or
; the lowest number that no open file has.
;
; Inputs:
;	k_dir and ent.DIR_NAME = the file's directory and name
;	DS = ES = our data
;
; Outputs:
;	DX = 4000h + number (0-15)
;
; Modifies:
;	CX, DX, SI, DI
;
; Called by:
;	new_slot, smb_find
;
DEFPROC	file_num
	ASSUMES	<DS,CODE>,<ES,CODE>
	push	bx
	mov	bx,offset fid_tbl
	mov	di,offset fk_tbl
fn1:	cmp	word ptr [bx],0		; is the slot's file open?
	je	fn2			; no
	push	di
	mov	si,offset k_dir
	mov	cx,FK_NUM
	repe	cmpsb			; is it the same file?
	pop	di
	mov	dl,[di].FK_NUM
	je	fn8			; yes, so it has a number
fn2:	add	di,size FKEY
	inc	bx
	inc	bx
	cmp	bx,offset fid_tbl + FID_MAX * 2
	jb	fn1
	mov	dl,-1
fn3:	inc	dx			; DL = the next number to try
	mov	bx,offset fid_tbl
	mov	di,offset fk_tbl + FK_NUM
fn4:	cmp	word ptr [bx],0		; is the slot's file open?
	je	fn5			; no
	cmp	[di],dl			; does it have the number?
	je	fn3			; yes
fn5:	add	di,size FKEY
	inc	bx
	inc	bx
	cmp	bx,offset fid_tbl + FID_MAX * 2
	jb	fn4
fn8:	mov	dh,40h
	pop	bx
	ret
ENDPROC	file_num

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; unix_time
;
; Converts a DOS time and date to an SMB time: seconds since 1970, as if the
; time were UTC (so the server can convert it back), or 0 if both are zero.
;
; Inputs:
;	CX = time
;	DX = date
;	DS = our data
;
; Outputs:
;	DX:AX = SMB time
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	smb_fileop
;
DEFPROC	unix_time
	ASSUME	DS:CODE
	mov	ax,cx
	or	ax,dx			; a time or date?
	jz	ut9			; no (DX:AX = 0)
	push	bx
	push	cx			; save the time
	mov	bx,dx			; BX = date
	mov	cl,5
	shr	dx,cl
	and	dx,0Fh			; DX = month (1-12)
	mov	si,dx
	shl	si,1
	mov	si,MONTH_DAYS[si-2]	; SI = days before the month
	cmp	dl,2			; after February?
	jbe	ut1			; no
	test	bh,06h			; in a leap year?
	jnz	ut1			; no
	inc	si
ut1:	mov	ax,bx
	and	ax,1Fh
	add	si,ax			; SI = day of the year (from 1)
	mov	ax,bx
	mov	cl,9
	shr	ax,cl			; AX = years since 1980
	mov	cx,ax
	add	cx,3
	shr	cx,1
	shr	cx,1			; CX = leap days in those years
	add	si,cx
	mov	cx,365
	mul	cx
	add	ax,si
	add	ax,3652 - 1		; AX = days since 1970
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
	and	ax,3Fh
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
	pop	bx
ut9:	ret
ENDPROC	unix_time

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_ent
;
; Copies the request's DIRENT (at DDPRW_ADDR) to ent.
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;
; Outputs:
;	ent = DIRENT
;	ES = our data
;
; Modifies:
;	CX, SI, DI, ES
;
; Called by:
;	smb_fileop, smb_find
;
DEFPROC	get_ent
	ASSUME	DS:CODE
	push	ds
	lds	si,es:[bx].DDPRW_ADDR
	ASSUME	DS:NOTHING
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	di,offset ent
	mov	cx,size DIRENT SHR 1
	rep	movsw
	pop	ds
	ASSUME	DS:CODE
	ret
ENDPROC	get_ent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_ent
;
; Copies ent to the request's DIRENT (at DDPRW_ADDR).
;
; Inputs:
;	DS = our data
;
; Outputs:
;	Carry clear
;
; Modifies:
;	CX, SI, DI, ES
;
; Called by:
;	new_slot, smb_find
;
DEFPROC	put_ent
	ASSUME	DS:CODE
	les	di,[req_pkt]
	les	di,es:[di].DDPRW_ADDR
	mov	si,offset ent
	mov	cx,size DIRENT SHR 1
	rep	movsw
	clc
	ret
ENDPROC	put_ent

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; need_conn
;
; Checks for a connection.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	If carry clear, connected
;	Otherwise, AX = DDERR_NOTREADY
;
; Modifies:
;	AX
;
; Called by:
;	smb_bpb, smb_find, smb_media, smb_rw
;
DEFPROC	need_conn
	ASSUME	DS:CODE
	cmp	[tcp_conn],1		; carry set if no connection
	mov	ax,DDERR_NOTREADY
	ret
ENDPROC	need_conn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; start_msg
;
; Starts a message in tx_buf: its session header, its SMB header (with the
; command, and our tree and user IDs), and its word count, with every word
; zero.
;
; Inputs:
;	AL = command
;	AH = word count
;	DS = our data
;
; Outputs:
;	ES:DI -> 1st word
;
; Modifies:
;	DI, ES
;
; Called by:
;	search, smb_bpb, smb_connect, smb_fileop, smb_rw
;
DEFPROC	start_msg
	ASSUME	DS:CODE
	push	ax
	push	cx
	push	ds
	pop	es
	ASSUME	ES:CODE
	mov	di,offset tx_buf
	mov	cl,ah
	mov	ch,0
	add	cx,(RX_WORDS + 1) SHR 1	; CX = words to zero
	push	ax
	sub	ax,ax
	rep	stosw
	pop	ax
	mov	di,offset tx_buf + NB_LEN
	mov	word ptr [di],'S' SHL 8 OR 0FFh
	mov	word ptr [di+2],'B' SHL 8 OR 'M'
	mov	[di+SH_CMD],al
	mov	[di+SH_WC],ah
	mov	cx,[smb_tid]
	mov	[di+SH_TID],cx
	mov	cx,[smb_uid]
	mov	[di+SH_UID],cx
	mov	di,offset tx_buf + RX_WORDS
	pop	cx
	pop	ax
	ret
ENDPROC	start_msg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; begin_bytes
;
; Skips a message's words (which follow its word count) and its byte count
; (which transact sets).
;
; Inputs:
;	DS = our data
;
; Outputs:
;	DI -> 1st byte
;
; Modifies:
;	AX, DI
;
; Called by:
;	search, smb_bpb, smb_connect, smb_fileop, smb_rw
;
DEFPROC	begin_bytes
	ASSUME	DS:CODE
	mov	al,[tx_buf + NB_LEN + SH_WC]
	cbw
	shl	ax,1
	add	ax,offset tx_buf + RX_WORDS
	xchg	di,ax
	mov	[bc_ptr],di
	inc	di
	inc	di
	ret
ENDPROC	begin_bytes

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; transact
;
; Sends the message in tx_buf (up to DI), followed by CX bytes from x_ptr, and
; receives the reply (see get_reply): its words go in rx_buf (at RX_WORDS),
; and if x_max is nonzero, up to x_max bytes of its data go to x_ptr.  If the
; connection fails, it ends (see smb_drop).
;
; Inputs:
;	CX = bytes to send from x_ptr
;	DI -> end of the message in tx_buf
;	DS = our data
;
; Outputs:
;	If carry clear, AX = data bytes received
;	Otherwise, AX = error code (a DOS error code; ERR_NOTREADY if the
;	connection failed)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	search, smb_bpb, smb_connect, smb_fileop, smb_rw
;
DEFPROC	transact
	ASSUME	DS:CODE
	sub	ax,ax
	xchg	ax,[x_max]
	mov	[rx_want],ax
	mov	bx,[bc_ptr]
	mov	ax,di
	sub	ax,bx
	dec	ax
	dec	ax
	add	ax,cx
	mov	[bx],ax			; the byte count
	mov	ax,di
	sub	ax,offset tx_buf + NB_LEN
	add	ax,cx
	xchg	ah,al
	mov	word ptr [tx_buf+2],ax	; the message's length (big-endian)
	push	cx
	mov	cx,di
	mov	si,offset tx_buf
	sub	cx,si
	mov	dx,ds
	mov	ah,DDC_WRITE
	call	tcp_call
	pop	cx
	jc	tx8
	jcxz	tx1
	mov	si,[x_ptr]._OFF
	mov	dx,[x_ptr]._SEG
	mov	ah,DDC_WRITE
	call	tcp_call
	jc	tx8
tx1:	call	get_reply		; AX = data bytes received
	jc	tx8
	mov	bl,[rx_buf + NB_LEN + SH_CLASS]
	test	bl,bl			; an error?
	jz	tx9			; no (and carry is clear)
	mov	ax,word ptr [rx_buf + NB_LEN + SH_CODE]
	cmp	bl,ERRSRV		; a DOS error code?
	jne	tx7			; yes
	mov	ax,ERR_ACCDENIED
tx7:	stc
	ret
tx8:	call	smb_drop
	mov	ax,ERR_NOTREADY
	stc
tx9:	ret
ENDPROC	transact

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_reply
;
; Receives a reply: its headers and word count, and then its words and byte
; count (in rx_buf), and then up to rx_want bytes of its data (after a data
; block's 3-byte header) at x_ptr, discarding the rest.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	If carry clear, AX = data bytes received
;	Otherwise, the connection failed (or the reply is too long)
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	transact
;
DEFPROC	get_reply
	ASSUME	DS:CODE
	call	get_head		; DX = DS
	jc	gr9
	mov	cx,SH_WC + 1
	mov	si,offset rx_buf + NB_LEN
	mov	ah,DDC_READ
	call	tcp_call
	jc	gr9
	mov	al,[rx_buf + NB_LEN + SH_WC]
	cmp	al,RX_WC_MAX		; too many words?
	ja	gr8			; yes
	cbw
	shl	ax,1
	inc	ax
	inc	ax
	xchg	cx,ax			; CX = bytes of words and byte count
	mov	ax,word ptr [rx_buf+2]
	xchg	ah,al			; AX = the reply's length
	sub	ax,SH_WC + 1
	sub	ax,cx
	jb	gr8
	mov	[rx_left],ax
	mov	si,offset rx_buf + RX_WORDS
	mov	ah,DDC_READ
	call	tcp_call
	jc	gr9
	sub	bx,bx			; BX = data bytes received
	mov	dx,ds
	cmp	[rx_want],bx		; any data wanted?
	je	gr2			; no
	mov	cx,3
	mov	si,offset tx_buf
	call	rx_part			; (the data block's header)
	jc	gr9
	mov	cx,[rx_want]
	mov	si,[x_ptr]._OFF
	mov	dx,[x_ptr]._SEG
	call	rx_part
	jc	gr9
	mov	bx,cx
	mov	dx,ds
	jmp	short gr2
gr8:	stc
gr9:	ret
gr2:	mov	cx,TX_MAX
	mov	si,offset tx_buf
	call	rx_part			; (discard the rest)
	jc	gr9
	jcxz	gr3
	jmp	gr2
gr3:	xchg	ax,bx			; (and carry is clear)
	ret
ENDPROC	get_reply

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_head
;
; Receives a message's session header (in rx_buf), skipping any keepalives
; that the server sent while the connection was idle.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	If carry clear, AL = the header's 1st byte, DX = DS
;	Otherwise, the connection failed
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	get_reply, smb_connect
;
DEFPROC	get_head
	ASSUME	DS:CODE
	mov	cx,NB_LEN
	mov	si,offset rx_buf
	mov	dx,ds
gh1:	mov	ah,DDC_READ
	call	tcp_call
	jc	gh9
	mov	al,[rx_buf]
	cmp	al,NB_KEEPALIVE
	je	gh1
	clc
gh9:	ret
ENDPROC	get_head

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nb_name
;
; Encodes a server's NetBIOS name as a DNS name with one label: its length
; (32), two letters for each of the name's 16 bytes ('A' plus each half), and
; a null.  The 16 bytes are the name, blank-padded to 15, and its type (20h,
; a file server).
;
; Inputs:
;	DS:SI -> name (ending with a backslash)
;	ES:DI -> 34 bytes for it
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	smb_open
;
DEFPROC	nb_name
	mov	al,32
	stosb
	mov	cx,16
nn1:	lodsb
	cmp	al,'\'			; the end of the name?
	je	nn2			; yes
	cmp	cl,1			; no room but for the type?
	jne	nn3			; no
nn2:	dec	si
	mov	al,' '			; a blank (which is also the type)
nn3:	db	0D4h,10h		; AAM 16 (AH = AL / 16, AL = the rest)
	xchg	ah,al
	add	ax,'AA'
	stosw
	loop	nn1
	mov	al,0
	stosb
	ret
ENDPROC	nb_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rx_part
;
; Receives up to CX of the reply's remaining bytes.
;
; Inputs:
;	CX = most bytes
;	DX:SI -> buffer
;	DS = our data
;
; Outputs:
;	If carry clear, CX = bytes received (0 if none remain)
;	Otherwise, the connection failed
;
; Modifies:
;	AX, CX
;
; Called by:
;	get_reply
;
DEFPROC	rx_part
	ASSUME	DS:CODE
	cmp	cx,[rx_left]
	jbe	rp1
	mov	cx,[rx_left]
rp1:	sub	[rx_left],cx		; (carry is clear)
	jcxz	rp9
	mov	ah,DDC_READ
ENDPROC	rx_part				; (falls into tcp_call)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_call
;
; Makes a request of TCP's driver for our connection: an OPEN (with DX:SI ->
; descriptor), or a READ or WRITE of all CX bytes at DX:SI, or a CLOSE.  A
; CTRLC doesn't interrupt a READ or WRITE (see DDPU_FINISH in tcp_pkt), since a
; message or reply that's only partly sent or received would end the
; connection.
;
; Inputs:
;	AH = DDC_OPEN, DDC_READ, DDC_WRITE, or DDC_CLOSE
;	CX = byte count
;	DX:SI -> buffer (or descriptor)
;	DS = our data
;
; Outputs:
;	If carry clear, AX = context (for an OPEN)
;	Otherwise, AX = error code
;
; Modifies:
;	AX
;
; Called by:
;	get_head, get_reply, rx_part (via rp9, also falls into it),
;	smb_connect, smb_drop, transact
;
DEFPROC	tcp_call
	ASSUME	DS:CODE
	push	bx
	push	cx
	push	dx
	push	si
	push	di
	push	bp
	push	es
	mov	bx,offset tcp_pkt
	mov	[bx].DDP_CMD,ah
	mov	[bx].DDP_STATUS,0
	mov	ax,[tcp_conn]
	mov	[bx].DDP_CONTEXT,ax
	mov	[bx].DDP_PTR._OFF,si
	mov	[bx].DDP_PTR._SEG,dx
	mov	[bx].DDPRW_ADDR._OFF,si
	mov	[bx].DDPRW_ADDR._SEG,dx
	mov	[bx].DDPRW_LENGTH,cx
	push	ds
	pop	es			; ES:BX -> packet
	call	dword ptr [tcp_entry]
	mov	ds,cs:[0].DDH_DATA
	mov	bx,offset tcp_pkt
	mov	ax,[bx].DDP_STATUS
	shl	ah,1			; carry set if DDSTAT_ERROR
	mov	ah,0			; AX = error code (if any)
	jc	tc9
	mov	ax,[bx].DDP_CONTEXT
	cmp	[bx].DDPRW_LENGTH,0	; was everything transferred?
	je	tc9			; yes (and carry is clear)
	stc
tc9:	pop	es
	pop	bp
	pop	di
	pop	si
	pop	dx
	pop	cx
	pop	bx
	DEFLBL	rp9,near
	ret
ENDPROC	tcp_call

	DEFLBL	resident_end

;
; Everything from here on is discarded after initialization.
;

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; smb_init
;
; Saves our drive # and installs smb_req, if there's a drive left for us (see
; load_devices), and with /V (or DDPI_VERBOSE, from a V boot key), reports the
; drive; if there isn't one (so that DOS discards the driver), it reports
; that, with or without /V.  With /N, connections use port 139 (see NB_REQ).
; Any other argument is ignored.
;
; Inputs:
;	ES:BX -> DDPI (DDPI_BUFPTR -> arguments)
;
; Outputs:
;	DDPI updated
;
; Modifies:
;	Any
;
; Called by:
;	SMB (DDH_REQUEST, for DDC_INIT)
;
DEFPROC	smb_init,far
	push	es
	push	bx
	mov	ah,DOS_MSC_GETVARS
	int	21h			; BX = offset in the kernel's data
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[dos_vars],bx		; (see dt_inuse)
	mov	[dos_scb],dx		; DX = scb_active's offset (see smb_rw)
	pop	bx
	pop	es
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	mov	dh,0			; DH = nonzero for /N
	lds	si,es:[bx].DDPI_BUFPTR	; DS:SI -> arguments
	ASSUME	DS:NOTHING
	sub	cx,cx
	or	cl,es:[bx].DDPI_VERBOSE	; CX = nonzero for /V (or a V boot key)
si1:	lodsb
si1a:	test	al,al			; end of the arguments?
	jz	si2			; yes
	cmp	al,dl			; a switch?
	jne	si1			; no
	lodsb
	mov	ah,al
	or	al,20h
	cmp	al,'n'			; /N?
	jne	si1c			; no
	mov	dh,al
si1c:	cmp	al,'v'			; /V?
	jne	si1b			; no
	inc	cx
si1b:	mov	al,ah
	jmp	si1a
si2:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	word ptr ds:[DDH_REQUEST],offset smb_req
	test	dh,dh			; /N?
	jz	si3			; no
	mov	word ptr [PORT_STR+1],'31'
	mov	[PORT_STR+3],'9'
si3:	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	mov	es:[bx].DDPI_END._OFF,offset resident_end
	mov	es:[bx].DDPI_END._SEG,cs
	mov	al,es:[bx].DDPI_DRIVE
	mov	[smb_drive],al
	mov	ah,es:[bx].DDPI_UNITS	; AH = 0 if there's no drive left
	test	ah,ah
	jz	si8			; so report it
	mov	es:[bx].DDPI_UNITS,1
	jcxz	si9			; no /V
si8:	add	al,'A'
	push	ax
	DOSUTIL	PRINTF
	db	"SMB "
	VERSION_STR
	db	" network drive %c:",13,10,0
	pop	ax
	test	ah,ah			; installed?
	jnz	si8a			; yes
	PRINTF	<"SMB not installed - no drive available",13,10>
si8a:	PRINTF	<13,10>
si9:	ret
ENDPROC	smb_init

CODE	ends

	end
