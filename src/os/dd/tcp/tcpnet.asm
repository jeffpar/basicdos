;
; BASIC-DOS TCP/IP Driver (TCP.SYS): Network
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; The rest of TCP.SYS (see tcp.asm): the DHCP and modem data, DNS lookups,
; UDP and TCP input, sending (TCP, IP, ARP, and frames), the link (SLIP, a
; modem, or an Ethernet adapter), DHCP, the port's interrupt handler, and
; the driver's initialization code (tcp_init), which is where the resident
; code ends.
; It's separate from tcp.asm only because MASM 4.00's symbol space can't
; hold both.
;
	DOSFUNC equ 1
	include	macros.inc
	include	bios.inc
	include	dev.inc
	include	devapi.inc
	include	dosapi.inc
	include	cpu.inc
	include	uart.inc
	include	eth.inc
	include	tcp.inc

DEV	group	CODE
CODE	segment word public 'CODE'

	EXTNEAR	<find_ct,get_ip,get_num,get_ticks,go_back,in_flight,poll_tick>
	EXTNEAR	<resend_due,rx_free,rx_window,send_back,st_group,wait_start>
	EXTNEAR	<wait_tick>
	EXTBYTE	<ARP_HDR,BCAST,DNS_IP,GW_IP,MY_IP,NET_MASK,arp_ip,arp_mac>
	EXTBYTE	<arp_ok,com_int,com_rate,dns_state,nb_host,rx_esc,rx_ready>
	EXTBYTE	<st_ip>
	EXTWORD	<com_hdl,com_port,dns_id,dns_port,ip_id,next_port,rx_len>
	EXTWORD	<st_arp_in,st_arp_out,st_tcp_drop,st_tcp_reset,sys_psp>
	EXTWORD	<tcp_list>
	EXTLONG	<data_ptr,dns_addr,eth_addr,eth_recv,eth_send,old_int>
	extrn	tcp_req:far

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;
; DHCP state: dh_type is the message that we're sending (DH_DISCOVER until
; an offer arrives, then DH_REQUEST, and zero once it's acknowledged), and
; DH_OPTS are a request's options (see dhcp); udp_in gathers each reply's
; options in DH_GOT (in this order; see OPT_TBL).
;
dh_type		db	0
dh_sent		db	0		; the dh_type last sent
DH_OPTS		db	50,4		; the address requested
dh_ip		db	4 dup (0)
		db	54,4		; the server that offered it
dh_srv		db	4 dup (0)
DH_PARAM	db	55,3,1,3,6,255	; ask for a mask, gateway, name server
DH_GOT		label	byte
dg_type		db	0		; option 53 (the message type)
dg_mask		db	4 dup (0)	; option 1 (mask)
dg_gw		db	4 dup (0)	; option 3 (first router)
dg_dns		db	4 dup (0)	; option 6 (first name server)
dg_srv		db	4 dup (0)	; option 54 (the server)
DH_GOT_LEN	equ	$ - DH_GOT
OPT_TBL		db	53,dg_type-DH_GOT, 1,dg_mask-DH_GOT, 3,dg_gw-DH_GOT
		db	6,dg_dns-DH_GOT, 54,dg_srv-DH_GOT
OPT_END		equ	$
com_num		db	'2'		; its default port number (see set_com)
COM_OPT		db	","		; an open's port option (with COM_DESC)
COM_DESC	db	"COM2:9600,N,8,1",0,8 dup (0) ; the port's descriptor
COM_DESC_MAX	equ	$ - COM_DESC - 1
	public	COM_DESC,COM_OPT
;
; A modem answers MODEM_INIT (echo off, numeric results, and the basic result
; set, so CONNECT is "1" followed by a CR), and MODEM_DIAL dials the gateway
; (see NET_NUMBER in assets/js/net-gateway.js).
;
MODEM_INIT	db	"ATE0V0X0",CHR_RETURN
MODEM_DIAL	db	"ATDT555-0100",CHR_RETURN
MODEM_END	equ	$
MODEM_WAIT	equ	8	; ticks to wait for a modem to answer

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dns_lookup
;
; Sends the name server a query for a host name's address (type A, class IN),
; and waits for the answer (see udp_in), resending the query as needed (each
; time, we build it again, since other frames use tx_buf in between).
;
; A name that begins with a space (the length of the label that follows) is
; an encoded NetBIOS name (eg, " FDEF...CA", 32 letters; see nb_name in
; smb.asm), whose query (type NB) is a DNS query in all but a few details, but
; it goes to every host on our network (a broadcast), and only the one with
; that name answers, so no answer means there's no such name.  It must come
; from NB_PORT, because Windows 95 sends its answer there no matter what.
;
; Inputs:
;	DS:SI -> host name (ending with a colon)
;	ES = context
;
; Outputs:
;	If carry clear, dns_addr = address, and DS:SI -> the colon after the
;	name; otherwise, AX = error, and DS = our data
;
; Modifies:
;	AX, BX, CX, DX, DI, BP
;
; Called by:
;	get_addr
;
DEFPROC	dns_lookup
	ASSUME	DS:NOTHING
	mov	bx,DNS_SPORT
	cmp	byte ptr [si],' '	; a NetBIOS name?
	jne	dl0a			; no
	inc	si
	mov	bx,NB_PORT
dl0a:	push	ds
	push	si			; save the host name
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[dns_port],bx
	mov	ax,word ptr [DNS_IP]
	mov	dx,word ptr [DNS_IP+2]
	cmp	bx,NB_PORT		; a NetBIOS name?
	jne	dl0b			; no
	mov	ax,word ptr [NET_MASK]	; yes, so DX:AX = our network's
	mov	dx,word ptr [NET_MASK+2] ; broadcast address
	not	ax
	not	dx
	or	ax,word ptr [MY_IP]
	or	dx,word ptr [MY_IP+2]
dl0b:	mov	word ptr [dns_addr],ax
	mov	word ptr [dns_addr+2],dx
	cmp	bx,NB_PORT
	jne	dl0c
	mov	si,offset BCAST		; every host gets a broadcast
	call	set_mac			; set CT_MAC
	jmp	short dl0d
dl0c:	call	arp_resolve		; set CT_MAC
	jc	dl8a			; (AX = error)
dl0d:	call	get_ticks
	mov	[dns_id],ax
	call	wait_start
	jmp	short dl0
dl8:	mov	es,bp			; (a malformed name)
	mov	ax,ERR_NOPATH
dl8a:	pop	si
	pop	si			; (discard the host name)
	stc
	mov	ds,cs:[0].DDH_DATA
	ret
dl0:	mov	[dns_state],DNS_WAIT
	pop	si
	pop	ds
	ASSUME	DS:NOTHING
	push	ds
	push	si			; DS:SI -> host name
	mov	bp,es			; BP = context
	mov	es,cs:[0].DDH_DATA
	ASSUME	ES:CODE
	mov	di,offset tx_buf + 40	; the question's name
dl1:	mov	bx,di			; BX -> the label's length byte
	inc	di
dl2:	cmp	di,offset tx_buf + TX_LEN - 5
	jae	dl8			; the name is too long
	lodsb
	cmp	al,'.'			; the end of a label?
	je	dl3			; yes
	cmp	al,':'			; the end of the name?
	je	dl3			; yes
	test	al,al
	jz	dl8			; no colon (so no port)
	stosb
	jmp	dl2
dl3:	mov	cx,di
	sub	cx,bx
	dec	cx			; CX = label length
	mov	es:[bx],cl
	cmp	al,':'
	jne	dl1
	push	es
	pop	ds
	ASSUME	DS:CODE
	mov	al,0
	stosb				; the name's null label
	mov	cx,0001h		; CX = a standard query (RD set)
	mov	bx,DNS_LPORT
	mov	ah,01h			; AX = type 1 (A), in network order
	cmp	[dns_port],NB_PORT	; a NetBIOS name?
	jne	dl4			; no
	mov	ch,10h			; a broadcast query
	mov	bx,NB_PORT
	mov	ah,20h			; type 32 (NB)
