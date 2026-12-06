;
; BASIC-DOS Ethernet Adapter (ETH) Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;

;
; An Ethernet adapter's driver (eg, NE2000.SYS) is a character device named
; ETH, which exports these far entries immediately after its DDH, for TCP.SYS
; (which finds ETH in DD_LIST when it loads).  A frame is an Ethernet frame
; without its CRC: destination and source addresses, type, and data (at most
; ETH_MAX bytes in all).  The driver doesn't need a frame buffer: a received
; frame is read a piece at a time, from the adapter's memory.  Each is the
; offset of a far entry, and every entry preserves the registers other than
; its outputs.
;
;   ETHX_ADDR:  copies the adapter's address (6 bytes) to ES:DI (DI advanced)
;   ETHX_SEND:  sends a frame in two parts: CX bytes at DS:SI (including the
;               header) and BX bytes at ES:DI (BX can be zero); the adapter
;               pads a frame shorter than ETH_MIN
;   ETHX_RECV:  if a frame has arrived, starts reading it and returns its
;               length in CX (carry clear); otherwise, returns carry set
;   ETHX_READ:  reads the next CX bytes of the frame to ES:DI (DI advanced)
;   ETHX_DONE:  finishes the frame (discarding any bytes not read)
;
; An adapter may move words, so only the last part of a frame (the second
; part sent, if BX isn't zero, or the last read) can have an odd length.  A
; received frame's length can include padding (to ETH_MIN) and its CRC.
;
ETHX		struc
ETHX_ADDR	dw	?	; get the adapter's address
ETHX_SEND	dw	?	; send a frame
ETHX_RECV	dw	?	; start reading a received frame
ETHX_READ	dw	?	; read bytes of the frame
ETHX_DONE	dw	?	; finish the frame
ETHX		ends

ETH_HDR		equ	14	; bytes in a frame's header
ETH_MIN		equ	60	; shortest frame
ETH_MAX		equ	1514	; longest frame
