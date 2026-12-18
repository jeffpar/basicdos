;
; BASIC-DOS RTL8139 Driver Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; Included by rtl8139.asm.
;

;
; The RTL8139's registers, from the port in BAR 0.  Registers that are dwords
; must be written as dwords.
;
RTR_IDR		equ	00h	; our address (6 bytes, from the EEPROM)
RTR_MAR		equ	08h	; group address filter (2 dwords)
RTR_TSD		equ	10h	; transmit status (4 dwords)
RTR_TSAD	equ	20h	; transmit address (4 dwords)
RTR_RBSTART	equ	30h	; receive buffer address (dword)
RTR_CMD		equ	37h	; command (byte)
RTR_CAPR	equ	38h	; our position in the buffer, less 16 (word)
RTR_IMR		equ	3Ch	; interrupt mask (word)
RTR_ISR		equ	3Eh	; interrupt status (word; write 1s to clear)
RTR_TCR		equ	40h	; transmit configuration (dword)
RTR_RCR		equ	44h	; receive configuration (dword)
RTR_MPC		equ	4Ch	; missed frames (dword; a write clears it)

RCMD_EMPTY	equ	01h	; RTR_CMD: receive buffer empty
RCMD_TE		equ	04h	; transmitter enabled
RCMD_RE		equ	08h	; receiver enabled
RCMD_RST	equ	10h	; reset (until it's done)

RISR_OVER	equ	50h	; RTR_ISR: receive buffer or FIFO overflow

;
; RTR_TSD: the frame's size in bits 0-12 (a write starts sending it), and
; then the result.  We ask for the whole frame to be in the FIFO before it's
; sent (a threshold of 1536 bytes, in units of 32), so that a slow bus can't
; starve the transmitter.
;
TSD_THRESH	equ	30h	; high word: FIFO threshold
TSD_DONE	equ	0C0h	; byte 1: sent (80h), or FIFO underrun (40h)
TSD_OK		equ	80h	; byte 1: sent
TSD_ABORT	equ	4000h	; high word: aborted (too many collisions)
TSD_COLLS	equ	0F00h	; high word: collisions

;
; RTR_TCR: the standard interframe gap, and 1K DMA bursts (and to resend an
; aborted frame, TCR_CLRABT).
;
TCR_HIGH	equ	0300h
TCR_LOW		equ	0600h
TCR_CLRABT	equ	0001h

;
; RTR_RCR: no FIFO threshold (a frame is stored when it's complete), an 8K
; buffer, unlimited DMA bursts, frames that reach the end of the buffer
; continue past it (80h), and broadcasts (08h) and our address (02h) accepted
; (rt_rcr's value, to which /P adds RCR_AAP and RCR_AM).
;
RCR_LOW		equ	0E78Ah
RCR_AAP		equ	01h	; accept frames for every address
RCR_AM		equ	04h	; accept group frames (that RTR_MAR selects)

;
; Each frame in the receive buffer begins with a status word and its length
; (including its CRC), and the next one begins at the next dword.
;
RX_STAT		equ	0
RX_LEN		equ	2
RX_DATA		equ	4

RXS_OK		equ	01h	; RX_STAT: good frame
RXS_ALIGN	equ	02h	; alignment error
RXS_CRC		equ	04h	; CRC error

ETH_CRC		equ	4	; bytes in a frame's CRC

;
; Our DMA block: the 8K receive buffer, with room after it for the rest of a
; frame that reaches its end (and the 16 bytes that the RTL8139 reserves), and
; the transmit buffer (on a dword boundary, as the RTL8139 requires).
;
DMA_RX		equ	0
RX_SIZE		equ	8192
DMA_TX		equ	RX_SIZE + 16 + 1536
DMA_LEN		equ	DMA_TX + 1536
