;
; BASIC-DOS NE2000 (DP8390) Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; A Novell NE2000 is a DP8390 network interface controller (NIC) with 16K
; of buffer memory (NIC addresses 4000h-7FFFh, in 256-byte pages 40h-7Fh)
; and a PROM holding the card's Ethernet address (each byte doubled, at NIC
; addresses 00h-0Bh).  The PC reads and writes both through the "remote DMA"
; data port (NE_DATA): it sets the address (RSAR) and count (RBCR), starts
; a remote read or write (CR), and then reads or writes the data port once
; per word (with DCR_WTS, in a 16-bit slot) or byte (without it, which an
; NE2000 in an 8-bit slot needs).  The NIC stores each frame it
; receives in its receive ring (PSTART-PSTOP), after a 4-byte header (status,
; next page, and the total length, header included), and CURR is the next
; page it will store into; BNRY trails the last page that the PC has read.
;
NE_PORT		equ	300h	; the usual base port (a multiple of 20h)

NE_CR		equ	00h	; Command Register (every page)
CR_STP		equ	01h	; stop
CR_STA		equ	02h	; start
CR_TXP		equ	04h	; transmit (until done)
CR_RREAD	equ	08h	; remote read
CR_RWRITE	equ	10h	; remote write
CR_NODMA	equ	20h	; abort (or complete) remote DMA
CR_PAGE1	equ	40h	; select register page 1

NE_PSTART	equ	01h	; (page 0) receive ring's first page
NE_PSTOP	equ	02h	; (page 0) receive ring's end page
NE_BNRY		equ	03h	; (page 0) boundary (last page read)
NE_TPSR		equ	04h	; (page 0, write) transmit page start
NE_TSR		equ	04h	; (page 0, read) transmit status
TSR_PTX		equ	01h	; the frame was sent
NE_TBCR		equ	05h	; (page 0, write) transmit byte count (word)
NE_NCR		equ	05h	; (page 0, read) collisions while sending it
NE_ISR		equ	07h	; (page 0) interrupt status (write 1s to clear)
ISR_OVW		equ	10h	; receive ring overflow (receiving stopped)
ISR_CNT		equ	20h	; a tally counter is half full (see NE_CNTR0)
ISR_RDC		equ	40h	; remote DMA complete
ISR_RST		equ	80h	; reset (or stopped) state
NE_RSAR		equ	08h	; (page 0, write) remote start address (word)
NE_RBCR		equ	0Ah	; (page 0, write) remote byte count (word)
NE_RCR		equ	0Ch	; (page 0, write) receive configuration
RCR_AB		equ	04h	; accept broadcast frames
RCR_AM		equ	08h	; accept group frames (that NE_MAR selects)
RCR_PRO		equ	10h	; accept frames for every address
NE_TCR		equ	0Dh	; (page 0, write) transmit configuration
NE_CNTR0	equ	0Dh	; (page 0, read) 3 tally counters (see nic_tally)
TCR_LOOP	equ	02h	; internal loopback
NE_DCR		equ	0Eh	; (page 0, write) data configuration
DCR_WTS		equ	01h	; word transfers (in a 16-bit slot)
DCR_LS		equ	08h	; normal operation (no loopback)
DCR_FT1		equ	40h	; FIFO threshold (8 bytes)
NE_IMR		equ	0Fh	; (page 0, write) interrupt mask

NE_PAR		equ	01h	; (page 1) our address (01h-06h)
NE_CURR		equ	07h	; (page 1) current page (next one to store)
NE_MAR		equ	08h	; (page 1) group address filter (08h-0Fh)

NE_DATA		equ	10h	; data port (10h-17h)
NE_RESET	equ	1Fh	; reset port (18h-1Fh: reading it resets)

NE_TXPAGE	equ	40h	; transmit buffer's page (room for 1536 bytes)
NE_RXSTART	equ	46h	; receive ring's first page
NE_RXSTOP	equ	80h	; receive ring's end page (the end of memory)
NE_RXHDR	equ	4	; bytes in a receive ring header
