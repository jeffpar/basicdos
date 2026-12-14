---
layout: sheet
title: MODE
permalink: /docs/bdman/cmd/external/mode/
---

{% include header.html %}

> MODE [*video options*\|*serial port options*\|*parallel port options*\|*sound options*]

Sets the display (its mode or its font), a serial port, or a printer, or plays or stops a sound.  Any other argument, or none at all, is a [usage error](../../#usage-errors).

### Video Options

> MODE 40\|80\|132\|BW40\|BW80\|CO40\|CO80[,*rows*]  
> MODE FONT [*file*|*id*]

The first form sets the display to 40 or 80 columns.  BW turns color off, as `SCREEN 0,0` does, and CO turns it on.  `MODE 132` selects 132 columns, which only a console on a VT100 terminal has (with 24 rows if the terminal has the Advanced Video Option, or 14 rows if not).  The display is always cleared, with the default colors (white on black), even if its mode doesn't change (eg, `MODE CO80` on a display that's already in 80-column color mode), whereas SCREEN and WIDTH do nothing then.

In a console that shares the screen with others (eg, one of two 40-column consoles side by side), `MODE 40` (or `BW40` or `CO40`) leaves the other consoles alone: the console is cleared and loses its border, so programs can use all of its columns and rows.  [CLS](../../device/screen/#cls) at the prompt restores the border.

*rows* is the number of rows, which depends on the display adapter:

| Adapter | Columns | Rows |
|---|---|---|
| MDA | 80 | 25 |
| CGA | 40 or 80 | 25 |
| EGA | 40 or 80 | 25 or 43 |
| VGA | 40 or 80 | 25, 43, or 50 |
| VT100 terminal | 40, 80, or 132 | 24 (14 with 132 columns and no Advanced Video Option) |

For example, `MODE CO80,43` selects 80 columns and 43 rows, and `MODE 80,25` returns to 25 rows.  Without *rows*, the rows change only if the columns or color do (to 25).  Any other number of rows is a [usage error](../../#usage-errors), and a combination that the adapter doesn't support (eg, `MODE 80,50` on an EGA, or `MODE 40` on an MDA) displays `Illegal function call`.  See [WIDTH](../../device/screen/#width), which MODE uses, for details.

#### Fonts

`MODE FONT` loads the characters of an EGA or VGA from *file*, in place of the adapter's own font.  A *file* without a drive or path is in the EXT\\FNT folder of the system drive (the drive that COMMAND.COM was loaded from; the release diskettes have it on Disk 2, so from Disk 1, use `MODE FONT B:\EXT\FNT\OS2-0814.FNT`), where each font is named *id*-*wwhh*.FNT, with its character width (*ww*) and height (*hh*).  A name without a drive, path, or extension is an *id*, which loads the best of that folder's *id* fonts: the one with the most lines that the adapter accepts.  For example, `MODE FONT OS2` loads OS2-0814.FNT, the font that OS/2 2.0's windowed sessions use (as `MODE FONT OS2-0814.FNT` does), `MODE FONT IBM` loads IBM-0808.FNT, the IBM VGA's 8x8 font (which the Session Manager uses for its text), and `MODE FONT` alone returns to the adapter's own font.

The font stays until then: it applies to every console on the adapter, and it replaces the adapter's font again after every change to a 25-row text mode (a graphics mode, or 43 or 50 rows, uses the adapter's own fonts).  A font file holds the lines of all 256 characters, one byte per line, so its length is 256 times the lines per character (eg, 3584 bytes for OS2-0814.FNT's 14 lines).  A font with fewer lines than the adapter's characters (14 on an EGA, 16 on a VGA) gets blank lines above and below each character, except that the line-drawing and block characters (B0h-DFh) repeat their top and bottom lines, so they still connect.

A file that isn't a font (eg, an empty file, or one whose length isn't a multiple of 256), a font with more lines than the adapter's characters, or a console on any other adapter (or a machine with 64K or less, which has only one console) displays `Illegal function call`, and a file that can't be found (or an *id* with no fonts) displays `Unable to find` and its name.  An *id* displays `Illegal function call` only if the adapter accepts none of its fonts.

### Serial Port Options

> MODE COM*n*:*baud*[,*parity*[,*data*[,*stop*]]]

Sets a serial port's parameters:

- *baud* is the baud rate, from 110 to 19200; two digits abbreviate a rate (eg, 96 for 9600, 19 for 19200, or 11 for 110)
- *parity* is N, O, or E; the default is N
- *data* is the number of data bits; the default is 8
- *stop* is the number of stop bits; the default is 1

For example, `MODE COM1:96` is the same as `MODE COM1:9600,N,8,1`.

A serial port is set by opening it with its parameters and an input buffer length of 0 (see [COM](../../../cfg/#con)), which initializes the port and releases it again, so a port that's already open (eg, the console) isn't changed.

### Parallel Port Options

> MODE LPT*n*:[*cols*][,*lines*]

Sends an IBM/Epson printer on a parallel port its print codes:

- *cols* is 132 for condensed print, or 80 for normal print
- *lines* is 8 or 6 lines per inch

Any other value, or a value that's omitted, sends nothing for that setting (eg, `MODE LPT1:,8` sets only the lines per inch).

### Sound Options

> MODE SOUND *frequency*[,*duration*]  
> MODE SOUND OFF

The first form plays a tone of *frequency* (37-32767 Hz) on the speaker for *duration* clock ticks (1-65535, 18.2 per second), or without a *duration*, for 65535 ticks (about an hour), and returns at once, as [SOUND](../../device/sound/#sound) does.  The tone belongs to the console it was started from, so it also stops when CTRL-C ends a program there, or when that console's session ends.

`MODE SOUND OFF` stops the current sound, whichever session started it (eg, a tone left playing by a program in another session).  Any other value is a [usage error](../../#usage-errors).

Source: [MODE.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/MODE.BAS)

{% include footer.html prev="LS:../ls/" next="MORE:../more/" %}