dl4:	stosw
	mov	ah,01h
	stosw				; class 1 (IN)
	mov	ax,[dns_id]
	mov	si,offset tx_buf + 28	; SI -> DNS header
	mov	[si],ax			; ID
	mov	[si+2],cx
	mov	word ptr [si+4],0100h	; one question
	mov	word ptr [si+6],0	; no answers
	mov	word ptr [si+8],0	; no name server records
	mov	word ptr [si+10],0	; no additional records
	sub	si,8			; SI -> UDP header
	mov	[si],bx
	mov	ax,[dns_port]
	mov	[si+2],ax
	mov	cx,di
	sub	cx,offset tx_buf + 20	; CX = UDP length
	mov	ax,cx
	xchg	ah,al
	mov	[si+4],ax
	mov	word ptr [si+6],0	; (checksum)
	add	cx,20			; CX = IP length
	mov	si,offset dns_addr
	mov	al,PROTO_UDP
	call	ip_hdr			; (ES:SI -> destination)
	sub	cx,20			; CX = UDP length
	mov	si,offset tx_buf + 20
	call	sum16			; (CX = UDP length, DX = pseudo sum)
	not	dx
	mov	word ptr [tx_buf + 26],dx
	mov	es,bp			; ES = context
	ASSUME	ES:NOTHING
	mov	cx,di
	sub	cx,offset tx_buf	; CX = frame length
	sub	bx,bx			; BX = 0 (no data)
	call	send_frame
dl5:	call	poll_tick
	jnc	dl5a
	cmp	[dns_port],NB_PORT	; timed out; a NetBIOS name?
	stc
	jne	dl7			; no (AX = ERR_NOTREADY)
	mov	al,ERR_NOFILE		; yes, so no host has it
	jmp	short dl7
dl5a:	cmp	[dns_state],DNS_WAIT	; still waiting?
	jne	dl6			; no
	call	resend_due		; time to resend the query?
	jnc	dl5			; no
	jmp	dl0
dl6:	mov	ax,ERR_NOFILE
	cmp	[dns_state],DNS_FOUND	; carry set unless found
dl7:	mov	[dns_state],0
	pop	si
	pop	ds			; DS:SI -> host name
	ASSUME	DS:NOTHING
	jnc	dl7a
	mov	ds,cs:[0].DDH_DATA	; (carry preserved)
	ret
dl7a:	lodsb
	cmp	al,':'			; the colon after it?
	jne	dl7a			; not yet
	dec	si			; DS:SI -> the colon (carry clear)
	ret
