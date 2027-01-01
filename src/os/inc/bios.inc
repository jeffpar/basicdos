;
; BASIC-DOS ROM BIOS Interface and Data Area Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;

;
; Standard PC BIOS vectors (first few are really standard 8086 vectors)
;
; Page numbers are from the first IBM 5150 Technical Reference Manual (1981)
;
; The ROM BIOS data area (and our additions to it) is always defined.
; Modules that use keyboard scan codes can define BIOSKEY, and modules that
; call ROM BIOS services (INT 10h, 13h, 16h, or 1Ah) can define BIOSAPI.
;
INT_PRTSC	equ	05h	; PRINT_SCREEN (p. A-79)
INT_HW_TMR	equ	08h	;
INT_HW_KBD	equ	09h	;
INT_HW_IRQ2	equ	0Ah	; IRQ2 (and a PC AT's IRQ9)
INT_HW_COM2	equ	0Bh	; default vector for COM2
INT_HW_COM1	equ	0Ch	; default vector for COM1
INT_VIDEO	equ	10h	; VIDEO_IO (p. A-43)
INT_EQUIP	equ	11h	; EQUIPMENT_DETERMINATION (p. A-67)
INT_MEMORY	equ	12h	; MEMORY_SIZE_DETERMINE (p. A-67)
INT_FDC		equ	13h	; DISKETTE_IO (p. A-32)
INT_COM		equ	14h	; RS232_IO (p. A-20)
INT_CASSETTE	equ	15h	; CASSETTE_IO (p. A-68)
INT_KBD		equ	16h	; KEYBOARD_IO (p. A-23)
INT_LPT		equ	17h	; PRINTER_IO (p. A-42)
INT_BASIC	equ	18h	;
INT_REBOOT	equ	19h	; BOOT_STRAP (p. A-20)
INT_TIME	equ	1Ah	; TIME_OF_DAY (p. A-77)
INT_BREAK	equ	1Bh	; CTRL_BREAK
INT_TICK	equ	1Ch	; TIMER TICK
INT_VPT		equ	1Dh	; VIDEO PARAMETER TABLE
INT_DPT		equ	1Eh	; DISKETTE PARAMETER TABLE
INT_VGCDATA	equ	1Fh	; VIDEO GRAPHICS CHARACTER DATA
INT_OLDVIDEO	equ	42h	; EGA or VGA ROM: the INT 10h before theirs

	IFDEF	BIOSAPI
;
; INT_VIDEO functions
;
VIDEO_SETMODE	equ	00h	; AL=mode
VIDEO_SETCTYPE	equ	01h	; CH=cursor top, CL=cursor bottom
VIDEO_SETCPOS	equ	02h	; DH=row, DL=col, BH=display page
VIDEO_SETPAGE	equ	05h	; AL=display page
VIDEO_SCROLL	equ	06h	; AL=# lines, BH=fill attr, CX/DX=coords
VIDEO_SCROLLDN	equ	07h	; scroll down (same inputs as VIDEO_SCROLL)
VIDEO_READCA	equ	08h	; BH=display page; returns AL=char, AH=attr
VIDEO_WRITECA	equ	09h	; AL=char, BL=attr, BH=display page, CX=count
VIDEO_SETPAL	equ	0Bh	; BH=0: BL=background, BH=1: BL=palette
VIDEO_TTYOUT	equ	0Eh	; AL=char, BH=display page
VIDEO_GETMODE	equ	0Fh	; returns AL=mode, AH=columns, BH=display page
VIDEO_SETREG	equ	1000h	; BL=palette register, BH=value (EGA and VGA)
VIDEO_FONT	equ	1100h	; ES:BP=font, CX=chars, DX=1st, BH=height, BL=0
VIDEO_FONTROWS	equ	1110h	; like VIDEO_FONT, and sets the rows it gives
VIDEO_FONT8X8	equ	1112h	; BL=0: load 8x8 font, set rows (EGA and VGA)
VIDEO_GETFONT	equ	1130h	; returns CX=char height, DL=rows-1 (EGA, VGA)
VIDEO_ALTSEL	equ	12h	; BL=function (EGA and VGA only; see VALT_*)
VALT_EGAINFO	equ	10h	; returns BH=0 if color, BL=memory, CX=switches
VALT_SCANLINES	equ	30h	; AL=1 for 350 lines, 2 for 400; AL=12h if VGA
VIDEO_GETDCC	equ	1A00h	; returns AL=1Ah, BL=display code (VGA only)
VIDEO_STATE	equ	1Ch	; AL=0: size (BX), 1: save, 2: restore at ES:BX
;
; The ROM's 8x8 characters 0-127 (INT_VGCDATA's vector has the rest, if any)
;
ROM_BIOS	equ	0F000h	; segment
ROM_FONT	equ	0FA6Eh	; offset (p. A-81)

