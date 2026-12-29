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
; A descriptor without a host (eg, "TCP::445") waits for another host to
; connect to that port of ours, however long that takes, so a server opens
; one for each connection.  With NOWAIT (eg, "TCP::445,NOWAIT"), neither the
; open nor IOCTL_INSTATUS waits at all, so that a program can serve several
; connections (sleeping between checks of them); until a host connects, zero
; bytes are waiting, and a write fails.
;
; The first open of TCP: loads the driver (BD\SYS\TCP.SYS on the system
; drive; see dev_auto in devload.asm), or a DEVICE= line can, with a port
; descriptor (eg, "DEVICE=BD\SYS\TCP.SYS COM1:9600,N,8,1"); by default, it's
; COM2 at 115200 baud.  While any connection is open, the driver takes over
; the port, like the debugger (see link_up), and sends and receives IP
; packets as SLIP frames (RFC 1055); when the last one closes, it gives the
; port back (see link_idle), so other programs can use it in between.  If a
; Hayes-compatible modem answers on the port, the driver dials the gateway
; (MODEM_DIAL) first, and hangs up when it gives the port back.  A descriptor
; ending with ",COMn" (eg, "TCP:basicdos.com:80,COM1") uses that port instead,
; if the open is what brings the link up (see set_com).  The other end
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
; "TCP::RAW" (also with ",NOWAIT") is a raw context, which needs an Ethernet
; adapter (but no address): a read gets the frames that the adapter receives,
; each as a word (its length, which can include padding and its CRC) followed
; by that many bytes, beginning with the frame's Ethernet header, and one
; more byte if the length is odd; frames that arrive when its buffer has no
; room for them aren't kept.  Each write sends its bytes as one frame.  There
; can be
; only one raw context at a time, and it gets frames for other addresses only
; if the adapter's driver was loaded with /P (see raw_in).
;
; This file has the requests, an adapter's frames (see eth_poll), and IP and
; ICMP input, and tcpnet.asm has the rest (from DNS lookups on; see
; dns_lookup).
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

	EXTNEAR	<arp_in,arp_resolve,dns_lookup,ip_hdr,link_idle,link_up,pseudo>
	EXTNEAR	<put_ring,send_ctl,send_eth,send_frame,send_syn,send_tcp,sum16>
	EXTNEAR	<set_com,tcp_in,udp_in>
	EXTBYTE	<COM_DESC,COM_OPT,my_mac,rx_buf,rx_hdr,tx_buf,tx_mac>
	extrn	tcp_init:far

;
; A character driver named "TCP" whose name needs a colon.
;
TCP	DDH	<-1,-1,DDATTR_COLON+DDATTR_CHAR,offset tcp_init,0,2020202020504354h>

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
	DEFWORD	raw_ct,0		; the raw context, if any (see raw_in)
	DEFWORD	next_port,0		; next local port (host order)
	DEFWORD	ip_id,0			; last IP identification
	DEFWORD	rx_len,0		; bytes in rx_buf
	DEFBYTE	rx_esc,0		; nonzero after SLIP_ESC
	DEFBYTE	rx_ready,0		; nonzero when rx_buf holds a frame
	DEFBYTE	dns_state,0		; DNS_* (zero if no lookup is active)
	DEFWORD	dns_id,0		; the lookup's DNS ID
	DEFWORD	dns_port,0		; and port (DNS_SPORT or NB_PORT)
	DEFLONG	dns_addr,0		; the server's address, and then the
					; address found (network order)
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
nb_host		db	NB_NAME + 1 dup (0) ; our encoded NetBIOS name, if any
RAW_OPT		db	"RAW"		; a raw context (and NOWAIT_OPT)
NOWAIT_OPT	db	",NOWAIT",0	; a descriptor option (see get_addr)
PING_OPT	db	"PING",0	; the echo request port (see get_addr)
;
; Counters (16-bit, wrapping) for statistics (see tcp_stat): ICMP, UDP, and
; TCP each have a STATS (messages received, sent, and dropped for a bad
; checksum or length), and IP's counts packets received, sent, and dropped
; for a bad header (eg, its checksum), and the rest count packets dropped
; for other reasons, and other events.
;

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

