---
layout: sheet
title: Disk Commands
permalink: /docs/bdman/cmd/disk/
---

{% include header.html %}

BASIC-DOS disk commands include:

- [CD](#cd)
- [COPY](#copy)
- [DEL](#del)
- [DIR](#dir)
- [LOAD](#load)
- [MD](#md)
- [MERGE](#merge)
- [RD](#rd)
- [REN](#ren)
- [SAVE](#save)
- [TYPE](#type)

File names follow PC DOS conventions: an optional drive letter and colon (eg, `B:`), a name of up to 8 characters, and an optional period followed by an extension of up to 3 characters (eg, `B:PRIMES.BAS`).  Drives A: and B: are diskette drives; C:, D:, and later drives are the FAT12 or FAT16 primary partitions of the hard disks (up to eight partitions, in order by disk).  Each volume must have fewer than 65,536 512-byte sectors (just under 32MiB).

With BDOS32.SYS, the BASIC Disk Operating System for an 80386 or later (see [Large Volumes](../external/format/#large-volumes)), a file or directory on a FAT volume can also have a long name of up to 255 characters, which can contain spaces and more than one period (eg, `TYPE "Meeting notes.txt"`; quote a name that contains a space).  Long names can contain only ASCII characters, and not wildcards or any of `" / : < > \ |`, and spaces and periods at the end of a name are dropped.  Every file with a long name also has a short name, and either name can be used: a file created with a long name gets a short name made from it, the way Windows makes one (eg, `MEETIN~1.TXT`), and the long names of files created by Windows can be used, too, if they're ASCII.  Long names are compared in any case, and a file or directory created by COPY, MD, REN, or SAVE keeps the case of the name typed (eg, `MD "Old Letters"`).  A name with wildcards that isn't an 8.3 filespec (eg, `*notes*`, `"Meeting*"`, or `*.html`) matches long names, in any case, and the short names of files that have none, so `DEL *notes*` deletes every file whose long name contains "notes"; an 8.3 filespec (eg, `*.TXT`) matches short names only, as in PC DOS.  DIR lists each file's long name (or its short name, if it has none) after its time, DIR ~F lists long names, DIR ~N sorts by long name, in any case, and DIR's headings, DIR ~F's paths, the prompt, CD, and [CURDIR$](../basic/func/#curdir) use long directory names (or short ones, for a path longer than 63 characters), but DIR ~W shows short names, and DIR ~S works with a name or pattern of up to 63 characters.  CD-ROM and network drives don't support long names.  [Tab](../../intro/#typing-commands) completes long names, too.  To try them, see the [Long Filenames demo](/machines/demos/bd/lfn/).

A file name can also be preceded by a path of directory names, each followed by the path character (`\` by default, or `/` when [PATHCHAR](../../cfg/#pathchar) is `/`).  A path that begins with the path character starts at the root directory (eg, `TYPE \SUBDIR\INSIDE.TXT`); otherwise, it starts at the drive's current directory (see [CD](#cd)), which the prompt displays (eg, `<C:\SUBDIR>`).  A directory name of `.` refers to the same directory, and `..` refers to the parent directory (eg, `TYPE ..\HELLO.TXT`).  Each session has its own current directory for every drive.

DOS commands and external programs can use paths at the prompt and in BAT or BAS files (eg, `DIR \BD` or `\BD\BIN\SLEEP 1`), including after a colon that separates commands.  In BASIC file statements such as OPEN, supply a path as a quoted string or string variable.

A file name (or path, or filespec) can also be quoted or a string variable, whose value is used (eg, `F$ = "PRIMES.BAS"` and then `TYPE F$`, or `COPY CON: NAME$`), but not an expression.  An empty string variable is the same as no file name (eg, `DIR E$` lists all files when `E$` is empty), and a file name that looks like a string variable must be quoted (eg, `TYPE "TEST$"`).  See [Command Arguments](../../lang/#command-arguments) for the details, and for how BASIC file statements (eg, OPEN) and external commands differ.

REN renames or moves a file or directory on the same drive.

### Device Names {#device-names}

A device name ends with a colon (eg, `CON:`, `PRN:`, `AUX:`, `COM1:`, `LPT1:`, or `NUL:`), and can be used in place of a file name (eg, `COPY CON: TEST.TXT`, `COPY TEST.TXT NUL:`, or `DIR > NUL:`).  Without the colon, it's an ordinary file name (eg, `DIR > NUL` creates a file named NUL), so a file can never be mistaken for a device, or a device for a file.  Only BDSYS settings (eg, `AUX=COM1`) and a session's console (eg, `> @2`) need no colon.  Any settings follow the colon without a space (eg, `COM1:9600,E,7,1`): after a space, they're another argument, which is an error (eg, `COPY TEST.TXT COM1: 9600`).

A device that doesn't read or write data is an error when it's used that way: eg, `COPY TEST.TXT CLOCK:` displays "Unable to write file", and `TYPE CLOCK:` displays "Unable to read file".  A disk drive's device (FDD:, HDD:, or CDD:) can't be opened at all (eg, `COPY TEST.TXT FDD:` displays "Unable to open FDD:"), since its drives are used by their letters (eg, `A:`).  NUL: accepts all output and returns no input, and `PIPE:` is the device that each `|` in a command line uses: every open of `PIPE:` makes a new pipe, which no other program can open, so a write to one that nothing reads waits once its 128-byte buffer is full, until CTRL-C ends it (to share a pipe, use a named pipe, `PIPE:`*name*; see [OPEN](../basic/#open)).

Programs that weren't written for BASIC-DOS can still use the device names that DOS has always had without a colon (eg, LINK's `NUL` for no map file), but not BASIC-DOS's own device names (eg, `PIPE:`).

### CD

> CD [*drive*:][*path*]

Changes the current directory of *drive* (or the current drive) to *path*.  If no *path* is specified, the drive's current directory is displayed.

	<C:\>CD SUBDIR
	<C:\SUBDIR>CD
	C:\SUBDIR

	<C:\SUBDIR>CD ..
	<C:\>

### COPY

> COPY *input* [*output*] [/S] [/Y]

Copies the contents of the input file or device to the output file or device.  Any argument after the output is a [usage error](../#usage-errors).  The output file is created, or truncated if it already exists, and like PC DOS, it gets the input file's date and time.  If the output is a drive or directory (or is omitted, which means the current directory), the input's filename (without any drive or path) is used.  With wildcards (? and *), every matching file is copied, and its name is displayed; the output must then be a drive or directory (or omitted).  A file cannot be copied onto itself, or onto a file that another session has open.  If the disk fills up, COPY reports "Insufficient disk space".  COPY stops at the first file it can't copy.

Input files separated by `+` are combined (concatenated) into the output file, which must be specified (eg, `COPY A.BIN+B.BIN C.BIN`), and which gets the current date and time.  COPY always copies and concatenates entire files, as binary data, so `/B` has no effect (it's accepted, anywhere on the line, for compatibility with PC DOS); to copy a text file only up to its first CTRL-Z, use [TYPE](#type) with redirection instead (eg, `TYPE A.TXT > B.TXT`).  COPY reads and writes through a temporary block of up to 32K (or half of the largest free block, if that's smaller), which it frees when it's done.

If the output file already exists, a COPY typed at the prompt asks before overwriting it (eg, `Overwrite B:PRIMES.BAS (Y/N/A)?`), and asks again until **Y** (yes), **N** (no: skip this file, and go on to the next one, if any), or **A** (yes, and don't ask about any other files) is entered.  `/Y` overwrites files without asking.  Like later versions of DOS, COPY never asks in a BAT or BAS file, or when [COMMAND /C](../external/command/) runs it (eg, from a makefile), so programs don't need `/Y`.  (A COPY on a SHELL= line of BDSYS does ask, as if it had been typed.)  It doesn't ask about devices, or about a file that can't be overwritten (eg, a read-only file), which is an error.  Skipping a file isn't an error.

`/S` copies the matching files in every subdirectory of the input directory, too, to subdirectories with the same names in the output directory.  The *input* can also be just a drive or directory, which copies all its files.  The *output* is always a directory (or omitted, for the current directory), and it's created if it doesn't exist (but the directory that contains it must exist).  Subdirectories are created as needed: if every file is being copied (`*.*`, or just a directory), that's all of them, including empty ones, and otherwise only those with matching files.  Hidden and system files and directories aren't copied.  If the output directory is inside the input directory (eg, `COPY \ \BACKUP /S`), it isn't copied into itself.  COPY stops with "Not enough memory" if subdirectories are nested too deeply (10 levels are always fine).

The *input* can also be files in an ARC, ZIP, or IMG file (eg, `COPY FOO.ZIP\*.TXT`), and the *output* can be an ARC or ZIP file, which the files are compressed into (eg, `COPY *.TXT FOO.ZIP\`); see [Archives](#archives).

On a machine with too little memory for all of COMMAND.COM (eg, 64K), COPY overwrites files without asking, `/S` displays "Not enough memory", and files in an archive can't be found or added (see [Low Memory](../../lang/#low-memory)).

	COPY PRIMES.BAS B:
	COPY B:\*.BAS
	COPY B:\*.BAS /Y
	COPY \BD\DEMOS B:\DEMOS /S
	COPY FOO.ZIP\ SUBDIR /S
	COPY *.TXT FOO.ZIP\

### DEL

> DEL *file*

Deletes the specified file.  With the wildcards `?` and `*` (as in [DIR](#dir)), every matching file is deleted (eg, `DEL *.TMP` or `DEL SUBDIR/T?.TXT`); hidden and system files and directories never match.  It's an error if no file matches.  Like PC DOS, a file name of `*.*` (eg, `DEL *.*` or `DEL SUBDIR/*.*`) first asks `Are you sure (Y/N)?`, and asks again until **Y** or **N** is entered.  An empty string variable is the same as no file name, so `DEL E$` reports `Missing filename` when `E$` is empty.  Only one file name can be given, and anything after it is a syntax error, so a Microsoft BASIC-style expression like `DEL "TEMP" + N$` must be assigned to a variable first (eg, `F$ = "TEMP" + N$ : DEL F$`).  Microsoft BASIC's KILL isn't supported; use DEL.

### DIR

> DIR [*filespec*] [/A] [/F] [/N] [/R] [/S] [/T] [/V] [/W] [/Z]

Displays a directory listing of all files matching the given *filespec* (or all files if none is specified).  The listing begins with the drive's volume label (eg, `Volume in drive A is BD-S80`, or `Volume in drive A has no label`), the full path of the directory (eg, `Directory of A:\BD\DEMOS`), and a blank line (unlike DOS 2.x, there's no blank line before the volume label, and neither line is indented), and it ends with the number of files listed (not counting directories, unlike PC DOS), the total of their sizes (up to 4Gb), and the bytes free; an empty root directory is listed the same way, with `0 files`.  The *filespec* can contain the wildcards `?` (any character) and `*` (any characters to the end of the name or extension).  Sizes get 10 columns, so that a line takes 39 columns (a hidden file's asterisk can touch a 10-digit size); on a console with fewer than 40 columns (eg, a 40-column console with borders, which has 38), sizes get 8 columns instead, since a line that filled the console would be followed by a blank line.  Subdirectories are listed with `<DIR>` in place of a size, and if *filespec* is a directory (eg, `DIR SUBDIR` or `DIR /`), the files in that directory are listed.  Use `DIR | MORE` to pause after each screenful of output.

Files with the hidden attribute (eg, BDIO.SYS and BDOS.SYS) are listed only with `/A`, with an asterisk after the name (eg, `BDIO     SYS*`).  Unlike PC DOS, DIR lists system files that aren't hidden; see [ATTRIB](../external/attrib/).  `/S` lists the matching files in every subdirectory, too (in hidden subdirectories only with `/A`): each directory with matches gets its own `Directory of` line and totals (a path longer than 63 characters is listed the way that you typed it, followed by short names), and the listing ends with the grand totals (the sums of those totals, in the same columns) and the bytes free:

	     129 total   2,019,492 bytes total
	                 6,447,104 bytes free

It can't search a subdirectory of a directory whose own path is longer than about 110 characters, so there, the listing stops with `Unable to find` and the path.

`/W` lists only the names, each in a 16-character column, with as many columns as the console has room for (5 on an 80-column screen, or 2 on a 40-column screen).  Unlike PC DOS, each name is shown with its period (eg, `HELP.TXT`), and a subdirectory's name is followed by the path character (eg, `BD\`) instead of `<DIR>`, even if the subdirectory is hidden; a hidden file's name is followed by an asterisk (eg, `BDOS.SYS*`).  For a Unix-style listing, see [LS](../external/ls/).

`/F` lists only the full name of each matching file and subdirectory (eg, `C:\BD\DEMOS\DALEKS.BAS`), one per line, with no volume label, `Directory of` line, or bytes free, and without the `.` and `..` entries.  The listing ends with the same line of grand totals that `/S` displays (but only once, with `/F /S`).  To save only the names, for other commands to use, leave out the totals with FIND (eg, `DIR /F /S *.BAS | FIND ":" > FILES.TXT`).  It works with `/A`, `/S`, and the sort options, but not with `/V` or `/W`.  For an empty directory, only the totals are displayed.

`/N` sorts each directory's files by name (comparing the whole name, period included, so `FOO.BAS` comes before `FOO1.BAS`), `/T` sorts them by date and time, newest first, and `/Z` sorts them by size, largest first (subdirectories have a size of 0); files with the same date and time (or size) stay in the order the directory has them.  With `/S`, `/N` also lists the subdirectories in name order (otherwise, they're listed in the order the directory has them).  `/R` reverses the sorted listing (eg, `DIR /T /R` lists the oldest first, and `DIR /N /R` lists names from Z to A), and has no effect without a sort option.  Only one of `/N`, `/T`, and `/Z` can be used.  LS uses the same letters for the same options (and always sorts by name otherwise).  Sorting needs memory for every matching file in a directory (22 bytes each), so a directory with too many displays "Not enough memory".

`/V` verifies each file, by reading all of it, and displays its CRC-32 as 8 hexadecimal digits between the size and the date (eg, `98045851`), so that copies of a file can be compared.  It's the same checksum that ZIP files use, so a file on a disk has the same one as the file in a ZIP file that it came from.  A file that can't be read is reported (eg, `Unable to read FOO.DAT`), and the listing goes on, but with ERRORLEVEL set to 1.  `/V` works with `/A`, `/S`, and the sort options, but not with `/F` or `/W`.

On a machine with too little memory for all of COMMAND.COM (eg, 64K), `/F`, `/N`, `/R`, `/S`, `/T`, `/V`, and `/Z` aren't available, and DIR displays "Not enough memory" instead, and files in an archive can't be found (see [Low Memory](../../lang/#low-memory)).

	DIR *.BAS
	DIR /S *.BAS
	DIR /T /R *.BAS
	DIR /F /S \*.BAT
	DIR /W \BD\BIN
	DIR /V A:
	DIR FOO.ZIP\

#### Archives {#archives}

DIR, COPY, and TYPE treat an ARC or ZIP file as if it were a directory when its name is followed by the path character, and they do the same for the files in a disk image, an IMG file (see [Disk Images](../external/archive/#disk-images)), which can only be their input (eg, `DIR DISK.IMG\ /S` or `COPY DISK.IMG\ B: /S`).  `DIR FOO.ZIP\` lists the files and directories at the top of FOO.ZIP, and with `/S`, every file in it, each directory with its own `Directory of` line and totals.  With `/S` or `/F`, the listing ends with the grand totals (the files' actual sizes, and no bytes free).  `COPY FOO.ZIP\` extracts the files at the top into the current directory, or into an output directory, and with `/S`, it extracts every file, creating the output directory and any subdirectories.  A listing of an archive also shows each file's compressed size, in parentheses after its size (eg, `README   TXT       5045       (3387) 12-19-26  8:39a`), except on a console with fewer than 53 columns, which the line wouldn't fit.  `TYPE FOO.ZIP\README.TXT` displays a file without extracting it.  Wildcards and the path of a directory or file in the archive work, too:

	DIR FOO.ZIP\
	DIR FOO.ZIP\*.TXT
	DIR FOO.ZIP\ /S
	DIR FOO.ZIP\*.TXT /S
	DIR FOO.ZIP\SRC
	COPY FOO.ZIP\ SUBDIR /S
	COPY FOO.ZIP\SRC\*.ASM B:
	TYPE FOO.ZIP\README.TXT
	TYPE FOO.ZIP\DOCS\*.TXT | MORE

With `/V`, DIR tests an archive: it decompresses every file that it lists, without writing it anywhere, checks it against the archive's own checksum, and displays the file's CRC-32, as it does for any other file.  (An ARC file has only 16-bit checksums, which are what's checked, but what's displayed is still a CRC-32.)  For example, this tests all of FOO.ZIP, and sets ERRORLEVEL to 1 if any of it is damaged:

	DIR FOO.ZIP\ /S /V

COPY's *output* can be an archive, too, which adds the files to it, compressing them the way that PKZIP 1.02 and ARC 5.12 did, so that those programs (and later ones) can extract them; the archive is created if it doesn't exist, which is the only time its name has to end with `.ZIP` or `.ARC`.  A path after the archive's name puts the files in that directory of a ZIP file (an ARC file has no directories), and for a single file, the path can end with the name to give it instead (eg, `COPY HELP.TXT FOO.ZIP\DOCS\README.TXT`).  With `/S`, the files in subdirectories are added to the same directories of a ZIP file.  A file that's already in the archive is replaced, after asking, as COPY does for any other file:

	COPY *.TXT FOO.ZIP\
	COPY SRC FOO.ZIP\SRC\ /S
	COPY README.TXT FOO.ARC\

Without a path character after its name, an archive is a file like any other (eg, `DIR FOO.ZIP /V` or `COPY FOO.ZIP B:`).  All of their other options work with files in an archive, except for DIR's `/A` (every file in an archive is listed, hidden or not), and `/F` lists names that DIR, COPY, and TYPE can use (eg, `C:\FOO.ZIP\SRC\MAIN.ASM`).  Sorting (`/N`, `/T`, or `/Z`) needs up to 64K more memory, which is enough for 3,000 files or more.  Only DIR, TYPE, COPY, and [LOAD](#load) can refer to them (so `DEL FOO.ZIP\README.TXT` doesn't work).  COMMAND runs [ARCHIVE.COM](../external/archive/) to do the work, so ARCHIVE.COM must be in the current directory or [PATH$](../basic/func/#path), with about 57K of free memory (and 32K more to add files); see its page for the kinds of archives it can read and write, and the errors it reports.

### LOAD

> LOAD *file*

Loads the specified BAS or BAT file without running it, so that it can be [LIST](../system/#list)ed or [RUN](../system/#run).  If no extension is specified, BAT is tried first, and then BAS (as when running a program).  If the file isn't in the current directory, and its name doesn't include a drive or directory, LOAD searches the directories listed in [PATH$](../basic/func/#path), as running a program does.  The file can be a text file or a tokenized BAS file saved by BASICA or GW-BASIC (but not a protected one).  The last line of a text file doesn't need to end with a newline, and any CTRL-Z after it is ignored.  A line can have up to 255 characters: if one is longer, LOAD keeps the first 255, reports `Line buffer overflow in line` *n* (the line's label, or if it has none, its position in the file), sets [ERRORLEVEL](../basic/func/#errorlevel) to 1, and loads the rest of the program.  A BAS or BAT file with a line that long can't be run by name; it must be loaded and corrected first.  LOAD can't be used inside a BAS or BAT file yet (it reports "Not allowed in a program"); to run another program from a BAS or BAT file, just use its name.

The *file* can also be in an ARC, ZIP, or IMG file (eg, `LOAD FOO.ZIP\BAR.BAS`, or just `LOAD FOO.ZIP\BAR`); see [Archives](#archives).  Wildcards aren't allowed.  If the file isn't there, or its data is damaged, the program that was already loaded isn't affected.  [ARCHIVE.COM](../external/archive/) decompresses the file in another session while LOAD loads it, so there must be a free session (see [SESSIONS=](../../cfg/#sessions)), and as with TYPE, there must be enough memory for all of COMMAND.COM.  To save the program, use [SAVE](#save) with a new file name.

> LOAD *drive*: [*disk*|*n*]

When BASIC-DOS is running in [PCjs](https://www.pcjs.org/), LOAD with just a drive asks PCjs to put a disk in that drive: a diskette in a diskette drive, or a disc in a CD-ROM drive.  PCjs looks for the *disk* in the drive's list of disks (the one its drop-down menu shows):

- A disk whose name matches the *disk* exactly (ignoring case) is loaded.
- Otherwise, every word of the *disk* must appear somewhere in a disk's name, in any order (eg, `LOAD A: DOS 2.00 PC`); words in quotes must appear together (`LOAD A: "PC DOS" 2.00`).
- A word that looks like a file name (eg, `ADVENT.EXE`, or one with wildcards, like `*.BAS` or `ADV*`) looks for disks with a matching file instead, and any other words narrow the search to disks whose names have them (eg, `LOAD A: PC-SIG ADVENT.EXE`).  On a CD-ROM drive, a file search finds only EXE, COM, BAS, and ZIP files.  If no disk has the file, the word is treated like any other.
- `NONE` removes the drive's disk.

If one disk matches, LOAD loads it and says so (eg, `Loaded "PC DOS 2.00 (Disk 1)" in A:`, followed with a file search by the file it found, such as `\GAMES\ADVENT.EXE`, and its date); `LOAD` *drive*`: NONE` displays `Removed the disk in` *drive*`:`.  If several match, LOAD lists them, numbered (and as many as fit), without loading any (and sets ERRORLEVEL to 1); `LOAD` *drive*`:` *n* then loads number *n* from that list, as the last line of the list says.  Without a *disk*, LOAD displays the name of the drive's current disk (or `None`).

LOAD *drive*: can also be used in a BAS or BAT file.  It reports "Unable to find X" if no disk matched, "Invalid drive" if PCjs has no such drive, and "Unable to load X" if the disk couldn't be loaded (or there's no PCjs).

	LOAD A: PC DOS 2.00
	LOAD B: *.BAS
	LOAD B: 3

### MD

> MD [*drive*:]*path*

Creates a new directory, which initially contains only the `.` and `..` entries.  A directory grows as needed when files are added to it (unlike the root directory, which has a fixed size).

	MD GAMES

### MERGE

> MERGE *file*

Adds the numbered lines of the specified BAS file to the loaded program, replacing any lines with the same numbers, as if they had been typed at the prompt.  If no extension is specified, .BAS is used, and the file is found the same way [LOAD](#load) finds it.  Every line in the file must be numbered (blank lines are ignored).  MERGE can't be used inside a BAS or BAT file; use [CHAIN MERGE](../basic/#chain) instead.

	LOAD MUSIC
	MERGE MARCH

### RD

> RD [*drive*:]*path*

Removes a directory, which must be empty (except for its `.` and `..` entries) and can't be the current directory of any session.

	RD GAMES

### REN

> REN *source* *destination*

Renames or moves one file or directory on the same drive.  Both paths are relative to the current directory unless qualified.  The destination can be a new filename (eg, `REN OLD.TXT NEW.TXT` or `REN IN/OLD.TXT OUT/NEW.TXT`) or an existing directory (eg, `REN IN/OLD.TXT OUT`), which retains the original filename.

An existing destination is never overwritten.  File contents, size, attributes, and timestamps are preserved.  Directories, including their contents, can also be moved; their parent (`..`) is updated, and active current directories remain valid.  A directory cannot be moved into itself or a descendant.  Open source files and files on an open volume cannot be moved, but files within a moved directory can remain open.  Cross-drive moves and wildcard names are not supported.

### SAVE

> SAVE *file*

Saves the currently loaded program as a text file, which LOAD can load again.  If no extension is specified, BAS is used.  An existing file with the same name is replaced.  If the program can't be saved completely, SAVE reports "Insufficient disk space" (or "Unable to write file"); the program remains loaded, so you can free some space or save it to another disk.  On a machine with 64K, LOAD a program before you change and save it (see [Memory Usage](../external/command/#memory-usage)).

	SAVE B:HELLO

### TYPE

> TYPE *file*

Displays the contents of the specified file, or with wildcards (? and *), the name and contents of every matching file.  A CTRL-Z ends the contents of each file.  Like COPY, TYPE reads through a temporary block of up to 32K.

The *file* can also be in an ARC, ZIP, or IMG file (eg, `TYPE FOO.ZIP\README.TXT`); see [Archives](#archives).  Like COPY, TYPE can't find files in an archive on a machine with too little memory for all of COMMAND.COM (eg, 64K).

{% include footer.html prev="Sound Commands:../device/sound/" next="External Commands:../external/" %}
