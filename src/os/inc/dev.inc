;
; BASIC-DOS Device Driver Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;

;
; Device driver commands (see DDP_CMD)
;
DDC_INIT	equ	0	; Init
DDC_MEDIACHK	equ	1	; Media Check (block devices only)
DDC_BUILDBPB	equ	2	; Build BPB (block devices only)
DDC_IOCTLIN	equ	3	; IOCTL Input (only called if device has IOCTL)
DDC_READ	equ	4	; Input (Read)
DDC_NDREAD	equ	5	; Non-destructive Read, No Wait (char devices only)
DDC_INSTATUS	equ	6	; Input Status (char devices only)
DDC_INFLUSH	equ	7	; Input Flush (char devices only)
DDC_WRITE	equ	8	; Output (Write)
DDC_WRITEV	equ	9	; Output (Write) with Verify
DDC_OUTSTATUS	equ	10	; Output Status (char devices only)
DDC_OUTFLUSH	equ	11	; Output Flush (char devices only)
DDC_IOCTLOUT	equ	12	; IOCTL Output (only called if device has IOCTL)
DDC_OPEN	equ	13	; Device Open (only called if Open/Close/Removable Media bit set)
DDC_CLOSE	equ	14	; Device Close (only called if Open/Close/Removable Media bit set)
DDC_REMOVABLE	equ	15	; Removable Media (only called if Open/Close/Removable Media bit set and device is block)
DDC_OUTBUSY	equ	16	; Output Until Busy (only called if bit 13 is set on character devices)
DDC_GENIOCTL	equ	19	; Generic IOCTL Request
DDC_FINDENT	equ	20	; Find DIRENT (block devices only; see below)
DDC_FILEOP	equ	21	; File operation (block devices only; see below)
DDC_SHUTDOWN	equ	22	; System restarting (see utl_restart)
DDC_GETLOGDEV	equ	23	; Get Logical Device
DDC_SETLOGDEV	equ	24	; Set Logical Device

;
; Device driver packets, starting with the 13-byte packet header (DDP).
;
; Strangely, PC DOS defined only the first 5 bytes (through DDP_STATUS),
; leaving one to wonder what the other 8 bytes were used for.  BASIC-DOS
; puts them to good use, however.  For example, the DDP_CONTEXT field
; provides critical context (ie, session) information to our console drivers.
;
DDP		struc
DDP_LEN		db	?	; 00h: length of packet
DDP_UNIT	db	?	; 01h: unit # (block devices only)
DDP_CMD		db	?	; 02h: command # (see DDC_*)
DDP_STATUS	dw	?	; 03h: status
DDP_CODE	db	?	; 05h: sub-function code, if IOCTL
DDP_CONTEXT	dw	?	; 06h: device context, if any
DDP_PTR		dd	?	; 08h: optional driver-specific pointer
DDP_SIG		db	?	; 0Ch (holds SIG_DDP in DEBUG builds)
DDP		ends
SIG_DDP		equ	'D'
;
; In a request that SMB.SYS makes of TCP.SYS, DDP_UNIT is DDPU_FINISH, so that
; a CTRLC doesn't interrupt it, and TCP.SYS polls for the reply (see wait_more
; in tcp.asm).  It isn't a value that the kernel uses for a character device
; (see IO_RAW in dos.inc).  SMB.SYS looks for a CTRLC itself, at DDSCB_CTRLC in
; the active SCB (SCB_CTRLC_ACT in dos.inc, which is too large for drivers to
; include; see msc_readctrlc).
;
; DOS_HDL_READ uses DDPU_HANDLE for a character device: it's like IO_COOKED,
; but the caller can be given an error (see ddcom_read), unlike the callers of
; the DOS functions that just return a character.  It can't be a drive # (see
; smb_read).
;
DDPU_FINISH	equ	2
DDPU_HANDLE	equ	40h
DDSCB_CTRLC	equ	2Bh

DDSTAT_ERROR	equ	8000h
DDSTAT_DONE	equ	0100h
DDSTAT_BUSY	equ	0200h
DDSTAT_ERRCODE	equ	00FFh

;
; Disk error codes are the BIOS (INT 13h) error codes, so that disk drivers
; can pass them through as-is; the remaining codes use values that the BIOS
; does not.
;
DDERR_BADCMD	equ	01h	; Bad (BIOS) command
DDERR_BADMARK	equ	02h	; Bad address mark
DDERR_WP	equ	03h	; Write protect violation
DDERR_NOSECTOR	equ	04h	; Sector not found
DDERR_UNKUNIT	equ	05h	; Unknown unit
DDERR_UNKCMD	equ	06h	; Unknown command
DDERR_BADREQ	equ	07h	; Bad drive request structure length
DDERR_DMAOVR	equ	08h	; DMA overrun
DDERR_DMA64K	equ	09h	; DMA (64K) boundary error
DDERR_UNKMEDIA	equ	0Ah	; Unknown media
DDERR_NOPAPER	equ	0Bh	; Printer out of paper
DDERR_GENFAIL	equ	0Ch	; General failure
DDERR_WRFAULT	equ	0Dh	; Write fault
DDERR_RDFAULT	equ	0Eh	; Read fault
DDERR_INVDSKCHG	equ	0Fh	; Invalid disk change
DDERR_CRC	equ	10h	; CRC error
DDERR_CTRL	equ	20h	; Controller failure
DDERR_SEEK	equ	40h	; Seek error
DDERR_NOTREADY	equ	80h	; Drive not ready (aka timeout)

