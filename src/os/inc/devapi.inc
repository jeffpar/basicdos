;
; BASIC-DOS Device Driver Interfaces
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;

;
; Device Driver Header
;
; NOTE: While our drivers use traditional DOS driver headers and packets,
; our interfaces are a bit simpler: in place of a STRATEGY handler, we have
; a REQUEST handler, which performs the functions of both the STRATEGY and
; INTERRUPT handlers (we currently have no use for the INTERRUPT handler).
;
; The DOS driver model seems to have envisioned a future where requests
; would be queued by one handler and asynchronously dequeued by the other,
; but that future never materialized.  Drivers never implemented a queue;
; instead, they would use a global variable to store a single packet address,
; because they knew DOS would simply call their INTERRUPT handler immediately
; after calling their STRATEGY handler.
;
DDH		struc
DDH_NEXT_OFF	dw	?	; 00h: offset of next DDH (or FFFFh)
DDH_NEXT_SEG	dw	?	; 02h: segment of next DDH
DDH_ATTR	dw	?	; 04h: device attributes
DDH_REQUEST	dw	?	; 06h: request ("strategy") entry offset
DDH_DATA	dw	?	; 08h: data segment (or selector; see devinit)
DDH_NAME	dq	?	; 0Ah: device name (8 characters)
DDH		ends

DDATTR_STDIN	equ	0001h
DDATTR_STDOUT	equ	0002h
DDATTR_NUL	equ	0004h
DDATTR_CLOCK	equ	0008h
DDATTR_COLON	equ	0100h	; name needs ':' (see chk_devname)
DDATTR_OPEN	equ	0800h	; understands open/close
DDATTR_IOCTL	equ	4000h	; set if device supports IOCTLs
DDATTR_CHAR	equ	8000h	; set if character device, clear if block
DDATTR_BLOCK	equ	0000h

;
; IOCTL sub-function (AL) codes
;
; Once again, our IOCTL interface is a subset/simplification of what PC DOS
; eventually implemented.
;
IOCTL_GETDATA	equ	000h	; get device data (DX)
IOCTL_SETDATA	equ	001h	; set device data (DX)
IOCTL_SNDCDATA	equ	002h	; send (CX) bytes of char ctl data (DS:DX)
IOCTL_RCVCDATA	equ	003h	; receive (CX) bytes of char ctl data (DS:DX)
IOCTL_SNDBDATA	equ	004h	; send (CX) bytes of block ctl data (DS:DX)
IOCTL_RCVBDATA	equ	005h	; receive (CX) bytes of block ctl data (DS:DX)
IOCTL_INSTATUS	equ	006h	; check input status (AL)
IOCTL_OUTSTATUS	equ	007h	; check output status (AL)
;
; BASIC-DOS specific IOCTL sub-functions start here (IOCTL_COMDEBUG is in
; dev.inc, since only drivers and the kernel use it).
;
IOCTL_INSCAN	equ	0B2h	; DX = # bytes to read (<= CH) thru 1st <= CL
IOCTL_CLOCK	equ	0C0h	; CLOCK: DX = 1 if date from a real-time clock
IOCTL_WAIT	equ	0C1h	; CLOCK: wait # ms in packet's LENGTH:OFFSET
IOCTL_SETDATE	equ	0C2h	; CLOCK: set yr,mon,day from CL,DH,DL
IOCTL_SETTIME	equ	0C3h	; CLOCK: set hr,min,sec,1/100 from CH,CL,DH,DL
IOCTL_GETDATE	equ	0C4h	; CLOCK: get formatted date
IOCTL_GETTIME	equ	0C5h	; CLOCK: get formatted time
IOCTL_SOUND	equ	0C6h	; CLOCK: sound (DX = PIT divisor) for CX ticks