MODE_CO80	equ	03h
MODE_MONO	equ	07h
MODE_ADAPTER	equ	80h	; plus a text mode (see VKD's set_vgatext)

;
; INT_FDC (Floppy Drive Controller) and INT_HDC (Hard Drive Controller)
; functions
;
FDC_RESET	equ	00h	;
FDC_READ	equ	02h	;
FDC_WRITE	equ	03h	;
FDC_VERIFY	equ	04h	;
FDC_FORMAT	equ	05h	; ES:BX -> sector IDs (see format_track)
FDC_GETTYPE	equ	15h	; PC AT: AH:=drive type (see FDCTYPE_CHGLINE)
FDC_CHANGE	equ	16h	; PC AT: carry set if the change line is active
FDC_SETDASD	equ	17h	; PC AT: set media type (AL) for format
FDC_SETMEDIA	equ	18h	; set media type (CH = last cyl, CL = sectors)
HDC_GETPARMS	equ	08h	; DL=80h; DL:=# drives (if carry clear)
HDC_CHKEXT	equ	41h	; BX=55AAh; BX:=AA55h, CX:=support bits
HDC_EXTREAD	equ	42h	; DS:SI -> packet (see edd_rw in hdddev.asm)
HDC_EXTWRITE	equ	43h	; likewise (AL=0 for no verify)

FDCTYPE_CHGLINE	equ	02h	; diskette drive with a change line

FDCERR_BADCMD	equ	01h	; bad (BIOS) command
FDCERR_BADMARK	equ	02h	; bad address mark
FDCERR_WP	equ	03h	; write-protect error
FDCERR_NOSECTOR	equ	04h	; sector not found
FDCERR_CHANGED	equ	06h	; media changed (PC AT only)
FDCERR_DMAOVR	equ	08h	; DMA overrun error
FDCERR_DMA64K	equ	09h	; DMA (64K) boundary error
FDCERR_CRC	equ	10h	; CRC error
FDCERR_CTRL	equ	20h	; controller failure
FDCERR_SEEK	equ	40h	; seek failure
FDCERR_NOTREADY	equ	80h	; aka timeout

;
; INT_KBD functions
;
KBD_READ	equ	00h	; returns char code in AL, scan code in AH
KBD_CHECK	equ	01h	; returns ZF set if no key

;
; INT_COM functions (DX = port number, 0 for COM1)
;
COM_INIT	equ	00h	; AL=settings (eg, COM_9600N81)
COM_9600N81	equ	0E3h	; COM_INIT AL: 9600 baud, N, 8, 1

;
; INT_CASSETTE functions (PC AT and up)
;
CAS_GETEXTMEM	equ	88h	; returns AX = Kb of extended memory
CASERR_BADFUNC	equ	86h	; AH (with carry) for an unsupported function

;
; INT_CASSETTE PS/2 pointing-device functions (BH = parameter)
;
CAS_MOUSE_ENABLE equ	0C200h	; BH = 0 to disable, 1 to enable
CAS_MOUSE_INIT	equ	0C205h	; BH = packet size
CAS_MOUSE_HANDLER equ	0C207h	; ES:BX -> packet handler
	ENDIF	; BIOSAPI

	IFDEF	BIOSKEY
;
; BIOS-generated keyboard char codes and scan codes that we care about.
;
SCAN_ESC	equ	01h
SCAN_TAB	equ	0Fh
SCAN_F1		equ	3Bh
SCAN_F2		equ	3Ch
SCAN_F3		equ	3Dh
SCAN_F4		equ	3Eh
SCAN_F5		equ	3Fh
SCAN_F6		equ	40h
SCAN_F7		equ	41h
SCAN_F8		equ	42h
SCAN_F9		equ	43h
SCAN_F10	equ	44h
SCAN_NUM	equ	45h	; num-lock
SCAN_HOME	equ	47h	; home
SCAN_UP		equ	48h	; up-arrow
SCAN_PGUP	equ	49h	; page-up
SCAN_LEFT	equ	4Bh	; left-arrow
SCAN_RIGHT	equ	4Dh	; right-arrow
SCAN_END	equ	4Fh	; end
SCAN_DOWN	equ	50h	; down-arrow
SCAN_PGDN	equ	51h	; page-down
SCAN_INS	equ	52h	; insert
SCAN_DEL	equ	53h	; delete
SCAN_CTRL_LEFT	equ	73h	; ctrl-left-arrow
SCAN_CTRL_RIGHT	equ	74h	; ctrl-right-arrow
SCAN_CTRL_END	equ	75h	; ctrl-end
SCAN_CTRL_PGDN	equ	76h	; ctrl-page-down
SCAN_CTRL_HOME	equ	77h	; ctrl-home
SCAN_CTRL_PGUP	equ	84h	; ctrl-page-up
;
; A V86 machine's host that gives its console the machine's BIOS data (see
; IOCTL_SETKEYS) also gets every scan code from the keyboard while the
; console has focus, as the console's driver sees it (eg, for a program with
; an INT 09h handler of its own), in a queue just below 600h in the machine:
; the driver adds a code at KQ_TAIL (unless that fills the queue), and the
; host removes one at KQ_HEAD.
;
KQ_HEAD		equ	5F0h	; index of the next code to remove
KQ_TAIL		equ	5F1h	; index of the next code to add
KQ_CODES	equ	5F2h	; the codes
KQ_MAX		equ	14
	ENDIF	; BIOSKEY

	IFDEF	BIOSAPI
