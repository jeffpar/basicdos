## BASIC-DOS Session Manager

This directory contains `SM.EXE`, a text-mode session manager that works like OS/2 1.0's Program Selector.  Its screen has two lists:

- **Available Programs**: the programs that can be started, which are COMMAND.COM (`COMMAND`) and the BAS files in PATH's directories, in alphabetical order, each with its file's size and date.  In both lists, a program's color depends on its type (green for a BAS file).
- **Loaded Programs**: the sessions that have programs, with each one's program and state (`[Running]`, `[Waiting]`, or `[Blocked]`).  The last row shows the console, memory, and monitor or terminal of the one that the cursor is on, to the right of the system's total and free memory, which are at the left and right sides of the first list (or a message, until the next key).  SM's own isn't listed, and neither is one that shares another's console (eg, a pipeline's).

Enter starts the program, or switches to the session, that the cursor is on, and that session's console then has the entire screen and the keyboard.  The arrow keys move the cursor (from the end of one list to the other), Tab goes to the other list, Page Up, Page Down, Home, and End move through a list, typing a program's name (or the start of it) finds it, and F1 displays help.  Characters typed no more than half a second apart are one search, and a longer delay begins a new one, whose first character finds the next program that starts with it (see `find`).  Esc exits, unless SM is the SHELL of a session that BDSYS started (eg, `SHELL=A:\BD\BIN\SM.EXE`, as on the demo diskette), since its exit would close that session (PSP_SHELL; COMMAND ignores EXIT for the same reason).

These keys work in every session, and none of them stops the program that's running there:

| Key | On a video console | On a terminal |
| --- | ------------------ | ------------- |
| Return to SM's screen | Ctrl-Esc | Ctrl-] |
| Switch to the next console (SM's is one of them) | Shift-Tab, or the HOTKEY | Ctrl-\, or the HOTKEY |

A terminal has keys of its own because it sends the same code for Ctrl-Esc as for Esc, and for Shift-Tab as for Tab.  Ctrl-Esc and Ctrl-] return to SM only while it's running; otherwise, a program gets them, as Esc and Ctrl-].  Some hosts keep Ctrl-Esc for themselves (eg, it opens the Start menu on Windows), so PCjs machines never see it there, but Shift-Tab always gets back to SM.

### Implementation

SM is a Microsoft C program ([sm.c](sm.c)), with its system calls in [smlib.asm](smlib.asm).  It draws with DOS writes and the console's IOCTLs only, so it runs on any console with at least 80 columns and 20 rows: on an 8088 or later, in real mode or protected mode, on any video adapter, and on a VT100 or ANSI terminal.  Each of those calls takes a few milliseconds on a 4.77Mhz 8088, and so does writing a row of blanks, so it doesn't draw what a cleared screen already has.  It's an NE program with the NE loader stub, which STUB.EXE adds after linking (see [Running EXE Programs in Real Mode](../../../docs/bdtech/ext/)).  On a terminal, it doesn't use the PC's arrows and bullets, which a VT100 doesn't have, and it also accepts the control keys that DOS does in place of the arrow keys (Ctrl-E, Ctrl-X, Ctrl-S, and Ctrl-D).

SM switches to a session by opening its console by number (eg, `@2`) and sending it IOCTL_SETKEYS with CL = SETKEYS_SWITCH (see `../inc/dev.inc`), which also makes Ctrl-Esc (or Ctrl-]) return to the console of the session that asked, until its program ends.  SM sends that to its own console when it starts, so those keys work from then on.  A session on another screen (eg, a terminal's, when SM is on the video display) is listed, but SM can't switch to it, and says so.

A program starts in a new session, as START would, on a console of its own (`CON:80,25,0,2,1`), which takes the screen, and gives it back to SM when it closes.  COMMAND.COM runs a BAS file with `/W`, so when it ends, COMMAND.COM displays `Press any key to close this session`, and then the session ends; if the program is COMMAND.COM itself, its session lasts until EXIT.  That COMMAND.COM is the system drive's, as in START: COMSPEC names it, too, but only COMMAND sets that, so SM doesn't have it as a SHELL.  It gets SM's PATH as its PATH$.  A program named on SM's command line (eg, `SM DONKEY.BAS`; one of those in the list, by its filename) starts the same way as soon as SM does; if PATH doesn't have it, the last row says `Unable to find` it.

Only one console on an adapter can be in a graphics mode, since the buffer that holds its screen while it's hidden (or the other consoles' screens, while it isn't) is the only one.  A second program's mode change waits until the first one's console returns to its text mode or closes, and if the second one's console is displayed, VKD switches to SM first (see `wait_mode` in ../dev/vkdfocus.asm), which shows that session as `[Blocked]`.  When that wait ends, the program waits for the screen, so it's `[Waiting]` until it's selected.

SM checks DOS's sessions (DOS_UTL_QRYSCB) twice a second, so the list includes sessions that it didn't start (eg, with START), and their states and the memory sizes are recent.  Free memory is the sum of DOS's free blocks (DOS_UTL_QRYMEM), like MEM's.  To describe a session's console, it opens the console by number, and asks DOS for the device's name (a FILEINFO, which has the COM port of a terminal) and IOCTL_GETMODE for the video adapter.  A program that's in a graphics mode of an EGA or VGA in real mode can't be left with either key until it returns to a text mode (see [Built-in Drivers](../../../docs/bdtech/dev/#built-in-drivers)).