IOCTL_CON	equ	0D0h
IOCTL_GETDIM	equ	0D1h	; CON: get context dimensions
IOCTL_GETPOS	equ	0D2h	; CON: get cursor position
IOCTL_GETLEN	equ	0D3h	; CON: get displayed length of data
IOCTL_MOVCUR	equ	0D4h	; CON: move cursor by DDPRW_LENGTH positions
IOCTL_SETINS	equ	0D5h	; CON: set INSERT mode ON (CL=1) or OFF (CL=0)
IOCTL_SCROLL	equ	0D6h	; CON: scroll (or clear) interior of context
IOCTL_GETCOLOR	equ	0D7h	; CON: get fill (DL) and border (DH) colors
IOCTL_SETCOLOR	equ	0D8h	; CON: set fill, border (CL,CH) bits in DL,DH
IOCTL_SETPOS	equ	0D9h	; CON: set pos (CL,CH; -1 keeps), cursor (DL)
IOCTL_GETMODE	equ	0DAh	; CON: mode, memory, count, BIOS, draw (CL=0-4)
IOCTL_SETMODE	equ	0DBh	; CON: set video mode (CL), rows (CH; 0 = 25)
MODE_WIDE	equ	23h	; CON: a terminal's 132-column "video mode"
IOCTL_GETCHAR	equ	0DCh	; CON: get char/attr (DL/DH) at col,row (CL,CH)
IOCTL_SETKEYS	equ	0DDh	; CON: set raw keys ON (CL=1) or OFF (CL=0)
IOCTL_SETFONT	equ	0DEh	; CON: set font: chars DL+ (DH lines) at DS:SI
IOCTL_TRAPKEYS	equ	0DFh	; CON: trap CX keys at DS:SI; DX = one pending
TRAP_MAX	equ	20	; CON: most keys that IOCTL_TRAPKEYS traps

IOCTL_FPU	equ	0E0h
IOCTL_GETFPU	equ	0E1h	; FPU: store FPUTBL far ptr at DS:SI (see fpu.inc)
;
; SND's IOCTLs (IOCTL_SND, E8h) are in snd.inc, which only SND and V86.COM
; include.
;

;
; Disk IOCTLs (see fdddev.asm), selected with DISKIOCTL, since only the FDD
; driver uses them (and the kernel's modules are short of symbol space), and
; MSCDEX's CD-ROM functions and the batch file functions (see MSDOS.COM).
;
	IFDEF	DISKIOCTL
IOCTL_DISK	equ	0F0h
IOCTL_SETPARMS	equ	0F1h	; set volume's BPB from DS:SI (CX = length)
IOCTL_FORMAT	equ	0F2h	; FDD: format/verify track (CX = cyl, DX = head)
IOCTL_GETPART	equ	0F3h	; HDD: store PARTINFO at DS:SI (CX = length)
IOCTL_SETPART	equ	0F4h	; HDD: write new MBR with table at DS:SI
;
; IOCTL_GETPART fills in a PARTINFO; the FDD driver, since diskettes have no
; partition table, stores only the drive's type (one byte: 1 = 360K, 2 =
; 1.2M, 3 = 720K, or 4 = 1.44M), or nothing if the BIOS can't tell, and
; VDISK.SYS stores 81h for a RAM disk or 82h for a disk image (see vd_ioctl).
;
PARTINFO	struc
PI_CYLS		dw	?	; 00h: cylinders
PI_HEADS	db	?	; 02h: heads
PI_TRACKSECS	db	?	; 03h: sectors per track
PI_DRIVE	db	?	; 04h: BIOS drive # (eg, 80h)
PI_VALID	db	?	; 05h: 1 if the MBR has a valid signature
PI_LETTERS	db	4 dup(?); 06h: drive letter per partition (0 if none)
PI_TABLE	db	64 dup(?); 0Ah: partition table
PARTINFO	ends
;
; MSCDEX functions (INT 2Fh, AH = 15h), which MSDOS.COM provides for its
; real-mode programs: a device request (CDREQ, a DDP with DOS's IOCTL fields)
; for IOCTL input fills the control block at CDREQ_ADDR, whose first byte is
; its code (eg, CDIOC_DISKINFO), and an error is a DOS device error code.
;
MSCDEX_CHECK	equ	1500h	; BX = # CD-ROM drives, CX = 1st (0 = A:)
MSCDEX_DRVCHK	equ	150Bh	; AX <> 0 if drive CX is one, BX = MSCDEX_SIG
MSCDEX_VERSION	equ	150Ch	; BX = version (MSCDEX_VER)
MSCDEX_DRIVES	equ	150Dh	; store each CD-ROM drive (0 = A:) at ES:BX
MSCDEX_REQUEST	equ	1510h	; send device request ES:BX to drive CX
MSCDEX_SIG	equ	0ADADh
MSCDEX_VER	equ	020Ah	; 2.10
DDC_READLONG	equ	80h	; CD-ROM: read long (raw sectors)
CDERR_UNKCMD	equ	03h	; DOS device error: unknown command
CDIOC_SECSIZE	equ	07h	; sector size (mode byte, then a word)
CDIOC_MEDIACHG	equ	09h	; media changed (1 = no)
CDIOC_DISKINFO	equ	0Ah	; audio disk info (first and last tracks)
CDIOC_TRACKINFO	equ	0Bh	; audio track info (track, start, control)
CDREQ		struc
		db	0Eh dup(?)	; 00h: DDP and media descriptor
CDREQ_ADDR	dd	?	; 0Eh: transfer address
CDREQ_COUNT	dw	?	; 12h: transfer count
CDREQ		ends
;
; MSDOS.COM's batch file functions (INT 2Fh, AH = 0BDh), with which COMMAND
; lets MSDOS run a BAT file as DOS's COMMAND would: MSBAT_START (DS:SI -> the
; file's full name, DS:DX -> the command line, from the name as typed) starts
; it, and MSBAT_NEXT (CL = ERRORLEVEL, CH = 1 if CTRL-C ended the command,
; ES:DI -> INPBUF) returns its next command for COMMAND to run, with AL =
; MSBAT_ECHO (display it with the prompt), MSBAT_RUN (run it), or both, once
; MSDOS has run any of its own commands (eg, SET, IF, GOTO, and FOR) first.
; Each returns carry set if MSDOS doesn't do it (eg, there's no MSDOS, or no
; batch file is running), since COMMAND sets carry before the INT.
;
MSBAT_START	equ	0BD00h	; start BAT file DS:SI (command line DS:DX)
MSBAT_NEXT	equ	0BD01h	; store next command in INPBUF at ES:DI
MSBAT_ECHO	equ	01h	; (AL) display the command with the prompt
MSBAT_RUN	equ	02h	; (AL) run the command
	ENDIF	; DISKIOCTL