;
; INT_TIME functions
;
TIME_GETTICKS	equ	00h	; returns CX:DX, and AL != 0 if wrapped
TIME_GETDATE	equ	04h	; returns CX = century/year, DX = month/day (BCD)
	ENDIF	; BIOSAPI

;
; Diskette Parameter Table (11 bytes pointed by INT_DSKPARMS (1Eh))
;
; Early utilities (like SPEEDUP; see https://www.pcjs.org/blog/2017/07/21/)
; changed:
;
;	DPT_SPECIFY1:	from CFh to DFh (step rate from 8ms to 6ms)
;	DPT_HEADSETTLE:	from 19h to 00h (head settle from 25ms to 0ms)
;
DPT		struc
DP_SPECIFY1	db	?	; CFh: SRT=C, HD UNLOAD=0F (1ST SPECIFY BYTE)
DP_SPECIFY2	db	?	; 02h: HD LOAD=1, MODE=DMA (2ND SPECIFY BYTE)
DP_MOTOROFF	db	?	; 25h: WAIT AFTER OPN TIL MOTOR OFF
DP_BPS		db	?	; 02h: 512 BYTES/SECTOR
DP_SPT		db	?	; 08h: EOT (LAST SECTOR ON TRACK)
DP_GAP		db	?	; 2Ah: GAP LENGTH
DP_DTL		db	?	; FFh: DTL
DP_GAP3		db	?	; 50h: GAP LENGTH FOR FORMAT
DP_FILL		db	?	; F6h: FILL BYTE FOR FORMAT
DP_HEADSETTLE	db	?	; 19h: HEAD SETTLE TIME (MS)
DP_MOTORON	db	?	; 04h: MOTOR-ON START TIME (1/8 SECS)
DPT		ends

;
; This internal BUFHDR structure precedes each allocated disk buffer.  All the
; buffers (FAT_BUFHDR and DIR_BUFHDR below, plus any extra BUFFERS) form a
; circular chain, from most recently used (buf_head) to least recently used.
;
; In BDOS32 (see X32 in dos.inc), BUF_LBA is 32 bits; BUF_DIRCLN moves to
; make room (and has only the lower half of the directory's cluster, since it's
; a hint).  In BDOS, BUF_LBAHI has the upper 8 bits of the LBA (enough for
; any FAT16 volume); it follows BUF_DRIVE, so that they can be compared
; together, and it's negative if the buffer is invalid (in BDOS32, BUF_LBA is
; zero instead).  Every buffer is 512 bytes.  These are separate definitions,
; since MASM 4.00 doesn't allow conditionals inside a STRUC (see WS_TEMP in
; dos.inc).
;
	IFDEF	DOS32
