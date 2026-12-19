;
; BASIC-DOS Operating System Interfaces
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;
; To save MASM symbol space, parts of this file are optional: modules that call
; DOS (including through the DOSUTIL, PRINTF, or DPRINTF macros) must define
; DOSFUNC to get the INT 21h and INT 2Bh function numbers, modules that use
; the PSP, EPB, SPB, EXE header, or COMDATA/COMHEAP must define DOSPSP (and
; DOSNE, too, for the NE header), modules that use the full or extended FCBs
; must define DOSFCB, and modules that use the FFB must define DOSFFB.
;

;
; DOS interrupt vector table (IVT) usage
;
INT_DOSTERM	equ	20h	; terminate program
INT_DOSFUNC	equ	21h	; DOS function interface
INT_DOSEXIT	equ	22h	; exit return address
INT_DOSCTRLC	equ	23h	; CTRL-C notification address
INT_DOSERROR	equ	24h	; critical error notification address
INT_DISKREAD	equ	25h	; absolute disk read (not supported)
INT_DISKWRITE	equ	26h	; absolute disk write (not supported)
INT_DOSTSR	equ	27h	; terminate-and-stay-resident (V86 only)
INT_DOSIDLE	equ	28h	; idle notification (V86 only)
INT_FASTCON	equ	29h	; fast console I/O (VKD, else dos_fastcon)
INT_DOSNET	equ	2Ah	; network check (not supported)
INT_DOSUTIL	equ	2Bh	; DOS utility interface
INT_DOSRES1	equ	2Ch	; reserved
INT_DOSRES2	equ	2Dh	; reserved
INT_DOSCMD	equ	2Eh	; COMMAND.COM operation (not supported)
INT_DOSMULTI	equ	2Fh	; multiplex function interface (not supported)
INT_DOSCALL5	equ	30h	; vector w/FAR JMP (overwrites vector 31h, too)

	IFDEF	DOSFUNC