;
; MOUSE services (installed by the MOUSE driver; see moudev.asm)
;
INT_MOUSE	equ	33h	; mouse services
MOUSE_GETPOS	equ	03h	; get the buttons (BX) and position (CX, DX)
MOUSE_DISABLE	equ	1Fh	; disable the mouse (powers it off until used)
MOUSE_EVENT	equ	0BDh	; BASIC-DOS: get the next button event

;
; Character codes that we care about.
;
CHR_CTRLA	equ	01h
CHR_CTRLB	equ	02h
CHR_CTRLC	equ	03h
CHR_CTRLD	equ	04h	; alias for SCAN_RIGHT
CHR_CTRLE	equ	05h	; alias for SCAN_UP
CHR_CTRLF	equ	06h
CHR_CTRLG	equ	07h	; alias for SCAN_DEL
CHR_BACKSPACE	equ	08h
CHR_TAB		equ	09h
CHR_LINEFEED	equ	0Ah
CHR_CTRLK	equ	0Bh	; alias for SCAN_F1 (aka VTAB)
CHR_CTRLL	equ	0Ch	; alias for SCAN_F3
CHR_RETURN	equ	0Dh
CHR_CTRLP	equ	10h
CHR_CTRLQ	equ	11h
CHR_CTRLR	equ	12h
CHR_CTRLS	equ	13h	; alias for SCAN_LEFT
CHR_CTRLT	equ	14h
CHR_CTRLU	equ	15h
CHR_CTRLV	equ	16h	; alias for SCAN_INS
CHR_CTRLW	equ	17h
CHR_CTRLX	equ	18h	; alias for SCAN_DOWN
CHR_CTRLY	equ	19h
CHR_CTRLZ	equ	1Ah
CHR_ESCAPE	equ	1Bh
CHR_SPACE	equ	20h
CHR_DQUOTE	equ	22h
CHR_SQUOTE	equ	27h
CHR_SLASH	equ	2Fh
CHR_LT		equ	3Ch
CHR_GT		equ	3Eh
CHR_BSLASH	equ	5Ch
CHR_DEL		equ	7Fh	; alias for CHR_BACKSPACE