BUFHDR		struc		; 16-byte buffer header
BUF_PREV	dw	?	; 00h: prev buffer header paragraph
BUF_NEXT	dw	?	; 02h: next buffer header paragraph
BUF_DIRCLN	dw	?	; 04h: directory of data (DIR_BUF only)
BUF_DRIVE	db	?	; 06h: drive number of buffer data
BUF_SIG		db	?	; 07h: (holds SIG_BUF in DEBUG builds)
BUF_DIRTY	db	?	; 08h: non-zero if buffer data must be written
BUF_TYPE	db	?	; 09h: 0 for FAT, 1 for file, 10h for DIR data
BUF_LBA		dw	2 dup (?); 0Ah: LBA of buffer data
BUF_DIRREL	dw	?	; 0Eh: relative sector # (DIR_BUF only)
BUFHDR		ends
	ELSE
BUFHDR		struc		; 16-byte buffer header
BUF_PREV	dw	?	; 00h: prev buffer header paragraph
BUF_NEXT	dw	?	; 02h: next buffer header paragraph
BUF_SIG		dw	?	; 04h: (holds SIG_BUF in DEBUG builds)
BUF_DRIVE	db	?	; 06h: drive number of buffer data
BUF_LBAHI	db	?	; 07h: upper bits of BUF_LBA (or -1 if invalid)
BUF_DIRTY	db	?	; 08h: non-zero if buffer data must be written
BUF_TYPE	db	?	; 09h: 0 for FAT, 1 for file, 10h for DIR data
BUF_LBA		dw	?	; 0Ah: LBA of buffer data
BUF_DIRCLN	dw	?	; 0Ch: directory of data (DIR_BUF only)
BUF_DIRREL	dw	?	; 0Eh: relative sector # (DIR_BUF only)
BUFHDR		ends
	ENDIF
SIG_BUF		equ	'B'

;
; The DDINT entry points, which drivers (and the kernel) call far, are 5-byte
; slots starting at 530h, each holding a far jump to its handler, or a stub
; (eg, STC and RETF) until one is installed; a new one replaces the padding
; after DDINT_UTIL (moving the disk buffers that follow; see the ASSERTs in
; the BIOS segment).  DDINT_GETVEC and DDINT_SETVEC read and write interrupt
; vectors (see rm_getvec in x86dev.asm and pm_getvec in 386dev.asm), so that
; other code needn't address the vector table with segment 00h.
;
; They're called through segment 50h, which in protected mode is also a code
; selector for the same memory (see docs/bdtech/mmu), so the addresses are
; the same in either mode; code that installs a handler writes its slot
; through segment 40h (BIOS) instead: with DS (or ES) assumed to be BIOS, an
; operand like ds:[DDINT_CPU] gets the BIOS offset from LINK, and an offset
; (eg, offset DDINT_UTIL) needs DDINT_BIAS added.
;
DDINT_BIAS	equ	100h		; DDINT offsets in the BIOS segment
DDINT		segment at 50h
		org	30h
DDINT_CPU	db	5 dup (?)	; 530h: room for a 5-byte far jump
DDINT_GETVEC	db	5 dup (?)	; 535h: room for a 5-byte far jump
DDINT_SETVEC	db	5 dup (?)	; 53Ah: room for a 5-byte far jump
DDINT_ENTER	db	5 dup (?)	; 53Fh: room for a 5-byte far jump
DDINT_LEAVE	db	5 dup (?)	; 544h: room for a 5-byte far jump
DDINT_UTIL	db	5 dup (?)	; 549h: room for a 5-byte far jump
		db	2 dup (?)	; 54Eh: paragraph padding
DDINT_LEN	equ	$ - DDINT_CPU	; (see the BIOS segment)
DDINT		ends

