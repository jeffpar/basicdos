---
layout: sheet
manual: BASIC-DOS Technical Reference
title: Architecture
permalink: /docs/bdtech/arch/
---

{% include header.html %}

### Components

BASIC-DOS consists of a boot sector and three files: BDIO.SYS and BDOS.SYS, which must be in the root directory of the startup diskette, and COMMAND.COM, which is in its BD\\BIN directory (so the root has nothing that another DOS's files would collide with; see [SYS /D](../../bdman/cmd/external/sys/#dual-booting)):

| File | Contents |
|------|----------|
| (boot sector) | Loads the other files and starts the drivers |
| BDIO.SYS | BASIC Device I/O: the built-in device drivers, followed by their initialization code (devinit) |
| BDOS.SYS | BASIC Disk Operating System: the kernel, followed by its initialization code (sysinit) |
| BD\\BIN\\COMMAND.COM | The BASIC-DOS Command Shell (the default SHELL) |

On an 80386 or later, if the root directory also has BDOS32.SYS, the BASIC Disk Operating System for those processors (as release Disk 1, the 1.44M release diskette, and the demo hard disk do, and so does a FAT32 hard disk that pc.js builds), devinit loads it instead of BDOS.SYS, and sets DOS_CPU (51Ch) to CPUTYPE_80386 (otherwise, it's zero).  BDOS32.SYS is built from the same source, with 32-bit cluster and sector numbers, so it also supports FAT32 volumes (see [Large Volumes](../../bdman/cmd/external/format/#large-volumes)); the HDD driver checks DOS_CPU before it accepts those (or any volume that ends beyond cylinder 1023), and so does anything that reads the kernel's tables (see [SCB](../data/#scb) and [SFB](../data/#sfb), whose cluster fields are larger).

The startup diskette may also contain BDSYS (see [Configuring BASIC-DOS](../../bdman/cfg/)) and a BD directory with the external utilities (in its BIN and BAS subdirectories), drivers (SYS), fonts (FNT), and libraries (DLL), including HELP.COM and HELP.TXT (see [HELP](../../bdman/cmd/external/help/)), which reads HELP.TXT from the BD\\BIN directory of the drive that COMMAND.COM was loaded from.

Unlike PC DOS, there is no separate BIOS-level file (IO.SYS or IBMBIO.COM); BASIC-DOS relies on the ROM BIOS for low-level services, and its device drivers fill the role of IBMBIO.COM.  The initialization code at the end of BDIO.SYS and BDOS.SYS is discarded once it's done, and its memory is reused.

### Boot Process

The boot sector runs in two parts:

1. Part 1 copies the BIOS diskette parameter table (DPT) to low memory (522h) so its values can be tuned, and moves the boot sector to low memory (560h).  It displays "Diskette loading..." (or "Hard disk loading...", which [SYS](../../bdman/cmd/external/sys/), [FORMAT](../../bdman/cmd/external/format/), and pc.js give a hard disk volume's boot sector, replacing the 20 characters after the version number) and waits for a key (or at most 2 seconds), unless [SYS /N](../../bdman/cmd/external/sys/) removed the message, which leaves only a one-tick wait.  The key pressed is saved in BOOT_KEY (52Dh).  It then finds BDIO.SYS, BDOS.SYS, and BDSYS in the root directory.
2. Part 2 loads BDIO.SYS at BIOS_END (970h), hops over its driver headers to find the devinit code that follows them, and jumps to it, passing it the address of the boot code's function for reading a file.  That function (read_file) reads as many sectors at once as it can: each read continues to the end of the track or of the file, whichever is first, as if the file's clusters were contiguous, and if the next cluster turns out to be elsewhere, whatever was read past the current one is discarded.  If such a read fails (eg, because it crosses a 64K DMA boundary), it's retried with a single sector.

A FAT32 volume's boot code (which FORMAT and SYS get from BDBOOT32.SYS, in the root directory) does the same (including the way that it reads files), but its boot sector has room for less of it, after a larger BPB, so the rest is in the volume's sector 3 (one of the reserved sectors that only FAT32 has).  It runs only on an 80386 or later (otherwise, it displays "80386 required"), follows the root directory's cluster chain to find BDIO.SYS, BDOS32.SYS (instead of BDOS.SYS), and BDSYS, and handles **Esc** itself, by booting PCBOOT.SYS (see [Boot Keys](#boot-keys)).  Any other volume uses the boot code that BDIO.SYS begins with, whose sector numbers are also 32 bits, so a FAT16 volume over 32Mb can be booted, too.

#### FAT32 Volume Layout

These are the first sectors of a FAT32 volume created by FORMAT or pc.js.  Sector numbers are relative to the start of the volume (its partition entry, in the disk's sector 0, says where that is), F is the number of sectors in each FAT, and there are always 32 reserved sectors.

| Sector | Contents |
| ------ | -------- |
| 0 | Boot sector (the first 512 bytes of BDBOOT32.SYS, with the volume's own BPB) |
| 1 | FSINFO: the number of free clusters, and the next cluster to try |
| 2 | Unused (zeros); Windows 98 keeps part of its own boot code here |
| 3 | The rest of the boot code (everything after the first 1,024 bytes of BDBOOT32.SYS, padded with zeros) |
| 4-5 | Unused (zeros) |
| 6 | Copy of sector 0 |
| 7 | Copy of sector 1 |
| 8-31 | Unused (zeros) |
| 32 | First FAT (F sectors); its first two entries are reserved, and the third is for cluster 2 |
| 32+F | Second FAT (F sectors) |
| 32+2F | First data sector (cluster 2), where the root directory begins |

For example, a 60Mb volume with 512-byte clusters has 945 sectors in each FAT, so its second FAT is at sector 977 and its root directory is at sector 1922.  The root directory is an ordinary cluster chain, so only its first cluster is sure to be there, and the boot sector can name a different first cluster (at offset 2Ch).

The boot code uses only sectors 0 and 3, the first FAT, and the root directory and files.  The copies in sectors 6 and 7 are written when the volume is created, and aren't updated after that: SYS rewrites only sectors 0 and 3, and BDOS32.SYS updates only sector 1.

Sector 0 contains:

| Offset | Contents |
| ------ | -------- |
| 000h | JMP to the boot code |
| 003h | OEM signature (8 bytes) |
| 00Bh | BPB fields that every FAT volume has |
| 024h | FAT32 fields: sectors per FAT (24h), the root directory's first cluster (2Ch), the FSINFO sector (30h), the sector with the copy of the boot sector (32h), and the drive number, serial number, label, and type (40h-59h) |
| 05Ah | Boot code and messages |
| 1FEh | 55h, AAh |

Sector 1 (FSINFO) contains "RRaA" at 000h, "rrAa" at 1E4h, the number of free clusters at 1E8h, the next cluster to try at 1ECh, and 55h, AAh at 1FEh; everything else is zero.  Sector 3 begins with "32", which the boot sector checks before jumping to it, and doesn't end with 55h, AAh.

The second 512 bytes of BDBOOT32.SYS aren't in a FAT32 volume's reserved sectors: they're the regular boot sector, for other volumes.  A FAT12 or FAT16 volume has only one reserved sector, so its first FAT is at sector 1, and the rest of its boot code is at the beginning of BDIO.SYS.

Devinit reads BDSYS (to honor any SKIP= line), drops its REM lines and empty lines (so that they don't take memory from the SHELLs while they load), and if it's divided into blocks, keeps only the lines of the configuration chosen from its [startup menu](../../bdman/cfg/#startup-menus) (see multi_cfg in multicfg.asm, which follows devinit_end; BDSYS is read after that code, at the next address that's a multiple of 512, so that no sector crosses a 64K DMA boundary, and then moved down to the end of the code, the lines kept are written after BDSYS, and devinit copies them to devinit_end, over multi_cfg, so the menu takes no memory once it has run, and everything after it, including sysinit, sees only those lines; a block's [conditions](../../bdman/cfg/#conditions) are checked against what multi_cfg finds before any driver initializes: the memory sizes and ports from the ROM BIOS (and a COM3 or COM4 that it didn't record, as the COM driver finds them; see [Built-in Drivers](../dev/#built-in-drivers)), the processor from which FLAGS bits it can change, as CPU does, and the adapters as VKD finds them).  It then chains the driver headers together, and sends each driver a DDC_INIT request, starting with CPU (two drivers, the first of which records the processor type, and one of which stays, to manage all memory; see [Protected Mode](../mmu/)), which can't be skipped; each driver reports how much memory it needs, so the drivers end up packed together, and skipped drivers take no memory.  As soon as CPU is initialized, devinit claims the memory it's using from CPU (the drivers, and its own code, BDSYS data, and scratch buffer).  Then it loads BDOS.SYS into a block at the top of conventional memory, followed by a copy of the BDSYS data; the block is a whole number of sectors long, so that it starts on a sector boundary, and no sector read into it crosses a 64K DMA boundary.  In protected mode, devinit loads it right away, since it can still use the boot code only in real mode; in real mode, it waits until the last driver is initialized and moves its own code down to the end of the drivers first, so that memory freed by drivers that unloaded or shrank is available (which matters with 64K).  When the last driver is initialized, devinit frees its blocks, allocates the first free block (right after the drivers, or in protected mode, FDD's [track buffer](../mmu/#pminit)) for BDOS.SYS, and has CPU move it there and "return" to sysinit, which also takes the memory for its tables and its initialization code from CPU, and gets a segment (or selector) for each disk buffer from CPU.  The first CPU driver also applies any MEMSIZE= line, by lowering the BIOS's memory size.

Sysinit then:

- Processes PATHCHAR=, and records the boot key
- Allocates the Session Control Block table (SESSIONS=, which by default depends on the number of SHELL= lines and whether PIPE is loaded) and the System File Block table (FILES=), along with the BPBs, the current directory table, and any extra disk buffers (BUFFERS=)
- Opens the first session's console (the CON= line before the first SHELL= line, or VKD:80,25 by default)
- Processes SWITCHAR= or a `-` boot key (after the first console is open, so that a conflict with PATHCHAR= can be reported)
- Loads any DEVICE= drivers (setting DDPI_VERBOSE for those after a [SWITCHES=/V](../../bdman/cfg/#switches) line), and then opens AUX and PRN (AUX= and PRN=, or COM1 and LPT1 by default), which every session shares
- Opens the console for each additional SHELL= line (its CON= line, or VKD:80,25)
- Opens the DEBUG device (the [DEBUG.COM](../dev/) driver), if installed, for DPRINTF messages, and obtains the FPU function table (FPUTBL), if the FPU driver is present
- Revectors the DDINT_ENTER, DDINT_LEAVE, and DDINT_UTIL entry points (53Fh-54Dh) used by driver interrupt handlers
- Prints the startup banner, and for each SHELL= line (or the default, \\BD\\BIN\\COMMAND.COM), loads the program into the next session with DOS_UTL_LOAD and starts it with DOS_UTL_START

Successive loads of the same program (eg, COMMAND.COM in several sessions) are served from a cached copy of the file, so the disk is read only once.

### Boot Keys

The key pressed at the boot message is saved in BOOT_KEY (52Dh).  These keys have special meanings:

| Key | Effect |
| --- | --- |
| **Esc** | On a diskette, boots from the hard disk instead, if there is one (it isn't saved); on a hard disk, makes devinit's pc_boot copy the first sector of the volume's PCBOOT.SYS (see [SYS /D](../../bdman/cmd/external/sys/#dual-booting)) to 7C00h, clear BOOT_KEY, and jump to it, with DL = the boot drive, if the sector ends with a boot signature |
| **P** | Runs in protected mode, overriding any [CPU=8088](../../bdman/cfg/#cpu) line |
| **R** | Runs in real mode, like `CPU=8088` |
| **V** | Sets DDPI_VERBOSE for every [DEVICE=](../../bdman/cfg/#device) driver, which acts as if it had /V (see [Device Drivers](../dev/)), like a `SWITCHES=/V` line before them all |
| `?` | Acts like **V**, and steps through BDSYS: multi_cfg displays each line that it keeps (which never include empty lines or REM lines) followed by `? `, and **N** drops the line, so nothing that runs later (BDIO's drivers, sysinit, or the DEVICE= drivers) sees it |
| `-` | Makes `-` the switch character, like [SWITCHAR=-](../../bdman/cfg/#switchar) |

### Debug Messages

In DEBUG builds, the [DOS_UTL_DPRINTF](../util/#formatted-output) messages are printed on the DEBUG device, if the DEBUG.COM driver is installed.  The tracing messages are generated only by MAXDEBUG builds (which aren't built by default): each line of a BAS or BAT file as code is generated for it, each variable added or removed, each token parsed, each operator and number during code generation, every DOS function call, cluster reads, new PSPs, CLOCK tick calculations, and null characters (extended keys) read from CON.  DEBUG builds print only unsupported DOS function calls.

### Memory Layout

| Address | Contents |
|---------|----------|
| 0000h | Interrupt vector table (vectors 00h-7Fh) |
| 0200h | In real mode, the critical error handler's stack, in place of vectors 80h-FFh (see [Critical Errors](../dos/#critical-errors)) |
| 0400h | ROM BIOS data area |
| 0500h | BASIC-DOS low memory data: drive info, device list head (50Ah), CPU_TYPE (512h), CPU_HWTYPE (513h), CPU_ARENA (514h), DOS_CPU (51Ch), DPT (522h), BOOT_KEY (52Dh), and the DDINT entry points (530h, called through segment 50h: DDINT_CPU, DDINT_GETVEC, DDINT_SETVEC, DDINT_ENTER, DDINT_LEAVE, and DDINT_UTIL) |
| 0550h | First disk buffer (16-byte header and 512-byte sector; initially the FAT sector the boot code read) |
| 0760h | Second disk buffer (header and 512-byte sector) |
| 0970h | BIOS_END: BASIC Device I/O (BDIO.SYS: the device drivers), followed by the BASIC Disk Operating System (BDOS.SYS) |
| | Resident tables: SCBs, BPBs, current directories, SFBs, and any extra disk buffers (BUFFERS=) |
| | Memory pool: the rest of CPU's arena (programs, COMMAND.COM blocks, and free memory) |

All the disk buffers form a circular chain, ordered from most to least recently used.  Each buffer holds a FAT sector, a directory sector, or a sector of a file that's being read or written in pieces smaller than a sector (whole sectors go directly through the disk drivers, with one request for each run of clusters that are next to each other on disk), and when a sector isn't already in a buffer, the least recently used buffer is reused, except that the most recently used buffer of another kind is never reused, so that DOS can keep working with a directory entry while it updates the FAT (and vice versa).  And when a partial read or write reaches the end of a file's sector, that buffer becomes the least recently used one, since the sector probably won't be needed again.

Finding a sector of a subdirectory means following the directory's cluster chain through the FAT.  On a large volume, a directory that grew over time can have each cluster's FAT entry in a different FAT sector, and a directory with more of those than there are buffers would have to read all of them again for every entry.  So BDOS32.SYS remembers where the last walk through a directory's clusters ended (see dir_lba in disk.asm), and continues from there if the next sector it needs is in the same cluster or a later one.  It forgets that position whenever a drive's buffers are discarded (eg, because its disk was changed), and when a directory is removed.  BDOS.SYS has less memory to spare, so it only avoids the walk when a buffer already has the sector: each directory sector's buffer records its directory and its position there (see dir_buf in disk.asm), and since a removed directory's clusters can be used again, removing one also discards the drive's buffers.

A modified buffer is written when it's reused, and all of a drive's modified buffers are written when a file that was written to is closed, or when a function changes a directory (eg, DOS_DSK_RENAME).  They're written from least to most recently used, so that a file's data and FAT sectors normally reach the disk before the directory entry that refers to them.  DOS_DSK_RESET writes the modified buffers of every drive.  The exceptions are writes to part of a sector of an open volume, which are written immediately.

The memory pool is managed by the CPU driver (see [Protected Mode](../mmu/)): on an 8088 (or in real mode), it's a chain of Memory Control Blocks (see [MCB](../data/#mcb)), as in PC DOS, and in protected mode, a table of physical memory blocks.  [DOS_MEM_ALLOC](../dos/#memory) normally allocates from the bottom of the first free block that's big enough, but with MCBTYPE_HIGH (80h) set in AL, it allocates from the top of the last one.  COMMAND.COM allocates its code, text, variable, and string blocks from the top, so that the memory it frees before running a program stays contiguous.

Unlike PC DOS, BASIC-DOS doesn't give a program all available memory: a COM program gets its file size plus a heap (at least MINHEAP, or 1K, or more if the program requests it; see [COMDATA](../data/#comdata)), or at least half of the available memory if it has no COMDATA, and an EXE program gets its image size (no more of the file than the whole blocks that its header gives, so that anything after them, such as an NE image or overlays, isn't loaded) plus the minimum its header requests (EXE_PARASMIN), plus as much of the maximum (EXE_PARASMAX) as is available, up to 64K (or the minimum, if larger).  This leaves memory available for other sessions, while still giving programs like LINK.EXE (which sizes its stack from the memory it's given) enough room to run.  An EXE program also gets the initial stack that its header requests, with one exception: the stub that LINK gives an NE program by default (which prints "This program cannot be run in DOS mode.") has only 184 bytes for its code, message, and stack, which isn't enough for a BASIC-DOS function (they run on the caller's stack), so in real mode, a program with that stub's initial stack (0000:00B8) starts with 768 more bytes.  In protected mode, an NE program gets a block for each of its segments, the size its segment table gives (plus the heap and stack for DGROUP), and its PSP gets a block of its own (see [Loading Programs](../mmu/#exec)).

### Sessions

Each session is described by a Session Control Block (see [SCB](../data/#scb)), which records the session's console context, standard file handles, current PSP, stack, DTA, CTRL-C and exit handlers, and wait state.

Sessions are scheduled preemptively: hardware interrupt handlers (eg, the CLOCK driver's timer handler) exit through DDINT_LEAVE, which can switch to another runnable session.  A session that's waiting for something (eg, keyboard input or a timer) calls DOS_UTL_WAIT with a wait ID, which makes it non-runnable until a driver calls DOS_UTL_ENDWAIT with the same ID.  With an 8087 (or 80287), each session also has its own FPU state, which the switch saves and restores (see [Floating-Point Interface](../fpu/)).

Code that must not be interrupted by a session switch can use DOS_UTL_LOCK and DOS_UTL_UNLOCK; a switch requested while the session is locked is deferred until it's unlocked.

Each session has its own console context (if it was given one by a CON= line), and keyboard input goes to the context with focus (Shift-Tab switches the focus).  Sessions without a console of their own (eg, the sessions that run the commands of a pipeline) use the handles supplied in their Session Parameter Block (see [SPB](../data/#spb)).  A zero-length write to a pipe marks the end of its data (a reader then gets 0 bytes once the pipe is empty); the command shell does this after the first command of a pipeline, and when a session ends, DOS does the same to its output handle if it's a character device, so every command of a pipeline sees the end of its input.  Similarly, a zero-length read from a pipe means that its reader is done, and when a session ends, DOS does that to its input handle if it's a character device; from then on, writes to the pipe fail (with a write fault) instead of waiting for room.  A session whose program couldn't be loaded never started, so DOS does neither, and the caller can try the load again with the same pipe (eg, after freeing memory).

### Interrupt Vectors

| Vector | Use |
|--------|-----|
| 00h, 04h | Divide error and overflow: DOS displays "Division error" or "Overflow error" (followed by "at cccc:iiii", in DEBUG builds) on the session's console (not STDOUT, which could be redirected, or lost if the program's PSP was overwritten) and terminates the program (exit types EXTYPE_DVERR and EXTYPE_OVERR), as MS-DOS ends a program after "Divide overflow"; the parent isn't aborted, too (unlike a CTRL-C), and a session's last program (eg, COMMAND) gets a CTRL-C signal instead.  DEBUG.COM (as a driver or a program) stops on a divide error first |
| 01h, 03h | Single-step and breakpoint (used by DEBUG builds, where an INT 3 preceded by a NOP is an assertion failure, which is reported on the session's console, too (`Assertion failure at cccc:iiii`), and ends the current program, or halts the system if the session is locked or a driver is handling a hardware interrupt (DEBUG.COM, loaded as a driver, stops at every assertion), while any other INT 3, such as a DBGBRK, is ignored) |
| 20h | Terminate program |
| 21h | DOS functions (see [DOS Functions](../dos/)) |
| 22h | Exit address |
| 23h | CTRL-C handler address |
| 24h | Critical error handler address (see [Critical Errors](../dos/#critical-errors)) |
| 25h, 26h | Absolute disk read and write (not supported; open the volume as a file instead, as described in [File Handles](../dos/#handles)) |
| 27h | Terminate and stay resident (not supported) |
| 28h | Idle notification (not supported) |
| 29h | Fast console output (installed by the VKD driver; otherwise, a default handler that writes with the BIOS) |
| 2Ah | Reserved (default handler only) |
| 2Bh | BASIC-DOS utility functions (see [Utility Functions](../util/)) |
| 2Ch-2Fh | Reserved (default handlers only) |
| 30h | CALL 5 far jump (overlaps vector 31h) |
| 58h-5Bh | The date and time that PCjs saves when a PC or PC XT boots BASIC-DOS (see [Running in PCjs](../pcjs/#clock)) |

Programs should use DOS_MSC_SETVEC (25h) to set vectors 22h, 23h, and 24h, which BASIC-DOS stores in the current session's SCB, rather than writing the vector table directly.  Vectors 80h-FFh aren't available: DOS_MSC_SETVEC ignores them, and DOS_MSC_GETVEC returns 0:0.

{% include footer.html prev="Contents:../" next="DOS Functions:../dos/" %}
