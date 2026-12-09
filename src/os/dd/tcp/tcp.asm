;
; BASIC-DOS TCP/IP Driver (TCP.SYS)
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; TCP.SYS is a character device driver named TCP whose every open is a TCP
; connection: "TCP:host:port" connects to port on host (a name, which DNS
; resolves, or an address like 10.0.2.2), and the open fails if it can't
; (ERR_NOFILE if the name isn't found, ERR_ACCDENIED if the connection is
; refused, and ERR_NOTREADY if there's no answer within TIMEOUT).  A write
; sends its data, a read waits until it has all the bytes it asked for or
; the other end has closed the connection (so a short read means the end),
; IOCTL_INSTATUS (BASIC's EOF and LOC) waits until at least one byte is
; waiting, returning zero only at the end, and a close ends the connection.
; A descriptor ending with ",NOWAIT" (eg, "TCP:basicdos.com:5150,NOWAIT")
; makes IOCTL_INSTATUS wait only a tick, so zero means nothing is waiting,
; as it does for a serial port (eg, so a game can check for messages
; between keystrokes), and the end of the data is a read fault.
;
; The first open of TCP: loads the driver (EXT\SYS\TCP.SYS on the system
; drive; see dev_auto in devload.asm), or a DEVICE= line can, with a port
; descriptor (eg, "DEVICE=EXT\SYS\TCP.SYS COM1:9600,N,8,1"); by default, it's
; COM2 at 115200 baud.  While any connection is open, the driver takes over
; the port, like the debugger (see link_up), and sends and receives IP
; packets as SLIP frames (RFC 1055); when the last one closes, it gives the
; port back (see link_idle), so other programs can use it in between.  If a
; Hayes-compatible modem answers on the port, the driver dials the gateway
; (MODEM_DIAL) first, and hangs up when it gives the port back.  The other end
; is a gateway (see tools/net/gateway.js) that answers as a small network: our
; address is 10.0.2.15, its server is 10.0.2.2, and its name server is
; 10.0.2.3 (see DEF_CFG), unless switches on a DEVICE= line say otherwise:
; /I:address[/bits] (ours, and the network's prefix length; 24 by default),
; /G:address (the gateway), and /D:address (the name server).
;
; If an Ethernet adapter's driver (ETH; eg, NE2000.SYS) is loaded when this
; driver loads, it uses that instead of a COM port (see ETHX in eth.inc),
; polling the adapter for frames (see eth_poll).  Then, unless /I: gave our
; address, the first open asks a DHCP server for it, and for the network's
; mask, gateway, and name server, unless switches gave those (see dhcp).
; Each IP packet goes in an Ethernet frame to its next hop (its destination,
; if that's on our network, or else the gateway), whose address an ARP
; request finds when a connection opens (see arp_resolve); we answer ARP
; requests for our own address.
;
; The UART's interrupt handler (tcp_int) only decodes one frame into rx_buf,
; and then stops receiving until a request processes it (see poll_rx), so no
; byte is lost as long as the other end waits for the UART (as PCjs's does)
; or resends what we don't acknowledge.  Requests send their own frames,
; polling the UART, and wait for frames with DOSUTIL WAIT (which a CTRLC
; interrupts) or, when there's a time limit, by sleeping a tick at a time.
; We check that frames arrive intact, acknowledge what we receive (only the
; next bytes we expect), and advertise the room left in each connection's
; buffer.  A write waits until the other end has acknowledged all of its
; data, sending no more than the other end's window allows, so its data
; needs no buffer of ours; after RTO ticks without an acknowledgment, we
; resend from the first unacknowledged byte, doubling the wait each time,
; and the write fails after TRIES resends (which also ends the connection).
; SYN, DNS queries, ARP requests, and DHCP messages are resent the same way,
; until TIMEOUT.  On a serial link, a write waits for frames with DOSUTIL
; WAIT, so it resends only when other frames arrive (the gateway's link is
; reliable).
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

CODE	segment word public 'CODE'

;
; A character driver named "TCP" whose name needs a colon.
;
TCP	DDH	<-1,-1,DDATTR_COLON+DDATTR_CHAR,offset tcp_init,0,2020202020504354h>

SLIP_END	equ	0C0h	; ends a frame
SLIP_ESC	equ	0DBh	; escapes the next byte
SLIP_ESC_END	equ	0DCh	; (an escaped SLIP_END)
SLIP_ESC_ESC	equ	0DDh	; (an escaped SLIP_ESC)

FRAME_MAX	equ	576	; largest IP packet we send or receive
TCP_MSS		equ	FRAME_MAX - 40	; largest TCP data we send or receive
RING_SIZE	equ	1024	; receive buffer size (a power of 2)
TIMEOUT		equ	91	; ticks (5 seconds) to wait for an answer
RTO		equ	18	; ticks (1 second) before the first resend
TRIES		equ	6	; resends before a write fails

PROTO_ICMP	equ	1
PROTO_TCP	equ	6
PROTO_UDP	equ	17

ICMP_REPLY	equ	0	; ICMP types: echo reply
ICMP_UNREACH	equ	3	; destination unreachable
ICMP_ECHO	equ	8	; echo request
ICMP_TIMEX	equ	11	; time exceeded

TCP_FIN		equ	01h
TCP_SYN		equ	02h
TCP_RST		equ	04h
TCP_PSH		equ	08h
TCP_ACK		equ	10h

TS_SYNSENT	equ	0	; SYN sent (waiting for SYN+ACK)
TS_OPEN		equ	1	; connected
TS_CLOSED	equ	2	; the other end has closed (FIN received)
TS_RESET	equ	3	; the other end has reset (RST received)

DNS_WAIT	equ	1	; waiting for a DNS answer (see dns_state)
DNS_NONE	equ	2	; the name wasn't found
DNS_FOUND	equ	3	; the name's address is in dns_addr
DNS_LPORT	equ	1D04h	; our DNS port (1053, as a network-order word)
DNS_SPORT	equ	3500h	; the name server's port (53, network order)

DH_DISCOVER	equ	1	; DHCP messages (and dh_type values)
DH_OFFER	equ	2
DH_REQUEST	equ	3
DH_ACK		equ	5
DH_NAK		equ	6
DH_CPORT	equ	4400h	; the DHCP client's port (68, network order)
DH_SPORT	equ	4300h	; the DHCP server's port (67, network order)
DH_FIXED	equ	44	; bytes of a DHCP message in tx_buf (see dhcp)
DH_REST		equ	256	; the rest of it (in rx_buf), for 300 in all
DH_ULEN		equ	8 + DH_FIXED + DH_REST	; its UDP length

CONTEXT		struc
CT_NEXT		dw	?	; 00h: next context (see tcp_list)
CT_STATE	db	?	; 02h: TS_*
CT_SIG		db	?	; 03h: (holds SIG_CT in DEBUG builds)
CT_RIP		dd	?	; 04h: remote address (network order)
CT_RPORT	dw	?	; 08h: remote port (network order)
CT_LPORT	dw	?	; 0Ah: local port (network order)
CT_SNDNXT	dd	?	; 0Ch: next sequence number to send
CT_RCVNXT	dd	?	; 10h: next sequence number to receive
CT_HEAD		dw	?	; 14h: offset of the next byte to read
CT_TAIL		dw	?	; 16h: offset of the next byte to write
CT_WIN		dw	?	; 18h: window last advertised
CT_TIME		dw	?	; 1Ah: tick count when a wait began
CT_PKT		dd	?	; 1Ch: the current request's packet
CT_MODE		dw	?	; 20h: nonzero for NOWAIT (see tcp_ioctl)
CT_SNDUNA	dd	?	; 22h: first sequence number not acknowledged
CT_SNDMAX	dw	?	; 26h: low word of the highest one sent, plus 1
CT_SNDWND	dw	?	; 28h: the other end's window
CT_WBASE	dw	?	; 2Ah: low word of the write's first one
CT_SENT		dw	?	; 2Ch: tick count when the resend timer began
CT_TRIES	db	?	; 2Eh: resends so far (see resend_due)
CT_MAC		db	6 dup (?); 2Fh: the next hop's Ethernet address
CT_DATA		db	RING_SIZE dup (?); 35h: received data
CONTEXT		ends
SIG_CT		equ	'T'

	DEFWORD	com_port,0		; the UART's base port (0 if no link)
	DEFWORD	com_hdl,0		; the port's (system) handle
	DEFBYTE	com_int,0		; the port's interrupt vector
	DEFBYTE	com_rate,1		; nonzero to set 115200 baud
	DEFWORD	sys_psp,0		; PSP to restore (see swap_psp)
	DEFLONG	old_int,0		; the port's previous interrupt handler
	DEFPTR	eth_addr		; ETH's entries (see ETHX), if any
	DEFPTR	eth_send
	DEFPTR	eth_recv
	DEFPTR	eth_read
	DEFPTR	eth_done
	DEFPTR	eth_stat
	DEFWORD	tcp_list,0		; first context, if any
	DEFWORD	next_port,0		; next local port (host order)
	DEFWORD	ip_id,0			; last IP identification
	DEFWORD	rx_len,0		; bytes in rx_buf
	DEFBYTE	rx_esc,0		; nonzero after SLIP_ESC
	DEFBYTE	rx_ready,0		; nonzero when rx_buf holds a frame
	DEFBYTE	dns_state,0		; DNS_* (zero if no lookup is active)
	DEFWORD	dns_id,0		; the lookup's DNS ID
	DEFLONG	dns_addr,0		; the address found (network order)
	DEFLONG	data_ptr,0		; data that send_tcp sends

;
; The network's settings (in this order; see DEF_CFG and fill_cfg); a zero
; MY_IP means we have no address yet (see dhcp).
;
MY_IP		db	4 dup (0)	; our address
NET_MASK	db	4 dup (0)	; the network's mask
GW_IP		db	4 dup (0)	; the gateway's address
DNS_IP		db	4 dup (0)	; the name server's address
;
; BCAST is both the broadcast Ethernet address and IP address; arp_ip must
; follow it (see arp_resolve).
;
BCAST		db	6 dup (0FFh)
arp_ip		db	4 dup (0)	; the next hop that arp_mac is for
arp_mac		db	6 dup (0)	; its Ethernet address (if arp_ok)
arp_ok		db	0		; nonzero if arp_mac is valid
ARP_HDR		db	0,1,8,0,6,4	; Ethernet, IP, and their lengths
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
NOWAIT_OPT	db	",NOWAIT",0	; a descriptor option (see get_addr)
PING_OPT	db	"PING",0	; the echo request port (see get_addr)
COM_DESC	db	"COM2:9600,N,8,1",0,8 dup (0) ; the port's descriptor
COM_DESC_MAX	equ	$ - COM_DESC - 1
;
; A modem answers MODEM_INIT (echo off, numeric results, and the basic result
; set, so CONNECT is "1" followed by a CR), and MODEM_DIAL dials the gateway
; (see NET_NUMBER in assets/js/net-gateway.js).
;
MODEM_INIT	db	"ATE0V0X0",CHR_RETURN
MODEM_DIAL	db	"ATDT555-0100",CHR_RETURN
MODEM_END	equ	$
MODEM_WAIT	equ	4	; ticks to wait for a modem to answer
;
; Counters (16-bit, wrapping) for statistics (see tcp_stat): ICMP, UDP, and
; TCP each have a STATS (messages received, sent, and dropped for a bad
; checksum or length), and IP's counts packets received, sent, and dropped
; for a bad header (eg, its checksum), and the rest count packets dropped
; for other reasons, and other events.
;
STATS		struc
ST_IN		dw	?	; received
ST_OUT		dw	?	; sent
ST_ERR		dw	?	; dropped (bad checksum or length)
STATS		ends

NET_STATS	label	word
st_ip		STATS	<0,0,0>	; IP packets (ST_ERR: bad headers)
st_ip_addr	dw	0	; dropped: not addressed to us
st_ip_frag	dw	0	; dropped: fragments
st_ip_proto	dw	0	; dropped: other protocols
st_resend	dw	0	; resends (after no answer; see resend_due)
st_icmp		STATS	<0,0,0>	; ICMP messages
st_unreach	dw	0	; destination unreachable messages
st_timex	dw	0	; time exceeded messages
st_icmp_misc	dw	0	; other ICMP messages (eg, source quench)
st_udp		STATS	<0,0,0>	; UDP datagrams
st_tcp		STATS	<0,0,0>	; TCP segments
st_tcp_reset	dw	0	; resets received
st_tcp_drop	dw	0	; dropped: no connection, or not the next
st_arp_in	dw	0	; ARP packets received
st_arp_out	dw	0	; ARP packets sent
NS_COUNT	equ	($ - NET_STATS) / 2
NS_LEN		equ	16 + 6 + size ETHS + NS_COUNT * 2 ; (see tcp_stat)

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_req
;
; Handles every request after DDC_INIT (see tcp_init): OPEN, CLOSE, READ,
; WRITE, and IOCTLIN (IOCTL_INSTATUS only); any other is DDERR_UNKCMD.  Every
; request but OPEN has its connection's context, where we save the packet's
; address (CT_PKT), since the handlers address the context with ES.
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
;	tcp_init (installs it)
;
DEFPROC	tcp_req,far
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	al,es:[bx].DDP_CMD
	cmp	al,DDC_OPEN
	jne	tq1
	call	tcp_open
	ret
tq1:	push	es
	push	bx
	cmp	al,DDC_IOCTLIN
	jne	tq2
	cmp	es:[bx].DDP_CODE,IOCTL_RCVCDATA	; statistics?
	jne	tq2			; no
	call	tcp_stat
	jmp	short tq9
tq2:	mov	cx,es:[bx].DDP_CONTEXT
	jcxz	tq7			; no context (a "TCP:" open)
	mov	dx,es
	mov	es,cx			; ES = context
	ASSERT	STRUCT,es:[0],CT
	mov	es:[CT_PKT]._OFF,bx
	mov	es:[CT_PKT]._SEG,dx
	mov	bx,offset tcp_read
	cmp	al,DDC_READ
	je	tq8
	mov	bx,offset tcp_write
	cmp	al,DDC_WRITE
	je	tq8
	mov	bx,offset tcp_close
	cmp	al,DDC_CLOSE
	je	tq8
	mov	bx,offset tcp_ioctl
	cmp	al,DDC_IOCTLIN
	je	tq8
	mov	bx,offset tcp_none
tq8:	call	bx			; DX = status
	jmp	short tq9
tq7:	mov	dx,DDSTAT_DONE		; (only a CLOSE succeeds)
	cmp	al,DDC_CLOSE
	je	tq9
	mov	dx,DDSTAT_DONE + DDSTAT_ERROR + DDERR_UNKCMD
tq9:	pop	bx
	pop	es
	mov	es:[bx].DDP_STATUS,dx
	ret
ENDPROC	tcp_req

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_open
;
; Makes a connection's context, finds its address (see get_addr), sends SYN,
; and waits for the SYN+ACK that completes the connection.  "TCP:" alone
; makes no connection: its handle can only get statistics (see tcp_stat).
;
; Inputs:
;	DS = our data
;	ES:BX -> DDP
;	[DDP].DDP_PTR -> context descriptor (eg, "TCP:basicdos.com:80")
;
; Outputs:
;	DDP updated (DDP_CONTEXT = new context)
;
; Modifies:
;	Any
;
; Called by:
;	tcp_req
;
DEFPROC	tcp_open
	ASSUME	DS:CODE
;
; "TCP:" alone opens no connection (DDP_CONTEXT stays zero), only a handle
; for statistics (see tcp_stat).
;
	push	ds
	lds	si,es:[bx].DDP_PTR
	ASSUME	DS:NOTHING
to_0:	lodsb
	test	al,al			; the end?
	jz	to_0a			; yes
	cmp	al,':'			; the colon after the device name?
	jne	to_0			; not yet
	lodsb
to_0a:	pop	ds
	ASSUME	DS:CODE
	test	al,al			; anything after it?
	jnz	to_1			; yes
	cbw
	mov	es:[bx].DDP_CONTEXT,ax	; (zero)
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	ret
to_1:	push	es
	push	bx
	mov	di,size CONTEXT
	sub	si,si			; SI:DI = length
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,CPU_ALLOC SHL 8	; AL = 0 (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = context
	jnc	to0
	mov	ax,ERR_NOMEMORY
	jmp	to8
to0:	mov	es,ax
	DBGINIT	STRUCT,es:[0],CT
	sub	ax,ax
	mov	es:[CT_STATE],al	; TS_SYNSENT
	mov	es:[CT_HEAD],ax
	mov	es:[CT_TAIL],ax
	mov	es:[CT_MODE],ax
	call	tcp_lock
	call	link_up			; make sure the port is ours
	jc	to0a			; (AX = error)
	pop	bx
	pop	ds
	ASSUME	DS:NOTHING
	push	ds
	push	bx
	lds	si,[bx].DDP_PTR		; DS:SI -> descriptor
	call	get_addr		; set CT_RIP and CT_RPORT
	jc	to0a			; (AX = error)
	ASSUME	DS:CODE
	mov	ax,word ptr es:[CT_RIP]
	mov	dx,word ptr es:[CT_RIP+2]
	call	arp_resolve		; set CT_MAC
	jnc	to0b
to0a:	jmp	to7			; (AX = error)
to0b:
;
; Choose a local port and an initial sequence number, link the context, send
; SYN (with our MSS), and wait for the connection, resending SYN as needed.
;
	mov	ax,[next_port]
	inc	[next_port]
	xchg	ah,al
	mov	es:[CT_LPORT],ax
	call	wait_start		; AX = tick count
	mov	es:[CT_SNDUNA].HW,ax
	mov	es:[CT_SNDUNA].LW,ax
	mov	ax,es
	xchg	ax,[tcp_list]
	mov	es:[CT_NEXT],ax
	cmp	es:[CT_RPORT],0		; for echo requests (see ping_write)?
	jne	to1			; no
	mov	es:[CT_STATE],TS_OPEN
	mov	es:[CT_WIN],RING_SIZE	; (so pull_ring never sends an ACK)
	jmp	short to3
to1:	call	go_back			; SNDNXT = SNDUNA (our SYN's)
	mov	al,TCP_SYN
	call	send_ctl
	add	es:[CT_SNDNXT].LW,1
	adc	es:[CT_SNDNXT].HW,0
	mov	ax,es:[CT_SNDNXT].LW
	mov	es:[CT_SNDMAX],ax
to2:	call	poll_tick
	jc	to6			; timed out (AX = ERR_NOTREADY)
	cmp	es:[CT_STATE],TS_SYNSENT ; still waiting?
	jne	to3			; no
	call	resend_due		; time to resend SYN?
	jc	to1			; yes
	jmp	to2
to3:	mov	ax,ERR_ACCDENIED
	cmp	es:[CT_STATE],TS_RESET	; refused?
	je	to6			; yes
	call	tcp_unlock
	mov	ax,es
	pop	bx
	pop	es
	mov	es:[bx].DDP_CONTEXT,ax
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	ret
to6:	call	ct_unlink
;
; The open failed, so forget arp_mac, in case it's what failed (eg, the
; gateway was replaced); the next open asks for it again.
;
to7:	mov	[arp_ok],0
	call	ct_free			; (AX preserved)
	call	link_idle
	call	tcp_unlock
to8:	pop	bx
	pop	es
	or	ax,DDSTAT_DONE + DDSTAT_ERROR
	mov	es:[bx].DDP_STATUS,ax
	ret
ENDPROC	tcp_open

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_close
;
; Sends FIN if the connection is still open (either way), and frees its
; context.
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	DX = status
;
; Modifies:
;	Any
;
; Called by:
;	tcp_ioctl (via tcp_done), tcp_req
;
DEFPROC	tcp_close
	ASSUME	DS:CODE
	call	tcp_lock
	cmp	es:[CT_RPORT],0		; for echo requests?
	je	tc1			; yes (there's no connection)
	cmp	es:[CT_STATE],TS_CLOSED	; open in either direction?
	ja	tc1			; no (TS_RESET)
	mov	al,TCP_FIN + TCP_ACK
	call	send_ctl
tc1:	call	ct_unlink
	call	ct_free
	call	link_idle
	call	tcp_unlock
	DEFLBL	tcp_done,near
	mov	dx,DDSTAT_DONE
	ret
ENDPROC	tcp_close

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_none
;
; Handler for unsupported requests.
;
; Inputs:
;	None
;
; Outputs:
;	DX = status (DDERR_UNKCMD)
;
; Modifies:
;	DX
;
; Called by:
;	tcp_ioctl, tcp_req
;
DEFPROC	tcp_none
	mov	dx,DDSTAT_DONE + DDSTAT_ERROR + DDERR_UNKCMD
	ret
ENDPROC	tcp_none

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_stat
;
; IOCTL_RCVCDATA, on any TCP: handle (eg, NET STAT's, opened as "TCP:"
; alone), copies the network's statistics (NS_LEN bytes) to the request's
; buffer, and returns their length; a shorter buffer is DDERR_BADREQ.  In
; order, they are our network's settings (MY_IP, NET_MASK, GW_IP, and
; DNS_IP), our Ethernet address (my_mac), the adapter's counters (ETHS; or
; zeros without an adapter), and our counters (NET_STATS).
;
; Inputs:
;	DS = our data
;	ES:BX -> DDPRW
;
; Outputs:
;	DX = status
;
; Modifies:
;	AX, CX, DX, SI, DI
;
; Called by:
;	tcp_req
;
DEFPROC	tcp_stat
	ASSUME	DS:CODE
	mov	dx,DDSTAT_DONE + DDSTAT_ERROR + DDERR_BADREQ
	cmp	es:[bx].DDPRW_LENGTH,NS_LEN	; room for them?
	jb	tt9				; no
	mov	es:[bx].DDP_CONTEXT,NS_LEN
	push	es
	les	di,es:[bx].DDPRW_ADDR
	mov	si,offset MY_IP
	mov	cx,8
	rep	movsw			; MY_IP through DNS_IP
	mov	si,offset my_mac
	mov	cl,3
	rep	movsw
	mov	cl,(size ETHS) / 2
	cmp	[eth_stat]._SEG,0	; an Ethernet adapter?
	je	tt1			; no
	call	[eth_stat]
	jmp	short tt2
tt1:	sub	ax,ax
	rep	stosw
tt2:	mov	si,offset NET_STATS
	mov	cl,NS_COUNT
	rep	movsw
	pop	es
	mov	dx,DDSTAT_DONE
tt9:	ret
ENDPROC	tcp_stat

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; st_group
;
; Gets the counters (STATS) for an IP packet's protocol.
;
; Inputs:
;	AL = protocol
;
; Outputs:
;	If carry clear, BX -> STATS; otherwise, the protocol isn't ours
;
; Modifies:
;	BX
;
; Called by:
;	ip_hdr, ip_in
;
DEFPROC	st_group
	mov	bx,offset st_icmp
	cmp	al,PROTO_ICMP
	je	sg9
	mov	bx,offset st_udp
	cmp	al,PROTO_UDP
	je	sg9
	mov	bx,offset st_tcp
	cmp	al,PROTO_TCP
	je	sg9
	stc
sg9:	ret
ENDPROC	st_group

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_ioctl
;
; IOCTL_INSTATUS returns the number of bytes waiting, waiting for at least
; one while the connection is open, so zero means the end of the data; with
; NOWAIT (see get_addr), it waits only a tick for one, so zero means none,
; and the end of the data is a read fault instead.
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	DX = status
;
; Modifies:
;	Any
;
; Called by:
;	tcp_req
;
DEFPROC	tcp_ioctl
	lds	bx,es:[CT_PKT]
	ASSUME	DS:NOTHING
	cmp	[bx].DDP_CODE,IOCTL_INSTATUS
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	jne	tcp_none
	call	tcp_lock
tl1:	call	poll_rx
	call	rx_count		; AX = bytes waiting
	jnz	tl2			; some
	cmp	es:[CT_MODE],ax		; NOWAIT? (AX is zero)
	jne	tl3			; yes
	cmp	es:[CT_STATE],TS_OPEN	; could more arrive?
	jne	tl2			; no
	call	wait_rx
	jnc	tl1
	sub	ax,ax			; (interrupted)
tl2:	lds	bx,es:[CT_PKT]
	ASSUME	DS:NOTHING
	mov	[bx].DDP_CONTEXT,ax
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	call	tcp_unlock
	jmp	tcp_done
tl3:	cmp	es:[CT_STATE],TS_OPEN	; could more arrive?
	jne	tl4			; no, so it's the end
	call	wait_tick		; let other sessions run for a tick
	call	poll_rx
	call	rx_count		; AX = bytes waiting (if any)
	jmp	tl2
tl4:	call	tcp_unlock
	mov	dx,DDSTAT_DONE + DDSTAT_ERROR + DDERR_RDFAULT
	ret
ENDPROC	tcp_ioctl

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_read
;
; Reads the request's bytes, waiting while there are too few and the
; connection is open; when it's closed, a read gets what's left.
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	DX = status
;
; Modifies:
;	Any
;
; Called by:
;	tcp_req
;
DEFPROC	tcp_read
	ASSUME	DS:CODE
	call	tcp_lock
tr1:	call	poll_rx
	call	pull_ring		; CX = bytes still wanted
	jcxz	tr8			; none
	cmp	es:[CT_STATE],TS_OPEN	; could more arrive?
	jne	tr8			; no
	call	wait_rx
	jnc	tr1
	mov	dx,DDSTAT_DONE + DDSTAT_ERROR + DDERR_RDFAULT
	jmp	short tr9
tr8:	mov	dx,DDSTAT_DONE
tr9:	call	tcp_unlock
	ret
ENDPROC	tcp_read

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_write
;
; Sends the request's bytes, in segments of at most TCP_MSS bytes, as the
; other end's window allows, and waits until they're all acknowledged; it's
; a write fault unless the connection is open.  The data stays where the
; request has it, so CT_WBASE (the sequence number of its first byte) gives
; any byte's offset; the bytes not acknowledged go back in DDPRW_LENGTH.
; When nothing is in flight and the window is zero, we send a byte anyway
; (which the other end acknowledges, with its window, when it drops it).
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	DX = status
;
; Modifies:
;	Any
;
; Called by:
;	tcp_req
;
DEFPROC	tcp_write
	ASSUME	DS:CODE
	cmp	es:[CT_RPORT],0		; for echo requests?
	jne	tw0			; no
	jmp	ping_write
tw0:	mov	dx,DDSTAT_DONE + DDSTAT_ERROR + DDERR_WRFAULT
	cmp	es:[CT_STATE],TS_OPEN
	jne	tw9
	call	tcp_lock
	mov	ax,es:[CT_SNDNXT].LW
	mov	es:[CT_WBASE],ax
	mov	es:[CT_TRIES],0
	jmp	short tw1
tw6:	mov	es:[CT_STATE],TS_RESET	; no answer, so the connection is over
tw7:	mov	dx,DDSTAT_DONE + DDSTAT_ERROR + DDERR_WRFAULT
	jmp	short tw8a
tw8:	mov	dx,DDSTAT_DONE
tw8a:	mov	ax,es:[CT_SNDUNA].LW
	sub	ax,es:[CT_WBASE]	; AX = bytes acknowledged
	push	ds
	lds	bx,es:[CT_PKT]
	ASSUME	DS:NOTHING
	sub	[bx].DDPRW_LENGTH,ax	; DDPRW_LENGTH = bytes not written
	pop	ds
	ASSUME	DS:CODE
	push	dx
	call	tcp_unlock
	pop	dx
tw9:	ret
tw1:	call	poll_rx
	cmp	es:[CT_STATE],TS_RESET	; has the connection ended?
	je	tw7			; yes
	call	in_flight		; anything to time?
	jz	tw2			; no
	call	resend_due		; time to resend it?
	jnc	tw2			; no
	cmp	es:[CT_TRIES],TRIES	; too many times?
	ja	tw6			; yes
	call	go_back			; resend from SNDUNA
tw2:	push	ds
	lds	bx,es:[CT_PKT]
	ASSUME	DS:NOTHING
	mov	cx,[bx].DDPRW_LENGTH
	mov	si,[bx].DDPRW_ADDR._OFF
	mov	dx,[bx].DDPRW_ADDR._SEG
	pop	ds
	ASSUME	DS:CODE
	mov	ax,es:[CT_SNDUNA].LW
	sub	ax,es:[CT_WBASE]	; AX = bytes acknowledged
	cmp	ax,cx			; all of them?
	jae	tw8			; yes
	mov	ax,es:[CT_SNDNXT].LW
	sub	ax,es:[CT_WBASE]	; AX = bytes sent
	sub	cx,ax			; CX = bytes not sent
	jz	tw5			; none
	add	si,ax
	mov	[data_ptr]._OFF,si
	mov	[data_ptr]._SEG,dx
	mov	bx,es:[CT_SNDWND]
	call	in_flight		; AX = bytes in flight
	jnz	tw3			; some
	call	get_ticks
	mov	es:[CT_SENT],ax		; start the resend timer
	sub	ax,ax
	test	bx,bx			; a zero window?
	jnz	tw3			; no
	inc	bx			; yes, so send a byte anyway
tw3:	sub	bx,ax			; BX = room left in the window
	jbe	tw5			; none
	cmp	bx,cx
	jb	tw3a
	mov	bx,cx			; BX = bytes not sent, if fewer
tw3a:	cmp	bx,TCP_MSS
	jb	tw4
	mov	bx,TCP_MSS		; BX = bytes in this segment
tw4:	mov	al,TCP_ACK + TCP_PSH
	push	bx
	call	send_tcp
	pop	bx
	add	es:[CT_SNDNXT].LW,bx
	adc	es:[CT_SNDNXT].HW,0
	mov	ax,es:[CT_SNDNXT].LW
	sub	ax,es:[CT_WBASE]	; AX = bytes sent now
	mov	dx,es:[CT_SNDMAX]
	sub	dx,es:[CT_WBASE]	; DX = most bytes sent before
	cmp	ax,dx			; more now?
	jbe	tw4a			; no (we resent some)
	mov	ax,es:[CT_SNDNXT].LW
	mov	es:[CT_SNDMAX],ax
tw4a:	jmp	tw2
tw5:	call	wait_rx
	jc	tw5a			; (interrupted)
	jmp	tw1
tw5a:	jmp	tw7
ENDPROC	tcp_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ping_write
;
; A write to a context for echo requests ("TCP:host:PING"; see get_addr)
; sends an echo request with the written data (at most FRAME_MAX - 28 bytes;
; any more aren't written), whose identifier is CT_LPORT and whose sequence
; number is CT_SNDNXT's low word (counting each request); icmp_in puts the
; data of each echo reply for it in CT_DATA, to be read.
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	DX = status
;
; Modifies:
;	Any
;
; Called by:
;	tcp_write
;
DEFPROC	ping_write
	ASSUME	DS:CODE
	call	tcp_lock
	push	ds
	lds	bx,es:[CT_PKT]
	ASSUME	DS:NOTHING
	mov	cx,[bx].DDPRW_LENGTH
	cmp	cx,FRAME_MAX - 28	; more than a packet holds?
	jbe	pw1			; no
	mov	cx,FRAME_MAX - 28
pw1:	sub	[bx].DDPRW_LENGTH,cx	; DDPRW_LENGTH = bytes not written
	mov	si,[bx].DDPRW_ADDR._OFF
	mov	dx,[bx].DDPRW_ADDR._SEG
	pop	ds
	ASSUME	DS:CODE
	mov	[data_ptr]._OFF,si
	mov	[data_ptr]._SEG,dx
	mov	bx,cx			; BX = data length
	mov	di,offset tx_buf + 20
	mov	word ptr [di],ICMP_ECHO	; type and code
	mov	ax,es:[CT_LPORT]
	mov	[di+4],ax		; identifier
	inc	es:[CT_SNDNXT].LW
	mov	ax,es:[CT_SNDNXT].LW
	xchg	ah,al
	mov	[di+6],ax		; sequence number
	sub	dx,dx
	mov	[di+2],dx		; (checksum)
	mov	si,di
	mov	cx,8
	call	sum16
	push	ds
	lds	si,[data_ptr]
	ASSUME	DS:NOTHING
	mov	cx,bx
	call	sum16
	pop	ds
	ASSUME	DS:CODE
	not	dx
	mov	[di+2],dx
	lea	cx,[bx+28]		; CX = IP length
	mov	si,offset CT_RIP	; ES:SI -> destination
	mov	al,PROTO_ICMP
	call	ip_hdr
	mov	cx,28			; CX = bytes in tx_buf
	call	send_frame
	call	tcp_unlock
	jmp	tcp_done
ENDPROC	ping_write

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_addr
;
; Sets the context's remote address and port from a descriptor's "host:port"
; (after its first colon), where host is either an address (eg, 10.0.2.2) or
; a name to look up (see dns_lookup), and sets CT_MODE if ",NOWAIT" (in any
; case) follows.  A port of "PING" (in any case) sets CT_RPORT to zero (see
; ping_write) and CT_MODE.
;
; Inputs:
;	DS:SI -> descriptor
;	ES = context
;
; Outputs:
;	If carry clear, CT_RIP, CT_RPORT, and CT_MODE set; otherwise,
;	AX = error
;	DS = our data
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, BP, DS
;
; Called by:
;	tcp_open
;
DEFPROC	get_addr
	ASSUME	DS:NOTHING
ga1:	lodsb
	cmp	al,':'			; the colon after the device name?
	je	ga2			; yes
	test	al,al
	jnz	ga1
	jmp	short ga8		; no colon, so no host
ga2:	push	si			; save the host
	mov	di,offset CT_RIP
	call	get_ip
	jc	ga5			; not an address
	cmp	al,':'			; the end of the address?
	jne	ga5			; no
	pop	ax			; (discard the saved host)
	jmp	short ga6
ga5:	pop	si			; DS:SI -> host
	call	dns_lookup		; DS:SI -> the colon after the host
	jc	ga9			; (AX = error, DS = our data)
	mov	ax,word ptr cs:[dns_addr]
	mov	word ptr es:[CT_RIP],ax
	mov	ax,word ptr cs:[dns_addr+2]
	mov	word ptr es:[CT_RIP+2],ax
	lodsb
ga6:	call	get_num			; AX = port
	mov	es:[CT_RPORT],ax	; (zero if there's none)
	mov	di,offset PING_OPT
	jc	ga7			; none, so it must be PING
	test	ax,ax			; port 0?
	jz	ga8			; yes (it's invalid)
	xchg	ah,al
	mov	es:[CT_RPORT],ax
	cmp	byte ptr [si],0		; the end of the descriptor?
	je	ga7b			; yes (and carry is clear)
	mov	di,offset NOWAIT_OPT
ga7:	lodsb				; the rest must match the option
	cmp	al,'a'			; lower case?
	jb	ga7a			; no
	sub	al,'a'-'A'		; convert it to upper case
ga7a:	cmp	al,cs:[di]
	jne	ga8			; (a malformed descriptor)
	inc	di
	test	al,al			; the end of both?
	jnz	ga7			; not yet
	inc	es:[CT_MODE]		; yes, so NOWAIT
ga7b:	mov	ds,cs:[0].DDH_DATA
	ret
ga8:	mov	ax,ERR_NOPATH		; (a malformed descriptor)
	mov	ds,cs:[0].DDH_DATA
	stc
ga9:	ret
ENDPROC	get_addr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_ip
;
; Converts a dotted address (4 numbers from 0 to 255, eg, 10.0.2.2).
;
; Inputs:
;	DS:SI -> address
;	ES:DI -> 4 bytes for it
;
; Outputs:
;	Carry clear if it's an address, AL = the next character, and SI
;	advanced past it; otherwise, carry set
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	get_addr, tcp_init
;
DEFPROC	get_ip
	mov	cx,4			; an address has 4 numbers
gi1:	call	get_num			; AX = next number
	jc	gi9			; none
	test	ah,ah			; more than 255?
	stc
	jnz	gi9			; yes
	stosb
	lodsb
	cmp	al,'.'			; another number?
	loopz	gi1			; yes, if we need one
	neg	cx			; carry set unless we got 4
gi9:	ret
ENDPROC	get_ip

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_num
;
; Converts decimal digits to a number (without checking for overflow).
;
; Inputs:
;	DS:SI -> digits
;
; Outputs:
;	AX = number, carry set if there were no digits
;	SI advanced past the digits
;
; Modifies:
;	AX, BX, DX, SI
;
; Called by:
;	get_addr, get_ip, tcp_init
;
DEFPROC	get_num
	sub	ax,ax
	cwd				; DX = 0 (no digits yet)
gn1:	mov	bl,[si]
	sub	bl,'0'
	cmp	bl,10			; a digit?
	jae	gn9			; no
	inc	si
	inc	dx
	push	dx
	mov	dx,10
	mul	dx
	pop	dx
	mov	bh,0
	add	ax,bx
	jmp	gn1
gn9:	cmp	dx,1			; carry set if no digits
	ret
ENDPROC	get_num

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; dns_lookup
;
; Sends the name server a query for a host name's address (type A, class IN),
; and waits for the answer (see udp_in), resending the query as needed (each
; time, we build it again, since other frames use tx_buf in between).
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
	push	ds
	push	si			; save the host name
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	mov	ax,word ptr [DNS_IP]
	mov	dx,word ptr [DNS_IP+2]
	call	arp_resolve		; set CT_MAC
	jc	dl8a			; (AX = error)
	call	get_ticks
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
dl2:	cmp	di,offset tx_buf + size tx_buf - 5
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
	sub	ax,ax
	stosb				; the name's null label
	inc	ah
	stosw				; type 1 (A), in network order
	stosw				; class 1 (IN)
	mov	ax,[dns_id]
	mov	si,offset tx_buf + 28	; SI -> DNS header
	mov	[si],ax			; ID
	mov	word ptr [si+2],0001h	; a standard query (RD set)
	mov	word ptr [si+4],0100h	; one question
	mov	word ptr [si+6],0	; no answers
	mov	word ptr [si+8],0	; no name server records
	mov	word ptr [si+10],0	; no additional records
	sub	si,8			; SI -> UDP header
	mov	word ptr [si],DNS_LPORT
	mov	word ptr [si+2],DNS_SPORT
	mov	cx,di
	sub	cx,offset tx_buf + 20	; CX = UDP length
	mov	ax,cx
	xchg	ah,al
	mov	[si+4],ax
	mov	word ptr [si+6],0	; (checksum)
	add	cx,20			; CX = IP length
	mov	si,offset DNS_IP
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
	jc	dl7			; timed out (AX = ERR_NOTREADY)
	cmp	[dns_state],DNS_WAIT	; still waiting?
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
; ct_unlink
;
; Removes the context from tcp_list.
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	None
;
; Modifies:
;	BX, CX, DX
;
; Called by:
;	tcp_close, tcp_open
;
DEFPROC	ct_unlink
	ASSUME	DS:CODE
	push	ds
	mov	cx,es
	mov	dx,es:[CT_NEXT]
	mov	bx,offset tcp_list	; DS:BX -> first link
cu1:	cmp	[bx],cx			; does it link to the context?
	je	cu2			; yes
	mov	ds,[bx]
	mov	bx,offset CT_NEXT
	jmp	cu1
cu2:	mov	[bx],dx
	pop	ds
	ret
ENDPROC	ct_unlink

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ct_free
;
; Frees the context (CPU reloads DS and ES, so neither can hold it then).
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	ES = our data
;
; Modifies:
;	CX, DX, ES
;
; Called by:
;	tcp_close, tcp_open
;
DEFPROC	ct_free
	push	ax
	mov	cx,es
	push	ds
	pop	es
	mov	dx,-1			; DX = -1 means CX is a segment
	mov	ah,CPU_FREE
	call	far ptr DDINT_CPU
	pop	ax
	ret
ENDPROC	ct_free

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_lock
;
; Locks the current session, so that no other session's request can use the
; frame buffers or the UART until we're done (or waiting; see tcp_unlock).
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
;	tcp_close, tcp_ioctl, tcp_open, tcp_read, tcp_write, wait_tick
;
DEFPROC	tcp_lock
	push	ax
	DOSUTIL	LOCK
	pop	ax
	ret
ENDPROC	tcp_lock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_unlock
;
; Unlocks the current session (see tcp_lock).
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
;	tcp_close, tcp_ioctl, tcp_open, tcp_read, tcp_write, wait_rx,
;	wait_tick
;
DEFPROC	tcp_unlock
	push	ax
	DOSUTIL	UNLOCK
	pop	ax
	ret
ENDPROC	tcp_unlock

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_rx
;
; Waits (DOSUTIL WAIT) until tcp_int has a frame for poll_rx, unless it
; already has one.  An Ethernet adapter has no interrupt handler, so unless
; it has a frame waiting, we sleep a tick.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	Carry set if the wait was interrupted (eg, CTRLC)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	tcp_ioctl, tcp_read
;
DEFPROC	wait_rx
	ASSUME	DS:CODE
	cmp	[eth_recv]._SEG,0	; an Ethernet adapter?
	je	wx1			; no
	call	eth_poll
	cmp	[rx_ready],0		; is a frame waiting?
	je	wait_tick		; no
	ret				; yes (and carry is clear)
wx1:	call	tcp_unlock
	cli
	cmp	[rx_ready],0		; is a frame waiting?
	jne	wx9			; yes (and carry is clear)
	push	bx
	push	di
	push	es
	mov	dx,ds
	sub	di,di			; DX:DI = our wait ID
	DOSUTIL	WAIT
	pop	es
	pop	di
	pop	bx
wx9:	sti
	jmp	short wt9
ENDPROC	wait_rx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_tick
;
; Sleeps for a tick (55ms).
;
; Inputs:
;	None
;
; Outputs:
;	Carry set if the sleep was interrupted (eg, CTRLC)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	modem_cmd, poll_tick, tcp_ioctl, wait_rx (also via wt9)
;
DEFPROC	wait_tick
	call	tcp_unlock
	push	bx
	push	di
	push	es
	sub	cx,cx
	mov	dx,55			; CX:DX = 55ms
	DOSUTIL	SLEEP
	pop	es
	pop	di
	pop	bx
	DEFLBL	wt9,near
	pushf
	call	tcp_lock
	popf
	ret
ENDPROC	wait_tick

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; poll_tick
;
; Sleeps for a tick, processes any frame, and checks the time limit.
;
; Inputs:
;	DS = our data
;	ES = context (CT_TIME = the tick count when the wait began)
;
; Outputs:
;	Carry set if the wait has run out of time (or was interrupted), with
;	AX = ERR_NOTREADY
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	arp_resolve, dhcp, dns_lookup, tcp_open
;
DEFPROC	poll_tick
	ASSUME	DS:CODE
	call	wait_tick
	jc	pk9
	call	poll_rx
	call	get_ticks
	sub	ax,es:[CT_TIME]
	cmp	ax,TIMEOUT		; carry set if there's time left
	cmc
pk9:	mov	ax,ERR_NOTREADY
	ret
ENDPROC	poll_tick

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; wait_start
;
; Starts a wait (for poll_tick's time limit) and its resend timer (for
; resend_due), with no resends yet.
;
; Inputs:
;	ES = context
;
; Outputs:
;	AX = tick count
;
; Modifies:
;	AX
;
; Called by:
;	arp_resolve, dhcp, dns_lookup, tcp_open
;
DEFPROC	wait_start
	call	get_ticks
	mov	es:[CT_TIME],ax
	mov	es:[CT_SENT],ax
	mov	es:[CT_TRIES],0
	ret
ENDPROC	wait_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; resend_due
;
; Checks whether it's time to resend: RTO ticks after the resend timer
; began, doubled for each resend so far.  If it is, the timer begins again,
; and CT_TRIES counts the resend.
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	Carry set if it's time to resend (and st_resend counts it)
;
; Modifies:
;	AX, CX, DX
;
; Called by:
;	arp_resolve, dhcp, dns_lookup, tcp_open, tcp_write
;
DEFPROC	resend_due
	call	get_ticks
	push	ax
	sub	ax,es:[CT_SENT]		; AX = ticks since the timer began
	mov	cl,es:[CT_TRIES]
	mov	dx,RTO
	shl	dx,cl			; DX = ticks to wait
	cmp	ax,dx
	pop	ax
	cmc				; carry set if it's time
	jnc	rd9
	mov	es:[CT_SENT],ax
	inc	es:[CT_TRIES]		; (carry preserved)
	inc	[st_resend]
rd9:	ret
ENDPROC	resend_due

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; in_flight
;
; Returns the bytes sent but not acknowledged (which is negative if an
; acknowledgment has passed SNDNXT, after go_back).
;
; Inputs:
;	ES = context
;
; Outputs:
;	AX = SNDNXT - SNDUNA (low words), with flags set by it
;
; Modifies:
;	AX
;
; Called by:
;	tcp_in, tcp_write
;
DEFPROC	in_flight
	mov	ax,es:[CT_SNDNXT].LW
	sub	ax,es:[CT_SNDUNA].LW
	ret
ENDPROC	in_flight

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; go_back
;
; Makes the next byte to send the first one not acknowledged (to resend).
;
; Inputs:
;	ES = context
;
; Outputs:
;	CT_SNDNXT = CT_SNDUNA
;
; Modifies:
;	AX
;
; Called by:
;	tcp_in, tcp_open, tcp_write
;
DEFPROC	go_back
	mov	ax,es:[CT_SNDUNA].LW
	mov	es:[CT_SNDNXT].LW,ax
	mov	ax,es:[CT_SNDUNA].HW
	mov	es:[CT_SNDNXT].HW,ax
	ret
ENDPROC	go_back

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; get_ticks
;
; Returns the BIOS tick count's low word (for time-outs and port numbers).
;
; Inputs:
;	None
;
; Outputs:
;	AX = the low word of the BIOS tick count
;
; Modifies:
;	AX
;
; Called by:
;	dns_lookup, poll_tick, resend_due, tcp_in, tcp_init, tcp_write,
;	wait_start
;
DEFPROC	get_ticks
	push	ds
	mov	ax,BIOS
	mov	ds,ax
	ASSUME	DS:BIOS
	mov	ax,[TIMER_LOW]
	pop	ds
	ASSUME	DS:NOTHING
	ret
ENDPROC	get_ticks

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rx_count
;
; Returns the number of bytes waiting in the context's buffer.
;
; Inputs:
;	ES = context
;
; Outputs:
;	AX = number of bytes, ZF set if none
;
; Modifies:
;	AX
;
; Called by:
;	rx_window, tcp_ioctl
;
DEFPROC	rx_count
	mov	ax,es:[CT_TAIL]
	sub	ax,es:[CT_HEAD]
	and	ax,RING_SIZE - 1
	ret
ENDPROC	rx_count

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; rx_window
;
; Returns the room in the context's buffer (the window we advertise).
;
; Inputs:
;	ES = context
;
; Outputs:
;	AX = number of bytes
;
; Modifies:
;	AX
;
; Called by:
;	pull_ring, send_ctl, tcp_in
;
DEFPROC	rx_window
	call	rx_count
	not	ax
	add	ax,RING_SIZE		; AX = RING_SIZE - 1 - count
	ret
ENDPROC	rx_window

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; pull_ring
;
; Moves bytes from the context's buffer to the request's, and if that opens
; a window that was smaller than a segment, tells the other end (with ACK).
;
; Inputs:
;	DS = our data
;	ES = context (CT_PKT -> DDPRW)
;
; Outputs:
;	CX = bytes the request still wants
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	tcp_read
;
DEFPROC	pull_ring
	push	ds
	lds	bx,es:[CT_PKT]
	ASSUME	DS:NOTHING
	mov	di,es:[CT_HEAD]
pr1:	mov	cx,[bx].DDPRW_LENGTH
	jcxz	pr2
	cmp	di,es:[CT_TAIL]		; any more data?
	je	pr2			; no
	mov	al,es:[CT_DATA][di]
	inc	di
	and	di,RING_SIZE - 1
	push	ds
	lds	si,[bx].DDPRW_ADDR
	mov	[si],al
	pop	ds
	inc	[bx].DDPRW_ADDR._OFF
	dec	[bx].DDPRW_LENGTH
	jmp	pr1
pr2:	mov	es:[CT_HEAD],di
	pop	ds
	ASSUME	DS:CODE
	cmp	es:[CT_WIN],TCP_MSS	; was the window small?
	jae	pr9			; no
	call	rx_window
	cmp	ax,TCP_MSS		; is it large enough now?
	jb	pr9			; no
	cmp	es:[CT_STATE],TS_OPEN
	jne	pr9
	push	cx
	mov	al,TCP_ACK
	call	send_ctl
	pop	cx
pr9:	ret
ENDPROC	pull_ring

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; poll_rx
;
; Processes the frame in rx_buf, if any (reading it from an Ethernet adapter
; first), and lets tcp_int receive another.  rx_free drops the frame in
; rx_buf without processing it, and lets tcp_int receive another.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	modem_cmd (via rx_free), poll_tick, tcp_ioctl, tcp_read
;
DEFPROC	poll_rx
	ASSUME	DS:CODE
	call	eth_poll
	cmp	[rx_ready],0		; a frame?
	je	px9			; no
	push	es
	call	ip_in
	pop	es
	DEFLBL	rx_free,near
	cli
	sub	ax,ax
	mov	[rx_len],ax
	mov	[rx_ready],al
	mov	dx,[com_port]
	test	dx,dx			; a UART?
	jz	px8			; no
	inc	dx			; DX -> REG_IER
	mov	al,IER_RBR_AVAIL
	out	dx,al
px8:	sti
px9:	ret
ENDPROC	poll_rx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ip_in
;
; Checks the IP packet in rx_buf (a header without options, addressed to us,
; not a fragment, and checksums that add up), and passes an ICMP, TCP, or
; UDP packet on, counting each packet, and each one dropped, by its reason
; (see NET_STATS).
;
; Inputs:
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI, ES
;
; Called by:
;	poll_rx
;
DEFPROC	ip_in
	ASSUME	DS:CODE
	inc	[st_ip].ST_IN
	mov	bx,offset st_ip + ST_ERR ; BX -> counter, if it's dropped
	mov	si,offset rx_buf
	mov	cx,[rx_len]
	cmp	cx,28			; too short for an IP header and more?
	jb	ii8			; yes
	cmp	byte ptr [si],45h	; IPv4 without options?
	jne	ii8			; no
	mov	ax,[si+2]
	xchg	ah,al			; AX = packet length
	cmp	ax,cx			; does the frame hold all of it?
	ja	ii8			; no
	xchg	cx,ax			; CX = packet length
	mov	bx,offset st_ip_frag
	test	word ptr [si+6],0FF3Fh	; a fragment?
	jnz	ii8			; yes
	mov	bx,offset st_ip_addr
	mov	ax,word ptr [MY_IP]
	mov	dx,word ptr [MY_IP+2]
	mov	di,ax
	or	di,dx			; do we have an address yet?
	jz	ii1			; no, so take any (eg, a DHCP reply)
	cmp	[si+16],ax		; addressed to us?
	jne	ii8			; no
	cmp	[si+18],dx
	je	ii1			; yes
ii8:	inc	word ptr [bx]		; count the reason it's dropped
	ret
ii7:	inc	word ptr [bx].ST_ERR
	ret
ii1:	call	pseudo			; DX = pseudo header sum
	push	dx
	push	cx
	mov	cx,20
	sub	dx,dx
	call	sum16			; SI -> the ICMP, TCP, or UDP packet
	pop	cx
	sub	cx,20			; CX = its length
	inc	dx			; did the header's sum check?
	pop	dx
	mov	bx,offset st_ip + ST_ERR
	jnz	ii8			; no
	mov	al,[rx_buf+9]
	call	st_group		; BX -> the protocol's counters
	jnc	ii2
	mov	bx,offset st_ip_proto
	jmp	short ii8
ii2:	inc	word ptr [bx].ST_IN
	cmp	al,PROTO_ICMP
	jne	ii3
	sub	dx,dx			; (ICMP has no pseudo header)
	jmp	short ii4
;
; A TCP or UDP packet must be at least 20 bytes (enough for a TCP header,
; or a UDP header and the start of a DNS or DHCP message), and a UDP
; checksum of zero means the sender didn't compute one (RFC 768).
;
ii3:	cmp	cx,20			; long enough?
	jb	ii7			; no
	cmp	al,PROTO_UDP
	jne	ii4
	cmp	word ptr [si+6],0	; a UDP packet without a checksum?
	je	ii5			; yes
ii4:	push	si
	push	cx
	call	sum16
	pop	cx
	pop	si
	inc	dx			; did the packet's sum check?
	jnz	ii7			; no
ii5:	mov	al,[rx_buf+9]
	cmp	al,PROTO_ICMP
	je	icmp_in
	cmp	al,PROTO_TCP
	je	ii6
	jmp	udp_in
ii6:	jmp	tcp_in
ENDPROC	ip_in

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; icmp_in
;
; Answers an echo request with an echo reply (the same message, sent back
; to the frame's sender), takes the data of an echo reply for a context
; that sent echo requests (see ping_write), and counts the error messages
; that routers and hosts send us: destination unreachable, time exceeded,
; and the rest (eg, source quench, redirect).  An unreachable message
; whose code is 2 or 3 (the protocol or port is unreachable) about one of
; our connections ends it, as a reset would (eg, so an open fails at once);
; codes 0 and 1 (the network or host is unreachable, which can pass) don't
; (RFC 1122), and code 4 (fragmentation needed) can't be about our packets,
; which allow fragments.
;
; Inputs:
;	DS = our data
;	DS:SI -> ICMP message, CX = its length (at least 8)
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
DEFPROC	icmp_in
	ASSUME	DS:CODE
	mov	ax,[si]			; AL = type, AH = code
	mov	bx,offset st_unreach
	cmp	al,ICMP_UNREACH
	je	ic2
	mov	bx,offset st_timex
	cmp	al,ICMP_TIMEX
	je	ic1
	mov	bx,offset st_icmp_misc
	cmp	al,ICMP_REPLY		; an echo reply?
	je	ic6			; yes
	cmp	al,ICMP_ECHO		; an echo request?
	jne	ic1			; no
	test	ah,ah			; code 0?
	jz	ic4			; yes
ic1:	inc	word ptr [bx]
ic9:	ret
;
; The message holds the IP header (without options, if it's ours) and the
; first 8 bytes (eg, its TCP ports) of the packet that it's about.
;
ic2:	inc	word ptr [bx]
	cmp	ah,2			; protocol or port unreachable?
	jb	ic9			; no
	cmp	ah,3
	ja	ic9			; no
	cmp	cx,8 + 20 + 4		; enough of the packet for its ports?
	jb	ic9			; no
	cmp	byte ptr [si+8+9],PROTO_TCP
	jne	ic9			; not a TCP segment
	mov	ax,[si+8+20]		; AX = its local port
	mov	dx,[si+8+22]		; DX = its remote port
	lea	di,[si+8+16]		; DI -> its remote address
	call	find_ct
	jc	ic9
	mov	es:[CT_STATE],TS_RESET
	ret
;
; An echo reply for one of our contexts for echo requests (see ping_write),
; from its address, goes in its CT_DATA (if it all fits).
;
ic6:	mov	ax,[si+4]		; AX = its identifier
	sub	dx,dx
	mov	di,offset rx_buf + 12	; DI -> its source
	call	find_ct
	jc	ic9
	add	si,8			; DS:SI -> its data
	sub	cx,8			; CX = its length
	call	rx_window		; AX = room
	cmp	cx,ax			; does it all fit?
	ja	ic9			; no
	jmp	put_ring
;
; Change the request into a reply (adjusting its checksum: the type's
; change from 8 to 0 subtracts 8 from the sum of the words as the 8086
; loads them, so the checksum adds 8), and send it back.
;
ic4:	mov	byte ptr [si],ICMP_REPLY
	add	word ptr [si+2],ICMP_ECHO
	adc	word ptr [si+2],0
	mov	bx,cx			; BX = the message's length
	mov	[data_ptr]._OFF,si
	mov	[data_ptr]._SEG,ds
	add	cx,20			; CX = IP length
	push	ds
	pop	es
	mov	si,offset rx_buf + 12	; ES:SI -> destination (the sender)
	mov	al,PROTO_ICMP
	call	ip_hdr
	mov	cx,20			; CX = bytes in tx_buf
	cmp	[eth_send]._SEG,0	; an Ethernet adapter?
	je	ic5			; no
	mov	si,offset rx_hdr + 6	; DS:SI -> the frame's sender
	mov	di,offset tx_mac
	movsw
	movsw
	movsw
	jmp	send_eth
ic5:	jmp	send_frame
ENDPROC	icmp_in

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; find_ct
;
; Finds the context with the given ports and remote address (for an echo
; request context, the "local port" is its identifier, and the remote port
; is zero; see ping_write).
;
; Inputs:
;	AX = local port, DX = remote port (network order)
;	DS:DI -> remote address
;
; Outputs:
;	If carry clear, ES = context; otherwise, there's none
;
; Modifies:
;	BX, ES
;
; Called by:
;	icmp_in, tcp_in
;
DEFPROC	find_ct
	mov	bx,[tcp_list]
fd1:	test	bx,bx			; any more contexts?
	stc
	jz	fd9			; no
	mov	es,bx
	cmp	ax,es:[CT_LPORT]
	jne	fd2
	cmp	dx,es:[CT_RPORT]
	jne	fd2
	push	ax
	mov	ax,[di]
	cmp	ax,word ptr es:[CT_RIP]
	jne	fd1a
	mov	ax,[di+2]
	cmp	ax,word ptr es:[CT_RIP+2]
fd1a:	pop	ax
	je	fd9			; found it (carry clear)
fd2:	mov	bx,es:[CT_NEXT]
	jmp	fd1
fd9:	ret
ENDPROC	find_ct

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; udp_in
;
; The only UDP packets we expect are DHCP replies (see dhcp) and the answer
; to our DNS query (see dns_lookup), from which we take the address from the
; first answer if it's type A.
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
	cmp	[dns_state],DNS_WAIT	; waiting for an answer?
	jne	ui9			; no
	cmp	word ptr [si],DNS_SPORT	; from the name server?
	jne	ui9			; no
	cmp	word ptr [si+2],DNS_LPORT
	jne	ui9
	add	si,8			; SI -> DNS header
	mov	ax,[dns_id]
	cmp	[si],ax			; our query's answer?
	jne	ui9			; no
	mov	[dns_state],DNS_NONE
	test	byte ptr [si+3],0Fh	; an error?
	jnz	ui9			; yes
	cmp	word ptr [si+6],0	; any answers?
	je	ui9			; no
	add	si,12			; SI -> the question
	call	skip_name
	add	si,4			; skip its type and class
	call	skip_name		; SI -> the 1st answer's type
	cmp	word ptr [si],0100h	; type A?
	jne	ui9			; no
	cmp	word ptr [si+8],0400h	; with a 4-byte address?
	jne	ui9			; no
	mov	ax,[si+10]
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
; context, as much as there's room for, which we acknowledge.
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
	mov	es:[CT_STATE],TS_RESET
	inc	[st_tcp_reset]
ti9:	ret
ti9a:	inc	[st_tcp_drop]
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
	call	in_flight		; has SNDUNA passed SNDNXT?
	jns	ti6b			; no
	call	go_back			; yes
ti6b:	mov	dx,[si+4]
	xchg	dh,dl
	mov	ax,[si+6]
	xchg	ah,al			; DX:AX = sequence number
	cmp	es:[CT_STATE],TS_SYNSENT
	jne	ti7
	and	bl,TCP_SYN + TCP_ACK
	cmp	bl,TCP_SYN + TCP_ACK	; the answer to our SYN?
	jne	ti9			; no
	mov	es:[CT_STATE],TS_OPEN
	mov	cx,1			; (SYN counts as a byte)
	jmp	short ti7c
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
ti7f:	mov	ax,es:[CT_RCVNXT].LW
	mov	dx,es:[CT_RCVNXT].HW
ti7c:	add	ax,cx
	adc	dx,0
	mov	es:[CT_RCVNXT].LW,ax
	mov	es:[CT_RCVNXT].HW,dx
	jmp	short ti8
ti7x:	inc	[st_tcp_drop]
ti8:	mov	al,TCP_ACK
	jmp	send_ctl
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
;	icmp_in, tcp_in
;
DEFPROC	put_ring
	mov	di,es:[CT_TAIL]
	jcxz	pt9
pt1:	lodsb
	mov	es:[CT_DATA][di],al
	inc	di
	and	di,RING_SIZE - 1
	loop	pt1
pt9:	mov	es:[CT_TAIL],di
	ret
ENDPROC	put_ring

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
;	send_eth or send_frame), pull_ring, tcp_close, tcp_in, tcp_open,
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
;	dns_lookup, tcp_open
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
	int	21h			; DX = port (plus COMDBG_* bits)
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
	and	dl,NOT 7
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
	mov	al,INT_HW_COM1
	cmp	dh,03h			; port 3xxh?
	je	lu4			; yes
	mov	al,INT_HW_COM2
lu4:	mov	[com_int],al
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
	mov	bx,TIMEOUT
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
; eth_poll
;
; While rx_buf is free and an Ethernet adapter has received a frame: reads
; an IP packet into rx_buf (as much as it holds), or processes an ARP packet
; (see arp_in) and checks for another frame; any other frame is dropped.
;
; Inputs:
;	DS = our data
;
; Outputs:
;	None
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	poll_rx, wait_rx
;
DEFPROC	eth_poll
	ASSUME	DS:CODE
	cmp	[eth_recv]._SEG,0	; an Ethernet adapter?
	je	ep9			; no
ep0:	cmp	[rx_ready],0		; is rx_buf free?
	jne	ep9			; no
	call	[eth_recv]		; CX = frame length
	jc	ep9			; no frame
	push	es
	push	ds
	pop	es
	mov	di,offset rx_hdr
	sub	cx,ETH_HDR		; CX = the packet's length
	jbe	ep8			; (none)
;
; A frame's length can include padding and its CRC, so read only as much as
; rx_buf holds; ip_in drops an IP packet that's longer.
;
	cmp	cx,FRAME_MAX		; more than rx_buf holds?
	jbe	ep1			; no
	mov	cx,FRAME_MAX
ep1:	push	cx
	mov	cx,ETH_HDR
	call	[eth_read]		; DI -> rx_buf
	pop	cx
	mov	ax,word ptr [rx_hdr+12]
	cmp	ax,0008h		; an IP packet (type 0800h)?
	je	ep2			; yes
	cmp	ax,0608h		; an ARP packet (type 0806h)?
	jne	ep8			; no
	cmp	cx,28			; all of it?
	jb	ep8			; no
	mov	cx,28
	call	[eth_read]
	call	[eth_done]		; (before arp_in can send a reply)
	call	arp_in
	jmp	short ep8a
ep2:	mov	[rx_len],cx
	call	[eth_read]
	inc	[rx_ready]
ep8:	call	[eth_done]
ep8a:	pop	es
	jmp	ep0			; (unless rx_buf is now full)
ep9:	ret
ENDPROC	eth_poll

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
tx_buf	db	128 dup (0)		; headers (and DNS queries) to send
rx_hdr	db	ETH_HDR dup (0)		; an Ethernet frame's header
rx_buf	db	FRAME_MAX + 1 dup (0)	; the frame received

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
