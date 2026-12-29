	' BROGUE.BAS: a dungeon crawl in the spirit of Rogue
	'
	' Each level is a map of 2 to 4 rooms, joined in a path by hallways.
	' You (u) start on the stairs up (<) in the first room, and the stairs
	' down (>) are in the last.  The rooms are full of stones (O): walking
	' into one pushes it, and it rolls until something stops it, crushing
	' any monster that it rolls into.  Bricks never move.  Move with the
	' arrow keys, or M and two arrow keys: two different ones (in either
	' order) move diagonally between them, and the same one twice moves
	' that way.  . waits a turn, F fires an arrow (followed by a move's
	' keys, for its direction), R restarts the level, N makes a new map,
	' ? displays the keys and symbols, and Q quits.
	'
	' Monsters wake up when you enter their room (or hallway, where there
	' sometimes is one), and then chase you, a
	' cell for each of your turns; walk into one to fight it.  A rat (R),
	' goblin (G), or troll (T, strong but slow) fights hand to hand, and
	' an imp (I) also throws fireballs (*) whenever it's in line with you.
	' Stones stop monsters, fireballs, and arrows alike.  Your strength
	' (Str) goes down when you're hit, and you die when it runs out; food
	' (%) brings some of it back.  Armor (]) makes you U and halves every
	' blow, until it has taken as many blows as it's worth, and a bow ())
	' comes with arrows (and another one, with more arrows).  A room or
	' hallway appears when you first enter it, but a dark one shows only
	' its walls and what's next to you, and they're more common deeper
	' down.
	' R and N start the level with what you had when you arrived.
	'
	' Every map is made from a 32-bit seed (SEED) given to RANDOMIZE, so R
	' makes the same map again; only N and the stairs choose a new seed.
	' Fights use the random numbers after those, so the same moves on a
	' map always end the same way.  When BROGUE ends, it leaves the last
	' map's seed and level in SEED$ (eg, "36AF971E 4"), and prints the
	' deepest level (DL), the monsters killed (KT), and the deaths (DT).
	' To play that map again, run BROGUE SEED$ (variables are cleared when
	' a program runs, but an argument that's a string variable is
	' replaced at the prompt first).
	'
	' The map (M$) is on rows 2-23, between the message row and the status
	' row, so it fits a VT100 as well as a video display.  On a console
	' too small for all of it (SW columns and SH rows, which IOCTL &HD1
	' gets), the rows between those two show the part of the map that's
	' VW columns by VH rows from (VX,VY), and it scrolls when the player
	' comes near its edge (see FOLLOW).  A cell is every
	' other column (1, 3, ..., 79), so it's about as wide as it is tall;
	' every X here is a column, and a move across is 2 columns.  Walls (H$,
	' V$, and the corners) and bricks (P$) are the PC's line-drawing
	' characters, which a VT100 console displays with its own.  A door is
	' an opening in a wall with a corner on either side, turned outward, 2
	' or more cells from the room's corners, and a hallway is a path of
	' blank cells between two doors, with a wall on either side.
	'
	' The rooms and hallways are regions 1-4 (rooms) and 5-7 (hallways,
	' after the room each one leaves), and DK$ marks each region's cells
	' with its number ("1"-"7"), or the inside of a dark one (the cells
	' inside its walls, or the blank cells of a hallway) with a letter
	' ("a"-"g").  HC$ holds the marks of the cells that are hidden: every
	' letter, and the number of every region that the player hasn't been
	' in yet, so a lit region is displayed the first time the player
	' enters it, and a dark one shows its walls, but nothing inside them
	' that isn't next to the player.
	'
	' BROGUE /M plays with every other BROGUE /M running in another
	' session: each one displays the others' players (on its own map) as
	' their session numbers (1-9, then A-W).  The first one makes the map,
	' and the others play it, starting anywhere in its first room; the
	' stairs choose the next seed from the current one, so the players who
	' take them meet again.  A BROGUE that arrives at a map that another
	' one is playing (by starting, by the stairs, or with R) gets that
	' one's stones, and a stone that a player pushes rolls on every map,
	' squashing any other player in its way.  In multiplayer, a map has no
	' monsters or items (every player's would be different), so there are
	' no fights.
	'
	' BROGUE /M:host plays the same way with every other BROGUE /M:host on
	' the network, through the gateway's pipe server (port 5150; see
	' assets/js/net-gateway.js), so players on other machines join in,
	' too; each one takes the first number no other player has.
	'
	' Rooms are placed in a grid of 2x2: map rows 1-9 and 14-22, and
	' columns 3-37 and 45-79, so there are always 4 or more cells between
	' rooms in a row.  The rooms are numbered in a path through the grid
	' (along the top row, then back along the bottom row), so linking
	' each room to the next never crosses another room; the hallway from
	' the top row to the bottom row turns in a free row between them (G).
	'
	DEFINT A-Z
	DIM M$(23), DK$(23), X1(4), Y1(4), X2(4), Y2(4), RC(4), HX(4), HY(4)
	DIM EX(4), EY(4), LX(4), LY(4), OX(32), OY(32), HL$(30)
	' Monster n (of MK, up to 16) is type MT(n) (1-4, for the letters in
	' MC$), at (MX,MY) on a cell (MU) of floor or blank, from room MR, and
	' it has MH strength left; it's awake if MW is set, and dead if MX is 0
	DIM MX(16), MY(16), MT(16), MH(16), MU(16), MR(16), MW(16)
	DEF FNR(N) = RND% MOD N
	H$ = CHR$(196) : V$ = CHR$(179) : P$ = CHR$(177) : MC$ = "RIGT"
	HP$ = "Press ? for help"
	B$ = SPACE$(81) : C$ = CHR$(19) + CHR$(24) + CHR$(5) + CHR$(4)
	F$ = "" : FOR I = 1 TO 40 : F$ = F$ + ". " : NEXT
	' The corners on either side of a door, for each wall (W is 1-4 for
	' the left, bottom, top, and right walls, like the moves)
	Q$ = CHR$(217) + CHR$(191) + CHR$(191) + CHR$(218)
	Q$ = Q$ + CHR$(217) + CHR$(192) + CHR$(192) + CHR$(218)
	' The functions are defined before the lines that call them (and so
	' before the functions that call them), which is the order they're
	' compiled in.  Most of them work on the map's arrays and the player's
	' position (PX,PY) directly, and use LOCAL variables for everything
	' else, so a call changes only what it's meant to.
	'
	' Line numbers increase through the file.  A function's line numbers
	' are its own (only its GOTOs use them), and each function that needs
	' any has a hundred of its own (eg, MONTURN's are 210-290, where 290
	' is its last RETURN), so the main program's start at 1000, a hundred
	' for each part (eg, a turn is 1400-1450), and the multiplayer
	' subroutines' at 2000, a hundred for each.
	'
	' The name of monster type Z
	DEF MNAME$(Z)
	LOCAL K$
	K$ = MID$("rat   imp   goblintroll ", 6 * Z - 5, 6)
	RETURN LEFT$(K$, INSTR(K$ + " ", " ") - 1)
	' Add T$ to this turn's messages
	DEF MSG(T$)
	M1$ = M1$ + T$ + "  "
	RETURN 0
	' Display T$ at column X of map row Y, or the part of it that's in
	' view (see FOLLOW)
	DEF SHOWAT(X, Y, T$)
	LOCAL C, S$
	IF Y <= VY OR Y > VY + VH THEN RETURN 0
	C = X - VX : S$ = T$ : IF C < 1 THEN S$ = MID$(S$, 2 - C) : C = 1
	IF C > VW OR S$ = "" THEN RETURN 0
	LOCATE Y + 1 - VY, C : PRINT LEFT$(S$, VW - C + 1);
	RETURN 0
	' Display cell (X,Y), or a blank if it's hidden (see HC$) and isn't
	' next to the player
	DEF CELL(X, Y)
	LOCAL O$
	O$ = MID$(M$(Y), X, 1)
	IF INSTR(HC$, MID$(DK$(Y), X, 1)) AND (ABS(X - PX) > 2 OR ABS(Y - PY) > 1) THEN O$ = " "
	SHOWAT(X, Y, O$)
	RETURN 0
	' Display the cells around (U,V) again, if any of them are hidden,
	' along with the columns between them (where a wall continues)
	DEF NEARBY(U, V)
	LOCAL F, J, X, Y, T$
	T$ = MID$(DK$(V - 1), U - 2, 5) + MID$(DK$(V), U - 2, 5) + MID$(DK$(V + 1), U - 2, 5)
	FOR J = 1 TO LEN(HC$) : IF INSTR(T$, MID$(HC$, J, 1)) THEN F = 1
	NEXT : IF F = 0 THEN RETURN 0
	FOR Y = V - 1 TO V + 1 : FOR X = U - 2 TO U + 2 : CELL(X, Y) : NEXT X, Y
	RETURN 0
	' Display region Z$ (a number in DK$) if it's hidden, and remove it
	' from HC$: each run of its cells in a row is displayed at once
	DEF REVEAL(Z$)
	LOCAL I, K, X, Y
	I = INSTR(HC$, Z$) : IF I = 0 THEN RETURN 0
	HC$ = LEFT$(HC$, I - 1) + MID$(HC$, I + 1)
	FOR Y = 1 TO 22 : X = INSTR(DK$(Y), Z$)
	WHILE X : K = X + 1
	WHILE MID$(DK$(Y), K, 1) = Z$ : K = K + 1 : WEND
	SHOWAT(X, Y, MID$(M$(Y), X, K - X)) : X = INSTR(K, DK$(Y), Z$)
	WEND
	NEXT
	RETURN 0
	' Get the player's region (PR, or 0 if it's in none), and display it
	' if the player hasn't been in it yet
	DEF REGION
	LOCAL Z$
	Z$ = MID$(DK$(PY), PX, 1) : PR = 0 : IF Z$ = " " THEN RETURN 0
	PR = (ASC(Z$) - 48) MOD 48 : REVEAL(CHR$(48 + PR))
	RETURN 0
	' Mark columns C1-C2 of rows R1-R2 in DK$ with Z$
	DEF MARK(C1, C2, R1, R2, Z$)
	LOCAL J, T1, T2
	T1 = R1 : T2 = R2 : IF T1 > T2 THEN T1 = R2 : T2 = R1
	FOR J = T1 TO T2 : MID$(DK$(J), C1) = STRING$(C2 - C1 + 1, Z$) : NEXT
	RETURN 0
	' Display the game's messages (M1$) and the level (at the right) on
	' the top row, and the player's strength, armor, and arrows and a hint
	' about the keys (M2$, at the right) on the bottom row, whenever they
	' change (LT$ and LB$)
	DEF SHOWSTAT
	LOCAL T$
	T$ = LEFT$(M1$ + SPACE$(SW), SW - 9) + RIGHT$(" Level" + STR$(L), 8)
	IF T$ <> LT$ THEN LT$ = T$ : LOCATE 1, 1 : PRINT T$;
	T$ = "Str" + STR$(ST) + "(20)" : IF AR THEN T$ = T$ + "  Armor" + STR$(AR)
	IF BW THEN T$ = T$ + "  Arrows" + STR$(AW)
	T$ = LEFT$(T$ + SPACE$(SW), SW - 1 - LEN(M2$)) + M2$
	IF T$ <> LB$ THEN LB$ = T$ : LOCATE SH - 1, 1 : PRINT T$;
	RETURN 0
	' Get a key (K$, unless we have one) and its move (D, and DX and DY),
	' if any: an arrow key is a null and a scan code, or one of the codes
	' in C$ (from a VT100), and M is followed by two of them (unless MM is
	' set), whose directions are added for the move (QD is the first
	' move, and QX and QY its direction).  The move is 0 if either key
	' isn't an arrow key (a key that isn't ends it) or they're opposites,
	' and after M, K$ is empty, so the key does nothing else (M3$ keeps
	' the hint).
	DEF GETKEY
	LOCAL QD, QX, QY, M3$
	IF K$ = "" THEN K$ = INPUT$(1)
	IF K$ = CHR$(0) THEN K$ = K$ + INPUT$(1)
	D = INSTR(C$, K$) : IF ASC(K$) = 0 THEN D = INSTR("KPHM", RIGHT$(K$, 1))
	IF D THEN GOTO 110
	IF MM OR UCASE$(K$) <> "M" THEN RETURN 0
	MM = 1 : M3$ = M2$ : M2$ = "Press two arrow keys..." : SHOWSTAT
	LOCATE PY + 1 - VY, PX - VX
	K$ = "" : GETKEY : QD = D : QX = DX : QY = DY : K$ = "" : IF QD THEN GETKEY
	MM = 0 : M2$ = M3$ : K$ = "" : IF QD = 0 OR D = 0 THEN D = 0 : RETURN 0
	D = VAL(MID$("536104728", 3 * SGN(QY + DY) + SGN(QX + DX) + 5, 1))
	IF D = 0 THEN RETURN 0
110	DX = 2 * (ASC(MID$("01120202", D, 1)) - 49)
	DY = ASC(MID$("12010022", D, 1)) - 49
	RETURN D
	' Find the monster at (U,V)
	DEF FINDM(U, V)
	LOCAL J
	J = MK
	WHILE J AND (MX(J) <> U OR MY(J) <> V) : J = J - 1 : WEND
	RETURN J
	' A stone crushes monster J at (U,V) (KT counts the monsters killed)
	DEF CRUSH(J, U, V)
	KT = KT + 1 : KN$ = MNAME$(MT(J)) : MX(J) = 0 : MID$(M$(V), U, 1) = "."
	MSG("The stone crushes the " + KN$ + "!")
	RETURN 0
	' Monster J is hit, losing HD strength, and wakes up, or it dies
	DEF HITM(J, HD)
	LOCAL X, Y
	MH(J) = MH(J) - HD : MW(J) = 1 : KN$ = MNAME$(MT(J))
	IF MH(J) > 0 THEN MSG("The " + KN$ + " is hit.") : RETURN 0
	X = MX(J) : Y = MY(J) : MX(J) = 0 : MID$(M$(Y), X, 1) = CHR$(MU(J)) : CELL(X, Y) : KT = KT + 1
	MSG("The " + KN$ + " dies.")
	RETURN 0
	' The player is hit by KN$, losing HD strength (half as much, if it has
	' armor, which takes the blow), and dies (E is 2) when it has none left
	DEF HITME(HD)
	LOCAL H
	MSG("The " + KN$ + " hits you.") : SOUND 200, 1 : H = HD
	IF AR THEN H = H \ 2 : AR = AR - 1 : IF AR = 0 THEN MSG("Your armor falls apart!")
	ST = ST - H : IF ST < 1 THEN ST = 0 : E = 2
	RETURN 0
	' Send a fireball or arrow (PC$) from (X0,Y0) in direction (DX,DY), a
	' cell at a time, through floor and blank cells, until it hits the
	' player or a monster (taking HD of its strength), or anything else
	DEF SHOOT(X0, Y0, DX, DY)
	LOCAL X, Y, T$
	X = X0 : Y = Y0
	WHILE 1
	X = X + DX : Y = Y + DY : IF X = PX AND Y = PY THEN HITME(HD) : RETURN 0
	T$ = MID$(M$(Y), X, 1) : IF INSTR(MC$, T$) THEN HITM(FINDM(X, Y), HD) : RETURN 0
	IF T$ <> "." AND T$ <> " " THEN RETURN 0
	SHOWAT(X, Y, PC$) : SOUND 32767, 1 : CELL(X, Y)
	WEND
	RETURN 0
	' Roll the stone at (X0,Y0) in the push's direction (DX,DY) a cell at
	' a time, for as long as the next cell (U,V) is floor, crushing any
	' monster on floor there; SOUND waits for the last one to end (a clock
	' tick).  A stone that another player pushed squashes our player (E
	' is set) if it rolls into it.
	DEF ROLL(X0, Y0)
	LOCAL X, Y, U, V, J, T$
	X = X0 : Y = Y0
	WHILE 1
	U = X + DX : V = Y + DY : T$ = MID$(M$(V), U, 1)
	IF INSTR(MC$, T$) THEN J = FINDM(U, V) : IF MU(J) = 46 THEN CRUSH(J, U, V)
	IF MID$(M$(V), U, 1) <> "." THEN RETURN 0
	MID$(M$(Y), X, 1) = "." : CELL(X, Y) : X = U : Y = V
	IF X = PX AND Y = PY THEN E = 1
	MID$(M$(Y), X, 1) = "O" : CELL(X, Y) : SOUND 32767, 1
	WEND
	RETURN 0
	' Pick up item Z (1-3 for food, armor, or a bow) at (X,Y): food gives
	' back 10 strength (up to 20), armor takes 5-10 blows, and a bow (or
	' another one) comes with 3-5 arrows (K)
	DEF PICKUP(Z, X, Y)
	LOCAL K, T$
	MID$(M$(Y), X, 1) = "." : T$ = "You eat some food."
	IF Z = 1 THEN ST = ST + 10 : IF ST > 20 THEN ST = 20
	IF Z = 2 THEN AR = AR + 5 + FNR(6) : T$ = "You put on some armor."
	IF Z = 3 THEN K = 3 + FNR(3) : AW = AW + K : T$ = MID$(STR$(K), 2) + " arrows."
	IF Z = 3 AND BW = 0 THEN BW = 1 : T$ = "a bow and " + T$
	IF Z = 3 THEN T$ = "You find " + T$
	MSG(T$)
	RETURN 0
	' Move monster MI from (X,Y) to (U,V), if it's floor or blank, and
	' return true if it moves
	DEF MSTEP(MI, X, Y, U, V)
	LOCAL T$
	T$ = MID$(M$(V), U, 1) : IF T$ <> "." AND T$ <> " " THEN RETURN 0
	MID$(M$(Y), X, 1) = CHR$(MU(MI)) : CELL(X, Y) : MU(MI) = ASC(T$)
	MX(MI) = U : MY(MI) = V : MID$(M$(V), U, 1) = MID$(MC$, MT(MI), 1)
	CELL(U, V)
	RETURN 1
	' Monster MI's turn: it wakes up if it's in the player's region (PR;
	' see REGION), and if it's awake, it fights the player if it's next
	' to it (a hit, 2 times in 3, takes 1 to the most for its type), or
	' else an imp in line with it throws a fireball half the time (it
	' takes 1-3), or it moves a cell toward it (the diagonal, or else
	' across or down); a troll does any of these only every other turn
	' (TN)
	DEF MONTURN(MI)
	LOCAL X, Y, Z, U, V, DX, DY
	X = MX(MI) : Y = MY(MI) : Z = MT(MI) : IF MR(MI) = PR THEN MW(MI) = 1
	IF X = 0 OR MW(MI) = 0 OR E THEN RETURN 0
	IF Z = 4 AND (TN AND 1) THEN RETURN 0
	U = PX - X : V = PY - Y : KN$ = MNAME$(Z)
	IF ABS(U) < 3 AND ABS(V) < 2 THEN GOTO 210
	IF Z = 2 AND (U = 0 OR V = 0 OR ABS(U) = 2 * ABS(V)) AND FNR(2) = 0 THEN GOTO 220
	DX = 2 * SGN(U) : DY = SGN(V) : IF MSTEP(MI, X, Y, X + DX, Y + DY) THEN RETURN 0
	IF DX <> 0 AND DY <> 0 THEN IF MSTEP(MI, X, Y, X + DX, Y) = 0 THEN MSTEP(MI, X, Y, X, Y + DY)
	GOTO 290
210	IF FNR(3) THEN HITME(1 + FNR(VAL(MID$("1134", Z, 1)))) ELSE MSG("The " + KN$ + " misses.")
	GOTO 290
220	KN$ = "fireball" : PC$ = "*" : HD = 1 + FNR(3) : SHOOT(X, Y, 2 * SGN(U), SGN(V))
290	RETURN 0
	' The monsters' turn (after the player's region is updated)
	DEF MONSTERS
	LOCAL MI
	TN = TN + 1 : REGION
	FOR MI = 1 TO MK : MONTURN(MI) : NEXT
	RETURN 0
	' Display the map's rows in view, except for the hidden cells, and the
	' cells next to the player
	DEF REDRAW
	LOCAL X, Y, Z, T$
	Z = VY + VH : IF Z > 22 THEN Z = 22
	FOR Y = VY + 1 TO Z : T$ = M$(Y)
	FOR X = 1 TO 80 : IF INSTR(HC$, MID$(DK$(Y), X, 1)) THEN MID$(T$, X, 1) = " "
	NEXT
	IF T$ <> B$ THEN LOCATE Y + 1 - VY, 1 : PRINT MID$(T$, VX + 1, VW);
	NEXT
	NEARBY(PX, PY)
	RETURN 0
	' Clear the map rows (VIEW PRINT lets CLS clear only those)
	DEF CLRMAP
	VIEW PRINT 2 TO SH - 2 : CLS : VIEW PRINT
	RETURN 0
	' Keep the player in view: when it comes within 4 cells of the view's
	' left or right edge, or 2 rows of its top or bottom, center the view
	' on it (VX stays even, so cells stay in odd columns), as far as the
	' map allows, and display the map again
	DEF FOLLOW
	LOCAL X, Y
	X = VX : Y = VY
	IF PX - VX < 9 OR PX - VX > VW - 8 THEN X = 2 * ((PX - VW \ 2) \ 2)
	IF PY - VY < 3 OR PY - VY > VH - 2 THEN Y = PY - VH \ 2
	IF X > 80 - VW THEN X = 80 - VW
	IF Y > 22 - VH THEN Y = 22 - VH
	IF X < 0 THEN X = 0
	IF Y < 0 THEN Y = 0
	IF X = VX AND Y = VY THEN RETURN 0
	VX = X : VY = Y : CLRMAP : REDRAW
	RETURN 0
	' Display the keys and symbols (DATA) in a box in the middle of the
	' map rows, until a key is pressed, and then the map again.  On a
	' console of fewer than 64 columns, the box is narrower, and a line
	' too long for it continues on the next (indented, after a key; a line
	' of symbols breaks only before one), and if they don't all fit in the
	' map rows, the blank lines go (SK).
	DEF SHOWHELP
	LOCAL I, J, K, N, NB, SK, X, Y, HB, TW, T$
	HB = 62 : IF HB > SW - 2 THEN HB = SW - 2
	TW = HB - 4 : N = 0 : NB = 0 : RESTORE
	FOR I = 1 TO 14 : READ T$ : NB = NB - (T$ = "")
	IF I = 14 THEN T$ = SPACE$((TW - LEN(T$)) \ 2) + T$
	K = 8 : IF MID$(T$, 2, 1) = ":" THEN K = 0
	WHILE LEN(T$) > TW : J = TW + 1
	WHILE MID$(T$, J, 1) <> " " OR (K = 0 AND MID$(T$, J + 2, 1) <> ":") : J = J - 1 : WEND
	N = N + 1 : HL$(N) = LEFT$(T$, J - 1) : T$ = SPACE$(K) + MID$(T$, J + 1)
	WEND
	N = N + 1 : HL$(N) = T$
	NEXT
	IF N + 2 > VH THEN SK = 1 : N = N - NB
	IF N + 2 > VH THEN N = VH - 2
	CLRMAP : X = (SW - HB) \ 2 + 1 : Y = 2 + (VH - N - 2) \ 2
	LOCATE Y, X : PRINT CHR$(218) + STRING$(HB - 2, H$) + CHR$(191);
	J = 0 : I = 0
	WHILE J < N : I = I + 1 : T$ = HL$(I)
	IF T$ <> "" OR SK = 0 THEN J = J + 1 : LOCATE Y + J, X : PRINT V$ + LEFT$("  " + T$ + SPACE$(HB), HB - 2) + V$;
	WEND
	LOCATE Y + N + 1, X : PRINT CHR$(192) + STRING$(HB - 2, H$) + CHR$(217);
	K$ = "" : MM = 1 : GETKEY : MM = 0 : CLRMAP : REDRAW
	RETURN 0
	' Make a door in wall W of room R, 2 or more cells from its corners,
	' with a corner on either side (see Q$, and blank columns between them
	' in a top or bottom wall); it's the room's entrance (EX,EY) if W is
	' WA, or else its exit (LX,LY).  The first room's entrance and the
	' last room's exit are stairs instead, which have no corners.
	DEF DOOR(W)
	LOCAL X, Y, K$, T$
	X = X1(R) : IF W = 4 THEN X = X2(R)
	Y = Y1(R) : IF W = 2 THEN Y = Y2(R)
	IF W = 2 OR W = 3 THEN X = X + 4 + 2 * FNR(RW - 4) ELSE Y = Y + 2 + FNR(RH - 4)
	MID$(M$(Y), X, 1) = " "
	IF W = WA THEN EX(R) = X : EY(R) = Y ELSE LX(R) = X : LY(R) = Y
	IF R = 1 AND W = WA THEN MID$(M$(Y), X, 1) = "<" : RETURN 0
	IF R = N AND W <> WA THEN MID$(M$(Y), X, 1) = ">" : RETURN 0
	K$ = MID$(Q$, 2 * W - 1, 1) : T$ = MID$(Q$, 2 * W, 1)
	IF W = 2 OR W = 3 THEN MID$(M$(Y), X - 2) = K$ + "   " + T$ : RETURN 0
	MID$(M$(Y - 1), X, 1) = K$ : MID$(M$(Y + 1), X, 1) = T$
	RETURN 0
	' Choose a cell (X,Y) in room R for Q + 1 cells across (U is 1) or
	' down (V is 1), with a cell of floor between them and the walls, and
	' return true unless all of them, and every cell next to them, are
	' floor
	DEF SPOT(Q, U, V)
	LOCAL F, I, T$
	X = X1(R) + 4 + 2 * FNR(RW - 4 - Q * U)
	Y = Y1(R) + 2 + FNR(RH - 4 - Q * V)
	T$ = LEFT$(F$, 5 + 2 * Q * U)
	FOR I = Y - 1 TO Y + 1 + Q * V
	IF MID$(M$(I), X - 2, LEN(T$)) <> T$ THEN F = 1
	NEXT
	RETURN F
	' Choose a floor cell (X,Y) in room R, in up to 3 tries (Q), and
	' return true if none of them is floor
	DEF FLOOR(R)
	LOCAL F, Q
	Q = 3
310	X = X1(R) + 2 + 2 * FNR(RW - 2) : Y = Y1(R) + 1 + FNR(RH - 2)
	F = MID$(M$(Y), X, 1) <> "." : Q = Q - 1 : IF F AND Q THEN GOTO 310
	RETURN F
	' Make a monster at (X,Y), on the cell that's there, from region R, of
	' one of the first L + 1 types (Z)
	DEF MKMON(X, Y, R)
	LOCAL Z
	MK = MK + 1 : MX(MK) = X : MY(MK) = Y : MU(MK) = ASC(MID$(M$(Y), X, 1)) : MR(MK) = R
	Z = 1 + FNR(L + 1) : IF Z > 4 THEN Z = 1 + FNR(4)
	MT(MK) = Z : MH(MK) = VAL(MID$("2359", Z, 1)) + L \ 4 : MW(MK) = 0
	MID$(M$(Y), X, 1) = MID$(MC$, Z, 1)
	RETURN 0
	' Link doors (X0,Y0) and (U0,V0), which are in side walls that face
	' each other, with a hallway (region R + 4, Z$) from the left one (X,Y)
	' to the right one (U,V) that turns up or down (S) in a column between
	' them (I), unless they're in the same row.  The hallway's cells are
	' already blank, so only its walls are drawn: one that turns outside
	' column I, and one that turns inside it.  Its cells are marked in DK$
	' (see MARK), a rectangle for each part, and (HX,HY) is its middle.
	DEF HALL(X0, Y0, U0, V0)
	LOCAL X, Y, U, V, S, I, J, T$, K$
	X = X0 : Y = Y0 : U = U0 : V = V0
	IF X > U THEN X = U0 : Y = V0 : U = X0 : V = Y0
	S = SGN(V - Y) : T$ = STRING$(U - X - 1, H$)
	IF S THEN GOTO 410
	MID$(M$(Y - 1), X + 1) = T$ : MID$(M$(Y + 1), X + 1) = T$
	HX(R) = X + 2 * ((U - X) \ 4) : HY(R) = Y : MARK(X + 1, U - 1, Y - 1, Y + 1, Z$)
	GOTO 490
410	I = X + 4 + 2 * FNR((U - X) \ 2 - 3) : K$ = CHR$(204 - 13 * S)
	MID$(M$(Y - S), X + 1) = STRING$(I - X + 1, H$) + K$
	MID$(M$(Y + S), X + 1) = STRING$(I - X - 3, H$) + K$
	K$ = CHR$(205 - 13 * S)
	MID$(M$(V - S), I + 2) = K$ + STRING$(U - I - 3, H$)
	MID$(M$(V + S), I - 2) = K$ + STRING$(U - I + 1, H$)
	FOR J = Y TO V - 2 * S STEP S : MID$(M$(J), I + 2, 1) = V$ : NEXT
	FOR J = Y + 2 * S TO V STEP S : MID$(M$(J), I - 2, 1) = V$ : NEXT
	HX(R) = I : HY(R) = (Y + V) \ 2
	MARK(X + 1, I + 2, Y - 1, Y + 1, Z$) : MARK(I - 2, I + 2, Y, V, Z$)
	MARK(I - 2, U - 1, V - 1, V + 1, Z$)
490	RETURN 0
	' Link door (X,Y), in a bottom wall, and door (U,V), in a top wall,
	' with a hallway (region R + 4, Z$) that goes down to row G, left or
	' right (S), and down again, unless they're in the same column; C1
	' and C2 are the columns of its part in row G, and XL its leftmost
	' door
	DEF HALLV(X, Y, U, V)
	LOCAL S, J, C1, C2, XL, T$
	S = SGN(U - X)
	IF S THEN GOTO 510
	T$ = V$ + "   " + V$
	FOR J = Y + 1 TO V - 1 : MID$(M$(J), X - 2, 5) = T$ : NEXT
	HX(R) = X : HY(R) = (Y + V) \ 2 : MARK(X - 2, X + 2, Y + 1, V - 1, Z$)
	GOTO 590
510	FOR J = Y + 1 TO G : MID$(M$(J), X - 2 * S, 1) = V$ : NEXT
	FOR J = Y + 1 TO G - 2 : MID$(M$(J), X + 2 * S, 1) = V$ : NEXT
	FOR J = G + 2 TO V - 1 : MID$(M$(J), U - 2 * S, 1) = V$ : NEXT
	FOR J = G TO V - 1 : MID$(M$(J), U + 2 * S, 1) = V$ : NEXT
	HX(R) = X : HY(R) = G
	MARK(X - 2, X + 2, Y + 1, G + 1, Z$) : MARK(U - 2, U + 2, G - 1, V - 1, Z$)
	C1 = U - 2 : C2 = U + 2 : IF S > 0 THEN C1 = X - 2
	IF S < 0 THEN C2 = X + 2
	MARK(C1, C2, G - 1, G + 1, Z$) : T$ = STRING$(ABS(U - X) - 1, H$)
	IF S = 1 THEN T$ = CHR$(192) + T$ + CHR$(191)
	IF S < 0 THEN T$ = CHR$(218) + T$ + CHR$(217)
	XL = X : IF X > U THEN XL = U
	MID$(M$(G + 1), XL - 2 * S) = T$ : MID$(M$(G - 1), XL + 2 * S) = T$
590	RETURN 0
	' A seed (in hex) and a level on the command line choose the map (I
	' counts them; they can be one argument, like SEED$), and the switch
	' char (W$) followed by M plays with other BROGUEs (MP), or by M:host,
	' with those on the network (NH$).
	' A level starts with the strength, armor, bow, and arrows of S0, A0,
	' B0, and W0 (20 and none, to start).
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	L = 1 : I = 0 : J = 1 : A$ = ARG$(1) : S0 = 20
	WHILE A$ <> ""
	IF UCASE$(A$) = W$ + "M" THEN MP = 1 : GOTO 1010
	IF UCASE$(LEFT$(A$, 3)) = W$ + "M:" AND LEN(A$) > 3 THEN MP = 1 : NH$ = MID$(A$, 4) : GOTO 1010
	IF LEFT$(A$, 1) = W$ OR I = 2 THEN GOTO 9990
	I = I + 1 : Z = INSTR(A$ + " ", " ") : IF I = 1 THEN SEED = VAL("&H" + LEFT$(A$, Z - 1)) ELSE L = VAL(A$)
	IF I = 1 AND HEX$(SEED) <> UCASE$(LEFT$(A$, Z - 1)) THEN GOTO 9990
	IF I = 1 AND Z < LEN(A$) THEN I = 2 : L = VAL(MID$(A$, Z))
1010	J = J + 1 : A$ = ARG$(J)
	WEND
	IF L < 1 THEN GOTO 9990
	' The console's size (IOCTL &HD1) sets the view of the map (VW by VH,
	' see FOLLOW), which needs 36 or more columns and 20 or more rows, and
	' below 80 columns, the hint on the status row is shorter
	DOS &H44D1, 1 : SW = DOS(3) AND 255 : SH = DOS(3) \ 256
	IF SW < 36 OR SH < 20 THEN PRINT "BROGUE needs 36 columns and 20 rows" : END 1
	VW = SW : VH = SH - 3 : IF SW < 80 THEN HP$ = "?: Help"
	' In multiplayer, open the pipe that every BROGUE /M shares (#2), get
	' our session number (SN), and ask who's there (see 2600); a reply
	' within 2 seconds gives the map to play (see 2100).  On the network,
	' the pipe is a connection whose first line names it, and SN is 0
	' until the replies (whose numbers U$ marks) leave one free.
	IF MP = 0 THEN GOTO 1030
	N$ = "123456789ABCDEFGHIJKLMNOPQRSTUVW" : U$ = SPACE$(33)
	IF NH$ = "" THEN DOS &H9100 : SN = (DOS(2) AND 255) + 1 : OPEN "PIPE:BROGUE" AS #2
	IF NH$ <> "" THEN OPEN "TCP:" + NH$ + ":5150,NOWAIT" AS #2 : PRINT #2, "BROGUE"
	GOSUB 2600 : T = TIMER
1020	IF LOC(2) THEN GOSUB 2100 : MID$(U$, S + 1, 1) = "*"
	IF ABS(TIMER - T) < 2 THEN GOTO 1020
	IF SN = 0 THEN SN = INSTR(2, U$, " ") - 1
1030	IF I OR JN THEN GOTO 1100 ELSE GOTO 1050
	' In multiplayer, the stairs choose the next seed from this one
1040	IF MP THEN RANDOMIZE SEED : GOTO 1060
	' Choose a new seed: RANDOMIZE uses the BIOS tick count, and NOT
	' gives the seed's top bit (which RND% never sets) a chance as well
1050	RANDOMIZE
1060	SEED = RND% : IF FNR(2) THEN SEED = NOT SEED
	' Choose NR of the 4 places in the grid (RC); NT counts the rooms in
	' the top row.  The player starts with what it had when it arrived.
1100	RANDOMIZE SEED : E = 0 : MK = 0 : CLS : LT$ = "" : LB$ = "" : M2$ = HP$
	ST = S0 : AR = A0 : BW = B0 : AW = W0 : IF L > DL THEN DL = L
	FOR Y = 0 TO 23 : M$(Y) = B$ : DK$(Y) = B$ : NEXT : HC$ = "1234567abcdefg"
	NR = 2 + FNR(2) + L \ 2 : IF NR > 4 THEN NR = 4
	N = 0 : NT = 0 : D = FNR(2) : G = 11 + FNR(2)
	FOR K = 0 TO 3
	IF FNR(4 - K) >= NR - N THEN GOTO 1110
	N = N + 1 : RC(N) = K : IF K < 2 THEN NT = N
1110	NEXT
	' Room R is in row K and column C, and the path enters by wall WA and
	' leaves by wall WB; the stairs take the place of a door in the first
	' and last rooms, on any other wall
	FOR R = 1 TO N
	K = RC(R) : C = K MOD 2 : K = K \ 2 : IF K <> D THEN C = 1 - C
	WB = 4 - 3 * D : IF K THEN WB = 5 - WB
	WA = 5 - WB : IF R = NT + 1 AND NT > 0 THEN WA = 3
	IF R = NT AND N > NT THEN WB = 2
	IF R = 1 THEN WA = 0
	IF R = N THEN WB = 0
	IF WA > 0 AND WB > 0 THEN GOTO 1130
1120	U = 1 + FNR(4) : IF U = WA + WB THEN GOTO 1120
	IF WA THEN WB = U ELSE WA = U
	' Make the room 8-18 cells by 5-9 (walls included), with its doors,
	' bricks (in rows or columns of 1-3), and stones (a try for every 3
	' cells of floor), each where it touches only floor (see SPOT), so
	' there's always a way around them
1130	RW = 8 + FNR(11) : RH = 5 + FNR(5) : A = (RW - 2) * (RH - 2)
	X = 3 + 42 * C + 2 * FNR(19 - RW) : Y = 1 + 13 * K + FNR(10 - RH)
	X1(R) = X : Y1(R) = Y : X2(R) = X + 2 * RW - 2 : Y2(R) = Y + RH - 1
	T$ = STRING$(2 * RW - 3, H$)
	MID$(M$(Y), X) = CHR$(218) + T$ + CHR$(191)
	MID$(M$(Y2(R)), X) = CHR$(192) + T$ + CHR$(217)
	T$ = V$ + " " + LEFT$(F$, 2 * RW - 4) + V$
	FOR J = Y + 1 TO Y2(R) - 1 : MID$(M$(J), X) = T$ : NEXT
	DOOR(WA) : DOOR(WB)
	FOR J = 0 TO FNR(2 + A \ 20)
	U = FNR(2) : V = 1 - U : Q = FNR(3)
	IF V AND Q > RH - 5 THEN Q = RH - 5
	IF SPOT(Q, U, V) THEN GOTO 1140
	IF U THEN MID$(M$(Y), X) = STRING$(2 * Q + 1, P$) : GOTO 1140
	FOR I = 0 TO Q : MID$(M$(Y + I), X, 1) = P$ : NEXT
1140	NEXT
	FOR J = 1 TO A \ 3
	IF SPOT(0, 0, 0) = 0 THEN MID$(M$(Y), X, 1) = "O"
	NEXT J, R
	' Link each room's exit to the next room's entrance, with a hallway
	' that's region R + 4 (Z$; see MARK)
	FOR R = 1 TO N - 1
	Z$ = CHR$(52 + R) : IF R = NT THEN HALLV(LX(R), LY(R), EX(R + 1), EY(R + 1)) ELSE HALL(LX(R), LY(R), EX(R + 1), EY(R + 1))
	NEXT
	' Make a room dark 1 time in 10 at level 1, and 1 more for each level
	' after it, up to 7, and give it a chance at food (1 in 3), armor (1
	' in 7), and a bow or arrows (1 in 4), and, after the first room (or
	' from level 3 on), 1 or more monsters (more on deeper levels), each
	' on a floor cell (see FLOOR and MKMON).  A level's rooms and stones
	' are made first, so they don't depend on the rest.
	FOR R = 1 TO N : X = X1(R) : RW = (X2(R) - X) \ 2 + 1 : RH = Y2(R) - Y1(R) + 1
	MARK(X, X2(R), Y1(R), Y2(R), CHR$(48 + R))
	Z = FNR(10) : IF Z >= L OR Z > 6 THEN GOTO 1210
	T$ = STRING$(2 * RW - 3, CHR$(96 + R))
	FOR J = Y1(R) + 1 TO Y2(R) - 1 : MID$(DK$(J), X + 1) = T$ : NEXT
1210	IF MP THEN GOTO 1240
	FOR J = 1 TO 3 : IF FNR(VAL(MID$("374", J, 1))) THEN GOTO 1220
	IF FLOOR(R) = 0 THEN MID$(M$(Y), X, 1) = MID$("%])", J, 1)
1220	NEXT
	IF R = 1 AND L < 3 THEN GOTO 1240
	FOR J = 0 TO FNR(1 + L \ 2) : IF FLOOR(R) OR MK = 16 THEN GOTO 1230
	MKMON(X, Y, R)
1230	NEXT
1240	NEXT
	' Make a hallway dark as often as a room, and give it a monster 1 time
	' in 4, in its middle (HX,HY)
	FOR R = 1 TO N - 1 : Z = FNR(10) : IF Z >= L OR Z > 6 THEN GOTO 1310
	Z$ = CHR$(52 + R) : FOR Y = 1 TO 22 : X = INSTR(DK$(Y), Z$)
	WHILE X : IF MID$(M$(Y), X, 1) = " " THEN MID$(DK$(Y), X, 1) = CHR$(100 + R)
	X = INSTR(X + 1, DK$(Y), Z$) : WEND : NEXT
1310	IF MP OR FNR(4) OR MK = 16 THEN GOTO 1320
	MKMON(HX(R), HY(R), R) : MR(MK) = R + 4
1320	NEXT
	' Display the first room (see REGION) and the cells next to the player
	M1$ = "Welcome tae this wee dungeon!"
	PX = EX(1) : PY = EY(1) : REGION : NEARBY(PX, PY)
	' In multiplayer, every BROGUE asks who's there; one that's arrived
	' by the stairs (or R) looks for a player who's already on this map
	' (see 2300), and one that's joining another (JN) gets the objects of
	' that one's map (see 2200), and if it's just starting (JR), it starts
	' in the first room (see 2400)
	IF MP THEN GOSUB 2600
	IF ZA THEN GOSUB 2300
	IF JN THEN GOSUB 2200 : JN = 0
	IF JR THEN GOSUB 2400
	' Each turn, the player moves (D is 1-8 for left, down, up, right, and
	' then up-left, up-right, down-left, and down-right; see GETKEY),
	' waits, or fires an arrow, and then the monsters move (see
	' MONSTERS); the cursor stays on the player (U if it has armor).  In
	' multiplayer, the other players are displayed, too, a message from
	' another BROGUE (an empty K$; see 2000) displays them again, and R
	' gets the stones from any other BROGUE on the map (ZA; see 2300).
1400	IF E THEN GOTO 1500
	FOLLOW : SHOWSTAT : IF MP THEN GOSUB 2500
	LOCATE PY + 1 - VY, PX - VX : PRINT MID$("uU", 1 - (AR > 0), 1);
	LOCATE PY + 1 - VY, PX - VX
	K$ = "" : IF MP THEN GOSUB 2000 : IF K$ = "" THEN GOTO 1400
	GETKEY : IF D THEN M1$ = "" : GOTO 1410
	K$ = UCASE$(K$)
	IF K$ = "." THEN M1$ = "" : GOTO 1450
	IF K$ = "F" THEN GOTO 1440
	IF K$ = "N" THEN GOTO 1050
	IF K$ = "R" THEN ZA = MP : GOTO 1100
	IF K$ = "Q" THEN GOTO 1600
	IF K$ = "?" THEN SHOWHELP : GOTO 1400
	GOTO 1400
	' A move must be to a floor, blank, or stairs cell, or else push a
	' stone, fight a monster, or pick up an item (see PICKUP).  The only
	' way off the stairs up is into the room.  The cells around the player
	' are displayed again when any of them are hidden (see NEARBY).
1410	X = PX + DX : Y = PY + DY : T$ = MID$(M$(Y), X, 1)
	IF T$ = "O" THEN GOTO 1420
	IF INSTR(MC$, T$) THEN GOTO 1430
	IF T$ = " " AND MID$(M$(PY), PX, 1) = "<" THEN GOTO 1400
	Z = INSTR("%])", T$) : IF Z THEN PICKUP(Z, X, Y) : T$ = "."
	IF INSTR("<>. ", T$) = 0 THEN GOTO 1400
	PRINT MID$(M$(PY), PX, 1); : U = PX : V = PY : PX = X : PY = Y
	IF MP THEN GOSUB 2610
	IF T$ = ">" THEN L = L + 1 : ZA = MP : S0 = ST : A0 = AR : B0 = BW : W0 = AW : GOTO 1040
	NEARBY(U, V) : NEARBY(PX, PY) : GOTO 1450
	' Push the stone at (X,Y), unless the cell after it isn't floor or a
	' monster (see ROLL); in multiplayer, the other BROGUEs push it, too
	' (see 2100)
1420	T$ = MID$(M$(Y + DY), X + DX, 1) : IF T$ <> "." AND INSTR(MC$, T$) = 0 THEN GOTO 1400
	IF MP THEN ZD = D : GOSUB 2610
	ROLL(X, Y) : GOTO 1450
	' Fight the monster at (X,Y): a hit takes 1-3 of its strength
1430	J = FINDM(X, Y) : IF FNR(4) = 0 THEN MSG("You miss.") : GOTO 1450
	HITM(J, 1 + FNR(3)) : GOTO 1450
	' Fire an arrow in the direction of the next move key; a hit takes 2-4
	' of a monster's strength
1440	M1$ = "" : T$ = "You have no bow." : IF BW THEN T$ = "You have no arrows."
	IF AW = 0 THEN MSG(T$) : GOTO 1400
	M2$ = "Fire which way?" : SHOWSTAT : LOCATE PY + 1 - VY, PX - VX
	K$ = "" : GETKEY : M2$ = HP$ : IF D = 0 THEN GOTO 1400
	AW = AW - 1 : PC$ = MID$("-||-\//\", D, 1) : HD = 2 + FNR(3)
	SHOOT(PX, PY, DX, DY)
1450	MONSTERS : GOTO 1400
	' Squashed (only in multiplayer, by a stone that another player
	' pushed), or killed (KN$ did it); N starts over at level 1 after the
	' latter
1500	DT = DT + 1 : M1$ = "SQUASHED!" : M2$ = "R: Retry  N: New map  Q: Quit"
	IF E = 2 THEN M1$ = "Killed by the " + KN$ + "!" : M2$ = "R: Retry  N: Restart  Q: Quit"
	SHOWSTAT : SOUND 100, 9
1510	K$ = "" : IF MP THEN GOSUB 2500 : GOSUB 2000 : IF K$ = "" THEN GOTO 1510
	MM = 1 : GETKEY : MM = 0 : K$ = UCASE$(K$)
	IF K$ = "R" THEN ZA = MP : GOTO 1100
	IF K$ = "N" AND E = 2 THEN L = 1 : S0 = 20 : A0 = 0 : B0 = 0 : W0 = 0
	IF K$ = "N" THEN GOTO 1050
	IF K$ = "Q" THEN GOTO 1600
	GOTO 1510
	' Quit (in multiplayer, the other BROGUEs remove our player), leave
	' the seed and level in SEED$, and print the stats
1600	CLS : IF MP THEN PX = 0 : GOSUB 2610
	SEED$ = RIGHT$("0000000" + HEX$(SEED), 8) : IF L > 1 THEN SEED$ = SEED$ + STR$(L)
	PRINT "Deepest level:"; DL; " Monsters killed:"; KT; " Deaths:"; DT
	PRINT "Run BROGUE SEED$ to try again"
	END
	' In multiplayer, wait for a key (K$), or a message from another
	' BROGUE (K$ is empty), which is 9 bytes: its session number (S), plus
	' 64 times its type (ZT); its seed (ZS) and level (ZM is set if
	' they're ours); and two values (X and Y) and a count (D), which
	' depend on the type:
	'
	'   0: its player's column and row, or 0 if it isn't playing a map,
	'      and the direction of the stone it just pushed (or 0)
	'   1: the same, and it's asking who's there (we send our position)
	'   2: it's asking session X for its map's objects, from object Y on
	'      (see 2700)
	'   3: objects (stones) of its map for session X, in D more bytes
	'      (see 2800), and Y is the next object, or 0 if there are no more
	'
	' A player on our map is displayed there (OX and OY; see 2500), and
	' pushes our stone, too, if it's there.  If we're starting (PX is 0),
	' the first player to reply gives us its map (JN is its session
	' number, and JR is set); if we're arriving by the stairs or R (ZA),
	' the first player on our map gives us its objects (see 2200).
2000	K$ = INKEY$ : IF K$ <> "" THEN RETURN
	IF LOC(2) = 0 THEN GOTO 2000
2100	Z$ = INPUT$(9, #2) : S = ASC(Z$) AND 63 : ZT = ASC(Z$) \ 64
	ZS = CVL(MID$(Z$, 2, 4)) : X = ASC(MID$(Z$, 7, 1)) : Y = ASC(MID$(Z$, 8, 1))
	D = ASC(RIGHT$(Z$, 1)) : IF ZT = 1 THEN GOSUB 2610
	IF ZT < 2 AND PX = 0 AND X > 0 AND JN = 0 THEN SEED = ZS : L = ASC(MID$(Z$, 6, 1)) : JN = S : JR = 1
	ZM = (ZS = SEED) AND (ASC(MID$(Z$, 6, 1)) = (L AND 255))
	IF ZT > 1 THEN GOTO 2700
	IF ZM = 0 THEN X = 0
	IF ZA AND X > 0 AND JN = 0 THEN JN = S
	IF OX(S) THEN CELL(OX(S), OY(S))
	OX(S) = X : OY(S) = Y
	IF X = 0 OR D = 0 OR PX = 0 THEN RETURN
	DX = 2 * (ASC(MID$("01120202", D, 1)) - 49)
	DY = ASC(MID$("12010022", D, 1)) - 49
	X = X + DX : Y = Y + DY : IF MID$(M$(Y), X, 1) <> "O" THEN RETURN
	IF MID$(M$(Y + DY), X + DX, 1) = "." THEN ROLL(X, Y)
	RETURN
	' Get the objects of the map we're joining from that BROGUE (JN; see
	' 2700), up to 40 at a time (ZK is the next one, and ZR is set when
	' they come), asking for each group up to 3 times, a second apart;
	' the first group replaces our objects (ZC is set to clear them)
2200	ZK = 1 : ZC = 1
2210	ZN = 0
2220	ZN = ZN + 1 : IF ZN > 3 THEN RETURN
	PRINT #2, CHR$(SN + 128) + MKL$(SEED) + CHR$(L AND 255) + CHR$(JN) + CHR$(ZK) + CHR$(0);
	ZR = 0 : T = TIMER
2230	IF LOC(2) THEN GOSUB 2100
	IF ZR AND ZK THEN GOTO 2210
	IF ZR THEN RETURN
	IF ABS(TIMER - T) < 1 THEN GOTO 2230
	GOTO 2220
	' Wait up to a second for a player on the map we've arrived at by the
	' stairs (JN; see 2100)
2300	T = TIMER
2310	IF LOC(2) THEN GOSUB 2100
	IF JN = 0 AND ABS(TIMER - T) < 1 THEN GOTO 2310
	ZA = 0 : RETURN
	' Start a BROGUE that's joining another on a random floor cell in the
	' first room where no other player is, and tell the others
2400	RANDOMIZE
2410	X = X1(1) + 2 + 2 * FNR((X2(1) - X1(1)) \ 2 - 1)
	Y = Y1(1) + 1 + FNR(Y2(1) - Y1(1) - 1) : F = 0
	FOR I = 1 TO 32 : IF OX(I) = X AND OY(I) = Y THEN F = 1
	NEXT
	IF F OR MID$(M$(Y), X, 1) <> "." THEN GOTO 2410
	PX = X : PY = Y : JR = 0 : GOSUB 2610 : NEARBY(PX, PY)
	RETURN
	' Display the other players on our map, except where a stone is
2500	FOR I = 1 TO 32 : X = OX(I) : Y = OY(I) : IF X = 0 THEN GOTO 2510
	IF MID$(M$(Y), X, 1) <> "O" THEN SHOWAT(X, Y, MID$(N$, I, 1))
2510	NEXT
	RETURN
	' Ask the other BROGUEs who's there (they'll all reply), or send our
	' position (and the direction of a push, ZD; see 2100) as one write,
	' so that each one gets all of it or none of it
2600	FOR J = 1 TO 32 : OX(J) = 0 : NEXT : Z = 64
2610	PRINT #2, CHR$(SN + Z) + MKL$(SEED) + CHR$(L AND 255) + CHR$(PX) + CHR$(PY) + CHR$(ZD);
	Z = 0 : ZD = 0
	RETURN
	' Send the objects of our map, from object ZQ on (see 2900), to the
	' BROGUE that asked for them (S), if it asked us (X), up to 40 in one
	' message (D is the next one, or 0 if there are no more)
2700	IF ZT = 3 THEN GOTO 2800
	IF X <> SN OR ZM = 0 OR PX = 0 THEN RETURN
	ZQ = Y : IF ZQ = 1 THEN ZC = 0 : GOSUB 2900
	T$ = MID$(TS$, 2 * ZQ - 1, 80) : D = ZQ + LEN(T$) \ 2
	IF 2 * D > LEN(TS$) THEN D = 0
	PRINT #2, CHR$(SN + 192) + MKL$(SEED) + CHR$(L AND 255) + CHR$(S) + CHR$(D) + CHR$(LEN(T$)) + T$;
	RETURN
	' Objects of the map we're joining, if they're the ones we asked for
	' (the next one, Y, is past ours, ZK): the first ones replace all of
	' ours
2800	T$ = "" : IF D THEN T$ = INPUT$(D, #2)
	IF X <> SN OR S <> JN OR ZM = 0 OR (Y > 0 AND Y <= ZK) THEN RETURN
	ZK = Y : ZR = 1 : IF ZC THEN GOSUB 2900
	FOR J = 1 TO LEN(T$) STEP 2
	X = ASC(MID$(T$, J, 1)) : Y = ASC(MID$(T$, J + 1, 1))
	MID$(M$(Y), X, 1) = "O" : CELL(X, Y)
	NEXT
	RETURN
	' Clear the objects (stones) in our map's rooms if ZC is set, or else
	' list them in TS$, 2 bytes each (the column and the row)
2900	TS$ = ""
	FOR R = 1 TO N : FOR Y = Y1(R) + 1 TO Y2(R) - 1
	FOR X = X1(R) + 2 TO X2(R) - 2 STEP 2
	IF MID$(M$(Y), X, 1) <> "O" THEN GOTO 2910
	IF ZC THEN MID$(M$(Y), X, 1) = "." : CELL(X, Y)
	IF ZC = 0 THEN TS$ = TS$ + CHR$(X) + CHR$(Y)
2910	NEXT X, Y, R
	ZC = 0 : RETURN
	DATA "Arrows  Move North, South, East, or West"
	DATA "M       Move in the direction of two arrow keys"
	DATA "F       Fire in the direction of one arrow key"
	DATA ".       Wait a turn"
	DATA "R       Retry level"
	DATA "N       Make new map"
	DATA "Q       Quit"
	DATA ""
	DATA "u: You          U: You armored  O: Stone"
	DATA "R: Rat          I: Imp          G: Goblin       T: Troll"
	DATA "%: Food         ]: Armor        ): Bow and arrows"
	DATA "<: Stairs Up    >: Stairs Down"
	DATA ""
	DATA "Press any key to continue"
9990	PRINT "Usage: BROGUE ["; W$; "M[:host]] [seed [level]]"
	PRINT "  "; W$; "M     plays with other BROGUEs (on host's network)"
	PRINT "  seed   the map to play, in hex (as BROGUE leaves in SEED$)"
	PRINT "  level  the level to start at (1)" : END 1
