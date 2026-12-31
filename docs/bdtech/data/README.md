---
layout: sheet
manual: BASIC-DOS Technical Reference
title: Data Structures
permalink: /docs/bdtech/data/
---

{% include header.html %}

- Program structures: [PSP](#psp), [EPB](#epb), [COMDATA](#comdata)
- Session structures: [SPB](#spb), [SCB](#scb)
- File structures: [FFB](#ffb), [SFB](#sfb), [FCB](#fcb)
- Memory structures: [MCB](#mcb), [DOSVARS](#dosvars)
- System structures: [SYSINFO](#sysinfo), [PROGINFO](#proginfo), [FILEINFO](#fileinfo), and [NEMOD](#nemod)

### PSP

The Program Segment Prefix is compatible with PC DOS, but BASIC-DOS uses several fields that PC DOS left unused (marked with *).

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | PSP_TERMCALL | INT 20h instruction |
| 02h | PSP_PARAS | Paragraphs available |
| 04h | PSP_SCB | * Session number |
| 05h | PSP_CALL5 | Far call (9Ah) for CALL 5 |
| 06h | PSP_SIZE | Size of the PSP segment |
| 08h | PSP_FCSEG | Far call segment (in protected mode, the SEL_CALL5 call gate; see [CPU](../mmu/#sysarea)) |
| 0Ah | PSP_EXIT | Original INT 22h vector |
| 0Eh | PSP_CTRLC | Original INT 23h vector |
| 12h | PSP_ERROR | Original INT 24h vector |
| 16h | PSP_PARENT | Parent PSP (0 if none) |
| 18h | PSP_PFT | Process File Table (20 system file handles, FFh if unused) |
| 2Ch | PSP_ENVSEG | Environment segment |
| 2Eh | PSP_STACK | * Last program stack pointer |
| 32h | PSP_HDLFREE | Available handles in DOS (V86.COM sets it in its V86 machine's PSPs); * zero in BASIC-DOS PSPs, except COMMAND.COM's, which records its original STDIN and STDOUT SFHs there (complemented), so that DOS can restore them before closing its handles, if it's ended while they're redirected (eg, by KILL during an LPRINT) |
| 34h | PSP_HDLPTR | Pointer to the handle table |
| 38h | PSP_FPUTBL | * For the program's FPUTBL pointer (see [Floating-Point Interface](../fpu/)); DOS doesn't use it |
| 3Ch | PSP_DTAPREV | * Previous DTA (restored on return) |
| 40h | PSP_START | * Initial program address |
| 44h | PSP_CODESIZE | * Shared code size (see [COMDATA](#comdata)) |
| 46h | PSP_CHECKSUM | * Code checksum |
| 48h | PSP_HEAPSIZE | * Heap size |
| 4Ah | PSP_HEAP | * Heap offset |
| 4Dh | PSP_BASIC | * Non-zero while COMMAND.COM is running a BAS or BAT file, whose name (8 characters, padded with spaces) is in its PSP_FCB1 (after the drive byte), for DOS_UTL_QRYSCB with AL = 1 (eg, START's list); DOS clears it in a PSP that function 26h copies |
| 4Eh | PSP_EXCODE | * Exit code |
| 4Fh | PSP_EXTYPE | * Exit type (see [Exit Types](../dos/#exit-types)) |
| 50h | PSP_DOSCALL | INT 21h / RETF |
| 53h | PSP_RAWKEYS | * Non-zero if the program enabled raw keys (see [Raw Keys](../dev/#raw-keys)) |
| 54h | PSP_SHELL | * Non-zero in a session's SHELL (see [Exit Types](../dos/#exit-types)) |
| 55h | PSP_MODE | * The program's CPU mode, which never changes: PSPMODE_REAL (0), PSPMODE_PROT (1), or PSPMODE_V86 (2); DOS sets it in every PSP it creates, and V86.COM in the PSPs of its V86 machine's programs |
| 56h | PSP_DIGITS | * Digit switches (see DOS_UTL_PARSESW) |
| 58h | PSP_LETTERS | * Letter switches (see DOS_UTL_PARSESW) |
| 5Ch | PSP_FCB1 | First FCB |
| 6Ch | PSP_FCB2 | Second FCB |
| 80h | PSP_CMDTAIL | Command tail (length byte, characters, and RETURN); also the default DTA |

### EPB

The Exec Parameter Block is passed to DOS_PSP_EXEC in ES:BX.

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | EPB_ENVSEG | Environment segment (0 to use the parent's; environments are shared, not copied) |
| 02h | EPB_CMDTAIL | Far pointer to the command tail |
| 06h | EPB_FCB1 | Far pointer to the FCB for PSP_FCB1 |
| 0Ah | EPB_FCB2 | Far pointer to the FCB for PSP_FCB2 |
| 0Eh | EPB_INIT_SP | Initial SS:SP (returned by DOS_PSP_EXEC1) |
| 12h | EPB_INIT_IP | Initial CS:IP (returned by DOS_PSP_EXEC1) |

### COMDATA

Unlike PC DOS, BASIC-DOS doesn't give a COM program all available memory; it gets its file size plus MINHEAP (1024) bytes.  A COM program without COMDATA (ie, one written for PC DOS) gets at least half of the available memory, since such programs may size their workspace from PSP_PARAS (eg, Turbo Pascal 2.00).  The heap of a program with COMDATA is zeroed (through the top of its initial stack, so a heap that doesn't fit in the program's 64K segment stops at 64K), but as on PC DOS, the memory after any other program isn't, and such a program can nearly fill its 64K segment (eg, Volkov Commander 4.05's VC.COM, 65,090 bytes).  A COM file over 65,152 bytes, which leaves less than 128 bytes (COM_STACK, in dos.inc) for a stack, fails with ERR_NOMEMORY.  A COM program can request more by ending its image with a COMDATA structure, which the COMHEAP macro (in dosapi.inc, with DOSPSP or DOSHEAP) creates:

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | CD_HEAPOFF | Offset of a heap inside the image (0 if none) |
| 02h | CD_CODESIZE | Size of the shared code, in bytes |
| 04h | CD_HEAPSIZE | Additional heap space, in paragraphs (or the size of the heap inside the image) |
| 06h | CD_CORESIZE | Image offset of the end of the program's core (0 if none) |
| 08h | CD_SIG | Signature (SIG_BASICDOS, "BD") |

Dynamically allocated heap space is zero-initialized, and the program's initial stack is at the top of the heap (or the top of its first 64K, whichever is lower).  PSP_HEAP contains the offset of the heap.

CD_CODESIZE allows a COM program to share its code (starting at offset 100h) among all running copies: each copy has its own segment for DS, ES, and SS, but only the first copy contains the shared code, and the other copies contain only the code and data that follow it, plus their heaps.  COMMAND.COM uses this, so each additional session costs only its data and heap.  However, a copy whose memory no longer contains all of its shared code (eg, the first copy of COMMAND.COM, while it has set aside its transient portion to run a program) isn't shared; the next copy loads its own code instead.  In real mode, if the first copy ends while others are still using its code, its block stays until the last of them ends, and new copies can share it, too.  In protected mode at ring 3, the shared code is in a block of its own, which no copy can write (see [Loading Programs](../mmu/#exec)), so a program with shared code keeps anything that changes in its own segment (eg, COMMAND.COM keeps its FPUTBL pointer in PSP_FPUTBL).

CD_CORESIZE allows a COM program to declare a "core": the first part of its image, which must end with a COMDATA of its own (giving the core's CD_CODESIZE and heap), so that when there isn't enough memory for the entire image, the loader loads the core alone (after first looking for a shared copy of the full code).  The program can tell which it got from PSP_CODESIZE.  COMMAND.COM uses this to run on 64K machines: its graphics, MOUSE, and sound statements, the tokenized BAS file loader, PRINTF, and AUTO, DELETE, and EDIT are outside the core, and a statement, function, or command that wasn't loaded reports "Not enough memory".  Its core's COMDATA gives a CD_CODESIZE of zero, so the loader leaves PSP_CODESIZE zero and never shares a core; that lets the first copy discard the end of its core (its startup code) once it has started, shrinking its block and setting PSP_CODESIZE to the end of what remains.

CD_HEAPOFF allows a COM program to keep its heap (and stack) inside its image, at the given offset, with CD_HEAPSIZE paragraphs; the program then gets no memory beyond its image, and its initial stack is at the top of that heap.  For a program with shared code, only the first copy uses the heap inside the image (the other copies get heaps after their data, as usual), and the checksum that identifies the shared code skips the heap, since its contents change.  COMMAND.COM's first copy uses this for its resident heap (RES_HEAP), which must remain when the transient portion is set aside.  At ring 3, where every copy shares a block that none of them owns, no copy uses the heap inside the image.

### SPB

The Session Parameter Block is passed to DOS_UTL_LOAD in ES:BX.

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | SPB_ENVSEG | Environment segment (0 to copy the caller's; -1 for a SHELL, whose environment sysinit passes in DX) |
| 02h | SPB_CMDLINE | Far pointer to the command line (the program name and its arguments) |
| 06h | SPB_SFHIN | System file handle for STDIN (SFH_NONE, FFh, for the default) |
| 07h | SPB_SFHOUT | System file handle for STDOUT |
| 08h | SPB_SFHERR | System file handle for STDERR |
| 09h | SPB_SFHAUX | System file handle for STDAUX |
| 0Ah | SPB_SFHPRN | System file handle for STDPRN |

For example, COMMAND.COM runs each command after the first in a pipeline by loading it into a new session, with SPB_SFHIN set to the pipe.

### SCB

The Session Control Block is internal to DOS; there's one for each session (see [SESSIONS=](../../bdman/cfg/#sessions)).

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | SCB_STATUS | Status (SCSTAT_INIT, SCSTAT_LOAD, SCSTAT_START, SCSTAT_ABORT, SCSTAT_FAULT, SCSTAT_KILL) |
| 01h | SCB_NUM | Session number |
| 02h | SCB_SFHIN - SCB_SFHPRN | System file handles for STDIN, STDOUT, STDERR, STDAUX, and STDPRN |
| 08h | SCB_ENVSEG | Environment segment |
| 0Ah | SCB_CONTEXT | Console context (from the console's driver) |
| 0Ch | SCB_OWNER | PSP of the owner, if any |
| 0Eh | SCB_PSP | Current PSP in this session |
| 10h | SCB_WAITID | Wait ID if waiting, 0 if runnable |
| 14h | SCB_STACK | Session stack pointer |
| 18h | SCB_EXIT | Current exit (INT 22h) handler |
| 1Ch | SCB_CTRLC | Current CTRL-C (INT 23h) handler |
| 20h | SCB_ERROR | Current critical error (INT 24h) handler |
| 24h | SCB_DTA | Current DTA |
| 28h | SCB_PARENT | Parent SCB (the session that loaded this one), if any |
| 2Ah | SCB_CTRLC_ALL | 1 if CTRL-C checking is enabled on all calls |
| 2Bh | SCB_CTRLC_ACT | 1 if CTRL-C is active |
| 2Ch | SCB_CTRLP_ACT | 1 if CTRL-P is active |
| 2Dh | SCB_INDOS | Active DOS and utility call count |
| 2Eh | SCB_CURDRV | Current drive # |
| 2Fh | SCB_SWCHAR | Switch character (fixed at boot) |
| 30h | SCB_PATHCHAR | Path character (fixed at boot) |
| 31h | SCB_ABTYPE | Exit type (EXTYPE_ABORT or EXTYPE_ERROR) of a pending SCSTAT_ABORT |
| 32h | SCB_DIRCLN | Directory (first cluster, or 0 for the root) of the filename buffer |
| 34h | SCB_FILENAME | Filename buffer (drive # and 11-character name) |
| 40h | SCB_MAPSEL | DOS_UTL_MAPSEG selector, if any |
| 42h | SCB_SP0 | Ring 0 stack of the session's current program, at ring 3 (see [Ring 3](../mmu/#ring3)) |

In BDOS32.SYS, the BASIC Disk Operating System for an 80386 or later (see [Components](../arch/#components)), cluster numbers are 32 bits, so SCB_DIRCLN (4 bytes) and SCB_FILENAME move to the end, at 46h and 4Ah, and an SCB is 56h bytes; the other fields don't move.

### FFB

The Find File Block is stored in the DTA by DOS_DSK_FFIRST and DOS_DSK_FNEXT.

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | FFB_DRIVE | Drive # |
| 01h | FFB_SATTR | Search attributes |
| 02h | FFB_FILESPEC | Filespec (11 characters) |
| 0Dh | FFB_DIRCLN | Directory (first cluster, or 0 for the root) being searched |
| 0Fh | FFB_RESERVED | Reserved (in BDOS32.SYS, its first word is the upper half of the directory's first cluster) |
| 13h | FFB_DIRNUM | Directory entry # |
| 15h | FFB_ATTR | File attributes |
| 16h | FFB_TIME | File time |
| 18h | FFB_DATE | File date |
| 1Ah | FFB_SIZE | File size |
| 1Eh | FFB_NAME | File name (null-terminated) |

### SFB

The System File Block is internal to DOS; there's one for each open file or device (see [FILES=](../../bdman/cfg/#files)).  System file handles (SFHs) are indexes into the SFB table, whereas process file handles are indexes into a PSP's Process File Table, whose entries are SFHs.  For files, the first 20h bytes of an SFB match the file's directory entry.

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | SFB_NAME | Filename (11 characters) |
| 0Bh | SFB_ATTR | Attributes |
| 0Ch | SFB_DEVICE | Device driver |
| 10h | SFB_CONTEXT | Device context (first cluster if a file) |
| 12h | SFB_DRIVE | Drive # (-1 if not a block device) |
| 13h | SFB_MODE | Open mode |
| 14h | SFB_REFS | # of process handles referring to it |
| 16h | SFB_TIME | Time of last write |
| 18h | SFB_DATE | Date of last write |
| 1Ah | SFB_CLN | First cluster |
| 1Ch | SFB_SIZE | File size |
| 20h | SFB_CURPOS | Current file position |
| 24h | SFB_CURCLN | Current cluster |
| 26h | SFB_FLAGS | Flags (SFBF_FCB, SFBF_DIRTY) |
| 28h | SFB_OWNER | Owning PSP (FCBs only), plus the session's LDT # in bits 11-15 if programs run at [ring 3](../mmu/#ring3) |
| 2Ah | SFB_FCB | FCB address (FCBs only), whose segment has the LDT #, too |
| 2Eh | SFB_DIRNUM | Directory entry # (files only) |
| 30h | SFB_DIRCLN | Directory (first cluster, or 0 for the root) of the directory entry (files only) |
| 32h | SFB_HINTCLN | A cluster known to be in the file (0 if none), so that seeks rarely walk the cluster chain from the start (files only) |
| 34h | SFB_HINTIDX | Cluster index of SFB_HINTCLN within the file (files only) |

In BDOS32.SYS, the cluster fields are 32 bits, at the end: SFB_CLN (30h), SFB_CURCLN (34h), SFB_DIRCLN (38h), SFB_HINTCLN (3Ch), and SFB_HINTIDX (40h), so an SFB is 44h bytes; the other fields don't move (the word at 1Ah has only the lower half of the first cluster, as the directory entry does, and the word at 24h is unused).

### FCB

File Control Blocks are compatible with PC DOS; see FCB, FCBF, and FCBEX in dosapi.inc (FCBF and FCBEX need DOSFCB).  Only the first 10h bytes of an FCB fit in PSP_FCB1 and PSP_FCB2.

### MCB

The CPU driver manages memory (see [Protected Mode](../mmu/)), and only its 8086 driver uses Memory Control Blocks, as PC DOS does: each MCB occupies the paragraph before the memory block it describes.  DOS keeps each block's owner, type, and name with CPU (see CPU_SETBLK), which stores them in the block's MCB (or with the 80386 driver, in its PMB).

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | MCB_SIG | 'M' (4Dh), or 'Z' (5Ah) for the last block |
| 01h | MCB_OWNER | Owner: 0 if free, 8 if owned by the system, or a PSP segment |
| 03h | MCB_PARAS | Size of the block, in paragraphs |
| 05h | MCB_TYPE | Block type (see DOS_MEM_ALLOC) |
| 06h | MCB_RESERVED | |
| 08h | MCB_NAME | Name of the owning program (zero if none) |

### DOSVARS

DOS_MSC_GETVARS returns ES:BX -> DOSVARS.  As in PC DOS, the word before it is for the first memory segment, but it's always zero, since there's no MCB chain for programs to walk (CPU manages memory); the rest of the structure is BASIC-DOS-specific.  A program at ring 3 can't read the kernel's memory, so a program gets facts about the system from [SYSINFO](#sysinfo) instead.  ES:DX points to the word that holds the active SCB's offset (zero before the first session starts), so that a debugger loaded as a driver can find the current session (SCB_NUM) whenever it stops the machine, without calling DOS.  The two bytes after that word (at SCB_LOCKOFF) are scb_locked and int_level, both -1 unless a session is locked or a hardware interrupt is being serviced, so that the debugger can tell when it's safe to send a request to a block driver (see DEBUG's DS command).

| Offset | Field | Description |
|--------|-------|-------------|
| -02h | DV_MCB_HEAD | First memory segment (zero) |
| 00h | DV_MEM_SIZE | Total memory, in Kb (conventional memory plus any extended memory) |
| 02h | DV_BPB_TABLE | Offset and limit of the BPB table |
| 06h | DV_SFB_TABLE | Offset and limit of the SFB table |
| 0Ah | DV_SCB_TABLE | Offset and limit of the SCB table |
| 0Eh | (none) | Offset and limit of the current directory table (one word per drive for each session) |

### SYSINFO

[DOS_UTL_QRYSCB](../util/#sessions) with CL = -1 fills a SYSINFO structure at ES:DI, so that a program (including one at ring 3, which can't read the kernel's memory or call CPU) needn't find these facts in DOS's tables, the BIOS data area, or CPU.  In a [V86 machine](../mmu/#v86), the memory and CPU are the machine's.

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | SI_MEMSIZE | Total memory, in Kb (conventional memory plus any extended memory) |
| 02h | SI_BUFFERS | Number of disk buffers (BUFFERS) |
| 04h | SI_FILES | Number of SFBs (FILES) |
| 06h | SI_SESSIONS | Number of SCBs (SESSIONS) |
| 08h | SI_CPUTYPE | CPU type (CPUTYPE_*), as CPU_GETINFO returns in AL |
| 09h | SI_CPUFLAGS | CPU flags (CPUF_*), as CPU_GETINFO returns in AH |
| 0Ah | SI_HOTKEY | The HOTKEY= control character (zero if none) |
| 0Bh | (none) | The first CD-ROM drive (1 = A:), or zero if none (eg, for MSDOS.COM's MSCDEX functions) |
| 0Ch | SI_SFBREFS | Total references to open files (the sum of every SFB's reference count) |
| 0Eh | (none) | Size of a disk buffer, including its header |
| 10h | (none) | Size of an [SFB](#sfb) (larger in BDOS32.SYS) |

### PROGINFO

[DOS_UTL_QRYSCB](../util/#sessions) with AL = 2 fills a PROGINFO structure (see query.inc) at ES:DI with facts about one of a session's programs.

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | PI_NAME | Program name (8 characters) |
| 08h | PI_PFT | Its Process File Table (PSP_PFT): 20 system file numbers, FFh if unused |

### FILEINFO

[DOS_UTL_QRYSCB](../util/#sessions) with AL = 3 fills a FILEINFO structure (see query.inc) at ES:DI with facts about an open file or device.  The fields through FI_REFS match the start of an [SFB](#sfb).

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | FI_NAME | Filename or device name (11 characters) |
| 0Bh | FI_ATTR | Attributes |
| 0Ch | FI_DEVICE | Device driver |
| 10h | FI_CONTEXT | Device context (first cluster if a file) |
| 12h | FI_DRIVE | Drive # (-1 if not a block device) |
| 13h | FI_MODE | Open mode |
| 14h | FI_REFS | # of process handles referring to it (0 if it's not open) |
| 15h | FI_FCB | Nonzero if an FCB opened it |

### NEMOD

The kernel keeps an NEMOD record (see nemod.inc) for each [library](../mmu/#exec) that's loaded, and [DOS_UTL_QRYSCB](../util/#sessions) with AL = 4 copies one (NM_SIZE bytes) to ES:DI.

| Offset | Field | Description |
|--------|-------|-------------|
| 00h | NM_NEXT | Next library's record (0 if none) |
| 02h | NM_NAME | Module name (a length byte and up to 8 characters) |
| 0Bh | NM_PATH | File name (null-terminated) |
| 39h | NM_TILE | Tile that maps each session's copy of its data, or 0 |
| 3Bh | NM_TMPL | Template for that data |
| 3Dh | NM_NUSERS | # of programs that use it |
| 3Fh | NM_USERS | Their IDs, as DOS_UTL_QRYSCB with AL = 2 returns in BX |

{% include footer.html prev="Floating-Point Interface:../fpu/" next="Protected Mode:../mmu/" %}
