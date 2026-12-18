;
; BASIC-DOS Operating System Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;

IFNDEF DEBUG
REG_CHECK	equ	0	; no REG_FRAME marker on stack
ELSE
REG_CHECK	equ	2	; add a DEBUG marker before REG_FRAME
ENDIF

;
; BASDOS32.COM, the kernel for 80386 systems, is built from the same source as
; BASDOS.COM, with DOS32 defined, so that cluster and sector numbers are 32-bit
; values (eg, for FAT32 volumes; see fat32.asm).  In a structure, DOS32 moves
; those fields to the end, leaving the others where drivers expect them.
;
; X32 makes one 16-bit instruction its 32-bit form in BASDOS32 (DX becomes
; EDX, a word operand in memory becomes a dword, and so on), by adding the
; operand-size prefix; BASDOS gets the instruction as is.  (The assembler's
; own .386 instructions need 32-bit object files, which LINK can't read.)
; The instruction can't have a 16-bit immediate value; X32I adds the upper
; half of one (the assembler uses 16 bits for any value with AX or a MOV, and
; otherwise, for one that doesn't fit in a signed byte).
;
X32	macro	op
	IFDEF	DOS32
	db	66h
	ENDIF
	op
	endm

X32I	macro	op,hi
	IFDEF	DOS32
	db	66h
	op
	dw	hi
	ELSE
	op
	ENDIF
	endm
;
; ZX32 zero-extends a 16-bit register (MOVZX) in BASDOS32.
;
ZX32	macro	reg
	IFDEF	DOS32
	_zx = 0C0h
	 IRP	r,<ax,cx,dx,bx,sp,bp,si,di>
	  IFIDN	<reg>,<r>
	db	66h,0Fh,0B7h,_zx
	  ENDIF
	_zx = _zx + 9
	 ENDM
	ENDIF
	endm
;
; LOOP32 and JCXZ32 use ECX in BASDOS32 (with the address-size prefix), and
; JNEAR is a conditional jump (eg, "JNEAR z,label") that BASDOS32 can't reach
; with a short one.
;
JNEAR	macro	cc,label
	IFDEF	DOS32
	_jn = 80h
	 IRP	c,<o,no,b,ae,z,nz,be,a>
	  IFIDN	<cc>,<c>
	db	0Fh,_jn
	dw	label - ($ + 2)
	  ENDIF
	_jn = _jn + 1
	 ENDM
	ELSE
	j&cc	label
	ENDIF
	endm

LOOP32	macro	label
	IFDEF	DOS32
	db	67h
	ENDIF
	loop	label
	endm

JCXZ32	macro	label
	IFDEF	DOS32
	db	67h
	ENDIF
	jcxz	label
	endm

;
; BASDOS32 also saves the caller's 32-bit registers in the REG_FRAME (see
; SAVE32 and LOAD32), for the upper halves that it changes.
;
SAVE32	macro
	X32	<mov [bp].REG_WS.WS_EAX,ax>
	X32	<mov [bp].REG_WS.WS_EBX,bx>
	X32	<mov [bp].REG_WS.WS_ECX,cx>
	X32	<mov [bp].REG_WS.WS_EDX,dx>
	X32	<mov [bp].REG_WS.WS_ESI,si>
	X32	<mov [bp].REG_WS.WS_EDI,di>
	endm

LOAD32	macro
	X32	<mov ax,[bp].REG_WS.WS_EAX>
	X32	<mov bx,[bp].REG_WS.WS_EBX>
	X32	<mov cx,[bp].REG_WS.WS_ECX>
	X32	<mov dx,[bp].REG_WS.WS_EDX>
	X32	<mov si,[bp].REG_WS.WS_ESI>
	X32	<mov di,[bp].REG_WS.WS_EDI>
	endm

	IFDEF	DOS32
CLN_SIZE	equ	4	; size of a cluster number
WS_SIZE32	equ	24	; size of WS_TEMP's WS_EAX through WS_EDI
	ELSE
CLN_SIZE	equ	2
	ENDIF

;
; MASM 4.00 doesn't allow conditionals inside a STRUC, so a structure whose
; layout differs in BASDOS32 (eg, WS_TEMP, SCB, and SFB) is defined twice; keep
; the two definitions in step.
;
	IFDEF	DOS32
WS_TEMP		struc		; REG_WS workspace used for CTRLC dispatching
WS_EAX		dw	2 dup (?); 00h
WS_EBX		dw	2 dup (?); 04h
WS_ECX		dw	2 dup (?); 08h
WS_EDX		dw	2 dup (?); 0Ch
WS_ESI		dw	2 dup (?); 10h
WS_EDI		dw	2 dup (?); 14h
JMP_IP		dw	?	; 18h
JMP_CS		dw	?	; 1Ah
RET_IP		dw	?	; 1Ch
RET_CS		dw	?	; 1Eh
RET_FL		dw	?	; 20h
WS_TEMP		ends
	ELSE
WS_TEMP		struc		; REG_WS workspace used for CTRLC dispatching
JMP_IP		dw	?	; 00h
JMP_CS		dw	?	; 02h
RET_IP		dw	?	; 04h
RET_CS		dw	?	; 06h
RET_FL		dw	?	; 08h
WS_TEMP		ends
	ENDIF

REG_FRAME	struc		; register frame created by dos_func
REG_BP		dw	?	; 00h
REG_DI		dw	?	; 02h (in case anyone wants to use LES DI)
REG_ES		dw	?	; 04h
REG_SI		dw	?	; 06h (in case anyone wants to use LDS SI)
REG_DS		dw	?	; 08h
REG_DX		dw	?	; 0Ah
REG_CX		dw	?	; 0Ch
REG_BX		dw	?	; 0Eh
REG_AX		dw	?	; 10h
REG_WS		dw (size WS_TEMP) SHR 1 dup (?)
REG_IP		dw	?	; 1Ch
REG_CS		dw	?	; 1Eh
REG_FL		dw	?	; 20h
REG_FRAME	ends

REG_AL		equ 	REG_AX.LB
REG_AH		equ 	REG_AX.HB
REG_BL		equ 	REG_BX.LB
REG_BH		equ 	REG_BX.HB
REG_CL		equ 	REG_CX.LB
REG_CH		equ 	REG_CX.HB
REG_DL		equ 	REG_DX.LB
REG_DH		equ 	REG_DX.HB

;
; Temp register definitions: an alternate use of the REG_WS workspace
;
TMP_AX		equ	REG_WS.JMP_IP
TMP_BX		equ	REG_WS.JMP_CS
TMP_CX		equ	REG_WS.RET_IP
TMP_DX		equ	REG_WS.RET_CS
TMP_ES		equ	REG_WS.RET_FL

TMP_AL		equ	TMP_AX.LB
TMP_AH		equ	TMP_AX.HB
TMP_BL		equ	TMP_BX.LB
TMP_BH		equ	TMP_BX.HB
TMP_CL		equ	TMP_CX.LB
TMP_CH		equ	TMP_CX.HB
TMP_DL		equ	TMP_DX.LB
TMP_DH		equ	TMP_DX.HB

;
; Session Control Block (SCB)
;
; SIDEBAR: To minimize the amount of per-process information in the IVT,
; we'll pretend all the apps we care about are well-behaved, which means if
; they want to set any of the EXIT/CTRLC/ERROR handlers, they'll use the
; DOS_SET_VECTOR function, which will update the SCB vectors below, rather
; than the actual IVT vectors (22h/23h/24h).
;
; That will save scb_switch from having to save/restore IVT vectors on every
; switch.  If it turns out I care about running non-well-behaved apps later,
; then I'll add some vector-checking logic at appropriate checkpoints (or,
; worst case, copy selected vectors in/out on session switches -- yuck).
;
	IFDEF	DOS32
