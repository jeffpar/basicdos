## BASIC-DOS Fonts

This directory contains the fonts that [MODE](../../../docs/bdman/cmd/external/mode/#fonts) loads on an EGA or VGA (eg, `MODE CON: FONT=HOWARD LINES=40`), which are copied as-is to **BD\\FNT** on a BASIC-DOS disk: the 20Mb hard disk has all of them, and the diskettes (Disk 2 of the release diskettes) have only IBM and OS2 (see [disks.json](../../../disks/disks.json)).

A font file holds the lines of all 256 characters, in order, one byte per line (bit 7 is the leftmost pixel), so its length is 256 times the number of lines per character.  Each font is named *idhh*.FNT, where *id* (up to 6 characters) identifies the font, and *hh* is its height (every font is 8 pixels wide), so that `FONT=id` can choose the font whose height gives the closest number of rows.  Unless noted otherwise, the characters are code page 437's.

### IBM and OS/2

`IBM08.FNT` is the 8x8 font of the IBM VGA's BIOS (its 2,048 bytes at offset 378Dh of IBM-VGA.rom, dated 1986-10-27, in the PCjs repository's machines/pcx86/ibm/video/vga), which the [Session Manager](../sm/) draws its text with (it uses the VGA's ROM copy only if this file is missing).

`OS214.FNT` is the 8x14 font that OS/2 2.0 (the second pre-release, on the [OS/2 2.0](../../../machines/demos/os2/2.0/) demo's hard disk) uses for its windowed DOS and OS/2 sessions: the "System" font in **C:\OS2\DLL\DISPLAY.DLL** (its 8x8 font is the windows' "Small Font").  That font has the glyphs of OS/2's Universal Glyph List (383 of them, in code page 850's order, followed by the rest) rather than one code page's characters, so its characters were chosen with OS/2's own code page 437 table, in **C:\OS2\DLL\PMWIN.DLL**.

### HOWARD the FONT

All the other fonts come from *HOWARD the FONT*, version 3.61 (September 5, 1989), a package of display fonts, font managers, and utilities that Alan E. Beelitz of IBM in Austin, Texas, shared on IBM's internal conferencing system.  VileR described the package, and how some of its fonts also ended up in the ROMs of the PS/2 Models 25-286 and 30-286, in [Those Secret Fonts from the ISA-16 PS/2 Models (Again)](https://int10h.org/blog/2025/07/secret-fonts-isa16-ps2-again/), which links to the diskette image that these files were copied from ([howard361.zip](http://int10h.org/filez/howard361.zip)).

The descriptions below are based on the package's HOWARD.ANN, and the dates are the files' own.  The files are unchanged, except for the names noted.

| Font | Heights | Dates | Provenance |
|---|---|---|---|
| HOWARD | 8, 9, 10, 12, 14, 16 | 1989-03-27 to 1989-06-07 | Alan Beelitz's main font, designed for readability on IBM's displays, with single-dot strokes, and named after Howard W. Glueck, an IBM display engineer (HOWARD08 and HOWARD09 were HOWARD8 and HOWARD9); a version of HOWARD16 is in the PS/2 ROMs |
| NEIL | 10, 12, 14, 16 | 1989-05-09 to 1989-08-14 | Its double-dot companion, for reverse video, named after Dr. Neil D. Lubart, an IBM font expert (NEIL10 was derived from HOWARD10 by Mark Scott) |
| HOLLY | 12, 14 | 1989-05-09 | "Smaller" versions of HOWARD12 and HOWARD14 |
| ALMA | 14 | 1989-05-09 | A "smaller" version of NEIL14 |
| NEILEO | 14 | 1989-05-09 | NEIL14, modified by Leo Feret |
| ELITE | 14, 16 | 1989-09-01, 1988-12-12 | A thin font with serifs (ELITE14 was modified from ELITE16 by Frank Gallo); ELITE16 is also in the PS/2 ROMs |
| OAKLEY | 16 | 1986-07-29 | Designed by Richard Oakley, a professional typographer; also in the PS/2 ROMs |
| OAKLYB | 16 | 1986-06-13 | The same design, slightly "larger"; also in the PS/2 ROMs |
| ITALIC | 16 | 1988-12-13 | "For those with a different slant on life" |
| OLDENG | 16 | 1988-01-11 | Old English, "for those who enjoy supporting their optometrists" |
| LCD | 8 | 1987-12-11 | Designed by Janice Bradley for the IBM PC Convertible (was LCD8X8) |
| APL | 12, 16 | 1989-05-09, 1985-10-16 | APL symbols (APL12 was modified from HOWARD12 by George Smith) |
| HOW850 | 16 | 1989-06-07 | HOWARD16 for code page 850 (was HOWARD16.850) |
| CP850L | 16 | 1989-07-25 | Another code page 850 font, contributed by Ignacio Menendez |
| CP864 | 16 | 1989-08-19 | An Arabic font for code page 864, by Gordon Giddings (was ARABIC16.864) |
| ARABIC | 16 | 1989-08-10 | An Arabic font, without a standard code page |
| CYRILL | 16 | 1989-08-10 | A Cyrillic font, without a standard code page |

Two of the package's fonts aren't here, because they're the IBM VGA's own: BOCAPC16.FNT is the 8x16 font in its ROM (at offset 4EBAh of IBM-VGA.rom), and CGA16.FNT is IBM08.FNT with every line doubled.

The package is labeled "IBM Internal Use Only", and its only license statement grants IBM a non-exclusive, royalty-free license to the material, so these fonts aren't covered by BASIC-DOS's own [license](../../../LICENSE.txt).