;
; INT_DOSFUNC functions
;
DOS_PSP_TERM	equ	00h	; same function as INT 20h
DOS_TTY_ECHO	equ	01h	; read char (AL) from CON and echo
DOS_TTY_WRITE	equ	02h	; write char (DL) to CON
DOS_AUX_READ	equ	03h	; read char (AL) from AUX
DOS_AUX_WRITE	equ	04h	; write char (DL) to AUX
DOS_PRN_WRITE	equ	05h	; write char (DL) to PRN
DOS_TTY_IO	equ	06h	; read (AL) from CON or write (DL) to CON
DOS_TTY_IN	equ	07h	; read char (AL) from CON
DOS_TTY_READ	equ	08h	; read char (AL) from CON; checks CTRLC
DOS_TTY_PRINT	equ	09h	; write string (DS:DX) to CON
DOS_TTY_INPUT	equ	0Ah	; read line (DS:DX) from CON
DOS_TTY_STATUS	equ	0Bh	; get CON status (AL = 0 if nothing, or FFh)
DOS_TTY_FLUSH	equ	0Ch	; flush and invoke 01h, 06h, 07h, 08h, or 0Ah
DOS_DSK_RESET	equ	0Dh	; disk reset
DOS_DSK_SETDRV	equ	0Eh	; set current drive (DL), return # drives (AL)
DOS_FCB_OPEN	equ	0Fh	; open FCB (DS:DX)
DOS_FCB_CLOSE	equ	10h	; close FCB (DS:DX)
DOS_FCB_FFIRST	equ	11h	; find first FCB (DS:DX)
DOS_FCB_FNEXT	equ	12h	; find next FCB (DS:DX)
DOS_FCB_DELETE	equ	13h	; delete matching files (DS:DX)
DOS_FCB_SREAD	equ	14h	; read sequential record for FCB (DS:DX)
DOS_FCB_SWRITE	equ	15h	; write sequential FCB record (DS:DX)
DOS_FCB_CREATE	equ	16h	; create FCB (DS:DX)
DOS_FCB_RENAME	equ	17h	; rename matching files (DS:DX)
DOS_DSK_GETDRV	equ	19h	; get current drive (AL)
DOS_DSK_SETDTA	equ	1Ah	; set DTA (DS:DX)
DOS_FCB_RREAD	equ	21h	; read random record for FCB (DS:DX)
DOS_FCB_RWRITE	equ	22h	; write random FCB record (DS:DX)
DOS_FCB_SIZE	equ	23h	; get size in FCB records (DS:DX)
DOS_FCB_SETREL	equ	24h	; set relative record for FCB (DS:DX)
DOS_MSC_SETVEC	equ	25h	; set vector (AL) to addr (DS:DX)
DOS_PSP_COPY	equ	26h	; copy PSP to segment (DX)
DOS_FCB_RBREAD	equ	27h	; read (CX) records for FCB (DS:DX)
DOS_FCB_RBWRITE	equ	28h	; write (CX) FCB records (DS:DX)
DOS_FCB_PARSE	equ	29h	; parse filespec (DS:SI) into FCB (ES:DI)
DOS_MSC_GETDATE	equ	2Ah	; get date (CX=year, DH=mon, DL=day, AL=wkday)
DOS_MSC_SETDATE	equ	2Bh	; set date (CX=year, DH=mon, DL=day)
DOS_MSC_GETTIME	equ	2Ch	; get time (CH=hour, CL=min, DH=sec, DL=1/100s)
DOS_MSC_SETTIME	equ	2Dh	; set time (CH=hour, CL=min, DH=sec, DL=1/100s)
DOS_DSK_GETDTA	equ	2Fh	; get DTA (ES:BX)
DOS_MSC_GETVER	equ	30h	; get version (AL,AH,BH,BL,CX)
DOS_DSK_GETDPB	equ	32h	; get DPB (DS:BX, AL=FFh if invalid drive)
DOS_MSC_CTRLC	equ	33h	; get/set CTRLC state
CTRLC_SETSIGS	equ	2	; DOS_MSC_CTRLC AL: exception signals (DL)
CTRLC_SIGNAL	equ	0FFh	; AH for a CTRLC handler's exception signal
DOS_MSC_GETVEC	equ	35h	; get vector (AL) addr (ES:BX)
DOS_DSK_GETINFO	equ	36h	; get disk info; eg, available clusters (BX)
DOS_MSC_GETSWC	equ   3700h	; get switch char (DL) (undocumented)
DOS_MSC_GETPCH	equ   3704h	; get path char (DL), system drive (DH)
DOS_DSK_MKDIR	equ	39h	; create directory (DS:DX)
DOS_DSK_RMDIR	equ	3Ah	; remove directory (DS:DX)
DOS_DSK_CHDIR	equ	3Bh	; change current directory (DS:DX)
DOS_HDL_CREATE	equ	3Ch	; return handle for new file (DS:DX)
DOS_HDL_OPEN	equ	3Dh	; return handle for device/file (DS:DX)
DOS_HDL_OPENRO	equ   3D00h	; return handle with R/O access
DOS_HDL_OPENWO	equ   3D01h	; return handle with W/O access
DOS_HDL_OPENRW	equ   3D02h	; return handle with R/W access
DOS_HDL_CLOSE	equ	3Eh	; close handle (BX)
DOS_HDL_READ	equ	3Fh	; read (CX) bytes at (DS:DX) with handle (BX)
DOS_HDL_WRITE	equ	40h	; write (CX) bytes at (DS:DX) with handle (BX)
DOS_DSK_DELETE	equ	41h	; delete file (DS:DX)
DOS_DSK_DELNF	equ   4101h	; delete w/o flushing if CX = SIG_BASICDOS
DOS_HDL_SEEK	equ	42h	; seek to (CX:DX) w/method (AL) and handle (BX)
DOS_HDL_SEEKBEG	equ   4200h	; seek from beginning
DOS_HDL_SEEKCUR	equ   4201h	; seek from current position
DOS_HDL_SEEKEND	equ   4202h	; seek from end
DOS_DSK_GETATTR	equ   4300h	; get attributes (CX) of file (DS:DX)
DOS_DSK_SETATTR	equ   4301h	; set attributes (CX) of file (DS:DX)
DOS_HDL_IOCTL	equ   	44h	; send device request (AL) for handle (BX)
DOS_HDL_DUP	equ	45h	; duplicate handle (BX) (returns handle AX)
DOS_DSK_GETCWD	equ	47h	; get current dir of drive (DL) at (DS:SI)
DOS_MEM_ALLOC	equ	48h	; allocate (BX) paras (returns segment AX)
DOS_MEM_FREE	equ	49h	; free segment (ES)
DOS_MEM_REALLOC	equ	4Ah	; reallocate size of segment (ES) to paras (BX)
DOS_PSP_EXEC	equ   4B00h	; load program (DS:DX) with EPB (ES:BX)
DOS_PSP_EXEC1	equ   4B01h	; load program w/o starting (undocumented)
DOS_PSP_EXEC2	equ   4B02h	; start program (BASIC-DOS only)
DOS_PSP_EXEC3	equ   4B03h	; load overlay (DS:DX) with params (ES:BX)
DOS_PSP_EXEC6	equ   4B06h	; EXEC1, then (CH) more (BASIC-DOS only)
DOS_PSP_RETURN	equ	4Ch	; return to caller with exit code (AL)
DOS_PSP_RETCODE	equ	4Dh	; return exit code (AL) and exit type (AH)
DOS_DSK_FFIRST	equ	4Eh	; find first filespec (DS:DX) with attr (CX)
DOS_DSK_FNEXT	equ	4Fh	; find next filespec (DTA)
DOS_PSP_SET	equ	50h	; set current PSP (BX) (undocumented)
DOS_PSP_GET	equ	51h	; get current PSP (BX) (undocumented)
DOS_MSC_GETVARS	equ	52h	; get variables pointer (ES:BX) (undocumented)
DOS_PSP_CREATE	equ	55h	; create PSP in segment (DX) (undocumented)
DOS_DSK_RENAME	equ	56h	; rename file (DS:DX) to (ES:DI)
DOS_HDL_GETTIME	equ   5700h	; get time (CX) and date (DX) of handle (BX)
DOS_HDL_SETTIME	equ   5701h	; set time (CX) and date (DX) of handle (BX)

