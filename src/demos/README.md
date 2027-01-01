## BASIC-DOS Demo Programs

These are the demo programs that come with BASIC-DOS.

| Program | Description |
|---------|-------------|
| [ATAXX](ataxx/) | A game of infection on a 7x7 board against the computer, on any console of 40 or more columns |
| [BATCH](batch/) | Small batch files, such as HELLO, the colorful greeting that many of the demos start with, and PIPES, which pipes commands together |
| [BROGUE](brogue/) | A dungeon game in the spirit of Rogue, with monsters to fight, shoot, or crush with the stones you push |
| [CLAUDE](claude/) | Asks Claude a question, through a modem on COM2 |
| [CLOCK](other/clock/) | A digital clock in large digits, from 1982 |
| [DALEKS](daleks/) | The classic chase, in one large room per level, with teleports and sonic screwdrivers |
| [DIR](dir/) | A DIR command written in BASIC, using the DIR$ function |
| [MBROT](mbrot/) | Graphs the Mandelbrot set in the best mode of a CGA, EGA, or VGA, and zooms in on any point you double-click |
| [PAINT](paint/) | Draws with a serial mouse, using MOUSE ON and the MOUSE function |
| [PRIMES](primes/) | Prints the primes below a limit, in the style of early BASIC programs |
| [SIEVE](sieve/) | The Eratosthenes Sieve benchmark from BYTE Magazine, September 1981 |
| [TETRIS](other/tetris/) | Tetris in GW-BASIC, on a 40-column screen |

These programs are in the **BD\\DEMOS** folder of the BASIC-DOS hard disk and of release Disk 2 (and the 1.44M diskette); the Tests diskette's copy of BD\\DEMOS doesn't have MBROT, for lack of room, or CLOCK and TETRIS, which are in the [other](https://github.com/jeffpar/basicdos/tree/main/src/demos/other) folder (along with PUBLIC.zip, whose `JIVE.EXE` is extracted into BD\\DEMOS on the hard disk only).

Each program here has a folder of its own (the batch files share one), with the program and a README with its details.

### Usage

HELP.TXT is for BASIC-DOS's own commands, so HELP has no entries for demos.  Instead, a demo prints its usage when it's given an argument it doesn't accept, which includes `/?` and `/HELP`, or when an argument's value isn't valid, and then ends with `END 1`:

    [A:\]CLAUDE /?
    Usage: CLAUDE [/N] [question]
      /N        starts a new conversation
      question  is asked (or type them at the prompt)

The first line starts with `Usage:` and has the same form as a HELP entry's, and each option after it has a line of its own, with its default value (if any) in parentheses.  Switches start with the current switch character.  A demo with no options (eg, DALEKS) prints just its name.

The programs written by others, or kept as they were published (SIEVE, CLOCK, and TETRIS), take no arguments and ignore any they're given.
