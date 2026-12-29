/*
 * BASIC-DOS Graphics Components Library Definitions
 *
 * @author Jeff Parsons <Jeff@pcjs.org>
 * @copyright (c) 2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * This file is part of BASIC-DOS, a pcjs.org retro-programming project
 *
 * GFX.DLL's functions, for C programs that run in protected mode (see GFX.ASM
 * for what each one does).  A program's .DEF file imports the ones that it
 * calls, by ordinal:
 *
 *      IMPORTS
 *              GFXFILL=GFX.2
 *              GFXTEXT=GFX.3
 *              GFXPOINT=GFX.7
 *              GFXQUERY=GFX.8
 *              GFXMODE=GFX.9
 *              GFXPLOT=GFX.10
 *              GFXCOLOR=GFX.11
 *
 * A program with the NE loader stub (see TOOLS\STUB) also runs in real mode,
 * where there are no libraries, so it must not call any of these there.
 */

#define GFX_NONE        (-1)    /* returned if there's no (such) mode */
#define GFX_CURRENT     (-1)    /* GfxMode: don't change the mode */

/*
 * Every mode's number is the BIOS's (and BASIC's SCREEN has the same numbers).
 */
#define GFX_CGA4        0x04    /* 320x200, 4 colors */
#define GFX_CGA2        0x06    /* 640x200, 2 colors */
#define GFX_EGA320      0x0D    /* 320x200, 16 colors */
#define GFX_EGA200      0x0E    /* 640x200, 16 colors */
#define GFX_EGA         0x10    /* 640x350, 16 colors */
#define GFX_VGA         0x12    /* 640x480, 16 colors */
#define GFX_VGA256      0x13    /* 320x200, 256 colors */

#define GFX_TEXT        0       /* GfxQuery's types */
#define GFX_GRAPHICS    1

/*
 * GfxQuery (type, width, height, colors) returns the number of a mode that the
 * program's console has, or GFX_NONE, without setting it.  The width and
 * height are in characters for GFX_TEXT, or pixels for GFX_GRAPHICS, and any
 * value that's 0 doesn't matter; if more than one mode fits, it's the one with
 * the most pixels.  A text mode with more than 25 rows has them in its high
 * byte.
 *
 * GfxMode sets a mode, and returns it (a program sets the mode that it started
 * with before it ends).  Then GfxFill (x, y, width, height, color) and GfxPlot
 * (x, y, color) draw in it, and with 16 colors, GfxColor gives a color one of
 * an EGA's 64 values.  The rest need 16 colors and a width of 640: GfxPoint
 * returns the color at x and y, and after GfxInit loads the font, GfxText
 * draws a string at x and y in one color on another (or none, if it's -1).
 */
int  far pascal GfxInit(void);
int  far pascal GfxQuery(int, int, int, int);
int  far pascal GfxMode(int);
void far pascal GfxFill(int, int, int, int, int);
void far pascal GfxPlot(int, int, int);
int  far pascal GfxPoint(int, int);
void far pascal GfxColor(int, int);
void far pascal GfxText(int, int, char far *, int, int);
