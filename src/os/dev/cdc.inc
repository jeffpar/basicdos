;
; BASIC-DOS CD-ROM Controller (CDC) Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;

;
; A CD-ROM controller driver (CDC) exports these far entries immediately
; after its DDH, for the CD-ROM drive driver (CDD, which finds CDC in
; DD_LIST), which reads the disc a sector at a time as a stream of bytes, so
; CDC doesn't need a sector buffer (but see cd_buf in cdddev.asm).  Each is
; the offset of a far entry; on an error, carry is set and AL is a DDERR_*
; code, and the sector, if any, has already been read (or abandoned).  Every
; entry preserves the registers other than its outputs, except as noted.
;
;   CDCX_START:  starts reading sector DX:AX; returns CX = # bytes in it
;   CDCX_XFER:   reads CX bytes to ES:DI (or skips them, if ES is zero),
;                continuing with the next sector at the end of one, and
;                returns AX = # bytes left in the sector (DI advanced)
;   CDCX_END:    finishes reading the sector (discarding what's left)
;   CDCX_STATUS: returns AX = MC_UNCHANGED if the drive is ready, MC_CHANGED
;                if the disc has changed, or an error if it isn't ready
;
CDCX		struc
CDCX_START	dw	?	; start reading a sector
CDCX_XFER	dw	?	; read (or skip) bytes of the sector
CDCX_END	dw	?	; finish reading the sector
CDCX_STATUS	dw	?	; get the drive's media status
CDCX		ends

CD_SECBYTES	equ	2048	; bytes per sector
