---
layout: sheet
title: BASIC-DOS Commands
permalink: /docs/bdman/cmd/
---

{% include header.html %}

BASIC-DOS has a single command shell for both DOS commands (eg, DIR) and BASIC statements (eg, PRINT), so any command can be typed at the prompt or used in a BASIC program.  Commands are organized as follows:

- [BASIC Commands](basic/): statements for variables, control flow, error handling, and memory
- [BASIC Functions](basic/func/): numeric, string, and system functions, and predefined constants
- [Device Commands](device/): clock, keyboard, screen, graphics, and sound
- [Disk Commands](disk/): copying, deleting, listing, loading, and displaying files
- [External Commands](external/): COM, EXE, BAT, and BAS programs (including [HELP](external/help/))
- [System Commands](system/): memory, program management, and system control

In the descriptions that follow, *italics* indicate values that you supply, brackets (`[` `]`) indicate optional items, a vertical bar (`|`) separates alternatives, and `...` means that the item before it can be repeated.  A statement with more than one form shows each form on a line of its own.  A file number is written #*n*: in OPEN, CLOSE, FIELD, GET, PUT, IOCTL, and INPUT$, the # is optional, and as in Microsoft BASIC, the space before a # is optional, too (eg, `PRINT#1,X`).

As in MS-DOS, a DOS command typed as one word with a path (eg, `CD\`, `CD\BD`, or `DIR\BD`) doesn't need a space before the path.  Unlike MS-DOS, however, a command followed by a path that begins with `.` (eg, `CD..`) still needs a space (eg, `CD ..`).

To see how to use any command, type [HELP](external/help/) followed by its name.

### Usage Errors

A command given a switch it doesn't accept (eg, `DIR /Z` or `CD ../..`), or arguments that aren't valid, displays its usage: its HELP entry, starting with a `Usage:` line (eg, `Usage: DIR [filespec] [/A] [/S] [/W]`), as `HELP DIR` does, and ERRORLEVEL is set to 1.  The usage is displayed once the command's own redirections are undone, so `DIR /Z > LIST.TXT` displays it on the screen, but in a pipeline, it goes through the pipe, so `DIR /Z | MORE` displays it one screen at a time.  An external command does the same by ending with exit code 80 (eg, a BAS file's `END 80`), which COMMAND.COM turns into its usage and ERRORLEVEL 1.  The BASIC utilities (eg, FETCH and FORMAT) first display what's wrong (eg, `Invalid switch: /X` or `Missing drive`), on STDERR, so it's on the screen even if the command is in a pipeline or a BAT file whose output is redirected.  Their other error messages (eg, `Unable to find X`) go to STDERR, too.

A usage error on a low memory system, which can't run HELP, displays `Syntax error` instead, as does a syntax error in the line itself (eg, `DIR >`, or an internal command after a pipe, like `VER | DIR`).  A command after the first in a pipeline (eg, `DIR | SORT /Z`) runs in a session of its own, so it displays `Usage error` itself.

### Exit Codes

A command that succeeds sets [ERRORLEVEL](basic/func/#errorlevel) to 0, and an internal command that fails sets it to 1.  The BAS utilities (eg, CHKDSK and FORMAT) set it to the number of the runtime error that stopped them (see [ON ERROR](basic/#on-error)), or to 1 for any other failure, so `IF ERRORLEVEL THEN` checks for any failure, and `IF ERRORLEVEL = 71 THEN` checks for a drive that wasn't ready.  The errors they report most often are:

| ERRORLEVEL | Runtime error | Message |
|------------|---------------|---------|
| 53 | File not found | `Unable to find X.TXT` |
| 61 | Disk full (eg, redirected output) | `Disk full` |
| 70 | Permission denied (eg, a write-protected diskette) | `Write protect error` |
| 71 | Disk not ready | `Drive not ready` |
| 72 | Disk media error | (varies; eg, `Unrecoverable read or format error`) |
| 77 | Invalid drive | `Invalid drive` |

The filters (eg, FIND and SORT) set ERRORLEVEL to 2 if a file couldn't be opened (see each one's page), and FIND sets it to 1 if no lines matched.  A command whose arguments aren't valid ends with exit code 80 instead, which displays its usage and sets ERRORLEVEL to 1 (see [Usage Errors](#usage-errors)).

### Commands A-Z

| Command | Category | Command | Category |
|---------|----------|---------|----------|
| [AUTO](system/#auto) | System | [LOCATE](device/screen/#locate) | Screen |
| [BEEP](device/sound/#beep) | Sound | [LPRINT](device/screen/#lprint) | Screen |
| [CD](disk/#cd) | Disk | [MD](disk/#md) | Disk |
| [CHAIN](basic/#chain) | BASIC | [MEM](system/#mem) | System |
| [CIRCLE](device/graphics/#circle) | Graphics | [MERGE](disk/#merge) | Disk |
| [CLEAR](basic/#clear) | BASIC | [MOUSE](device/mouse/#mouse) | Mouse |
| [CLS](device/screen/#cls) | Screen | [NEW](system/#new) | System |
| [COLOR](device/screen/#color) | Screen | [NEXT](basic/#for) | BASIC |
| [COMMON](basic/#common) | BASIC | [ON](basic/#on) | BASIC |
| [COPY](disk/#copy) | Disk | [OPTION BASE](basic/#option-base) | BASIC |
| [DATA](basic/#data) | BASIC | [OUT](basic/#out) | BASIC |
| [DATE](device/clock/#date) | Clock | [PAINT](device/graphics/#paint) | Graphics |
| [DEF](basic/def/) | BASIC | [PLAY](device/sound/#play) | Sound |
| [DEF SEG](basic/#def-seg) | BASIC | [POKE](basic/#poke) | BASIC |
| [DEFDBL](basic/#defdbl) | BASIC | [PRESET](device/graphics/#preset) | Graphics |
| [DEFINT](basic/#defint) | BASIC | [PRINT](device/screen/#print) | Screen |
| [DEFSTR](basic/#defstr) | BASIC | [PSET](device/graphics/#pset) | Graphics |
| [DEL](disk/#del) | Disk | [PUT](device/graphics/#put) | Graphics |
| [DELETE](system/#delete) | System | [RD](disk/#rd) | Disk |
| [DIM](basic/#dim) | BASIC | [READ](basic/#read) | BASIC |
| [DIR](disk/#dir) | Disk | [REM](basic/#rem) | BASIC |
| [DRAW](device/graphics/#draw) | Graphics | [REN](disk/#ren) | Disk |
| [ECHO](device/screen/#echo) | Screen | [RESTORE](basic/#restore) | BASIC |
| [EDIT](system/#edit) | System | [RESUME](basic/#resume) | BASIC |
| [END](basic/#end) | BASIC | [RETURN](basic/return/) | BASIC |
| [ERASE](basic/#erase) | BASIC | [RUN](system/#run) | System |
| [ERROR](basic/#error) | BASIC | [SAVE](disk/#save) | Disk |
| [EXIT](system/#exit) | System | [SCREEN](device/screen/#screen) | Screen |
| [FOR](basic/#for) | BASIC | [SOUND](device/sound/#sound) | Sound |
| [GET](device/graphics/#get) | Graphics | [START](system/#start) | System |
| [GOSUB](basic/#gosub) | BASIC | [STOP](basic/#end) | BASIC |
| [GOTO](basic/goto/) | BASIC | [TIME](device/clock/#time) | Clock |
| [IF](basic/if/) | BASIC | [TIMER](device/clock/#timer) | Clock |
| [IOCTL](basic/#ioctl) | BASIC | [TYPE](disk/#type) | Disk |
| [KEY](device/keyboard/#key) | Keyboard | [VER](system/#ver) | System |
| [KILL](system/#kill) | System | [VIEW](device/graphics/#view) | Graphics |
| [LET](basic/let/) | BASIC | [WEND](basic/#while) | BASIC |
| [LINE](device/graphics/#line) | Graphics | [WHILE](basic/#while) | BASIC |
| [LIST](system/#list) | System | [WIDTH](device/screen/#width) | Screen |
| [LLIST](system/#llist) | System | [WINDOW](device/graphics/#window) | Graphics |
| [LOAD](disk/#load) | Disk | | |
See [BASIC Functions](basic/func/) for the list of functions and predefined constants.

### Not Yet Supported

The following commands, statements, and functions from PC DOS and IBM PC BASIC aren't supported yet:

- PC DOS commands: DISKCOMP and PRINT (background printing); the other PC DOS 1.00 utilities (eg, CHKDSK, DISKCOPY, FORMAT, and SYS) are BASIC programs in the BD\\BAS directory (see [External Commands](external/))
- BASIC statements: CALL, CHAIN's DELETE option, CONT, DEF USR, PCOPY, RUN's R option, TRON, TROFF, WAIT, WIDTH LPRINT, and ON COM, ON PEN, ON PLAY, and ON STRIG event trapping
- BASIC functions: STICK, STRIG, USR, VARPTR, and VARPTR$

Some features of PC DOS and IBM PC BASIC aren't planned at all, such as PAUSE and the rest of PC DOS's batch file syntax (BAT files are BASIC programs; see [Batch Files](../lang/#batch-files)), CTTY (see [CON=](../cfg/#con)), and most of PRINT USING (only its numeric `#` fields are supported; see [How to replace PRINT USING](device/screen/#how-to-replace-print-using)).

{% include footer.html prev="Contents:../" next="BASIC Commands:basic/" %}
