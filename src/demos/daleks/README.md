# DALEKS

[DALEKS.BAS](DALEKS.BAS) is the classic chase, in one large room per level, in the same style as [BROGUE](../brogue/) (which it used to be a part of).  The room fits the console, which needs 20 or more columns and 12 or more rows; on one narrower than 80 columns, the top row shows just the message, and the level moves to the bottom row, with the keys.

## Rules

Each level is one large room, with a door on one side, where you (`u`) come in, and a door on the opposite side, which is the way out.  Every time you move, each Dalek (`D`) moves a cell toward you; reach the way out before a Dalek reaches you, and you go on to the next level, which has more Daleks.  Daleks that move to the same cell, or onto a heap of scrap (`#`), become one.

## Keys

- The arrow keys move you, and `M` followed by two arrow keys moves you diagonally (two different arrows, in either order) or one cell (the same arrow twice).
- `T` teleports you to a random cell (maybe next to a Dalek).
- `Z` uses a sonic screwdriver, which destroys every Dalek next to you: you get one at each level, and keep the ones you don't use.
- `.` waits a turn, `R` starts the level over, and `Q` quits.
