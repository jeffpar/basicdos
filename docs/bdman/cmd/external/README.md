---
layout: sheet
title: External Commands
permalink: /docs/bdman/cmd/external/
---

{% include header.html %}

Any program on a disk can be run as a command, by typing its name (see [Running Programs](../../intro/#running-programs)).  BASIC-DOS supports two kinds of external commands:

- Binary files (COM and EXE files)
- BASIC programs (BAT and BAS files)

If no extension is specified, BASIC-DOS looks for a COM, EXE, BAT, and BAS file, in that order.

A command's arguments are passed as typed, except that an argument that's a string variable is replaced by its value (eg, `FORMAT D$` formats the drive in `D$`); see [Command Arguments](../../lang/#command-arguments).

### Binary Programs

Many COM and EXE programs written for PC DOS 1.x and 2.x will work, as long as they don't rely on features that BASIC-DOS doesn't support (eg, TSR functions that allow a program to terminate-and-stay-resident).  One key difference is that BASIC-DOS does not give COM programs all available memory.  BASIC-DOS COM programs can specify a memory size, and non-BASIC-DOS programs only receive a portion of what's available.

BASIC-DOS's own COM programs, including COMMAND.COM, run only on BASIC-DOS.  On any other DOS (eg, on a hard disk that [dual boots](sys/#dual-booting)), they print `BASIC-DOS required` and end with exit code 1.

Also, when an executable runs, [COMMAND.COM](command/) tries to release most of its own memory if no other session is using it, in which case the `MEM` command will report more memory available for EXEC vs. BASIC operations.

### BASIC Programs

BAT and BAS files are text files containing BASIC-DOS commands and BASIC statements (see [BASIC-DOS Programming](../../lang/)).  The differences between them are:

- BAT files echo each line as it runs (until [ECHO OFF](../device/screen/#echo)); BAS files never do
- BAS files run from the prompt remain loaded when they end, along with their variables, so they can be LIST'ed or RUN again

A BAT or BAS file can run other BAT or BAS files (no CALL command is required) and then continue; each nested BAS file gets its own variables.  See [Batch Files](../../lang/#batch-files) for how BASIC-DOS batch files differ from PC DOS batch files.

### Files Provided with BASIC-DOS

These are the programs provided with BASIC-DOS, each of which has a page of its own.  They're in the **BD** directory of every BASIC-DOS disk (see [Running Programs](../../intro/#running-programs) for the layout of a BASIC-DOS disk): COMMAND.COM and the other COM files (and HELP.TXT) are in **BD\\BIN**, the BAS files are in **BD\\BAS**, and the drivers are in **BD\\SYS**.  On the [release diskettes](/disks/release/), the BAS files, SERVER.COM, SM.EXE, and VI.COM are on Disk 2, so run them with a path (eg, `B:\BD\BAS\TREE` or `B:\BD\BIN\VI`, with Disk 2 in drive B:).

- [ARCHIVE.COM](archive/): lists, extracts, and displays the files in ARC and ZIP files, for [DIR, COPY, TYPE, and LOAD](../disk/#archives)
- [ATTRIB.BAS](attrib/): displays or changes the attributes of files
- [CHKDSK.BAS](chkdsk/): checks a drive's FAT and directories, and reports its space
- [CLAUDE.BAS](claude/) (in **BD\\DEMOS**, on the hard disk and release Disk 2): asks Claude a question, through a gateway on COM2
- [COMMAND.COM](command/): the BASIC-DOS Command Shell
- [COMP.BAS](comp/): compares files
- [DEBUG.COM](debug/): a debugger, which runs as a program or as a device driver
- [DISKCOPY.BAS](diskcopy/): copies a diskette
- DOSCALLS.DLL (in **BD\\DLL**): a library of OS/2 functions for protected-mode programs that import them (not a command; libraries have a directory of their own, which [LIBPATH](../../cfg/#libpath) can change; see [Loading Programs](../../../bdtech/mmu/#exec))
- E100.SYS (in **BD\\SYS**): the driver for an Intel PRO/100 network adapter, which a [DEVICE=](../../cfg/#e100) line loads (not a command)
- [FETCH.BAS](fetch/): displays a web page, from the BASIC-DOS network
- [FIND.COM](find/): a filter that displays the lines containing a string or matching a regular expression
- FNT files (in **BD\\FNT**): the fonts that [MODE](mode/#fonts) loads, such as OS214.FNT (not commands)
- [FORMAT.BAS](format/): formats a diskette or hard disk volume
- [FTP.BAS](ftp/): gets files from an FTP server, such as ftp.bitsavers.org on the BASIC-DOS network
- [HELP.COM](help/): displays help for commands and functions
- [HELP.TXT](help/#helptxt): the text that HELP.COM displays
- [HEXDUMP.BAS](hexdump/): displays a file in hexadecimal
- [LABEL.BAS](label/): creates, changes, or deletes a volume label
- [LS.BAS](ls/): lists files and directories like the UNIX `ls` command
- [MODE.BAS](mode/): sets the display, a serial port, or a printer
- [MORE.COM](more/): a filter that displays its input one screen at a time
- [MOUNT.COM](mount/): gives a VDISK.SYS drive a new RAM disk or disk image
- [MSDOS.COM](msdos/): runs a command with DOS services that some real-mode programs need (eg, Load Overlay)
- NE2000.SYS (in **BD\\SYS**): the driver for an NE2000 network adapter, which a [DEVICE=](../../cfg/#ne2000) line loads (not a command)
- [NET.BAS](net/): connects the network drive to a shared directory on a server, or displays the network's statistics
- [PING.BAS](ping/): checks that a host answers on the network, and how quickly
- RTL8139.SYS (in **BD\\SYS**): the driver for a Realtek RTL8139 network adapter (eg, a D-Link DFE-530TX+), which a [DEVICE=](../../cfg/#rtl8139) line loads (not a command)
- [SED.COM](sed/): a filter that edits lines, like a simple version of the UNIX `sed` command
- [SERVER.COM](server/): shares directories with other computers on the network
- [SLEEP.COM](sleep/): waits the specified number of seconds
- [SM.EXE](sm/): the session manager, which starts programs and switches between them
- SMB.SYS (in **BD\\SYS**): the network drive driver, which a [DEVICE=](../../cfg/#smb) line loads (not a command; see [NET](net/))
- [SORT.COM](sort/): a filter that sorts lines
- [SYS.BAS](sys/): makes a disk bootable
- TCP.SYS (in **BD\\SYS**): the TCP/IP driver for network connections (`TCP:`), which BASIC-DOS loads the first time a program opens one (not a command; see [FETCH](fetch/#the-network)), which FETCH and WEB use
- [TEE.COM](tee/): a filter that copies its input to a file, too
- [TERM.BAS](term/): a terminal program for a serial port, such as COM2's modem, which in PCjs can also reach Telnet hosts (eg, bulletin board systems)
- [TOUCH.BAS](touch/): gives files the current date and time, or creates empty ones
- [TR.COM](tr/): a filter that replaces or deletes characters
- [TREE.BAS](tree/): displays a directory tree
- [UNIQ.COM](uniq/): a filter that removes repeated lines
- [V86.COM](v86/): runs a real-mode program in a V86 machine
- VDISK.SYS (in **BD\\SYS**): a RAM disk and disk image driver, which a [DEVICE=](../../cfg/#vdisk) line loads (not a command; see [MOUNT](mount/))
- [VI.COM](vi/): a full-screen text editor
- [VOL.BAS](vol/): displays a volume label
- [WC.COM](wc/): a filter that counts lines, words, and bytes
- [WEB.BAS](web/): browses web pages as text, including the Internet Archive's pages from any date

Every BASIC-DOS startup diskette also contains the system files BDIO.SYS (BASIC Device I/O) and BDOS.SYS (BASIC Disk Operating System), which are read-only hidden system files.  Release Disk 1, the 1.44M release diskette, and the demo hard disk also have BDOS32.SYS, the BASIC Disk Operating System that an 80386 or later loads instead, which supports larger volumes (see [Large Volumes](format/#large-volumes)), and BDBOOT32.SYS, the boot code that [FORMAT](format/) and [SYS](sys/) give FAT32 volumes (and other volumes, when the system drive is a FAT32 volume).  These files must not be run.

Utilities that don't need the speed of assembly language are BASIC programs, written in the style BASIC-DOS lists them in: every line indented with a tab, after a line number only where one is needed as a label.  Their switches start with the switch character (`/`, unless [SWITCHAR](../../cfg/#switchar) changes it, eg, to `-`), and when a required argument is missing or an argument isn't valid (eg, an unknown switch), it's a [usage error](../#usage-errors): the utility displays what's wrong (eg, `Invalid switch: /X`) and ends with `END 80`, and COMMAND displays the utility's usage (and sets ERRORLEVEL to 1).  A utility that fails in any other way ends with the number of the runtime error that stopped it (eg, 71 if a drive wasn't ready; see [Exit Codes](../#exit-codes)), or with 1.  All of its error messages go to STDERR (with `DOS &H4000, 2, LEN(MS$), MS$`), since PRINT's output may be redirected; what a utility reports about disks and files (eg, the differences that COMP finds, or CHKDSK's errors) is its output, not an error message.  Each one handles its errors at the end of the file: an [ON ERROR](../basic/#on-error) handler at line 900, any other failure messages at 910 and up, the code that displays every message at 980, and the usage error at 990.

### Filters

[FIND](find/), [MORE](more/), [SED](sed/), [SORT](sort/), [TEE](tee/), [TR](tr/), [UNIQ](uniq/), and [WC](wc/) are filters.  A filter reads lines of input, which normally come from a pipe (eg, `DIR | SORT`) or a file (eg, `SORT < NAMES.TXT`), and writes the results to its output.  FIND, MORE, SED, SORT, UNIQ, and WC also accept file names instead (FIND and WC accept more than one).  Input ends when the pipe is closed, at the end of the file, or at a CTRL-Z, and a line longer than 254 characters is split.

Switches start with the switch character (`/`, or `-` if [SWITCHAR](../../cfg/#switchar) is `-` or [PATHCHAR](../../cfg/#pathchar) is `/`).  Their letters can be in upper or lower case, and can be combined (eg, `FIND /IN BAS`).  Anything else after the switch character is a [usage error](../#usage-errors).

Filters can be chained (eg, `TYPE FILE | SORT | MORE`), but every command after the first needs its own session, so a pipeline can't have more commands than [SESSIONS=](../../cfg/#sessions) allows, and a BAT or BAS file (which runs in the current session) can only be the first command (eg, `LS | MORE`, but not `DIR | TEST.BAS`, which reports `Unable to open TEST.BAS`).  If any command of a pipeline fails (eg, it can't be found, or there's no session for it), the error is displayed, the commands already running are ended, and ERRORLEVEL is set to 1.  And if a command stops reading its input early (eg, FIND can't open its file), the command writing to it gets a write error instead of waiting forever; the filters stop when that happens.

### Regular Expressions

SED's addresses and `s` command, and FIND's `/R` switch, use the regular expressions of the UNIX `ed` and `sed` commands of the 1970s and 1980s:

- an ordinary character matches itself, and `\` before any character makes it ordinary (eg, `\.`, `\*`, `\[`, or `\/` for SED's delimiter)
- `.` matches any character
- `[chars]` matches any one of the *chars*, which can include ranges (eg, `[A-Za-z0-9]`), and `[^chars]` matches any character that *isn't* one of them; a `]` first (eg, `[]x]`) or a `-` first or last is ordinary, and so is `\`
- `*` after a character, `.`, or `[chars]` matches it zero or more times, as many as possible (eg, `[0-9][0-9]*` matches a number)
- `^` at the start matches the start of the line, and `$` at the end matches its end (elsewhere, they're ordinary)
- `\(` and `\)` mark a group (up to 9), which the text of a SED `s` command can refer to

An empty regular expression in SED (eg, `//` or `s//text/`) reuses the previous one.  The newer `+`, `?`, `|`, and `\{m,n\}` aren't supported.

Source: the `UTILRE` section of [utilproc.inc](https://github.com/jeffpar/basicdos/blob/main/src/os/util/misc/utilproc.inc)

{% include footer.html prev="Disk Commands:../disk/" next="ARCHIVE:archive/" %}
