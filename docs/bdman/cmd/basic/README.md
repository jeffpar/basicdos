---
layout: sheet
title: BASIC Commands
permalink: /docs/bdman/cmd/basic/
---

{% include header.html %}

BASIC programs can use any BASIC-DOS [command](../) in combination with the BASIC statements described below, along with any of the [BASIC Functions](func/).  See [BASIC-DOS Programming](../../lang/) for an overview of programs, variables, and expressions.

- Variables and types: [CLEAR](#clear), [DEF](def/), [DEFDBL](#defdbl), [DEFINT](#defint), [DEFSTR](#defstr), [DIM](#dim), [ERASE](#erase), [LET](let/), [LOCAL](def/#local-variables), [OPTION BASE](#option-base), [RANDOMIZE](#randomize), [SWAP](#swap)
- Control flow: [CHAIN](#chain), [COMMON](#common), [END](#end), [FOR](#for)/[NEXT](#for), [GOSUB](#gosub), [GOTO](goto/), [IF](if/), [ON](#on), [RETURN](return/), [STOP](#end), [SYSTEM](#end), [WHILE](#while)/[WEND](#while)
- Error handling: [ERROR](#error), [ON ERROR](#on-error), [RESUME](#resume)
- Data: [DATA](#data), [READ](#read), [RESTORE](#restore)
- Input: [INPUT](#input), [LINE INPUT](#line-input)
- Files: [OPEN](#open), [CLOSE](#close), [INPUT #](#input), [LINE INPUT #](#line-input), [PRINT #](../device/screen/#print), [PRINTF #](../device/screen/#printf), [WRITE #](#write), and the [file functions](func/#file-functions)
- Random access files: [FIELD](#field), [GET #](#get), [PUT #](#put), [LSET](#lset), [RSET](#lset)
- Memory and DOS: [DEF SEG](#def-seg), [POKE](#poke), [BLOAD](#bload), [BSAVE](#bsave), [OUT](#out), [DOS](#dos)
- Remarks: [REM](#rem)

### BLOAD

> BLOAD *file*[,*offset*]

Loads a memory image file, which [BSAVE](#bsave) (or Microsoft BASIC's) saved, at *offset* in the segment set by [DEF SEG](#def-seg).  Without an *offset*, the memory is loaded at the segment and offset that it was saved from, whatever DEF SEG is (and DEF SEG isn't changed).  The file name is used as is: no extension is added, and [PATH$](func/#path) isn't searched.

	DEF SEG=&HB800
	BLOAD "PICTURE.DAT",0

As with [POKE](#poke), memory that can't be written is left alone: in protected mode, that's any segment except BASIC-DOS's own data segment and the console's own video memory, and any memory image that extends past the end of its segment (eg, a 16K graphics image loaded in a text mode, where the console's own screen is 4K, loads nothing).

If the file can't be found, the error is "File not found" (53), as for [OPEN](#open); a file that isn't a memory image is "Bad file mode" (54), one that's shorter than its header says is "Input past end" (62), and an *offset* that would put the memory past 65535 is an "Illegal function call" (5).

BLOAD and BSAVE aren't available on low memory systems.

### BSAVE

> BSAVE *file*,*offset*,*length*

Saves *length* bytes (0-65535) of memory, starting at *offset* in the segment set by [DEF SEG](#def-seg), as a memory image file, which [BLOAD](#bload) loads.  For example, this saves a graphics screen (SCREEN 1 or 2):

	DEF SEG=&HB800
	BSAVE "PICTURE.DAT",0,&H4000

The file has the same format as Microsoft BASIC's: a 7-byte header (FDh, and the segment, offset, and length as 16-bit words), the memory, and an end-of-file character (1Ah).  Memory saved from BASIC-DOS's own data segment (DEF SEG without a segment) has a segment of FFFFh, and BLOAD without an *offset* returns it there.

All of the memory must be in the segment, or the error is an "Illegal function call" (5); in protected mode, some segments are shorter than 64K (see [DEF SEG](#def-seg)).  A file that can't be created is an error as for [OPEN](#open), and if the disk fills up, the error is "Disk full" (61); the partial file isn't deleted.

### CHAIN

> CHAIN [MERGE] *file*[,[*line*][,ALL]]

Replaces the running program with the specified BAS file and runs it, as in Microsoft BASIC.  If the file isn't in the current directory, and its name doesn't include a drive or directory, the directories listed in [PATH$](func/#path) are searched, and if the name has no extension, .BAS is added (trailing spaces are ignored, so `CHAIN "MARCH "` loads MARCH.BAS).

The new program starts at *line* if one is given, otherwise at its first line.  Its variables start out cleared, except for any that [COMMON](#common) listed, unless ALL is given, in which case all the variables (and arrays) of the old program are kept.  Any GOSUBs, FOR and WHILE loops, and [ON ERROR](#on-error) handler in progress are ended, and [READ](#read) starts over at the first DATA item.  Files that are open remain open.

With MERGE, the file's numbered lines are added to the program instead of replacing it, and any line with the same number is replaced (as if typed at the prompt; see [MERGE](../disk/#merge)), so a program can load data or subroutines from other files.  For example, the MUSIC.BAS sample loads each song (a file of DATA statements numbered 3000 and up) and then plays it with:

	1770 PRINT " ";CMD$;"-";S$:CHAIN MERGE S$,1780,ALL

If the file can't be found, the error is "File not found" (53), or "Invalid drive" (77) if its drive doesn't exist, which an [ON ERROR](#on-error) handler can catch.  Any other error loading the file (eg, an unnumbered line in a MERGE file) ends the program.  When the program ends, the chained program remains loaded (eg, for [LIST](../system/#list) or [RUN](../system/#run)).

CHAIN's DELETE option is not supported.

### CLEAR

> CLEAR [[*n*][,[*m*][,*k*]]]

Resets all numeric variables to zero and all string variables to empty strings, and erases all arrays.  The values are accepted for compatibility with Microsoft BASIC, but are ignored.

### CLOSE

> CLOSE [#*n*][,#*n*]...

Closes the specified files, or all files if none are specified (see [OPEN](#open)); the # is optional.  Closing a file that isn't open does nothing.

If closing the file fails (eg, because its directory entry can't be updated), the error is "Device I/O error" (57), or "Disk full" (61) if a command's output didn't fit in it, but the file is closed anyway.  [PRINT #](../device/screen/#print), [PRINTF #](../device/screen/#printf), and [WRITE #](#write) report their own errors: each one raises "Disk full" if there isn't room for everything it prints, or "Device I/O error" if the file can't be written for any other reason, as PRINT, PRINTF, and WRITE do when the program's output is redirected to a file.

### COMMON

> COMMON *var*[()][,*var*[()]]...

Lists the variables that [CHAIN](#chain) passes to the next program (without ALL, which passes them all), as in Microsoft BASIC; an array is listed with empty parentheses (eg, `COMMON N,NAME$,SCORES()`).  The variables keep their values, and the arrays their elements and dimensions, and the next program uses them by the same names and types (so a variable that one program makes an integer with [DEFINT](#defint) must be an integer in the next one, too).  The next program's own COMMON statements decide which variables it passes on.

COMMON doesn't do anything when it runs, but BASIC-DOS notes the variables when it generates the line, which it does as a program runs, so the COMMON must come before the CHAIN (as it usually does, near the start of the program).  [RUN](../system/#run) clears every variable.

### DATA

> DATA *item*[,*item*]...

Defines items for [READ](#read) to assign to variables.  DATA statements aren't executed (but a DATA statement can be followed by other statements on the same line, after a colon), and READ uses their items in the order they appear in the program.  An item can be a number or a string; a string can be in quotes (and can then contain commas and colons), and an unquoted string has any leading and trailing spaces removed.

	READ NAME$, AGE
	PRINT NAME$; " is"; AGE
	DATA "SMITH, JOHN", 42

### DEF

> DEF *name*[(*parameter*[,*parameter*]...)]=*expression*

Defines a function.  See [DEF](def/).

### DEF SEG

> DEF SEG[=*segment*]

Sets the segment that [PEEK](func/#peek) and [POKE](#poke) use.  Without a *segment*, BASIC-DOS's own data segment is used.  In protected mode, the segment is mapped to a read-only selector for its 64K (see DOS_UTL_MAPSEG in [Utility Functions](../../../bdtech/util/#memory)), except for video memory (segments A000h through BFFFh; see below).

The segment where the console's video memory starts (B800h, or B000h on a monochrome console, or A000h in an EGA or VGA graphics mode) is the console's own: offset 0 is the top left of its own screen, even when other consoles share its adapter (eg, one that [START](../system/#start) opened), and it stays the console's own while another console is displayed (even if the console is in SCREEN 1 or 2), so a program that writes to the screen directly doesn't change another console's screen.  In a text mode, it ends with the console's own screen (4K), unless the console has the screen to itself (eg, after a mode change).  In protected mode, other segments in that range (eg, B000h on a color console, whose monochrome adapter may be another console's) have no memory, as if that adapter weren't there: PEEK returns 255, and POKE does nothing; the same goes for any segment in that range when the output isn't a console's screen (eg, a terminal, or a file).  In real mode, they're the adapter's memory itself, and a console beyond its adapter's own pages (eg, a second console on a monochrome adapter) gets the adapter's first page.

### DEFDBL

> DEFDBL [*letter(s)*]

Defines the first letter(s) of variables that will default to double-precision (64-bit) floating-point values (eg, `DEFDBL A-F,X`).  Variables default to double-precision unless DEFINT or DEFSTR is used (or floating-point support is disabled).  Every program starts with these defaults, as in Microsoft BASIC, so DEFDBL, DEFINT, and DEFSTR statements from another program (or typed at the prompt) don't carry over.  The exception is a BAT file, which starts with an implied `DEFINT A-Z` (see [DEFINT](#defint)).

### DEFINT

> DEFINT [*letter(s)*]

Defines the first letter(s) of variables that will default to integer (32-bit) values (eg, `DEFINT A-Z`).  Integer operations are much faster than floating-point operations, so programs that don't need fractions should use DEFINT.

BAT files start with an implied `DEFINT A-Z`, since batch files rarely need fractions; a BAT file can still use suffixes (eg, `X#`) or `DEFDBL` for floating-point variables.  Note that assigning a fraction to an integer variable rounds it (eg, `A = 7/2` sets `A` to 4).

DEFDBL, DEFINT, and DEFSTR take effect when they're compiled, for the lines compiled after them, and since a program's lines are compiled in the order it runs them (see [BASIC Compilation](../external/command/#basic-compilation)), that's usually the lines that run after them, as in Microsoft BASIC.  Use them at the start of a program, before its other statements.

### DEFSTR

> DEFSTR [*letter(s)*]

Defines the first letter(s) of variables that will default to string values.  Unless DEFSTR is used, all string variables must be defined using the `$` suffix.

### DIM

> DIM *array*(*bounds*)[,*array*(*bounds*)]...

Dimensions one or more arrays, with up to 255 dimensions each (eg, `DIM A(10), B$(5,5)`).  Each bound is the largest subscript for that dimension.  Arrays that are used without DIM have a largest subscript of 10.

Using a subscript outside an array's bounds causes a "Subscript out of range" error, and dimensioning an array that's already dimensioned causes a "Duplicate definition" error (use [ERASE](#erase) first).

### DOS {#dos}

> DOS *ax*[,*bx*[,*cx*[,*dx*\|*string*]]]

Calls DOS (INT 21h) with the values in registers AX, BX, CX, and DX (omitted values are zero), so that a program can use [DOS functions](../../../bdtech/dos/) that BASIC-DOS has no statement for (eg, 43h, to get or set a file's attributes).  The last value can be a *string* instead, which DOS gets a null-terminated copy of in DS:DX (eg, a filename).  The [DOS](func/#dos) function returns the registers that DOS returned.

A failure (ie, DOS returned with carry set) is a runtime error that [ON ERROR](#on-error) can handle: "File not found" (53), "Path/File access error" (75), "Invalid drive" (77), "Permission denied" (70), "Bad file number" (52), "Illegal function call" (5) for an invalid function, or one of the errors that [IOCTL #](#ioctl) reports.

	DOS &H4300, 0, 0, F$		' get the attributes of F$
	DOS &H4301, 0, DOS(2) OR 1, F$	' and make it read-only

### END

> END [*n*]  
> STOP [*n*]  
> SYSTEM [*n*]

Ends the program, and sets [ERRORLEVEL](func/#errorlevel) to *n* (only its low 8 bits are used, so its range is 0-255), or 0 if *n* is omitted.  A program that runs off its last line, without an END, leaves ERRORLEVEL as its last command set it.  STOP and SYSTEM are currently the same as END (in Microsoft BASIC, STOP also prints a "Break" message, and SYSTEM returns to DOS).

### ERASE

> ERASE *array*[,*array*]...

Erases the specified arrays, so that they can be dimensioned again.

### ERROR

> ERROR *n*

Simulates error *n* (1-255).  If an [ON ERROR](#on-error) handler is active, it's called; otherwise, the program ends with an error message (eg, `ERROR 5` displays "Illegal function call"), or "Unknown error (*n*)" if the error has no message of its own.

### FIELD

> FIELD #*n*,*width* AS *variable$*[,*width* AS *variable$*]...

Divides each record of random access file *n* (the # is optional) into fields (up to 16), which must fit in the record length (see [OPEN](#open)), or it's a "FIELD overflow" error (50).  [GET #](#get) then sets each variable to its part of the record, and [PUT #](#put) writes each variable to its part of the record, padded with spaces (or truncated) to its width; use [LSET](#lset) or [RSET](#lset) to set the variables.  Unlike Microsoft BASIC, the variables are ordinary string variables (assigning one with LET doesn't detach it from its field), and only one FIELD statement per file is in effect at a time.

### FOR

> FOR *variable*=*start* TO *limit* [STEP *step*]  
> *statement(s)*  
> NEXT [*variable*[,*variable*]...]

Executes the statements up to the matching NEXT repeatedly, adding *step* (default 1) to the *variable* each time, until it passes the *limit*.  If the *start* is already past the *limit*, the statements are skipped.

NEXT without a *variable* ends the innermost FOR loop (the open FOR nearest before it in the program); otherwise, it ends the FOR loop for each *variable* listed.  FOR loops with integer variables (eg, after `DEFINT A-Z`) are much faster than those with floating-point variables.

	FOR I = 10 TO 1 STEP -3:PRINT I;:NEXT
	 10  7  4  1

### GET # {#get}

> GET #*n*[,*record*]

Reads the specified record of random access file *n* (or the record after the last one used, if *record* is omitted) and sets each [FIELD](#field) variable to its part of the record; the # is optional.  Records are numbered from 1 to 16777215; any part of a record past the end of the file is zeros.  An invalid *record* is a "Bad record number" error (63).  `GET (x1,y1)-(x2,y2),array` is the [graphics GET](../device/graphics/#get).

A DOS seek or read failure raises "Device I/O error" (57), preserving the FIELD variables and last completed record number.

### GOSUB

> GOSUB *label*

Calls the subroutine at the line with the specified label number; the subroutine ends with [RETURN](return/).

	GOSUB 100
	PRINT "Back"
	END
	100 PRINT "In subroutine"
	RETURN

### GOTO

> GOTO *label*

Transfers program control to the line with the specified label number.  See [GOTO](goto/).

### IF

> IF *expression* THEN *statement(s)* [ELSE *statement(s)*]  
> IF *expression* GOTO *label* [ELSE *statement(s)*]

Executes statements based on the value of an expression.  See [IF](if/).

### INPUT {#input}

> INPUT[;] [*prompt*;]*variable*[,*variable*]...  
> INPUT #*n*,*variable*[,*variable*]...

Reads the next item of file *n* (which must be open for INPUT, or be a device opened without FOR; see [OPEN](#open)) into each variable, as [READ](#read) does with DATA items.  Leading spaces, tabs, and line breaks are skipped, and an item ends at a comma or line break, or for a numeric variable, at a space or tab, too.  A quoted item ends at its closing quote, and can contain commas.  This means INPUT # can read back what PRINT # (or [WRITE](#write)) wrote.  Reading past the end of the file is an "Input past end" error (see [EOF](func/#eof)).  A device is read only up to the end of each item, as described in [LINE INPUT](#line-input), so whatever follows the item is still there for the next statement.

Without #*n*, INPUT displays the *prompt* (if any), followed by "? " (unless the prompt is followed by a comma instead of a semicolon), reads a line from the keyboard, and takes the items from that line, which must be separated by commas.  As in Microsoft BASIC, if the line doesn't have exactly one item for each variable, or a numeric variable's item isn't a number, INPUT displays "?Redo from start" and starts over, with the prompt; an item can be empty, though (eg, `5,`), which is zero for a numeric variable.  If input is redirected from a file, or on a system with only 64K of memory, the line isn't checked: missing items are empty (or zero), and extra items are ignored.  As in Microsoft BASIC, a semicolon right after INPUT (eg, `INPUT; "Name";N$`) keeps the cursor on the same line when the input ends, instead of moving to the next line, so a line at the bottom of the screen doesn't scroll.

	INPUT "Name and age"; N$, A

### IOCTL # {#ioctl}

> IOCTL #*n*,*code*[,*value*\|*string*[,*value*]]

Sends an IOCTL request (INT 21h function 44h) with the specified *code* to the device or volume open as file *n* (the # is optional): a numeric *value* is passed in CX (and a second *value* in DX), or a *string*'s data is passed with the request (with its length in CX).  What each code does is up to the driver (see [IOCTL Functions](../../../bdtech/dev/#ioctl-functions)); for example, FORMAT.BAS gives a volume its parameters with the diskette driver's IOCTL_SETPARMS (&HF1) request, and formats each track with IOCTL_FORMAT (&HF2).

A failure is a runtime error that [ON ERROR](#on-error) can handle: "Illegal function call" (5) for a request the driver doesn't support, "Permission denied" (70) for a write-protected diskette, "Disk not ready" (71), "Disk media error" (72), or "Device I/O error" (57).  To receive data from a driver, use the [IOCTL$](func/#ioctl) function.

	OPEN "A:" FOR OUTPUT AS #1
	IOCTL #1, &HF2, 0, 0		' format cylinder 0, head 0

### LET

> [LET] *variable*=*expression*

Assigns the value of an expression to a variable.  See [LET](let/).

### LINE INPUT {#line-input}

> LINE INPUT[;] [*prompt*;]*variable$*  
> LINE INPUT #*n*,*variable$*

Reads the next line of file *n* (which must be open for INPUT, or be a device opened without FOR), or without #*n*, displays the *prompt* (if any) and reads a line from the keyboard, into the string variable.  The line ends at a CR, LF, or CRLF, which isn't included.  A line longer than 255 characters is read 255 characters at a time.  A semicolon right after LINE INPUT keeps the cursor on the same line when the input ends, as for [INPUT](#input).

When file *n* is a device (eg, a serial port, a named pipe, or a network connection; see [OPEN](#open)), LINE INPUT # waits for the end of the line, and reads nothing past it.  If the line ends with a CR, LINE INPUT # doesn't wait to see if an LF comes next, but if one does, the next statement that reads the file skips it, and [EOF](func/#eof) and [LOC](func/#loc) don't count it.  (BASICA leaves the LF at the beginning of the next line instead, and doesn't end a line at an LF.)  The console (`"CON:"`) is always read a whole line at a time, so an INPUT # statement takes its items from the same line, and ignores any extra items.

From a serial port, a named pipe, or a network connection, INPUT # and LINE INPUT # read as many of the waiting characters as they can at once (from any other device, except the console, they read one at a time, which is slower).  A program that does little else with each line can use LINE INPUT # to keep up with a serial port that receives data without a pause at 9600 baud on a 4.77Mhz PC, or 19200 baud on a PC AT; INPUT # is slower when a line has several short items (eg, about 800 characters a second on a 4.77Mhz PC, with 4 items on each line).  If your program needs more time, use a larger input buffer (eg, `OPEN "COM1:9600,N,8,1,2048" AS #1`; the default is 256 bytes, or 128 on a PC with only 64K, and the maximum is 4096) or flow control (eg, `"COM1:9600,N,8,1,RTS"`; see [CON](../../cfg/#con)), or read whatever has arrived with `INPUT$(LOC(1),#1)`.

If a serial port's input buffer fills, the characters that arrive next are lost, and the next INPUT #, LINE INPUT #, or INPUT$ is a "Device I/O error" (57), which [ON ERROR](#on-error) can catch (Microsoft BASIC's is "Communication buffer overflow", 69).  The characters that arrived before the lost ones are still in the buffer, so a program that uses RESUME to continue can read them.

### LSET {#lset}

> LSET *variable$*=*string*  
> RSET *variable$*=*string*

Sets the variable to *string*, left-justified (LSET) or right-justified (RSET), padded with spaces or truncated to the variable's [FIELD](#field) width (or if it isn't a FIELD variable, to its current length).  Use [MKI$, MKL$, and MKD$](func/#mki) to store numbers in fields, and [CVI, CVL, and CVD](func/#cvi) to convert them back.

### ON

> ON *expression* GOTO\|GOSUB *label*[,*label*]...

Transfers program control to (or calls) the Nth label, where N is the value of the *expression*.  If N is zero or greater than the number of labels, the program continues with the next statement.

### ON ERROR

> ON ERROR GOTO *label*  
> ON ERROR GOTO 0

Transfers program control to the label when a runtime error occurs, where the [ERR](func/#err) function returns the error number, and [RESUME](#resume) continues the program.  ON ERROR GOTO 0 disables error handling.  An error that occurs while the handler is running (ie, before RESUME) ends the program, and so does any error if there's no handler, which prints the error's message and sets [ERRORLEVEL](func/#errorlevel) to 1.

The handler starts with the stack as it was at the start of the statement with the error, so any GOSUBs that were active are still active, and after RESUME, [RETURN](return/) returns from them as usual.  What the handler prints goes wherever output was going when that statement started, even if the error occurred while [PRINT #](../device/screen/#print) was printing to a file.  If the statement's own line redirected its output (eg, `PRINT X% :> FILE.TXT`), that redirection ends and its file is closed; if the line with the GOSUB did, its redirection stays in effect until the RETURN.

Error numbers are the same as Microsoft BASIC's (eg, 5 for "Illegal function call", 7 for "Out of memory", and 9 for "Subscript out of range").

### ON KEY and ON TIMER {#on-key}

> ON KEY(*n*) GOSUB *label*  
> ON TIMER(*seconds*) GOSUB *label*

Sets the handler that's called (like a GOSUB) when key *n* is pressed while it's trapped (see [KEY(*n*) ON](../device/keyboard/#key)), or each time *seconds* (1-86400) pass while [TIMER ON](../device/clock/#timer) is in effect; GOSUB 0 removes the handler.  While the handler runs, its event is stopped (as after KEY(*n*) STOP or TIMER STOP), so it's never entered again before it returns; another event can still call its own handler.  [RETURN](return/) continues the program where the event interrupted it.

Events are checked at the start of every 16th line or WEND (so a loop like `WHILE INKEY$ = "" : WEND` sees them), and only in the lines that follow the program's first ON KEY or ON TIMER statement (as they're compiled; see [BASIC Compilation](../external/command/#basic-compilation)), so a program should set its handlers before its main loop, and an event waits while a statement does (eg, INPUT).  Events end with the program (or when it CHAINs), and a BAS file that the program runs doesn't see them.  ON COM, ON PEN, ON PLAY, and ON STRIG aren't supported.

	10 ON TIMER(1) GOSUB 100 : TIMER ON
	20 ON KEY(1) GOSUB 200 : KEY(1) ON
	30 GOTO 30
	100 PRINT TIME$ : RETURN
	200 PRINT "F1" : END

	ON ERROR GOTO 100
	ERROR 5
	END
	100 PRINT "Error"; ERR
	RESUME 200
	200 PRINT "Done"

### OPEN

> OPEN *file* [FOR INPUT\|OUTPUT\|APPEND\|RANDOM] AS #*n* [LEN=*reclen*]

Opens *file* as file number *n* (1-4; the # is optional): FOR INPUT reads an existing file, FOR OUTPUT creates the file (or truncates it if it exists), and FOR APPEND adds to the end of the file (creating it if necessary).  FOR RANDOM (or no FOR at all) opens the file for random access (creating it if necessary), with records of *reclen* bytes (1-255; the default is 128), using [FIELD](#field), [GET #](#get), and [PUT #](#put); a device opened without FOR (see below) can be both read and written instead.  A read-only file (see [ATTRIB](../external/attrib/)) can't be opened FOR OUTPUT or APPEND ("Path/File access error"), but FOR RANDOM opens it for reading only, as MSBASIC does, so a PUT # to it is a "Permission denied" error (70); so does FOR RANDOM for any file that can't be opened for writing but can be read (eg, a file that's open for INPUT, or a volume such as `C:` while a file on it is open for writing).  Files that a program leaves open are closed when it ends.  A file can be open for INPUT more than once, but a file open for OUTPUT or APPEND can't be opened again, in this session or any other ("File already open").

A *file* that is only a drive letter and colon (eg, `"C:"`) opens the drive's entire volume, so that its sectors can be read (and written, FOR RANDOM) as records: with a record length of 128, for example, sector *n* begins at record *n* * 4 + 1.  FOR OUTPUT opens the volume for writing as a stream, starting with its first sector (nothing is truncated), which is how FORMAT.BAS writes a new diskette's boot sector, FATs, and root directory.  A volume can be opened FOR INPUT only if no file on it is open for writing, and for writing only if no file on it is open at all; while the volume is open, conflicting opens, as well as creating, deleting, or renaming files and directories on it, fail.  Since record numbers range from 1 to 16777215, only the first 16777215 records of a volume are accessible (eg, its first 2Gb, with a record length of 128).  A volume whose media is unknown (eg, an unformatted diskette) can still be opened (without a critical error prompt), with a size of zero until the driver is given its parameters (see [IOCTL #](#ioctl)).

A *file* can also be a device, whose name ends with a colon (eg, `"CON:"` for the session's console, or `"LPT1:"` for a printer; without the colon, `"CON"` is a file name, as described in [Device Names](../disk/#device-names)).  For compatibility with Microsoft BASIC, `"SCRN:"` is another name for CON, and a serial port's name can be followed by its settings, *baud*[,*parity*[,*data*[,*stop*]]], which are set when the port is opened (eg, `OPEN "COM1:300,E,7,1" AS #1`; see [MODE](../external/mode/)).  Settings after a space aren't part of a `"CON:"`, `"AUX:"`, or `"PRN:"` name, so there's no such device (eg, `OPEN "CON: 40,10" AS #1` displays "Unable to find CON: 40,10").  A device opened without FOR can be used for both input and output: [PRINT #](../device/screen/#print), [WRITE #](#write), [INPUT #](#input), [LINE INPUT #](#line-input), and the [INPUT$](func/#input) function, and for a serial port or a named pipe, [EOF](func/#eof) is true if no characters are waiting, and [LOC](func/#loc) returns how many are waiting (up to 255).  A named pipe, `"PIPE:`*name*`"` (only the first 8 characters of *name* count, in any case), lets programs in different sessions send each other messages: every program that opens the same *name* has its own buffer of up to 127 bytes, and each [PRINT #](../device/screen/#print) item (eg, a whole string) goes to every other program that has the pipe open, if all of it fits in that program's buffer, or else that program doesn't get it.  Reading the messages with [INPUT$](func/#input), when [LOC](func/#loc) says they're there, keeps them whole (eg, [BROGUE](../../intro/#playing-brogue) sends 9-byte messages), and when the buffer is empty, EOF and LOC let other sessions run once and then check again.  A network connection, `"TCP:`*host*`:`*port*`"` (eg, `OPEN "TCP:basicdos.com:80" AS #1`), opened without FOR, sends what's written to it to that port of *host* (a name or an address, eg, `10.0.2.2`), and reads what comes back: EOF and LOC wait until characters arrive, and EOF is true once the host has closed the connection and every character has been read.  With `,NOWAIT` after the port (eg, `"TCP:basicdos.com:5150,NOWAIT"`), EOF and LOC wait only a moment instead, so, as for a serial port, EOF is true whenever no characters are waiting (eg, so that a game can check for messages between keystrokes), and once the host has closed the connection and every character has been read, EOF and LOC are a "Device I/O error" (57), which [ON ERROR](#on-error) can catch.  A PRINT # or WRITE # that the connection couldn't send (eg, the host has closed or reset it) is a "Device fault" (25).  Without a host (eg, `"TCP::80"`), OPEN waits until another computer connects to that port of the PC, and the connection then works the same way, so a program can be a server; with `,NOWAIT`, OPEN doesn't wait either, EOF is true and LOC is 0 until a computer connects, and writing before then is an error.  `"TCP::RAW"` isn't a connection: it reads and writes a network adapter's Ethernet frames (see [Raw Frames](#raw-frames)).  With `,COM1` through `,COM4` after the port instead (eg, `"TCP:basicdos.com:80,COM1"`), a connection on a machine with no network adapter uses that serial port, unless other connections are already using another one.  The first program that opens a connection loads the TCP driver, which needs a network adapter, or a network gateway on COM2 (see [FETCH](../external/fetch/#the-network)).  A device name (any name with a colon after its 2nd character, eg, `"COM2:"`) that can't be opened, because there's no such device (or its host can't be reached), is a "Device unavailable" error (68), or if the device didn't answer in time, a "Device timeout" error (24).

Errors are runtime errors that [ON ERROR](#on-error) can handle: "FIELD overflow" (50), "Bad file number" (52) for a number other than 1-4 or a file that isn't open, "File not found" (53), "Bad file mode" (54) for using a file in a way its mode doesn't allow (eg, reading a file opened for output), "File already open" (55), "Input past end" (62), "Bad record number" (63), "Device unavailable" (68), "Path/File access error" (75), and "Invalid drive" (77).  An invalid record length is an "Illegal function call" (5).

	OPEN "SCORES.DAT" FOR OUTPUT AS #1
	PRINT #1, "Alice"; 90
	CLOSE #1
	OPEN "SCORES.DAT" FOR INPUT AS #1
	WHILE NOT EOF(1)
	INPUT #1, N$, S
	PRINT N$, S
	WEND
	CLOSE

#### Raw Frames {#raw-frames}

`OPEN "TCP::RAW" AS #1` (or `"TCP::RAW,NOWAIT"`, so that LOC doesn't wait for a frame) reads the Ethernet frames that the network adapter receives, and sends frames, without TCP/IP.  It needs an adapter's driver (eg, [NE2000.SYS](../../cfg/#ne2000)), but no address, and only one program at a time can have it open; otherwise, it's a "Device unavailable" error (68).  The adapter receives only the frames addressed to it and broadcasts, unless its driver was loaded with /P, and then it receives every frame on its network segment.

Each frame read is 2 bytes with its length (see [CVI](func/#cvi)), then that many bytes (a 14-byte header, which is the destination's address, the sender's, and a 2-byte type, and then the frame's data, up to 1514 bytes in all), and then 1 more byte to skip if the length is odd.  With some adapters, the length includes the frame's 4-byte CRC, and a short frame's padding.  Frames wait in a 2K buffer, and a frame that arrives when it doesn't have room for all of it is lost, as is any frame that arrived before the OPEN, so read them as they arrive.  Each string written is sent as one frame (the adapter adds padding and the CRC), so build a whole frame, header first, in a string, and write it with a single item and a semicolon; a string shorter than a header, or longer than a frame, isn't sent, and is a "Device fault" (25).

	OPEN "TCP::RAW" AS #1
	WHILE INKEY$ = ""
	N = CVI(INPUT$(2, #1))
	H$ = INPUT$(14, #1)
	PRINT N; "bytes, type "; HEX$(ASC(MID$(H$, 13)) * 256 + ASC(MID$(H$, 14)))
	N = N - 14 + (N AND 1)
	WHILE N > 0
	K = N : IF K > 255 THEN K = 255
	D$ = INPUT$(K, #1) : N = N - K
	WEND
	WEND

### OPTION BASE

> OPTION BASE 0\|1

Sets the smallest subscript (0 or 1) of arrays dimensioned afterward.  The default is 0.

### OUT

> OUT *port*,*value*

Writes *value* (0-255) to I/O *port*; [INP](func/#inp) reads one.  For example, on a VGA, this changes color 1 (blue) to bright red, whose red, green, and blue values (0-63) are written to the same port:

	OUT &H3C8,1 : OUT &H3C9,63 : OUT &H3C9,0 : OUT &H3C9,0

In real mode, OUT and INP can use any port, as in Microsoft BASIC.  In [protected mode](../../cfg/#ring), they can use only the video ports of the console's own adapter (3C0h-3DFh, or 3B0h-3BBh on a monochrome console), so any other port is an "Illegal function call" (5), as is every port on a terminal; `RING=0` removes that limit.  Consoles share the adapter, so while another console has the screen, OUT and INP wait until the program's own console does.

The display controller's registers (eg, those of ports 3D4h and 3D5h) take two steps, one to select a register and another to read or write it.  BASIC-DOS uses them, too (eg, to move the cursor), but in protected mode, it selects the program's register again before the second step.  In real mode, the program's second step should follow the first right away, on the same line.

Changing the video registers can leave the display unreadable until the video mode is set again (eg, with [WIDTH](../device/screen/#width) or [SCREEN](../device/screen/#screen)).

### POKE

> POKE *offset*,*value*

Stores *value* (0-255) at *offset* in the segment set by [DEF SEG](#def-seg).  In protected mode, a POKE to a read-only segment (any except BASIC-DOS's own data segment and the console's own video memory) is ignored, as if the memory were ROM (eg, `DEF SEG=&H40:POKE &H17,64`, which turns on CAPS LOCK in real mode, does nothing), and so is a POKE past the end of the segment (eg, past a console's own screen) or to video memory that isn't the console's (see [DEF SEG](#def-seg)).

### PUT # {#put}

> PUT #*n*[,*record*]

Writes each [FIELD](#field) variable to its part of the specified record of random access file *n* (or the record after the last one used, if *record* is omitted), padded with spaces; the # is optional.  `PUT (x,y),array` is the [graphics PUT](../device/graphics/#put).

An incomplete write raises "Disk full" (61); a DOS seek or write failure raises "Device I/O error" (57).  A failed PUT does not advance the last completed record number returned by LOC.

	OPEN "PHONES.DAT" AS #1 LEN=30
	FIELD #1, 20 AS N$, 10 AS P$
	LSET N$ = "Alice" : LSET P$ = "555-1234"
	PUT #1, 1
	GET #1, 1
	PRINT N$; P$
	CLOSE

### RANDOMIZE

> RANDOMIZE [*seed*]

Reseeds the random number generator (see [RND](func/#rnd)), so that the same *seed* always produces the same sequence of numbers.  Without a *seed*, the BIOS tick count is used (Microsoft BASIC would prompt for one instead).

### READ

> READ *variable*[,*variable*]...

Assigns the next [DATA](#data) item to each variable (or array element).  A numeric variable gets the item's numeric value (like [VAL](func/#val)), rounded if the variable is an integer.  Reading past the last item causes an "Out of DATA" error (error 4).

### REM

> REM *remark*  
> ' *remark*

Used for program remarks.  The rest of the line is not executed.  An apostrophe outside of quotes is the same as REM, and can follow other statements on the same line (eg, `POKE 106,0 'CLEAR KEYBOARD BUFFER`).

### RESTORE

> RESTORE [*line*]

Makes the first [DATA](#data) item the next item that [READ](#read) assigns, or with a *line* number, the first DATA item at or after that line (which must exist, or an "Undefined line number" error occurs).  Every program starts with RESTORE in effect.

### RESUME

> RESUME *label*

Ends the handling of a runtime error (see [ON ERROR](#on-error)) and continues at the specified label.  The handler can use [ERR](func/#err) and [ERL](func/#erl) to find out which error occurred, and where.  RESUME when no error is being handled is a "RESUME without error" error (20).

Unlike [GOTO](goto/), RESUME ends the handling of the error, so that the handler can catch the next one.  After a GOTO out of the handler, the program is still handling the error, so another error ends the program.

Microsoft BASIC's RESUME without a label (or with 0) and RESUME NEXT, which continue at the start of the statement with the error or at the statement after it, aren't supported.  BASIC-DOS compiles programs (see [BASIC Compilation](../external/command/#basic-compilation)), so when an error occurs, all it knows is where in a statement's compiled code the error occurred, not where that statement (or the next one) begins, and recording that for every statement would make every such program larger.  RESUME without a label is a syntax error.  Instead, give the line to continue at a label, and RESUME to it; a handler for errors in more than one place can use ERL to choose the label (eg, `IF ERL = 20 THEN RESUME 30`).

	ON ERROR GOTO 100
	OPEN "DATA.TXT" FOR INPUT AS #1
	10 IF E THEN PRINT "No DATA.TXT" : END
	...
	100 E = ERR : RESUME 10

### RETURN

> RETURN [*expression*]

Returns from a GOSUB subroutine, or ends a function block and returns the specified *expression*.  See [RETURN](return/).

### SWAP

> SWAP *variable1*,*variable2*

Exchanges the values of two variables (or array elements) of the same type.

### WHILE

> WHILE *expression*  
> *statement(s)*  
> WEND

Executes the statements up to the matching WEND repeatedly, as long as the *expression* is TRUE (non-zero).

	LET I = 1
	WHILE I < 100:PRINT I;:LET I = I * 2:WEND
	 1  2  4  8  16  32  64

### WRITE

> WRITE [#*n*,][*expression*[,*expression*]...]

Prints the values (or with #*n*, writes them to file *n*), separated by commas, with strings in quotes and numbers without leading or trailing spaces, and then ends the line, so that [INPUT #](#input) can read the values back (eg, `WRITE #1, "Smith, Jo", 42` writes `"Smith, Jo",42`).

{% include footer.html prev="BASIC-DOS Commands:../" next="DEF:def/" %}