;
; Device driver packet for the INIT command
;
; For built-in drivers, DDPI_BUFPTR is a scratch buffer, and DDP_PTR points to
; the BDSYS text (null-terminated, and empty if there's no BDSYS);
; for DEVICE= drivers (single-header .SYS files with a DDH at offset 0),
; DDPI_BUFPTR points to the ASCIIZ arguments, and DDPI_END must be returned
; in the driver's own segment; a block driver gets the drive # of its first
; unit in DDPI_DRIVE and the most units it can have in DDPI_UNITS, and
; returns the number it has in DDPI_UNITS (0 if it isn't installed).  A
; DEVICE= driver's DDPI_VERBOSE is FFh if V (or ?) was pressed at the boot
; message, or if a SWITCHES=/V line came before it (and 0 otherwise, including
; a driver loaded on demand), so that it acts as if it had a /V argument.
;
DDPI		struc
DDPI_HDR	db	size DDP dup(?)
DDPI_UNITS	db	?	; 0Dh: # of units (ie, drives)
DDPI_END	dd	?	; 0Eh: end of driver
DDPI_BUFPTR	dd	?	; 12h: scratch buffer or DEVICE= arguments
DDPI_DRIVE	db	?	; 16h: drive # of a DEVICE= block driver's 1st unit
DDPI_VERBOSE	db	?	; 17h: FFh to act as if it had /V (see above)
DDPI		ends

;
; IOCTL_COMDEBUG requires a handle opened with MODE_DENY_RW (see chk_devopen);
; it disables the port's UART interrupts (for polling), frees the port's
; context (the handle must never be used again, except to keep the port
; reserved), and returns its base port OR'ed with COMDBG_* bits (UART base
; ports are always multiples of 8, below 400h), with the port's IRQ in the
; top 4 bits (eg, 4000h for IRQ4), so the port is DX AND COMDBG_PORT.
; These are kept here, rather than in devapi.inc with the other IOCTL_*
; values, because COMMAND has no room for them.
;
IOCTL_COMDEBUG	equ	0B1h	; COM: polling mode (DX = port + COMDBG_*)
COMDBG_XON	equ	02h	; XON/XOFF flow control enabled
COMDBG_RTS	equ	04h	; RTS/CTS flow control enabled
COMDBG_PORT	equ	03F8h	; the port's base
;
; IOCTL_PARMS returns a port's settings, whether or not anything is using it
; (see MODE.BAS); opening "COMn:?" changes none of them.  COM returns what the
; UART has: the low 5 bits of its LCR, and its divisor (115200 / baud rate) in
; the bits above those.  A printer has no way to report its settings, so LPT
; returns the last ones that MODE set: characters per line (80 or 132) in DL,
; and lines per inch (6 or 8) in DH.  MODE sets them with CL and CH (0 leaves
; one alone).
;
IOCTL_PARMS	equ	0B3h	; COM and LPT: get (or for LPT, set) settings
;
; IOCTL_SETKEYS with CL = SETKEYS_SWITCH switches to a console, giving it the
; screen and the keyboard, as the switch hotkey (SHIFT-TAB) would, and makes
; CTRL-ESC switch back to the console of the session that asked, until that
; session's program ends (the session manager, which asks for its own console
; when it starts, and then for the console of a session to show).  For a COM
; port's consoles, the keys are CTRL-\ and CTRL-] (see HOME_KEY).  It fails if
; the two consoles aren't on the same screen (or terminal).
;
SETKEYS_SWITCH	equ	10h
;
; DDINT_UTIL functions, for a driver that doesn't otherwise need DOSFUNC
; (the same as DOS_UTL_WAIT, DOS_UTL_LOCK, and DOS_UTL_UNLOCK)
;
DDUTL_WAIT	equ	1Ah
DDUTL_LOCK	equ	1Dh
DDUTL_UNLOCK	equ	1Eh

;
; MEDIACHK values returned in the CONTEXT field
;
MC_UNCHANGED	equ	1
MC_UNKNOWN	equ	0
MC_CHANGED	equ	-1

