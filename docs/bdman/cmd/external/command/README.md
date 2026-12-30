---
layout: sheet
title: BASIC-DOS Command Shell
permalink: /docs/bdman/cmd/external/command/
---

{% include header.html %}

**COMMAND.COM** is the BASIC-DOS Command Shell.  Unlike other operating systems, which have a *Command Interpreter* for running operating system commands and a *BASIC Interpreter* for running BASIC language programs, BASIC-DOS provides a unified command shell.

Each console runs its own copy of COMMAND.COM (from the BD\\BIN directory of the boot disk, by default), as specified by a [SHELL=](../../../cfg/#shell) line in BDSYS.  Copies share the same code, so each additional console needs only a small amount of additional memory.

### Startup Commands

> COMMAND [/Q] [*command*[:*command*]...]  
> COMMAND /C *command*  
> COMMAND /W *command*

Any commands following COMMAND are run when it starts (eg, `SHELL=BD\BIN\COMMAND.COM AUTOEXEC.BAT`).  There is no automatic AUTOEXEC.BAT; each session's startup commands must be given explicitly.

Before its startup commands, COMMAND.COM sets a string variable from each variable in its environment, except COMSPEC (eg, `LIB=C:\LIB` sets LIB$), which is how the [variables](../../../cfg/#variables) that BDSYS sets reach each session; with too little memory for all of COMMAND.COM (eg, 64K), only PATH$ is set.  The programs that COMMAND.COM runs get only COMSPEC and PATH (from PATH$) in their environments.

On a machine with no real-time clock (eg, an IBM PC or PC XT), the first [SHELL=](../../../cfg/#shell) program prompts for the date and time before running its startup commands, as PC DOS does at boot (press Enter to keep each value).  In PCjs, a PC or PC XT gets the host's date and time when it boots, so there are no prompts, unless a letter was pressed at the boot message (see [Starting BASIC-DOS](../../../intro/)).  `/Q`, which must come before any commands, skips the prompts (eg, `SHELL=BD\BIN\COMMAND.COM /Q PATH$="A:\"`).

`/C` runs *command*, without displaying a banner, and then exits, with ERRORLEVEL as its exit code (eg, `COMMAND /C PRINT 1+2`), unless it's a session's [SHELL=](../../../cfg/#shell) program, which displays the prompt instead (see [EXIT](../../system/#exit)).  It's how the C runtime's system() function runs a command, so a program like MAKE can tell when one fails.  Unlike other switches, it can start with `/` even if [SWITCHAR](../../../cfg/#switchar) has changed the switch character.

`/W` is like `/C`, but if COMMAND.COM is the first program of its session (eg, `START COMMAND /W FIBO.BAS`), whose console closes when it exits, it first displays `Press any key to close this session` and waits for one, so that the last screen can be read, as [V86](../v86/) does.  The BASIC-DOS Session Manager runs programs that way.

Running COMMAND.COM from the prompt starts another copy of the shell; type [EXIT](../../system/#exit) to return to the previous copy.

### Commands

COMMAND.COM performs all of the [BASIC](../../basic/), [device](../../device/), [disk](../../disk/), and [system](../../system/) commands in this manual itself, and runs everything else as an external command (see [Running Programs](../../../intro/#running-programs)).

### BASIC Compilation

BAS and BAT files, and commands typed at the prompt, are compiled into 8086 machine code, which is why BASIC-DOS programs run several times faster than the same programs in Microsoft BASIC.  A program is compiled as it runs: each line is compiled when the program first reaches it, so even a large program starts immediately.  A jump to a line that hasn't been compiled yet (eg, a GOSUB to a subroutine at the end of the program) compiles that line, and then the lines after it as the program reaches them, without compiling the lines it skipped; they're compiled when the program reaches them, too.  So lines are compiled in the order the program runs them, which means a DEFDBL, DEFINT, or DEFSTR affects the lines compiled after it (see [DEFINT](../../basic/#defint)), and a NEXT or WEND ends the innermost loop before it in the program (see [FOR](../../basic/#for)).  With too little memory for all of COMMAND.COM (eg, 64K), a jump to a later line compiles every line before it, too.  As in Microsoft BASIC, a statement that BASIC-DOS doesn't support causes a syntax error when the program reaches it, which ends the program.

When a BAS program ends, its compiled code is kept along with the program, if the whole program was compiled (eg, it ran past its last line, rather than stopping at an END), so [RUN](../../system/#run) can start it again without compiling it again.  The code is kept, too, if the whole program was compiled and CTRL-C stops it.

### Memory Usage

COMMAND.COM has a *resident* portion and a *transient* portion (about 45K).  Before running a COM or EXE program, COMMAND.COM frees any variable blocks it doesn't need, and if the program needs the memory, discards its transient portion, leaving more memory for the program: when memory is low (the largest free block is under 128K), or the program is an EXE file whose image and minimum allocation (from its header) need more than the largest free block.  Otherwise, it keeps the transient portion, since a program that stays resident (a TSR, eg, Microsoft Library's MSL, which are usually small) would be in the way of restoring it.  And while other sessions are running programs (eg, those started by [SM](../sm/)), low memory alone isn't enough: COMMAND.COM discards the transient portion only if the program can't be loaded otherwise, since another session's program could be using that memory when the first one ends.  When the program ends, the transient portion is restored: from a copy that COMMAND.COM saves at the top of free memory, if the program didn't overwrite it, or else by reloading it from COMMAND.COM, in the root directory of the drive it was loaded from (asking for that disk, if it isn't there).

If something else is using the transient portion's memory by then, COMMAND.COM displays `Can't reload COMMAND; press any key to retry`: end the program that's using it (eg, in another session) and then press a key.  If that isn't possible (eg, a TSR is in the way), CTRL-C ends this copy of COMMAND.COM instead.

The [MEM](../../system/#mem) command includes the transient portion in its total of available memory whenever it can be discarded (for a program that needs it).  The programs of a pipeline (eg, `DIR | SORT`) are loaded while COMMAND.COM is still whole, so they have only the memory that BASIC programs have (about 3.5K on a machine with 64K of memory).

On a machine with 64K of memory or less, a BAT or BAS file that runs out of memory can have about 4K more: COMMAND.COM discards the code for its prompt and DOS commands (eg, COPY, DATE, and DIR).  It's reloaded from COMMAND.COM (which asks for that disk, if it isn't there) when the program runs one of those commands, or when the program ends.  If what the program left in memory is in the way then, COMMAND.COM frees its compiled code, then all variables, and then the program itself.  A command that can't be reloaded while a program is running displays `Not enough memory`.

On those machines, the same 4K can also hold the code for OPEN, READ, INKEY$, and other statements and functions that aren't part of COMMAND.COM's core (see [Low Memory](../../../lang/#low-memory)).  It's loaded from COMMAND.OVL, in the same folder as COMMAND.COM, when a line that uses one of them is compiled, and it stays until the program ends (or until the program runs a DOS command, and then it's reloaded).  So a program that uses them has only the memory that was free at the prompt.  They display `Not enough memory` if the program has already used the 4K, or if COMMAND.OVL wasn't there when COMMAND.COM started.

A BAS file that those machines run by name is also loaded without its comment lines and indentation, so if you then LIST it, the comments are empty lines, and SAVE displays `Not enough memory` instead of replacing the file.  LOAD the file first if you want to change it.  Comments after a command are kept, and so is everything in a BAT file.

If there isn't enough memory to load a program, COMMAND.COM displays `Not enough memory`.  At the prompt, it first frees all variables, arrays, and user-defined functions (much as [CLEAR](../../basic/#clear) does) and tries again; a loaded program stays loaded, but any values it left behind (or that were set at the prompt) are gone.  That doesn't happen while a BAT or BAS file is running, since it needs its variables.  A program that can't be loaded for any other reason (eg, a file that isn't a program BASIC-DOS can run) is reported as `Unable to load` and its name.

{% include footer.html prev="CLAUDE:../claude/" next="COMP:../comp/" %}