ENDPROC	dns_lookup

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; udp_in
;
; The only UDP packets we expect are DHCP replies (see dhcp), other hosts'
; queries for a NetBIOS name (see nb_query), and the answer to our DNS query
; (see dns_lookup), from which we take the address from the
; first answer if it's type A, or type NB (a NetBIOS name's, which follows 2
; bytes of flags, in an answer that doesn't repeat the question).
;
; A DHCP reply (with our ID, which is the last 4 bytes of our Ethernet
; address) has options that we gather in DH_GOT (only the first 4 bytes of
; each, if it's in OPT_TBL), and if it's an offer while we're discovering,
; we request it; if it's an acknowledgment of our request, we take its
; address, and its settings that no switch gave us (see fill_cfg); and if
; it's a refusal, we start over.
;
; Inputs:
;	DS = our data
;	DS:SI -> UDP header, CX = its length (with its data)
;
; Outputs:
;	dns_state and dns_addr, or DHCP state, updated
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ip_in
;
DEFPROC	udp_in
	ASSUME	DS:CODE
	cmp	word ptr [si+2],DH_CPORT ; to the DHCP client?
	je	ud0			; yes
	cmp	word ptr [si+2],NB_PORT	; to the NetBIOS name port?
	jne	ud0a			; no
	test	byte ptr [si+8+2],0F8h	; a query (not an answer, for example)?
	jnz	ud0a			; no
	jmp	nb_query
ud0a:	cmp	[dns_state],DNS_WAIT	; waiting for an answer?
	jne	ui9			; no
	mov	ax,[dns_port]
	cmp	[si],ax			; from a name server?
	jne	ui9			; no
	add	si,8			; SI -> DNS header
	mov	ax,[dns_id]
	cmp	[si],ax			; our query's answer?
	jne	ui9			; no
	mov	[dns_state],DNS_NONE
	test	byte ptr [si+3],0Fh	; an error?
	jnz	ui9			; yes
	cmp	word ptr [si+6],0	; any answers?
	je	ui9			; no
	cmp	word ptr [si+4],0	; a question?
	lea	si,[si+12]		; SI -> the question or 1st answer
	je	ui1			; no
	call	skip_name
	add	si,4			; skip its type and class
ui1:	call	skip_name		; SI -> the 1st answer's type
	cmp	word ptr [si],2000h	; type NB?
	lodsw
	je	ui2			; yes (its address is 2 bytes further)
	dec	si
	dec	si
	cmp	ax,0100h		; type A?
	jne	ui9			; no
	cmp	word ptr [si+8],0400h	; with a 4-byte address?
	jne	ui9			; no
ui2:	mov	ax,[si+10]
	mov	word ptr [dns_addr],ax
	mov	ax,[si+12]
	mov	word ptr [dns_addr+2],ax
	mov	[dns_state],DNS_FOUND
ui9:	ret
ud0:	cmp	[dh_type],0		; waiting for a DHCP reply?
	je	ui9			; no
	mov	ax,word ptr [my_mac+2]
	cmp	[si+12],ax		; our ID?
	jne	ui9			; no
	mov	ax,word ptr [my_mac+4]
	cmp	[si+14],ax
	jne	ui9
	push	ds
	pop	es
	ASSUME	ES:CODE
	mov	bx,si
	add	bx,cx			; BX -> the end of the packet
	push	si
	mov	di,offset DH_GOT
	mov	cx,DH_GOT_LEN
	sub	ax,ax
	rep	stosb
	add	si,8 + 240		; SI -> the options
ud1:	cmp	si,bx			; any more?
	jae	ud5			; no
	lodsb
	cmp	al,255			; the end?
	je	ud5			; yes
	test	al,al			; padding?
	jz	ud1			; yes
	mov	ah,al			; AH = option
	lodsb
	mov	dl,al			; DL = its length
	mov	di,offset OPT_TBL
ud2:	cmp	ah,[di]			; an option we want?
	je	ud3			; yes
	inc	di
	inc	di
	cmp	di,offset OPT_END
	jb	ud2
	jmp	short ud4
ud3:	mov	cl,dl
	cmp	cl,4			; more than 4 bytes?
	jbe	ud3a			; no
	mov	cl,4			; take only the first 4
ud3a:	mov	ch,0
	mov	al,[di+1]
	cbw
	add	ax,offset DH_GOT
	xchg	di,ax			; DI -> where it goes in DH_GOT
	push	si
	rep	movsb
	pop	si
ud4:	mov	al,dl
	mov	ah,0
	add	si,ax			; SI -> the next option
	jmp	ud1
ud5:	pop	si			; SI -> UDP header
	mov	al,[dg_type]
	mov	ah,[dh_type]
	cmp	ax,(DH_DISCOVER SHL 8) + DH_OFFER
	jne	ud6
	mov	ax,[si+24]		; take its address ("yiaddr")
	mov	word ptr [dh_ip],ax
	mov	ax,[si+26]
	mov	word ptr [dh_ip+2],ax
	mov	ax,word ptr [dg_srv]	; and its server
	mov	word ptr [dh_srv],ax
	mov	ax,word ptr [dg_srv+2]
	mov	word ptr [dh_srv+2],ax
	mov	[dh_type],DH_REQUEST	; and request it
	ret
ud6:	cmp	ax,(DH_REQUEST SHL 8) + DH_ACK
	jne	ud7
	add	si,24
	mov	di,offset MY_IP
	movsw
	movsw				; MY_IP = its address
	mov	si,offset dg_mask
	mov	cx,3
	call	fill_cfg		; and any settings still zero
	mov	[dh_type],0		; done
	ret
ud7:	cmp	ax,(DH_REQUEST SHL 8) + DH_NAK
	jne	ud9
	mov	[dh_type],DH_DISCOVER	; start over
ud9:	ret
ENDPROC	udp_in

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; nb_query
;
; Answers a NetBIOS name query (RFC 1002) for our name (nb_host, whatever the
; type in its 16th byte, since a client may ask for a workstation's or a file
; server's), if any context is for the NetBIOS session port (listening or
; not); any other name gets no answer.  The answer is the query with other
; flags and counts, and 12 more bytes: a TTL, a length, flags (zero, for a
; unique name), and our address.  It has no checksum (RFC 768).
;
; Inputs:
;	DS = our data
;	DS:SI -> UDP header, CX = its length (with its data)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	udp_in
;
DEFPROC	nb_query
	ASSUME	DS:CODE
	cmp	cx,NB_QLEN		; long enough?
	jb	nq9			; no
	mov	bx,[tcp_list]
nq1:	test	bx,bx			; any more contexts?
	jz	nq9			; no
	mov	es,bx
	mov	bx,es:[CT_NEXT]
	cmp	es:[CT_LPORT],NB_SPORT
	jne	nq1
	push	ds
	pop	es
	ASSUME	ES:CODE
	push	si
	add	si,8 + 12		; SI -> the question's name
	mov	di,offset nb_host
	mov	cx,NB_CMP
	repe	cmpsb
	pop	si
	jne	nq9			; it's not ours
	cmp	word ptr [si+NB_QLEN-4],2000h ; type NB?
	jne	nq9			; no
	mov	ax,[si+2]
	xchg	ax,[si]			; swap the ports
	mov	[si+2],ax
	mov	word ptr [si+4],NB_ALEN SHL 8
	lea	di,[si+6]
	sub	ax,ax
	stosw				; no checksum
	inc	di
	inc	di			; (the same ID)
	mov	al,85h
	stosw				; an answer, without an error
	mov	al,ah
	stosw				; no questions
	inc	ah
	stosw				; one answer
	dec	ah
	stosw				; no other records
	stosw
	add	di,NB_NAME + 1 + 4	; (the same name, type, and class)
	stosw
	mov	ah,60
	stosw				; TTL (60 seconds)
	mov	ah,6
	stosw				; 6 more bytes
	mov	ah,al
	stosw				; flags
	push	si
	mov	si,offset MY_IP
	movsw
	movsw
	pop	si
	mov	cx,NB_ALEN
	mov	al,PROTO_UDP
	jmp	send_back
nq9:	ret
	ASSUME	ES:NOTHING
ENDPROC	nb_query

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; skip_name
;
; Skips a DNS name (labels ending with a null, or with a pointer).
;
; Inputs:
;	DS:SI -> name
;
; Outputs:
;	DS:SI -> the byte after it
;
; Modifies:
;	AX, SI
;
; Called by:
;	udp_in
;
DEFPROC	skip_name
	lodsb
	cmp	al,0C0h			; a pointer?
	jae	sn9			; yes (2 bytes)
	cbw
	add	si,ax			; skip the label
	test	al,al			; the null at the end?
	jnz	skip_name		; no
	ret
sn9:	inc	si
	ret
ENDPROC	skip_name

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_in
;
; Finds the TCP segment's connection, and acts on it: RST ends it, SYN+ACK
; completes it, and its data (if it's the next we expect) and FIN go to the
; context, as much as there's room for, which we acknowledge.  A SYN that
; isn't for any connection begins one for a context that's listening at its
; port, if any (see tcp_open), and an acknowledgment of our SYN+ACK completes
; it; if its sender ends it first (RST), the context listens again.
;
; Inputs:
;	DS = our data
;	DS:SI -> TCP header, CX = segment length
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	ip_in
;
DEFPROC	tcp_in
	ASSUME	DS:CODE
	mov	ax,[si+2]		; AX = its destination port
	mov	dx,[si]			; DX = its source port
	mov	di,offset rx_buf + 12	; DI -> its source address
	call	find_ct
	jc	ti9a			; it's not for any connection
	mov	bl,[si+13]		; BL = flags
	test	bl,TCP_RST		; reset?
	jz	ti6			; no
	inc	[st_tcp_reset]
	cmp	es:[CT_STATE],TS_SYNRCVD
	mov	es:[CT_STATE],TS_RESET
	jne	ti9
	inc	es:[CT_STATE]		; (TS_LISTEN)
	mov	es:[CT_RPORT],0
ti9:	ret
ti9a:	mov	bl,[si+13]
	and	bl,TCP_SYN + TCP_ACK + TCP_RST
	cmp	bl,TCP_SYN		; a new connection?
	jne	ti9d			; no
	mov	bx,[tcp_list]
ti9b:	test	bx,bx			; any more contexts?
	jz	ti9d			; no
	mov	es,bx
	cmp	es:[CT_STATE],TS_LISTEN
	jne	ti9c
	cmp	ax,es:[CT_LPORT]	; listening at its port?
	jne	ti9c			; no
	jmp	ti5
ti9c:	mov	bx,es:[CT_NEXT]
	jmp	ti9b
ti9d:	inc	[st_tcp_drop]
	ret
;
; An acknowledgment of bytes that we've sent (at most CT_SNDMAX) updates
; SNDUNA, and the window, and shows that the other end is there (so the
; resends start over); if it acknowledges more than before, the resend
; timer begins again, and if it passes SNDNXT (after go_back), so does that.
;
ti6:	test	bl,TCP_ACK		; an acknowledgment?
	jz	ti6b			; no
	mov	ax,[si+10]
	xchg	ah,al
	mov	dx,[si+8]
	xchg	dh,dl			; DX:AX = acknowledgment number
	sub	ax,es:[CT_SNDUNA].LW
	sbb	dx,es:[CT_SNDUNA].HW	; DX:AX = bytes it acknowledges
	jnz	ti6b			; too many (or before SNDUNA)
	mov	dx,es:[CT_SNDMAX]
	sub	dx,es:[CT_SNDUNA].LW	; DX = bytes we could acknowledge
	cmp	ax,dx			; more than that?
	ja	ti6b			; yes
	mov	dx,[si+14]
	xchg	dh,dl
	mov	es:[CT_SNDWND],dx
	mov	es:[CT_TRIES],0
	test	ax,ax			; any new bytes?
	jz	ti6b			; no
	add	es:[CT_SNDUNA].LW,ax
	adc	es:[CT_SNDUNA].HW,0
	call	get_ticks
	mov	es:[CT_SENT],ax
	mov	es:[CT_TIME],ax		; (progress; see wait_more)
	call	in_flight		; has SNDUNA passed SNDNXT?
	jns	ti6b			; no
	call	go_back			; yes
ti6b:	mov	dx,[si+4]
	xchg	dh,dl
	mov	ax,[si+6]
	xchg	ah,al			; DX:AX = sequence number
	cmp	es:[CT_STATE],TS_SYNRCVD
	je	ti6c
	cmp	es:[CT_STATE],TS_SYNSENT
	jne	ti7
	and	bl,TCP_SYN + TCP_ACK
	cmp	bl,TCP_SYN + TCP_ACK	; the answer to our SYN?
	jne	ti7r			; no
	mov	es:[CT_STATE],TS_OPEN
	mov	cx,1			; (SYN counts as a byte)
	jmp	short ti7c
ti6c:	test	bl,TCP_SYN		; did it resend its SYN?
	jz	ti6d			; no
	jmp	ti5a			; yes, so resend ours
ti6d:	push	ax
	call	in_flight		; has it acknowledged ours?
	pop	ax
	jnz	ti7r			; no
	mov	es:[CT_STATE],TS_OPEN
	jmp	short ti7
ti7r:	ret
;
; Find the data, and unless the segment has neither data nor FIN (eg, it's
; only an ACK), acknowledge it, taking whatever fits if it's the next we
; expect and the connection is open.
;
ti7:	mov	di,[si+12]
	and	di,0F0h
	shr	di,1
	shr	di,1			; DI = TCP header length
	sub	cx,di			; CX = data length
	jb	ti7r
	add	si,di			; SI -> data
	test	bl,TCP_FIN
	jnz	ti7a
	jcxz	ti7r			; nothing to acknowledge
ti7a:	cmp	ax,es:[CT_RCVNXT].LW	; the next we expect?
	jne	ti7x			; no
	cmp	dx,es:[CT_RCVNXT].HW
	jne	ti7x
	cmp	es:[CT_STATE],TS_OPEN
	jne	ti7x
	push	cx			; save the data length
	call	rx_window		; AX = room
	cmp	cx,ax
	jbe	ti7b
	xchg	cx,ax			; CX = what fits
ti7b:	pop	dx			; DX = data length
	push	cx
	call	put_ring
	pop	cx			; CX = bytes taken
	cmp	cx,dx			; all of them?
	jne	ti7f			; no
	test	bl,TCP_FIN		; and FIN?
	jz	ti7f			; no
	mov	es:[CT_STATE],TS_CLOSED
	inc	cx			; (FIN counts as a byte)
ti7f:	call	get_ticks
	mov	es:[CT_TIME],ax		; (progress; see wait_more)
	mov	ax,es:[CT_RCVNXT].LW
	mov	dx,es:[CT_RCVNXT].HW
ti7c:	add	ax,cx
	adc	dx,0
	mov	es:[CT_RCVNXT].LW,ax
	mov	es:[CT_RCVNXT].HW,dx
	jmp	short ti8
ti7x:	inc	[st_tcp_drop]
ti8:	mov	al,TCP_ACK
	jmp	send_ctl
;
; Begin the connection: its next hop is whichever host sent this frame.
;
ti5:	mov	es:[CT_STATE],TS_SYNRCVD
	mov	es:[CT_RPORT],dx
	mov	ax,[di]
	mov	word ptr es:[CT_RIP],ax
	mov	ax,[di+2]
	mov	word ptr es:[CT_RIP+2],ax
	mov	dx,[si+4]
	xchg	dh,dl
	mov	ax,[si+6]
	xchg	ah,al			; DX:AX = sequence number
	add	ax,1			; (SYN counts as a byte)
	adc	dx,0
	mov	es:[CT_RCVNXT].LW,ax
	mov	es:[CT_RCVNXT].HW,dx
	mov	ax,es:[CT_TAIL]
	mov	es:[CT_HEAD],ax		; (no data yet)
	mov	si,offset rx_hdr + 6
	call	set_mac			; set CT_MAC
	call	wait_start		; AX = tick count
	mov	es:[CT_SNDUNA].HW,ax
	mov	es:[CT_SNDUNA].LW,ax
ti5a:	mov	ah,TCP_SYN + TCP_ACK
	jmp	send_syn
ENDPROC	tcp_in

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_ring
;
; Adds received data to the context's CT_DATA (which must have room for it).
;
; Inputs:
;	DS:SI -> data, CX = its length
;	ES = context
;
; Outputs:
;	SI advanced
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	icmp_in, raw_in, tcp_in
;
DEFPROC	put_ring
	mov	di,es:[CT_TAIL]
	jcxz	pt9
pt1:	lodsb
	mov	es:[CT_DATA][di],al
	inc	di
	and	di,es:[CT_MASK]
	loop	pt1
pt9:	mov	es:[CT_TAIL],di
	ret
ENDPROC	put_ring

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; send_syn
;
; Sends (or resends) a connection's first segment, at CT_SNDUNA.
;
; Inputs:
;	AH = flags (TCP_SYN, and TCP_ACK if it's an answer)
;	DS = our data
;	ES = context
;
; Outputs:
;	CT_SNDNXT and CT_SNDMAX updated (SYN counts as a byte)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	tcp_in, tcp_open
;
DEFPROC	send_syn
	ASSUME	DS:CODE
	push	ax
	call	go_back			; SNDNXT = SNDUNA
	pop	ax
	mov	al,ah
	call	send_ctl
	add	es:[CT_SNDNXT].LW,1
	adc	es:[CT_SNDNXT].HW,0
	mov	ax,es:[CT_SNDNXT].LW
	mov	es:[CT_SNDMAX],ax
	ret
ENDPROC	send_syn

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; send_ctl
;
; Sends a segment without data (eg, SYN, ACK, or FIN).
;
; Inputs:
;	AL = flags (TCP_*)
;	DS = our data
;	ES = context
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	dhcp (via send_frame), dns_lookup (via send_frame), icmp_in (via
;	send_eth or send_frame), pull_ring, send_syn, tcp_close, tcp_in,
;	tcp_write (via send_tcp)
;
DEFPROC	send_ctl
	ASSUME	DS:CODE
	sub	bx,bx			; BX = 0 (no data)
	mov	[data_ptr]._SEG,ds	; (a valid segment, for send_frame)
	DEFLBL	send_tcp,near
;
; send_tcp: AL = flags, BX = data length, data_ptr -> data.  The segment's
; header (with an MSS option if it's a SYN) follows the IP header in tx_buf.
;
	mov	di,offset tx_buf + 20
	mov	dx,es:[CT_LPORT]
	mov	[di],dx
	mov	dx,es:[CT_RPORT]
	mov	[di+2],dx
	mov	dx,es:[CT_SNDNXT].HW
	xchg	dh,dl
	mov	[di+4],dx
	mov	dx,es:[CT_SNDNXT].LW
	xchg	dh,dl
	mov	[di+6],dx
	mov	dx,es:[CT_RCVNXT].HW
	xchg	dh,dl
	mov	[di+8],dx
	mov	dx,es:[CT_RCVNXT].LW
	xchg	dh,dl
	mov	[di+10],dx
	mov	ah,al
	mov	al,50h			; a 20-byte header
	test	ah,TCP_SYN
	jz	st1
	mov	al,60h			; a 24-byte header
	mov	word ptr [di+20],0402h	; (an MSS option)
	mov	word ptr [di+22],(TCP_MSS SHR 8) + (TCP_MSS AND 0FFh) * 256
st1:	mov	[di+12],ax		; set the header length and flags
	shr	al,1
	shr	al,1
	mov	ah,0
	push	ax			; save the header length
	call	rx_window
	mov	es:[CT_WIN],ax
	xchg	ah,al
	mov	[di+14],ax
	sub	ax,ax
	mov	[di+16],ax		; (checksum)
	mov	[di+18],ax		; (urgent pointer)
	pop	cx
	push	cx
	add	cx,bx
	add	cx,20			; CX = IP length
	mov	si,offset CT_RIP	; ES:SI -> destination
	mov	al,PROTO_TCP
	call	ip_hdr			; DX = pseudo header sum
	pop	cx			; CX = TCP header length
	push	cx
	mov	si,offset tx_buf + 20
	call	sum16
	push	ds
	lds	si,[data_ptr]
	ASSUME	DS:NOTHING
	mov	cx,bx
	call	sum16
	pop	ds
	ASSUME	DS:CODE
	not	dx
	mov	word ptr [tx_buf + 36],dx
	pop	cx
	add	cx,20			; CX = frame length (without data)
	DEFLBL	send_frame,near
;
; send_frame: CX = bytes in tx_buf, BX = data length, data_ptr -> data.
;
	cmp	[eth_send]._SEG,0	; an Ethernet adapter?
	jne	sf2			; yes
	mov	al,SLIP_END
	call	put_byte
	mov	si,offset tx_buf
	call	slip_send
	push	ds
	lds	si,[data_ptr]
	mov	cx,bx
	call	slip_send
	pop	ds
	mov	al,SLIP_END
	jmp	put_byte
;
; An Ethernet adapter sends the Ethernet header (to the context's next hop)
; and tx_buf, and the data.
;
sf2:	mov	ax,word ptr es:[CT_MAC]
	mov	word ptr [tx_mac],ax
	mov	ax,word ptr es:[CT_MAC+2]
	mov	word ptr [tx_mac+2],ax
	mov	ax,word ptr es:[CT_MAC+4]
	mov	word ptr [tx_mac+4],ax
	DEFLBL	send_eth,near
	add	cx,ETH_HDR		; CX = bytes before the data
	mov	si,offset tx_mac
	push	es
	les	di,[data_ptr]
	call	[eth_send]
	pop	es
	ret
ENDPROC	send_ctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; arp_resolve
;
; Finds the Ethernet address of an IP address's next hop (the address itself
; if it's on our network, or else the gateway's), sending ARP requests until
; one is answered (see arp_in), unless arp_mac is already the next hop's.
; Without an Ethernet adapter, there's nothing to find.
;
; Inputs:
;	DX:AX = IP address (as it's stored: AX holds its first 2 bytes)
;	DS = our data
;	ES = context
;
; Outputs:
;	If carry clear, CT_MAC = the next hop's Ethernet address; otherwise,
;	AX = error (ERR_NOTREADY)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	dns_lookup (also calls set_mac, with DS:SI -> CT_MAC's new address),
;	tcp_open
;
DEFPROC	arp_resolve
	ASSUME	DS:CODE
	cmp	[eth_send]._SEG,0	; an Ethernet adapter?
	je	ar9			; no (and carry is clear)
	mov	bx,ax
	mov	cx,dx
	xor	bx,word ptr [MY_IP]
	xor	cx,word ptr [MY_IP+2]
	and	bx,word ptr [NET_MASK]
	and	cx,word ptr [NET_MASK+2]
	or	bx,cx			; on our network?
	jz	ar1			; yes
	mov	ax,word ptr [GW_IP]
	mov	dx,word ptr [GW_IP+2]	; no, so the next hop is the gateway
ar1:	cmp	ax,word ptr [arp_ip]	; the address we already have?
	jne	ar2			; no
	cmp	dx,word ptr [arp_ip+2]
	jne	ar2
	cmp	[arp_ok],0
	jne	ar8			; yes
ar2:	mov	word ptr [arp_ip],ax
	mov	word ptr [arp_ip+2],dx
	mov	[arp_ok],0
	call	wait_start
ar3:	mov	si,offset BCAST		; (BCAST and arp_ip: whom we ask for)
	mov	ax,0100h		; (a request, in network order)
	call	arp_send
ar4:	call	poll_tick
	jc	ar9			; timed out (AX = ERR_NOTREADY)
	cmp	[arp_ok],0		; answered?
	jne	ar8			; yes
	call	resend_due		; time to ask again?
	jc	ar3			; yes
	jmp	ar4
ar8:	mov	si,offset arp_mac
	DEFLBL	set_mac,near
	mov	di,offset CT_MAC
	mov	cx,3
	rep	movsw			; (carry clear)
ar9:	ret
ENDPROC	arp_resolve

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; arp_send
;
; Sends an ARP request or reply, from us, to its target (whose Ethernet
; address is also the frame's destination: for a request, BCAST).
;
; Inputs:
;	AX = operation (0100h for a request, 0200h for a reply)
;	DS:SI -> target's Ethernet address (6 bytes) and IP address (4)
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	arp_in, arp_resolve
;
DEFPROC	arp_send
	ASSUME	DS:CODE
	inc	[st_arp_out]
	push	es
	push	ds
	pop	es
	ASSUME	ES:CODE
	push	si
	mov	di,offset tx_mac
	mov	cx,3
	rep	movsw			; the frame's destination
	mov	[eth_type],0608h	; (an ARP packet)
	mov	di,offset tx_buf
	mov	si,offset ARP_HDR
	mov	cl,3
	rep	movsw
	stosw				; the operation
	mov	si,offset my_mac
	mov	cl,3
	rep	movsw			; the sender (us)
	mov	si,offset MY_IP
	movsw
	movsw
	pop	si
	mov	cl,5
	rep	movsw			; the target
	mov	si,offset tx_mac
	mov	cx,ETH_HDR + 28
	sub	bx,bx			; (no data)
	call	[eth_send]
	mov	[eth_type],0008h	; (an IP packet)
	pop	es
	ASSUME	ES:NOTHING
	ret
ENDPROC	arp_send

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; arp_in
;
; Processes an ARP packet (for Ethernet and IP): if it's from the address
; we're asking for, arp_mac gets its sender's Ethernet address, and if it's
; a request for our address, we answer it.
;
; Inputs:
;	DS = ES = our data
;	rx_buf = ARP packet (28 bytes)
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	eth_poll
;
DEFPROC	arp_in
	ASSUME	DS:CODE, ES:CODE
	inc	[st_arp_in]
	mov	si,offset rx_buf
	mov	di,offset ARP_HDR
	mov	cx,3
	repe	cmpsw			; Ethernet and IP?
	jne	ai9			; no
	lodsw				; AX = operation, SI -> sender
	mov	dx,word ptr [rx_buf+14]
	cmp	dx,word ptr [arp_ip]	; from the address we're asking for?
	jne	ai2			; no
	mov	dx,word ptr [rx_buf+16]
	cmp	dx,word ptr [arp_ip+2]
	jne	ai2
	push	si
	mov	di,offset arp_mac
	mov	cl,3
	rep	movsw
	pop	si
	mov	[arp_ok],1
ai2:	cmp	ax,0100h		; a request?
	jne	ai9			; no
	mov	ax,word ptr [MY_IP]
	cmp	word ptr [rx_buf+24],ax	; for our address?
	jne	ai9			; no
	mov	ax,word ptr [MY_IP+2]
	cmp	word ptr [rx_buf+26],ax
	jne	ai9
	mov	ax,0200h		; yes, so reply to its sender
	jmp	arp_send
ai9:	ret
	ASSUME	ES:NOTHING
ENDPROC	arp_in

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ip_hdr
;
; Builds an IP header at tx_buf (from us, to the destination), and counts
; the packet.  It allows fragments, since our packets are never longer than
; 576 bytes (FRAME_MAX), which every host must accept (RFC 791), so we need
; no path MTU discovery (RFC 1191).
;
; Inputs:
;	AL = protocol
;	CX = packet length
;	DS = our data
;	ES:SI -> destination address
;
; Outputs:
;	DX = the sum of the TCP or UDP pseudo header (see pseudo)
;
; Modifies:
;	AX, DX, SI
;
; Called by:
;	dhcp, dns_lookup, icmp_in, ip_in (via pseudo), send_ctl (via
;	send_tcp)
;
DEFPROC	ip_hdr
	ASSUME	DS:CODE
	push	bx
	call	st_group		; BX -> the protocol's counters
	inc	word ptr [bx].ST_OUT
	pop	bx
	inc	[st_ip].ST_OUT
	push	cx
	push	di
	mov	di,offset tx_buf
	mov	ah,al
	mov	al,64			; TTL
	mov	[di+8],ax		; TTL and protocol
	mov	word ptr [di],0045h	; IPv4, a 20-byte header
	xchg	ch,cl
	mov	[di+2],cx		; length
	inc	[ip_id]
	mov	ax,[ip_id]
	mov	[di+4],ax
	mov	word ptr [di+6],0	; (no flags: routers can fragment it)
	mov	word ptr [di+10],0	; (checksum)
	mov	ax,word ptr [MY_IP]
	mov	[di+12],ax
	mov	ax,word ptr [MY_IP+2]
	mov	[di+14],ax
	mov	ax,es:[si]
	mov	[di+16],ax
	mov	ax,es:[si+2]
	mov	[di+18],ax
	mov	si,di
	mov	cx,20
	sub	dx,dx
	call	sum16
	not	dx
	mov	[di+10],dx
	mov	si,di
	pop	di
	pop	cx
	DEFLBL	pseudo,near
;
; pseudo: DS:SI -> an IP header, and DX = the sum of its TCP or UDP pseudo
; header (the addresses, protocol, and the length after the IP header), in
; the byte order that sum16 uses (each word as the 8086 loads it).
;
	mov	ax,[si+2]
	xchg	ah,al
	sub	ax,20
	xchg	ah,al
	mov	dx,ax
	mov	ah,[si+9]
	mov	al,0
	add	dx,ax
	adc	dx,[si+12]
	adc	dx,[si+14]
	adc	dx,[si+16]
	adc	dx,[si+18]
	adc	dx,0
	ret
ENDPROC	ip_hdr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; sum16
;
; Adds bytes to a ones' complement sum, as 16-bit words in the order the 8086
; loads them (so the sum is byte-swapped, as is its complement, which can be
; stored as is); an odd last byte is padded with zero.
;
; Inputs:
;	DS:SI -> bytes
;	CX = length
;	DX = sum so far
;
; Outputs:
;	DX = sum (0FFFFh if bytes that include their checksum add up)
;	SI advanced
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	dns_lookup, ip_hdr, ip_in, send_ctl (via send_tcp)
;
DEFPROC	sum16
	shr	cx,1
	pushf
	jcxz	sm2
sm1:	lodsw
	add	dx,ax
	adc	dx,0
	loop	sm1
sm2:	popf
	jnc	sm9
	lodsb
	mov	ah,0
	add	dx,ax
	adc	dx,0
sm9:	ret
ENDPROC	sum16

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; set_com
;
; Sets the port number in COM_DESC, for link_up: the one in a descriptor's
; ",COMn" (in any case), or else the default (com_num).  Only link_up uses it,
; so it has no effect if the link is already up, or on an Ethernet adapter's.
; get_addr checks the rest of the option, and link_up fails if there's no such
; port.
;
; Inputs:
;	DS:SI -> descriptor
;
; Outputs:
;	DS = our data
;
; Modifies:
;	AX, DX, SI, DS
;
; Called by:
;	tcp_open
;
DEFPROC	set_com
	ASSUME	DS:NOTHING
	mov	ah,cs:[com_num]
sc1:	lodsb
	test	al,al			; the end?
	jz	sc9			; yes
	cmp	al,','			; an option?
	jne	sc1			; not yet
	mov	dx,[si]
	and	dx,NOT 2020h		; (upper case)
	cmp	dx,'OC'			; a port?
	jne	sc1			; no
	mov	al,[si+3]
	test	al,al			; is its number missing?
	jz	sc9			; yes (so get_addr finds an error)
	xchg	ah,al			; AH = its number
sc9:	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	[COM_DESC+3],ah
	ret
ENDPROC	set_com

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; link_up
;
; Unless the link is already up, opens the COM port (COM_DESC) exclusively,
; with no current PSP (so that the handle is the system's, not the program's),
; takes it over (IOCTL_COMDEBUG), sets 115200 baud unless the descriptor came
; from a DEVICE= line, and installs tcp_int.  Then, if anything answers
; MODEM_INIT, it's a modem, so dial the gateway (MODEM_DIAL), and wait for it
; to connect.  An Ethernet adapter's link is always up (see tcp_init), but
; until we have an address, we ask a DHCP server for one (see dhcp).
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	Carry clear if the link is up; otherwise, carry set, AX = error
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	tcp_open
;
DEFPROC	link_up
	ASSUME	DS:CODE
	cmp	[eth_recv]._SEG,0	; an Ethernet adapter?
	je	lu0a			; no
	mov	ax,word ptr [MY_IP]
	or	ax,word ptr [MY_IP+2]	; do we have an address? (carry clear)
	jnz	lu0			; yes
	jmp	dhcp			; no
lu0a:	cmp	[com_port],0		; is the link up? (carry clear)
	je	lu0b			; no
lu0:	ret
lu0b:	push	es
	call	swap_psp		; no PSP (see swap_psp)
	mov	dx,offset COM_DESC
	mov	ax,DOS_HDL_OPENRW OR MODE_DENY_RW
	int	21h			; open the port for exclusive access
	jc	lu1
	xchg	bx,ax			; BX = handle
	mov	ax,(DOS_HDL_IOCTL SHL 8) OR IOCTL_COMDEBUG
	int	21h			; DX = port (plus COMDBG_* and IRQ)
	jnc	lu2
	push	ax
	mov	ah,DOS_HDL_CLOSE
	int	21h
	pop	ax
	stc
lu1:	call	swap_psp		; (flags preserved)
	pop	es
	ret
lu2:	call	swap_psp
	mov	[com_hdl],bx
	mov	al,dh
	mov	cl,4
	shr	al,cl
	add	al,INT_HW_TMR		; AL = the IRQ's vector
	mov	[com_int],al
	and	dx,COMDBG_PORT
	mov	[com_port],dx
	cmp	[com_rate],0		; set 115200 baud?
	je	lu3			; no, keep the descriptor's
	add	dx,REG_LCR
	mov	al,LCR_DLAB OR LCR_DATA8
	out	dx,al
	sub	dx,REG_LCR		; DX -> REG_DLL
	mov	al,1			; 115200 baud
	out	dx,al
	inc	dx
	dec	ax
	out	dx,al			; (DLM = 0)
	add	dx,REG_LCR - 1
	mov	al,LCR_DATA8
	out	dx,al
	sub	dx,REG_LCR
lu3:	push	dx
	mov	al,[com_int]
	mov	cx,offset tcp_int
	mov	dx,cs
	cli
	call	far ptr DDINT_SETVEC	; DX:CX = previous vector
	mov	[old_int]._OFF,cx
	mov	[old_int]._SEG,dx
	pop	dx
	push	dx
	add	dx,REG_LSR
lu5:	in	al,dx
	test	al,LSR_DR		; anything already received?
	jz	lu6			; no
	sub	dx,REG_LSR
	in	al,dx			; discard it
	add	dx,REG_LSR
	jmp	lu5
lu6:	pop	dx
	sub	ax,ax
	mov	[rx_len],ax
	mov	[rx_esc],al
	mov	[rx_ready],al
	inc	dx			; DX -> REG_IER
	mov	al,IER_RBR_AVAIL
	out	dx,al
	sti
	pop	es
;
; A modem answers MODEM_INIT with an echo and OK ("0" and a CR), but a gateway
; that's connected directly doesn't answer (the next frame's first SLIP_END
; makes it drop what we sent); a frame sent before our last connection closed
; may still arrive, from either one, but modem_cmd drops it.
;
	mov	si,offset MODEM_INIT
	mov	cx,MODEM_DIAL - MODEM_INIT
	mov	bx,MODEM_WAIT
	sub	di,di			; (wait all MODEM_WAIT ticks)
	call	modem_cmd
	jc	lu8			; interrupted
	jz	lu9			; no answer, so no modem (carry clear)
	xchg	si,ax			; SI = reply length
	cmp	word ptr [rx_buf][si-2],(CHR_RETURN SHL 8) OR '0'
	clc
	jne	lu9			; not OK: no modem
	mov	si,offset MODEM_DIAL
	mov	cx,MODEM_END - MODEM_DIAL
	mov	bx,TIMEOUT * 2
	inc	di			; (wait for the result)
	call	modem_cmd
	jc	lu8
	cmp	ax,2			; "1" (CONNECT) and a CR?
	jne	lu8			; no
	cmp	[rx_buf],'1'
	jne	lu8
	mov	[rx_len],0		; (carry clear)
	ret
lu8:	call	link_idle		; (no connections yet)
	mov	ax,ERR_NOTREADY		; no answer
	stc
lu9:	ret
ENDPROC	link_up

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; link_idle
;
; If there are no connections left, gives the port back: disables its
; interrupts, drops DTR (which hangs up a modem), restores its interrupt
; vector, and closes its handle (see link_up).
;
; Inputs:
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	BX, CX, DX
;
; Called by:
;	link_up, tcp_close, tcp_open
;
DEFPROC	link_idle
	ASSUME	DS:CODE
	cmp	[tcp_list],0		; any connections left?
	jne	li9			; yes
	push	ax
	sub	ax,ax
	mov	dx,ax
	xchg	dx,[com_port]
	test	dx,dx			; is the link up?
	jz	li8			; no
	inc	dx			; DX -> REG_IER
	out	dx,al			; no more interrupts
	add	dx,REG_MCR - REG_IER
	out	dx,al			; drop DTR
	mov	al,[com_int]
	mov	cx,[old_int]._OFF
	mov	dx,[old_int]._SEG
	cli
	call	far ptr DDINT_SETVEC
	sti
	call	swap_psp
	mov	bx,[com_hdl]
	mov	ah,DOS_HDL_CLOSE
	int	21h
	call	swap_psp
li8:	pop	ax
li9:	ret
ENDPROC	link_idle

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dhcp
;
; Asks a DHCP server (RFC 2131) for our address: broadcasts DH_DISCOVER until
; an offer arrives, and then DH_REQUEST (for the offered address, from the
; server that offered it) until it's acknowledged (see udp_in), resending
; each message as needed, and starting over if the request is refused.  We
; ask for the replies to be broadcast, and ip_in takes any IP packet until
; we have an address.  We keep the address until the system restarts (we
; don't renew it).
;
; A message is 300 bytes: its first DH_FIXED bytes (through the Ethernet
; address) follow the IP and UDP headers in tx_buf, and the rest (unused
; names, the "magic cookie", and our options) are sent from rx_buf, which is
; free (see poll_rx) until we poll again.
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	Carry clear if we have an address; otherwise, carry set, AX = error
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	link_up
;
DEFPROC	dhcp
	ASSUME	DS:CODE
	mov	si,offset BCAST
	mov	di,offset CT_MAC
	mov	cx,3
	rep	movsw			; send every frame to everyone
	mov	[dh_type],DH_DISCOVER
	call	wait_start
dh1:	mov	al,[dh_type]
	mov	[dh_sent],al
	push	es
	push	ds
	pop	es
	ASSUME	ES:CODE
	mov	di,offset tx_buf + 20	; DI -> UDP header
	mov	ax,DH_CPORT
	stosw
	mov	ax,DH_SPORT
	stosw
	mov	ax,(DH_ULEN SHR 8) + (DH_ULEN AND 0FFh) * 256
	stosw				; the UDP length (network order)
	sub	ax,ax
	stosw				; (no checksum)
	mov	ax,0101h
	stosw				; a request, from Ethernet
	mov	ax,0006h
	stosw				; 6-byte addresses, no hops
	mov	si,offset my_mac + 2
	movsw
	movsw				; our ID
	sub	ax,ax
	stosw				; no seconds
	mov	ax,0080h
	stosw				; flags (8000h: please broadcast)
	sub	ax,ax
	mov	cx,8
	rep	stosw			; no addresses
	mov	si,offset my_mac
	mov	cl,3
	rep	movsw			; our Ethernet address
	mov	cl,5
	rep	stosw			; (and the rest of its 16 bytes)
	mov	di,offset rx_buf
	mov	cx,DH_REST / 2
	rep	stosw			; the rest is mostly zeros
	mov	di,offset rx_buf + 64 + 128 ; (after 2 unused names)
	mov	ax,8263h
	stosw
	mov	ax,6353h
	stosw				; the "magic cookie" (63825363h)
	mov	ax,0135h
	stosw				; option 53 (message type), 1 byte
	mov	al,[dh_sent]
	stosb
	mov	si,offset DH_PARAM
	mov	cl,DH_GOT - DH_PARAM
	cmp	al,DH_REQUEST		; a request?
	jne	dh2			; no
	mov	si,offset DH_OPTS	; yes, so DH_OPTS too
	mov	cl,DH_GOT - DH_OPTS
dh2:	rep	movsb
	mov	cx,20 + DH_ULEN		; CX = IP length
	mov	si,offset BCAST		; (to 255.255.255.255)
	mov	al,PROTO_UDP
	call	ip_hdr
	pop	es
	ASSUME	ES:NOTHING
	mov	[data_ptr]._OFF,offset rx_buf
	mov	[data_ptr]._SEG,ds
	mov	cx,20 + 8 + DH_FIXED	; CX = bytes in tx_buf
	mov	bx,DH_REST		; BX = bytes in rx_buf
	call	send_frame
dh3:	call	poll_tick
	jc	dh9			; timed out (AX = ERR_NOTREADY)
	mov	al,[dh_type]
	test	al,al			; acknowledged? (carry clear)
	jz	dh9			; yes
	cmp	al,[dh_sent]		; a new message to send?
	jne	dh4			; yes
	call	resend_due		; time to resend this one?
	jnc	dh3			; no
dh4:	jmp	dh1
dh9:	ret
ENDPROC	dhcp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; fill_cfg
;
; Fills each setting that's still zero (see MY_IP) from another set.
;
; Inputs:
;	DS:SI -> settings to fill from
;	ES:DI -> settings to fill (in the same order)
;	CX = number of settings
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, SI, DI
;
; Called by:
;	tcp_init, udp_in
;
DEFPROC	fill_cfg
fc1:	mov	ax,es:[di]
	or	ax,es:[di+2]		; is this one set?
	jz	fc2			; no
	add	si,4			; yes, so skip it
	add	di,4
	jmp	short fc3
fc2:	movsw
	movsw
fc3:	loop	fc1
	ret
ENDPROC	fill_cfg

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; modem_cmd
;
; Sends a modem command, and waits for the reply in rx_buf (which has no
; SLIP_END, so tcp_int keeps it there): either for BX ticks, or with DI set,
; until a CR ends the reply (with numeric results, the result is a number and
; a CR).
;
; Inputs:
;	DS:SI -> command
;	CX = length
;	BX = ticks to wait
;	DI = zero to wait all of them, nonzero to stop at a CR
;
; Outputs:
;	Carry set if interrupted (eg, CTRLC); otherwise, AX = reply length (ZF
;	set if none)
;
; Modifies:
;	AX, BX, CX, DX, SI
;
; Called by:
;	link_up
;
DEFPROC	modem_cmd
	ASSUME	DS:CODE
	mov	[rx_len],0
	call	slip_send
mc1:	call	wait_tick
	jc	mc9			; interrupted
;
; A reply has no SLIP_END, so a frame is an old one (eg, the last one the
; gateway sent before the previous call ended), which would keep tcp_int
; from receiving the reply; drop it.
;
	cmp	[rx_ready],0		; an old frame?
	je	mc1a			; no
	call	rx_free			; yes, so drop it
mc1a:	test	di,di			; stop at a CR?
	jz	mc2			; no
	mov	si,[rx_len]
	test	si,si			; any reply yet?
	jz	mc2			; no
	cmp	[rx_buf][si-1],CHR_RETURN ; has it ended?
	je	mc8			; yes
mc2:	dec	bx
	jnz	mc1
mc8:	mov	ax,[rx_len]
	test	ax,ax			; (and carry clear)
mc9:	ret
ENDPROC	modem_cmd

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; swap_psp
;
; Swaps the current PSP with sys_psp, which is zero except between a pair of
; calls, so that the first sets no current PSP (making any handle it opens or
; closes the system's) and the second restores it.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	None (flags preserved)
;
; Modifies:
;	None
;
; Called by:
;	link_idle, link_up
;
DEFPROC	swap_psp
	ASSUME	DS:CODE
	pushf
	push	ax
	push	bx
	mov	ah,DOS_PSP_GET
	int	21h			; BX = current PSP
	xchg	bx,[sys_psp]
	mov	ah,DOS_PSP_SET
	int	21h
	pop	bx
	pop	ax
	popf
	ret
ENDPROC	swap_psp

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; slip_send
;
; Sends bytes, escaping any that are SLIP_END or SLIP_ESC.
;
; Inputs:
;	DS:SI -> bytes
;	CX = length
;
; Outputs:
;	None
;
; Modifies:
;	AX, CX, DX, SI
;
; Called by:
;	modem_cmd, send_ctl (via send_frame)
;
DEFPROC	slip_send
	jcxz	ss9
ss1:	lodsb
	cmp	al,SLIP_END
	jne	ss2
	mov	al,SLIP_ESC
	call	put_byte
	mov	al,SLIP_ESC_END
	jmp	short ss3
ss2:	cmp	al,SLIP_ESC
	jne	ss3
	call	put_byte
	mov	al,SLIP_ESC_ESC
ss3:	call	put_byte
	loop	ss1
ss9:	ret
ENDPROC	slip_send

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; put_byte
;
; Sends a byte, once the UART's transmitter is ready.
;
; Inputs:
;	AL = byte
;
; Outputs:
;	None
;
; Modifies:
;	DX
;
; Called by:
;	send_ctl (via send_frame), slip_send
;
DEFPROC	put_byte
	push	ax
	mov	dx,cs:[com_port]
	add	dx,REG_LSR
pb1:	in	al,dx
	test	al,LSR_THRE		; ready?
	jz	pb1			; no
	sub	dx,REG_LSR		; DX -> REG_THR
	pop	ax
	out	dx,al
	ret
ENDPROC	put_byte

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_int
;
; The UART's interrupt handler: decodes received bytes into rx_buf until a
; frame ends, and then stops receiving (until poll_rx has processed it) and
; ends any wait for it (see wait_rx).  A frame that's too large is dropped.
; An interrupt that isn't our UART's goes to the previous handler.
;
; Inputs:
;	None
;
; Outputs:
;	None
;
; Modifies:
;	None
;
; Called by:
;	link_up
;
DEFPROC	tcp_int,far
	push	ax
	push	bx
	push	dx
	push	di
	push	ds
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	dx,[com_port]
	inc	dx
	inc	dx			; DX -> REG_IIR
	in	al,dx
	test	al,IIR_NO_INT		; is our UART interrupting?
	jnz	tn9			; no
tn1:	mov	dx,[com_port]
	add	dx,REG_LSR
	in	al,dx
	test	al,LSR_DR		; a byte?
	jz	tn8			; no
	sub	dx,REG_LSR
	in	al,dx			; AL = byte
	cmp	al,SLIP_END
	je	tn4
	cmp	[rx_esc],0		; escaped?
	je	tn2			; no
	mov	[rx_esc],0
	cmp	al,SLIP_ESC_END
	jne	tn1a
	mov	al,SLIP_END
tn1a:	cmp	al,SLIP_ESC_ESC
	jne	tn3
	mov	al,SLIP_ESC
	jmp	short tn3
tn2:	cmp	al,SLIP_ESC
	jne	tn3
	inc	[rx_esc]
	jmp	tn1
tn3:	mov	bx,[rx_len]
	cmp	bx,FRAME_MAX + 1	; room (and 1 more, to flag a big one)?
	jae	tn1			; no
	mov	[rx_buf][bx],al
	inc	[rx_len]
	jmp	tn1
tn4:	mov	bx,[rx_len]
	test	bx,bx			; an empty frame?
	jz	tn1			; yes
	cmp	bx,FRAME_MAX		; too big?
	jbe	tn5			; no
	mov	[rx_len],0		; yes, so drop it
	jmp	tn1
tn5:	inc	[rx_ready]
	inc	dx			; DX -> REG_IER
	mov	al,0
	out	dx,al			; stop receiving
	push	ds
	pop	dx
	sub	di,di			; DX:DI = our wait ID
	DOSUTIL	ENDWAIT
tn8:	mov	al,20h
	out	20h,al			; EOI the interrupt
	pop	ds
	ASSUME	DS:NOTHING
	pop	di
	pop	dx
	pop	bx
	pop	ax
	iret
tn9:	pop	ds
	pop	di
	pop	dx
	pop	bx
	pop	ax
	jmp	cs:[old_int]
ENDPROC	tcp_int

;
; An Ethernet adapter sends tx_buf (and any data) after an Ethernet header
; (tx_mac, my_mac, and the type), and reads a frame's header into rx_hdr,
; and its IP or ARP packet into rx_buf.
;
tx_mac	db	6 dup (0)		; the destination (see send_frame)
my_mac	db	6 dup (0)		; our address (see ETHX_ADDR)
eth_type dw	0008h			; (an IP packet, in network order)
tx_buf	db	TX_LEN dup (0)		; headers (and DNS queries) to send
rx_hdr	db	ETH_HDR dup (0)		; an Ethernet frame's header
rx_buf	db	FRAME_MAX + 1 dup (0)	; the frame received

	public	my_mac,rx_buf,rx_hdr,tx_buf,tx_mac

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_init
;
; Takes DDPI_BUFPTR's arguments (from a DEVICE= line), if any: a port
; descriptor, which goes in COM_DESC (and link_up then keeps its baud rate),
; and switches for the network's settings (see MY_IP): /I:address[/bits],
; /G:address, and /D:address; anything else (including a second descriptor)
; is a syntax error, and then the driver isn't installed.  Finds an Ethernet
; adapter's driver (ETH), if one is loaded, and unless dhcp will get our
; address, sets the settings that no switch gave from DEF_CFG.
; Everything from here on is discarded.
;
; Inputs:
;	ES:BX -> DDPI
;
; Outputs:
;	DDPI updated
;
; Modifies:
;	Any
;
; Called by:
;	TCP (DDH_REQUEST, for DDC_INIT)
;
DEFPROC	tcp_init,far
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	word ptr ds:[DDH_REQUEST],offset tcp_req
	push	es
	push	bx
	mov	ax,DOS_MSC_GETSWC
	int	21h			; DL = switch char
	push	ds
	lds	si,es:[bx].DDPI_BUFPTR	; DS:SI -> arguments
	ASSUME	DS:NOTHING
	pop	es
	ASSUME	ES:CODE
in1:	lodsb
	cmp	al,' '			; a space?
	je	in1			; yes
	ja	in2			; no, an argument
	cmp	al,CHR_TAB		; a tab?
	je	in1			; yes
	jmp	in7			; no, so the end
in2:	cmp	al,dl			; a switch?
	jne	in5			; no
	lodsb
	and	al,NOT 20h		; (upper case)
	mov	ah,al			; AH = switch letter
	lodsb
	cmp	al,':'
	jne	in6
	mov	di,offset MY_IP
	cmp	ah,'I'
	je	in3
	mov	di,offset GW_IP
	cmp	ah,'G'
	je	in3
	mov	di,offset DNS_IP
	cmp	ah,'D'
	jne	in6			; not a switch we know
in3:	push	dx
	push	ax
	call	get_ip			; AL = the character after it
	pop	bx			; BH = switch letter
	pop	dx
	jc	in6			; not an address
	cmp	bh,'I'			; our address?
	jne	in4			; no
	cmp	al,'/'			; and a prefix length?
	jne	in4			; no
	push	dx
	call	get_num			; AX = prefix length
	pop	dx
	jc	in6
	dec	ax
	cmp	ax,31			; from 1 to 32?
	ja	in6			; no
	xchg	cx,ax
	inc	cx			; CX = prefix length
	sub	ax,ax
	mov	bx,ax			; BX:AX = mask (BX = high word)
in3a:	stc
	rcr	bx,1
	rcr	ax,1
	loop	in3a
	xchg	bh,bl
	xchg	ah,al
	mov	word ptr es:[NET_MASK],bx
	mov	word ptr es:[NET_MASK+2],ax
	lodsb
in4:	dec	si			; DS:SI -> the character after it
	cmp	al,' '			; a space, tab, or the end?
	jbe	in1			; yes
	jmp	short in6
in5:	cmp	es:[com_rate],0		; a port descriptor already?
	je	in6			; yes
	mov	es:[com_rate],0		; keep its baud rate
	mov	di,offset COM_DESC
	mov	cx,COM_DESC_MAX
in5a:	stosb
	lodsb
	cmp	al,' '			; the end of the descriptor?
	jbe	in5b			; yes
	loop	in5a
	jmp	short in6		; too long
in5b:	mov	byte ptr es:[di],0
	dec	si
	jmp	in1
in6:	push	es
	pop	ds
	ASSUME	DS:CODE
	PRINTF	<"TCP not installed - syntax error",13,10>
	sub	ax,ax			; (nothing to keep)
	jmp	short in9
in7:	push	es
	pop	ds
	ASSUME	DS:CODE
	mov	al,[COM_DESC+3]
	mov	[com_num],al		; (any descriptor's port number)
	call	get_ticks
	or	ah,0C0h			; (49152 and up)
	mov	[next_port],ax
;
; If an Ethernet adapter's driver (ETH) is loaded, the link is always up: get
; its entries (see ETHX) and its address.
;
	mov	ax,BIOS
	mov	es,ax
	ASSUME	ES:BIOS
	lea	di,[DD_LIST]		; ES:DI -> the first link
	ASSUME	ES:NOTHING
in7a:	cmp	es:[di].DDH_NEXT_OFF,-1	; end of the list?
	je	in8			; yes, so there's no ETH driver
	les	di,es:[di]
	mov	dx,es			; DX:DI -> next driver (code)
	mov	es,es:[di].DDH_DATA	; ES:DI -> next driver (data)
	cmp	word ptr es:[di].DDH_NAME,'TE'
	jne	in7a
	cmp	word ptr es:[di].DDH_NAME+2,' H'
	jne	in7a
	mov	si,offset eth_addr	; DS:SI -> our ETHX pointers
	mov	cx,(size ETHX) SHR 1
in7b:	mov	ax,es:[di + size DDH]
	mov	[si]._OFF,ax
	mov	[si]._SEG,dx
	inc	di
	inc	di
	add	si,size FARPTR
	loop	in7b
	push	ds
	pop	es
	mov	di,offset my_mac
	call	[eth_addr]
;
; With an adapter, if no switch gave our address, dhcp gets it (and any
; other settings that are still zero); otherwise, use DEF_CFG's.
;
	mov	ax,word ptr [MY_IP]
	or	ax,word ptr [MY_IP+2]	; did a switch give our address?
	jz	in8b			; no
in8:	push	ds
	pop	es
	mov	si,offset DEF_CFG
	mov	di,offset MY_IP
	mov	cx,4
	call	fill_cfg
in8b:	mov	ax,offset tcp_init	; (keep everything before this)
in9:	pop	bx
	pop	es
	mov	es:[bx].DDPI_END._OFF,ax
	mov	es:[bx].DDPI_END._SEG,cs
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	ret
ENDPROC	tcp_init
;
; The settings for the network that PCjs's gateway provides (in the same
; order as MY_IP's).
;
DEF_CFG	db	10,0,2,15, 255,255,255,0, 10,0,2,2, 10,0,2,3

CODE	ends

	end
