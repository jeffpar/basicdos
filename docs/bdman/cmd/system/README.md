---
layout: sheet
title: System Commands
permalink: /docs/bdman/cmd/system/
---

{% include header.html %}

BASIC-DOS system commands include:

- [AUTO](#auto)
- [DELETE](#delete)
- [EDIT](#edit)
- [EXIT](#exit)
- [KILL](#kill)
- [LIST](#list)
- [LLIST](#llist)
- [MEM](#mem)
- [NEW](#new)
- [RUN](#run)
- [START](#start)
- [VER](#ver)

AUTO, DELETE, EDIT, LIST, and NEW work with the loaded program, which can also be changed by typing lines with line numbers at the prompt (see [Entering Programs](../../intro/#entering-programs)).  AUTO, DELETE, and EDIT can't be used inside a BAS or BAT file (they report "Not allowed in a program").

### AUTO

> AUTO [*line*][,*increment*]

Prompts for program lines, starting with *line* (default 10) and adding *increment* (default 10) after each line is entered.  Each prompt is the next line number, which you can change; if a line with that number already exists, it's displayed for editing, and pressing **Enter** keeps it.  To stop, press **Enter** on a line with nothing after its number (the line isn't deleted), or press **Ctrl-C**.  Typing anything other than a numbered line also stops AUTO, and the input is processed as a command.

	AUTO 100,5
	100 PRINT "HELLO"
	105

### DELETE

> DELETE *line*[-[*line*]]  
> DELETE -*line*

Deletes the specified range of program lines (eg, `DELETE 10-50` deletes lines 10 through 50, and `DELETE 100-` deletes line 100 and everything after it).  Lines without line numbers are deleted along with the numbered line that precedes them.  To delete a single line, you can also type its line number by itself.

### EDIT

> EDIT *line*

Displays the specified program line (with its line number) for editing, using the same keys as the prompt (see [Typing Commands](../../intro/#typing-commands)).  Press **Enter** to store the edited line, or **Esc** and **Enter** to leave it unchanged.  If you change the line number, the edited line is stored as a new line, and the original line remains.  If you delete everything after the line number, the line is deleted.

### EXIT

> EXIT [/R]

Exits the command shell (see [COMMAND.COM](../external/command/)), returning to the program that ran it (eg, the copy of COMMAND.COM that loaded it).  A shell that a [SHELL=](../../cfg/#shell) line starts ignores EXIT (as PC DOS's `COMMAND /P` does), since its session would close, and with no other session, the system would halt; [KILL](#kill) doesn't end such a shell either.  Any other shell with no program to return to closes its session.

`EXIT /R` restarts the system instead, from any shell (including one that ignores EXIT), and ends every session.  It's a warm boot, which skips the ROM's memory tests, after writing any modified disk data, but first it displays `This command will restart the system` and asks `Are you sure (Y/N)? `, until you answer Y or N.

### KILL

> KILL *session*

`KILL` *session* ends the specified session (a number from the list that [START](#start) displays): every program running in it is stopped, as **Ctrl-Alt-Del** stops a program on its console, even one stuck in a loop that never uses DOS, including the session's shell, and then the session closes, so its console no longer responds.  For example, `KILL 2` ends a looping program and its shell in a session that [START](#start) created, from another session's console.  If no other session is left, the system halts.  In a session that a [SHELL=](../../cfg/#shell) line starts, the shell itself is never ended: KILL stops only the programs it's running, and the shell returns to its prompt (as it does when a program is stopped with **Ctrl-Alt-Del**), so that session never closes.  A number that isn't in the list is reported as `Invalid session`.

KILL without a session number is a syntax error.

### LIST

> LIST [*line*][-[*line*]]  
> LIST DRIVES  
> LIST FILES  
> LIST MODULES  
> LIST SESSIONS  
> LIST VARS

Lists all lines of the currently loaded BAS or BAT program, or the specified range of lines (eg, `LIST 100`, `LIST 100-200`, `LIST 100-`, or `LIST -200`).  Lines without line numbers are listed with the numbered line that precedes them.  Each line is listed as [SAVE](../disk/#save) writes it (a line number is followed by one space), so the listing lines up the same way as the saved file does with [TYPE](../disk/#type) (eg, a line indented with a tab starts at the next tab stop).

`LIST VARS` lists preserved string variables such as `PATH$` first, followed by the current session's ordinary variables and their values in allocation order.  Names include `%`, `#`, or `$` to identify their types, and string values are quoted.  Arrays show each dimension's lower and upper bounds (eg, `A%(0 TO 2, 0 TO 3)`), without listing their elements.  A function defined with [DEF](../basic/def/) shows its return type's suffix and its number of parameters (eg, `ADD%(2) = function`), since its parameter names aren't kept.  The listing can be redirected (eg, `LIST VARS > VARS.TXT` at the prompt) or paged with `LIST VARS | MORE`.  
`LIST DRIVES` lists every drive in the system, under headings: its letter, its type (for a diskette drive, the largest diskette that it takes: `360K`, `1.2M`, `720K`, or `1.44M`; a machine whose ROM can't tell, such as a PC or XT, lists `360K`; `Fixed` for a fixed disk, `CD-ROM`, `RAM` for a [VDISK](../../cfg/#vdisk) RAM disk, `Image` for a VDISK disk image, `VDISK` for an empty VDISK drive, `Network` for a network drive, or for any other driver, the driver's name), and if there's a disk in the drive that BASIC-DOS can use, the disk's capacity (which can be less than the drive's; eg, a 360K diskette in a 1.2M drive), its type of FAT (`FAT12`, `FAT16`, or `FAT32`) and cluster size (in bytes, or for 1024 or more, in K), and its volume label, if it has one.  A disk without a FAT (a CD-ROM or a network drive) has neither a type of FAT nor a cluster size.  The capacity is the size of the whole disk (or of a hard disk's partition), in kilobytes, or for 1000K or more, in megabytes with two decimal places, where 1M is 1000K, as in the names of the diskette formats; so a 360K diskette is listed as `360K`, and a 1.44M diskette (1440K) as `1.44M`; the space for files and directories, which [DIR](../disk/#dir)'s totals count, is a little less, since every disk sets some aside for its file system.  A drive with no disk, or with a disk that BASIC-DOS can't use (eg, a hard disk that hasn't been formatted), has only a type, and listing it doesn't display a `Not ready` error.  For example, with no diskette in drive B:

	[A:\]LIST DRIVES
	Drive  Type         Disk  FAT    Cluster  Label
	A:     1.2M         360K  FAT12       1K  BD-DISK1
	B:     1.44M
	C:     Fixed      20.87M  FAT16       2K  BD-20MB
	D:     CD-ROM    665.60M                  WOLF3D

`LIST FILES` lists every file and device that's open in the system, by any session: its name, whether it's open for reading (`R`), writing (`W`), or both (`RW`), and each program that's using it, with its session's number (see [START](#start)), preceded by `*` if it's the current session.  If more than one program is using it, each one after the first has a line of its own.  For example, while session 2 runs a BASIC program that has DATA.TMP open:

	[A:\]LIST FILES
	Device/File     Mode  Session  Program
	COM1:           RW         *1  COMMAND
	                            2  COMMAND
	COM1:           RW         *1  COMMAND
	COM1:           RW          2  COMMAND
	A:DATA.TMP      RW          2  COMMAND
	4 of 20 files open

Each session's console is a device that's open, and so are its AUX and PRN devices, if any (here, every console is on COM1's terminal, and the first line is the AUX device that the sessions share).  A file's directory isn't listed, since DOS doesn't keep it, and a drive by itself (eg, `A:`) is an entire volume.  A file that a program opened with the DOS functions for FCBs is listed with `FCB` instead of a session and program, since DOS doesn't keep a handle for it.  The last line's total is the number that [FILES=](../../cfg/#files) sets.

`LIST MODULES` lists every library (DLL) that's loaded, in the same way: its name, each program that's using it, and the path of its file.  Libraries are loaded along with the first program that needs them, shared by every program that uses them, and freed when the last one ends; only protected mode has them (see [LIBPATH](../../cfg/#libpath)), so in real mode, there aren't any.

	[A:\]LIST MODULES
	Module       Session  Program   Path
	MSG                4   LINK386   A:\BD\DLL\MSG.DLL
	NLS                4   LINK386   A:\BD\DLL\NLS.DLL
	KBDCALLS           4   LINK386   A:\BD\DLL\KBDCALLS.DLL
	DOSCALLS           4   LINK386   A:\BD\DLL\DOSCALLS.DLL
	4 modules loaded

`LIST SESSIONS` lists every session that's running a program, exactly as [START](#start) with no arguments does.

Like LIST VARS, these lists can be redirected or paged (eg, `LIST FILES | MORE`, which also lists the pipe and MORE).  When BASIC-DOS loads only COMMAND.COM's core (see [Low Memory](../../lang/#low-memory)), LIST DRIVES, LIST FILES, LIST MODULES, LIST SESSIONS, and LIST VARS display `Not enough memory`.

### LLIST

> LLIST [*line*][-[*line*]]

Lists all lines (or the specified range of lines) like [LIST](#list), but to the printer (PRN, normally LPT1; see [LPRINT](../device/screen/#lprint)).  Without a PRN device, a "Device unavailable" error occurs.  LLIST isn't available on low memory systems.

### MEM

> MEM [/D]

Displays the total memory ("bytes total"), the memory available for running external programs ("bytes available"), and the memory that's free for BASIC programs ("bytes free", the same amount as [FRE(0)](../basic/func/#fre)).

The available memory includes the transient portion of COMMAND.COM, since it's set aside while an external program that needs the memory runs, but which BASIC programs need (it compiles and runs them), and which stays in memory while the programs of a pipeline are loaded (see [Memory Usage](../external/command/#memory-usage)), so less is free for BASIC programs.  When more than one session is running, every session shares the same COMMAND.COM code, so the transient portion can't be set aside (nor can it in protected mode, unless BDSYS has `RING=0`).

A line follows for anything that's unavailable: `Floating-point disabled` when the FPU driver was skipped or couldn't be loaded, and `Features limited (see HELP CORE)` when there wasn't enough memory for all of COMMAND.COM (see [Low Memory](../../lang/#low-memory) for what's left out).

With `/D`, MEM lists, after the total, how much memory each device driver keeps (in the order that DOS finds devices, so drivers loaded by [DEVICE=](../../cfg/#device) lines come first), followed by the memory for DOS itself (the kernel and its tables), the disk buffers (see [BUFFERS=](../../cfg/#buffers)), and the open file table (see [FILES=](../../cfg/#files)).  "Bytes for COMMAND" is what this session's COMMAND.COM keeps that isn't available: its resident portion, its data, and the loaded BASIC program with its code and variables (so it grows when a program is loaded or run, and shrinks after [NEW](#new)), and when its code is shared instead of discarded (in protected mode, or with another session's COMMAND.COM), the shared code as well.  "Bytes for other uses" is everything that the lines above it don't account for: the interrupt vectors and BIOS data at the bottom of memory, a 16-byte header for each memory block, and the memory of any other sessions.  "Bytes used" is the sum of those lines, and the total less that sum is "bytes available".  The difference between "bytes available" and "bytes free" is COMMAND.COM's transient portion (all of BASIC), which is why a machine with little memory has much less free for a BASIC program than is available for an external one.  A driver's memory includes any other memory that belongs to it, such as a VDISK.SYS RAM disk (even one in extended memory), or the table of where a disk image's sectors are, and on a machine with 64K of memory, MEM /D displays `Not enough memory` (see [Low Memory](../../lang/#low-memory)).  In a [V86 session](../external/v86/), whose memory doesn't hold the drivers, DOS, the buffers, or the files, MEM /D leaves out their lines.  To see every memory block, with its address, use the DM command of [DEBUG.COM](../external/debug/#dm).

	MEM
	   262,144 bytes total
	   196,368 bytes available
	   139,456 bytes free

	MEM /D
	   262,144 bytes total
	     1,312 bytes for CPU:
	        32 bytes for NUL:
	    10,576 bytes for VKD:
	     5,536 bytes for COM1:
	        64 bytes for COM2:
	       208 bytes for LPT1:
	     1,008 bytes for CLOCK:
	     1,760 bytes for FDD:
	       752 bytes for PIPE:
	     6,016 bytes for FPU:
	    22,232 bytes for DOS
	     4,224 bytes for 8 buffers
	     1,080 bytes for 20 files
	     4,784 bytes for COMMAND
	     6,192 bytes for other uses
	    65,776 bytes used
	   196,368 bytes available
	   139,456 bytes free

### NEW

> NEW

Erases the loaded program, functions, and variables.  It's not allowed in a program (a BAS or BAT file), since it would erase the program that's running.

### RUN

> RUN [*file*\|*line*]

Runs the currently loaded BAS or BAT program.  If the whole program was compiled when it last ran, and neither the program nor its variables have changed since, its compiled code is reused instead of being compiled again.  Programs can also be run without the RUN command, by typing their names.

In a program, RUN restarts the program at its first line (or at *line*, if a line number is given, which isn't allowed at the prompt), as in Microsoft BASIC: its variables are cleared, any open files are closed, [READ](../basic/#read) starts over at the first DATA item, and any GOSUBs, FOR and WHILE loops, and [ON ERROR](../basic/#on-error) handler in progress are ended.  A BAT file restarts as a BAT file.

With *file*, RUN runs that BAS file, as in Microsoft BASIC.  If the file isn't in the current directory, and its name doesn't include a drive or directory, the directories listed in [PATH$](../basic/func/#path) are searched, and if the name has no extension, .BAS is added.  At the prompt, RUN loads the file (replacing any loaded program) and runs it, so it remains loaded when it ends.  In a program, RUN replaces the program, as [CHAIN](../basic/#chain) *file* does, except that any open files are closed first; a program run by name instead (eg, `MENU`) returns to the program that ran it.  *file* can be written as is, quoted, or as a string variable (see [Command Arguments](../../lang/#command-arguments)), and an empty string variable is the same as no file.  If the file can't be found, RUN fails like any other command, so the program continues, with ERRORLEVEL set to 1.  RUN *line* and the R option (which keeps files open) aren't supported, and RUN *file* and RUN in a program aren't available on low memory systems.

### START

> START [/A:*adapter*[,*settings*]] [/B] [*program* [*arguments*]]

`START` alone (or [LIST SESSIONS](#list)) lists every session that's running a program, under headings: its number, the console it uses (`@` and the number of the session that the console belongs to), how much memory it's using (in K, for all of its programs; eg, a COMMAND.COM and the program it's running), and its current program (or `UNKNOWN`, if that can't be determined), followed by the BAS or BAT file that the program is running, if any (eg, `COMMAND DONKEY`, while a COMMAND.COM runs DONKEY.BAS, or the latest BASIC program that a BAT file started), with `*` before the current session's number.  Copies of COMMAND.COM share one copy of its code, which is counted in only one session (the first that shares it):

	<C:\>START
	Session  Console  Memory  Program
	     *1       @1     59K  COMMAND
	      2       @2      4K  COMMAND DONKEY
	      3       @3    675K  V86

The session numbers are the ones that [KILL](#kill) takes.  `@`*n* is also the name to use to display output on that console (eg, `PRINT "Hello" > @2`; see [Programs, Sessions, and Consoles](../../intro/#sessions)).  A session that START creates has its own console, but the sessions of a pipeline all use the console it was typed on:

	<C:\>START | MORE
	Session  Console  Memory  Program
	     *1       @1     59K  COMMAND
	      2       @1      3K  MORE

`START` *program* runs *program* (a COM, EXE, BAT, or BAS file, found the way any external command is, including in the directories of PATH$) with any *arguments* (and their switches) in a new session, on a new full-screen console (on the same monitor as the current console, if the machine has two), which gets the focus (press **Shift-Tab** to switch back).  On a serial console, the new console is on the same terminal (see [CON=](../../cfg/#con)), where the key is **Ctrl-\\** instead, and if the terminal can't have another console, START reports `Not enough memory`.  When the program ends, its session and its console close, and if that console had the focus, it goes back to the console that had it before (or if that console has closed, to the console that one got it from, and so on).  For example, `START COMMAND` starts another command shell, which, unlike the shell that a [SHELL=](../../cfg/#shell) line starts, can [EXIT](#exit).

With `/A:`*adapter*, the new console goes on that adapter instead of the current console's monitor or terminal: `MDA` or `CGA` for a full-screen console on the Monochrome or Color Display (on a machine with both, or `CGA` for an EGA or VGA too), or `COM1` through `COM4` for another console on the terminal connected to that port, which must already have a console (eg, from a [CON=](../../cfg/#con) line in BDSYS), as described above.  For example, on a machine with dual monitors, `START /A:CGA COMMAND` typed on the Monochrome Display starts a command shell on the Color Display.  An adapter that the machine doesn't have, or a port without a terminal console, is reported as `Unable to find` *adapter* (eg, `Unable to find MDA`).

*Settings* can follow the adapter, after a comma, using the values of a [CON=](../../cfg/#con) line.  For `MDA` or `CGA`, they're the console's *cols*, *rows*, and *border* (any that are omitted get their defaults, 80, 25, and 0), so `START /A:CGA,40,12,1 COMMAND` starts a command shell in a 40-column, 12-row console with a border, placed on the Color Display as CON= consoles are.  For `COM`*n*, they're a terminal's *baud*, *parity*, *databits*, *stopbits*, and *options*, which are used only if the port has no console yet: `START /A:COM2,9600,N,8,1,VT100 COMMAND` opens COM2 for a VT100 as its first console, as a CON= line would, while for a port that already has a console, its terminal is set up already, so the settings are ignored and the new console shares it.  Settings that the port's driver rejects are reported as `Unable to find COM`*n*.

With `/B` (background), the new console doesn't get the focus, so the program starts while you keep working in the current console (press **Shift-Tab** to switch to it), and START displays the new session's number (eg, `Started session 3`, for [KILL](#kill) or `> @3`).  `/A` and `/B` must come before *program*, since any switches after *program* are the program's own; for example, `START /B V86 /M:256 DEBUG` starts [V86](../external/v86/) in the background, which runs DEBUG in a 256K V86 machine.  Any other switch before *program*, an *adapter* other than those above, or more than 3 settings for a video adapter, is a [usage error](../#usage-errors).  Since START's switches are used as typed, a BASIC program that chooses an adapter at run time can run START with [COMMAND](../external/command/) /C, whose arguments can be string variables (eg, `COMMAND /C START A$ PROG.COM`, after `A$ = "/A:CGA"`; see [Command Arguments](../../lang/#command-arguments)).

Like a session that BDSYS starts, the new session doesn't get the current session's handles (eg, its redirection) or environment, but it does start on the current drive and in the current directories.  A new COMMAND.COM (or [V86](../external/v86/)) does get the current [PATH$](../basic/func/#path), which START puts ahead of any *arguments*, as a SHELL= line can (eg, `START COMMAND FIBO.BAS` runs `COMMAND PATH$="A:\BD\BIN":FIBO.BAS`), so a PATH$ assignment in its arguments (eg, `START COMMAND PATH$="A:\"`) replaces it.  A COMMAND /C goes ahead of PATH$ (eg, `START COMMAND /C FIBO.BAS` runs `COMMAND /C PATH$="A:\BD\BIN":FIBO.BAS`), so the session ends when the command does (or with `/W` instead of `/C`, when you press a key after that), and a BAT or BAS *program* is run with `/C`, by the COMMAND.COM on the system drive, with the full name START found (eg, `START FIBO.BAS` runs `A:\COMMAND.COM /C PATH$="A:\BD\BIN":A:\FIBO.BAS`).  The tail of a command line holds at most 126 characters.  In protected mode, its programs' memory is in an LDT of its own (see [Protected Mode](../../../bdtech/mmu/)).

Each START needs a free session (see [SESSIONS=](../../cfg/#sessions)), and its console needs a page of video memory, or a virtual page of system memory (see [CON=](../../cfg/#con)).  Errors include "No sessions available to run *program*", "Not enough memory", and "Unable to load *program*", and switches without a *program* display "No program specified".

### VER

> VER

Displays the BASIC-DOS version number, followed by its revision letter, if any (eg, 2.10A), and "DEBUG" for a DEBUG build.  If an 80386 or later loaded BDOS32.SYS, instead of BDOS.SYS, "(BDOS32)" comes last; only that version of DOS supports FAT32 disks and long filenames (see [Large Volumes](../external/format/#large-volumes)).

	VER
	BASIC-DOS 2.37 (BDOS32)

{% include footer.html prev="WEB:../external/web/" next="BASIC-DOS Programming:../../lang/" %}
