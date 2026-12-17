---
layout: page
title: BASIC-DOS Software Demos
permalink: /src/demos/
---

Each BASIC-DOS software demo runs one of the programs that come with BASIC-DOS, on an IBM PC AT booting BASIC-DOS from its hard disk.  Click a program to run it.  For demos of the machines that BASIC-DOS runs on, and its consoles, sessions, and devices, see the [BASIC-DOS Demos](../../machines/demos/).

| Program | Description |
|---------|-------------|
| [ATAXX](ataxx/) | A game of infection on a 7x7 board against the computer, on any console of 40 or more columns |
| [BATCH](batch/) | Small batch files, such as HELLO, the colorful greeting that many of the demos start with, and PIPES, which pipes commands together |
| [BROGUE](brogue/) | A dungeon game in the spirit of Rogue, with monsters to fight, shoot, or crush with the stones you push |
| [CLAUDE](claude/) | Asks Claude a question, through a modem on COM2 |
| [CLOCK](other/clock/) | A digital clock in large digits, from 1982 |
| [DALEKS](daleks/) | The classic chase, in one large room per level, with teleports and sonic screwdrivers |
| [DIR](dir/) | A DIR command written in BASIC, using the DIR$ function |
| [PAINT](paint/) | Draws with a serial mouse, using MOUSE ON and the MOUSE function |
| [PRIMES](primes/) | Prints the primes below a limit, in the style of early BASIC programs |
| [SIEVE](sieve/) | The Eratosthenes Sieve benchmark from BYTE Magazine, September 1981 |
| [TETRIS](other/tetris/) | Tetris in GW-BASIC, on a 40-column screen |

These programs are in the **BD\\DEMOS** folder of the BASIC-DOS hard disk and of release Disk 2 (and the 1.44M diskette); the Tests diskette's copy of BD\\DEMOS doesn't have CLOCK and TETRIS, which are in the [other](https://github.com/jeffpar/basicdos/tree/main/src/demos/other) folder (along with PUBLIC.zip, whose files, such as `JIVE.EXE`, are extracted into BD\\DEMOS too).

Each program here has a folder of its own (the batch files share one), with the program, a README with its details, and the page (index.md) that runs it.
