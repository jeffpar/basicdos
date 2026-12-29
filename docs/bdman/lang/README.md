---
layout: sheet
title: BASIC-DOS Programming
permalink: /docs/bdman/lang/
---

{% include header.html %}

The BASIC-DOS programming language is based on the BASIC language of the IBM PC (Microsoft BASIC), and can be used to build BASIC programs directly from the BASIC-DOS command prompt.  Topics include:

- [Programs](#programs)
- [Batch Files](#batch-files)
- [Command Arguments](#command-arguments)
- [Variables and Types](#variables-and-types)
- [Constants](#constants)
- [Arrays](#arrays)
- [Operators](#operators)
- [Functions](#functions)
- [Control Flow](#control-flow)
- [Error Handling](#error-handling)
- [Graphics and Sound](#graphics-and-sound)
- [Low Memory](#low-memory)
- [Differences from Microsoft BASIC](#differences-from-microsoft-basic)

### Programs

A BASIC program is a text file with a BAS or BAT extension, which you can create with any text editor.  BASIC-DOS can also load BAS files saved by IBM PC BASIC (BASICA) or GW-BASIC, which are usually *tokenized* (a binary format); they're converted back to text as they're loaded, so LIST displays them as BASICA would.  Protected BAS files (saved with the P option) can't be loaded.  Each line contains one or more commands, separated by colons, and any line may begin with a *line number*, which serves as a label for [GOTO](../cmd/basic/goto/), [GOSUB](../cmd/basic/#gosub), and other statements that transfer control.  Lines that aren't the target of a transfer don't need line numbers, and line numbers don't need to be in order.

	REM Print the powers of 2 below 1000
	DEFINT A-Z
	LET N = 1
	10 PRINT N;
	N = N * 2
	IF N < 1000 THEN GOTO 10

Programs can use any BASIC-DOS command (eg, `DIR` or `COLOR`), and can run other programs (including other BAT and BAS files) by name.  Keywords and names can be typed in upper or lower case.  [REM](../cmd/basic/#rem), or an apostrophe outside of quotes, starts a remark that continues to the end of the line.

To run a program, type its name (see [Running Programs](../intro/#running-programs)).  BASIC-DOS compiles the program into 8086 machine code as it runs (see [BASIC Compilation](../cmd/external/command/#basic-compilation)), which is why BASIC-DOS programs run much faster than Microsoft BASIC programs.  As in Microsoft BASIC, a statement BASIC-DOS doesn't support causes a syntax error when the program reaches it.

When a BAS program that you ran from the prompt ends, it remains loaded, along with its functions and variables, so you can [LIST](../cmd/system/#list) it, examine its variables at the prompt (eg, `PRINT N`), or [RUN](../cmd/system/#run) it again.  [NEW](../cmd/system/#new) erases the program and its variables.

BAT files differ from BAS files in two ways: BAT files [ECHO](../cmd/device/screen/#echo) their lines as they run (until ECHO OFF), and BAT files don't remain loaded after they end.  See [Batch Files](#batch-files) for how BASIC-DOS batch files differ from PC DOS batch files.

### Batch Files

A BAT file is a BASIC-DOS program too, so it can contain any BASIC-DOS command or BASIC statement, and it's compiled the same way.  This makes BASIC-DOS batch files more powerful than PC DOS batch files.  Apart from ECHO and the `@` prefix, PC DOS batch language features aren't supported in BASIC-DOS's batch files; use these BASIC features instead (or run a PC DOS batch file under [MSDOS](../cmd/external/msdos/#batch-files), which runs it as PC DOS does):

| PC DOS | BASIC-DOS |
|--------|-----------|
| `:LOOP` labels, and `GOTO LOOP` | Line numbers (eg, `10 DIR`), and `GOTO 10` |
| `ECHO message` | `PRINT "message"` (ECHO only accepts ON or OFF) |
| `IF ERRORLEVEL 1 GOTO FAIL` (true if ERRORLEVEL is 1 or more) | `IF ERRORLEVEL >= 1 THEN GOTO 100` |
| `SET N=5` and `%N%` (environment variables) | BASIC variables (eg, `N = 5` and `PRINT N`) |
| `%1` through `%9` (replaceable parameters) | [ARG$](../cmd/basic/func/#arg)`(1)` through `ARG$(9)` |
| `IF EXIST file`, `IF "%1"=="x"` | `IF EXISTS("file") THEN ...` (see [EXISTS](../cmd/basic/func/#exists)), `IF ARG$(1) = "x" THEN ...` (any BASIC expression can be used) |
| `CALL OTHER` (to run another batch file and then continue) | `OTHER` (a batch file always continues after running another one) |
| `FOR %%F IN (*.TXT) DO ...` | [DIR$](../cmd/basic/func/#dir)`("*.TXT")` and then `DIR$` in a loop, until it returns an empty string |
| `SHIFT` | `ARG$(N)`, with a variable *N* |
| `PAUSE` | `PRINT "Press any key" : K$ = INPUT$(1)` (see [INPUT$](../cmd/basic/func/#input)) |

ECHO and the `@` prefix work as they do in PC DOS (every BAT file starts with ECHO ON, so most begin with `@ECHO OFF`), except that echoed lines are displayed with a `@` in front instead of a prompt (see [ECHO](../cmd/device/screen/#echo)).  Output redirection works for BASIC statements, too, using `:>` (or `:>>`) at the end of a line (eg, `PRINT "done" :>> LOG.TXT`); see [Redirection and Pipes](../intro/#redirection-and-pipes).  REM (or an apostrophe) starts a remark.

For example, this batch file runs a program up to three times, stopping if the program reports an error:

	@ECHO OFF
	REM Run SLEEP three times, stopping if it fails
	N = 1
	10 SLEEP 1
	IF ERRORLEVEL THEN PRINT "SLEEP failed" : END
	N = N + 1
	IF N <= 3 THEN GOTO 10
	PRINT "SLEEP ran"; N - 1; "times"

Unlike a BAS file, a BAT file doesn't remain loaded when it ends.

### Command Arguments

There are three kinds of commands, and each kind takes its arguments differently:

- **DOS commands** (built-in commands like DIR, COPY, DEL, LOAD, RUN, and SAVE; see [Disk Commands](../cmd/disk/) and [System Commands](../cmd/system/)) take PC DOS-style arguments, separated by spaces, and use them as typed.  A file name (or path, or filespec) can be written as is (eg, `TYPE PRIMES.BAS`), in quotes (`TYPE "PRIMES.BAS"`), or as a string variable (`TYPE F$`), whose value is used, and so can a redirection file name (eg, `DIR > F$`; see [Redirection and Pipes](../intro/#redirection-and-pipes)).  Expressions aren't evaluated, so assign one to a variable first (eg, `F$ = "TEMP" + N$ : KILL F$`).  Other arguments, such as line numbers (`LIST 10-20`), keywords (`HELP MID$`), and dates (`DATE 10-24-26`), are always used as typed.
- **BASIC statements and functions** (eg, OPEN, CHAIN, DIR$, and EXISTS) take expressions, so a file name must be a string: a quoted name, a string variable, or any string expression (eg, `OPEN "DATA" + N$ FOR INPUT AS #1`).  For example, the DOS command `MERGE PART2` works, but the CHAIN MERGE statement needs `CHAIN MERGE "PART2"`.
- **External commands** (programs such as FORMAT, FIND, and VI; see [External Commands](../cmd/external/)) receive their arguments as typed, except that an unquoted argument that's a string variable is replaced by its value (eg, `FORMAT D$` formats the drive in `D$`), which is quoted if it contains spaces (eg, after `S$ = "two words"`, `FIND S$ NOTES.TXT` searches for `two words`).  As with DOS commands, expressions aren't evaluated.  Quoted arguments keep their quotes: BAS and BAT programs read their arguments with [ARG$](../cmd/basic/func/#arg), which removes any quotes, but other programs may not.  A program receives at most 126 characters of arguments.

A DOS command treats any file name that looks like a string variable (a letter, followed by letters or digits, ending with `$`) as a variable, and so does an external command with any of its arguments, in BAS and BAT files and at the prompt, where variables remain until the next program runs.  A variable that doesn't exist is empty, as in BASIC, and an empty string variable is the same as no argument (eg, `DIR E$` lists all files when `E$` is empty).  Only a whole argument is replaced, so `B:F$` and `F$(1)` aren't variables, and a function name isn't one either, so it's passed as typed (eg, `COMMAND /C PRINT PATH$` prints the new COMMAND's PATH$).  To use an argument that looks like a string variable, put it in quotes (eg, `TYPE "TEST$"`).

### Variables and Types

Variable names begin with a letter, followed by any letters and digits, and an optional type suffix.  BASIC-DOS has three types of values:

| Type | Suffix | Range |
|------|--------|-------|
| Integer | `%` | 32-bit, from -2147483648 to 2147483647 ([MAXINT](../cmd/basic/func/#maxint)) |
| Double | `#` or `!` | 64-bit IEEE 754 floating-point, with about 15 significant digits |
| String | `$` | 0 to 255 characters |

A variable without a suffix uses the default type for its first letter, which is double unless [DEFINT](../cmd/basic/#defint) or [DEFSTR](../cmd/basic/#defstr) changes it (eg, `DEFINT A-Z` makes all unsuffixed variables integers).  BAT files start with an implied `DEFINT A-Z`, so their default type is integer.  If floating-point support is disabled, the default type is integer.

The type is part of a variable's identity, so `A%`, `A#`, and `A$` are three different variables.  Likewise, after `DEFINT A-Z` and then `DEFDBL A-Z`, `A` refers to a new variable, separate from the `A` used before (which is still `A%`).

Numeric variables start with a value of zero, and string variables start empty.  Values are converted automatically between integers and doubles as needed; a double converted to an integer is rounded (with halves rounded away from zero, so 2.5 becomes 3 and -2.5 becomes -3).

Integer arithmetic is much faster than floating-point arithmetic, so programs that don't need fractions should begin with `DEFINT A-Z`.

The predefined variables [ERRORLEVEL](../cmd/basic/func/#errorlevel) and [MAXINT](../cmd/basic/func/#maxint) can't be assigned new values, and neither can the constants [TRUE](../cmd/basic/func/#true) (-1) and [FALSE](../cmd/basic/func/#true) (0), although assignments to those two are accepted and ignored.

### Constants

- Integers: `123`, `-5`
- Doubles: `1.5`, `.25`, `6.02E23`, `1D-10`; any number with a decimal point or exponent is a double
- Hexadecimal and octal integers: `&H1F`, `&O17`; `0x1F` is the same as `&H1F`
- Strings: `"Hello"`; a string at the end of a line doesn't need a closing quote

A numeric constant can also have a type suffix: `#` or `!` makes it a double (eg, `2!`), and `%` keeps it an integer (eg, `7%`).

### Arrays

Arrays of integers, doubles, or strings can have up to 255 dimensions, and are created with [DIM](../cmd/basic/#dim):

	DIM SCORES%(100), NAMES$(10), GRID(9,9)

An array that's used without DIM is created automatically, with a largest subscript of 10 in each dimension.  The smallest subscript is 0, unless [OPTION BASE](../cmd/basic/#option-base) 1 is used.  [ERASE](../cmd/basic/#erase) deletes arrays, so that they can be dimensioned again.

Each array must fit in a single 64K memory block.

### Operators

Operators are listed below from highest to lowest precedence; operators on the same line have the same precedence and are evaluated from left to right.  Parentheses can be used to change the order of evaluation.

| Operator | Meaning |
|----------|---------|
| `^` | Exponentiation |
| `-`, `+` | Negation, unary plus |
| `*`, `/` | Multiplication, division |
| `\` | Integer division (eg, `7\2` is 3) |
| `MOD` | Remainder of integer division (eg, `7 MOD 3` is 1) |
| `+`, `-` | Addition (or string concatenation), subtraction |
| `<<`, `>>` | Arithmetic shift left, right (eg, `1<<4` is 16) |
| `=`, `<>`, `<`, `>`, `<=`, `>=` | Relational (`==` is the same as `=`) |
| `NOT` | Bitwise NOT |
| `AND` | Bitwise AND |
| `OR` | Bitwise OR |
| `XOR` | Bitwise exclusive OR |
| `EQV` | Bitwise equivalence |
| `IMP` | Bitwise implication |

Relational operators return -1 for TRUE and 0 for FALSE, and they compare strings as well as numbers.  The logical operators operate on all 32 bits of their integer operands, so `NOT 0` is -1 (TRUE).

The `/` and `^` operators always produce a double (eg, `7/2` is 3.5), unless floating-point support is disabled.  The `<<` and `>>` operators are BASIC-DOS extensions.

Division by zero (with `\`, `MOD`, or `/`, or raising 0 to a negative power) is a "Division by zero" error (11), and a result too large for its type is an "Overflow" error (6): eg, `&H7FFFFFFF + 1`, a double beyond about 1.8E+308, a double assigned to an integer that can't hold it, or a FOR loop's integer variable stepping past &H7FFFFFFF.  An [ON ERROR](../cmd/basic/#on-error) handler can catch either error.  Unlike Microsoft BASIC, an integer result never becomes a double, and a floating-point overflow or division by zero is an error, not just a warning.

### Functions

BASIC-DOS includes many [predefined functions](../cmd/basic/func/), and [DEF](../cmd/basic/def/) defines new functions, which can be single-line expressions or multi-line blocks:

	DEF CUBE(X) = X^3
	DEF HYP(A,B)
	LOCAL C
	LET C = A*A + B*B
	RETURN SQR(C)

Function names don't need to begin with FN.  A function block ends with its first RETURN that isn't after an IF on its line (a RETURN after an IF returns early), and a function used as a command (eg, `BOX(10,3)`) is called and its value discarded, so function blocks can be subroutines with parameters; define them before the lines that call them.  [LOCAL](../cmd/basic/def/#local-variables) statements at the start of a block declare variables that belong to the function (like C above), which start as zero each time it's called; all its other variables are shared with the rest of the program.  A function block can also call itself ([recursion](../cmd/basic/def/#recursion)).

### Control Flow

- [IF](../cmd/basic/if/) *expression* THEN *statements* [ELSE *statements*] (or GOTO *label* in place of THEN *statements*)
- [GOTO](../cmd/basic/goto/) *label* and [ON](../cmd/basic/#on) *expression* GOTO *labels*
- [GOSUB](../cmd/basic/#gosub) *label* and [RETURN](../cmd/basic/return/), and ON *expression* GOSUB *labels*
- [FOR](../cmd/basic/#for) ... [NEXT](../cmd/basic/#for) and [WHILE](../cmd/basic/#while) ... [WEND](../cmd/basic/#while)
- [ON KEY](../cmd/basic/#on-key)(*n*) and ON TIMER(*seconds*) GOSUB *label*, with [KEY](../cmd/device/keyboard/#key)(*n*) and [TIMER](../cmd/device/clock/#timer) ON, OFF, and STOP (event trapping)
- [END](../cmd/basic/#end) (or STOP or SYSTEM), and [CHAIN](../cmd/basic/#chain) to replace the program with another BAS file (or merge one into it), passing the variables that [COMMON](../cmd/basic/#common) lists

Press **Ctrl-C** to stop a running program.

### Error Handling

When a runtime error occurs (eg, "Illegal function call" or "Subscript out of range"), the program ends with an error message that includes the line number (eg, "Illegal function call in line 910": the last numbered line at or before the error, so a program without line numbers gets none), unless an [ON ERROR GOTO](../cmd/basic/#on-error) handler is active.  The handler can use [ERR](../cmd/basic/func/#err) to get the error number, and [RESUME](../cmd/basic/#resume) *label* to continue the program.  Error numbers are the same as Microsoft BASIC's, and [ERROR](../cmd/basic/#error) *n* simulates an error.

Other errors are found when a line is compiled, just before it first runs (see [BASIC Compilation](../cmd/external/command/#basic-compilation)): "Syntax error", "Type mismatch" (eg, `A$ = 5` or `PRINT "A" + 1`), "NEXT without FOR", and "WEND without WHILE".  A jump to a missing label is an "Undefined line number" error, when the program takes it.  When compiling reaches the end of the program (eg, when the program runs past its last line, or a loop is skipped), a FOR or WHILE that was never closed is a "FOR without NEXT" or "WHILE without WEND" error, reported with the line of the FOR or WHILE, and any other missing label is an "Undefined line number" error.  A compile-time error ends the program, even if an ON ERROR handler is active, and its message includes the line number (eg, "NEXT without FOR in line 120"): the line's label, if it has one, or else its position in the file.

When a command fails, it displays an error message, and as in PC DOS, the program (including a BAT file) continues with its next command.  A command fails if it can't do what was asked: for example, a program that can't be found ("Unable to find") or opened ("Unable to open"), a file that can't be found, copied, or deleted, a directory that can't be changed to, created, or removed, an invalid date or time, or a BAS or BAT file that ends with a syntax error.  A failed command sets [ERRORLEVEL](../cmd/basic/func/#errorlevel) to 1 (or a BAS utility, to its runtime error number; see [Exit Codes](../cmd/#exit-codes)), and a successful one sets it to 0, so a program can check whether a command worked (eg, `IF ERRORLEVEL THEN END`).  A program that runs and then returns a non-zero exit code hasn't failed; ERRORLEVEL is its exit code.  ON ERROR doesn't apply to failed commands, and a CHAIN that can't load its file still ends the program (although a missing file is the runtime error "File not found", which ON ERROR can handle).

### Graphics and Sound

On a color adapter, [SCREEN](../cmd/device/screen/#screen) 1 or 2 (or 13-19 on an EGA or VGA) selects a graphics mode, where the [graphics commands](../cmd/device/graphics/) (CIRCLE, DRAW, GET, LINE, PAINT, PRESET, PSET, and PUT) can be used.  [PLAY](../cmd/device/sound/#play) plays music, and [SOUND](../cmd/device/sound/#sound) plays tones.

When a BAS program that used a graphics mode ends, BASIC-DOS restores the video mode it started with (even if the program returned to a text mode first), along with the colors the console had then (so a program's COLOR, like `COLOR 7,0,0`, can't leave the console's border black); otherwise, text-mode changes (eg, WIDTH 40) persist, as in Microsoft BASIC.

If you stop any other program (with **Ctrl-C** or **Ctrl-Break**, or by answering a disk error with Abort), BASIC-DOS restores the video mode (and rows) that the console had before the program ran, which clears the screen, except on [low memory](#low-memory) systems, where `MODE CON:80,25` does it.  A program that ends normally in another mode leaves the console in that mode, as on PC DOS, and so does one that ends with an error like a CPU fault, so that you can read the error's message.

On a machine with too little memory for all of COMMAND.COM (eg, 64K), the graphics, mouse, and sound statements are not available (see [Low Memory](#low-memory)).

### Low Memory

On a machine with too little memory for all of COMMAND.COM (eg, 64K), BASIC-DOS loads only its core, and [MEM](../cmd/system/#mem) displays `Features limited (see HELP CORE)`.  The following are then unavailable, and using one of them displays "Not enough memory":

- The graphics commands: CIRCLE, DRAW, PAINT, PRESET, PSET, VIEW, WINDOW, and the graphics forms of GET, LINE, and PUT, and the PMAP and POINT functions
- The MOUSE command and function
- The sound commands: BEEP, PLAY, and SOUND
- PRINTF, LLIST, the LPOS function, the MID$ statement, and KEY *n*,*string*
- Event trapping: ON KEY, ON TIMER, KEY(*n*) ON, OFF, and STOP, and TIMER ON, OFF, and STOP
- Function blocks (multi-line DEF functions), although single-line DEF functions are still available
- The LOCAL and SWAP statements, the WIDTH *device* statement, and the RND and SGN functions (but not RND%)
- The program editing commands AUTO, DELETE, and EDIT (lines can still be entered and deleted by number)
- File records (FIELD, GET, PUT, LSET, RSET, CVD, CVI, CVL, MKD$, MKI$, and MKL$), IOCTL, and IOCTL$
- CHAIN, COMMON, MERGE, RUN *file*, and RUN in a program
- LOAD of tokenized BAS files (eg, those saved by BASICA or GW-BASIC), or of files with a line over 255 characters (either one is an "Invalid file format" error)
- LIST FILES, LIST MODULES, LIST SESSIONS, and LIST VARS
- A name alone as a command: a string variable or function that prints its value (eg, `PATH$`), or a function without parameters that's called (eg, `SHOWMAP`); the name is a program to run instead
- DIR's `/F`, `/N`, `/R`, `/S`, `/T`, `/V`, and `/Z` options
- COPY's `/S` option (and COPY overwrites files without asking first)
- DIR, COPY, TYPE, and LOAD of the files in an ARC or ZIP file
- KILL and START
- Floating-point: constants like 1.5, and the functions ABS, ATN, COS, EXP, FIX, INT, LOG, SIN, SQR, and TAN (all numbers are 32-bit integers)

Some other statements and functions (the file statements, such as OPEN, and CSRLIN, DATE$, DEF SEG, the DOS statement and function, ERROR, HEX$, INKEY$, LCASE$, LPRINT, OCT$, ON *n* GOTO and GOSUB, ON ERROR GOTO, PEEK, POKE, POS, RANDOMIZE, READ, RESTORE, RESUME, RND%, SCREEN, TAB, TIME$, TIMER, UCASE$, and WIDTH) aren't part of the core, either, but on a machine with 64K, they're loaded when they're needed, from COMMAND.OVL (see [Memory Usage](../cmd/external/command/#memory-usage)).

A program that doesn't use any of those, and that needs more memory than is free at the prompt, can use the memory that the DOS commands use, too, but a program that large may no longer be loaded after it ends.

Everything else, including INPUT and LINE INPUT from the keyboard and WRITE to the screen, is still available.  `HELP CORE` lists the BASIC keywords, functions, and internal commands that are still available (HELP.TXT marks each unavailable one with a "+" after its category tag), and the HELP entries for DIR, COPY, LOAD, and START say which of their options or forms are unavailable.

### Differences from Microsoft BASIC

BASIC-DOS runs many IBM PC BASIC programs unchanged (eg, DONKEY.BAS, from the original PC DOS 1.00 diskette), but there are differences:

- Programs are text files, which can be edited with a text editor, or typed at the prompt with line numbers (see [Entering Programs](../intro/#entering-programs)) and saved with [SAVE](../cmd/disk/#save); there's no RENUM command, and tokenized BAS files saved by BASICA and GW-BASIC can be loaded, but not saved
- Line numbers are optional, and only needed on lines that are targets of GOTO, GOSUB, etc; digits followed by a backslash aren't a line number but the start of a path, so a line can run a program in a folder whose name starts with a digit (eg, `386\HELLO`)
- Single-precision values are double-precision (so there's no DEFSNG; use DEFDBL), and integers are 32-bit, not 16-bit
- Function names don't need to begin with FN, and functions can have multiple lines
- PRINT commas print a tab instead of advancing to the next print zone
- Up to 4 files can be open at once, random access records are limited to 255 bytes, MKD$ and CVD use IEEE doubles (not MBF), MKS$, CVS, and the OPEN "mode",#n,file form aren't supported
- INPUT doesn't display "Redo from start"; missing items are empty (or zero), and extra items are ignored
- NAME, CHDIR, MKDIR, and RMDIR aren't supported; use the DOS commands REN, CD, MD, and RD instead
- KILL doesn't delete files, as it does in MSBASIC; use the DOS command DEL (BASIC-DOS's [KILL](../cmd/system/#kill) command ends sessions)
- RESET isn't supported; use CLOSE (with no file numbers) instead
- SYSTEM ends the program, like END (and STOP), instead of leaving BASIC
- DEL, LOAD, MERGE, RUN, and SAVE are DOS commands, so their file names don't need quotes, but can't be expressions (eg, `DEL "TEMP" + N$` is a syntax error; see [Command Arguments](#command-arguments))
- RANDOMIZE without a seed uses the BIOS tick count instead of prompting for a seed
- Not supported yet: PCOPY, and RUN's R option (which keeps files open); RUN *line* works only in a program
- RESUME requires a label: RESUME without one (or with 0) and RESUME NEXT aren't supported (see [RESUME](../cmd/basic/#resume))
- Events (ON KEY and ON TIMER) are checked at the start of every 16th line or WEND, rather than after every statement, and only in lines compiled after the program's first ON KEY or ON TIMER; ON COM, ON PEN, ON PLAY, and ON STRIG aren't supported
- KEY *n*,*string* is accepted, but the function keys always return their key codes (as after KEY *n*,""), and WIDTH *device*,*width* is accepted, but output to a device is never broken into lines
- PRINT USING supports only numeric fields (`#`, comma, and period; see [PRINT](../cmd/device/screen/#print)); for string fields and the other numeric fields, and for LPRINT USING and PRINT # USING, use PRINTF USING instead (see [How to replace PRINT USING](../cmd/device/screen/#how-to-replace-print-using))

{% include footer.html prev="System Commands:../cmd/system/" next="Configuring BASIC-DOS:../cfg/" %}
