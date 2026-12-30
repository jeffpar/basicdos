# MBROT

[MBROT.BAS](MBROT.BAS) graphs the Mandelbrot set in the best [SCREEN](../../../docs/bdman/cmd/device/screen/#screen) mode that the display has: SCREEN 18 (640x480) on a VGA, 16 (640x350) on an EGA (or 14, 640x200, if it has only 64K or an ordinary color display), all with 16 colors, or 1 (320x200, with 4 colors) on a CGA.  A monochrome display has none of them.  It also uses SCREEN 1 on a console of fewer than 80 columns, such as a window of the Session Manager, where any other mode would wait for the entire screen.  When the graph is finished, press any key to return to the prompt; Ctrl-C ends it sooner.

It's a BASIC version of [MBROT.C](../../tools/bd/demos/mbrot/mbrot.c), a C program from 1986, which is in **TOOLS\\DEMOS\\MBROT** on the hard disk (`MK` in **TOOLS\\DEMOS** builds it).  The C program can also save a graph in a file.

## Options

    MBROT [/X:x] [/Y:y] [/W:width] [/P:percent] [/R:ratio] [/M:limit] [/J:n]

`MBROT /?` lists them.

- `/X` and `/Y` set the center of the graph (-0.75 and 0 by default).
- `/W` sets its width (2.5 by default).
- `/P` sets the percentage of the screen that it uses (100 by default); a small graph is much faster.
- `/R` sets its height, as a fraction of its width (0.7 by default, which makes up for the shape of the pixels).
- `/M` sets the most iterations of each point (100 by default, where the C program's default is 1000).  A point that reaches the limit is black, and considered part of the set.
- `/J` sets how many iterations each color spans (1 by default).

For example, `MBROT /X:-.7465 /Y:.098 /W:.02 /M:200` looks closely at the edge of the set.

## How It Works

Each point (x,y) starts with a and b equal to 0, and replaces them with a²-b²+x and 2ab+y until a²+b² reaches 4, which shows that the point isn't in the set, or the limit is reached; the number of iterations picks the point's color.  The points in the two largest parts of the set (the cardioid, and the disk to its left) would all reach the limit, but both shapes have simple formulas, so MBROT checks those first.

When the graph is wide enough (1.25 or more, using the entire screen, or 0.625 or more in SCREEN 1), the calculations use integers, in units of 1/4096, which are 5 to 7 times faster than floating point on an 8088 or 80286 without a coprocessor.  A smaller graph needs more precision, so it uses floating point.  Even with integers, a full screen in SCREEN 1 takes several minutes on a PC AT, and longer on a PC, and SCREEN 18 has almost 5 times as many points, so `/P:25` (a quarter of the screen) is a good start.
