;
; BASIC-DOS Disk Structure Definitions
;
; @author Jeff Parsons <Jeff@pcjs.org>
; @copyright (c) 2020-2026 Jeff Parsons
; @license MIT <https://basicdos.com/LICENSE.txt>
;
; This file is part of BASIC-DOS, a pcjs.org retro-programming project
;

;
; X32 makes one 16-bit instruction its 32-bit form in BASDOS32 (see DOS32 in
; dos.inc): DX becomes EDX, a word operand in memory becomes a dword, and so
; on, with the operand-size prefix; BASDOS gets the instruction as is.  (The
; assembler's own .386 instructions need 32-bit object files, which LINK can't
; read.)  The instruction can't have a 16-bit immediate value; X32I adds the
; upper half of one (the assembler uses 16 bits for any value with AX or a
; MOV, and otherwise, for one that doesn't fit in a signed byte).  These macros
; are here, rather than in dos.inc, because every module that uses them
; includes this file, and MASM 4.00 charges every module that defines a macro
; symbol space for it, even if the module never uses it.
;
	IFDEF	DOS32
X32	macro	op
	db	66h
	op
	endm

X32I	macro	op,hi
	db	66h
	op
	dw	hi
	endm
;
; ZX32 zero-extends a 16-bit register (MOVZX) in BASDOS32.
;
ZX32	macro	reg
	_zx = 0C0h
	 IRP	r,<ax,cx,dx,bx,sp,bp,si,di>
	  IFIDN	<reg>,<r>
	db	66h,0Fh,0B7h,_zx
	  ENDIF
	_zx = _zx + 9
	 ENDM
	endm
;
; LOOP32 and JCXZ32 use ECX in BASDOS32 (with the address-size prefix), and
; JNEAR is a conditional jump (eg, "JNEAR z,label") that BASDOS32 can't reach
; with a short one.
;
JNEAR	macro	cc,label
	_jn = 80h
	 IRP	c,<o,no,b,ae,z,nz,be,a>
	  IFIDN	<cc>,<c>
	db	0Fh,_jn
	dw	label - ($ + 2)
	  ENDIF
	_jn = _jn + 1
	 ENDM
	endm

LOOP32	macro	label
	db	67h
	loop	label
	endm

JCXZ32	macro	label
	db	67h
	jcxz	label
	endm
	ELSE
;
; BASDOS gets these shorter definitions: each instruction as is, and nothing
; from ZX32.
;
X32	macro	op
	op
	endm

X32I	macro	op,hi
	op
	endm

ZX32	macro	reg
	endm

JNEAR	macro	cc,label
	j&cc	label
	endm

LOOP32	macro	label
	loop	label
	endm

JCXZ32	macro	label
	jcxz	label
	endm
	ENDIF

;
; Media IDs
;
MEDIA_160K	equ	0FEh
MEDIA_320K	equ	0FFh
MEDIA_180K	equ	0FCh
MEDIA_360K	equ	0FDh
MEDIA_HARD	equ	0F8h

BOOT_BPB	equ	3		; BPB offset within boot sector

;
; Boot code offsets that devinit relies on (verified by boot.asm), so that it
; can find the DIR info of the files it loads with the boot code's read_file,
; and call the boot code's get_lba and read_sector (see pc_boot).
;
BOOT_CFGFILE	equ	3Eh		; CFG_FILE offset in the BPB+file copy
BOOT_GETLBA	equ	69h		; get_lba offset in the BPB+file copy
BOOT_RDSECT	equ	79h		; read_sector offset (likewise)
;
; The boot code that begins BASDEV.COM (see boot.asm) isn't used on a FAT32
; volume, whose boot code is BOOT32.BIN (see boot32.asm): after its first 512
; bytes, the rest (beginning with BOOT32_SIG) is in sector BOOT32_LBA.  Like
; the other FAT32-only definitions, these are only for modules assembled with
; DOS32 (BASDOS32 and BOOT32.BIN), which saves MASM 4.00 symbol space.
;
BOOT2_LEN	equ	318		; length of the boot code in BASDEV.COM
	IFDEF	DOS32
BOOT32_LBA	equ	3		; reserved, and unused by Windows
BOOT32_SIG	equ	3233h		; "32"
	ENDIF

;
; The venerable BIOS Parameter Block (BPB).  BASDOS32 renames the 16-bit fields
; that BPBEX has 32-bit copies of, in separate definitions of BPB and BPBEX,
; since MASM 4.00 doesn't allow conditionals inside a STRUC.
;
	IFDEF	DOS32
BPB		struc
BPB_OEM		db	"PCJS.ORG"	; 00h: OEM signature
BPB_SECBYTES	dw	?		; 08h: bytes per sector (eg, 0x200)
BPB_CLUSSECS	db	?		; 0Ah: sectors per cluster (eg, 1)
BPB_RESSECS	dw	?		; 0Bh: reserved (boot) sectors
BPB_FATS	db	?		; 0Dh: FAT copies (eg, 2)
BPB_DIRENTS	dw	?		; 0Eh: root directory entries
BPB_DISKSECS16	dw	?		; 10h: (see BPBEX)
BPB_MEDIA	db	?		; 12h: media ID; should match FAT ID
BPB_FATSECS16	dw	?		; 13h
BPB_TRACKSECS	dw	?		; 15h: sectors per track (eg, 8)
BPB_DRIVEHEADS	dw	?		; 17h: number of heads (eg, 1)
BPB_HIDDENSECS	dd	?		; 19h: number of hidden sectors
BPB_LARGESECS	dd	?		; 1Dh: if DISKSECS is 0 (see DOS 3.31)
;
; Our on-disk additions to the BPB, which make it easier for the boot code
; to do its job, among other things.
;
; Note that external legacy BPBs won't have these, so the FDD must calculate
; and add them as part of the BUILDBPB process.
;
BPB_DRIVE	db	?		; 21h: drive # (filled in by boot code)
BPB_CYLSECS	dw	?		; 22h: sectors per cylinder (eg, 8)
BPB_LBAROOT16	dw	?		; 24h
BPB_LBADATA16	dw	?		; 26h
BPB		ends
	ELSE
BPB		struc
BPB_OEM		db	"PCJS.ORG"	; 00h: OEM signature
BPB_SECBYTES	dw	?		; 08h: bytes per sector (eg, 0x200)
BPB_CLUSSECS	db	?		; 0Ah: sectors per cluster (eg, 1)
BPB_RESSECS	dw	?		; 0Bh: reserved (boot) sectors
BPB_FATS	db	?		; 0Dh: FAT copies (eg, 2)
BPB_DIRENTS	dw	?		; 0Eh: root directory entries
BPB_DISKSECS	dw	?		; 10h: number of sectors on disk
BPB_MEDIA	db	?		; 12h: media ID; should match FAT ID
BPB_FATSECS	dw	?		; 13h: sectors per FAT (eg, 1)
BPB_TRACKSECS	dw	?		; 15h: sectors per track (eg, 8)
BPB_DRIVEHEADS	dw	?		; 17h: number of heads (eg, 1)
BPB_HIDDENSECS	dd	?		; 19h: number of hidden sectors
BPB_LARGESECS	dd	?		; 1Dh: if DISKSECS is 0 (see DOS 3.31)
;
; Our on-disk additions to the BPB, which make it easier for the boot code
; to do its job, among other things.
;
; Note that external legacy BPBs won't have these, so the FDD must calculate
; and add them as part of the BUILDBPB process.
;
BPB_DRIVE	db	?		; 21h: drive # (filled in by boot code)
BPB_CYLSECS	dw	?		; 22h: sectors per cylinder (eg, 8)
BPB_LBAROOT	dw	?		; 24h: LBA of 1st root dir sector
BPB_LBADATA	dw	?		; 26h: LBA of 1st data sector
BPB		ends
	ENDIF
;
; Beyond our on-disk additions to the BPB, we also have internal additions,
; hence the extended BPB (BPBEX) structure.  We do this instead of defining yet
; another structure -- like, say, a Drive Parameter Block (DPB).
;
; BASDOS32 (see X32 in dos.inc) keeps 32-bit copies of a volume's numbers at
; the end, since drivers know only the 16-bit ones (see set_bpb32).
;
	IFDEF	DOS32
BPBEX		struc			; our internal structure for bpb_table
BPB_STRUC	db	size BPB dup (?)
BPB_TIMESTAMP	dd	?		; 28h: ticks from last refresh
BPB_DEVICE	dd	?		; 2Ch: device driver
BPB_SIG		db	?		; 30h: (holds SIG_BPB in DEBUG builds)
BPB_CLUSLOG2	db	?		; 31h: shift count for CLUSSECS
BPB_CLUSBYTES	dw	?		; 32h: BPB_CLUSSECS * BPB_SECBYTES
BPB_CLUSTERS16	dw	?		; 34h
BPB_FREECLNS16	dw	?		; 36h
BPB_FIXED	dw	?		; 38h: non-zero if the drive is fixed
BPB_FSINFO	dw	?		; 3Ah: LBA of the FSINFO sector, if any
BPB_DISKSECS	dw	2 dup (?)	; 3Ch
BPB_FATSECS	dw	2 dup (?)	; 40h
BPB_LBAROOT	dw	2 dup (?)	; 44h
BPB_LBADATA	dw	2 dup (?)	; 48h
BPB_CLUSTERS	dw	2 dup (?)	; 4Ch
BPB_FREECLNS	dw	2 dup (?)	; 50h
BPB_NEXTCLN	dw	2 dup (?)	; 54h
BPB_ROOTCLN	dw	2 dup (?)	; 58h: root directory (0 if not FAT32)
BPBEX		ends
	ELSE
BPBEX		struc			; our internal structure for bpb_table
BPB_STRUC	db	size BPB dup (?)
BPB_TIMESTAMP	dd	?		; 28h: ticks from last refresh
BPB_DEVICE	dd	?		; 2Ch: device driver
BPB_SIG		db	?		; 30h: (holds SIG_BPB in DEBUG builds)
BPB_CLUSLOG2	db	?		; 31h: shift count for CLUSSECS
BPB_CLUSBYTES	dw	?		; 32h: BPB_CLUSSECS * BPB_SECBYTES
BPB_CLUSTERS	dw	?		; 34h: total clusters on disk
BPB_FREECLNS	dw	?		; 36h: cached free clusters (-1 if unknown)
BPB_FIXED	dw	?		; 38h: non-zero for non-removable drives
BPB_NEXTCLN	dw	?		; 3Ah: where alloc_cln starts (0 if unknown)
BPBEX		ends
	ENDIF
SIG_BPB		equ	'B'
BPBEX_SIZE32	equ	5Ch		; size BPBEX in BASDOS32 (see dump_sec)

;
; Let's compare and contrast the BPB with the DPB, as it existed beginning
; with DOS 2.0.  If we ever decide to support INT 21h function DOS_DSK_GETDPB
; (32h), this is the (annoyingly different) structure we'd have to return.
;
; DPB		struc
; DPB_DRIVE	db	?		; 00h: drive number
; DPB_UNIT	db	?		; 01h: unit number
; DPB_SECBYTES	dw	?		; 02h: bytes per sector (eg, 0x200)
; DPB_CLUSSECS1	db	?		; 04h: sectors per cluster - 1
; DPB_CLUSLOG2	db	?		; 05h: shift count of cluster size
; DPB_RESSECS	dw	?		; 06h: reserved (boot) sectors
; DPB_FATS	db	?		; 08h: FAT copies (eg, 2)
; DPB_DIRENTS	dw	?		; 09h: root directory entries
; DPB_LBADATA	dw	?		; 0Bh: first data sector
; DPB_CLUSMAX	dw	?		; 0Dh: largest CLN (total clusters + 1)
; DPB_FATSECS	db	?		; 0Fh: sectors per FAT
; DPB_LBAROOT	dw	?		; 10h: first root directory sector
; DPB_DRIVER	dd	?		; 12h: address of device driver
; DPB_MEDIA	db	?		; 16h: media ID
; DPB_REBUILD	db	?		; 17h: 0FFh if block must be rebuilt
; DPB_NEXT	dd	?		; 18h: address of next DPB
; DPB_DIRCLUS	dw	?		; 1Ch: 1st cluster of cur dir (0=root)
; DPB_DIRPATH	db	64 dup (?)	; 1Eh: ASCIIZ cur dir path string
; DPB		ends
;
; Interesting side note about DPB_FATSECS: it was changed to a WORD in DOS 4.0,
; which had unfortunate side-effects (see Feb 1989 PC Tech Journal article by
; Ted Mirecki).
;

CLN_FAT12	equ	4085		; fewer clusters means FAT12
CLN_FAT16	equ	65525		; fewer clusters means FAT16 (otherwise FAT32)
CLN_FREE	equ	0000h		; FAT entry for an available cluster
CLN_BAD		equ	0FF7h		; FAT12 bad cluster marker
CLN_END		equ	0FF8h		; FAT12 end-of-chain threshold
CLN_LAST	equ	0FFFFh		; set_cln masks this to 0FFFh for FAT12

DIRENT		struc
DIR_NAME	db	11 dup (?)	; 00h: filename (E5=free, 00=end)
DIR_ATTR	db	?		; 0Bh: attribute bits (see below)
DIR_PAD		db	10 dup (?)	; 0Ch: reserved for expansion
DIR_TIME	dw	?		; 16h: time of last write (see below)
DIR_DATE	dw	?		; 18h: date of last write (see below)
DIR_CLN		dw	?		; 1Ah: first cluster number of file
DIR_SIZE	dd	?		; 1Ch: 32-bit file size
DIRENT		ends

	IFDEF	DOS32
DIR_CLNHI	equ	DIR_PAD + 8	; 14h: upper half of DIR_CLN (FAT32)
;
; The sector that BPB_FSINFO locates on a FAT32 volume; its counts are hints,
; and -1 is unknown (see set_bpb32 and fat_count).
;
FSINFO		struc
FSI_SIG1	dw	2 dup (?)	; 000h: "RRaA"
FSI_RSVD	db    480 dup (?)	; 004h
FSI_SIG2	dw	2 dup (?)	; 1E4h: "rrAa"
FSI_FREE	dw	2 dup (?)	; 1E8h: # of free clusters
FSI_NEXT	dw	2 dup (?)	; 1ECh: cluster to start looking from
FSINFO		ends
;
; FAT32 fields in a boot sector, beyond the BPB fields that every FAT has.
;
BS_FAT32	equ	24h		; start of the FAT32 fields
BS_FATSECS32	equ	24h		; dword: sectors per FAT
BS_ROOTCLN	equ	2Ch		; dword: 1st cluster of root directory
BS_FSINFO	equ	30h		; word: LBA of the FSINFO sector
BS_END32	equ	5Ah		; end of the FAT32 fields
;
; A long filename (LFN) is stored in LFN entries just before its file's
; DIRENT, last part first, with 13 UCS-2 characters in each (see lfn.asm).
;
LFNENT		struc
LFN_SEQ		db	?		; 00h: sequence # (1-20), plus LFN_LAST
LFN_NAME1	dw	5 dup (?)	; 01h: characters 1-5
LFN_ATTR	db	?		; 0Bh: DIRATTR_LFN
LFN_TYPE	db	?		; 0Ch: zero
LFN_SUM		db	?		; 0Dh: checksum of the DIRENT's name
LFN_NAME2	dw	6 dup (?)	; 0Eh: characters 6-11
LFN_CLN		dw	?		; 1Ah: zero
LFN_NAME3	dw	2 dup (?)	; 1Ch: characters 12-13
LFNENT		ends

DIRATTR_LFN	equ	0Fh		; attributes of an LFN entry
LFN_LAST	equ	40h		; LFN_SEQ bit for the LFN's last part
LFN_CHARS	equ	13		; characters in each LFN entry
LFN_MAX		equ	255		; maximum length of an LFN
LFN_MAXENTS	equ	20		; maximum # of LFN entries for an LFN
LFN_MARK	equ	'/'		; SCB_FILENAME+1 for an LFN (lfn_comp)
	ENDIF
;
;   Time:   Bits 0-4 = seconds/2, bits 5-10 = minute, 11-15 = hour
;   Date:   Bits 0-4 = day, bits 5-8 = month, bits 9-15 = year-1980
;
DIRENT_END	equ	00h		; optimization introduced in DOS 2
DIRENT_DELETED	equ	0E5h

DIRENT_SIZE	equ	(size DIRENT)	; 20h: size of directory entry in bytes

DIRATTR_RDONLY	equ	00000001b	; write protect attribute
DIRATTR_HIDDEN	equ	00000010b	; hidden file attribute
DIRATTR_SYSTEM	equ	00000100b	; system file attribute
DIRATTR_VOLUME	equ	00001000b	; volume name attribute
DIRATTR_SUBDIR	equ	00010000b	; directory attribute
DIRATTR_ARCHIVE	equ	00100000b	; backup attribute
DIRATTR_SEARCH	equ	10000000b	; (internal) DOS search rules (see get_dirent)
DIRATTR_SET	equ	00100111b	; attributes a file can be given (RHSA)