;
; ROM BIOS DATA AREA (RBDA)
;
; We'll assume that all 256 bytes from 40:00h to 40:FFh are used or reserved.
;
; BASIC-DOS accesses this data, and its own low memory data (from 500h), with
; segment 40h, as the ROM BIOS does, because 40h is also a valid selector in
; protected mode, whereas segment 00h isn't (see docs/bdtech/mmu).  Drivers
; and the kernel read and write interrupt vectors with DDINT_GETVEC and
; DDINT_SETVEC (above); the boot code and devinit, which run first, still use
; segment 00h.  The comments below give each field's linear address, not its
; offset; BIOS_DATA is the linear address of the segment, for code that needs
; a linear address or paragraph (eg, the boot code, devinit, and the disk
; buffer chain).
;
BIOS_DATA	equ	400h
BIOS		segment at 40h
RS232_BASE	dw	4 DUP(?); 400h: ADDRESSES OF RS232 ADAPTERS
PRINTER_BASE	dw	4 DUP(?); 408h: ADDRESSES OF PRINTERS
EBDA_SEG	equ	PRINTER_BASE+6	; 40Eh: EXTENDED BIOS DATA AREA SEGMENT
EQUIP_FLAG	dw	?	; 410h: INSTALLED HARDWARE
;
; EQUIP_FLAG bits
;
	IFDEF	BIOSAPI
EQ_NUM_PRINT	equ	0C000h	; NUMBER OF PRINTERS ATTACHED
EQ_GAME_CTRL	equ	1000h	; GAME I/O ATTACHED
EQ_NUM_RS232	equ	0E00h	; NUMBER OF RS232 CARDS ATTACHED
EQ_NUM_DRIVES	equ	00C0h	; NUMBER OF DISKETTE DRIVES
				; (00=1,01=2,10=3,11=4) ONLY IF IPL_DRIVE SET
EQ_VIDEO_MODE	equ	0030h	; INITIAL VIDEO MODE (see below)
EQ_VIDEO_CO40	equ	0010h	;
EQ_VIDEO_CO80	equ	0020h	;
EQ_VIDEO_MONO	equ	0030h	;
EQ_RAM_SIZE	equ	00C0h	; PLANAR RAM SIZE (00=16K,01=32K,10=48K,11=64K)
EQ_IPL_DRIVE	equ	0001h	; IPL (Initial Program Load) FROM DISKETTE
				; (ie, diskette drives exist)
	ENDIF	; BIOSAPI

MFG_TEST	db	?	; 412h: INITIALIZATION FLAG
MEMORY_SIZE	dw	?	; 413h: MEMORY SIZE IN K BYTES
IO_RAM_SIZE	dw	?	; 415h: MEMORY IN I/O CHANNEL
KB_FLAG		db	?	; 417h: FIRST BYTE OF KEYBOARD STATUS
;
; KB_FLAG bits
;
	IFDEF	BIOSAPI
INS_STATE	equ	80h	; INSERT STATE IS ACTIVE
CAPS_STATE	equ	40h	; CAPS LOCK STATE HAS BEEN TOGGLED
NUM_STATE	equ	20h	; NUM LOCK STATE HAS BEEN TOGGLED
SCROLL_STATE	equ	10h	; SCROLL LOCK STATE HAS BEEN TOGGLED
ALT_SHIFT	equ	08h	; ALTERNATE SHIFT KEY DEPRESSED
CTL_SHIFT	equ	04h	; CONTROL SHIFT KEY DEPRESSED
LEFT_SHIFT	equ	02h	; LEFT SHIFT KEY DEPRESSED
RIGHT_SHIFT	equ	01h	; RIGHT SHIFT KEY DEPRESSED
	ENDIF	; BIOSAPI

KB_FLAG_1	db	?	; 418h: SECOND BYTE OF KEYBOARD STATUS
;
; KB_FLAG_1 bits
;
	IFDEF	BIOSAPI
HOLD_STATE	equ	08h	; SUSPEND KEY HAS BEEN TOGGLED
	ENDIF	; BIOSAPI

