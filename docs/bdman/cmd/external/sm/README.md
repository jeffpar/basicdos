---
layout: sheet
title: SM
permalink: /docs/bdman/cmd/external/sm/
---

{% include header.html %}

> SM [*program*]

Runs the session manager, which works like the Program Selector of OS/2 1.0: it shows the programs you can start and the ones that are running, and gives the one you choose the entire screen.  The others keep running.

It has two lists:

- **Available Programs** has every BASIC program in the directories of [PATH$](../../basic/func/#path), and `COMMAND`, which starts a BASIC-DOS prompt, each with its size (in bytes) and date
- **Loaded Programs** has the program in every other [session](../../../intro/#sessions), and its state: `[Running]`, `[Waiting]` if it can't run until something happens (eg, a key is pressed, or enough time passes), or `[Blocked]` if it can't run until another program is done with the screen (see below)

BASIC programs are green in both lists, on a color monitor or terminal.

The last row shows how much memory the system has, and how much of it is free (the same amounts as [MEM](../../system/#mem)'s `total` and `free`).  When the cursor is on a loaded program, it also shows the number of the program's console (eg, `@2`, the name that output to it uses), the monitor (eg, `VGA`) or terminal (eg, `COM1`) that the console is on, and how much memory its session is using.  Like [START](../../system/#start)'s list, that includes any COMMAND.COM that's running it, but the code that every COMMAND.COM shares counts only in the first of them.  These numbers are updated twice a second.

These keys work on SM's screen:

- The arrow keys move the cursor, and **Tab** goes to the other list
- **Page Up**, **Page Down**, **Home**, and **End** move through a list
- Typing a program's name, or the start of it, finds the program (eg, `COMMA` finds COMMAND); a delay of more than half a second between two characters starts a new search with the second one, so typing the same letter again after a pause finds the next program that starts with it
- **Enter** starts the program (in a new session) or switches to the one that's running
- **F1** displays help, which includes the keys below
- **Esc** exits, and the programs that SM started keep running

And these work in every session, while SM is running:

- **Ctrl-Esc** returns to SM's screen (**Ctrl-]** on a serial terminal, where **Ctrl-Esc** is the same as **Esc**)
- **Shift-Tab** switches to the next console, and SM's is one of them (**Ctrl-\\** on a serial terminal, or the key that a [HOTKEY=](../../../cfg/#hotkey) line sets)

Only one program at a time can be in a graphics mode, even if its screen isn't displayed.  When another one tries to change to a graphics mode, SM's screen returns, and that program is `[Blocked]` until the first one ends or returns to a text mode; then it's `[Waiting]`, and it continues when you switch to it.  You can switch to a blocked program, too (eg, to press **Ctrl-C** to stop it).

When a program ends, press any key to close its session and return to SM; a BASIC-DOS prompt's session ends when you type `EXIT`.

If *program* is one of the programs in the list (eg, `SM DONKEY`), SM starts it right away.  Any switch, or a second argument, is a [usage error](../../#usage-errors).

To start BASIC-DOS with the session manager, make it a [SHELL](../../../cfg/#shell) in BDSYS, as the [Session Manager demo](/machines/demos/bd/sm/) does (**Esc** doesn't exit then, since that would close its session):

	SHELL=A:\BD\BIN\SM.EXE

### Notes

- SM needs a console with at least 80 columns and 20 rows, on any video adapter or an ANSI or VT100 terminal.
- Each program needs a session, so [SESSIONS=](../../../cfg/#sessions) in BDSYS limits how many can run at once (eg, 2 besides SM's own if you choose `Video console` from the release diskettes' startup menu, which sets it to 3).  On a machine with 64K, SM runs, but there's no memory left for another session.
- On the [release diskettes](/disks/release/), SM and the BASIC programs are on Disk 2, so to list them with Disk 1 in drive A: and Disk 2 in drive B:, add their directories to PATH$ before running SM (eg, `PATH$ = PATH$ + ";B:\BD\BIN;B:\BD\DEMOS;B:\BD\SAMPLES"`, and then `SM`).
- SM can't switch to a session on another screen (eg, a terminal's, if SM is on the video display).
- On Windows, **Ctrl-Esc** opens the Start menu, so a machine on a web page never sees it; use **Shift-Tab** there.
- On an EGA, or any machine in real mode, neither key can leave a program that's in one of the graphics modes that need an EGA or VGA (eg, SCREEN 18) until it returns to a text mode.

Source: [sm.c](https://github.com/jeffpar/basicdos/blob/main/src/os/sm/sm.c) and [smlib.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/sm/smlib.asm)

{% include footer.html prev="SLEEP:../sleep/" next="SORT:../sort/" %}