;
; INT_DOSUTIL functions
;
DOS_UTL_STRLEN	equ	00h	; return string (DS:SI) length (AX)
DOS_UTL_STRSTR	equ	01h	; find string (CS:SI) in string (ES:DI)
DOS_UTL_STRUPR	equ	02h	; upper-case string (DS:SI)
DOS_UTL_PRINTF	equ	03h	; printf to console
DOS_UTL_HPRINTF	equ	04h	; printf to SFH (BL), like DOS_UTL_PRINTF
DOS_UTL_DPRINTF	equ	05h	; printf to DEBUG context, if any
DOS_UTL_SPRINTF	equ	06h	; sprintf to buffer (ES:DI)
DOS_UTL_TPRINTF	equ	07h	; printf (DS:BX) to console, typed parameters
DOS_UTL_ITOA	equ	08h	; convert number (DX:SI) to string (ES:DI)
DOS_UTL_ATOI16	equ	09h	; convert string (DS:SI) to 16-bit int (AX)
DOS_UTL_ATOI32	equ	0Ah	; convert string (DS:SI) to 32-bit int (DX:AX)
DOS_UTL_ATOI32D	equ	0Bh	; convert decimal string to 32-bit int (DX:AX)
DOS_UTL_TOKEN1	equ	0Ch	; tokenize string (DS:SI) using generic syntax
DOS_UTL_TOKEN2	equ	0Dh	; tokenize string (DS:SI) using BASIC syntax
DOS_UTL_TOKID	equ	0Eh	; convert string (DS:SI) into token ID (AX)
DOS_UTL_PARSESW	equ	0Fh	; parse TOKBUF (ES:DI) for switches
DOS_UTL_GETDEV	equ	10h	; get DDH (ES:DI) for device (DS:DX)
DOS_UTL_GETCSN	equ	11h	; get current session number (CL)
DOS_UTL_QRYSCB	equ	12h	; query session (CL), or -1: system (SYSINFO)
DOS_UTL_LOAD	equ	13h	; load program (SPB at ES:BX) into a session
DOS_UTL_START	equ	14h	; start session (CL)
DOS_UTL_STOP	equ	15h	; stop session (CL)
DOS_UTL_END	equ	16h	; end session (CL)
DOS_UTL_WAITEND	equ	17h	; wait for session to end (CL)
DOS_UTL_YIELD	equ	18h	; yield
DOS_UTL_SLEEP	equ	19h	; sleep (CX:DX) milliseconds
DOS_UTL_WAIT	equ	1Ah	; wait on ID (DX:DI) until end wait
DOS_UTL_ENDWAIT	equ	1Bh	; end wait on ID (DX:DI)
DOS_UTL_HOTKEY	equ	1Ch	; CON detected hotkey (DL) (eg, CTRLC, CTRLP)
DOS_UTL_LOCK	equ	1Dh	; lock current session
DOS_UTL_UNLOCK	equ	1Eh	; unlock current session
DOS_UTL_QRYMEM	equ	1Fh	; query memory block N (CX) of type (DL)
DOS_UTL_TERM	equ	20h	; terminate with exit code (DL) and type (DH)
DOS_UTL_RESTART	equ	21h	; restart ("reboot") the system
DOS_UTL_GETDATE	equ	22h	; get "packed" date (AX), or AL=1: RTC date?
DOS_UTL_GETTIME	equ	23h	; get time (AX) in "packed" format (or ticks)
DOS_UTL_INCDATE	equ	24h	; increment date (CX=year, DH=month, DL=day)
DOS_UTL_EDITLN	equ	25h	; edit line (DS:DX)
DOS_UTL_SOUND	equ	26h	; sound (DX = PIT divisor) for CX ticks
DOS_UTL_ALIAS	equ	27h	; code alias (AX) of block (BX) (or reverse)
DOS_UTL_MAPSEG	equ	28h	; selector (AX) for real-mode segment (BX)
DOS_UTL_HDLCTL	equ	(DOS_HDL_IOCTL + 80h)

