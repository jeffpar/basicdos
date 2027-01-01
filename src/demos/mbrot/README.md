# MBROT

[MBROT.BAS](MBROT.BAS) graphs the Mandelbrot set in the best [SCREEN](../../../docs/bdman/cmd/device/screen/#screen) mode that the display has: SCREEN 18 (640x480) on a VGA, 16 (640x350) on an EGA (or 14, 640x200, if it has only 64K or an ordinary color display), all with 16 colors, or 1 (320x200, with 4 colors) on a CGA.  A monochrome display has none of them.  It also uses SCREEN 1 on a console of fewer than 80 columns, such as a window of the Session Manager, where any other mode would wait for the entire screen.  When the graph is finished, press any key to return to the prompt; Esc (which MBROT checks for after each row) or Ctrl-C ends it sooner.  If there's a mouse, double-click on a point to [zoom in](#zooming-in) on it.

It's a BASIC version of [MBROT.C](../../tools/bd/demos/mbrot/mbrot.c), a C program from 1986, which is in **TOOLS\\DEMOS\\MBROT** on the hard disk (`MK` in **TOOLS\\DEMOS** builds it).  The two have the same prompts, and either can display or finish a graph that the other saved, but only MBROT.BAS uses the mouse.

## Prompts

By default, MBROT prints the type of display, and then asks for the name of a graph-file, the center of the graph, its width, the most iterations of each point, the percentage of the screen to use, and the graph's ratio (its height, as a fraction of its width).  Press Enter to use the default value; any value on the command line isn't asked for.  `MBROT /B` asks for nothing, and graphs the entire set.

A graph-file saves the number of iterations of every point, so that the graph can be displayed again without computing it.  If the file doesn't exist, MBROT asks whether to create it, and if it does, MBROT prints its values, waits for a key, and displays it.  If the file is incomplete (eg, because Esc or Ctrl-C ended MBROT), it computes the rest and adds it to the file.

## Zooming In

Double-click on any point with the left button, and MBROT starts a new graph with that point in the center, and half the width and height.  You don't have to wait for a graph to finish: MBROT checks for clicks after each row.  Since a row can take a while, there's no time limit: any two clicks in a row on the same point (within 3 pixels) are a double-click.  A single click does nothing, so clicking on a PCjs machine to capture the browser's pointer doesn't zoom.  The mouse pointer moves to the center, too, so double-clicking again without moving the mouse keeps zooming in on the same point.

The other values (eg, the limit and the percentage of the screen) stay the same, and a zoomed graph is never saved in the graph-file.  Zooming in while MBROT is creating a graph-file leaves the file incomplete, like Esc or Ctrl-C does, so MBROT can finish it later.

On the entire screen, the first zoom (or the first two, in SCREEN 1) still uses integers, but the rest use floating point, which is much slower (see [How It Works](#how-it-works)), so a small `/P` helps.  SCREEN 13 and 14 (`/G:3` and `/G:4`) have no mouse pointer, so you can't zoom in there.

## Options

    MBROT [graph-file] [/X:x] [/Y:y] [/W:width] [/P:percent] [/R:ratio] [/M:limit] [/J:n] [/G:mode] [/C[U]] [/B] [/N] [/S] [/T]

`MBROT /?` lists them.  The colon is optional.

- `/X` and `/Y` set the center of the graph (-0.75 and 0 by default).
- `/W` sets its width (2.5 by default).
- `/P` sets the percentage of the screen that it uses (100 by default); a small graph is much faster.
- `/R` sets its ratio (0.7 by default, which makes up for the shape of the pixels).
- `/M` sets the most iterations of each point (1000 by default).  A point that reaches the limit is black, and considered part of the set.
- `/J` sets how many iterations each color spans (1 by default).
- `/G` selects a mode: 1 to 6 are SCREEN 1, 2, 13, 14, 16, and 18.
- `/C` creates the graph-file; it's an error if the file exists, unless MBROT can ask whether to overwrite it.  `/CU` always replaces it.
- `/B` doesn't ask for any values.
- `/N` doesn't display the graph, so it works on any console (eg, to create a graph-file on a terminal).
- `/S` computes every point with floating point, without any of the shortcuts below, which is much slower.
- `/T` displays how long the graph took, and how many of its points were computed.

For example, `MBROT /B /X:-.7465 /Y:.098 /W:.02 /M:200` looks closely at the edge of the set.

MBROT sets ERRORLEVEL to 2 if there's a problem with the graph-file, and 3 if the display can't show the graph.

The C program has a few more options (`MBROT /H` lists them), such as `/K`, which selects the colors (BASIC has no PALETTE statement).

## How It Works

Each point (x,y) starts with a and b equal to 0, and replaces them with a²-b²+x and 2ab+y until a²+b² reaches 4, which shows that the point isn't in the set, or the limit is reached; the number of iterations picks the point's color.  Most of the time would go to points in the set, which always reach the limit, so both programs avoid as much of that work as they can:

- The two largest parts of the set (the cardioid, and the disk to its left) have simple formulas, so MBROT checks those first.
- If a and b return to an earlier pair of values, they'll repeat forever, so the point is in the set.  MBROT compares them with a pair that it replaces after 8, 16, 32, etc. iterations.  This applies only to integers (see below).
- MBROT computes every 4th point of a row.  If two of them match, and the points above them were all the same, too, it assumes that the points between them match; otherwise, it computes those, too.  A detail smaller than that can be missed, but `/S` computes every point.
- If the center is on the x axis (`/Y:0`), the bottom half of the graph is a mirror image of the top half.  (MBROT.BAS computes both halves when it's creating a graph-file.)
- It draws each run of points with the same color as a line, instead of drawing each point.  MBROT.BAS draws all of a row's lines at once, because the mouse pointer can't move (and if a line touches it, it's hidden) from the first LINE until MBROT checks the mouse again.

When the graph is wide enough (1.25 or more, using the entire screen, or 0.625 or more in SCREEN 1), the calculations use integers, in units of 1/4096, which are 5 to 7 times faster than floating point on an 8088 or 80286 without a coprocessor.  That moves the edge of the set slightly, so a few percent of the points get a different color than they do with `/S`.  A smaller graph needs more precision, so MBROT.BAS uses floating point; the C program uses 32-bit integers, in units of 2^-28, until the graph is too small for those, too.

These are the times, in seconds, to graph the entire set on the entire screen:

| Machine | Mode | Limit | MBROT.EXE | MBROT.BAS |
|---------|------|-------|-----------|-----------|
| PC XT | SCREEN 1 | 100 | 47 | 355 |
| PC AT | SCREEN 1 | 100 | 13 | 118 |
| PC AT | SCREEN 1 | 1000 | 18 | 186 |
| 80386 | SCREEN 18 | 100 | | 183 |
| 80386 | SCREEN 18 | 1000 | 26 | |

A close look at the edge of the set takes much longer, especially with floating point, so `/P:10` (a tenth of the screen) is a good start.