SCB		struc
SCB_STATUS	db	?	; 00h: SCB status
SCB_NUM		db	?	; 01h: SCB #
SCB_SFHIN	db	?	; 02h: SFH for STDIN
SCB_SFHOUT	db	?	; 03h: SFH for STDOUT
SCB_SFHERR	db	?	; 04h: SFH for STDERR
SCB_SFHAUX	db	?	; 05h: SFH for STDAUX
SCB_SFHPRN	db	?	; 06h: SFH for STDPRN
SCB_SIG		db	?	; 07h (holds SIG_SCB in DEBUG builds)
SCB_ENVSEG	dw	?	; 08h: just a copy of SPB_ENVSEG for now
SCB_CONTEXT	dw	?	; 0Ah: CONSOLE context (from device driver)
SCB_OWNER	dw	?	; 0Ch: PSP of owner, if any
SCB_PSP		dw	?	; 0Eh: PSP active within this session
SCB_WAITID	dd	?	; 10h: wait ID if waiting, 0 if runnable
SCB_STACK	dd	?	; 14h: pointer to session stack
SCB_EXIT	dd	?	; 18h: current EXIT handler
SCB_CTRLC	dd	?	; 1Ch: current CTRLC handler
SCB_ERROR	dd	?	; 20h: current ERROR handler
SCB_DTA		dd	?	; 24h: current DTA (Disk Transfer Address)
SCB_PARENT	dw	?	; 28h: SCB of parent, if any
SCB_CTRLC_ALL	db	?	; 2Ah: 1 if CTRLC checking enabled on all calls
SCB_CTRLC_ACT	db	?	; 2Bh: 1 if CTRLC active
SCB_CTRLP_ACT	db	?	; 2Ch: 1 if CTRLP active
SCB_INDOS	db	?	; 2Dh: active DOS/DOSUTIL call count
SCB_CURDRV	db	?	; 2Eh: current drive #
SCB_SWCHAR	db	?	; 2Fh: switch char (fixed at boot)
SCB_PATHCHAR	db	?	; 30h: path char (fixed at boot)
SCB_ABTYPE	db	?	; 31h: exit type of a pending ABORT (EXTYPE_*)
		db    14 dup (?); 32h: (DIRCLN and FILENAME are at the end)