;
; DOS_UTL_QRYSCB with CL = -1 fills this structure (at ES:DI) with facts
; about the system, so that a program needn't find them in DOS's tables, the
; BIOS data area, or CPU (which a ring 3 program can't call).
;
SYSINFO		struc
SI_MEMSIZE	dw	?	; 00h: total memory (in Kb)
SI_BUFFERS	dw	?	; 02h: # of buffers (BUFFERS=)
SI_FILES	dw	?	; 04h: # of files (FILES=)
SI_SESSIONS	dw	?	; 06h: # of sessions (SESSIONS=)
SI_CPUTYPE	db	?	; 08h: CPUTYPE_* (see CPU_GETINFO)
SI_CPUFLAGS	db	?	; 09h: CPUF_* flags (see CPU_GETINFO)
SI_HOTKEY	db	?	; 0Ah: HOTKEY= character (0 if none)
		db	?	; 0Bh: 1st CD-ROM drive (1 = A:), or 0 if none
SI_SFBREFS	dw	?	; 0Ch: total references to open files
		dw	?	; 0Eh: size of a buffer (with its header)
		dw	?	; 10h: size of an SFB (larger in BASDOS32)
SYSINFO		ends
	ENDIF	; DOSFUNC

;
; File Control Block (FCB)
;
; Only these 4 FCB fields fit in PSP_FCB1 and PSP_FCB2.  FCBF (defined
; below, with DOSFCB) defines the "full" FCB structure.
;
FCB		struc
FCB_DRIVE	db	?	; 00h: set to 1-based drive # on OPEN
FCB_NAME	db     11 dup(?); 01h: upper-cased on OPEN
FCB_CURBLK	dw	?	; 0Ch: set to 0 on OPEN
FCB_RECSIZE	dw	?	; 0Eh: set to 128 on OPEN
FCB		ends

	IFDEF	DOSFCB
FCBF		struc		; the "full" FCB structure
FCBF_FCB	db size FCB dup(?)
FCBF_FILESIZE	dd	?	; 10h: from DIRENT.DIR_SIZE on OPEN
FCBF_DATE	dw	?	; 14h: from DIRENT.DIR_DATE on OPEN
FCBF_TIME	dw	?	; 16h: from DIRENT.DIR_TIME on OPEN
;
; The next 8 bytes are reserved.  PC DOS 2.0 appears to define them as:
;
FCBF_DEVICE	db	?	; 18h: bit 7 set if logical device
FCBF_CLN	dw	?	; 19h: 1st cluster number
FCBF_CLN_REL	dw	?	; 1Bh: relative 0-based cluster number
FCBF_CLN_CUR	dw	?	; 1Dh: current cluster number
FCBF_UNUSED	db	?	; 1Fh
;
; The next two fields are NOT initialized on OPEN.  Set CURREC (along with
; CURBLK) before a sequential read or write, and set RELREC before a random
; read or write.
;
FCBF_CURREC	db	?	; 20h: cur record (0-127; 128 records/block)
FCBF_RELREC	dd	?	; 21h: rel record (3 bytes if RECSIZE >= 64)
FCBF		ends

;
; Extended FCBs are FCBs preceded by the following 7 bytes.
;
FCBEX		struc
FCBEX_FLAG	db	?	; -07h: flag byte containing 0FFh
FCBEX_RESERVED	db	5 dup(?); -06h to -02h
FCBEX_ATTR	db	?	; -01h: file attributes
FCBEX		ends

FCBERR_OK	equ	00h	; read successful
FCBERR_EOF	equ	01h	; EOF, empty record
FCBERR_DTA	equ	02h	; DTA too small
FCBERR_PARTIAL	equ	03h	; EOF, partial record
	ENDIF	; DOSFCB

;
; Modes for DOS_HDL_OPEN
;
MODE_ACC_RO	equ	00h
MODE_ACC_WO	equ	01h
MODE_ACC_RW	equ	02h
MODE_COMPAT	equ	00h
MODE_DENY_RW	equ	10h
MODE_DENY_WR	equ	20h
MODE_DENY_RD	equ	30h
MODE_DENY_NONE	equ	40h
MODE_INHERIT	equ	80h

;
; Methods for DOS_HDL_SEEK
;
SEEK_BEG	equ	0	; or use DOS_HDL_SEEKBEG
SEEK_CUR	equ	1	; or use DOS_HDL_SEEKCUR
SEEK_END	equ	2	; or use DOS_HDL_SEEKEND

;
; Memory Control Block (MCB), which precedes every memory block (see
; DV_MCB_HEAD for the first one)
;
MCB		struc
MCB_SIG		db	?	; 00h: either MCBSIG_NEXT or MCBSIG_LAST
MCB_OWNER	dw	?	; 01h: owner (PSP segment if > 8)
MCB_PARAS	dw	?	; 03h: size of block in paragraphs
MCB_TYPE	db	?	; 05h: MCBTYPE_* (see below)
MCB_RESERVED	dw	?	; 06h
MCB_NAME	db	8 dup(?); 08h: name of process (zero if none)
MCB		ends

MCBSIG_NEXT	equ	4Dh	; 'M'
MCBSIG_LAST	equ	5Ah	; 'Z'

MCBOWNER_NONE	equ	0	; free memory block
MCBOWNER_SYSTEM	equ	0008h	; owned by the system

;
; Memory block types for DOS_MEM_ALLOC (AL), which records the type in the
; block's MCB (MCB_TYPE), so that MEM can describe the block
;
MCBTYPE_NONE	equ	0	; no specified block type
MCBTYPE_ABLK	equ	'A'	; array block
MCBTYPE_CBLK	equ	'C'	; code block
MCBTYPE_EBLK	equ	'E'	; environment block
MCBTYPE_FBLK	equ	'F'	; function block
MCBTYPE_SBLK	equ	'S'	; string block
MCBTYPE_TBLK	equ	'T'	; text block
MCBTYPE_VBLK	equ	'V'	; variable block
MCBTYPE_HIGH	equ	80h	; flag (OR with any type) to allocate from the top

;
; Predefined Process File Table (PFT) numbers
;
STDIN		equ	0
STDOUT		equ	1
STDERR		equ	2
STDAUX		equ	3
STDPRN		equ	4

SFH_NONE	equ	0FFh	; if this SFH is in a PFT entry, it's unused
SCB_NONE	equ	0FFh

;
; Critical error (INT 24h) response codes
;
CRERR_IGNORE	equ	0	; ignore the error
CRERR_RETRY	equ	1	; retry the operation
CRERR_ABORT	equ	2	; abort program via INT 23h
CRERR_FAIL	equ	3	; fail the system call in progress
;
; Critical error (INT 24h) flags passed to the handler in AH
;
CRERR_WRITE	equ	01h	; set if the request was a write
CRERR_AREA	equ	06h	; area: 0 reserved, 2 FAT, 4 directory, 6 data
CRERR_FAILOK	equ	08h	; set if FAIL is allowed
CRERR_RETRYOK	equ	10h	; set if RETRY is allowed
CRERR_IGNOREOK	equ	20h	; set if IGNORE is allowed

;
; Exit types (returned with exit code on DOS_PSP_RETCODE calls)
;
EXTYPE_NORMAL	equ	0	; normal termination
EXTYPE_CTRLC	equ	1	; CTRLC termination
EXTYPE_ERROR	equ	2	; critical error termination
EXTYPE_KEEP	equ	3	; INT 21h AH=31h (keep process; V86 only)
EXTYPE_DVERR	equ	4	; BASIC-DOS: divide error
EXTYPE_OVERR	equ	5	; BASIC-DOS: overflow error
EXTYPE_ABORT	equ	6	; BASIC-DOS: abort session (via CTRL-ALT-DEL)
EXTYPE_FAULT	equ	7	; BASIC-DOS: CPU fault or assertion failure

	IFDEF	DOSFFB
;
; Find File Block (FFB)
;
FFB		struc
FFB_DRIVE	db	?	; 00h: drive #
FFB_SATTR	db	?	; 01h: search attributes
FFB_FILESPEC	db    11 dup (?); 02h: filespec
FFB_DIRCLN	dw	?	; 0Dh: directory (1st cluster) to search
FFB_RESERVED	db     4 dup (?); 0Fh: reserved
FFB_DIRNUM	dw	?	; 13h: DIRENT #
FFB_ATTR	db	?	; 15h: file attr
FFB_TIME	dw	?	; 16h: file time
FFB_DATE	dw	?	; 18h: file date
FFB_SIZE	dd	?	; 1Ah: file size
FFB_NAME	db    13 dup (?); 1Eh: file name (null-terminated)
FFB		ends		; 2Bh
	ENDIF	; DOSFFB

;
; DOS_MSC_GETVARS return structure
;
DOSVARS		struc
DV_MCB_HEAD	dw	?	; -02h: first memory segment
DV_MEM_SIZE	dw	?	;  00h: total memory (in Kb)
DV_BPB_TABLE	dd	?	;  02h: offset, limit of BPBs
DV_SFB_TABLE	dd	?	;  06h: offset, limit of SFBs
DV_SCB_TABLE	dd	?	;  0Ah: offset, limit of SCBs
DV_CDIR_TABLE	dd	?	;  0Eh: offset, limit of current dirs
DV_DD_LIST	dd	?	;  12h: head of device driver list
DOSVARS		ends

;
; DOS error codes (not to be confused with device error codes), which are all
; the codes that BASIC-DOS returns; for the critical error codes (ERR_WRPROTECT
; through ERR_GENFAIL), an INT 24h handler's error code (DI) is the DOS error
; code minus ERR_WRPROTECT (see dev_request and dev_error).
;
ERR_INVALID	equ	1	; invalid function
ERR_NOFILE	equ	2	; file not found
ERR_NOPATH	equ	3	; path not found
ERR_NOHANDLE	equ	4	; out of handles
ERR_ACCDENIED	equ	5	; access denied
ERR_BADHANDLE	equ	6	; invalid handle
ERR_BADMCB	equ	7	; invalid MCB
ERR_NOMEMORY	equ	8	; out of memory
ERR_BADADDR	equ	9	; invalid memory segment
ERR_BADFORMAT	equ	11	; invalid format (eg, DEVICE= driver)
ERR_BADDRIVE	equ	15	; invalid drive
ERR_CURDIR	equ	16	; attempt to remove current directory
ERR_NOTSAME	equ	17	; not same device
ERR_WRPROTECT	equ	19	; write-protected disk
ERR_BADUNIT	equ	20	; unknown unit
ERR_NOTREADY	equ	21	; drive not ready (see dev_request)
ERR_BADCMD	equ	22	; unknown command
ERR_CRC		equ	23	; data error (CRC)
ERR_SEEK	equ	25	; seek error
ERR_BADMEDIA	equ	26	; unknown media type
ERR_NOSECTOR	equ	27	; sector not found
ERR_NOPAPER	equ	28	; printer out of paper
ERR_WRFAULT	equ	29	; write fault
ERR_RDFAULT	equ	30	; read fault
ERR_GENFAIL	equ	31	; general failure
ERR_SHARE	equ	32	; sharing violation
ERR_DISKFULL	equ	39	; disk full

ERR_BADSESSION	equ	40	; invalid session
ERR_NOSESSION	equ	41	; out of sessions
ERR_BADMODE	equ	42	; real-mode program (in protected mode)
;
; ERR_USAGE isn't a DOS error: it's the exit code of a command whose arguments
; are invalid, so that COMMAND displays the command's usage (see cmdUsage).
; It's outside the range of DOS errors and of Microsoft BASIC's error numbers
; (BERR_* in cmd.inc, which a BAS utility's END uses as its exit code, and
; where BERR_USAGE is the same value).
;
ERR_USAGE	equ	80	; usage error

	IFDEF	DOSPSP
;
; Program Segment Prefix (PSP)
;
PSP		struc
PSP_TERMCALL	dw	?	; 00h: INT 20h terminate call
PSP_PARAS	dw	?	; 02h: paragraphs available
PSP_SCB		db	?	; 04h: BASIC-DOS: session #
PSP_CALL5	db	?	; 05h: far call (9Ah)
PSP_SIZE	dw	?	; 06h: size of PSP segment
PSP_FCSEG	dw	?	; 08h: far call segment
PSP_EXIT	dd	?	; 0Ah: original INT 22h vector
PSP_CTRLC	dd	?	; 0Eh: original INT 23h vector
PSP_ERROR	dd	?	; 12h: original INT 24h vector
PSP_PARENT	dw	?	; 16h: PSP of parent (zero if none)
PSP_PFT		db     20 dup(?); 18h: Process File Table
PSP_ENVSEG	dw	?	; 2Ch
PSP_STACK	dd	?	; 2Eh: BASIC-DOS: last program stack ptr
PSP_HDLFREE	dw	?	; 32h: DOS handle count (see psp_stdfix)
PSP_HDLPTR	dd	?	; 34h: initially 0FFFF:0018h
PSP_FPUTBL	dd	?	; 38h: BASIC-DOS: for the program's FPUTBL ptr
PSP_DTAPREV	dd	?	; 3Ch: BASIC-DOS: prev DTA (restored on return)
PSP_START	dd	?	; 40h: BASIC-DOS: initial program address
PSP_CODESIZE	dw	?	; 44h: BASIC-DOS: code size (see COMHEAP)
PSP_CHECKSUM	dw	?	; 46h: BASIC-DOS: code checksum (see COMHEAP)
PSP_HEAPSIZE	dw	?	; 48h: BASIC-DOS: heap size (see COMHEAP)
PSP_HEAP	dw	?	; 4Ah: BASIC-DOS: heap offset (see COMHEAP)
PSP_SIGNALS	db	?	; 4Ch: BASIC-DOS: exception signals (see 33h)
PSP_BASIC	db	?	; 4Dh: BASIC-DOS: set while running FCB1's BAS
PSP_EXCODE	db	?	; 4Eh: BASIC-DOS: exit code, if any
PSP_EXTYPE	db	?	; 4Fh: BASIC-DOS: exit type (see EXTYPE_*)
PSP_DOSCALL	db	3 dup(?); 50h: INT 21h/RETF
PSP_RAWKEYS	db	?	; 53h: BASIC-DOS: non-zero if raw keys enabled
PSP_SHELL	db	?	; 54h: BASIC-DOS: non-zero in a SHELL
PSP_MODE	db	?	; 55h: BASIC-DOS: CPU mode (see PSPMODE_*)
PSP_DIGITS	dw	?	; 56h: digit switches (see DOS_UTL_PARSESW)
PSP_LETTERS	dd	?	; 58h: letters switches (see DOS_UTL_PARSESW)
PSP_FCB1	db     16 dup(?); 5Ch
PSP_FCB2	db     16 dup(?); 6Ch
		db	4 dup(?); 7Ch
PSP_CMDTAIL	db    128 dup(?); 80h: length byte, command tail, CHR_RETURN
PSP		ends

PSP_DTA		equ	PSP_CMDTAIL

;
; The CPU mode that a program runs in (PSP_MODE), which never changes: DOS
; sets it in every PSP it creates, and V86.COM in every PSP it creates for
; its V86 machine.
;
PSPMODE_REAL	equ	0	; real mode
PSPMODE_PROT	equ	1	; protected mode
PSPMODE_V86	equ	2	; V86 mode

;
; Exec Parameter Block (EPB)
;
EPB		struc
EPB_ENVSEG	dw	?	; 00h: seg of environment (0 to copy parent)
EPB_CMDTAIL	dd	?	; 02h: pointer to well-formed command tail
EPB_FCB1	dd	?	; 06h: pointer to FCB for PSP_FCB1
EPB_FCB2	dd	?	; 0Ah: pointer to FCB for PSP_FCB2
EPB_INIT_SP	dd	?	; 0Eh: init SS:SP (returned by DOS_PSP_EXEC1)
EPB_INIT_IP	dd	?	; 12h: init CS:IP (returned by DOS_PSP_EXEC1)
EPB		ends		; 16h

;
; Session Parameter Block (SPB)
;
SPB		struc
SPB_ENVSEG	dw	?	; 00h: seg of environment (0 to copy caller)
SPB_CMDLINE	dd	?	; 02h: pointer to command line (NOT just tail)
SPB_SFHIN	db	?	; 06h: SFH for STDIN  (SFH_NONE for default)
SPB_SFHOUT	db	?	; 07h: SFH for STDOUT (SFH_NONE for default)
SPB_SFHERR	db	?	; 08h: SFH for STDERR (SFH_NONE for default)
SPB_SFHAUX	db	?	; 09h: SFH for STDAUX (SFH_NONE for default)
SPB_SFHPRN	db	?	; 0Ah: SFH for STDPRN (SFH_NONE for default)
		db	?	; 0Bh: padding
SPB		ends		; 0Ch

;
; EXE File Header
;
EXEHDR		struc
EXE_SIG		dw	?	; 00h: SIG_EXE
EXE_NBLAST	dw	?	; 02h: # bytes in last block (0 if full)
EXE_NBLOCKS	dw	?	; 04h: # blocks of EXE file data
EXE_NRELOCS	dw	?	; 06h: # relocation entries
EXE_PARASHDR	dw	?	; 08h: # header paras (includes reloc entries)
EXE_PARASMIN	dw	?	; 0Ah: # paras minimum additional
EXE_PARASMAX	dw	?	; 0Ch: # paras maximum additional
EXE_STACK_SEG	dw	?	; 0Eh: initial SS value
EXE_STACK_OFF	dw	?	; 10h: initial SP value
EXE_CHECKSUM	dw	?	; 12h: checksum of all words in file
EXE_START_OFF	dw	?	; 14h: initial IP value
EXE_START_SEG	dw	?	; 16h: initial CS value
EXE_OFFRELOC	dw	?	; 18h: offset of first relocation entry
EXE_OVERLAY	dw	?	; 1Ah: 0 for main program
EXEHDR		ends

SIG_EXE		equ	5A4Dh	; "MZ"

	IFDEF	DOSNE
;
; NE ("new executable") File Header, which follows an MS-DOS program (its
; "stub") in the file: an EXE header whose EXE_OFFRELOC is at least 40h has
; the NE header's file offset (a dword) at EXE_NEHDR.  The kernel loads only
; NE programs with NEF_PROTMODE set (and OS/2 programs; see NEOS_OS2), in
; protected mode (see load_ne), along
; with the libraries (modules with NEF_LIBRARY set, too) that they import
; functions from.
;
EXE_NEHDR	equ	3Ch	; dword: file offset of the NE header

NEHDR		struc
NE_SIG		dw	?	; 00h: SIG_NE
NE_LINKVER	dw	?	; 02h: linker version
NE_ENTTAB	dw	?	; 04h: offset of entry table
NE_ENTLEN	dw	?	; 06h: length of entry table
NE_CRC		dd	?	; 08h: file CRC
NE_FLAGS	dw	?	; 0Ch: NEF_* flags
NE_AUTODATA	dw	?	; 0Eh: automatic data segment # (DGROUP)
NE_HEAP		dw	?	; 10h: heap size (added to DGROUP)
NE_STACK	dw	?	; 12h: stack size (added to DGROUP)
NE_START	dd	?	; 14h: initial CS:IP (segment #:offset)
NE_STACKPTR	dd	?	; 18h: initial SS:SP (segment #:offset)
NE_NSEGS	dw	?	; 1Ch: # of segment table entries (NESEG)
NE_NMODS	dw	?	; 1Eh: # of module references (imports)
		dw	?	; 20h: size of nonresident name table
NE_SEGTAB	dw	?	; 22h: offset of segment table
		dw	?	; 24h: offset of resource table
		dw	?	; 26h: offset of resident name table
NE_MODTAB	dw	?	; 28h: offset of module reference table
NE_IMPTAB	dw	?	; 2Ah: offset of imported name table
		dd	?	; 2Ch: file offset of nonresident name table
		dw	?	; 30h: # of moveable entry points
NE_SHIFT	dw	?	; 32h: segment alignment shift (0 means 9)
		dw	?	; 34h: # of resource segments
NE_OS		db	?	; 36h: target operating system (NEOS_*)
		db	?	; 37h: other flags
		dw	4 dup(?); 38h: (fast-load area and Windows version)
NEHDR		ends		; 40h

SIG_NE		equ	454Eh	; "NE"
;
; LE ("linear executable") File Header: a 32-bit program for a flat address
; space, whose header is where an NE header would be.  It has an object table
; (LEO_LEN bytes for each object), an object page map (4 bytes for each of an
; object's pages), and a fixup page table (a dword for each page in the file,
; and one more), with each page's offset in the fixup records.  The kernel
; loads them in protected mode, on an 80386 (see load_le).
;
SIG_LE		equ	454Ch	; "LE"
LEH_ORDER	equ	02h	; word: byte and word order (0)
LEH_PAGES	equ	14h	; dword: # of pages in the file
LEH_EIPOBJ	equ	18h	; dword: entry point's object #, then offset
LEH_ESPOBJ	equ	20h	; dword: stack pointer's object #, then offset
LEH_PAGESIZE	equ	28h	; dword: page size
LEH_LASTPAGE	equ	2Ch	; dword: bytes in the file's last page
LEH_OBJTAB	equ	40h	; dword: offset of the object table
LEH_NOBJ	equ	44h	; dword: # of objects
LEH_PAGEMAP	equ	48h	; dword: offset of the object page map
LEH_FIXPAGE	equ	68h	; dword: offset of the fixup page table
LEH_FIXREC	equ	6Ch	; dword: offset of the fixup records
LEH_DATA	equ	80h	; dword: file offset of the pages
LEH_LEN		equ	84h	; (all of the header that load_le reads)
LEO_SIZE	equ	00h	; dword: the object's size
LEO_BASE	equ	04h	; dword: its address
LEO_MAPIDX	equ	0Ch	; dword: its first page map entry (from 1)
LEO_NPAGES	equ	10h	; dword: # of page map entries
LEO_LEN		equ	18h

NEF_MULTIDATA	equ	0002h	; DGROUP for each session (see ne_inst)
NEF_PROTMODE	equ	0008h	; protected mode only
NEF_SELFLOAD	equ	0800h	; self-loading (not supported)
NEF_ERRORS	equ	2000h	; the linker reported errors
NEF_LIBRARY	equ	8000h	; library module (eg, DOSCALLS.DLL)

NEOS_OS2	equ	1	; NE_OS: an OS/2 module (see load_ne)

;
; NE Segment Table Entry, followed in the file (if NESF_RELOCS is set) by
; the segment's data, a word with the # of relocation records, and then the
; records (NEREL).
;
NESEG		struc
NES_SECTOR	dw	?	; 00h: file offset of data (in alignment units)
NES_LENGTH	dw	?	; 02h: length of data in file (0 means 64K)
NES_FLAGS	dw	?	; 04h: NESF_* flags
NES_SIZE	dw	?	; 06h: allocation size (0 means 64K)
NESEG		ends

NESF_DATA	equ	0001h	; data segment (otherwise code)
NESF_ITERATED	equ	0008h	; iterated data (not supported)
NESF_MOVEABLE	equ	0010h	; moveable (loaded like a fixed one)
NESF_RELOCS	equ	0100h	; relocation records follow the data
NESF_DPL	equ	0C00h	; the segment's DPL (in bits 11-10)
NESF_IOPL	equ	0800h	; NESF_DPL of an IOPL segment (see ne_sel)

;
; NE Relocation Record: a target (for an internal reference, a segment #
; and offset; for a function imported by ordinal, a module reference # and
; the ordinal) to store at the source (an offset in the segment): unless
; NERF_ADDITIVE is set, the source contains the offset of the next source
; for the same target, and so on, until FFFFh.
;
; A module reference is a word: the offset, in the imported name table, of
; a library's module name (a length byte and the name), which is also the
; name of its file (eg, DOSCALLS is DOSCALLS.DLL).  The library's entry table
; gives each ordinal's segment # and offset, in bundles of consecutive
; ordinals (the first is 1): a count (0 ends the table) and a type (0 if the
; ordinals are unused; otherwise a segment #, or FFh for moveable entries),
; and then, unless they're unused, 3 bytes for each ordinal: NEEF_* flags and
; the offset (or 6 for a moveable entry: NEEF_* flags, an INT 3Fh, a segment
; #, and the offset).
;
NEREL		struc
NER_TYPE	db	?	; 00h: NERT_* source type
NER_FLAGS	db	?	; 01h: NERF_* flags
NER_SOURCE	dw	?	; 02h: offset of the (first) source
NER_SEG		dw	?	; 04h: target segment # (or module ref. #)
NER_OFFSET	dw	?	; 06h: target offset (or ordinal)
NEREL		ends

NERT_SEL	equ	2	; 16-bit selector
NERT_FAR	equ	3	; 32-bit pointer (offset and selector)
NERT_OFF	equ	5	; 16-bit offset

NERF_TARGET	equ	03h	; target type (0 for an internal reference)
NERF_ORDINAL	equ	01h	; target type for a function's ordinal
NERF_ADDITIVE	equ	04h	; add the target offset to the source

NEEF_EXPORTED	equ	01h	; entry table flag: the entry is exported
NEEF_GATE	equ	04h	; in memory: the offset is a call gate (see ne_imp)
NEEF_WORDS	equ	0F8h	; parameter words to copy to an IOPL segment
	ENDIF	; DOSNE

	ENDIF	; DOSPSP

;
; SIG_BASICDOS identifies BASIC-DOS: DOS_MSC_GETVER returns it in BX, and it
; ends every COMDATA structure (see below).
;
SIG_BASICDOS	equ	'DB'	; BASIC-DOS signature word ("BD")

;
; The COMDATA definitions are also available by themselves, to COM programs
; that define DOSHEAP instead of DOSPSP (eg, DEBUG.COM, which can't afford
; the PSP definitions).
;
	IFDEF	DOSPSP
	DOSHEAP	equ 1
	ENDIF

	IFDEF	DOSHEAP
;
; MINHEAP is the minimum number of bytes we allocate for a COM binary, on
; top of the actual file size.  This is important, because unlike PC DOS,
; we don't allocate all available memory to a program when it's loaded and
; hope the program will shrink its footprint later.  However, a COM binary
; without COMDATA (see below) gets at least half of the available memory.
;
; In addition, if a COM binary contains a COMDATA structure at the end of
; the image, it can specify its own minimum heap size.  Currently, any value
; smaller than MINHEAP is ignored.  Use the COMHEAP macro to create the
; COMDATA structure.  Dynamically allocated heap space is zero-initialized.
;
; The program's initial stack will always be at the top of "heap", or at the
; top of the program's first 64Kb, whichever is lower.
;
; The COMHEAP macro also allows a COM file to define a range of shared code
; starting at offset 100h; every copy of the program will still have its own
; memory segment in DS, ES, and SS, but only the first copy will have the same
; CS.  Successive copies will contain only the code+data that follows the end
; of the shared code, plus any requested heap space.
;
; Finally, the COMHEAP macro allows a COM file to specify a heap inside its
; image (eg, a zero-initialized area of heap_size bytes); the program then
; gets no memory beyond its image, and its initial stack is at the top of that
; heap.  For a program with shared code, only the first copy uses the heap
; inside the image (successive copies get heap space after their data, as
; usual), and checksums of the shared code skip that heap, since it changes.
;
; BASIC-DOS COM programs can also obtain the offset of their heap via the
; PSP_HEAP field in the program's PSP.
;
; Finally, a COM file can declare a "core": the part of its image, ending with
; its own COMDATA, that the loader loads by itself when there isn't enough
; memory for the entire image (see lpm in process.asm).  CD_CORESIZE in the
; COMDATA at the end of the file holds the image offset of the end of the core
; (core_end, which includes the 100h bytes of the PSP), and the program can
; tell what was loaded from PSP_CODESIZE; see HEAPDEF in os/cmd/cmd.inc for
; how COMMAND.COM uses this.
;
MINHEAP		equ	1024

COMDATA	struc
CD_HEAPOFF	dw	?	; offset of heap inside image (0 if none)
CD_CODESIZE	dw	?	; shared code size, in bytes
CD_HEAPSIZE	dw	?	; additional heap space, in paras
CD_CORESIZE	dw	?	; offset of the end of the core (0 if none)
CD_SIG		dw	SIG_BASICDOS
COMDATA	ends

COMHEAP	macro	heap_size,code_limit,heap_off,core_end
	IFB	<code_limit>
	DEFLBL	HEAP,word
code_size equ 0
data_size equ 0
	ELSE
code_size equ offset DGROUP:code_limit
data_size equ $ - code_limit
	ENDIF
	IFB	<heap_off>
hparas equ (heap_size - data_size + 15) SHR 4
	COMDATA <0,code_size,hparas,0,SIG_BASICDOS>
	ELSE
hparas equ (heap_size + 15) SHR 4
	 IFB	<core_end>
	COMDATA <offset DGROUP:heap_off,code_size,hparas,0,SIG_BASICDOS>
	 ELSE
	COMDATA <offset DGROUP:heap_off,code_size,hparas,core_end,SIG_BASICDOS>
	 ENDIF
	ENDIF
	endm

	ENDIF	; DOSHEAP