;
; The data above that tcpnet.asm uses.
;
	public	ARP_HDR,BCAST,DNS_IP,GW_IP,MY_IP,NET_MASK,arp_ip,arp_mac,arp_ok
	public	nb_host,st_arp_in,st_arp_out,st_ip,st_tcp_drop,st_tcp_reset

	ASSUME	CS:CODE, DS:NOTHING, ES:NOTHING, SS:NOTHING

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; tcp_req
;
; Handles every request after DDC_INIT (see tcp_init): OPEN, CLOSE, READ,
; WRITE, and IOCTLIN (see tcp_ioctl); any other is DDERR_UNKCMD.  Every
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
; and waits for the SYN+ACK that completes the connection.  Without a host,
; it waits for another host's connection instead (unless NOWAIT).  "TCP:"
; alone makes no connection: its handle can only get statistics (see
; tcp_stat).  "TCP::RAW" makes a raw context (see raw_in), which has a larger
; buffer (CT_MASK is RAW_RING - 1 only for a raw context) and needs only an
; adapter; a second one is ERR_ACCDENIED.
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
	mov	ah,[si]			; (if AL isn't the end)
to_0a:	pop	ds
	ASSUME	DS:CODE
	test	al,al			; anything after it?
	jnz	to_1			; yes
	cbw
	mov	es:[bx].DDP_CONTEXT,ax	; (zero)
	mov	es:[bx].DDP_STATUS,DDSTAT_DONE
	ret
;
; No host and no port (ie, a second colon and then a letter, which get_addr
; checks) is a raw context, whose buffer is RAW_RING bytes.
;
to_1:	mov	di,size CONTEXT
	mov	cx,RING_SIZE - 1	; CX = CT_MASK
	cmp	al,':'			; a second colon?
	jne	to_1a			; no
	cmp	ah,'A'			; and then a letter?
	jb	to_1a			; no
	mov	di,size CONTEXT + RAW_RING - RING_SIZE
	mov	cx,RAW_RING - 1
to_1a:	push	es
	push	bx
	push	cx
	sub	si,si			; SI:DI = length
	mov	bx,MCBOWNER_SYSTEM
	mov	ax,CPU_ALLOC SHL 8	; AL = 0 (a GDT data selector)
	call	far ptr DDINT_CPU	; AX = context
	pop	cx
	jnc	to0
	mov	ax,ERR_NOMEMORY
	jmp	to8
to0:	mov	es,ax
	DBGINIT	STRUCT,es:[0],CT
	mov	es:[CT_MASK],cx
	sub	ax,ax
	mov	es:[CT_STATE],al	; TS_SYNSENT
	mov	es:[CT_HEAD],ax
	mov	es:[CT_TAIL],ax
	mov	es:[CT_MODE],ax
	mov	es:[CT_ERR],ax
	call	tcp_lock
;
; Process any frames that an Ethernet adapter received while no program was
; using it, since they may have filled its buffer.
;
	call	poll_rx
	cmp	es:[CT_MASK],RAW_RING - 1 ; a raw context?
	je	to0c			; yes (it needs no link or address)
	pop	si
	pop	ds
	ASSUME	DS:NOTHING
	push	ds
	push	si
	lds	si,[si].DDP_PTR		; DS:SI -> descriptor
	call	set_com			; choose the port
	ASSUME	DS:CODE
	call	link_up			; make sure the port is ours
	jc	to0a			; (AX = error)
to0c:	pop	bx
	pop	ds
	ASSUME	DS:NOTHING
	push	ds
	push	bx
	lds	si,[bx].DDP_PTR		; DS:SI -> descriptor
	call	get_addr		; set CT_RIP and CT_RPORT
	jc	to0a			; (AX = error)
	ASSUME	DS:CODE
	cmp	es:[CT_STATE],TS_LISTEN	; no host?
	je	to9			; yes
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
	call	ct_link
	cmp	es:[CT_RPORT],0		; for echo requests (see ping_write)?
	jne	to1			; no
to0d:	mov	es:[CT_STATE],TS_OPEN
	mov	es:[CT_WIN],RING_SIZE	; (so pull_ring never sends an ACK)
	jmp	short to3
to1:	mov	ah,TCP_SYN
	call	send_syn
to2:	call	poll_tick
	jc	to6			; timed out (AX = ERR_NOTREADY)
	cmp	es:[CT_STATE],TS_SYNSENT ; still waiting?
	jne	to3			; no
	call	resend_due		; time to resend SYN?
	jc	to1			; yes
	jmp	to2
;
; Without a host, listen at the port: tcp_in completes the connection (and
; sets the rest of the context).
;
to9:	sub	ax,ax
	xchg	ax,es:[CT_RPORT]
	mov	es:[CT_LPORT],ax
	cmp	es:[CT_MASK],RAW_RING - 1 ; a raw context?
	je	to9r			; yes
	cmp	ax,1			; port 0 (PING)?
	mov	ax,ERR_NOPATH
	jb	to0a			; yes
	call	ct_link
	neg	es:[CT_MODE]		; NOWAIT?
	jc	to3			; yes
to9a:	call	poll_rx
	cmp	es:[CT_STATE],TS_LISTEN	; connected?
	jb	to3			; yes
	call	wait_rx
	jnc	to9a
	mov	ax,ERR_NOTREADY		; (interrupted)
	jmp	short to6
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
;
; A raw context is open at once, with no ports (so no packet is for it), if
; there's an adapter and no other raw context.
;
to9r:	mov	ax,ERR_NOPATH
	cmp	[eth_recv]._SEG,0	; an Ethernet adapter?
	je	to7			; no
	mov	ax,ERR_ACCDENIED
	cmp	[raw_ct],0		; is there a raw context already?
	jne	to7			; yes
	mov	[raw_ct],es
	call	ct_link
	jmp	to0d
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
tc1:	mov	ax,es
	cmp	ax,[raw_ct]		; the raw context?
	jne	tc2			; no
	mov	[raw_ct],0
tc2:	call	ct_unlink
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
; NOWAIT (see get_addr), it waits only a tick for one (or not at all, if the
; other end made the connection), so zero means none, and the end of the data
; is a read fault instead.  A connection that the other end began, but didn't
; complete within TIMEOUT, is forgotten, so that another can begin.
;
; IOCTL_INSCAN returns the number of bytes (at most CH) through the first one
; waiting that's CL or less, or if there isn't one, one more than are waiting
; (but it doesn't wait for any), so that BASIC's INPUT # and LINE INPUT # can
; read that many without reading past the end of an item.
;
; IOCTL_OUTSTATUS fails with the last write's error, if any (and clears it),
; as a printer's does, for a program that ignores write errors (eg, PRINT #;
; see chkOut in libc.asm).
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
	mov	al,[bx].DDP_CODE
	mov	cx,[bx].DDPRW_LENGTH	; (for IOCTL_INSCAN)
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	cmp	al,IOCTL_INSCAN
	je	tl5
	cmp	al,IOCTL_INSTATUS
	je	tl0
	cmp	al,IOCTL_OUTSTATUS
	jne	tcp_none
	sub	dx,dx
	xchg	dx,es:[CT_ERR]		; DX = the last write's status
	or	dh,DDSTAT_DONE SHR 8
	ret
tl5:	call	tcp_lock
	mov	ax,1			; AX = # bytes
	mov	di,es:[CT_HEAD]
tl6:	cmp	di,es:[CT_TAIL]
	je	tl2			; there are no more
	mov	dl,es:[CT_DATA][di]
	inc	di
	and	di,es:[CT_MASK]
	cmp	dl,cl			; could it end an item?
	jbe	tl2			; yes
	cmp	al,ch			; is that enough?
	je	tl2			; yes
	inc	ax
	jmp	tl6
tl0:	call	tcp_lock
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
tl3:	mov	dl,es:[CT_STATE]
	cmp	dl,TS_OPEN		; could more arrive?
	je	tl3a			; yes
	cmp	dl,TS_LISTEN		; or is there no connection yet?
	jb	tl4			; no, so it's the end
	je	tl2			; yes
	call	get_ticks
	sub	ax,es:[CT_TIME]
	cmp	ax,TIMEOUT		; has it had time to complete?
	mov	ax,0
	jb	tl2			; no
	mov	es:[CT_STATE],TS_LISTEN
	mov	es:[CT_RPORT],ax
	jmp	tl2
tl3a:	cmp	es:[CT_MODE],ax		; did the other end connect?
	jl	tl2			; yes, so don't wait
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
	call	wait_start		; (for wait_more)
tr1:	call	poll_rx
	call	pull_ring		; CX = bytes still wanted
	jcxz	tr8			; none
	cmp	es:[CT_STATE],TS_OPEN	; could more arrive?
	jne	tr8			; no
	call	wait_more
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
; A write to a raw context sends its bytes as one Ethernet frame (so they
; begin with the frame's header), unless they're too few or too many for
; one, which is a write fault.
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
	mov	dx,DDSTAT_DONE + DDSTAT_ERROR + DDERR_WRFAULT
	cmp	es:[CT_STATE],TS_OPEN
	jne	tw9
	cmp	es:[CT_RPORT],0		; a connection?
	jne	tw0			; yes
	cmp	es:[CT_MASK],RAW_RING - 1 ; a raw context?
	je	tw0a			; yes
	jmp	ping_write		; no, so it's for echo requests
tw0a:	lds	bx,es:[CT_PKT]
	ASSUME	DS:NOTHING
	mov	cx,[bx].DDPRW_LENGTH
	cmp	cx,ETH_HDR		; at least a header?
	jb	tw9			; no
	cmp	cx,ETH_MAX		; and no more than a frame?
	ja	tw9			; no
	call	tcp_lock
	mov	[bx].DDPRW_LENGTH,0	; (no bytes not written)
	lds	si,[bx].DDPRW_ADDR	; DS:SI -> frame
	sub	bx,bx			; (no second part)
	call	cs:[eth_send]
	mov	ds,cs:[0].DDH_DATA
	ASSUME	DS:CODE
	call	tcp_unlock
	mov	dx,DDSTAT_DONE
	jmp	short tw9
tw0:	call	tcp_lock
	mov	ax,es:[CT_SNDNXT].LW
	mov	es:[CT_WBASE],ax
	call	wait_start		; (for resend_due and wait_more)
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
tw9:	mov	es:[CT_ERR],dx		; (see tcp_ioctl)
	ret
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
;
; The other end usually acknowledges our data long before a sleep would end,
; so with an adapter, we poll until there's been no progress for POLL_TICKS.
;
tw5:	cmp	[eth_recv]._SEG,0	; an Ethernet adapter?
	je	tw5a			; no
	call	get_ticks
	sub	ax,es:[CT_TIME]
	cmp	ax,POLL_TICKS		; should we keep polling?
	jb	tw5b			; yes
tw5a:	call	wait_more
	jc	tw5c			; (interrupted)
tw5b:	jmp	tw1
tw5c:	jmp	tw7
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
; case) follows, unless ",COMn" does (see set_com).  A port of "PING" (in
; any case) sets CT_RPORT to zero (see
; ping_write) and CT_MODE.  A raw context's descriptor (see tcp_open) must
; be "RAW" instead, with or without ",NOWAIT".  If there's no host, CT_STATE
; is TS_LISTEN, and
; CT_RPORT is the port to listen at (see tcp_open); an encoded NetBIOS name
; there (one that begins with a space; see dns_lookup) is our own, which we
; save in nb_host (see nb_query).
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
ga1a:	jmp	ga8			; no colon, so no host
ga2:	cmp	byte ptr [si],':'	; no host?
	jne	ga3			; no
	inc	si
	mov	es:[CT_STATE],TS_LISTEN
	cmp	byte ptr [si],' '	; a NetBIOS name?
	jne	ga6			; no
	push	es
	mov	es,cs:[0].DDH_DATA
	mov	di,offset nb_host
	mov	cx,NB_NAME + 1
ga2a:	lodsb
	stosb
	cmp	al,' '			; the end of the descriptor?
	jb	ga2b			; yes (and ZF is clear)
	cmp	al,':'			; the end of the name?
	loopne	ga2a			; not yet
ga2b:	pop	es
	je	ga6
	jmp	ga1a			; (it has no end, or it's too long)
ga3:	push	si			; save the host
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
	jnc	ga6a
	cmp	es:[CT_MASK],RAW_RING - 1 ; a raw context?
	jne	ga7			; no, so it must be PING
	mov	di,offset RAW_OPT	; yes, so RAW (and perhaps NOWAIT)
	jmp	short ga7
ga6a:	test	ax,ax			; port 0?
	jz	ga8			; yes (it's invalid)
	xchg	ah,al
	mov	es:[CT_RPORT],ax
	cmp	byte ptr [si],0		; the end of the descriptor?
	je	ga7b			; yes (and carry is clear)
	mov	di,offset NOWAIT_OPT
	mov	al,[si+1]
	and	al,NOT 20h
	cmp	al,'C'			; a port (eg, ",COM1")?
	jne	ga7			; no
	mov	di,offset COM_OPT	; yes (the one that set_com chose)
ga7:	lodsb				; the rest must match the option
	cmp	al,'a'			; lower case?
	jb	ga7a			; no
	sub	al,'a'-'A'		; convert it to upper case
ga7a:	cmp	al,cs:[di]
	jne	ga7c
	inc	di
	test	al,al			; the end of both?
	jnz	ga7			; not yet
	inc	es:[CT_MODE]		; yes, so NOWAIT
ga7b:	mov	ds,cs:[0].DDH_DATA
	ret
;
; The descriptor may end where NOWAIT_OPT begins (ie, after RAW_OPT), or
; after the port's name in COM_DESC (ie, after COM_OPT).
;
ga7c:	test	al,al			; the end of the descriptor?
	jnz	ga8			; no
	cmp	di,offset COM_DESC + 4	; a port? (carry clear if so)
	je	ga7b			; yes
	cmp	di,offset NOWAIT_OPT	; "RAW" alone? (carry clear if so)
	je	ga7b			; yes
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
; ct_link
;
; Adds the context to tcp_list.
;
; Inputs:
;	DS = our data
;	ES = context
;
; Outputs:
;	None
;
; Modifies:
;	AX
;
; Called by:
;	tcp_open
;
DEFPROC	ct_link
	ASSUME	DS:CODE
	mov	ax,es
	xchg	ax,[tcp_list]
	mov	es:[CT_NEXT],ax
	ret
ENDPROC	ct_link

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
; wait_more
;
; Waits for a frame (see wait_rx) during a READ or WRITE.  For a request from
; SMB.SYS (see DDPU_FINISH), which has the session locked, so that no other
; session can run, we poll for up to POLL_TICKS before each sleep, since a
; server usually answers long before a sleep would end.  A CTRLC ends every
; sleep, but not the request, unless TIMEOUT has passed without any progress
; (see CT_TIME in tcp_in); without a CTRLC, STALL_TICKS ends it.
;
; The limits are signed comparisons because the tick count starts over at
; midnight, which can make the time since CT_TIME negative.
;
; On a serial link, we wait until there's a frame, since a write resends only
; when other frames arrive.
;
; Inputs:
;	DS = our data
;	ES = context (CT_TIME = the tick count when it began or progressed)
;
; Outputs:
;	Carry set if the request was interrupted (or ran out of time)
;
; Modifies:
;	AX, BX, CX, DX, SI, DI
;
; Called by:
;	tcp_read, tcp_write
;
DEFPROC	wait_more
	ASSUME	DS:CODE
	push	ds
	lds	bx,es:[CT_PKT]
	ASSUME	DS:NOTHING
	cmp	[bx].DDP_UNIT,DDPU_FINISH ; a request from SMB.SYS?
	pop	ds
	ASSUME	DS:CODE
	jne	wait_rx			; no
wm1:	call	get_ticks
	xchg	bx,ax			; BX = when we began to poll
wm2:	push	bx
	call	eth_poll
	pop	bx
	cmp	[rx_ready],0		; is a frame waiting?
	jne	wm9			; yes (and carry is clear)
	call	get_ticks
	sub	ax,bx
	cmp	ax,POLL_TICKS		; should we keep polling?
	jb	wm2			; yes
	call	wait_tick
	mov	bx,TIMEOUT
	jc	wm3			; (interrupted)
	mov	bx,STALL_TICKS
wm3:	call	get_ticks
	sub	ax,es:[CT_TIME]
	cmp	ax,bx			; is there time left?
	stc
	jge	wm9			; no
	cmp	[eth_recv]._SEG,0	; an Ethernet adapter?
	je	wm1			; no
wm9:	ret				; (and carry is clear)
ENDPROC	wait_more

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
;	tcp_ioctl, tcp_open, wait_more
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
; Sleeps until the next tick (a sleep of 55ms would end at the one after it;
; see IOCTL_WAIT in clkdev.asm).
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
	mov	dx,cx			; CX:DX = 0ms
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
; Sleeps for a tick, processes any frames, and checks the time limit.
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
;	arp_resolve, dhcp, dns_lookup, tcp_in, tcp_open, tcp_read,
;	tcp_write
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
;	send_syn, tcp_in, tcp_write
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
;	dns_lookup, poll_tick, resend_due, tcp_in, tcp_init, tcp_ioctl,
;	tcp_write, wait_more, wait_start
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
	and	ax,es:[CT_MASK]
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
;	pull_ring, raw_in, send_ctl, tcp_in
;
DEFPROC	rx_window
	call	rx_count
	sub	ax,es:[CT_MASK]
	neg	ax			; AX = CT_MASK - count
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
	and	di,es:[CT_MASK]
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
; Processes the frame in rx_buf, if any, and lets tcp_int receive another, or
; processes every frame that an Ethernet adapter has received, since the one
; that we're waiting for may follow many others (eg, other hosts' broadcasts).
; rx_free drops the frame in rx_buf without processing it, and lets tcp_int
; receive another.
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
;	modem_cmd (via rx_free), poll_tick, tcp_ioctl, tcp_open, tcp_read,
;	tcp_write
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
	sti
px9:	ret
px8:	sti
	jmp	poll_rx			; (an adapter may have another frame)
ENDPROC	poll_rx

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; eth_poll
;
; While rx_buf is free and an Ethernet adapter has received a frame: reads
; an IP packet into rx_buf (as much as it holds), or processes an ARP packet
; (see arp_in) and checks for another frame; any other frame is dropped.  If
; there's a raw context, it gets every frame first (see raw_in), which reads
; the packet into rx_buf.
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
	jne	ep0			; yes
ep9:	ret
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
	mov	dx,cx			; DX = all of it (see raw_in)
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
	sub	bx,bx			; BX = zero until the packet is read
	cmp	[raw_ct],bx		; a raw context?
	je	ep1a			; no
	call	[eth_read]
	inc	bx
	call	raw_in
;
; An adapter whose driver was loaded with /P also receives other hosts'
; frames, which are only for a raw context: the rest is for frames sent to
; our address, or to every host (or a group; ie, the address's first bit).
;
ep1a:	test	byte ptr [rx_hdr],1	; to every host (or a group)?
	jnz	ep1b			; yes
	mov	si,offset rx_hdr
	mov	di,offset my_mac
	push	cx
	mov	cx,3
	repe	cmpsw			; to our address?
	pop	cx
	je	ep1b			; yes
ep8:	call	[eth_done]
ep8a:	pop	es
	jmp	ep0			; (unless rx_buf is now full)
ep1b:	mov	di,offset rx_buf
	mov	ax,word ptr [rx_hdr+12]
	cmp	ax,0008h		; an IP packet (type 0800h)?
	je	ep2			; yes
	cmp	ax,0608h		; an ARP packet (type 0806h)?
	jne	ep8			; no
	cmp	cx,28			; all of it?
	jb	ep8			; no
	test	bx,bx			; already read?
	jnz	ep1c			; yes
	mov	cx,28
	call	[eth_read]
ep1c:	call	[eth_done]		; (before arp_in can send a reply)
	call	arp_in
	jmp	short ep8a
ep2:	mov	[rx_len],cx
	test	bx,bx			; already read?
	jnz	ep2a			; yes
	call	[eth_read]
ep2a:	inc	[rx_ready]
	jmp	ep8
ENDPROC	eth_poll

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; raw_in
;
; Adds a frame to the raw context's buffer, if there's room for all of it:
; a word (its length), its header and the bytes in rx_buf, and the rest,
; which the adapter still has (only if rx_buf is full, so its count is even,
; as ETHX_READ requires of every read but a frame's last).  A frame with an
; odd length is followed by a byte that isn't the frame's, so that every
; frame begins at an even offset, and so the first of the two reads when the
; rest wraps is even, too.
;
; Inputs:
;	DS = our data
;	rx_hdr = the frame's header
;	rx_buf = the first CX bytes of the DX bytes after it
;
; Outputs:
;	None
;
; Modifies:
;	AX, SI, DI
;
; Called by:
;	eth_poll
;
DEFPROC	raw_in
	ASSUME	DS:CODE
	push	bx
	push	cx
	push	dx
	push	es
	mov	es,[raw_ct]
	mov	si,dx
	add	si,ETH_HDR		; SI = the frame's length
	lea	bx,[si+1]
	and	bl,0FEh			; BX = its length in the buffer (even)
	call	rx_window		; AX = room
	sub	ax,2			; (less the word's)
	jb	ri9
	cmp	ax,bx			; room for the frame?
	jb	ri9			; no, so it isn't kept
	mov	di,es:[CT_TAIL]
	mov	word ptr es:[CT_DATA][di],si
	inc	di
	inc	di
	and	di,RAW_RING - 1
	mov	es:[CT_TAIL],di
	add	bx,di			; BX = where the next frame begins
	sub	dx,cx			; DX = bytes that the adapter still has
	mov	si,offset rx_hdr
	add	cx,ETH_HDR
	call	put_ring		; DI = CT_TAIL
	mov	cx,dx
	jcxz	ri8			; none
	mov	ax,RAW_RING
	sub	ax,di			; AX = bytes to the end of the buffer
	cmp	ax,cx			; enough?
	jae	ri7			; yes
	xchg	ax,cx			; CX = the first read's bytes
	sub	ax,cx			; AX = the second's
	add	di,offset CT_DATA
	call	[eth_read]
	xchg	cx,ax
	sub	di,di
ri7:	add	di,offset CT_DATA
	call	[eth_read]
ri8:	and	bx,RAW_RING - 1
	mov	es:[CT_TAIL],bx
ri9:	pop	es
	pop	dx
	pop	cx
	pop	bx
	ret
ENDPROC	raw_in

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;
; ip_in
;
; Checks the IP packet in rx_buf (a header without options, addressed to us,
; or for UDP, to every host on our network, not a fragment, and checksums
; that add up), and passes an ICMP, TCP, or UDP packet on, counting each
; packet, and each one dropped, by its reason (see NET_STATS).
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
	jne	ii0			; no
	cmp	[si+18],dx
	je	ii1			; yes
ii0:	cmp	byte ptr [si+9],PROTO_UDP
	jne	ii8
	mov	ax,word ptr [NET_MASK]
	or	ax,[si+16]
	mov	dx,word ptr [NET_MASK+2]
	or	dx,[si+18]
	and	ax,dx
	inc	ax			; a broadcast (every host bit set)?
	jz	ii1			; yes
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
;	ip_in, nb_query (via send_back)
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
; loads them, so the checksum adds 8), and send it back.  (send_back: AL =
; protocol, DS:SI -> a message in rx_buf to send to the sender of the packet
; there, and CX = its length.)
;
ic4:	mov	byte ptr [si],ICMP_REPLY
	add	word ptr [si+2],ICMP_ECHO
	adc	word ptr [si+2],0
	mov	al,PROTO_ICMP
	DEFLBL	send_back,near
	mov	bx,cx			; BX = the message's length
	mov	[data_ptr]._OFF,si
	mov	[data_ptr]._SEG,ds
	add	cx,20			; CX = IP length
	push	ds
	pop	es
	mov	si,offset rx_buf + 12	; ES:SI -> destination (the sender)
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

CODE	ends

	end
