---
layout: sheet
title: MSDOS
permalink: /docs/bdman/cmd/external/msdos/
---

{% include header.html %}

> MSDOS [*version*] [*program* [*arguments*]]

Runs *program* (any command, including a BAT file, which it runs as DOS does; see [Batch Files](#batch-files), since MSDOS runs it as `COMMAND /C` *program* [*arguments*]), or without one, a command shell (until `EXIT`), with DOS services that some real-mode programs need but BASIC-DOS doesn't provide itself.  One is Load Overlay (DOS function 4B03h), which programs built with Borland C use to replace themselves with another program (the C runtime's `exec` functions).  For example, the VIEW program on the Simtel CD-ROMs unzips a file by replacing itself with UNZIP, so on a Simtel disc, run `MSDOS GO` instead of `GO`, or run `MSDOS` and then `GO`.  Without MSDOS, such a program fails when it tries to run the other one, usually after it has released its own memory, so it just ends (VIEW displays a few garbage characters first).

A *version* (a number, optionally followed by a decimal point and one or two digits, eg, `5`, `3.3`, or `3.30`, where `3.3` is 3.30) is the DOS version that programs get when they ask for it (DOS function 30h), for programs that refuse to run on the version that BASIC-DOS reports, as MS-DOS's SETVER provided (eg, `MSDOS 3.30 OLDPROG`, or `MSDOS 5` for a shell whose programs all get version 5.00).  A major version over 255, or more than two digits after the decimal point, is a [usage error](../../#usage-errors); an argument that isn't just a number (eg, `3DMAZE`) is the *program*.  Without a *version*, programs get BASIC-DOS's own version.

Programs that MSDOS (or a program run under it) runs also get their full names (eg, `D:\SETUP.EXE`) after the strings in their environments, as DOS 3.0 and up provide, since a C program uses that name as `argv[0]` on DOS 3.0 or up (eg, the SETUP program on the Microsoft Programmer's Library disc requires a drive in it, and otherwise says that it needs DOS 3.0, so run `MSDOS 3.0 SETUP`).

Programs that look inside DOS (eg, McAfee's PROVIEW, which displays the system's memory blocks, drivers, and interrupts) use DOS's undocumented "list of lists" (DOS function 52h), which BASIC-DOS doesn't have, so without MSDOS, they fail or hang.  MSDOS gives them one with the system's memory blocks (or in a V86 machine, the machine's), the number of drives, and a single device driver, NUL; it has no drive tables, so what such a program says about drives (eg, their types) can be wrong, and a program that asks DOS for a drive's table (DOS functions 1Fh and 32h) is told that the drive is invalid.

Some programs that take over the machine use all of the memory below the BIOS's memory size (INT 12h), because DOS leaves nothing above a program that has all the memory it can get, but BASIC-DOS can keep some of its own there (eg, COMMAND's variables), so under MSDOS, the memory size is where the program's own memory ends.  For example, NetWare 386's SERVER, which needs real mode, returns to the prompt after its DOWN and EXIT commands if it was run with `MSDOS SERVER` (and it doesn't run without MSDOS, because it finds its own file by its full name, above).

### Batch Files {#batch-files}

Under MSDOS, a BAT file is a DOS batch file: COMMAND gives each BAT file that it's asked to run (at the prompt, or with COMMAND /C, but not one that a BAS or BAT program runs) to MSDOS, which runs it the way DOS's COMMAND does, giving COMMAND its commands one at a time, which COMMAND runs as if they'd been typed (and displays first, with the prompt, while ECHO is on).  In a batch file's lines, `%0` through `%9` are its name (as typed) and arguments, after any SHIFTs, `%`*name*`%` is a variable that SET set, and `%%` is a `%`; a line that starts with `@` isn't displayed, and a line that starts with `:` is a label.  MSDOS runs DOS's batch commands itself:

- `ECHO` displays whether ECHO is on, `ECHO ON` and `ECHO OFF` turn it on and off, `ECHO.` displays a blank line, and `ECHO` *text* displays the text (as `PRINT "`*text*`"`, so redirecting it works too, eg, `ECHO text >> LOG.TXT`)
- `SET` displays the variables, and `SET` *name*`=`*value* sets one (an empty *value* removes it); `PATH` [*path*] does the same for PATH (`PATH ;` for none), and setting PATH sets [PATH$](../../basic/func/#path), too
- `IF` [`NOT`] `ERRORLEVEL` *n* | `EXIST` *filespec* | *string1*`==`*string2* *command* runs *command* if ERRORLEVEL is *n* or more, a file matches *filespec*, or the strings are the same (in the same case), or with `NOT`, if not
- `GOTO` *label* continues after the line `:`*label* (the first 8 characters count, in any case), `SHIFT` makes `%1` the next argument (and so on), and `CALL` *file* runs another batch file and then continues (without CALL, the other batch file replaces the one that runs it, as in DOS)
- `FOR %%`*v* `IN (`*set*`) DO` *command* runs *command* once for each item of *set*, with `%`*v* replaced by the item, where an item with `*` or `?` is each file it matches
- `PAUSE` displays `Press any key to continue . . .` and waits for a key, `REM` does nothing, and so do `CTTY`, `PROMPT`, and `VERIFY`
- `BREAK` displays whether BREAK is on, and `BREAK ON` and `BREAK OFF` turn it on and off (with the same DOS function, 33h, that programs use): normally, DOS checks for CTRL-C only when a program reads or writes characters (or checks for a key), but with BREAK on, it checks whenever a program uses DOS (eg, to read a file); when MSDOS ends, BREAK is what it was when MSDOS started
- `CHDIR`, `MKDIR`, `RMDIR`, `RENAME`, and `ERASE` are COMMAND's `CD`, `MD`, `RD`, `REN`, and `DEL`

The variables that SET sets are in a master environment that MSDOS keeps (starting with a copy of its own environment), which every program that runs under MSDOS gets, along with the COMSPEC and PATH that COMMAND gives every program.  If CTRL-C ends a command, MSDOS asks `Terminate batch job (Y/N)?`.  Lines that are BASIC statements still run (as they would at the prompt), but a line number in a batch file isn't a label (a line that starts with a number is added to the loaded program, as at the prompt), so run BASIC-DOS's own BAT files without MSDOS.

If there's a CD-ROM drive, programs also get the MSCDEX functions (INT 2Fh, AH = 15h) that CD-ROM programs use to find the drive (1500h, 150Bh, and 150Dh), check MSCDEX's version (150Ch, which reports 2.10), and send device requests to the drive (1510h), although BASIC-DOS reads the disc itself: the drive answers as one with a data disc and no audio, so its audio status is always stopped (no audio plays), and a raw read (READ LONG) is an unknown command.  Some programs need them even without audio (eg, The Manhole, which otherwise says `CD-ROM Extensions not installed` and then waits forever for its audio to stop); on an 80386 in protected mode, such a program runs under MSDOS automatically (see [V86](../v86/)).

MSDOS provides these services by hooking INT 12h, 21h, and 2Fh for as long as it runs (in real mode, programs in other sessions get them, too, including any *version*), and the hooks are removed when MSDOS ends, however it ends (eg, CTRL-ALT-DEL or [KILL](../../internal/kill/)).  Protected mode can't load real-mode programs, so in protected mode on an 80386, MSDOS runs `START V86 MSDOS` [*program* [*arguments*]], which runs MSDOS again, in a [V86](../v86/) machine on a console of its own that gets the focus, where it hooks the machine's interrupts and runs the command; the machine, and its console, close when the command (or the shell) ends, after `Press any key to return to your original prompt`.  COMMAND does the same when it can't load a real-mode program in protected mode (eg, `WOLF3D` at the prompt; see [V86](../v86/)), so such a program gets these services, too.  As with START, MSDOS doesn't wait for the machine: it ends as soon as the machine has started (so a BAS or BAT file goes on with its next command), and the command's input and output are its new console (to keep them redirected, run `V86 MSDOS` [*program* [*arguments*]] instead, which runs the machine on the current console).  In protected mode on an 80286, which has no V86 mode, MSDOS displays `Real mode required` (see [CPU](../../../cfg/#cpu) for how to start BASIC-DOS in real mode).  Any switch before *program* is a [usage error](../../#usage-errors).

ERRORLEVEL is set to the command's exit code (COMMAND's, which is the program's; in protected mode, START's), or 1 if MSDOS couldn't run COMMAND.COM (from the BD\BIN directory of the system drive) or needs real mode.

Source: [msdos.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/msdos/msdos.asm)

{% include footer.html prev="MOUNT:../mount/" next="NET:../net/" %}