;
; A block driver's volume without a FAT (BPB_FATS is zero; eg, a CD-ROM) is
; read-only, and its driver supplies the DIRENTs: DDC_FINDENT gets a DDPRW
; whose DDPRW_ADDR -> DIRENT buffer holding the name to match (DIR_NAME, with
; "?" wildcards) and the search attributes (DIR_ATTR, as in get_dirent),
; DDPRW_LBA = directory ("cluster" from a DIRENT, or 0 for the root), and
; DDPRW_OFFSET = 1st DIRENT # to consider (-1 for 0).  The driver returns the
; next match in the buffer, with its DIRENT # in DDP_CONTEXT and DDPRW_LENGTH
; zero (or DDPRW_LENGTH unchanged if there's none).  A file's DIRENT has its
; position on the volume (in bytes) in the 1st dword of DIR_PAD, and a READ
; from the volume takes DDPRW_LBA:DDPRW_OFFSET as a 32-bit byte position.
;
; If the driver also has DDATTR_OPEN (eg, a network drive), its volumes can be
; changed: DDC_FILEOP gets a DDPRW whose DDP_CODE is the DOS function to do
; (DOS_DSK_MKDIR, DOS_DSK_RMDIR, DOS_HDL_CREATE, DOS_HDL_OPEN, DOS_HDL_CLOSE,
; DOS_DSK_DELETE, 43h to set attributes, or DOS_DSK_RENAME), DDPRW_LBA = the
; directory, DDPRW_ADDR -> the DIRENT (only DIR_NAME, for a name that doesn't
; exist yet), and DDPRW_LENGTH = the attributes (create, set attributes) or
; MODE_* (open); a rename also gets the new directory in DDP_CONTEXT and its
; new name in DDP_PTR.  OPEN replaces the 1st dword of DIR_PAD with a position
; for the open file, CLOSE gets it back there (and DIR_TIME and DIR_DATE to
; set, unless zero), and a WRITE at a position with DDPRW_LENGTH zero sets the
; file's size; a DDC_FILEOP error code is a DOS error code (eg, ERR_NOFILE).
;

;
; Device driver packet for IOCTL/READ/WRITE/MEDIACHK/BUILDBPB commands
;
DDPRW		struc
DDPRW_HDR	db	size DDP dup(?)
DDPRW_ID	db	?	; 0Dh: media ID (for block devices)
DDPRW_ADDR	dd	?	; 0Eh: transfer address
DDPRW_LBA	dw	?	; 12h: starting sector number
DDPRW_OFFSET	dw	?	; 14h: starting offset within sector, or if the
				; volume has a FAT, upper half of the LBA
DDPRW_LENGTH	dw	?	; 16h: transfer length (in bytes)
DDPRW_BPB	dd	?	; 18h: pointer to BPB
DDPRW		ends

DDP_MAXSIZE	equ	((size DDPRW + 1) AND 0FFFEh)

;
; Helper macro to define the overall length of a device driver;
; especially helpful when the driver includes headers for multiple devices
; that share a common INIT handler.
;
DEFLEN	macro	symbol,vars,add
symbol	=	0
	IRP	var,<vars>
symbol 	=	symbol + (((var&&_end - &&var) + 15) AND 0FFF0h)
	ENDM
	IFNB	<add>
symbol	=	symbol + add
	ENDIF
	endm
;
; The FDD driver's exports, which immediately follow its DDH, so that the HDD
; driver (which finds the FDD driver with FDD_DEVICE) can share its INT 13h
; code and sector buffer (see fdddev.asm).  Each is the offset of a far entry.
;
FDDX		struc
FDDX_RW		dw	?	; read/write request at ES:DI (AL = BIOS drive)
FDDX_RDBUF	dw	?	; read LBA DX into FDD buffer (see fdd_rdbuf)
FDDX_MBR	dw	?	; read/write MBR via FDD buffer (see fdd_mbr)
FDDX		ends

;
; In protected mode, the FDD driver's buffer holds a track, up to this many
; sectors (see ddfdd_init), and it follows the last driver, so devinit tells
; the driver where it is (see set_ddbuf), using the driver's FDDBUF (whose
; offset ddfdd_init returns in DDP_CONTEXT).  FB_SECS is zero in real mode,
; where the buffer is a sector that the driver provides.  Only modules that
; define DISKIOCTL get these definitions.
;
	IFDEF	DISKIOCTL
FDD_BUFSECS	equ	18

FDDBUF		struc
FB_SECS		db	?	; 00h: # sectors in the buffer, or zero
FB_DRV		db	?	; 01h: drive # of the sector it holds
FB_LBA		dw	?	; 02h: and its LBA, or -1
FB_PTR		dd	?	; 04h: address of the buffer
FDDBUF		ends
	ENDIF	; DISKIOCTL

;
; The CLOCK driver's exports, which immediately follow its DDH, so that other
; drivers (which find the CLOCK driver with CLOCK_DEVICE) can use its timers
; (see ddclk_timer in clkdev.asm), instead of hooking the timer interrupt,
; and turn off a closing context's sound (see ddclk_sound).  Only the COM
; driver uses the timers, so without COM ports, CLOCK doesn't keep them.
; Only modules that define CLKTIMER get these definitions.
;
	IFDEF	CLKTIMER
CLKX		struc
CLKX_TIMER	dw	?	; start (or cancel) the timer at ES:DI for CX ms
CLKX_SOUND	dw	?	; turn off the sound if context CX owns it
CLKX		ends

TMR		struc
TMR_NEXT	dd	?	; next timer (used by CLOCK)
TMR_TICKS	dw	?	; ticks remaining (used by CLOCK)
TMR_FUNC	dd	?	; far function to call when the timer expires
TMR		ends
	ENDIF	; CLKTIMER
