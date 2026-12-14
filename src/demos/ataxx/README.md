# ATAXX

[ATAXX.BAS](ATAXX.BAS) is a game of infection on a 7x7 board against the computer, like the Palm Pilot's Ataxx.  The board is centered on the console, so it fits any console of 40 or more columns and 24 or more rows (eg, a 40-column PC display or a VT100).  It also fits a console of 30 or more columns and 23 or more rows (eg, a 40-column console with a border): then the score is on the board's top border, without the level, and messages are as wide as the console allows.

## Rules

You (solid pieces) and the computer (hollow pieces) start with two pieces each, in opposite corners.  A move is to an empty cell: a cell next to one of your pieces (in any of the 8 directions) grows a new piece there, and a cell 2 away (in the ring around those) jumps the piece there instead.  Either way, every one of the other player's pieces next to that cell becomes yours.  When the player whose turn it is can't move, the game ends, and the other player gets every empty cell; whoever has more pieces wins.

## Keys

- The arrow keys move the cursor, and `M` followed by two arrow keys moves it diagonally (two different arrows, in either order) or one cell (the same arrow twice).
- `Space` (or `Enter`) on an empty cell next to one of your pieces grows a piece there.  On one of your pieces, it picks that piece: the cells it can grow into are marked with a dot, and the cells it can jump to with 4 dots, and `Space` on one of those moves it there (`Space` on the piece again, or `Esc`, puts it back).
- `1`-`4` set the level (how many moves the computer looks ahead; it's 2 unless the command line gives one, eg, `ATAXX 3`).
- `N` starts a new game (the players take turns moving first), and `Q` quits.

## The computer opponent

The computer's moves come from SUCKS1.C, in [src/tools/dos/demos](https://github.com/jeffpar/basicdos/tree/main/src/tools/dos/demos), a solver for the same game; ATAXX.BAS's comments describe how its board and search work.
