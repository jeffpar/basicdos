---
layout: sheet
title: MODE
permalink: /docs/bdman/cmd/external/mode/
---

{% include header.html %}

> MODE [*video options*\|*serial port options*\|*parallel port options*\|*sound options*]

Sets the display (its mode or its font), a serial port, or a printer, or plays or stops a sound.  Any other argument, or none at all, is a [usage error](../../#usage-errors).

### Video Options

> MODE 40\|80\|132\|BW40\|BW80\|CO40\|CO80\|MONO[,*rows*] [FONT=*id*\|*file*\|ROM]  
> MODE CON: [COLS=*columns*] [LINES=*rows*] [FONT=*id*\|*file*\|ROM]

The first form sets the display to 40 or 80 columns.  BW turns color off, as `SCREEN 0,0` does, and CO turns it on; neither can be used on a Monochrome Display Adapter (MDA).  `MODE MONO` selects the MDA's 80 columns, and can't be used on anything else, whereas `MODE 80` works on any adapter.  `MODE 132` selects 132 columns, which only a console on a VT100 terminal has (with 24 rows if the terminal has the Advanced Video Option, or 14 rows if not).  The display is always cleared, with the default colors (white on black), even if its mode doesn't change (eg, `MODE CO80` on a display that's already in 80-column color mode), whereas SCREEN and WIDTH do nothing then.

