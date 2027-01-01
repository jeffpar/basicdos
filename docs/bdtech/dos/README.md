---
layout: sheet
manual: BASIC-DOS Technical Reference
title: DOS Functions
permalink: /docs/bdtech/dos/
---

{% include header.html %}

BASIC-DOS provides a subset of the PC DOS 2.x function interface, through INT 21h, with the function number in AH.  Unless noted otherwise, functions that can fail return with carry set and an [error code](#error-codes) in AX, and with carry clear on success.  Programs can also use the CP/M-style CALL 5 interface.

Functions not listed below (including any function above 57h) aren't implemented, and return with carry set and AX = ERR_INVALID.

The `DOS_*` names are defined in dosapi.inc (define DOSFUNC before including it).

### Function Summary

#### Console {#console}

| AH | Name | Inputs | Outputs |
|----|------|--------|---------|
| 01h | DOS_TTY_ECHO | | AL = character read from CON and echoed; checks CTRL-C |
| 02h | DOS_TTY_WRITE | DL = character | Writes DL to CON; checks CTRL-C |
| 03h | DOS_AUX_READ | | AL = character read from AUX; checks CTRL-C |
| 04h | DOS_AUX_WRITE | DL = character | Writes DL to AUX; checks CTRL-C |
| 05h | DOS_PRN_WRITE | DL = character | Writes DL to PRN; checks CTRL-C |
| 06h | DOS_TTY_IO | DL = character, or FFh to read | If DL = FFh: ZF clear and AL = character if one is available; no CTRL-C checks |
| 07h | DOS_TTY_IN | | AL = character read from CON; no CTRL-C checks |
| 08h | DOS_TTY_READ | | AL = character read from CON; checks CTRL-C |
| 09h | DOS_TTY_PRINT | DS:DX -> `$`-terminated string | |
| 0Ah | DOS_TTY_INPUT | DS:DX -> input buffer (first byte = maximum characters, including the RETURN) | Second byte = # characters read (excluding the RETURN), followed by the characters; an LF at the beginning of a line is ignored, so that input redirected from a file can be read a line at a time |
| 0Bh | DOS_TTY_STATUS | | AL = FFh if a character is available, 0 if not; checks CTRL-C |
| 0Ch | DOS_TTY_FLUSH | AL = function to invoke afterward (01h, 06h, 07h, 08h, or 0Ah) | Same as the function invoked |

The line editing keys that 0Ah supports are described in [Typing Commands](../../bdman/intro/#typing-commands).

#### Disks and Directories {#disks}

| AH | Name | Inputs | Outputs |
|----|------|--------|---------|
| 0Dh | DOS_DSK_RESET | | Writes all modified disk buffers, and then discards all the buffers; carry set if a write failed |
| 0Eh | DOS_DSK_SETDRV | DL = drive # (0 = A:) | AL = # of drives; carry set if DL is invalid |
| 19h | DOS_DSK_GETDRV | | AL = current drive # |
| 1Ah | DOS_DSK_SETDTA | DS:DX -> DTA | |
| 2Fh | DOS_DSK_GETDTA | | ES:BX -> DTA |
| 36h | DOS_DSK_GETINFO | DL = drive # (0 = default, 1 = A:) | AX = sectors per cluster (FFFFh if invalid), BX = available clusters, CX = bytes per sector, DX = clusters per disk; since these are 16-bit values, BDOS32.SYS returns larger clusters for a volume with more than 65535 of them, and no more than 2Gb (see [DOS_UTL_QRYSCB](../util/#sessions), with AL = 7, for the exact number) |
| 39h | DOS_DSK_MKDIR | DS:DX -> path | Creates the directory |
| 3Ah | DOS_DSK_RMDIR | DS:DX -> path | Removes the directory (which must be empty, and not any session's current directory) |
| 3Bh | DOS_DSK_CHDIR | DS:DX -> path | Changes the current directory of the path's drive |
| 41h | DOS_DSK_DELETE, DOS_DSK_DELNF | DS:DX -> filename; AL = 1 and CX = SIG_BASICDOS ("BD") to delay the disk writes (see below) | Fails with ERR_ACCDENIED if the file is read-only |
| 43h | DOS_DSK_GETATTR, DOS_DSK_SETATTR | AL = 0 (get) or 1 (set), CX = attributes (set only), DS:DX -> file or directory name | CX = attributes (get only); only the read-only (01h), hidden (02h), system (04h), and archive (20h) attributes can be set (the directory and volume attributes in CX are ignored), and not while the volume is open |
| 47h | DOS_DSK_GETCWD | DL = drive # (0 = default, 1 = A:), plus 80h for a path with long names if it fits (in BDOS32.SYS; BDOS.SYS ignores the 80h), or FFh for the directory searched by the DTA's last 4Eh or 4Fh (a BASIC-DOS extension, which in BDOS32.SYS uses long names if the path fits); DS:SI -> 64-byte buffer; or in BDOS32.SYS, DL = 7Fh for the full name of the file that the DTA's last 4Eh or 4Fh found, with DS:SI -> a buffer of CX bytes | Buffer contains the directory's path, without a drive or leading path character (an empty string for the root); for 7Fh, CX = the length of the name (its LFN, or its short name if it has none), and the buffer contains the name and a null if they fit |
| 4Eh | DOS_DSK_FFIRST | CX = attributes (08h alone finds only the volume label), DS:DX -> filespec | DTA filled in (see [FFB](../data/#ffb)) |
| 4Fh | DOS_DSK_FNEXT | DTA from the previous 4Eh or 4Fh | DTA filled in |
| 56h | DOS_DSK_RENAME | DS:DX -> existing filename, ES:DI -> new filename | Same-drive file and directory moves supported; destination must not exist; open files rejected |

Normally, DOS_DSK_DELETE writes the modified directory and FAT sectors to the disk before it returns.  A program that deletes several files in a row can avoid writing the same sectors for each one by using DOS_DSK_DELNF (AX = 4101h) with CX = SIG_BASICDOS, which is a BASIC-DOS extension.  It must then call DOS_DSK_RESET after the last one, even if a deletion failed, and check for an error.  COMMAND's DEL does this for a filespec with wildcards.  The option affects only that call, and volumes without a FAT ignore it.

#### File Handles {#handles}

| AH | Name | Inputs | Outputs |
|----|------|--------|---------|
| 3Ch | DOS_HDL_CREATE | CX = attributes, DS:DX -> filename | AX = handle |
| 3Dh | DOS_HDL_OPEN | AL = mode (see MODE_*), DS:DX -> filename | AX = handle |
| 3Eh | DOS_HDL_CLOSE | BX = handle | The handle is closed even if an error is returned (see below) |
| 3Fh | DOS_HDL_READ | BX = handle, CX = byte count, DS:DX -> buffer | AX = bytes read |
| 40h | DOS_HDL_WRITE | BX = handle, CX = byte count, DS:DX -> buffer | AX = bytes written; CX = 0 sets the file size to the current position |
| 42h | DOS_HDL_SEEK | AL = method (0 = beginning, 1 = current, 2 = end), BX = handle, CX:DX = distance | DX:AX = new position |
| 44h | DOS_HDL_IOCTL | AL = IOCTL code, BX = handle, CX and DX = IOCTL data, DS:SI -> optional IOCTL data | DX = result |
| 45h | DOS_HDL_DUP | BX = handle | AX = new handle for the same file or device, which stays open until all of its handles are closed |
| 57h | DOS_HDL_GETTIME, DOS_HDL_SETTIME | AL = 0 (get) or 1 (set), BX = handle, CX = time (`hour*2048 + minute*32 + second/2`) and DX = date (`(year-1980)*512 + month*32 + day`) (set only) | CX = time and DX = date (get only); a time and date that are set are kept when the file is closed, instead of the time of its last write (setting them for a device or volume does nothing) |

Handles 0-4 are the predefined handles STDIN, STDOUT, STDERR, STDAUX, and STDPRN.  Filenames can also be device names, which end with a colon (eg, `NUL:` or `COM1:`), optionally followed by device-specific parameters (eg, `VKD:40,25`), or for `CON:`, `AUX:`, and `PRN:`, only right after the colon (there's no such device as `CON: 40,25`); without the colon, a name is a file name.  The exceptions are FCB names (which can't contain a colon) and names from a program that isn't a BASIC-DOS program (a COM file without COMDATA, whose PSP_HEAP is zero, an EXE, or one in a V86 machine, which V86.COM marks the same way), or from no program (eg, BDSYS devices): as in DOS, those can omit the colon, except for devices with DDATTR_COLON (BASIC-DOS's own drivers, eg, `PIPE:`), so that BASIC-DOS's device names never hide a DOS program's files.  `CON:`, `AUX:`, and `PRN:` are the session's console, AUX, and PRN devices (see [CON=](../../bdman/cfg/#con), [AUX=](../../bdman/cfg/#aux), and [PRN=](../../bdman/cfg/#prn)), and opening one shares the session's handle for it (`@`*n* is likewise CON in session *n*, which is how one session displays output on another's console, eg, `PRINT "Hello" > @2`, but opening it without write access fails with ERR_ACCDENIED, so that its input can't be read; any other name that begins with `@` is an ordinary file name, as every one is on a machine with 64K or less, whose kernel leaves out the code for other consoles' sessions); if the session has no such device (eg, PRN on a machine without a parallel port), the open fails with ERR_NOFILE, and STDAUX or STDPRN contains SFH_NODEV (FEh), which keeps the handle in use, so that reads and writes fail with ERR_BADHANDLE.  For the same reason, [FILES=](../../bdman/cfg/#files) can't exceed 254.

Each write to a device through a handle is whole, as far as other sessions are concerned: a session that writes to a handle (eg, a console or a pipe that several sessions share, as a program's children do) while another session's write to it is in progress waits until that write is done, so their output never interleaves within a write (although a program's output can still interleave between its writes).  A pending CTRL-C or ABORT ends the wait.

Data written with DOS_HDL_WRITE in pieces smaller than a sector stays in a disk buffer until the buffer is needed for something else, the file is closed, or DOS_DSK_RESET is called, so an error writing it may not be reported until then (if it's reported by DOS_HDL_CLOSE, the handle is closed anyway).  Running out of disk space is still detected by DOS_HDL_WRITE.

A file can be open more than once for reading, but a file opened for writing (MODE_ACC_WO or MODE_ACC_RW, which includes every file opened with 3Ch) can't be open anywhere else.  Opening a file in a way that would violate that rule fails with ERR_SHARE, as does deleting (41h) a file that's open.  Unlike PC DOS 3.x, BASIC-DOS doesn't need SHARE for this, and it ignores the MODE_DENY_* bits for files.  Devices are exempt from that rule, so `CON` can be open for both reading and writing, but a device opened with MODE_DENY_RW can't be open anywhere else (see [Device Sharing](../dev/#device-sharing)).

A filename that is only a drive letter and colon (eg, `C:`) opens the entire volume, whose sectors can then be read (or written) at file offsets of LBA * bytes per sector; the size of the file is the size of the volume.  A file offset is limited to 4GB, so to reach the sectors beyond that, a program can make any sector the handle's origin, with BDOS32.SYS (the only kernel that supports volumes that large): IOCTL_SETDATA (AX = 4401h) with CX:DX = LBA seeks to that sector, and from then on, the handle's offsets and size are relative to it (until the next IOCTL_SETDATA; zero restores the start of the volume).  With BDOS.SYS, it's an error, like any other request that the drive's driver doesn't support.  CHKDSK.BAS uses it, with IOCTL #, to read directories.  For sharing purposes, a volume counts as every file on it: it can be opened for writing only if no file on it is open at all, and while the volume is open, no file on it can be opened in a way that conflicts with that; but it can be opened for reading even while files on it are open for writing (eg, by FORMAT.BAS, which reads the system volume's boot sector, while its output is redirected to a file on that volume), although it may not show their changes until they're closed.  Creating, deleting, or renaming a file, and creating or removing a directory, also fail with ERR_SHARE while the volume is open.  Opening a volume writes any modified buffers for the drive, writing to it discards the drive's buffers, and closing a volume that was written rebuilds its BPB (eg, after it's been reformatted).  Creating a volume (3Ch, which is how OPEN FOR OUTPUT opens it) simply opens it for writing.  A volume whose media is unknown (eg, an unformatted diskette) can still be opened: the media check is done with hard errors treated as FAIL (so there's no critical error prompt), and only an invalid drive is an error; the volume's size is then zero (its size is refreshed from its BPB at every read and write) until the drive's driver is given valid parameters (see IOCTL_SETPARMS in [IOCTL Functions](../dev/#ioctl-functions)), which is how FORMAT.BAS formats a new diskette.

As in PC DOS, running out of disk space isn't an error for DOS_HDL_WRITE, which simply returns fewer bytes than requested.  The functions that write to STDOUT without returning a result (eg, DOS_TTY_WRITE, DOS_TTY_PRINT, and DOS_UTL_PRINTF) can't report that, or any other write error, so DOS records it, and closing the file's last handle returns it: ERR_DISKFULL if the disk was full, or otherwise the error that the write failed with.  That's how COMMAND knows that redirected output couldn't be written.  An IOCTL_OUTSTATUS (07h) request for the file fails with the same error, without closing the file, and clears it, which is how COMMAND reports the error as soon as a PRINT, PRINTF, or WRITE statement ends.

For IOCTL code 00h (IOCTL_GETDATA), DOS returns DX = 80h for a device, or the file's drive # (0-based) for a file, and for a file, code 07h (IOCTL_OUTSTATUS) returns the last write error recorded, if any (see above).  With BDOS32.SYS, code 01h (IOCTL_SETDATA) sets a volume handle's origin (see above).  All other IOCTL codes are passed to the device driver as a DDC_IOCTLIN request (for a volume handle, to the drive's block driver, with the drive # as the unit, and IOCTL errors are returned to the caller rather than reported as critical errors); see [IOCTL Functions](../dev/#ioctl-functions) for the BASIC-DOS-specific codes.

#### File Control Blocks {#fcbs}

On a machine with 64K of memory or less, DOS doesn't keep the code for these functions (about 1.1K), and each of them fails as an unsupported function does (carry set, AX = ERR_INVALID).

| AH | Name | Inputs | Outputs |
|----|------|--------|---------|
| 0Fh | DOS_FCB_OPEN | DS:DX -> unopened FCB | AL = 0 if found (FCB filled in), FFh if not |
| 10h | DOS_FCB_CLOSE | DS:DX -> FCB | AL = 0 if found, FFh if not |
| 11h | DOS_FCB_FFIRST | DS:DX -> unopened FCB (wildcards allowed) | AL = 0 if found (drive # and DIRENT in the DTA), FFh if not |
| 12h | DOS_FCB_FNEXT | DS:DX -> FCB used with 11h | AL = 0 if found (drive # and DIRENT in the DTA), FFh if not |
| 13h | DOS_FCB_DELETE | DS:DX -> unopened FCB (wildcards allowed) | AL = 0 if any files deleted, FFh if not |
| 14h | DOS_FCB_SREAD | DS:DX -> FCB | AL = FCBERR_* result; record read into the DTA |
| 15h | DOS_FCB_SWRITE | DS:DX -> FCB | AL = FCBERR_* result (1 if the disk is full); record written from the DTA |
| 16h | DOS_FCB_CREATE | DS:DX -> unopened FCB | AL = 0 if created (FCB filled in), FFh if not |
| 17h | DOS_FCB_RENAME | DS:DX -> unopened FCB (wildcards allowed), new name at offset 11h | AL = 0 if any files renamed, FFh if not |
| 21h | DOS_FCB_RREAD | DS:DX -> FCB | AL = FCBERR_* result; record FCBF_RELREC read into the DTA |
| 22h | DOS_FCB_RWRITE | DS:DX -> FCB | AL = FCBERR_* result; record FCBF_RELREC written from the DTA |
| 23h | DOS_FCB_SIZE | DS:DX -> unopened FCB, FCB_RECSIZE = record size | AL = 0 if found (FCBF_RELREC = # records), FFh if not |
| 24h | DOS_FCB_SETREL | DS:DX -> FCB | Sets FCBF_RELREC from FCB_CURBLK and FCBF_CURREC |
| 27h | DOS_FCB_RBREAD | CX = # records, DS:DX -> FCB | AL = FCBERR_* result, CX = # records read |
| 28h | DOS_FCB_RBWRITE | CX = # records, DS:DX -> FCB | AL = FCBERR_* result, CX = # records written; CX = 0 sets the file size to FCBF_RELREC records |
| 29h | DOS_FCB_PARSE | AL = parse flags, DS:SI -> filespec, ES:DI -> FCB buffer | AL = 0 (no wildcards), 1 (wildcards), or FFh (invalid drive); DS:SI -> next character |

Any FCB function can be passed an extended FCB (an FCB preceded by 7 bytes, the first of which is FFh and the last of which contains search attributes, or the attributes of a file being created).  FCB functions always use the drive's current directory, and FCB names that are device names (eg, `NUL` or `CON`, without a colon) open the device (except for devices with DDATTR_COLON).

An FCB opens a file read-only, so any number of FCBs (and handles opened for reading) can open the same file; the FCB's first write (or truncation) upgrades it to read-write, which fails (AL = 1) if the file is read-only or already open for writing elsewhere.  Deleting or renaming with wildcards skips files that are read-only, directories, volume labels, or open.  Searches (11h and 12h) keep their position in the FCB's FCB_CURBLK field, so the same FCB must be used to continue a search.

#### Memory {#memory}

| AH | Name | Inputs | Outputs |
|----|------|--------|---------|
| 48h | DOS_MEM_ALLOC | AL = block type (MCBTYPE_*, optionally with MCBTYPE_HIGH), BX = paragraphs | AX = segment; on failure, BX = largest available |
| 49h | DOS_MEM_FREE | ES = segment | ES = 0, and DS = 0 if it was the same segment (the freed segment's selector no longer exists in protected mode); at ring 3, a block that the program doesn't own, or its PSP's, returns ERR_BADADDR (see [Ring 3](../mmu/#ring3)) |
| 4Ah | DOS_MEM_REALLOC | ES = segment, BX = new size in paragraphs | On failure, BX = largest available; in protected mode, a block that can't grow where it is moves to free memory that's large enough, keeping its selector (see [CPU](../mmu/)); at ring 3, a block that the program doesn't own, or its PSP's, shrunk below the PSP, returns ERR_BADADDR (see [Ring 3](../mmu/#ring3)) |

#### Processes {#processes}

| AH | Name | Inputs | Outputs |
|----|------|--------|---------|
| 00h | DOS_PSP_TERM | | Terminates the program (same as INT 20h) |
| 26h | DOS_PSP_COPY | DX = segment | Creates a PSP by copying the current PSP; at ring 3, a block that the program doesn't own returns ERR_BADADDR |
| 4B00h | DOS_PSP_EXEC | DS:DX -> program name, ES:BX -> [EPB](../data/#epb) | Loads and runs the program |
| 4B01h | DOS_PSP_EXEC1 | DS:DX -> program name, ES:BX -> EPB | Loads the program without starting it; EPB_INIT_SP and EPB_INIT_IP are filled in |
| 4B02h | DOS_PSP_EXEC2 | ES:BX -> EPB from DOS_PSP_EXEC1, DX = 0 (or FL_TRAP) | Starts the program loaded by DOS_PSP_EXEC1 (BASIC-DOS only) |
| 4B03h | DOS_PSP_EXEC3 | DS:DX -> program name, ES:BX -> load segment and relocation factor | Loads the program as an overlay; not provided by BASIC-DOS itself (see [Program Loading](#program-loading)) |
| 4B06h | DOS_PSP_EXEC6 | DS:DX -> program name, ES:BX -> EPB, CH = programs the caller will load next | Same as DOS_PSP_EXEC1, but sets aside memory for the programs the caller will load next (BASIC-DOS only) |
| 4Ch | DOS_PSP_RETURN | AL = exit code | Terminates the program |
| 4Dh | DOS_PSP_RETCODE | | AL = exit code, AH = exit type (see [Exit Types](#exit-types)) |
| 50h | DOS_PSP_SET | BX = PSP segment | Sets the current PSP; at ring 3, anything but a PSP in the same session returns ERR_BADADDR |
| 51h | DOS_PSP_GET | | BX = current PSP segment |
| 55h | DOS_PSP_CREATE | DX = segment | Creates a PSP, inheriting the parent's handles; at ring 3, a block that the program doesn't own returns ERR_BADADDR |

#### Miscellaneous {#misc}

| AH | Name | Inputs | Outputs |
|----|------|--------|---------|
| 25h | DOS_MSC_SETVEC | AL = vector #, DS:DX = address | Vectors 80h and up are ignored (see [Critical Errors](#critical-errors)); if DS is the program's PSP block, the vector uses the block's code segment (in protected mode, its code alias; see [Code Aliases](../mmu/#aliases)); a ring 3 program's handler is reflected to, and a vector that it can't hook returns ERR_ACCDENIED (see [Running Programs at Ring 3](../mmu/#ring3)) |
| 2Ah | DOS_MSC_GETDATE | | CX = year (1980-2099), DH = month, DL = day, AL = day of week (0 = Sunday) |
| 2Bh | DOS_MSC_SETDATE | CX = year, DH = month, DL = day | AL = 0 if valid, FFh if not |
| 2Ch | DOS_MSC_GETTIME | | CH = hours, CL = minutes, DH = seconds, DL = hundredths |
| 2Dh | DOS_MSC_SETTIME | CH = hours, CL = minutes, DH = seconds, DL = hundredths | AL = 0 if valid, FFh if not |
| 30h | DOS_MSC_GETVER | | See [DOS_MSC_GETVER](#dos_msc_getver) |
| 33h | DOS_MSC_CTRLC | AL = 0 to get, 1 to set (from DL); AL = 2 (CTRLC_SETSIGS) and DL = 1 or 0 to get exception signals or not (see [Exception Signals](#exception-signals)) | DL = CTRL-C checking state |
| 35h | DOS_MSC_GETVEC | AL = vector # | ES:BX = address (0:0 for vectors 80h and up; for a ring 3 program, unless it's its own session's handler, the address of a stub that chains to it, or 0:0 for a vector that it can't hook; see [Ring 3](../mmu/#ring3)) |
| 3700h | DOS_MSC_GETSWC | | DL = switch character |
| 3704h | DOS_MSC_GETPCH | | DL = path character, DH = system drive letter (BASIC-DOS only; fixed at boot, so programs need to get them only once) |

The path character is set at boot by BDSYS's PATHCHAR setting (`\` by default, or `/`), which also determines the default switch character: `/`, or `-` with `PATHCHAR=/`.  BDSYS's SWITCHAR setting (`-` or `/`), or a `-` boot key, can also change the switch character, but never to the path character, so the two are never the same.  Both are fixed at boot; unlike PC DOS, BASIC-DOS doesn't support AX = 3701h (set switch character), so BDSYS (or the boot key) is the only way to change them.
| 52h | DOS_MSC_GETVARS | DX = SIG_BASICDOS ("BD"), or MSDOS.COM, if it's running, returns DOS's list of lists instead (see [MSDOS.COM](../mmu/#v86)) | ES:BX -> [DOSVARS](../data/#dosvars), ES:DX -> the active SCB's offset (for facts about the system, see [SYSINFO](../data/#sysinfo)) |

### Differences from PC DOS

#### DOS_MSC_GETVER {#dos_msc_getver}

Returns the BASIC-DOS version, whose major number is 2, so that PC DOS 2.x programs pass their version checks:

- AL = major version
- AH = minor version
- BX = 4442h ("BD" in memory; SIG_BASICDOS in dosapi.inc), which identifies BASIC-DOS, since a PC DOS 2.x BX holds an OEM number and serial number instead (a COM program that requires BASIC-DOS can include chkdos.inc at the start of its code, which checks BX, and on any other DOS, prints `BASIC-DOS required` and ends with exit code 1)
- CH = revision letter ('A' through 'Z'), or 0 if none (eg, 2.10A returns AL = 2, AH = 10, and CH = 'A')
- CL = internal state: bit 0 is set in DEBUG builds, bit 1 is set if the kernel is BDOS32.SYS (which supports FAT32 volumes and long filenames), and bits 6-7 are the processor's type (0 for an 8088 or 8086, 1 for an 80186, 2 for an 80286, and 3 for an 80386 or later), whatever mode it's in (eg, in a BAT file, `DOS &H3000 : C = DOS(2) AND 128` makes C nonzero on an 80286 or later)

A program that demands one exact version, by following the INT 21h with `XCHG AH,AL` and `CMP AX,imm16` (as EXE2BIN 3.20 does, comparing with 0314h), gets that version instead: when the byte at the caller's CS:IP+2 is 3Dh, AX returns the word that follows it, byte-swapped.

#### Memory Allocation

DOS_MEM_ALLOC takes a block type in AL, which the CPU driver records with the block (see CPU_SETBLK), along with its owner (the current PSP).  Types include MCBTYPE_NONE (0) and the types COMMAND.COM uses for its own blocks ('C' code, 'F' function, 'V' variable, 'S' string, 'T' text, 'A' array, and 'E' for the environment it builds for programs).  Setting bit 7 of AL (MCBTYPE_HIGH) allocates the block from the top of the last free block that's large enough, rather than the bottom of the first, so that long-lived blocks don't fragment the memory below them.  DOS ignores AL, so a program written for DOS may not set it; under MSDOS.COM, AL is ignored for those programs (see [Missing DOS Services](../mmu/#msdos)).  A request for 0 paragraphs gets 1, since CPU has no empty blocks.

Programs aren't given all available memory when they're loaded (see [Memory Layout](../arch/#memory-layout)), so a program doesn't need to shrink its memory before allocating more.

#### Program Loading

DOS_PSP_EXEC1 (4B01h) is the undocumented PC DOS function that debuggers use to load a program without starting it.  BASIC-DOS adds DOS_PSP_EXEC2 (4B02h), which starts a program loaded by DOS_PSP_EXEC1 and, like DOS_PSP_EXEC, returns when the program ends; the current PSP must still be the new program's PSP, and DX must be 0, or FL_TRAP (0100h) to start the program with its trap flag set (eg, for a debugger's T command).  BASIC-DOS also adds DOS_PSP_EXEC6 (4B06h), which is DOS_PSP_EXEC1 for a caller that will load more programs next, with CH = the number of those programs (COMMAND.COM passes the number of commands that follow in a pipeline).  Only DOS_PSP_EXEC6 reads CH, so older programs, which never use subfunction 6, never request a reservation by accident.

The kernel also tells a debugger about everything it loads, with INT 68h, the vector of WDEB386's real-mode interface (two of the function numbers are WDEB386's, but the registers aren't):

- AH = 70h (SYMN_FILE) when it opens the file of a program, a library, or a DEVICE= driver (including one that's loaded later, on demand), with DS:DX -> the path it used.
- AH = 50h (SYMN_SEG) when it knows where part of that file is, with DS = what owns it (a program's PSP, which is the current one; a library's record; a driver's block), and a type in AL: 00h (SYMT_SEG) for each segment of an NE program or library, with DX = its number and CX = its selector; 80h (SYMT_FLAT) for each object of an LE program, with SS:DI -> a SYMPARMS structure (the object's number, its machine's 32-bit code selector, its linear address in the machine, and its length); and 20h (SYMT_IMAGE), with CX = the segment or selector of a program's entry point, once for every program, after any of the others, or with CX = the segment of a driver's image, once its initialization has succeeded.
- AH = 4Eh (SYMN_FREE) when it's about to free all of an owner's memory (BX), as it does when a program ends or can't be loaded, or the last program that uses a library ends.

A debugger is a DEVICE= driver, so the system's own files are reported once all of those are loaded: BDOS.SYM (or BDOS32.SYM), as a SYMT_IMAGE with DS = the kernel's data and CX = its code, and then BDIO.SYM, with a SYMN_SEG of type 10h (SYMT_DEV) for each built-in driver in the driver list (CX = its segment, and DX = the segment of what follows it, which is all that limits it in real mode); that file holds every built-in driver's symbols, one map after another, and each driver's device name says which map is its.  The kernel follows the last driver in the list, so DX is DS in the last of those reports, which tells the debugger that the file's other drivers aren't in memory (DEBUG removes their maps).  A DEVICE= driver that's loaded before the debugger isn't reported.

The definitions are in symapi.inc (and SYMPARMS in sym.inc).  A handler preserves every register; it can call DOS, and allocate memory that the owner owns (which DOS frees after SYMN_FREE), as the [DEBUG](../../bdman/cmd/external/debug/#symbols) driver does to load each symbol file.  With no debugger, the vector points to an IRET in the kernel.

DOS_PSP_EXEC3 (4B03h, Load Overlay) loads a program's image (an EXE file's without its header) at the load segment, with each of an EXE file's relocations adjusted by the relocation factor, and without a PSP or any memory allocation.  The kernel doesn't provide it (it returns ERR_INVALID), since it's rarely used and runs DOS calls on the caller's stack, which can be very small for this function: Borland C's `exec` functions copy a stub to the top of the program's memory, which calls it with about 140 bytes of stack, to load another program over the program itself.  [MSDOS.COM](../../bdman/cmd/external/msdos/) provides it, by hooking INT 21h and loading the program on a stack of its own, in real mode or in a [V86](../../bdman/cmd/external/v86/) machine (in protected mode on an 80386, MSDOS runs itself in one, with `START V86 MSDOS`, as COMMAND does for a real-mode program that protected mode can't load).

An EXE file's maximum allocation (usually FFFFh, "all the memory") is honored, as in PC DOS, but only up to a fair share of the free memory: 1/N, where N is one plus the number of other sessions that have loaded a program, plus the number of programs the caller said it will load next.  A program never gets less than its minimum allocation, if that much is available.  So a program that needs nearly all of memory (eg, WOLF3D.EXE) gets it when the other sessions are idle, two sessions each running a program split the memory, and the stages of a pipeline each get a share.

BASIC-DOS also stores additional information in the PSP, in fields that PC DOS leaves unused (see [PSP](../data/#psp)): the session number (PSP_SCB), the program's initial stack and start address, its heap, its exit code and exit type, and command-line switches parsed by DOS_UTL_PARSESW.

As in PC DOS, a new program gets a copy of its environment (EPB_ENVSEG, or if that's zero, its parent's environment) in a block of its own (type MCBTYPE_EBLK, at the top of memory), which is freed when the program ends, so a program can resize or free its environment (eg, a bound OS/2 program's DOS stub does) without affecting its parent.  After the environment's strings, where DOS 3.0 and up put a count (1) and the program's full name, the copy has a count of 0 and an empty string, so a program that looks for its name there finds none (eg, NetWare 386's SERVER.EXE, which then says `File "" not found.`), unless [MSDOS.COM](../mmu/#msdos) runs it, which provides the name.  COMMAND.COM gives every program it runs an environment (a block of its own, which exists only while the program runs) containing COMSPEC (the path of COMMAND.COM) and PATH (the current [PATH$](../../bdman/cmd/basic/func/#path)), mainly for older programs (eg, MAKE) that use them to find and run other programs; and COMMAND.COM itself, before its startup commands, sets a string variable from each variable in its own environment except COMSPEC (eg, PATH sets PATH$), and then frees it.  A SHELL's environment holds the [variables](../../bdman/cfg/#variables) that BDSYS sets before its SHELL line, which MultiConfig (in BDIO.SYS's initialization code) writes after the line as environment strings, and which sysinit copies into a block for each SHELL as it loads it (the SHELL gets its own copy).

For the same reason, COMMAND.COM supports `COMMAND /C command`, which is how the C runtime's system() function runs a command: the command is run, and then COMMAND.COM exits, with ERRORLEVEL as its exit code.  Unlike PC DOS, whose COMMAND /C always returns 0, this lets a program like MAKE stop when a command fails.  `COMMAND /W command` does the same, but if COMMAND.COM is its session's first program (PSP_PARENT is zero, and it isn't a SHELL), it waits for a key before it exits, since its console closes with the session.

A command whose arguments are invalid doesn't display `Syntax error` itself: it ends with exit code 80 (ERR_USAGE, which isn't a DOS error; a BAS file uses `END 80`), and COMMAND.COM then runs `HELP name` (name without any path or extension), which displays the command's HELP.TXT entry (starting with its `Usage:` line), and sets ERRORLEVEL to 1 (see [Usage Errors](../../bdman/cmd/#usage-errors)); if the program was the first command of a pipeline, HELP's output goes through the pipe; a program with no entry in HELP.TXT (eg, one of the demos) displays its own usage and ends with exit code 1 instead.  A program with no parent (PSP_PARENT is zero), such as a pipeline stage after the first, which runs in a session of its own, displays `Usage error` itself instead, since no COMMAND.COM sees its exit code.  Without /C, any commands following COMMAND are run as startup commands (see [COMMAND](../../bdman/cmd/external/command/)), and COMMAND.COM keeps running.

#### Files

Any filename passed to a handle function (or to FFIRST, DELETE, RENAME, MKDIR, RMDIR, CHDIR, or EXEC) may include a path, whose directory names are separated by the session's path character (DOS_MSC_GETPCH), not by both `\` and `/` as in PC DOS.  FCB functions always use the drive's current directory.  A subdirectory grows by a cluster whenever a new entry doesn't fit.  Same-drive renames can move files and directories without copying their data; existing destinations and open source files are rejected.  Directory moves update the ".." entry and reject destinations within the moved subtree.  Current directories and open child files remain valid because their directory cluster identities are unchanged.  Cross-drive moves are not supported.  A read-only file can't be opened for writing (3Dh with MODE_ACC_WO or MODE_ACC_RW), replaced (3Ch), or deleted (41h); each fails with ERR_ACCDENIED, as does writing to a read-only file through an FCB.  As in PC DOS, a file that 3Ch creates with the read-only attribute is writable through the handle that 3Ch returns.  INT 25h and INT 26h aren't supported, and won't be; for absolute disk reads and writes, open the volume as a file instead (see [File Handles](#handles)).  Block device errors are reported to the session's critical error handler (see [Critical Errors](#critical-errors)).

In BDOS32.SYS, a path component that isn't a valid 8.3 name (and has no wildcards) is a long filename (LFN): up to 255 ASCII characters, ending at a control or non-ASCII character or one of `" / : < > \ |`, with any trailing spaces and periods dropped.  A search compares the directory's VFAT LFN entries with it, in any case, and then uses the short name that follows them, so FFIRST and FNEXT, 47h (current directory) with an ordinary drive #, and the SFB see only short names; 47h with DL = 7Fh returns the full name of the file that FFIRST or FNEXT found (DIR prints it after each file's time), and 47h with DL = FFh returns the searched directory's path with the long names of its directories, if it fits in 64 bytes (or else with short names); 47h with 80h added to the drive # does the same for a current directory (the prompt, CD, and CURDIR$ use it).  A component with wildcards that isn't an 8.3 filespec (eg, `*notes*` or `*.html`) is an LFN pattern, which FFIRST and FNEXT (and so DEL and other commands that search) compare with each file's LFN, or with its short name if it has none, in any case; `*` matches any number of characters, and `?` exactly one, and a pattern that ends with `.*` also matches a name with no period there (so Tab completion searches for the characters typed followed by `**.*`, which BDOS.SYS treats as `*.*`).  An 8.3 filespec (eg, `*.TXT`) still matches short names only.  The kernel keeps the last 4 patterns in slots, and the FFB's name field records a pattern's slot and generation, so an FFB whose slot has since been reused for another pattern finds no more files.  Creating a file or directory (or renaming one) with a long name writes its LFN entries before its short-name entry, whose name is made the way Windows 95 makes one (eg, `MEETIN~1.TXT`, with the lowest unused number).  Deleting, renaming, or moving any file or directory, by handle function or FCB, also marks its LFN entries deleted, and LFN entries never match a search, so a directory that held long names can be removed.  On an FSD drive (CD-ROM or network), a long name can't be created, and a search for an LFN pattern fails with ERR_ACCDENIED.  BDOS.SYS has none of this: it shortens names to 8.3, as PC DOS does, and like PC DOS, can't remove a directory that still has LFN entries.

BASIC-DOS doesn't store the path of each current directory, only the directory's first cluster (in a table with one entry per drive for each session), so DOS_DSK_GETCWD rebuilds the path by following ".." entries up to the root.  The last path it built is saved, and is returned without reading the disk if the same directory is requested again (in the same form, with long or short names), until a directory is renamed, moved, or removed, or another request finds that the drive's media may have changed.  DOS_DSK_GETCWD doesn't check the media itself when it returns the saved path, so displaying the prompt doesn't access a diskette.

#### Sessions

Each session has its own current drive, current directory for every drive, DTA, switch and path characters, CTRL-C state, and exit, CTRL-C, and critical error handlers, all of which are stored in its [SCB](../data/#scb).  For example, DOS_MSC_SETVEC with vector 23h changes only the current session's CTRL-C handler.

### Exception Signals {#exception-signals}

A program can ask for its divide and overflow errors as signals to its CTRL-C handler (the INT 23h vector that it sets with DOS_MSC_SETVEC), instead of having DOS report them and end it, with DOS_MSC_CTRLC (33h), AL = 2 (CTRLC_SETSIGS), and DL = 1 (or 0 to stop).  This applies to that program only: every program starts without signals, so a program's children get DOS's handling, unless they ask too.  A divide error is INT 00h (eg, DIV or IDIV, or FPU's division by zero), and an overflow is INT 04h (INTO, or FPU's overflow or invalid result).

The handler is entered with:

- AH = 0FFh (CTRLC_SIGNAL), which a CTRL-C never has (its AH is the number of the DOS function that was interrupted)
- AL = EXTYPE_DVERR (4) for a divide error, or EXTYPE_OVERR (5) for an overflow
- its other registers as they were at the exception
- its own stack as the exception left it, with the program's AX and DOS's return address pushed on it, so the handler can find the frames below

If the handler returns with RETF and carry set, or returns at all from a divide error, DOS reports the error and ends the program, as it would have without signals (resuming after a divide error would run the DIV again on an 80286 or later).  An IRET from an overflow resumes the program after its INT 04h (or INTO), with its AX restored.  A handler that never returns (eg, COMMAND.COM's, which makes the error a BASIC runtime error) is fine, too.  While DOS or an interrupt handler is running, or at ring 0 with ring 3 programs, DOS handles the error itself.

### Critical Errors {#critical-errors}

When a block device request fails (eg, a diskette drive isn't ready, or a diskette is write-protected), DOS calls the session's critical error handler (INT 24h) with the same inputs as PC DOS:

| Register | Contents |
|----------|----------|
| AH | Bit 0 (CRERR_WRITE) set if the request was a write; bits 1-2 (CRERR_AREA) = disk area of the failing sector (0 = reserved, 1 = FAT, 2 = directory, 3 = data); bit 3 (CRERR_FAILOK), bit 4 (CRERR_RETRYOK), and bit 5 (CRERR_IGNOREOK) set for each allowed response (bit 7 is always clear, since character devices don't report critical errors) |
| AL | Drive # (0 = A:) |
| DI | Error code: 0 (write protect), 1 (unknown unit), 2 (not ready), 3 (unknown command), 4 (data/CRC), 6 (seek), 7 (unknown media), 8 (sector not found), 10 (write fault), 11 (read fault), or 12 (general failure); ie, the [error code](#error-codes) minus 19 |
| BP:SI | Address of the device driver header |

The handler returns its response in AL: 0 (CRERR_IGNORE) to treat the request as completed, 1 (CRERR_RETRY) to reissue it (the driver resumes at the failing sector), 2 (CRERR_ABORT) to terminate the program, or 3 (CRERR_FAIL) to fail the DOS function with the error code in [Error Codes](#error-codes) (19-31).  IGNORE is allowed only for read and write requests (eg, not when the drive's BPB can't be built); if the handler returns IGNORE when it isn't allowed, or any other unrecognized response, the request fails.  ABORT ends the program with exit type EXTYPE_ERROR and exit code 255 (0FFh) as soon as the DOS function returns, so DOS unwinds normally first; if the program is a session's shell, which can't be terminated, ABORT behaves like CTRL-C (without the echo).

When a write fails with any response but RETRY (even IGNORE), DOS abandons every unwritten change to that drive, by discarding the drive's disk buffers, so that a change that isn't on the disk (eg, a new directory entry on a write-protected diskette) doesn't appear to be, and isn't written later (perhaps to another diskette).  If a file that's been written to is open on the drive, the changes are kept, since the file's clusters may depend on them; closing the file tries once more to write them, and if that fails, they're discarded.

The handler is called on a DOS stack (ERR_STACK_SIZE, 512 bytes, in dos.inc), which in real mode is the second half of the interrupt vector table (0:200h-0:3FFh), so interrupt vectors 80h-FFh don't exist: DOS_MSC_SETVEC ignores them, DOS_MSC_GETVEC returns 0:0 for them, and programs must not write them directly.  In protected mode, the stack is in the kernel's data instead, but the vectors are unavailable there as well.  The handler gets its own stack, since the stack of the program that called DOS may have little room to spare, and with the session locked, so no other session runs until the handler returns; a critical error inside the handler itself fails immediately.  As in PC DOS, a handler should limit itself to console functions (01h-0Ch) and must not call functions that use the disk; a CTRL-C typed while the handler is running ends the handler with an ABORT response.

In protected mode, programs run at ring 3 (unless BDSYS has `RING=0`; see [RING](../../bdman/cfg/#ring)), and a handler that a ring 3 program installs runs at ring 3, on the stack of the program that called DOS rather than a DOS stack (which ring 3 code can't use), with BP:SI pointing to a copy of the device driver header on that stack (since ring 3 code can't read the driver's memory either).  The handler's own DOS calls run on DOS's stack, so the program's stack needs room only for the copy (18 bytes), the handler's 6-byte return address, and whatever the handler itself pushes.  A ring 3 program's CTRL-C handler also runs at ring 3, on the program's stack, as in PC DOS.

The default handler displays the traditional message and prompt on the session's console and reads the response (A, R, I, or F; CTRL-C is ABORT); for example:

	Not ready error reading drive B
	Abort, Retry, Fail? 

"Ignore, " appears only when IGNORE is allowed.  A session whose input isn't its console (eg, a command after the first in a pipeline) gets the message but no prompt, and its response is FAIL.  Programs install their own handler with DOS_MSC_SETVEC (vector 24h), which affects only the current session (see [Sessions](#sessions)); DOS restores the previous handler when the program ends.

### Exit Types

DOS_PSP_RETCODE returns one of these exit types in AH:

| Value | Name | Meaning |
|-------|------|---------|
| 0 | EXTYPE_NORMAL | Normal termination |
| 1 | EXTYPE_CTRLC | Terminated by CTRL-C |
| 2 | EXTYPE_ERROR | Terminated by a critical error |
| 3 | EXTYPE_KEEP | Terminated and stayed resident (not supported)|
| 4 | EXTYPE_DVERR | Terminated by a divide error (BASIC-DOS only) |
| 5 | EXTYPE_OVERR | Terminated by an overflow error (BASIC-DOS only) |
| 6 | EXTYPE_ABORT | Session aborted with CTRL-ALT-DEL (BASIC-DOS only) |
| 7 | EXTYPE_FAULT | Terminated by a CPU fault in protected mode (BASIC-DOS only) |

When DOS_PSP_RETCODE reports EXTYPE_CTRLC, BASIC-DOS also signals CTRL-C to the caller (without echoing it again), so a CTRL-C ripples up through every parent whose CTRL-C handler terminates it (eg, from MASM to MAKE to COMMAND, which then abandons any BAT or BAS files that were running and returns to its prompt).  The exit type is reset to EXTYPE_NORMAL first, so if the caller's handler restarts the call, it returns the exit code with EXTYPE_NORMAL.

A divide or overflow error or a CPU fault (EXTYPE_DVERR, EXTYPE_OVERR, or EXTYPE_FAULT) doesn't ripple that way: DOS has already reported it, so the parent gets the exit code (FFh) and continues (eg, a BAT or BAS file sees an ERRORLEVEL of 255).

FPU reports a floating-point division by zero with INT 00h and an overflow (or invalid result) with INT 04h, as if the CPU had.  COMMAND.COM asks for [exception signals](#exception-signals), so those errors in a BAS or BAT program, or at the prompt, become BASIC runtime errors that ON ERROR can trap, while any other program still ends as described above.  COMMAND.COM detects integer overflow itself, without INTO.

When a session's last program ends, its session closes, and when no session is left, DOS displays "System halted" and stops.  An ABORT (CTRL-ALT-DEL), a critical error ABORT, or a divide, overflow, or CPU fault doesn't end a session's last program, though: it becomes a CTRL-C signal to the program instead, which a shell answers by returning to its prompt.  DOS sets PSP_SHELL in the PSP of each session's SHELL (the first program of a session that BDSYS defines), so that the program can tell that its exit would close the session; COMMAND.COM ignores EXIT (and `/C`'s exit) when it's set.

However a program terminates, any of vectors 00h, 01h, 03h, 04h, 08h, 09h, 12h, 1Bh, 1Ch, 21h, and 2Fh that still points into its memory is restored to the value it had when BASIC-DOS started, since some programs (eg, DEBUG, MSBASIC, and programs built with C or Pascal runtimes) hook those vectors directly and restore them only when they exit normally (and MSDOS.COM relies on it to remove its INT 12h, 21h, and 2Fh hooks).

COMMAND.COM redirects its STDIN and STDOUT (eg, for `>`, a pipe, LPRINT, or PRINT #) by writing other system file handles over them in its PSP_PFT, which it restores afterward, so it records the originals in its PSP (see [PSP_HDLFREE](../data/#psp)).  If it's ended before restoring them (eg, by KILL), DOS puts them back before closing its handles, so that each file and device is closed as many times as it's referenced (otherwise, a console could stay open after its session ended).

### Error Codes

| Value | Name | Meaning |
|-------|------|---------|
| 1 | ERR_INVALID | Invalid function |
| 2 | ERR_NOFILE | File not found |
| 3 | ERR_NOPATH | Path not found |
| 4 | ERR_NOHANDLE | Out of handles |
| 5 | ERR_ACCDENIED | Access denied |
| 6 | ERR_BADHANDLE | Invalid handle |
| 7 | ERR_BADMCB | Invalid MCB |
| 8 | ERR_NOMEMORY | Out of memory |
| 9 | ERR_BADADDR | Invalid memory segment |
| 11 | ERR_BADFORMAT | Invalid format (eg, a DEVICE= file that isn't a driver, or a program that can't be loaded) |
| 15 | ERR_BADDRIVE | Invalid drive |
| 16 | ERR_CURDIR | Attempt to remove a current directory |
| 17 | ERR_NOTSAME | Not the same device |
| 19 | ERR_WRPROTECT | Write-protected disk |
| 20 | ERR_BADUNIT | Unknown unit |
| 21 | ERR_NOTREADY | Drive not ready (eg, no diskette) |
| 22 | ERR_BADCMD | Unknown command |
| 23 | ERR_CRC | Data error (CRC) |
| 25 | ERR_SEEK | Seek error |
| 26 | ERR_BADMEDIA | Unknown media type |
| 27 | ERR_NOSECTOR | Sector not found |
| 28 | ERR_NOPAPER | Printer out of paper |
| 29 | ERR_WRFAULT | Write fault |
| 30 | ERR_RDFAULT | Read fault |
| 31 | ERR_GENFAIL | General failure (any other device error) |
| 32 | ERR_SHARE | Sharing violation (the file is already open) |
| 39 | ERR_DISKFULL | Disk full |
| 40 | ERR_BADSESSION | Invalid session (BASIC-DOS only) |
| 41 | ERR_NOSESSION | Out of sessions (BASIC-DOS only) |
| 42 | ERR_BADMODE | Real-mode program, which protected mode can't load (BASIC-DOS only) |

Errors 19-31 are device errors, as in DOS 3.x; a critical error handler gets the same error minus 19 (see [Critical Errors](#critical-errors)).

These codes aren't BASIC's error numbers: COMMAND.COM converts a DOS error to one of Microsoft BASIC's runtime errors (eg, ERR_NOTREADY is "Disk not ready", 71), which [ERR](../../bdman/cmd/basic/func/#err) returns, and which the BAS utilities use as their exit codes (see [Exit Codes](../../bdman/cmd/#exit-codes)).

{% include footer.html prev="Architecture:../arch/" next="Utility Functions:../util/" %}
