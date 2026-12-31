---
layout: sheet
title: Using BASIC-DOS
permalink: /docs/bdman/intro/
---

{% include header.html %}

### Starting BASIC-DOS

Insert a BASIC-DOS diskette in drive A: of an IBM PC and turn the machine on.  BASIC-DOS first displays:

	BASIC-DOS 2.00
	Diskette loading...

(A hard disk displays `Hard disk loading...` instead.)  Press any key (or wait 2 seconds) to start BASIC-DOS.  If you booted a diskette on a machine with a hard disk, pressing **Esc** boots from the hard disk instead.  Pressing `-` also makes `-` the switch character (see [SWITCHAR=](../cfg/#switchar)), and on an 80286 or later, pressing `P` selects protected mode and pressing `R` selects real mode (see [CPU=](../cfg/#cpu)).  Pressing `V` makes the drivers that BDSYS loads display what they find, as if each had /V (see [DEVICE=](../cfg/#device)), and pressing `?` does that and also steps through BDSYS, displaying each line followed by `? ` (press `N` to skip the line, or any other key to keep it).  On a PC or PC XT running in PCjs, which supplies the host's date and time, pressing a letter (eg, `P` or `R`) makes BASIC-DOS prompt for them instead (see [COMMAND](../cmd/external/command/#startup-commands)).  To remove the message from a disk, see [SYS /N](../cmd/external/sys/).  The following messages should then appear on your screen:

	BASIC-DOS 2.00
	Copyright (c) PCJS.ORG 1981-2026

	BASIC-DOS Command Shell

	<A:\>

Use `MEM` to see memory usage.  If the FPU driver isn't loaded, numeric variables default to integers (see [SKIP=](../cfg/#skip)).

The `<A:\>` is the BASIC-DOS prompt.  The prompt displays the default drive and its current directory (`\` is the root directory; see [CD](../cmd/disk/#cd)), and indicates that BASIC-DOS is ready to accept [commands](../cmd/) from the keyboard.  Its brackets show the processor's mode: `<` and `>` in real mode, `[` and `]` in protected mode (see [CPU=](../cfg/#cpu)), and `(` and `)` in a [V86](../cmd/external/v86/) machine.  [PROMPT$](../cmd/basic/func/#prompt) can change the prompt (eg, `PROMPT$ = "%H:%02N %l%d%s%g"` adds the time).  If a command leaves the cursor in the middle of a line (eg, `PRINT "X";`, or [TYPE](../cmd/disk/#type) of a file that doesn't end with a new line), the prompt starts on the next line.

Unlike PC DOS, BASIC-DOS doesn't automatically run an AUTOEXEC.BAT file.  Instead, each session's startup command (if any) is specified on a [SHELL=](../cfg/#shell) line in BDSYS.

### Typing Commands

The BASIC-DOS prompt accepts commands up to 254 characters long.  Any characters typed beyond that limit are ignored.  Press the **Enter** key to submit all characters currently displayed as the next command.

Other special keys include:

- **Backspace** deletes the previous character (also: **Ctrl-Backspace**, and on a serial terminal, the key that sends DELETE, 7Fh)
- **Esc** erases the entire line
- **Up Arrow** displays the previous command (also: **Ctrl-E**)
- **Down Arrow** displays the next command (also: **Ctrl-X**)
- **Left Arrow** moves the cursor left one character (also: **Ctrl-S**)
- **Right Arrow** moves the cursor right one character (also: **Ctrl-D**)
- **Home** moves the cursor to the beginning of the line (also: **Ctrl-W**)
- **End** moves the cursor to the end of the line (also: **Ctrl-R**)
- **Ctrl-Left Arrow** moves the cursor left one word (also: **Ctrl-A**)
- **Ctrl-Right Arrow** moves the cursor right one word (also: **Ctrl-F**)
- **Del** deletes the current character (also: **Ctrl-G**)
- **Ins** toggles the current Insert/Overwrite mode (also: **Ctrl-V**)
- **Ctrl-End** deletes all characters to the end of the line (also: **Ctrl-K**)

Each session keeps a history of the latest commands typed at its prompt, as many as fit in 1K, starting with its startup command, if any (eg, the command after COMMAND.COM on a SHELL= line in BDSYS).  **Up Arrow** and **Down Arrow** step through older and newer commands, and **Down Arrow** past the newest returns to what you were typing.  If you typed some characters first, they display only the commands that begin with those characters, in either case (eg, type `DIR` and press **Up Arrow** for the latest DIR command), and when there's no older command to display, **Up Arrow** leaves the line as is.  Commands that are empty or the same as the latest one aren't added, and [HISTORY$](../cmd/basic/func/#history) returns any command in the history.  Lines in BAT and BAS files aren't added, and on low memory systems (see [Low Memory](../lang/#low-memory)), there's no history, so **Up Arrow** displays only the last line typed.

**Tab** at the prompt completes the filename that ends at the cursor: the first file or directory in that directory whose name begins with the characters typed (eg, `TYPE READ` and **Tab** for `TYPE README.TXT`, or `CD SR` for `CD SRC\`).  A directory's name ends with `\`.  Names are displayed in uppercase, except that with BDOS32.SYS, a file with a [long name](../cmd/disk/) is completed with that name, in its own case, and in quotes if it contains a space or one of `+ , ; =` (eg, `TYPE ME` for `TYPE "Meeting notes.txt"`); a directory's name gets only the opening quote, so that you can continue the path, and a program's name that would need quotes is completed with its short name, since a quoted name can't be run as a command.  A short name such as `MEETIN~1.TXT` isn't completed if the file has a long name.  Pressing **Tab** again right away replaces the name with the next match, and after the last match, with the characters typed.  To complete a name inside a directory instead, type the start of the name, or another `\` (eg, `CD SRC\\` and **Tab** for the first name in SRC, without the extra `\`).  The filename can include a drive and directory (eg, `A:\TOOLS\MA`), and it begins after a space, a quote, or one of `+ , ; < = > |`.  If the cursor follows a space (or nothing), **Tab** inserts a tab, and if there's no match, it does nothing (the line stays displayed while the disk is searched, and it's redrawn only if it changes).  Low memory systems don't complete filenames, and neither does INPUT or EDIT.

Other special key sequences that can be typed at any time include:

- **Ctrl-C** aborts the current operation, the next time the program uses DOS (eg, for input or output)
- **Ctrl-Break** is the same as **Ctrl-Alt-Del**, which stops even a program that doesn't use DOS (eg, an endless loop), unless a program has hooked INT 1Bh (eg, Microsoft BASIC, which stops its own program or LIST and returns to its prompt), as on PC DOS; that program then gets every **Ctrl-Break**, in any session, until it ends; on a serial terminal, its **BREAK** key always works like **Ctrl-Alt-Del**
- **Ctrl-S** pauses output (press any other key to continue), and so does **Ctrl-Num Lock**, which pauses only the console with focus (on PC DOS, the ROM BIOS stops the entire machine until the next key)
- **Shift-Tab** switches to the next [console](#sessions) (**Ctrl-\\** on a serial terminal, or the key that a [HOTKEY=](../cfg/#hotkey) line sets)
- **Ctrl-Esc** returns to the [session manager](#session-manager), if it's running (**Ctrl-]** on a serial terminal); otherwise, it's the same as **Esc**
- **Ctrl-Alt-Del** terminates the program running in the current session (it does *not* restart the machine; use [EXIT /R](../cmd/system/#exit) for that, or [KILL](../cmd/system/#kill) to end another session), unless the system halted before any session started, when it does restart the machine

You can also type [HELP KEYS](../cmd/external/help/) to display a brief summary of special keys.

A command line can contain more than one command, separated by colons (eg, `CLS:DIR`).  BASIC-DOS commands and BASIC statements can be freely mixed, so the following is a valid command line:

	FOR I = 1 TO 3:PRINT I;:NEXT

A DOS command (eg, DIR, TYPE, or the name of a program) ends at any colon outside quotes (eg, `DIR *.BAS:PRINT "done"`), except a colon that ends a word of letters and digits, such as a drive letter (eg, `DIR A:`) or a [device name](../cmd/disk/#device-names) (eg, `COPY CON: TEST.TXT` or `DIR > NUL:`), or that follows a switch's letters (eg, `FORMAT A: /F:720`), or separates two digits (eg, `TIME 12:30`).  After a redirection symbol, the colon stays with the name only if a space or the end of the line follows it (eg, `DIR>PRN:` prints, while `DIR >X:PRINT 1` writes X and then prints 1).  So a colon that separates commands needs a space before it when the word before it has only letters and digits (eg, `DIR X : PRINT 1`, but `DIR *.BAS:PRINT 1`).

As in IBM PC BASIC, [LET](../cmd/basic/let/) is optional for assignments, even at the prompt (eg, `A = 1`).

### Playing BROGUE

BROGUE is on hard disks (eg, the 20Mb disk of the PC XT, PC AT, and DeskPro 386 demos) and release Disk 2, which the demo pages that boot a diskette load in drive B:.  On a PC display or VT100 console with 36 or more columns and 20 or more rows (the map scrolls to keep you in view on one with fewer than 80 columns or 25 rows), run `CD \BD\DEMOS` followed by `BROGUE` (with release Disk 2, type `B:` first). Each level is a few rooms joined by hallways, which are drawn as two walls with nothing between them; a room or hallway appears the first time you enter it. You (`u`) start on the stairs up (`<`) in the first room, and the stairs down (`>`) are in the last. Walk onto `>` to descend.

Move with the arrow keys (on a VT100 too), and to move diagonally, press `M` followed by two arrow keys (eg, Up and Left, in either order, to move up and to the left). The rooms are full of stones (`O`): push one by walking into it, and it rolls until something stops it. Bricks (shaded squares, or a checkerboard on a VT100) never move. Press `.` to wait a turn, or `?` to see the keys and symbols.

Monsters wake up when you enter their room or hallway, and then chase you, a cell for every turn you take: a rat (`R`), a goblin (`G`), a troll (`T`, which is strong but moves only every other turn), and an imp (`I`), which throws fireballs (`*`) whenever it's in line with you. Walk into a monster to fight it, or press `F` and then an arrow key (or `M` and two arrow keys) to shoot an arrow at it. A stone that rolls into a monster crushes it, and monsters can't push stones, so stones also make good walls: they stop monsters, fireballs, and arrows alike. The bottom row shows your strength (`Str`), which a hit takes away; when it runs out, you die, and `R` tries the level again, while `N` starts over at level 1. Walk onto food (`%`) to get back some strength, onto armor (`]`) to become `U` and take half as much from each blow until the armor wears out, or onto a bow (`)`) to get arrows. A dark room or hallway shows only its walls and what's next to you, and they become more common the deeper you go.

The top row shows what's happening, with the level at the right, and the right end of the bottom row has a hint about the keys (eg, `Press ? for help`, or `?: Help` on a narrow console). Press `R` to start the level over (the same map, with what you had when you arrived), `N` for a new map at the same level, or `Q` to quit. When BROGUE ends, it prints the deepest level you reached, the monsters you killed, and how many times you died, and leaves the last map's seed and level in `SEED$`, so `BROGUE SEED$` plays that map again (type `SEED$` to see them, to play it again later; eg, `BROGUE 36AF971E 4`).

To play with others, run `BROGUE /M` in two or more sessions (eg, consoles that [START](../cmd/system/#start) opens). The first one makes the map, and each one that starts later plays the same map as it is then (with the stones where they are), starting on a random cell of the first room; a player who takes the stairs (or presses `R`) on a map that another player is already on gets that map as it is, too. Your player is always `u`, and the other players are shown by their session numbers (`1`-`9`, then `A`-`W`), wherever they are on the same map; a player who presses `N` (or quits) disappears from the others' maps. Players who take the stairs down meet again on the next map, since the stairs choose the next map from the current one. A stone that one player pushes rolls on every player's map, and if it rolls into another player, that player is squashed. Maps played together have dark rooms, but no monsters or items.

To play with others on other machines, run `BROGUE /M:BASICDOS.COM` on each of them (eg, on the two machines of the [Shared Network Drive](/machines/demos/bd/net/shared/at/) demo, with `B:\BD\DEMOS\BROGUE /M:BASICDOS.COM`). The players meet through the network gateway's pipe server (see [FETCH](../cmd/external/fetch/#the-network)) instead of a pipe, and the game is the same, except that each player is shown by the first number that no other player had when it started.

### Playing DALEKS

DALEKS, like BROGUE, is on hard disks and release Disk 2.  On any PC display or VT100 console (it needs 20 or more columns and 12 or more rows, and the room fits whatever size the console has), run `CD \BD\DEMOS` followed by `DALEKS` (with release Disk 2, type `B:` first). Each level is one large room, with a door on one side, where you (`u`) come in, and a door on the opposite side, which is the way out. Every time you move, each Dalek (`D`) moves one cell toward you, and if one reaches you, you're exterminated. Daleks that move into the same cell, or onto a heap of scrap (`#`), become scrap themselves. Reach the way out to go on to the next level, which has more Daleks.

Move with the same keys as BROGUE (the arrow keys, or `M` and two arrow keys for a diagonal); `.` waits a turn, `T` teleports you to a random place in the room (which may be next to a Dalek), and `Z` uses a sonic screwdriver, which destroys every Dalek next to you. You get one screwdriver at each level, and keep the ones you don't use. The top row shows the level, and the bottom row shows the keys and how many screwdrivers you have. Press `R` to start the level over (the same room), or `Q` to quit; after you're exterminated, `N` starts a new game at level 1.

### Playing ATAXX

ATAXX, like BROGUE, is on hard disks and release Disk 2.  On any PC display or VT100 console with 40 or more columns (or any console of 30 or more columns and 23 or more rows, such as a 40-column console with a border, where the score is on the board's top border), run `CD \BD\DEMOS` followed by `ATAXX` (with release Disk 2, type `B:` first). The board has 7 rows of 7 cells, centered on the screen, with the score above it and messages below it. You (solid pieces) and the computer (hollow pieces, drawn with double lines on a PC) start with two pieces each, in opposite corners, and take turns moving. A move is to an empty cell: a cell next to one of your pieces (in any of the 8 directions) grows a new piece there, and a cell 2 away jumps the piece there instead, leaving its old cell empty. Either way, every one of the other player's pieces next to that cell becomes yours. When the player whose turn it is can't move, the game ends, the other player gets every empty cell, and whoever has more pieces wins.

Move the cursor (a highlighted cell) with the same keys as BROGUE (the arrow keys, or `M` and two arrow keys for a diagonal). `Space` (or `Enter`) on an empty cell next to one of your pieces grows a piece there. On one of your pieces, it picks that piece, which blinks, and marks the empty cells it can grow into (with a dot) and jump to (with 4 dots); `Space` on one of those moves it there, and `Space` on the piece again, or `Esc`, puts it back.

The computer looks a number of moves ahead (its level, shown on the top row): press `1`-`4` to change it, or run ATAXX with a level (eg, `ATAXX 3`); it's 2 otherwise. On a 4.77 MHz PC, level 2 takes a few seconds a move, and level 3 can take a minute or more; level 4 is for faster machines. Press `N` for a new game (the players take turns moving first), or `Q` to quit.

### Entering Programs

A line typed at the prompt that begins with a line number (followed by a space, or nothing at all) isn't a command; it's a line of BASIC that's added to the loaded program, replacing any line with the same number.  Lines are kept in line number order, so they can be typed in any order:

	20 PRINT "WORLD"
	10 PRINT "HELLO"
	LIST
	10 PRINT "HELLO"
	20 PRINT "WORLD"
	RUN
	HELLO
	WORLD

Typing a line number by itself deletes that line.  Line numbers range from 1 to 65529.  Since a line number must be followed by a space, programs whose names begin with digits (eg, `4DOS`) can still be run by name.

The [AUTO](../cmd/system/#auto), [DELETE](../cmd/system/#delete), [EDIT](../cmd/system/#edit), and [LIST](../cmd/system/#list) commands also work with program lines, [NEW](../cmd/system/#new) erases the program, and [SAVE](../cmd/disk/#save) saves it to a file.

### Running Programs

To run a program, type its name, optionally followed by any arguments the program accepts.  If you don't specify an extension, BASIC-DOS looks for a file with the extension COM, EXE, BAT, or BAS, in that order.

- **COM** and **EXE** files are binary programs, as in PC DOS
- **BAT** and **BAS** files are BASIC programs (see [BASIC-DOS Programming](../lang/))

For example, if a disk contains both DONKEY.COM and DONKEY.BAS, typing `DONKEY` runs DONKEY.COM, and typing `DONKEY.BAS` runs DONKEY.BAS.

If the program isn't in the current directory, and its name doesn't include a drive or directory, BASIC-DOS searches the directories listed in [PATH$](../cmd/basic/func/#path), in order.  Every bootable BASIC-DOS disk has the same layout:

- The root directory contains BDIO.SYS (BASIC Device I/O), BDOS.SYS (BASIC Disk Operating System), BDOS32.SYS (on release Disk 1, the 1.44M release diskette, and the demo hard disk only, the BASIC Disk Operating System that an 80386 or later loads instead; see [Large Volumes](../cmd/external/format/#large-volumes)) and BDBOOT32.SYS (on the same disks, the boot code for FAT32 volumes), BDSYS, and AUTOEXEC.BAT (if any); the SYS files are read-only hidden system files (so only `DIR /A` lists them), and the root has nothing else of BASIC-DOS's, so another DOS can share the disk (see [SYS](../cmd/external/sys/#dual-booting))
- **BD** contains COMMAND.COM and the external BASIC-DOS utilities, in two directories: **BD\\BIN** has COMMAND.COM (first, a read-only file; see [ATTRIB](../cmd/external/attrib/)) and the assembly language programs (eg, [FIND, MORE, and SORT](../cmd/external/#filters), [VI](../cmd/external/vi/), [DEBUG.COM](../cmd/external/debug/), and [HELP](../cmd/external/help/)) and [SM.EXE](../cmd/external/sm/), and **BD\\BAS** has the utilities written in BASIC (eg, [FORMAT](../cmd/external/format/), [LS](../cmd/external/ls/), and [MODE](../cmd/external/mode/)), and a few other directories have files that aren't commands (eg, **BD\\SYS** has the drivers, which BDSYS or BASIC-DOS loads when they're needed); see [Files Provided with BASIC-DOS](../cmd/external/#files-provided-with-basic-dos) for the complete list)
and its BDSYS sets PATH$ to both BD directories (eg, `C:\BD\BIN;C:\BD\BAS`), so you can type `HELP` or `DIR | SORT` from any directory.  The hard disk also has **BD\\DEMOS**, with demo programs (eg, HELLO.BAT, a colorful greeting, PRIMES.BAS, and DIR.BAS, a DIR written in BASIC, using [DIR$](../cmd/basic/func/#dir)), and **BD\\SAMPLES**, which are in its PATH$ too; on 360K diskettes, they're on release Disk 2 (see below), and so is **BD\\BAS**; the [Demos](/machines/demos/) load Disk 2 in drive B: and add its directories to PATH$ (as `B:\BD\BAS;B:\BD\DEMOS;B:\BD\SAMPLES`), so you can run its programs by name too (eg, `FORMAT` or `PRIMES`).

The [release diskettes](/disks/release/) are two: Disk 1, which boots, has the root files, **BD\\BIN**, and **BD\\SYS**, and Disk 2, which goes in drive B:, has a **BD\\BIN** of its own (with SERVER, SM, and VI, which Disk 1 has no room for), **BD\\BAS** (the utilities written in BASIC), **BD\\FNT** (the fonts, which [MODE](../cmd/external/mode/#fonts) loads), **BD\\DLL** (the libraries, see [LIBPATH](../cfg/#libpath)), **BD\\DEMOS** (with demos that include BROGUE, DALEKS, and ATAXX) and **BD\\SAMPLES** (text copies of the PC DOS 1.00 BASIC samples, eg, DONKEY.BAS).  Disk 1 doesn't depend on Disk 2, so its PATH$ has only its own BD\\BIN; run Disk 2's programs with a path (eg, `B:\BD\BIN\VI`, `B:\BD\BAS\CHKDSK`, `B:\BD\DEMOS\PRIMES`, or `B:\BD\SAMPLES\DONKEY`).  The 1.44M release diskette has the files of both disks, so its PATH$ has BD\\DEMOS and BD\\SAMPLES, too, and its startup menus run some of the demos.

Test programs are on a separate diskette, BASIC-DOS Tests: the regression tests are in its **TESTS\REGRESS** directory (eg, DOSTESTS.COM; REGRESS.BAT in **TESTS** runs them all), other test programs (eg, MICRO.BAS) are in **TESTS\MISC**, and BENCH.BAS is in **TESTS**, with MSBASIC.EXE and SYMDEB.EXE in its **TOOLS** directory, and copies of **BD\\DLL** and **BD\\DEMOS** (without CLOCK and TETRIS), so that it can take the place of release Disk 2 in drive B: (the 20Mb hard disk has all of those, too, plus JIVE.EXE in **BD\\DEMOS**, GFXTESTS.BAS and the PC DOS 1.00 BASIC samples in **BD\\SAMPLES**); load it in drive B: and type (for example) `B:\TOOLS\MSBASIC`, or `B:`, `CD \TESTS`, and `REGRESS`.  Most of the tests can run while other sessions are busy, but HARDERR skips its tests if any other session is running a program (its disk hook would affect them).

The [hard disk demo](/machines/demos/bd/hd/at/) adds three more directories: **TESTS** (the same tests as the BASIC-DOS Tests diskette, plus CDTESTS.BAS), **SRC** (the BASIC-DOS source code), and **TOOLS** (MASM and the other build tools, plus MSBASIC.EXE and SYMDEB.EXE, in **TOOLS\BIN**).  **MASM.EXE**, **MASM5.EXE**, **MAKE.EXE**, **LINK.EXE**, **EXEMOD.EXE**, **MAPSYM.EXE**, and **EXE2BIN.EXE** in **TOOLS\BIN** are protected-mode versions of those programs: they run at ring 3, and in real mode, too.  Except for EXE2BIN, which has no banner, their banners end in **BD** (eg, **4.00BD**).  The other tools in **TOOLS\BIN** remain real-mode programs.

Use `LIST VARS` to inspect the current session's variable values and array dimensions, and `LIST FILES` and `LIST MODULES` to see which files are open and which libraries are loaded, in every session; see [LIST](../cmd/system/#list).

When a BAS program that you ran from the prompt ends, it remains loaded, along with its variables, so you can [LIST](../cmd/system/#list) it, examine its variables (eg, `PRINT A`), or [RUN](../cmd/system/#run) it again.  RUN reuses the program's compiled code (if the whole program was compiled), unless the program or its variables have changed since it was compiled.

If a name matches a BASIC keyword that can't be used by itself (eg, `CIRCLE`, or `RANDOM`, which belongs to OPEN), BASIC-DOS runs the program with that name instead (eg, CIRCLE.BAS or RANDOM.BAT).

At the prompt or in a BAT file, a command that begins with a BASIC keyword but isn't a valid statement (eg, `VIEW README.TXT`) runs the program with that name, if there is one (eg, VIEW.EXE), passing it the rest of the command; otherwise, it's a syntax error.  A keyword typed alone that is a valid statement (eg, `VIEW`) runs a program with that name only if the program is in the current directory (except END, NEXT, RETURN, STOP, SYSTEM, and WEND, which are always statements); otherwise, it's the statement (to run a program elsewhere, include its extension, eg, `VIEW.EXE`).  So older BAT files work as they are (eg, the Simtel CD-ROM's GO.BAT, which runs `view readme.txt` and then `view`; VIEW unzips files by replacing itself with UNZIP, so run it as `MSDOS GO`; see [MSDOS](../cmd/external/msdos/)).  In a BAS file, a keyword is always BASIC (and a command like `VIEW README.TXT` is a syntax error).

A string variable typed alone (eg, `PATH$`) displays its value, as if it were the argument of [PRINT](../cmd/device/screen/#print), if it's an existing variable or a function with no parameters that returns a string (eg, `PATH$`, `PROMPT$`, `CURDIR$`, or `DATE$`).  Any other name ending with `$` is the name of a program to run, so a misspelled name (eg, `PTAH$`) reports `Unable to find PTAH$`, rather than displaying an empty string.  This also works in BAT and BAS files, but not on low memory systems, where the name is always a program name.  At the prompt, the output can be redirected or piped like a command's (eg, `PATH$ > PATH.TXT` or `PATH$ | MORE`), and elsewhere, redirected with `:>` (eg, `PATH$ :> PATH.TXT`); see [Redirection and Pipes](#redirection-and-pipes).

To stop a program, press **Ctrl-C**.  If the program doesn't respond (eg, it's in a loop that doesn't do any input or output), press **Ctrl-Break** or **Ctrl-Alt-Del**.  If the program changed the video mode, the mode that the console had is [restored](../lang/#graphics-and-sound).

### CD-ROM Drives

On a PC AT or later with an ATAPI CD-ROM drive (see the [CD-ROM](/machines/demos/bd/cdrom/at/) demo), BASIC-DOS makes the drive the next drive after any hard disks (eg, D: on a machine with one hard disk, or E: in that demo, whose machine has two).  It reads discs with ISO 9660 or High Sierra (its predecessor) file systems, and their directories and files have DOS names: the version at the end of an ISO 9660 name (eg, `;1`) is dropped, and so is any part of a name that's too long (eg, after the 8th character, or the 3rd of an extension).

A CD-ROM is read-only: you can list, change to, read, and copy its directories and files, and run its programs, but every file is read-only, DIR shows no free space, and commands that would change the disc (eg, DEL, REN, MD, RD, ATTRIB, or COPY to it) fail.  If the drive has no disc, BASIC-DOS reports that the drive isn't ready.  DIR's totals count every file as a multiple of 32K, the disc's "cluster" size.  To leave the drive out, use `SKIP=CDC` (which leaves out CDD, too) (see [SKIP=](../cfg/#skip)).

### Redirection and Pipes

The output of a command can be sent to a file instead of the screen:

- `DIR > FILES.TXT` creates (or truncates) FILES.TXT and writes the output to it
- `DIR >> FILES.TXT` appends the output to FILES.TXT

If the file can't hold all the output, the command reports `Insufficient disk space` (or for any other failure, `Unable to write file`) when it ends, and ERRORLEVEL is set to 1; the file keeps whatever was written.  A BAS program ends sooner: the first PRINT, PRINTF, or WRITE that doesn't fit is a "Disk full" error (61), which [ON ERROR](../cmd/basic/#on-error) can trap.  The same goes for a statement redirected with `:>` (see below); if a command redirected with `:>` can't write its output, the program simply ends.

As with other file names, a redirection file name can be quoted or a string variable (eg, `DIR > F$`; see [Command Arguments](../lang/#command-arguments)).

Since `>` is also BASIC's "greater than" operator, BASIC statements use `:>` (or `:>>`) at the end of a line instead, which redirects the output of every statement on the line (eg, `PRINT "hello world" :> TEST` or `FOR I=1 TO 3:PRINT I:NEXT :>> TEST`).  `:>` works with any command, at the prompt and in BAT and BAS files, and its file name can be a string variable (eg, `PRINT X :> F$`), but it must come last on the line; for DOS commands, put a space before it (eg, `DIR :> FILES.TXT`), since `A:>FILE` still means drive A:.

A redirection file name can also be `@` and a session number (a number that [START](../cmd/system/#start) lists), for that session's console, which is how one session displays a message on another (eg, `TYPE NOTE.TXT > @2`); on a machine with 64K of memory, which has only one console, it's an ordinary file name.  Since an `@` can't begin any part of a BASIC expression, a `>` followed by `@` is always a redirection, so BASIC statements don't need the colon there (eg, `PRINT "Lunch is ready" > @2`, the same as `:> @2`); see [Sessions](#sessions).

The output of one command can also be sent to the input of another command, using a pipe (`|`):

	DIR | TR a-z A-Z

Each command after the first runs in its own background session, so all commands in a pipeline run at the same time.  The first command can also be a BAT or BAS file (eg, `LS | SORT`), which, like a built-in command, runs once the other commands have started.  However, a BAT or BAS file can't come after a `|`, since it would have to run in the same session as the first command (eg, `DIR | TEST.BAS` reports `Unable to open TEST.BAS`, and nothing runs).  A built-in command can't come after a `|` either, since it doesn't read its input (eg, `VER | DIR` reports `Syntax error`, and nothing runs).  On a machine with 64K of memory, there's only one session for pipelines, so a line can have only one `|`, and the command after it must fit in the memory that's left (eg, MORE, SORT, TR, UNIQ, and WC do, but FIND and SED don't; see [Memory Usage](../cmd/external/command/#memory-usage)).  The output of a pipeline can also be redirected (eg, `DIR | SORT > TEST`).  BASIC-DOS includes several filters for use with pipes: FIND, MORE, SORT, TEE, TR, and WC (see [Filters](../cmd/external/#filters)).

At the prompt, a line of BASIC statements can end with a pipe, too, which sends the output of every statement on the line to the commands after the `|` (eg, `FOR I=1 TO 100:PRINT 3.14^I:NEXT | MORE`).  The pipe must come after the line's last statement (a `|` inside quotes doesn't count), and the statements run once the other commands have started.  This isn't available in BAT and BAS files, or on low memory systems.

The input of a command can also come from a file instead of the keyboard (eg, `SORT < NAMES.TXT`).  Input redirection applies to the first command on the line, so `<` must come after all of that command's arguments and before any `|` or `>` (eg, `SORT /R < NAMES.TXT > SORTED.TXT` or `SORT < NAMES.TXT | MORE`).  The input filename must be followed by the end of the line, a pipe, or output redirection.

### Programs, Sessions, and Consoles {#sessions}

BASIC-DOS can run several programs at once, using *sessions* and *consoles*:

- A *program* is what you run (eg, COMMAND.COM, or MORE).
- A *session* is where programs run.  Sessions all run at the same time, but within a session, only one program runs at a time: when one program runs another (eg, when you type a program's name at COMMAND.COM's prompt), it waits in the same session until the other one ends.
- A *console* is what you see and type at: a screen (or just part of one, eg, the left and right halves of the screen, as in the [BASIC-DOS Demos](/machines/demos/)) and its keyboard input.  The console that has the *focus* is the one that receives what you type; if the consoles have borders, it's the one with the double-line border.

Each session uses one console, but a console can have more than one session.  The first program of a [pipeline](#redirection-and-pipes) runs in the current session, and every command after the first runs in a session of its own, all using the same console.  [START](../cmd/system/#start), on the other hand, runs a program in a new session with a new console.  So a system usually has more sessions than consoles; the extra sessions determine how many filters can run at once.

A session is known by its number, and a console by `@` and the number of the session it belongs to (eg, `@2` is session 2's console).  These commands show what's running:

- [START](../cmd/system/#start) (by itself) lists the sessions, with each one's console and program
- [LIST FILES](../cmd/system/#list) lists the open files and devices, and the programs that are using them
- [LIST MODULES](../cmd/system/#list) lists the libraries that are loaded, and the programs that are using them
- [KILL](../cmd/system/#kill) ends a session

Press **Shift-Tab** to switch the focus to the next console (on a serial terminal with more than one console, press **Ctrl-\\**; a [HOTKEY=](../cfg/#hotkey) line in BDSYS sets one key for both).  When there's more than one console on the video adapters (or on a serial terminal), COMMAND.COM says so when it starts on the console with the focus, after its `BASIC-DOS Command Shell` message: `Press Shift-Tab to switch consoles` (`Press Ctrl-\ to switch consoles` on a terminal, or with a HOTKEY= line, that key, eg, `Press Ctrl-T to switch consoles`).

To display a message on another console, send output to its name, which [START](../cmd/system/#start) lists (eg, `PRINT "Back in 5 minutes" > @2`).  `@`*n* works wherever an output file name does (eg, `COPY NOTE.TXT @2`, or `OPEN "@2" FOR OUTPUT AS #1` and then `PRINT #1`), but it's for output only, so another session's keyboard input can't be read (eg, `TYPE @2` reports `Unable to open @2`), and it's the session's console even when that console doesn't have the focus.  The output appears at that console's cursor, as the output of a program running there would, so if the console is at its prompt, the prompt isn't displayed again until its next command (eg, press ENTER).  A number that isn't an active session is reported as `Unable to find @9` (for example), and `@` followed by anything else (eg, `@X`) is an ordinary file name.

BDSYS defines the number and size of the consoles (see [CON=](../cfg/#con)) and the number of sessions (see [SESSIONS=](../cfg/#sessions)).

### The Session Manager {#session-manager}

[SM](../cmd/external/sm/) is a session manager that works like the Program Selector of OS/2 1.0.  One list has the programs you can start, the other has the ones that are loaded (with whether each is running, waiting, or blocked), and **Enter** gives the one you choose the entire screen.  **Ctrl-Esc** returns to the session manager from any session (**Ctrl-]** on a serial terminal), and **Shift-Tab** still switches from console to console, including the session manager's.

### Getting Help

The [HELP](../cmd/external/help/) command lists all commands, and `HELP` followed by the name of a command or function (eg, `HELP MID$`) displays a brief description of it.

{% include footer.html prev="Contents:../" next="BASIC-DOS Commands:../cmd/" %}
