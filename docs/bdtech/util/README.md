---
layout: sheet
manual: BASIC-DOS Technical Reference
title: Utility Functions
permalink: /docs/bdtech/util/
---

{% include header.html %}

BASIC-DOS provides a set of utility functions through INT 2Bh, with the function number in AH.  The `DOS_UTL_*` names are defined in dosapi.inc (define DOSFUNC before including it), and the DOSUTIL macro (in macros.inc) generates the calls:

	DOSUTIL	STRLEN			; MOV AH,DOS_UTL_STRLEN / INT 2Bh

Utility functions differ from DOS functions in a few ways, because some of them are called from interrupt handlers:

- They don't enable interrupts, clear carry, or check for CTRL-C on entry; functions that can fail set carry on failure and clear it on success, and others leave carry unchanged unless noted
- Function numbers beyond the end of the table return immediately, without setting carry
- INT 2Bh with AH set to a DOS function number plus 80h calls that DOS function without the usual entry processing; DOS_UTL_HDLCTL (C4h) is DOS_HDL_IOCTL (44h) called this way

At ring 3, DOS_UTL_HPRINTF, DOS_UTL_WAIT, DOS_UTL_ENDWAIT, DOS_UTL_HOTKEY, DOS_UTL_LOCK, and DOS_UTL_UNLOCK return ERR_ACCDENIED (see [Running Programs at Ring 3](../mmu/#ring3)).

Device drivers can also call DOS_UTL_WAIT, DOS_UTL_ENDWAIT, DOS_UTL_HOTKEY, DOS_UTL_LOCK, and DOS_UTL_UNLOCK with a far call to DDINT_UTIL (0050:0049h), with AH set to the function number, which avoids the stack overhead of an INT 2Bh call.

### Function Summary

| AH | Name | Description |
|----|------|-------------|
| 00h | [DOS_UTL_STRLEN](#strings) | Returns the length of a null-terminated string |
| 01h | [DOS_UTL_STRSTR](#strings) | Finds a string within another string |
| 02h | [DOS_UTL_STRUPR](#strings) | Converts a string to upper case |
| 03h | [DOS_UTL_PRINTF](#formatted-output) | printf to the console (STDOUT) |
| 04h | [DOS_UTL_HPRINTF](#formatted-output) | printf to a system file handle |
| 05h | [DOS_UTL_DPRINTF](#formatted-output) | printf to the DEBUG device, if any |
| 06h | [DOS_UTL_SPRINTF](#formatted-output) | sprintf to a buffer |
| 07h | [DOS_UTL_TPRINTF](#formatted-output) | printf to the console with typed parameters (used by PRINTF USING) |
| 08h | [DOS_UTL_ITOA](#numbers) | Converts a 32-bit number to a string |
| 09h | [DOS_UTL_ATOI16](#numbers) | Converts a string to a validated 16-bit number |
| 0Ah | [DOS_UTL_ATOI32](#numbers) | Converts a string to a 32-bit number |
| 0Bh | [DOS_UTL_ATOI32D](#numbers) | Converts a decimal string to a 32-bit number |
| 0Ch | [DOS_UTL_TOKEN1](#parsing) | Splits a string into whitespace-separated tokens |
| 0Dh | [DOS_UTL_TOKEN2](#parsing) | Splits a string into BASIC tokens |
| 0Eh | [DOS_UTL_TOKID](#parsing) | Looks up a token in a sorted token table |
| 0Fh | [DOS_UTL_PARSESW](#parsing) | Parses command-line switches |
| 10h | [DOS_UTL_GETDEV](#devices) | Returns the driver header for a device name |
| 11h | [DOS_UTL_GETCSN](#sessions) | Returns the current session number |
| 12h | [DOS_UTL_QRYSCB](#sessions) | Returns information about a session (or a program, an open file, a library, a driver, a drive, or the system) |
| 13h | [DOS_UTL_LOAD](#sessions) | Loads a program into a new session |
| 14h | [DOS_UTL_START](#sessions) | Starts a session |
| 15h | [DOS_UTL_STOP](#sessions) | Stops a session (not implemented yet) |
| 16h | [DOS_UTL_END](#sessions) | Ends the current program in a session, or the session |
| 17h | [DOS_UTL_WAITEND](#sessions) | Waits for all programs in a session to end |
| 18h | [DOS_UTL_YIELD](#scheduling) | Lets another session run |
| 19h | [DOS_UTL_SLEEP](#scheduling) | Sleeps for a number of milliseconds |
| 1Ah | [DOS_UTL_WAIT](#scheduling) | Waits on an ID |
| 1Bh | [DOS_UTL_ENDWAIT](#scheduling) | Ends a wait on an ID |
| 1Ch | [DOS_UTL_HOTKEY](#scheduling) | Notifies DOS of a hotkey (used by the console drivers) |
| 1Dh | [DOS_UTL_LOCK](#scheduling) | Locks the current session (disables session switches) |
| 1Eh | [DOS_UTL_UNLOCK](#scheduling) | Unlocks the current session |
| 1Fh | [DOS_UTL_QRYMEM](#memory) | Returns information about a memory block |
| 20h | [DOS_UTL_TERM](#programs) | Terminates the program with an exit code and type |
| 21h | [DOS_UTL_RESTART](#programs) | Restarts the system |
| 22h | [DOS_UTL_GETDATE](#date-and-time) | Returns the date, including a packed date |
| 23h | [DOS_UTL_GETTIME](#date-and-time) | Returns the time, including a packed time |
| 24h | [DOS_UTL_INCDATE](#date-and-time) | Advances a date by one day |
| 25h | [DOS_UTL_EDITLN](#console) | Reads an edited line of console input |
| 26h | [DOS_UTL_SOUND](#sound) | Plays a sound for a number of clock ticks |
| 27h | [DOS_UTL_ALIAS](#memory) | Returns a code segment for a memory block, or the reverse |
| 28h | [DOS_UTL_MAPSEG](#memory) | Returns a selector for a real-mode segment, or a word below 1Mb |

### Strings

**DOS_UTL_STRLEN (00h)**: DS:SI -> null-terminated string.  Returns AX = length.

**DOS_UTL_STRSTR (01h)**: CS:SI -> null-terminated string to find (in the caller's code segment), ES:DI -> null-terminated string to search.  On a match, carry is clear and DI is updated to the position of the match; otherwise, carry is set.

**DOS_UTL_STRUPR (02h)**: DS:SI -> string, CX = length (0 if null-terminated).  Converts the string to upper case.

### Formatted Output

**DOS_UTL_PRINTF (03h)** prints to STDOUT, using a format string stored in the code segment immediately after the INT 2Bh instruction (DOS skips over it when returning).  All other parameters are pushed on the stack from right to left, and removed by the caller after the call (eg, with ADD SP,N*2).  Returns AX = # of characters printed.  The PRINTF macro takes care of all of this:

	PRINTF	<"%d files, %ld bytes",13,10>,cx,ax,dx

**DOS_UTL_HPRINTF (04h)** is the same, but prints to the system file handle (SFH) in BL.

**DOS_UTL_DPRINTF (05h)** is the same, but prints to the DEBUG device (the port of the [DEBUG.COM](../dev/) driver), if it's installed, and only in a DEBUG build of BDOS.SYS (otherwise, the format string is skipped).  The DPRINTF macro generates these calls, in DEBUG builds only.

**DOS_UTL_SPRINTF (06h)**: like DOS_UTL_PRINTF, its format string follows the INT 2Bh instruction (DOS returns after it), but DS:BX must point to it, too; ES:DI -> output buffer, CX = buffer length, and parameters pushed as above.  Returns AX = # of characters generated.

**DOS_UTL_TPRINTF (07h)**: DS:BX -> format string, with "typed" parameters pushed right to left: each is a type word (VAR_LONG, VAR_STR, or VAR_DOUBLE; see parser.inc) followed by a 4-byte value, so a specifier's size modifiers are ignored.  Numeric and date/time specifiers take a VAR_LONG, `%s` takes a VAR_STR (a far pointer to a length-prefixed string, or null if empty), `%f` takes a VAR_DOUBLE (a far pointer), and `%c` takes a VAR_LONG or the first character of a VAR_STR; a value of any other type prints the specifier unchanged.  Prints to STDOUT and returns AX = # of characters printed.  COMMAND's PRINTF USING uses this.

Supported format specifiers include:

| Specifier | Parameter |
|-----------|-----------|
| `%c` | 8-bit character |
| `%d`, `%bd`, `%ld` | Signed 16-bit, 8-bit, or 32-bit decimal integer |
| `%u`, `%bu`, `%lu` | Unsigned 16-bit, 8-bit, or 32-bit decimal integer |
| `%x`, `%bx`, `%lx` | Unsigned 16-bit, 8-bit, or 32-bit hexadecimal integer |
| `%s`, `%ls` | String (near DS-relative pointer, or far pointer) |
| `%f` | Double, formatted by the FPU driver; the parameter is a far pointer to the double |
| `%W`, `%F`, `%M`, `%D`, `%X`, `%Y` | Day of week, month name, month, day, 2-digit year, and 4-digit year of a packed date |
| `%G`, `%H`, `%N`, `%S`, `%A` | 12-hour hour, 24-hour hour, minute, second, and `a` or `p` of a packed time |
| `%n` | A new line: a carriage return and line feed (no parameter) |
| `%%` | A percent sign (no parameter) |

Specifiers also support the `#` and `-` flags, a width, and a precision (eg, `%-10.4s`), and `%d`, `%u`, and `%f` support a `,` flag, before or after the width, that inserts commas between thousands (eg, `%,ld`, `%13,ld`, or `%*,ld`); the width includes the commas.  32-bit values are passed as two 16-bit parameters, low word first (as in the PRINTF example above, where AX is the low word of `%ld`).

### Numbers

**DOS_UTL_ITOA (08h)**: DX:SI = value, BL = base, BH = flags (PF_*, eg, PF_HASH to print a space instead of a minus sign for non-negative values, or PF_COMMA to print commas between thousands), CX = minimum length (0 for none), ES:DI -> buffer.  Returns AL = # of digits, and DI advanced.

**DOS_UTL_ATOI16 (09h)**: DS:SI -> string, BL = base, ES:DI -> validation triplet of 16-bit (default, minimum, maximum) values, or DI = -1 for no validation.  Returns AX = value, with SI advanced past the first non-digit and DI advanced to the next triplet, making it easy to parse a series of values; carry is set on a validation error (and AX is the default value).

**DOS_UTL_ATOI32 (0Ah)**: DS:SI -> string, CX = length (-1 if unknown), BL = base.  Returns DX:AX = value, with SI pointing to the first unprocessed character; carry is set if there were no digits.

**DOS_UTL_ATOI32D (0Bh)**: Same as DOS_UTL_ATOI32 with BL = 10 and CX = -1, without using BX or CX.

### Parsing

**DOS_UTL_TOKEN1 (0Ch)** and **DOS_UTL_TOKEN2 (0Dh)**: CL = string length, DS:SI -> string, ES:DI -> token buffer (TOKBUF; see parser.inc).  TOKEN1 returns only tokens separated by whitespace (or the switch character), while TOKEN2 parses BASIC syntax and returns all tokens, including whitespace.  For TOKEN2, a type suffix (`%`, `$`, `!`, or `#`) is part of a name's token, except that a `#` followed by a digit starts a new token, since it begins a file number (eg, `PRINT#1` is PRINT, #, 1).  Returns carry clear and AX = # of tokens if any were found.

**DOS_UTL_TOKID (0Eh)**: CX = token length, DS:SI -> token, CS:DX -> token table (TOKTBL, followed by TOKDEFs sorted by name).  Returns carry clear, AX = token ID, and SI -> the TOKDEF if found; otherwise, carry set and AX = 0.

**DOS_UTL_PARSESW (0Fh)**: DL = first token to parse, DH = # of non-switch tokens to ignore, ES:DI -> TOKBUF.  Sets a bit in PSP_DIGITS or PSP_LETTERS (see [PSP](../data/#psp)) for each switch character found (eg, `/P` sets the bit for P), stopping at the end of the command (a symbol, eg, a pipe), and returns DL = first non-switch token.  Any character other than `0` through `?` or a letter (eg, the dots in `/..`), or a switch character with nothing after it, sets the bit for `?`.

### Devices

**DOS_UTL_GETDEV (10h)**: DS:DX -> device name (which ends with a colon, as in a [handle](../dos/#handles) open).  Returns ES:DI -> device driver header, or carry set if not found.  For CON, AUX, or PRN (or `@`*n*, session *n*'s CON), it's the driver of the session's device (carry set if the session has no such device).

### Sessions

**DOS_UTL_GETCSN (11h)**: Returns CL = current session number.

**DOS_UTL_LOAD (13h)**: ES:BX -> Session Parameter Block (see [SPB](../data/#spb)), which specifies the command line and the standard handles for the new session, CH = the number of programs the caller will load next (eg, the rest of a pipeline), which the loader sets aside memory for (see [DOS_PSP_EXEC1](../dos/#differences-from-pc-dos)), and AL = 0 for a session that shares the caller's LDT (eg, a pipeline's next program), or 1 for a session with an LDT of its own (eg, for START; see [LDTs](../mmu/#ring3)).  Loads the program into an available session; returns CL = session number, or carry set and AX = error code.

**DOS_UTL_START (14h)**: CL = session number.  Marks the session startable; it starts running at the next session switch.

**DOS_UTL_STOP (15h)**: CL = session number.  Not implemented yet.

**DOS_UTL_END (16h)**: CL = session number, AL = 0 to end the session's current program, or 1 to end the session.  AL = 0 aborts the current program (as CTRL-ALT-DEL does); the program can't intercept the abort, which takes effect the next time the session leaves DOS (a session waiting on a pipe or device is interrupted first).  Use DOS_UTL_WAITEND to wait for the session to end.  Carry is set (AX = ERR_BADSESSION) if the session number is invalid or the session isn't running a program.  AL = 1 aborts each of the session's programs in turn, including its last one, which an abort otherwise returns to its prompt (see CTRL-ALT-DEL), and then closes the session; if no other session is left, the system halts.  The exception is the shell of a session that sysinit loaded (PSP_SHELL): the aborts stop there, and the shell returns to its prompt, so the session stays open.  COMMAND.COM uses AL = 0 to end the other commands of a pipeline when one of them fails, and AL = 1 for KILL *session*.

**DOS_UTL_WAITEND (17h)**: CL = session number.  Waits for all programs in the session to end.

**DOS_UTL_QRYSCB (12h)**: CL = session number, ES:DI -> 8-byte buffer (or with AL = 1, a 16-byte buffer; AL = 2 and up are other queries, below, so callers pass AL = 0 otherwise).  Returns AX = the PSP of the session's program (zero if none), SI:DX = the memory the session is using (in bytes): every block owned by its program, and by that program's parent, and so on (eg, a COMMAND.COM and the program it's running), plus any shared code block that one of them is the first to share (so that the code that copies of COMMAND.COM share at ring 3 is counted once, in one session), and fills the buffer with the name (8 characters) of the session's program, all zeros if there isn't one (eg, a session that has never been used) or it can't be found, and with AL = 1, followed by the name of the BAS or BAT file that the program is running, if [PSP_BASIC](../data/#psp) is set in its PSP (eg, DONKEY, for COMMAND.COM running DONKEY.BAS), or zeros (always zeros on a machine with 64K or less, whose kernel leaves out the code for other consoles' sessions), BX = the number (from 1) of the session whose console it uses, and CH = zero if the session can run, 1 (WAITID_MODE) if it's waiting to change its console's video mode while another console has the screen, or FFh if it's waiting for anything else (eg, a key, or for time to pass); or carry set if the session number is invalid.  The name is copied, rather than returned as a pointer, since a program at ring 3 can't read the kernel's memory, and a caller can't find it through the PSP: in protected mode, PSP-1 isn't an MCB, and the PSP may be a selector in another session's LDT, so DOS finds the program's blocks by its [owner ID](../mmu/#owners) instead.  COMMAND.COM uses this for START's session list, so that it doesn't depend on the kernel's internal session structures.

With AL = 1, BX also returns the number (from 1) of the session that the session's console belongs to (the *n* in `@`*n*): its own, or for a session that uses the console of the one that loaded it (eg, a filter in a pipeline), that one's.  DOS finds it by comparing the context of each session's STDERR with its parent's (SCB_PARENT), since a filter's STDIN and STDOUT may be pipes.

With AL = 2, DOS_UTL_QRYSCB instead fills a [PROGINFO](../data/#proginfo) structure with facts about one of the session's programs: CH = 0 for the one that's running, 1 for the one that ran it, and so on.  BX returns the program's ID (an [owner ID](../mmu/#owners) in protected mode, which is how NM_USERS lists a library's users), or zero if there's no such program.  AX and SI:DX are the same as for AL = 0.

With AL = 3, CL is the number of a system file instead of a session, and DOS fills a [FILEINFO](../data/#fileinfo) structure (FI_REFS is zero if nothing is open there); with AL = 4, CL is the number of a library (from 0, the most recently loaded), and DOS copies its [NEMOD](../data/#nemod) record (NM_SIZE bytes).  With AL = 5, CL is the number of a device driver (from 0, the first in the driver list, where DEVICE= drivers come first), DOS copies its name (DDH_NAME, 8 characters) to the buffer, and SI:DX returns the memory it keeps (in bytes): in protected mode, the limit of its selector, which devinit fits to the driver; in real mode, a DEVICE= driver's block, or for any other driver, the memory up to the next driver (or DOS, after the last one); either way, plus every other memory block whose owner is the driver's DDH_DATA (eg, a VDISK.SYS RAM disk).  The number after the last driver's is DOS's own: the buffer's first byte is zero (it has no name), and SI:DX is the length of the kernel's block, which holds its code, its data, and the tables that sysinit built (eg, the buffers and the files).  In a [V86 machine](../mmu/#v86), whose memory has none of them, there are no drivers (carry is always set).  With AL = 6, CL is the number of a drive (0 for A:), and DOS copies the name of the drive's driver to the buffer, as with AL = 5 (eg, FDD, HDD, or CDD), after checking the drive's disk as any other request for the drive would (a media check, and a new BPB if the disk has changed), except that an error isn't a [critical error](../dos/#critical-errors): CX returns zero if there's a disk that DOS can use, and otherwise the error code (eg, ERR_NOTREADY for an empty drive, or ERR_BADMEDIA), and with a disk, SI:DX returns its size in K (all of its sectors, so 360 for a 360K diskette), instead of the driver's size, AX returns its cluster size (in bytes), and BH returns its type of FAT (12, 16, or 32), or zero if it doesn't have a FAT (eg, a CD-ROM or a network drive).  BL returns the drive's type, if its driver reports one for an IOCTL_GETPART with a one-byte buffer, whether or not there's a disk (the diskette driver's types are 1 for 360K, 2 for 1.2M, 3 for 720K, and 4 for 1.44M, and VDISK.SYS's are 81h for a RAM disk and 82h for a disk image, or none if it's empty), or zero.  With AL = 7 (in BDOS32.SYS only, so a caller must check bit 1 of CL from [function 30h](../dos/#dos_msc_getver) first), CL is again the number of a drive, and SI:DX returns its available clusters, with AX = its cluster size (in bytes), since function 36h returns only 16-bit values, and no more than 2Gb (BX and CX mean nothing, and the buffer isn't used).  Carry is set (AX = ERR_BADHANDLE) if there's no such file, library, driver, or drive, so a caller counts up from zero until it is.  COMMAND.COM uses AL = 2, 3, and 4 for `LIST FILES` and `LIST MODULES`, AL = 5 for `MEM /D`, AL = 6 for `LIST DRIVES` (which gets a disk's label from DOS_DSK_FFIRST), and AL = 7 for DIR's bytes free.  On a machine with 64K or less, whose kernel leaves out this code, every query is the same as AL = 0, so a program should use these only if SI_MEMSIZE is more than 64.

With CL = -1, DOS_UTL_QRYSCB fills a [SYSINFO](../data/#sysinfo) structure at ES:DI with facts about the system instead (whatever AL is), and changes no registers; carry is set (AX = ERR_BADSESSION) only on a version of BASIC-DOS without it.

### Scheduling

**DOS_UTL_YIELD (18h)**: Lets another session run, if one is ready.

**DOS_UTL_SLEEP (19h)**: CX:DX = # of milliseconds to sleep.

**DOS_UTL_WAIT (1Ah)**: DX:DI = wait ID (typically the address of a request packet).  Marks the current session as waiting until another caller (typically a driver's interrupt handler) calls DOS_UTL_ENDWAIT with the same ID.  Carry is set if the wait was interrupted (eg, by CTRL-C or CTRL-ALT-DEL), in which case the caller must clean up whatever it was waiting on.

**DOS_UTL_ENDWAIT (1Bh)**: DX:DI = wait ID.  Makes any session waiting on the ID runnable again; carry is set if no session was waiting.

**DOS_UTL_HOTKEY (1Ch)**: CX = console context, DL = character code, DH = scan code.  Used by the console drivers (VKD and COM) to notify DOS of CTRL-C, CTRL-P, and CTRL-ALT-DEL (CTRL-D), and CTRL-BREAK (DL = 0), which is a CTRL-D unless a program has hooked INT 1Bh (then carry is set and nothing is aborted); a CTRL-C is also left in the driver's input, for DOS to discard (see [Device Drivers](../dev/)).

**DOS_UTL_LOCK (1Dh)**: Locks the current session, so that no session switch occurs until DOS_UTL_UNLOCK is called.  Returns AX = the console context of the current session (0 if none).

**DOS_UTL_UNLOCK (1Eh)**: Unlocks the current session, performing any session switch that was deferred while it was locked.

### Memory

**DOS_UTL_QRYMEM (1Fh)**: Returns information about a memory block (anywhere in memory, conventional or extended), as the CPU driver describes it (see CPU_QUERY).

Inputs:

- CX = memory block # (0-based)
- DL = block type: 0 for any block, 1 for free blocks, 2 for used blocks, or 3 for the blocks that the current PSP owns (eg, for FRE(-1)); or 4 to copy any block's PMB (see CPU_QUERY) to ES:DI, in place of the outputs below other than carry, which is how a ring 3 program gets a block's address

Outputs (carry clear if a block was found; carry set if there are no more blocks of the requested type):

- BX = segment (in protected mode, the block's selector, or 0 for a free block)
- AX = owner ID (eg, a PSP segment, 8 for the system, or 0 if free; in protected mode, a ring 3 program's ID is its LDT number plus 80h, then its LDT index, eg, 8000h; see [Owner IDs](../mmu/#owners))
- SI:DX = size, in bytes
- ES:DI -> name of the owning program or block type, if any

The MEM command uses this function to total the free memory blocks.

Free memory is also useful for data that can be recreated if it's overwritten.  For example, while a program runs, COMMAND.COM keeps a copy of its transient portion in a block that it allocates at the top of free memory (DOS_MEM_ALLOC with MCBTYPE_HIGH) and then frees.  When the program ends, it allocates the same size there again, which is the same memory unless something else has allocated it in the meantime, and checks the copy's checksum.  It can't simply keep the freed block's segment, since in protected mode a freed block's selector isn't valid.  Since the block is free while the program runs, another session can allocate it at any time, so a caller should use DOS_UTL_LOCK and DOS_UTL_UNLOCK around any code that writes to the block or relies on its contents (eg, from the first allocation through the copy, and from the second allocation through copying it back).

**DOS_UTL_ALIAS (27h)**: AL = 0, BX = segment (or selector) of a memory block.  Returns AX = a code segment (or selector) for the same memory, so that a program can run code that it writes into the block (eg, COMMAND.COM's compiled BASIC code).  In real mode, it's the block's own segment; in protected mode, it's the block's code alias (see CPU_ALIAS), which CPU creates the first time it's requested and frees with the block, so it's no longer valid once the block is freed.  Carry is set if there's no selector for it (AX = error code).  With AL = 1, BX = a block's code alias (eg, a program's CS), and it returns the block's own segment (or selector, with the alias's RPL) in AX, so that a program can change code that it runs through the alias (eg, DEBUG.COM storing a breakpoint at ring 3, where code selectors aren't writable); in real mode, it's BX itself.  Carry is set if BX isn't the start of a block (AX = error code).

**DOS_UTL_MAPSEG (28h)**: AL = 0, BX = real-mode segment.  Returns AX = a segment (or selector) for that segment's 64K, for programs that read and write memory by segment (eg, BASIC's DEF SEG, PEEK, and POKE).  In real mode, it's the segment itself.  In protected mode, it's a selector that the session keeps until its next DOS_UTL_MAPSEG call (which frees it, and like DOS_MEM_FREE, returns 0 in ES or DS if either held it): read-only, so that a program can read low memory (eg, the BIOS data area) and the ROMs, but not change them; that includes video memory (segments A000h through BFFFh), which may be another console's, so a program writes to its own console's video memory through the selector that IOCTL_GETMODE returns.  Carry is set if there's no selector for it (AX = error code).  With AL = 1 (in protected mode only), BX:SI = a physical address below 1Mb, and it returns the word there in AX, without using or replacing the session's selector, which may belong to another program in the session (eg, for its parent's DEF SEG); a debugger uses this to read memory that its own selectors can't reach.  Carry is set if the address isn't below 1Mb (AX = error code).  With AL = 2 and 3 (on an 80386), it creates (with BX = paragraphs of memory, DX = its console's video memory selector or zero, and CL = the first page of that console's frame, 0B0h or 0B8h) and runs a [V86 machine](../mmu/#v86), and with AL = 4 and 5, it's for the host of a [flat machine](../mmu/#flat) (BX): AL = 4 points the machine's first or second host selector (SI = 0 or 1) at linear address DX:CX, and returns the selector in AX and its limit in CX (the host of a V86 machine can use it, too, until the machine's next exit), and AL = 5 adds SI:DI bytes of zeroed memory to the machine, and returns its linear address in DX:CX, or if there isn't that much, ERR_NOMEMORY and DX:CX = the most bytes it could add.  With AL = 7 (in protected mode on an 80386), it's CPU's [CPU_DEBUG](../mmu/) function for a ring 3 debugger: CL = a debug register, and for 0-3, BX:SI = the address to watch (a selector that ring 3 can read, and an offset), for 7, DX:DI = DR7's new value (only its enable bits, 0-9, and the breakpoints' types and lengths are kept), and for 6, nothing; it returns AX = DR6 (which says which breakpoints were hit), and clears it.

### Programs

**DOS_UTL_TERM (20h)**: DL = exit code, DH = exit type (see [Exit Types](../dos/#exit-types)).  Terminates the current program.

**DOS_UTL_RESTART (21h)**: Writes any modified disk buffers, sends DDC_SHUTDOWN to every driver (see [Request Packets](../dev/#request-packets)), sets the ROM BIOS reset flag at 40:72h to 1234h, so that the ROM performs a warm boot (skipping its memory tests), and restarts the system.

### Date and Time

**DOS_UTL_GETDATE (22h)**: AL = 0.  Same outputs as DOS_MSC_GETDATE (CX = year, DH = month, DL = day, AL = day of week), plus AX = packed date: bits 15-9 = year - 1980, bits 8-5 = month, bits 4-0 = day.  Carry is unchanged.  With AL = 1, it returns AX = 1 if the date came from a real-time clock or PCjs, or 0 if not (eg, on a PC or PC XT; see IOCTL_CLOCK), which COMMAND.COM uses to decide whether to prompt for the date and time at startup.

**DOS_UTL_GETTIME (23h)**: AL = 0.  Same outputs as DOS_MSC_GETTIME (CH = hours, CL = minutes, DH = seconds, DL = hundredths), plus AX = packed time: bits 15-11 = hours, bits 10-5 = minutes, bits 4-0 = seconds / 2.  Carry is unchanged.  With AL = 1, it returns the ROM BIOS tick count (about 18.2 ticks per second, since midnight) in DX:AX instead, which a program at ring 3 can't read from the BIOS data area itself (COMMAND.COM uses it for RANDOMIZE TIMER, SOUND, and PLAY).

**DOS_UTL_INCDATE (24h)**: CX = year, DH = month, DL = day.  Returns the date advanced by one day.

### Console

**DOS_UTL_EDITLN (25h)**: DS:DX -> input buffer, as for DOS_TTY_INPUT, and AL = options: bit 0 returns **Up**, **Down**, and **Tab** to the caller instead of handling them, as AL = CHR_CTRLE, CHR_CTRLX, or CHR_TAB and AH = the cursor position, with the line erased and INP_CNT set to the number of characters it had (with no RETURN after them), so that the caller can display another line (COMMAND.COM uses this for its command history and filename completion), except that **Tab** leaves the line displayed, with the cursor after it, and returns its starting column in DL and its display length in DH, so that the caller can erase it (with that many backspaces) only if it changes; bit 1 displays the buffer's existing characters (INP_CNT) first, as if they had been recalled, so that they can be edited (COMMAND.COM uses this for AUTO and EDIT, and to display a command from its history); bit 2, with bit 1, then moves the cursor back to position CL; bit 3 ignores **Up** (COMMAND.COM sets it when there's no older command to display); and bit 4, with bit 1, means the buffer's characters are still displayed, with the cursor after them and CH = their starting column (eg, after **Tab**), so they aren't displayed again.  When the line is entered, AX is unchanged.  Otherwise, it's the same as DOS_TTY_INPUT.

### Sound

**DOS_UTL_SOUND (26h)**: AL = 0 (or 1; see below), CX = # of clock ticks, DX = PIT divisor for the frequency (1193182 / frequency), or 0 to turn the sound off.  Starts the sound and returns immediately; the CLOCK driver turns the sound off after the specified number of ticks.  The sound belongs to the session's console (the request's context; see [IOCTL_SOUND](../dev/#clock)), so the console driver turns it off when that console closes (see [CLOCK Timers](../dev/#clock-timers)), and DX = 0 turns it off only from the same console, unless AL = 1, which turns off any session's sound (eg, for MODE SOUND OFF).

{% include footer.html prev="DOS Functions:../dos/" next="Device Drivers:../dev/" %}