ALT_INPUT	db	?	; 419h: STORAGE FOR ALTERNATE KEYPAD ENTRY
BUFFER_HEAD	dw	?	; 41Ah: POINTER TO HEAD OF KEYBOARD BUFFER
BUFFER_TAIL	dw	?	; 41Ch: POINTER TO TAIL OF KEYBOARD BUFFER
KB_BUFFER	dw     16 DUP(?); 41Eh: ROOM FOR 15 ENTRIES

SEEK_STATUS	db	?	; 43Eh: DRIVE RECALIBRATION STATUS
                        	;	BIT 3-0 = DRIVE 3-0 NEEDS RECAL BEFORE
                        	;	NEXT SEEK IF BIT IS = 0
INT_FLAG	equ	80h	;	INTERRUPT OCCURRENCE FLAG
MOTOR_STATUS	db	?	; 43Fh: MOTOR STATUS
				;	BIT 3-0 = DRIVE 3-0 IS CURRENTLY RUNNING
				;	BIT 7 = CURRENT WRITE OP REQUIRES DELAY
MOTOR_COUNT	db	?	; 440h: TIME OUT COUNTER FOR DRIVE TURN OFF
                        	;	37 = TWO SECONDS OF COUNTS FOR MOTOR OFF
DISKETTE_STATUS	db	?	; 441h: SINGLE BYTE OF RETURN INFO FOR STATUS
;
; DISKETTE_STATUS bits
;
	IFDEF	BIOSAPI
TIME_OUT	equ	80h	; ATTACHMENT FAILED TO RESPOND
BAD_SEEK	equ	40h	; SEEK OPERATION FAILED
BAD_NEC		equ	20h	; NEC CONTROLLER HAS FAILED
BAD_CRC		equ	10h	; BAD CRC ON DISKETTE READ
DMA_BOUNDARY	equ	09h	; ATTEMPT TO DMA ACROSS 64K BOUNDARY
BAD_DMA		equ	08h	; DMA OVERRUN ON OPERATION
RECORD_NOT_FND	equ	04h	; REQUESTED SECTOR NOT FOUND
WRITE_PROTECT	equ	03h	; WRITE ATTEMPTED ON WRITE PROT DISK
BAD_ADDR_MARK	equ	02h	; ADDRESS MARK NOT FOUND
BAD_CMD		equ	01h	; BAD COMMAND PASSED TO DISKETTE I/O
	ENDIF	; BIOSAPI

NEC_STATUS	db	7 DUP(?); 442h: STATUS BYTES FROM NEC
;
; VIDEO DISPLAY DATA AREA
;
CRT_MODE	db	?	; 449h: CURRENT CRT MODE
CRT_COLS	dw	?	; 44Ah: NUMBER OF COLUMNS ON SCREEN
CRT_LEN		dw	?	; 44Ch: LENGTH OF REGEN IN BYTES
CRT_START	dw	?	; 44Eh: STARTING ADDRESS IN REGEN BUFFER
CURSOR_POSN	dw	8 DUP(?); 450h: CURSOR FOR EACH OF UP TO 8 PAGES
CURSOR_MODE	dw	?	; 460h: CURRENT CURSOR MODE SETTING
ACTIVE_PAGE	db	?	; 462h: CURRENT PAGE BEING DISPLAYED
ADDR_6845	dw	?	; 463h: BASE ADDRESS FOR ACTIVE DISPLAY CARD
CRT_MODE_SET	db	?	; 465h: CURRENT SETTING OF THE 3X8 REGISTER
CRT_PALLETTE	db	?	; 466h: CURRENT PALLETTE SETTING COLOR CARD
;
; CASSETTE DATA AREA
;
EDGE_CNT	dw	?	; 467h: PC: TIME COUNT AT DATA EDGE (word)
CRC_REG		dw	?	; 469h: PC: CRC REGISTER (word)
LAST_VAL	db	?	; 46Bh: PC: LAST INPUT VALUE (byte)
;
; TIMER DATA AREA
;
TIMER_LOW	dw	?	; 46Ch: LOW WORD OF TIMER COUNT
TIMER_HIGH	dw	?	; 46Eh: HIGH WORD OF TIMER COUNT
TIMER_OFL	db	?	; 470h: TIMER HAS ROLLED OVER SINCE LAST READ
;
; SYSTEM DATA AREA
;
BIOS_BREAK	db	?	; 471h: BIT 7=1 IF BREAK KEY HAS BEEN DEPRESSED
RESET_FLAG	dw	?	; 472h: RESET_WARM IF KEYBOARD RESET UNDERWAY
RESET_WARM	equ	1234h	; RESET_FLAG value: POST skips its memory tests
;
; RESET_FLAG marks the traditional end of the RBDA, as defined by the IBM PC.
; We'll add future definitions below, mostly out of "historical" interest.
;
		db	13h DUP(?)
