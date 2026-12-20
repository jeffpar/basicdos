;
; BASIC-DOS TCP/IP Driver Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by tcp.asm and tcpnet.asm.
;
SLIP_END	equ	0C0h	; ends a frame
SLIP_ESC	equ	0DBh	; escapes the next byte
SLIP_ESC_END	equ	0DCh	; (an escaped SLIP_END)
SLIP_ESC_ESC	equ	0DDh	; (an escaped SLIP_ESC)

FRAME_MAX	equ	576	; largest IP packet we send or receive
TCP_MSS		equ	FRAME_MAX - 40	; largest TCP data we send or receive
RING_SIZE	equ	1024	; receive buffer size (a power of 2)
RAW_RING	equ	2048	; a raw context's (it must hold a whole frame)
TIMEOUT		equ	91	; ticks (5 seconds) to wait for an answer
POLL_TICKS	equ	2	; ticks to poll before sleeping (see wait_more)
STALL_TICKS	equ	546	; ticks (30 seconds) without progress (ditto)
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
TS_LISTEN	equ	4	; waiting for the other end's SYN (no host)
TS_SYNRCVD	equ	5	; SYN+ACK sent (waiting for ACK)

DNS_WAIT	equ	1	; waiting for a DNS answer (see dns_state)
DNS_NONE	equ	2	; the name wasn't found
DNS_FOUND	equ	3	; the name's address is in dns_addr
DNS_LPORT	equ	1D04h	; our DNS port (1053, as a network-order word)
DNS_SPORT	equ	3500h	; the name server's port (53, network order)
NB_PORT		equ	8900h	; the NetBIOS name port (137, network order)
NB_SPORT	equ	8B00h	; the NetBIOS session port (139, network order)
NB_NAME		equ	33	; an encoded name: its length (32), and letters
NB_CMP		equ	31	; what we compare (all but its type's letters)
NB_QLEN		equ	8 + 12 + NB_NAME + 1 + 4 ; a name query's UDP length
NB_ALEN		equ	NB_QLEN + 12	; and its answer's (see nb_query)

DH_DISCOVER	equ	1	; DHCP messages (and dh_type values)
DH_OFFER	equ	2
DH_REQUEST	equ	3
DH_ACK		equ	5
DH_NAK		equ	6
DH_CPORT	equ	4400h	; the DHCP client's port (68, network order)
DH_SPORT	equ	4300h	; the DHCP server's port (67, network order)
TX_LEN		equ	128	; bytes in tx_buf (see tcpnet.asm)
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
CT_TIME		dw	?	; 1Ah: ticks when a wait (re)started
CT_PKT		dd	?	; 1Ch: the current request's packet
CT_MODE		dw	?	; 20h: NOWAIT (see tcp_ioctl; -1 if listening)
CT_SNDUNA	dd	?	; 22h: first sequence number not acknowledged
CT_SNDMAX	dw	?	; 26h: low word of the highest one sent, plus 1
CT_SNDWND	dw	?	; 28h: the other end's window
CT_WBASE	dw	?	; 2Ah: low word of the write's first one
CT_SENT		dw	?	; 2Ch: tick count when the resend timer began
CT_TRIES	db	?	; 2Eh: resends so far (see resend_due)
CT_MAC		db	6 dup (?); 2Fh: the next hop's Ethernet address
CT_ERR		dw	?	; 35h: the last write's status (see tcp_ioctl)
CT_MASK		dw	?	; 37h: CT_DATA's size - 1 (see tcp_open)
CT_DATA		db	RING_SIZE dup (?); 39h: received data
CONTEXT		ends
SIG_CT		equ	'T'

STATS		struc
ST_IN		dw	?	; received
ST_OUT		dw	?	; sent
ST_ERR		dw	?	; dropped (bad checksum or length)
STATS		ends