SCB_MAPSEL	dw	?	; 40h: DOS_UTL_MAPSEG selector, if any
SCB_SP0		dw	?	; 42h: ring 0 stack of its program (see R3REC)
SCB_LDT		db	?	; 44h: its LDT # (see init_scb)
		db	?	; 45h: (reserved)
SCB_DIRCLN	dw	2 dup (?); 46h: directory (1st cluster) for FILENAME
SCB_FILENAME	db    12 dup (?); 4Ah: buffer for drive # and filename
SCB		ends		; 56h bytes
	ELSE
SCB		struc
SCB_STATUS	db	?	; 00h: SCB status
SCB_NUM		db	?	; 01h: SCB #
SCB_SFHIN	db	?	; 02h: SFH for STDIN
SCB_SFHOUT	db	?	; 03h: SFH for STDOUT
SCB_SFHERR	db	?	; 04h: SFH for STDERR
SCB_SFHAUX	db	?	; 05h: SFH for STDAUX
SCB_SFHPRN	db	?	; 06h: SFH for STDPRN
SCB_SIG		db	?	; 07h (holds SIG_SCB in DEBUG builds)
SCB_ENVSEG	dw	?	; 08h: just a copy of SPB_ENVSEG for now
SCB_CONTEXT	dw	?	; 0Ah: CONSOLE context (from device driver)
SCB_OWNER	dw	?	; 0Ch: PSP of owner, if any
SCB_PSP		dw	?	; 0Eh: PSP active within this session
SCB_WAITID	dd	?	; 10h: wait ID if waiting, 0 if runnable
SCB_STACK	dd	?	; 14h: pointer to session stack
SCB_EXIT	dd	?	; 18h: current EXIT handler
SCB_CTRLC	dd	?	; 1Ch: current CTRLC handler
SCB_ERROR	dd	?	; 20h: current ERROR handler
SCB_DTA		dd	?	; 24h: current DTA (Disk Transfer Address)
SCB_PARENT	dw	?	; 28h: SCB of parent, if any
SCB_CTRLC_ALL	db	?	; 2Ah: 1 if CTRLC checking enabled on all calls
SCB_CTRLC_ACT	db	?	; 2Bh: 1 if CTRLC active
SCB_CTRLP_ACT	db	?	; 2Ch: 1 if CTRLP active
SCB_INDOS	db	?	; 2Dh: active DOS/DOSUTIL call count
SCB_CURDRV	db	?	; 2Eh: current drive #
SCB_SWCHAR	db	?	; 2Fh: switch char (fixed at boot)
SCB_PATHCHAR	db	?	; 30h: path char (fixed at boot)
SCB_ABTYPE	db	?	; 31h: exit type of a pending ABORT (EXTYPE_*)
SCB_DIRCLN	dw	?	; 32h: directory (1st cluster) for FILENAME
SCB_FILENAME	db    12 dup (?); 34h: buffer for drive # and filename
SCB_MAPSEL	dw	?	; 40h: DOS_UTL_MAPSEG selector, if any
SCB_SP0		dw	?	; 42h: ring 0 stack of its program (see R3REC)
SCB_LDT		db	?	; 44h: its LDT # (see init_scb)
		db	?	; 45h: (reserved)
