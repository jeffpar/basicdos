---
layout: sheet
title: BASIC-DOS Screen Commands
permalink: /docs/bdman/cmd/device/screen/
---

{% include header.html %}

Screen commands include:

- [CLS](#cls)
- [COLOR](#color)
- [ECHO](#echo)
- [LOCATE](#locate)
- [LPRINT](#lprint)
- [PRINT](#print)
- [PRINTF](#printf)
- [SCREEN](#screen)
- [VIEW PRINT](#view-print)
- [WIDTH](#width)

A console may occupy only part of the screen (see [Sessions](../../../intro/#sessions)).  Screen commands operate on the current session's console, and coordinates are relative to the console, not the screen.

When a BAS program that used a graphics mode ends (or is aborted), the video mode it started with is restored, along with the console's original size and border, even if the program returned to a text mode first (eg, DONKEY.BAS, whose SCREEN 0 leaves 40 columns); otherwise, text-mode changes (eg, WIDTH 40 or SCREEN 0,0) persist, as in Microsoft BASIC.

### CLS

> CLS

Clears the console using the background color and moves the cursor to the top left corner.  After [VIEW PRINT](#view-print), only the scrolling rows are cleared, and the cursor moves to the first one.  In a graphics mode, as in Microsoft BASIC, the center of the screen (or of the viewport; see [VIEW](../graphics/#view)) becomes the last point referenced (see [Graphics Commands](../graphics/)).  Outside a BAS program (eg, at the prompt), CLS also restores a console's border, if [WIDTH](#width) or [MODE](../../external/mode/) removed it (eg, `MODE CON:40` in a 40-column console).

### COLOR

> COLOR [*foreground*][,[*background*][,*border*]]

Sets the foreground (0-15), background (0-7), and border (0-255) colors of the console.  For blinking colors, use 16-31 for *foreground* and 128-255 for *border*; as in MSBASIC, a *background* of 8-15 is the same as 0-7 (it doesn't make the foreground blink).  Omitted values are unchanged (eg, `COLOR ,1`).

In SCREEN 1, the values are the background color (0-15) and palette (0 or 1) instead.  In SCREEN 13-19, *foreground* (0-15) is the color of text, and *background* (0-7) is the background color of the entire screen, not just of the text that follows.

The colors are:

| 0 Black | 4 Red | 8 Gray | 12 Light Red |
| 1 Blue | 5 Magenta | 9 Light Blue | 13 Light Magenta |
| 2 Green | 6 Brown | 10 Light Green | 14 Yellow |
| 3 Cyan | 7 White | 11 Light Cyan | 15 Bright White |

A VT100 terminal (see [CON](../../../cfg/#con)) has no colors, so it displays the attributes that a monochrome adapter displays for them instead: `COLOR 0,7` is reverse video, a *foreground* of 1 is underlined, 8-15 are bold, and 16-31 blink (eg, `COLOR 9` is bold and underlined, and `COLOR 7,0` is normal again).  A VT100 without the Advanced Video Option has only one of reverse video and underline (whichever its SET-UP cursor selects), which both settings display, and neither bold nor blink.  Other ANSI terminals are sent the colors, plus bold and blink.

### ECHO

> ECHO [ON\|OFF]

Controls the echo of lines in a BAT file.  While ECHO is ON, a BAT file echoes each line before running it, until ECHO OFF is used; a line beginning with `@`, after any spaces or tabs, is never echoed (eg, `@ECHO ON`), and neither are the lines of a [DEF](../../basic/def/) function block, since they run in the middle of an expression.  Echoed lines are displayed with a `@` in front (eg, `@REM Starting`), where PC DOS would display a prompt, but without the blank line that PC DOS displays before each prompt.  ECHO without ON or OFF displays the current setting.

Every BAT file run from the prompt (or by a startup command) starts with ECHO ON, as in PC DOS, so most BAT files begin with `@ECHO OFF`; the setting remains in effect when one BAT file runs another.  BAS files never echo their lines.  A `@` at the start of a command typed at the prompt is ignored, as in later versions of PC DOS.

### LOCATE

> LOCATE [*row*][,[*col*][,*cursor*]]

Moves the cursor to the specified *row* and *col* (starting at 1,1), and hides (0) or shows (1) the cursor.  Omitted values are unchanged.

As in MSBASIC, the cursor is hidden while a BAS program runs, but only once the program uses the screen (SCREEN, WIDTH, CLS, or LOCATE with a *row*, *col*, or a *cursor* of 0), so that programs that only print, such as the BAS utilities (eg, CHKDSK), leave the cursor visible, like any other program.  Once hidden, the cursor is shown during keyboard input (eg, INPUT) and while an external program that the BAS program starts is running, and then hidden again, until the program ends.  A cursor shown with LOCATE ,,1 stays visible until the next input ends.  Statements typed at the prompt and BAT files leave the cursor alone, where a cursor hidden with LOCATE ,,0 remains hidden until the next input.

On a serial console, a terminal is assumed to have 24 rows and 80 columns, its cursor is always visible, and the current row (see [CSRLIN](../../basic/func/#csrlin)) is the row that BASIC-DOS has calculated from everything written since the console started, so it's correct once the screen has been cleared (or has scrolled) and only until a program sends the terminal an escape sequence of its own.  A GENERIC terminal can't move its cursor, so LOCATE is an "Illegal function call" there.

So that programs written for a 25-row screen still run on a 24-row terminal, LOCATE also accepts row 25 there: the cursor waits on row 24, and whatever is printed is ignored until the next LOCATE (or until a line ends, which continues on row 24).

### PRINT

> PRINT [#*n*,][*expression*][*separator*][*expression*]...\
> PRINT USING *template*;[*number*][*separator*][*number*]...

Prints a series of values.  Each *separator* is a semicolon, which prints the next value immediately after the previous one, or a comma, which prints a tab; a space or tab between values works like a semicolon.  As in Microsoft BASIC, a separator can also begin the list or follow another separator (eg, `PRINT;"A"` or `PRINT X,,Y`).  Numbers are printed with a leading space (or minus sign) and a trailing space.  If the list ends with a semicolon or comma, the cursor remains on the same line; otherwise, PRINT moves to the next line.

With #*n*, PRINT writes the same output to file *n*, which must be open for OUTPUT or APPEND, or be a device opened without FOR (see [OPEN](../../basic/#open)).  As in Microsoft BASIC, the space before the # is optional (eg, `PRINT#1,X`).  The # form isn't available on low memory systems.

	PRINT "A"; 1; "B", 2
	A 1 B	 2

On the PC's display, a character printed in the last column of the last row doesn't scroll the screen until something else is printed after it (or the line ends), and if the cursor is moved first (eg, with [LOCATE](#locate) or [CLS](#cls)), the screen doesn't scroll at all, so a program can fill the bottom row (eg, `LOCATE 25,1:PRINT STRING$(80,"-");`), as in IBM PC BASIC.  Until then, the cursor waits in the last column.

With USING, PRINT prints each number in a field of *template*, as in Microsoft BASIC, but only numeric fields are supported: a series of `#` (one for each digit position), with an optional period (the `#`s after it are decimal places), and a comma anywhere before the period to print commas between thousands (it counts as a position).  Any other character is printed as is.  The template is reused while numbers remain, and printing ends at the first field without a number.

	PRINT USING "Total: ###,###.## (## items)"; 12345.678, 12
	Total:  12,345.68 (12 items)

A template without a field is an "Illegal function call" (5) and a string value is a "Type mismatch" (13); a field can't be wider than 99 characters, and the output of one statement is limited to 255 characters ("String too long").  PRINT USING works by converting the template to a [PRINTF](#printf) format, so the differences listed in [How to replace PRINT USING](#how-to-replace-print-using) apply: a number that doesn't fit widens its field (without a leading `%`), halves round to the nearest even digit, and a number less than 1 is printed with a leading zero if there's room.  Fields for strings and the other numeric fields (`+`, `-`, `**`, `$$`, and `^^^^`) aren't supported (they print as is), and neither are PRINT #*n*, USING and LPRINT USING; use PRINTF USING for those.  PRINT USING isn't available on low memory systems.

On the PC's display, as in PC DOS, control characters other than BELL (7, which beeps), BACKSPACE (8), TAB (9), LINEFEED (10), and RETURN (13) are displayed as the PC's graphic characters (eg, `PRINT CHR$(14)` displays a musical note); unlike IBM PC BASIC, characters such as CHR$(12) and CHR$(28)-CHR$(31) don't clear the screen or move the cursor.  On a serial console, they're sent to the terminal as they are.

### PRINTF

> PRINTF [#*n*,]USING *format*;[*value*][*separator*][*value*]...

Prints the values using the C-style specifiers in *format*, as a simpler and more capable alternative to the PRINT USING of other BASICs.  Each `%` specifier takes the next value: `%d` or `%u` prints a number (`%x` in hexadecimal, and `%#d` with a leading space for positive numbers, like PRINT), `%f` prints a double (BASIC-style unless a precision is given), `%s` prints a string, and `%c` prints a character (from a number or the first character of a string).  Specifiers accept the `-` flag (left-justify), a width, and a precision (eg, `%5d`, `%-8.3s`, `%.2f`), and `%%` prints a percent sign.  A `,` flag, before or after the width, makes `%d`, `%u`, and `%f` print commas between thousands (eg, `%,d` prints 1234567 as `1,234,567`, and `%12,.2f` prints 1234.5 as `    1,234.50`); the width includes the commas.  Other specifiers print part of a number that holds a packed DOS date or time (eg, from a [DIR$](../../basic/func/#dir) entry): `%M`, `%D`, and `%Y` print a date's month, day, and year (`%X` prints the year with 2 digits), `%F` and `%W` print the names of its month and day of the week (eg, `%.3F` prints `Oct`), and `%H`, `%N`, and `%S` print a time's hour, minute, and second (`%G` prints a 12-hour hour, and `%A` prints `a` or `p`).  `%n` takes no value; it starts a new line (a carriage return and line feed).  Since the values carry their own types, size modifiers like `l` are unnecessary, and a value of the wrong type prints its specifier unchanged.  Each *separator* is a semicolon, comma, space, or tab (only *format* determines what's printed), and as with PRINT, the cursor moves to the next line unless the list ends with a semicolon or comma.  With #*n*, PRINTF writes the same output to file *n*, which must be open for OUTPUT or APPEND.

	PRINTF USING "%-6s|%5d|%.2f"; "abc", 42, 3.14159
	abc   |   42|3.14

Comma print zones aren't supported yet (commas currently print a tab).  [PRINT](#print) USING supports only numeric fields (`#`, comma, and period), since PRINTF USING covers the same needs (see below).

#### How to replace PRINT USING

The PRINT USING (and LPRINT USING) statement of other BASICs formats values with templates, such as `"###.##"`.  BASIC-DOS's PRINT USING supports the numeric fields made of `#`, comma, and period (see [PRINT](#print)); for anything else, convert the statement to PRINTF USING: replace each field of the template with the corresponding specifier:

| PRINT USING | PRINTF USING | Notes |
|-------------|--------------|-------|
| `!` | `%.1s` or `%c` | The first character of a string |
| `\  \` | `%-4.4s` | The first *n* characters of a string (here, 4), padded with spaces to *n* |
| `&` | `%s` | The entire string |
| `###` | `%3d` or `%3.0f` | A number, right-justified in a field as wide as the `#`s; `%d` for an integer, `%f` for a double |
| `###.##` | `%6.2f` | A double, with as many decimal places as `#`s after the point (the width includes the point) |
| `+###` or `###-` | None | PRINTF has no `+` flag; `%#d` prints a space before a positive integer, as PRINT does |
| `**###.##` | None | PRINTF can't fill with asterisks; `%06.2f` fills with zeros instead |
| `$$###.##` | `$%.2f` | A dollar sign right before the number (but without a fixed width); `$%7.2f` puts it at the start of the field instead |
| `#,###.##` | `%8,.2f` | The `,` flag prints commas between thousands, and the width includes them |
| `##.##^^^^` | `%f` | PRINTF has no exponential format, but `%f` without a precision prints very large or small numbers in exponential form (eg, `1E+20`), as PRINT does |
| `_` | Omit it | `_` prints the next character literally, which PRINTF does anyway (except `%`, which must be `%%`) |
| Other characters | Same | Literal text |

The other differences to watch for:

- **Repeating fields**: PRINT USING reuses its template for each value, but PRINTF USING uses each specifier once (and ignores extra values), so repeat the specifiers instead (eg, `PRINT USING "###";A;B;C` becomes `PRINTF USING "%3d%3d%3d";A;B;C`).
- **Types**: `%d` requires an integer and `%f` requires a double, and a value of the wrong type prints its specifier as-is.  Variables without a suffix are doubles in BAS files but integers in BAT files, and constants without a decimal point or exponent (eg, `42`) are integers (see [Variables and Types](../../../lang/#variables-and-types)), so use CINT or CDBL to convert a value when necessary (eg, `PRINTF USING "%3d";CINT(I)`).
- **Overflow**: when a number doesn't fit in its field, PRINT USING prints a `%` before it, but PRINTF simply widens the field.
- **Rounding**: PRINTF rounds a number that's exactly halfway to the nearest even digit (eg, `%.0f` prints 2.5 as 2), whereas PRINT USING rounds it up.

For example, the MORTGAGE.BAS sample (one of the PC DOS 1.00 BASIC samples, in the **BD\\SAMPLES** directory of the hard disk and release Disk 2) printed its amortization table with:

	2730 PRINT USING "### ";I;
	2740 PRINT USING "  ######.##";PF-AMORT(I,2);AMORT(I,2);AMORT(I,1)

and now prints it with:

	2730 PRINTF USING "%3.0f ";I;
	2740 PRINTF USING "  %9.2f  %9.2f  %9.2f";PF-AMORT(I,2);AMORT(I,2);AMORT(I,1)

### LPRINT

> LPRINT [*expression*][*separator*][*expression*]...

Prints like [PRINT](#print), but to the printer (PRN, which is the first parallel port, LPT1, unless [PRN=](../../../cfg/#prn) in BDSYS chooses another device).  If there's no PRN device (eg, the machine has no parallel port), a "Device unavailable" error occurs after the statement, and a printer can report "Device timeout" (eg, if it's offline), "Out of paper", or "Device fault"; [PRINT #](#print) to a printer (eg, a file opened as "PRN" or "LPT2") reports the same errors.  See also [LLIST](../../system/#llist) and [LPOS](../../basic/func/#lpos).  LPRINT USING isn't supported; to format output for the printer, open PRN as a file and use PRINTF #*n* (see [How to replace PRINT USING](#how-to-replace-print-using)).  LPRINT isn't available on low memory systems.

	LPRINT "Total:"; T

### SCREEN

> SCREEN [*mode*][,*burst*]

Sets the screen mode on a color adapter:

- 0: text
- 1: 320x200 graphics (4 colors)
- 2: 640x200 graphics (2 colors)

Those are Microsoft BASIC's modes.  A *mode* above 2 is the BIOS's number for a graphics mode, in decimal:

| Mode | BIOS mode | Pixels | Colors | Text | Adapter |
|---|---|---|---|---|---|
| 4 | 04h | 320x200 | 4 | 40x25 | CGA, EGA, or VGA (the same as SCREEN 1) |
| 5 | 05h | 320x200 | 4 | 40x25 | CGA, EGA, or VGA (the same as SCREEN 1,1) |
| 6 | 06h | 640x200 | 2 | 80x25 | CGA, EGA, or VGA (the same as SCREEN 2) |
| 13 | 0Dh | 320x200 | 16 | 40x25 | EGA or VGA |
| 14 | 0Eh | 640x200 | 16 | 80x25 | EGA or VGA |
| 16 | 10h | 640x350 | 16 | 80x25 | EGA with an Enhanced Color Display and more than 64K, or VGA |
| 18 | 12h | 640x480 | 16 | 80x30 | VGA |
| 19 | 13h | 320x200 | 256 | 40x25 | VGA |

Any other *mode*, or one that the display doesn't have, is an `Illegal function call`, so a program can find the best mode by trying them with [ON ERROR](../../basic/#on-error), and [MODE CON:](../../external/mode/#current-settings) prints the display's adapter.  These numbers aren't the ones that QuickBASIC and GW-BASIC use for some of the same modes (eg, their SCREEN 9 is SCREEN 16 here, and SCREEN 12 is SCREEN 18).

A *burst* of 0 disables color in mode 0, and a *burst* of 1 disables color in mode 1.  Changing the mode clears the screen and removes the console's border, if any, so the console occupies the entire screen; in a graphics mode, its center becomes the last point referenced, as after [CLS](#cls).  Text output (eg, PRINT) works in all modes.

While a console is in any mode other than its original mode (eg, a graphics mode, or 40 columns in an 80-column console), it uses the entire screen, so other consoles on the same display can't be seen, but they keep running: their screens are saved in memory, where their output continues, and when that console returns to its original mode (eg, when its BAS program ends, which restores the mode), their screens are displayed again, with everything they wrote meanwhile.  Switching the focus to one of them (eg, with Shift-Tab) displays them right away, and hides that console instead: its screen is saved, and its program keeps running and displaying there (eg, with graphics statements, PRINT, or POKE), until the focus returns to it, when its mode and screen are restored.  It can even change to another of the CGA's modes (SCREEN 1 or 2), or return to its original mode and end.  In SCREEN 13-19, whatever it displays waits until the focus returns instead.  So a program in a graphics mode can always be left, or ended from another console (see [KILL](../../system/#kill)).  Programs that aren't written in BASIC keep running, too, unless they use the BIOS to display something (or in real mode, write to video memory themselves, which changes the screen).  Meanwhile, a full-screen console can still change between 40 and 80 columns, but any other mode change in one of the other consoles (eg, to a graphics mode) waits until that console returns to its original mode, so only one console at a time can be in a graphics mode.  A POKE to video memory changes only the console's own screen, saved or not (see [DEF SEG](../../basic/#def-seg)).  If there isn't enough memory to save the screens, the other consoles are paused instead, and the focus can't leave that console: any output they produce waits until it returns to its original mode, and their earlier screen contents are not restored.

A change from one text mode to another (40 or 80 columns, with or without color) in a full-screen console is the exception, on any display but a Monochrome Display: only that console changes.  The other consoles keep running and keep their screen contents, and the display changes width whenever the focus moves to a console with a different width.  A console that shares the screen with others, a graphics mode, and more than 25 rows (see [WIDTH](#width)) still use the entire screen, as described above.

A mode change affects the entire screen, so a SCREEN statement that changes the mode in a console without the focus waits until the console gets the focus (eg, with Shift-Tab), unless the console was in a graphics mode when it lost the focus, as described above.

### VIEW PRINT

> VIEW PRINT [*top* TO *bottom*]

Limits scrolling to rows *top* through *bottom* (starting at 1), and moves the cursor to the first one: when output reaches the end of row *bottom*, only those rows scroll, and CLS clears only those rows, so the rows above and below them can hold headings or a status line.  VIEW PRINT alone makes every row a scrolling row again.

Unlike Microsoft BASIC, the cursor isn't confined to the scrolling rows: LOCATE can still move it to any row (eg, to update a status line), where output doesn't scroll (below the scrolling rows, the cursor simply stops on the console's last row).  The rows remain in effect until the next VIEW PRINT, even after the program ends, or until SCREEN or WIDTH changes the mode.

	CLS
	PRINT "Squares"
	VIEW PRINT 3 TO 10
	FOR I = 1 TO 100: PRINT I, I * I: NEXT
	VIEW PRINT

Rows outside the console are an "Illegal function call", as is VIEW PRINT on a GENERIC terminal; an ANSI or VT100 terminal needs at least two scrolling rows.  VIEW PRINT isn't available on low memory systems (see [Low Memory](../../../lang/#low-memory)).

### WIDTH

> WIDTH 40\|80\|132[,*rows*]  
> WIDTH *device*,*width*

Sets the number of columns in text mode (which clears the screen).  In a full-screen console, only that console changes (see [SCREEN](#screen)): other consoles are neither cleared nor paused, and the display changes width with the focus.  In a console that shares the screen with others, asking for the console's own width (eg, WIDTH 40 in a 40-column console) leaves the other consoles alone: the console is cleared and its border is removed, so the program has all the console's columns and rows, until [CLS](#cls) at the prompt restores the border (a program can restore it with WIDTH 80, which also clears the console).  In SCREEN 1, WIDTH 80 selects SCREEN 2, and in SCREEN 2, WIDTH 40 selects SCREEN 1.  In SCREEN 13-19, WIDTH returns to text.

*rows* sets the number of text rows as well: 25 on any display adapter, 43 on an EGA or VGA, or 50 or 60 on a VGA (eg, `WIDTH 80,43`).  If [MODE](../../external/mode/#fonts) has loaded a font for more rows, *rows* can be that font's, too (eg, `WIDTH 80,40` after `MODE CON:FONT=HOWARD LINES=40`); otherwise, more than 25 rows are displayed with the adapter's 8x8 font.  They're available in text mode only, and like any other mode change, they give the console the entire screen, without a border, until it returns to its original mode and 25 rows.  The rows are set (and the screen is cleared) even if the columns aren't changing, unless the console already has that many rows.  Without *rows*, WIDTH leaves the rows alone if the columns aren't changing; otherwise, as with SCREEN, the new mode has 25 rows.  Rows that the adapter doesn't support are an `Illegal function call`.  If a program that used a graphics mode ends with more than 25 rows, the mode it started with is restored with 25 rows.

WIDTH also works on a serial console whose terminal type is VT100 (see [CON](../../../cfg/#con)): a VT100 has no 40-column mode, so WIDTH 40 displays each row in double-width characters instead, starting when the row is first written to or the cursor is moved to it.  Other terminal types ignore WIDTH.

WIDTH 132 selects a VT100's 132-column mode, which no display adapter has (on a video console, it's an `Illegal function call`).  A VT100 with the Advanced Video Option still has 24 rows then; without it, a VT100 has only enough memory for 14 rows of 132 columns, so the console has 14 rows until WIDTH 80 or WIDTH 40 restores all 24.  BASIC-DOS asks the terminal which it is when the port is opened (and assumes 24 rows if a terminal doesn't answer).  Programs that ask for the console's size (eg, [VI](../../external/vi/), [MORE](../../external/more/), [HELP](../../external/help/), and `DIR /W`) use whatever the console has, and [SCREEN](#screen) 0 keeps the 132 columns.

With a *device* name (a string), `WIDTH "CON:",`*width* is the same as WIDTH *width*, and so is `"SCRN:"`, Microsoft BASIC's name for the screen.  For any other device (eg, `WIDTH "COM1:",255`), Microsoft BASIC sets the line width of the device's output (where 255 means lines are never broken), but BASIC-DOS never breaks a device's output into lines, so the *width* (1-255) is only checked, for compatibility.  WIDTH *device* isn't available on low memory systems (see [Low Memory](../../../lang/#low-memory)).

{% include footer.html prev="Mouse Commands:../mouse/" next="Graphics Commands:../graphics/" %}