In a console that shares the screen with others (eg, one of two 40-column consoles side by side), `MODE 40` (or `BW40` or `CO40`) leaves the other consoles alone: the console is cleared and loses its border, so programs can use all of its columns and rows.  [CLS](../../device/screen/#cls) at the prompt restores the border.

*rows* is the number of rows, which depends on the display adapter:

| Adapter | Columns | Rows |
|---|---|---|
| MDA | 80 | 25 |
| CGA | 40 or 80 | 25 |
| EGA | 40 or 80 | 25 or 43 |
| VGA | 40 or 80 | 25, 43, or 50 |
| VT100 terminal | 40, 80, or 132 | 24 (14 with 132 columns and no Advanced Video Option) |

For example, `MODE CO80,43` selects 80 columns and 43 rows, and `MODE 80,25` returns to 25 rows.  Without *rows*, the rows change only if the columns or color do (to 25).  With a [font](#fonts), *rows* can be any number from 25 to 50 (eg, `MODE CO80,40 FONT=HOWARD`), and the font's own rows can be used as long as it's loaded (eg, `MODE CO80,40` again).  A number outside that range is a [usage error](../../#usage-errors), and a combination that neither the adapter nor the font supports (eg, `MODE 80,50` on an EGA, or `MODE 40` or `MODE CO80` on an MDA, or `MODE MONO` on anything else) displays `Illegal function call`.  See [WIDTH](../../device/screen/#width), which MODE uses, for details.

On a machine with both an MDA and a color adapter, MODE sets only the display that its console is on; unlike the MODE command of PC DOS, it doesn't switch to the other one (eg, with `MODE MONO` or `MODE CO80`).  Both displays can be used at once, and `START /A:MDA COMMAND` or `START /A:CGA COMMAND` starts a session on either one (see [START](../../system/#start)).

The second form, like the MODE command of DOS 4.0 and later, sets any of the console's columns (40, 80, or 132), rows, and [font](#fonts), in any order.  It differs from the first form in what it leaves alone: options that are omitted don't change, and neither does color (eg, `MODE CON: LINES=50` selects 50 rows with the current number of columns).  If the columns or rows are set, the display is cleared, as above.  *rows* can be any number from 25 to 50 with a font, but otherwise it must be one that the adapter (or the font already loaded) has; anything else is a usage error or an `Illegal function call`.

#### Fonts

`FONT=`, in either form, loads the characters of an EGA or VGA from a font file, in place of the adapter's own font.  Each font is named *idhh*.FNT, where *id* is up to 6 characters and *hh* is its height (the lines in each character, all of which are 8 pixels wide), and *id* alone chooses the best height for the rows.  For example:

- `MODE CON: FONT=HOWARD` loads HOWARD16.FNT on a VGA, or HOWARD14.FNT on an EGA
- `MODE CON: FONT=HOWARD LINES=40` loads HOWARD10.FNT on a VGA, for 40 rows, or HOWARD09.FNT on an EGA, for 38 rows
- `MODE CO80,40 FONT=HOWARD` does the same, in 80-column color mode
- `MODE CON: FONT=ROM` returns to the adapter's own font (and to 25 rows, unless there are 43 or 50)

With *rows* (or if the console already has more than 25), the font is the one that gives the closest number of rows; if two are equally close, it's the taller one.  These are the rows for each height:

| Height | 16 | 14 | 12 | 10 | 9 | 8 |
|---|---|---|---|---|---|---|
| EGA rows | | 25 | 29 | 35 | 38 | 43 |
| VGA rows | 25 | 28 | 33 | 40 | 44 | 50 (or 43, if *rows* is 43) |

These are the fonts in the BD\\FNT folder; the diskettes have only the first two *id*s (on Disk 2 of the [release diskettes](/disks/release/)), and the 20Mb hard disk of the [Hard Disk](/machines/demos/bd/hd/386/) demo has them all:

| *id* | Heights | Description |
|---|---|---|
| IBM | 8 | The IBM VGA's 8x8 font |
| OS2 | 14 | The font of OS/2 2.0's windowed sessions |
| HOWARD | 8, 9, 10, 12, 14, 16 | Thin strokes, designed to be easy to read |
| NEIL | 10, 12, 14, 16 | Like HOWARD, with thick strokes |
| HOLLY | 12, 14 | A smaller version of HOWARD |
| ALMA | 14 | A smaller version of NEIL |
| NEILEO | 14 | A variation of NEIL |
| ELITE | 14, 16 | Thin strokes with serifs, like a typewriter |
| OAKLEY, OAKLYB | 16 | Two sizes of a typographer's sans-serif design |
| ITALIC | 16 | Italic |
| OLDENG | 16 | Old English |
| LCD | 8 | Designed for the IBM PC Convertible's display |
| APL | 12, 16 | APL symbols |
| CP850L, HOW850 | 16 | Code page 850 (HOW850 is a version of HOWARD) |
| CP864 | 16 | Code page 864 (Arabic) |
| ARABIC, CYRILL | 16 | Arabic and Cyrillic letters, in place of some of the usual characters |

All but IBM and OS2 were created at IBM in the 1980s (see [BASIC-DOS Fonts](https://github.com/jeffpar/basicdos/tree/main/src/os/fonts)).  The fonts with other characters change only how characters look: BASIC-DOS has no code pages, so keys and uppercase conversions are the same.

An *id* or file without a drive or path is in the BD\\FNT folder of the system drive (the drive that COMMAND.COM was loaded from); either one can have a path, which needs quotes if it has a drive, since the colon would otherwise [end the command](../../../intro/#typing-commands) (eg, `MODE CON: FONT="B:\BD\FNT\OS2"`, with release Disk 2 in drive B:).  A name with an extension is a file (eg, `FONT=HOWARD12.FNT`), which sets the rows that its height gives if *rows* is more than 25.

A font for 25 rows applies to every console on the adapter, and it replaces the adapter's font again after every change to a 25-row text mode, until another font is loaded (a graphics mode, or 43 or 50 rows, uses the adapter's own fonts).  If it has fewer lines than the adapter's characters (14 on an EGA, 16 on a VGA), it gets blank lines above and below each character, except that the line-drawing and block characters (B0h-DFh) repeat their top and bottom lines, so they still connect.

A font for more rows applies only to a console with those rows, which has the entire screen; consoles with 25 rows use the adapter's own font meanwhile.  The font also stays until another is loaded, so if it's for 40 rows, `WIDTH 80,40` uses it again after `MODE 80,25`.  There's only one font at a time, so loading one in another console replaces it.

A font file holds the lines of all 256 characters, one byte per line, so its length is 256 times its height (eg, 3584 bytes for a height of 14).  A file that isn't a font (eg, an empty file, or one whose length isn't a multiple of 256), a font with more lines than the adapter's characters (or fewer than 8, for more than 25 rows), or a console on any other adapter (or a machine with 64K or less, which has only one console) displays `Illegal function call`, and a file that can't be found (or an *id* with no fonts) displays `Unable to find` and its name.

### Serial Port Options

> MODE COM*n*:*baud*[,*parity*[,*data*[,*stop*]]]  
> MODE COM*n*: BAUD=*baud* [PARITY=*parity*] [DATA=*data*] [STOP=*stop*]

Sets a serial port's parameters, with the same values in either form:

- *baud* is the baud rate, from 110 to 19200; two digits abbreviate a rate (eg, 96 for 9600, 19 for 19200, or 11 for 110)
- *parity* is N, O, or E; the default is N
- *data* is the number of data bits, 7 or 8; the default is 8
- *stop* is the number of stop bits, 1 or 2; the default is 1

For example, `MODE COM1:96` is the same as `MODE COM1:9600,N,8,1` and `MODE COM1: BAUD=9600`.  Parameters that are omitted get their defaults, not the port's current settings.

The second form, like the MODE command of DOS 4.0 and later, takes its options in any order, once each (the defaults in DOS were even parity and 7 data bits).  Any other value or option is a [usage error](../../#usage-errors), including DOS's retry options (`RETRY=`, or `,P` after *stop*), and a port that doesn't exist displays a message like `Unable to find COM4:`.

A serial port is set by opening it with its parameters and an input buffer length of 0 (see [COM](../../../cfg/#con)), which initializes the port and releases it again, so a port that's already open (eg, the console) isn't changed.

### Parallel Port Options

> MODE LPT*n*:[*cols*][,*lines*]  
> MODE LPT*n*: [COLS=*cols*] [LINES=*lines*]

Sends an IBM/Epson printer on a parallel port its print codes:

- *cols* is 132 for condensed print, or 80 for normal print
- *lines* is 8 or 6 lines per inch (not the number of rows, as it is for `CON:`)

A value that's omitted sends nothing for that setting (eg, `MODE LPT1:,8` or `MODE LPT1: LINES=8` sets only the lines per inch), but there must be at least one.  As with a serial port, the options of the second form can be in any order, and any other value or option is a [usage error](../../#usage-errors).

### Sound Options

> MODE SOUND *frequency*[,*duration*]  
> MODE SOUND OFF

The first form plays a tone of *frequency* (37-32767 Hz) on the speaker for *duration* clock ticks (1-65535, 18.2 per second), or without a *duration*, for 65535 ticks (about an hour), and returns at once, as [SOUND](../../device/sound/#sound) does.  The tone belongs to the console it was started from, so it also stops when CTRL-C ends a program there, or when that console's session ends.

`MODE SOUND OFF` stops the current sound, whichever session started it (eg, a tone left playing by a program in another session).  Any other value is a [usage error](../../#usage-errors).

Source: [MODE.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/MODE.BAS)

{% include footer.html prev="LS:../ls/" next="MORE:../more/" %}