EGA_MISC_INFO	db	?	; 487h: bit 0=cursor emulation, etc.
EGA_MISC_INFO2	db	?	; 488h: EGA DIP switches and feature bits
VGA_FLAGS	db	?	; 489h: bit 0=VGA active, etc.
		db    	76h DUP(?)
;
; Define BASIC-DOS low memory usage, starting at offset 500h.
;
; Unfortunately, there's a byte at 500h (STATUS_BYTE) used by the ROM BIOS
; PRINT_SCREEN function.  There was also a DOS convention for using the byte
; at 504h to indicate whether the diskette drive in a single-drive system was
; operating as "logical drive" A (00h) or drive B (01h).

; Apparently the ROM BASIC can use bytes from 510h through 51Dh (or maybe
; through 521h); we play it safe and assume the latter.
;
; Some DOS boot sectors would read the first directory sector into 500h,
; which would result in the starting clusters of IO.SYS and MSDOS.SYS residing
; in 51Ah and 53Ah, respectively.  Our boot sector does read root directory
; sectors into low memory, but at 770h, not 500h, and no assumptions are made
; about directory entries or starting clusters.
;
; Other boot sectors would create an 11-byte copy of the BIOS Diskette
; Parameters Table (DPT) at 522h.  Updating the DPT as early as possible with
; faster values is useful, so we do the same.
;
		db	1 dup (?)	; 500h: reserved (STATUS_BYTE)
HDD_UNITS	db	?		; 501h: # hard disk volumes
HDD_SEG		dw	?		; 502h: HDD driver header segment
LOGICAL_DRIVE	db	?		; 504h: (00h for A: or 01h for B:)
FDD_UNITS	db	?		; 505h: # floppy drives
FDD_DEVICE	dd	?		; 506h: FDD driver header
DD_LIST		dd	?		; 50Ah: head of device driver list
CLOCK_DEVICE	dd	?		; 50Eh: CLOCK driver header
CPU_TYPE	db	?		; 512h: CPUTYPE_* (see cpu.inc)
CPU_HWTYPE	db	?		; 513h: the processor's own CPUTYPE_*
CPU_ARENA	dd	?		; 514h: CPU arena (see cpu.inc)
HOT_KEY		db	?		; 518h: HOTKEY= character (0 if none)
CDD_UNITS	db	?		; 519h: # CD-ROM drives
CDD_SEG		dw	?		; 51Ah: CDD driver header segment
DOS_CPU		db	?		; 51Ch: CPUTYPE_80386 for BDOS32
		db	5 dup (?)	; 51Dh: reserved
DPT_ACTIVE	DPT	<>		; 522h: active DPT
BOOT_KEY	dw	?		; 52Dh: set by boot sector
		db	1 dup (?)	; 52Fh: paragraph padding
		db	DDINT_LEN dup (?) ; 530h: DDINT entry points (above)
;
; We move the boot sector from BOOT_SECTOR to FAT_SECTOR.
;
BOOT_SECTOR	equ	7C00h
BOOT_SECTOR_LO	equ	560h
FAT_BUFHDR	BUFHDR	<>		; 550h
FAT_SECTOR	db	512 dup (?)	; 560h
	ASSERT	<FAT_SECTOR - RS232_BASE>,EQ,<BOOT_SECTOR_LO - BIOS_DATA>

DIR_BUFHDR	BUFHDR	<>		; 760h
DIR_SECTOR_OFF	equ	770h
DIR_SECTOR	db	512 dup (?)	; 770h
	ASSERT	<DIR_SECTOR - RS232_BASE>,EQ,<DIR_SECTOR_OFF - BIOS_DATA>

BIOS_END	label	byte		; 970h

BIOS		ends
