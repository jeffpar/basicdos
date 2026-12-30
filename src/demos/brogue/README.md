# BROGUE

[BROGUE.BAS](BROGUE.BAS) is a dungeon crawl in the spirit of Rogue: levels of rooms joined by hallways, full of stones that roll when they're pushed, monsters to fight, shoot, or crush, and food, armor, and bows to find. Rooms and hallways appear as they're explored, and some are dark. It's a start, to which other elements of Rogue (eg, scrolls and potions) can be added. (The Daleks it used to have are now in [DALEKS](../daleks/), the classic chase in one room.) This file records the rules, how maps are made, how multiplayer works, and an example level. The drawings use the Unicode versions of the PC characters that the game prints.

Most of BROGUE is written as [function blocks](../../../docs/bdman/cmd/basic/def/) with `LOCAL` variables (eg, `MONTURN(MI)` takes a monster's turn, and `SHOOT(X0, Y0, DX, DY)` sends an arrow or fireball), defined before the main program, each before the functions that call it.  Compared to the same program written with `GOSUB` routines and global variables, it plays the same game, runs 4-11% faster, and uses about 4.5K more memory (mostly for the code that passes parameters and sets up each call's local variables).

## Rules

- A level is 2 to 4 rooms joined in a single path by hallways. The player (`u`) starts on the stairs up (`<`) in the first room, and the stairs down (`>`) are in the last room. Stepping on `>` starts the next level.
- The player moves one cell in any of 8 directions: an arrow key moves left, right, up, or down (on a VT100 too), and `M` followed by two arrow keys moves diagonally between them (eg, Up and Left, in either order, moves up and to the left). The same arrow key twice moves one cell that way, and opposite arrow keys don't move; a key that isn't an arrow key ends the move without moving. `.` waits a turn.
- Walking into a stone (`O`) pushes it. It rolls one cell per clock tick until the next cell is anything but floor, and the player doesn't move. A stone that can't move at all isn't pushed. A stone that rolls into a monster on the floor crushes it and rolls on (a monster in a doorway or hallway stops it).
- Bricks (`▒`) never move.
- Every move, push, fight, wait, or shot is a turn, and then every monster that's awake takes its turn. A move into a wall isn't a turn.
- `R` restarts the level (the same map), `N` makes a new map at the same level, and `Q` quits. Both `R` and `N` start the level with the strength, armor, bow, and arrows the player had when it arrived. `?` displays the keys and symbols in a box over the map, until a key is pressed.
- The top row shows what happened in the turn (eg, `The rat dies.`), with the level at the right, and the bottom row shows the player's strength, armor, and arrows, with a hint about the keys at the right: `Press ? for help`, or what a key needs next (eg, `Press two arrow keys...` after `M`, or `Fire which way?` after `F`), or, when the player dies, the keys that start over.
- In [multiplayer](#multiplayer), a stone that another player pushes into you squashes you.

### Monsters

| Monster | Strength | A hit takes | Notes |
|---|---|---|---|
| `R` rat | 2 | 1 | |
| `I` imp | 3 | 1 | Throws fireballs (`*`), which take 1-3 |
| `G` goblin | 5 | 1-3 | |
| `T` troll | 9 | 1-4 | Takes a turn only every other turn |

- A monster has 1 more strength for every 4 levels. Level *n* has the first *n* + 1 kinds (all 4 from level 3 on).
- A monster wakes up when the player enters its room or hallway, or when something hits it, and from then on it chases the player, even out of its room. Each turn, a monster next to the player fights it (and hits 2 times in 3); otherwise, it moves a cell toward the player: diagonally if it can, or else across or up and down, onto floor or blank cells only. Monsters don't push stones, pick up items, or take the stairs, so a stone in the way of one stops it.
- An imp in line with the player (in the same row or column, or on a diagonal) throws a fireball half the time instead of moving. A fireball flies one cell per clock tick through floor and blank cells, so anything else (a stone, a brick, a wall, or an item) stops it, and if it hits another monster first, that monster takes the blow.
- The player fights a monster by walking into it, and hits 3 times in 4, taking 1-3 of the monster's strength. A monster dies when it has no strength left.

### The player and items

- The player starts with 20 strength (`Str` on the bottom row), the most it can have. A hit takes strength away, and the player dies when it has none left; then `R` retries the level, `N` starts a new game at level 1, and `Q` quits.
- Walking onto an item picks it up. Food (`%`) gives back 10 strength.
- Armor (`]`) makes the player a `U`, and it's good for 5-10 blows (`Armor` on the bottom row): each one takes half as much strength (rounded down), and uses up one of them. When none are left, the armor falls apart. More armor adds its blows to the ones left.
- The first bow (`)`) comes with 3-5 arrows, and every one after it brings 3-5 more (`Arrows` on the bottom row). `F`, followed by an arrow key (or `M` and two arrow keys), fires an arrow in that direction: it flies like a fireball, and a monster that it hits loses 2-4 strength. An arrow is used up whether it hits or not.
- Every room and hallway is hidden until the player first enters it (a room at its door or stairs, and a hallway at its first cell past the door). Then a lit one is displayed whole, and a dark one shows its walls, but only the cells inside them that are next to the player, so its monsters and items appear only when the player is close to them. A cell next to the player is always shown, so the player can see into a room or hallway from its doorway.

## Symbols

| Game | Here | Meaning |
|---|---|---|
| `CHR$(196)`, `CHR$(179)`, and the corners | `─` `│` `┌` `┐` `└` `┘` | Walls |
| `CHR$(177)` | `▒` | Brick |
| blank | blank | A door, or the inside of a hallway |
| `.` | `.` | Floor |
| `O` | `O` | Stone |
| `<` `>` | `<` `>` | Stairs up and down |
| `u` `U` | `u` `U` | Player (`U` with armor) |
| `R` `I` `G` `T` | the same | Monsters |
| `%` `]` `)` | the same | Food, armor, and a bow |
| `*` | `*` | A fireball |
| `-` `\|` `/` `\` | the same | An arrow |
| `1`-`9`, `A`-`W` | the same | Other players (in multiplayer) |

A VT100 console shows the same line-drawing characters, with a checkerboard for the bricks.

Each cell of the map is every other column of the screen (1, 3, ..., 79), so a cell is about as wide as it is tall, and a diagonal move looks diagonal.  The map is 80 columns by 22 rows, with the message row above it and the status row below it.  On a smaller console (down to 36 columns and 20 rows, eg, a 40x25 window of the [Session Manager](/machines/demos/bd/sm/)), the map scrolls to keep you in view, and the help is wrapped to fit; on one smaller than that, BROGUE says so and ends. The columns between cells are blank, except inside a wall or a row of bricks, so floor looks like `. . . .`.

A door is a gap in a wall with a corner on either side, turned outward. A hallway is drawn as two walls that join those corners, with nothing inside. The stairs sit in a wall with no corners, and the only way off the stairs up is into the room. Blank cells outside the walls can't be reached.

## Seeds

Every map is made from a 32-bit seed. The game passes the seed to `RANDOMIZE` and makes the map from the random numbers that follow, so a seed and a level always give the same map. Fights use the random numbers after those, so the same moves on a map always end the same way. `R` makes the map again from its seed. `N` and the stairs choose a new seed from the BIOS tick count (except for the stairs in [multiplayer](#multiplayer)).

When BROGUE ends, it clears the screen and prints the deepest level reached, the monsters killed, and the deaths, and it leaves the last map's seed (in hex) and level in `SEED$`:

```
Deepest level: 4  Monsters killed: 7  Deaths: 1
Run BROGUE SEED$ to try again
```

A program's variables are cleared when it runs, but the prompt replaces an argument that's a string variable with its value first, so `BROGUE SEED$` plays that map again (SEED$ lasts until the next program runs). `SEED$` alone prints it (eg, `8CF79C81 4`, or just the seed at level 1), and BROGUE accepts the seed and level as separate arguments too, so a map can be played again later:

```
BROGUE 8CF79C81
BROGUE 8CF79C81 4
```

The maps changed when the Daleks were taken out, so a seed from an earlier version makes a different map now.

## Multiplayer

`BROGUE /M` (with the current switch character) plays with every other `BROGUE /M` running in another session, for example in consoles that START opens. They talk through a named pipe, `PIPE:BROGUE`, which each one opens without FOR (as #2): every message goes whole to every other BROGUE that has the pipe open.

- Each message is 9 bytes, sent as one string and read with `INPUT$(9, #2)` when `LOC(2)` says one is waiting: the sender's session number plus 64 times the message's type, its seed (`MKL$`), its level, and 3 bytes that depend on the type:

  | Type | Meaning | Bytes 7-9 |
  |------|---------|-----------|
  | 0 | Position | The player's column and row (0 if it isn't playing a map), and the direction of the stone it just pushed (0 if none) |
  | 1 | Who's there? | The same as type 0; every BROGUE replies with its position |
  | 2 | Stones, please | The session asked, and the first stone wanted |
  | 3 | Stones | The session that asked, the next stone (0 if there are no more), and the number of bytes of stones that follow (2 for each) |
- A BROGUE that starts asks who's there and waits 2 seconds. The first reply that has a map gives it the seed and level to play; with no reply, it makes a map as usual, so the first BROGUE makes the map for the others.
- A BROGUE that joins another (by starting, or by taking the stairs or pressing `R` on a map that another player is already on, which it waits up to a second to hear about) makes the map from its seed and then asks that player for the map's stones, 2 bytes each (the column and the row). They come up to 40 at a time, since a pipe holds only 127 bytes; each group is asked for (up to 3 times, a second apart) only after the last one arrives, so none of them can be lost. They replace the map's own stones. A BROGUE that's starting then starts on a random floor cell of the first room that no other player is on (one that took the stairs, or pressed `R`, starts on the stairs up).
- Every BROGUE asks who's there again whenever it starts a map (including after `R`, `N`, or the stairs), and sends its position after every move and when it quits. Each one shows the other players that are on its own map (the same seed and level) by their session numbers (`1`-`9`, then `A`-`W`), except where a stone is.
- In multiplayer, the stairs choose the next seed from the current one (`RANDOMIZE SEED` followed by `RND%`), so players who take them play the same next map; `N` still chooses one from the tick count, so a player who presses it leaves the others.
- A player who pushes a stone sends the push's direction with its position, and every BROGUE on the same map pushes its own copy of that stone (the one next to that player, if it's still there) with the same rules, so it rolls the same way on every map. Players aren't on the map itself, so they don't stop a stone: one that rolls into a player squashes that player (on the player's own map, where the BROGUE then offers `R`, `N`, and `Q`), and rolls on.
- A map in multiplayer has no monsters or items (every player's would be different, since a player sees only its own fights), so there are no fights, but its rooms and stones are the same as in a game for one, and so are its dark rooms.
- While it waits for a key, a BROGUE checks `INKEY$` and `LOC(2)` in turn, and LOC lets the other sessions run whenever no message is waiting, so a waiting BROGUE doesn't slow down the others.
- A BROGUE that's stopped with CTRL-C sends no last message, so its player stays on the others' maps until they start a new one.

## How a level is made

- Level *n* has 2 or 3 rooms, plus one for every 2 levels, up to 4, placed in a 2x2 grid and joined in a path (along the top row, then back along the bottom).
- A room is 8-18 cells across by 5-9 down, walls included, with a door (or stairs) in each of two walls, 2 or more cells from the corners.
- Each room gets 1 or more tries at a row or column of 1-3 bricks (more in a larger room), and then a try at a stone for every 3 cells of floor. Each is placed only where every cell next to it is floor, so nothing touches a wall or anything else, and there's always a way around.
- Every cell of a room (walls included) or hallway is marked with its region (rooms are 1-4, and each hallway is 5-7, after the room it leaves), and the inside of a dark one with another mark, so the game knows what to hide and which region the player is in.
- Once every room and hallway is made, each room is dark 1 time in 10 at level 1, and 1 more time for each level after that, up to 7 in 10. It gets a chance at food (1 in 3), armor (1 in 7), and a bow (1 in 4), and then 1 or more monsters (up to 1 more for every 2 levels), except in the first room before level 3; each goes on a floor cell (any one of 3 random tries that's floor), and none at all in multiplayer. Then each hallway is dark as often as a room, and gets a monster 1 time in 4, in its middle. Since they come last, a seed's rooms and stones are the same as they were before there were monsters and items.

## Example level

Level 3 of seed 8CF79C81 (`BROGUE 8CF79C81 3`), as it starts, when only the first room has been entered:

```
Welcome tae this wee dungeon!                                           Level 3
      ┌─────────────────┐
      │ . . . . . . R . │
      u . . . O . . . . │
      │ . . . . . . O . │
      │ . O . ▒ . . . . │
      │ . . . ▒ . . O . └
      │ . O . ▒ . . . .
      │ % . . . . . . . ┌
      └─────────────────┘













Str 20(20)                                                     Press ? for help
```

The whole map (`M$`), as it would look with every room and hallway lit and entered: the first room has a rat (`R`) and some food (`%`), the first hallway a troll (`T`), the second room a rat, a goblin (`G`), and food, the third an imp (`I`), a troll, and food, and the last room two imps and some armor (`]`). The last room is dark, so even after it's entered, only its walls are shown, and what's next to the player.

```
      ┌─────────────────┐
      │ . . . . . . R . │
      < . . . O . . . . │
      │ . . . . . . O . │
      │ . O . ▒ . . . . │                     ┌─────────────────────────────┐
      │ . . . ▒ . . O . └─────────────────────┘ . . . % R . . . . . . . . . │
      │ . O . ▒ . . . .           T             . . O . G ▒▒▒ . . . . O . . │
      │ % . . . . . . . ┌─────────────────────┐ . . . . . . . . . . . . . . │
      └─────────────────┘                     └───────┐   ┌─────────────────┘
                                                      │   │
                                                      │   │
                                                      │   │
                                                      │   │
      ┌─────────>───────────┐                         │   │
      │ . . I . . . . . . . │                       ┌─┘   └───────────┐
      │ . . . . O ] . . . . │                       │ . . . . . . . . │
      │ . . O . . . O . . . └───────────────────────┘ . . O . . I . . │
      │ . . . I . . . . . .                           . . . . ▒▒▒▒▒ . │
      │ . O . . ▒ . . . ▒ . ┌───────────────────────┐ . . . . T . % . │
      │ . . . . . . . . . . │                       └─────────────────┘
      │ . . . . . . . . . . │
      └─────────────────────┘
```

## Not done yet

- Other elements of Rogue: scrolls, potions, rings, wands, other weapons and monsters, hunger, searching for hidden doors, and gaining experience.
- Arrows that can be picked up again, and monsters that throw other things or flee.
- Monsters and items in multiplayer, which would need every BROGUE on a map to agree on every fight.
- Rooms with 3 or 4 doors.
- No check that a stone can't be pushed where it blocks the only way on (`R` puts the stones back).