SCB		ends		; 46h bytes
	ENDIF

SCB_SIZE32	equ	56h	; size SCB in BASDOS32 (see get_sizes)

SIG_SCB		equ	'S'
R3_SELTI	equ	04h	; an LDT selector (see SCB_LDT and 386dev.asm)
MAX_SESSIONS	equ	32	; the limit for SESSIONS=

SCSTAT_INIT	equ	01h	; set if SCB initialized
SCSTAT_LOAD	equ	02h	; set if session has loaded a program
SCSTAT_START	equ	04h	; set if session program can be started
SCSTAT_ABORT	equ	08h	; set if session abort (CTRL-ALT-DEL) signalled
SCSTAT_FAULT	equ	10h	; set while a fault ends a program (see r3_end)
SCSTAT_KILL	equ	20h	; set while a session is ending (see scb_end)
SCSTAT_STEP	equ	40h	; set while a debugger steps it (r3_reflect)
;
; The bits that scb_close clears.
;
SCSTAT_PROG	equ	SCSTAT_LOAD OR SCSTAT_START OR SCSTAT_KILL
;
; The hard error stack (see dev_error) ends at err_stack; ERR_FRAME is the
; number of bytes dev_error pushes on it before calling the session's ERROR
; handler.  In real mode, it's the second half of the interrupt vector table
; (it ends at 0:ERR_STACK_TOP), so DOS_MSC_GETVEC and DOS_MSC_SETVEC don't
; allow vectors ERR_VECTORS and up; in protected mode, where real-mode code
; (eg, the ROM BIOS) uses that memory, sysinit reserves the stack instead.
;
ERR_STACK_SIZE	equ	512
ERR_STACK_TOP	equ	400h
ERR_VECTORS	equ	(ERR_STACK_TOP - ERR_STACK_SIZE) / 4
ERR_FRAME	equ	8
;
; With programs at ring 3, sysinit also allocates a ring 0 stack for each
; session (see init_sess and r3_top), whose size must be a multiple of 256.
;
	IFDEF	DOS32
R3_STACK_SIZE	equ	1536	; (a REG_FRAME is larger)
	ELSE
R3_STACK_SIZE	equ	1024
	ENDIF
;
; A ring 3 program's interrupt handlers go in RVECs (see r3supp.asm), which
; R3_RVECS limits.
;
R3_RVECS	equ	8
;
; CMDLINE_MAX bounds the command line that r3_uload reads before a ring 3
; program's DOS_UTL_LOAD (see r3_uload).
;
CMDLINE_MAX	equ	144

LOCK_SCB macro
	inc	[scb_locked]
	endm

UNLOCK_SCB_RET macro
	jmp	scb_release
	endm
;
; System File Block (SFB)
;
; For files, the SFB begins as a superset of the directory entry
; (see DIRENT in disk.inc).  At offset 20h, additional fields are defined.
;
; System File Handles (SFH) are indexes into the SFB table (SFT), whereas
; Process File Handles (PFH) are indexes into a PSP's Process File Table (PFT).
;
	IFDEF	DOS32
SFB		struc
SFB_NAME	db    11 dup (?); 00h: filename (E5=free,00=end)
SFB_ATTR	db	?	; 0Bh: attribute bits (see DIRATTR_*)
SFB_DEVICE	dd	?	; 0Ch: device driver
SFB_CONTEXT	dw	?	; 10h: device context (1st cluster if file)
SFB_DRIVE	db	?	; 12h: drive # (-1 if not block device)
SFB_MODE	db	?	; 13h: open mode
SFB_REFS	db	?	; 14h: number of process handle references
SFB_SIG		db	?	; 15h (holds SIG_SFB in DEBUG builds)
SFB_TIME	dw	?	; 16h: time of last write (see below)
SFB_DATE	dw	?	; 18h: date of last write (see below)
		dw	?	; 1Ah: (the cluster numbers are at the end)
SFB_SIZE	dd	?	; 1Ch: file size
SFB_CURPOS	dd	?	; 20h: current file position
		dw	?	; 24h
