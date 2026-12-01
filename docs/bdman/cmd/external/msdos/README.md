---
layout: sheet
title: MSDOS
permalink: /docs/bdman/cmd/external/msdos/
---

{% include header.html %}

> MSDOS [*version*] [*program* [*arguments*]]

Runs *program* (any command, including a BAT file, since MSDOS runs it as `COMMAND /C` *program* [*arguments*]), or without one, a command shell (until `EXIT`), with DOS services that some real-mode programs need but BASIC-DOS doesn't provide itself.  So far, there's one: Load Overlay (DOS function 4B03h), which programs built with Borland C use to replace themselves with another program (the C runtime's `exec` functions).  For example, the VIEW program on the Simtel CD-ROMs unzips a file by replacing itself with UNZIP, so on a Simtel disc, run `MSDOS GO` instead of `GO`, or run `MSDOS` and then `GO`.  Without MSDOS, such a program fails when it tries to run the other one, usually after it has released its own memory, so it just ends (VIEW displays a few garbage characters first).

A *version* (a number, optionally followed by a decimal point and one or two digits, eg, `5`, `3.3`, or `3.30`, where `3.3` is 3.30) is the DOS version that programs get when they ask for it (DOS function 30h), for programs that refuse to run on the version that BASIC-DOS reports, as MS-DOS's SETVER provided (eg, `MSDOS 3.30 OLDPROG`, or `MSDOS 5` for a shell whose programs all get version 5.00).  A major version over 255, or more than two digits after the decimal point, is a [usage error](../../#usage-errors); an argument that isn't just a number (eg, `3DMAZE`) is the *program*.  Without a *version*, programs get BASIC-DOS's own version.

Programs that MSDOS (or a program run under it) runs also get their full names (eg, `D:\SETUP.EXE`) after the strings in their environments, as DOS 3.0 and up provide, since a C program uses that name as `argv[0]` on DOS 3.0 or up (eg, the SETUP program on the Microsoft Programmer's Library disc requires a drive in it, and otherwise says that it needs DOS 3.0, so run `MSDOS 3.0 SETUP`).

If there's a CD-ROM drive, programs also get the MSCDEX functions (INT 2Fh, AH = 15h) that CD-ROM programs use to find the drive (1500h, 150Bh, and 150Dh), check MSCDEX's version (150Ch, which reports 2.10), and send device requests to the drive (1510h), although BASIC-DOS reads the disc itself: the drive answers as one with a data disc and no audio, so its audio status is always stopped (no audio plays), and a raw read (READ LONG) is an unknown command.  Some programs need them even without audio (eg, The Manhole, which otherwise says `CD-ROM Extensions not installed` and then waits forever for its audio to stop); on an 80386 in protected mode, such a program runs under MSDOS automatically (see [V86](../v86/)).

MSDOS provides these services by hooking INT 21h (and INT 2Fh, for a CD-ROM drive) for as long as it runs (in real mode, programs in other sessions get them, too, including any *version*), and the hook is removed when MSDOS ends, however it ends (eg, CTRL-ALT-DEL or [KILL](../../internal/kill/)).  Protected mode can't load real-mode programs, so in protected mode on an 80386, MSDOS runs `START V86 MSDOS` [*program* [*arguments*]], which runs MSDOS again, in a [V86](../v86/) machine on a console of its own that gets the focus, where it hooks the machine's INT 21h and runs the command; the machine, and its console, close when the command (or the shell) ends, after `Press any key to return to your original prompt`.  COMMAND does the same when it can't load a real-mode program in protected mode (eg, `WOLF3D` at the prompt; see [V86](../v86/)), so such a program gets these services, too.  As with START, MSDOS doesn't wait for the machine: it ends as soon as the machine has started (so a BAS or BAT file goes on with its next command), and the command's input and output are its new console (to keep them redirected, run `V86 MSDOS` [*program* [*arguments*]] instead, which runs the machine on the current console).  In protected mode on an 80286, which has no V86 mode, MSDOS displays `Real mode required` (see [CPU](../../../cfg/#cpu) for how to start BASIC-DOS in real mode).  Any switch before *program* is a [usage error](../../#usage-errors).

ERRORLEVEL is set to the command's exit code (COMMAND's, which is the program's; in protected mode, START's), or 1 if MSDOS couldn't run COMMAND.COM (from the root of the system drive) or needs real mode.

Source: [msdos.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/msdos/msdos.asm)

{% include footer.html prev="MORE:../more/" next="SED:../sed/" %}