SFB_FLAGS	db	?	; 26h: see SFBF_* (initially zero)
SFB_ALIAS	db	?	; 27h: SFH if SFBF_ALIAS, else SFB_WRERR
SFB_OWNER	dw	?	; 28h: PSP of owner, if SFBF_FCB (see ldt_tag)
SFB_FCB		dd	?	; 2Ah: FCB address, if SFBF_FCB (ditto)
SFB_DIRNUM	dw	?	; 2Eh: DIRENT # (files only)
SFB_CLN		dw	2 dup (?); 30h: 1st cluster number of file
SFB_CURCLN	dw	2 dup (?); 34h: current cluster number
SFB_DIRCLN	dw	2 dup (?); 38h: directory (1st cluster) of DIRENT
SFB_HINTCLN	dw	2 dup (?); 3Ch: a known CLN in the file (0 if none)
SFB_HINTIDX	dw	2 dup (?); 40h: cluster index of SFB_HINTCLN
SFB		ends
	ELSE
SFB		struc
SFB_NAME	db    11 dup (?); 00h: filename (E5=free,00=end)
SFB_ATTR	db	?	; 0Bh: attribute bits (see DIRATTR_*)
SFB_DEVICE	dd	?	; 0Ch: device driver
SFB_CONTEXT	dw	?	; 10h: device context (1st cluster if file)
SFB_DRIVE	db	?	; 12h: drive # (-1 if not block device)
SFB_MODE	db	?	; 13h: open mode
SFB_REFS	db	?	; 14h: number of process handle references
SFB_SIG		db	?	; 15h (holds SIG_SFB in DEBUG builds)
SFB_TIME	dw	?	; 16h: time of last write (see below)
SFB_DATE	dw	?	; 18h: date of last write (see below)
SFB_CLN		dw	?	; 1Ah: 1st cluster number of file
SFB_SIZE	dd	?	; 1Ch: file size
SFB_CURPOS	dd	?	; 20h: current file position
SFB_CURCLN	dw	?	; 24h: current cluster number
SFB_FLAGS	db	?	; 26h: see SFBF_* (initially zero)
SFB_ALIAS	db	?	; 27h: SFH if SFBF_ALIAS, else SFB_WRERR
SFB_OWNER	dw	?	; 28h: PSP of owner, if SFBF_FCB (see ldt_tag)
SFB_FCB		dd	?	; 2Ah: FCB address, if SFBF_FCB (ditto)
SFB_DIRNUM	dw	?	; 2Eh: DIRENT # (files only)
SFB_DIRCLN	dw	?	; 30h: directory (1st cluster) of DIRENT
SFB_HINTCLN	dw	?	; 32h: a known CLN in the file (0 if none)
SFB_HINTIDX	dw	?	; 34h: cluster index of SFB_HINTCLN
SFB		ends
	ENDIF

SFB_SIZE32	equ	44h	; size SFB in BASDOS32 (see get_sizes)
;
; A device's SFB has no cluster hint, so SFB_HINTIDX (which sfb_open zeroes)
; holds the SCB of the session writing to it, if any (see sfb_lock).
;
SFB_WRITER	equ	SFB_HINTIDX

SIG_SFB		equ	'F'

SFB_WRERR	equ	SFB_ALIAS	; write_handle's last error, if any

SFBF_FCB	equ	01h	; SFB opened for FCB (see fcb_open)
SFBF_DIRTY	equ	02h	; SFB modified (DIRENT must be updated on close)
SFBF_ALIAS	equ	04h	; FCB alias holding a ref to another SFB
SFBF_DTSET	equ	08h	; time and date set (see hdl_time)
;
; sfb_create opens the file it creates with MODE_CREATE (a reserved MODE_*
; bit) added, since a new file is writable even if it was created with
; DIRATTR_RDONLY (see sfb_open).
;
MODE_CREATE	equ	08h

SFH_NONE	equ	0FFh	; if this SFH is in a PFT entry, it's unused
SFH_NODEV	equ	0FEh	; AUX/PRN with no device (entry stays in use)

;
; The CONIO functions need a way of telling dev_request whether or not
; STDIN I/O requests should also perform CTRLC checks; set IO_RAW if not.
;
IO_RAW		equ	0
IO_COOKED	equ	1
IO_DIRECT	equ	-1
