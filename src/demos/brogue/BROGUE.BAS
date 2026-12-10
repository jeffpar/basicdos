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
	' row, so it fits a VT100 as well as a video display.  A cell is every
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
	DIM EX(4), EY(4), LX(4), LY(4), OX(32), OY(32)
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
	' A seed (in hex) and a level on the command line choose the map (I
	' counts them; they can be one argument, like SEED$), and the switch
	' char (W$) followed by M plays with other BROGUEs (MP), or by M:host,
	' with those on the network (NH$).
	' A level starts with the strength, armor, bow, and arrows of S0, A0,
	' B0, and W0 (20 and none, to start).
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	L = 1 : I = 0 : J = 1 : A$ = ARG$(1) : S0 = 20
	WHILE A$ <> ""
	IF UCASE$(A$) = W$ + "M" THEN MP = 1 : GOTO 1
	IF UCASE$(LEFT$(A$, 3)) = W$ + "M:" AND LEN(A$) > 3 THEN MP = 1 : NH$ = MID$(A$, 4) : GOTO 1
	IF LEFT$(A$, 1) = W$ OR I = 2 THEN GOTO 990
	I = I + 1 : Z = INSTR(A$ + " ", " ") : IF I = 1 THEN SEED = VAL("&H" + LEFT$(A$, Z - 1)) ELSE L = VAL(A$)
	IF I = 1 AND Z < LEN(A$) THEN I = 2 : L = VAL(MID$(A$, Z))
1	J = J + 1 : A$ = ARG$(J)
	WEND
	IF L < 1 THEN L = 1
	' In multiplayer, open the pipe that every BROGUE /M shares (#2), get
	' our session number (SN), and ask who's there (see 680); a reply
	' within 2 seconds gives the map to play (see 610).  On the network,
	' the pipe is a connection whose first line names it, and SN is 0
	' until the replies (whose numbers U$ marks) leave one free.
	IF MP = 0 THEN GOTO 3
	N$ = "123456789ABCDEFGHIJKLMNOPQRSTUVW" : U$ = SPACE$(33)
	IF NH$ = "" THEN DOS &H9100 : SN = (DOS(2) AND 255) + 1 : OPEN "PIPE:BROGUE" AS #2
	IF NH$ <> "" THEN OPEN "TCP:" + NH$ + ":5150,NOWAIT" AS #2 : PRINT #2, "BROGUE"
	GOSUB 680 : T = TIMER
2	IF LOC(2) THEN GOSUB 610 : MID$(U$, S + 1, 1) = "*"
	IF ABS(TIMER - T) < 2 THEN GOTO 2
	IF SN = 0 THEN SN = INSTR(2, U$, " ") - 1
3	IF I OR JN THEN GOTO 10 ELSE GOTO 5
	' In multiplayer, the stairs choose the next seed from this one
4	IF MP THEN RANDOMIZE SEED : GOTO 6
	' Choose a new seed: RANDOMIZE uses the BIOS tick count, and NOT
	' gives the seed's top bit (which RND% never sets) a chance as well
5	RANDOMIZE
6	SEED = RND% : IF FNR(2) THEN SEED = NOT SEED
	' Choose NR of the 4 places in the grid (RC); NT counts the rooms in
	' the top row.  The player starts with what it had when it arrived.
10	RANDOMIZE SEED : E = 0 : MK = 0 : CLS : LT$ = "" : LB$ = "" : M2$ = HP$
	ST = S0 : AR = A0 : BW = B0 : AW = W0 : IF L > DL THEN DL = L
	FOR Y = 0 TO 23 : M$(Y) = B$ : DK$(Y) = B$ : NEXT : HC$ = "1234567abcdefg"
	NR = 2 + FNR(2) + L \ 2 : IF NR > 4 THEN NR = 4
	N = 0 : NT = 0 : D = FNR(2) : G = 11 + FNR(2)
	FOR K = 0 TO 3
	IF FNR(4 - K) >= NR - N THEN GOTO 15
	N = N + 1 : RC(N) = K : IF K < 2 THEN NT = N
15	NEXT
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
	IF WA > 0 AND WB > 0 THEN GOTO 25
20	U = 1 + FNR(4) : IF U = WA + WB THEN GOTO 20
	IF WA THEN WB = U ELSE WA = U
	' Make the room 8-18 cells by 5-9 (walls included), with its doors,
	' bricks (in rows or columns of 1-3), and stones (a try for every 3
	' cells of floor), each where it touches only floor (see 450), so
	' there's always a way around them
25	RW = 8 + FNR(11) : RH = 5 + FNR(5) : A = (RW - 2) * (RH - 2)
	X = 3 + 42 * C + 2 * FNR(19 - RW) : Y = 1 + 13 * K + FNR(10 - RH)
	X1(R) = X : Y1(R) = Y : X2(R) = X + 2 * RW - 2 : Y2(R) = Y + RH - 1
	T$ = STRING$(2 * RW - 3, H$)
	MID$(M$(Y), X) = CHR$(218) + T$ + CHR$(191)
	MID$(M$(Y2(R)), X) = CHR$(192) + T$ + CHR$(217)
	T$ = V$ + " " + LEFT$(F$, 2 * RW - 4) + V$
	FOR J = Y + 1 TO Y2(R) - 1 : MID$(M$(J), X) = T$ : NEXT
	W = WA : GOSUB 420 : W = WB : GOSUB 420
	FOR J = 0 TO FNR(2 + A \ 20)
	U = FNR(2) : V = 1 - U : Q = FNR(3)
	IF V AND Q > RH - 5 THEN Q = RH - 5
	GOSUB 450 : IF F THEN GOTO 27
	IF U THEN MID$(M$(Y), X) = STRING$(2 * Q + 1, P$) : GOTO 27
	FOR I = 0 TO Q : MID$(M$(Y + I), X, 1) = P$ : NEXT
27	NEXT
	Q = 0
	FOR J = 1 TO A \ 3
	GOSUB 450 : IF F = 0 THEN MID$(M$(Y), X, 1) = "O"
	NEXT J, R
	' Link each room's exit to the next room's entrance, with a hallway
	' that's region R + 4 (Z$; see 840)
	FOR R = 1 TO N - 1
	X = LX(R) : Y = LY(R) : U = EX(R + 1) : V = EY(R + 1) : Z$ = CHR$(52 + R)
	IF R = NT THEN GOSUB 200 ELSE GOSUB 100
	NEXT
	' Make a room dark 1 time in 10 at level 1, and 1 more for each level
	' after it, up to 7, and give it a chance at food (1 in 3), armor (1
	' in 7), and a bow or arrows (1 in 4), and, after the first room (or
	' from level 3 on), 1 or more monsters (more on deeper levels), each
	' on a floor cell (see 460 and 465).  A level's rooms and stones are
	' made first, so they don't depend on the rest.
	FOR R = 1 TO N : X = X1(R) : RW = (X2(R) - X) \ 2 + 1 : RH = Y2(R) - Y1(R) + 1
	Z$ = CHR$(48 + R) : C1 = X : C2 = X2(R) : R1 = Y1(R) : R2 = Y2(R) : GOSUB 840
	Z = FNR(10) : IF Z >= L OR Z > 6 THEN GOTO 31
	T$ = STRING$(2 * RW - 3, CHR$(96 + R))
	FOR J = Y1(R) + 1 TO Y2(R) - 1 : MID$(DK$(J), X + 1) = T$ : NEXT
31	IF MP THEN GOTO 35
	FOR J = 1 TO 3 : IF FNR(VAL(MID$("374", J, 1))) THEN GOTO 32
	GOSUB 460 : IF F = 0 THEN MID$(M$(Y), X, 1) = MID$("%])", J, 1)
32	NEXT
	IF R = 1 AND L < 3 THEN GOTO 35
	FOR J = 0 TO FNR(1 + L \ 2) : GOSUB 460 : IF F OR MK = 16 THEN GOTO 34
	GOSUB 465
34	NEXT
35	NEXT
	' Make a hallway dark as often as a room, and give it a monster 1 time
	' in 4, in its middle (HX,HY)
	FOR R = 1 TO N - 1 : Z = FNR(10) : IF Z >= L OR Z > 6 THEN GOTO 37
	Z$ = CHR$(52 + R) : FOR Y = 1 TO 22 : X = INSTR(DK$(Y), Z$)
	WHILE X : IF MID$(M$(Y), X, 1) = " " THEN MID$(DK$(Y), X, 1) = CHR$(100 + R)
	X = INSTR(X + 1, DK$(Y), Z$) : WEND : NEXT
37	IF MP OR FNR(4) OR MK = 16 THEN GOTO 38
	X = HX(R) : Y = HY(R) : GOSUB 465 : MR(MK) = R + 4
38	NEXT
	' Display the first room (see 825) and the cells next to the player
	M1$ = "Welcome tae this wee dungeon!"
	PX = EX(1) : PY = EY(1) : GOSUB 825 : U = PX : V = PY : GOSUB 810
	' In multiplayer, every BROGUE asks who's there; one that's arrived
	' by the stairs (or R) looks for a player who's already on this map
	' (see 630), and one that's joining another (JN) gets the objects of
	' that one's map (see 620), and if it's just starting (JR), it starts
	' in the first room (see 640)
	IF MP THEN GOSUB 680
	IF ZA THEN GOSUB 630
	IF JN THEN GOSUB 620 : JN = 0
	IF JR THEN GOSUB 640
	' Each turn, the player moves (D is 1-8 for left, down, up, right, and
	' then up-left, up-right, down-left, and down-right; see 590), waits,
	' or fires an arrow, and then the monsters move (see 850); the cursor
	' stays on the player (U if it has armor).  In multiplayer, the other
	' players are displayed, too, a message from another BROGUE (an empty
	' K$; see 600) displays them again, and R gets the stones from any
	' other BROGUE on the map (ZA; see 630).
50	IF E THEN GOTO 86
	GOSUB 500 : IF MP THEN GOSUB 660
	LOCATE PY + 1, PX : PRINT MID$("uU", 1 - (AR > 0), 1); : LOCATE PY + 1, PX
	K$ = "" : IF MP THEN GOSUB 600 : IF K$ = "" THEN GOTO 50
	GOSUB 590 : IF D THEN M1$ = "" : GOTO 55
	K$ = UCASE$(K$)
	IF K$ = "." THEN M1$ = "" : GOTO 80
	IF K$ = "F" THEN GOTO 75
	IF K$ = "N" THEN GOTO 5
	IF K$ = "R" THEN ZA = MP : GOTO 10
	IF K$ = "Q" THEN GOTO 95
	IF K$ = "?" THEN GOTO 900
	GOTO 50
	' A move must be to a floor, blank, or stairs cell, or else push a
	' stone, fight a monster, or pick up an item (see 470).  The only way
	' off the stairs up is into the room.  The cells around the player are
	' displayed again when any of them are hidden (see 810).
55	X = PX + DX : Y = PY + DY : T$ = MID$(M$(Y), X, 1)
	IF T$ = "O" THEN GOTO 60
	IF INSTR(MC$, T$) THEN GOTO 70
	IF T$ = " " AND MID$(M$(PY), PX, 1) = "<" THEN GOTO 50
	Z = INSTR("%])", T$) : IF Z THEN GOSUB 470 : T$ = "."
	IF INSTR("<>. ", T$) = 0 THEN GOTO 50
	PRINT MID$(M$(PY), PX, 1); : U = PX : V = PY : PX = X : PY = Y
	IF MP THEN GOSUB 685
	IF T$ = ">" THEN L = L + 1 : ZA = MP : S0 = ST : A0 = AR : B0 = BW : W0 = AW : GOTO 4
	GOSUB 810 : U = PX : V = PY : GOSUB 810 : GOTO 80
	' Push the stone at (X,Y), unless the cell after it isn't floor or a
	' monster; in multiplayer, the other BROGUEs push it, too (see 610)
60	T$ = MID$(M$(Y + DY), X + DX, 1) : IF T$ <> "." AND INSTR(MC$, T$) = 0 THEN GOTO 50
	IF MP THEN ZD = D : GOSUB 685
	GOSUB 65 : GOTO 80
	' Roll the stone at (X,Y) in the push's direction (DX,DY) a cell at a
	' time, for as long as the next cell (U,V) is floor, crushing any
	' monster on floor there; SOUND waits for the last one to end (a clock
	' tick).  A stone that another player pushed squashes our player (E
	' is set) if it rolls into it.
65	U = X + DX : V = Y + DY : T$ = MID$(M$(V), U, 1)
	IF INSTR(MC$, T$) THEN GOSUB 870 : IF MU(J) = 46 THEN GOSUB 545
	IF MID$(M$(V), U, 1) <> "." THEN RETURN
	MID$(M$(Y), X, 1) = "." : GOSUB 800 : X = U : Y = V
	IF X = PX AND Y = PY THEN E = 1
	MID$(M$(Y), X, 1) = "O" : GOSUB 800 : SOUND 32767, 1 : GOTO 65
	' Fight the monster at (X,Y): a hit takes 1-3 of its strength
70	U = X : V = Y : GOSUB 870 : IF FNR(4) = 0 THEN T$ = "You miss." : GOSUB 520 : GOTO 80
	HD = 1 + FNR(3) : GOSUB 550 : GOTO 80
	' Fire an arrow in the direction of the next move key; a hit takes 2-4
	' of a monster's strength
75	M1$ = "" : T$ = "You have no bow." : IF BW THEN T$ = "You have no arrows."
	IF AW = 0 THEN GOSUB 520 : GOTO 50
	M2$ = "Fire which way?" : GOSUB 500 : LOCATE PY + 1, PX
	K$ = "" : GOSUB 590 : M2$ = HP$ : IF D = 0 THEN GOTO 50
	AW = AW - 1 : X = PX : Y = PY : PC$ = MID$("-||-\//\", D, 1) : HD = 2 + FNR(3)
	GOSUB 300
80	GOSUB 850 : GOTO 50
	' Squashed (only in multiplayer, by a stone that another player
	' pushed), or killed (KN$ did it); N starts over at level 1 after the
	' latter
86	DT = DT + 1 : M1$ = "SQUASHED!" : M2$ = "R: Retry  N: New map  Q: Quit"
	IF E = 2 THEN M1$ = "Killed by the " + KN$ + "!" : M2$ = "R: Retry  N: Restart  Q: Quit"
	GOSUB 500 : SOUND 100, 9
87	K$ = "" : IF MP THEN GOSUB 660 : GOSUB 600 : IF K$ = "" THEN GOTO 87
	MM = 1 : GOSUB 590 : MM = 0 : K$ = UCASE$(K$)
	IF K$ = "R" THEN ZA = MP : GOTO 10
	IF K$ = "N" AND E = 2 THEN L = 1 : S0 = 20 : A0 = 0 : B0 = 0 : W0 = 0
	IF K$ = "N" THEN GOTO 5
	IF K$ = "Q" THEN GOTO 95
	GOTO 87
	' Quit (in multiplayer, the other BROGUEs remove our player), leave
	' the seed and level in SEED$, and print the stats
95	CLS : IF MP THEN PX = 0 : GOSUB 685
	SEED$ = RIGHT$("0000000" + HEX$(SEED), 8) : IF L > 1 THEN SEED$ = SEED$ + STR$(L)
	PRINT "Deepest level:"; DL; " Monsters killed:"; KT; " Deaths:"; DT
	PRINT "Run BROGUE SEED$ to try again"
	END
	' Link doors (X,Y) and (U,V), which are in side walls that face each
	' other, with a hallway that turns up or down (S) in a column between
	' them (I), unless they're in the same row.  The hallway's cells are
	' already blank, so only its walls are drawn: one that turns outside
	' column I, and one that turns inside it.  Its cells are marked in DK$
	' (see 840), a rectangle for each part, and (HX,HY) is its middle.
100	IF X > U THEN SWAP X, U : SWAP Y, V
	S = SGN(V - Y) : T$ = STRING$(U - X - 1, H$)
	IF S THEN GOTO 110
	MID$(M$(Y - 1), X + 1) = T$ : MID$(M$(Y + 1), X + 1) = T$
	HX(R) = X + 2 * ((U - X) \ 4) : HY(R) = Y
	C1 = X + 1 : C2 = U - 1 : R1 = Y - 1 : R2 = Y + 1 : GOTO 840
110	I = X + 4 + 2 * FNR((U - X) \ 2 - 3) : K$ = CHR$(204 - 13 * S)
	MID$(M$(Y - S), X + 1) = STRING$(I - X + 1, H$) + K$
	MID$(M$(Y + S), X + 1) = STRING$(I - X - 3, H$) + K$
	K$ = CHR$(205 - 13 * S)
	MID$(M$(V - S), I + 2) = K$ + STRING$(U - I - 3, H$)
	MID$(M$(V + S), I - 2) = K$ + STRING$(U - I + 1, H$)
	FOR J = Y TO V - 2 * S STEP S : MID$(M$(J), I + 2, 1) = V$ : NEXT
	FOR J = Y + 2 * S TO V STEP S : MID$(M$(J), I - 2, 1) = V$ : NEXT
	HX(R) = I : HY(R) = (Y + V) \ 2
	C1 = X + 1 : C2 = I + 2 : R1 = Y - 1 : R2 = Y + 1 : GOSUB 840
	C1 = I - 2 : R1 = Y : R2 = V : GOSUB 840
	C2 = U - 1 : R1 = V - 1 : R2 = V + 1 : GOTO 840
	' Link door (X,Y), in a bottom wall, and door (U,V), in a top wall,
	' with a hallway that goes down to row G, left or right (S), and down
	' again, unless they're in the same column
200	S = SGN(U - X)
	IF S THEN GOTO 210
	T$ = V$ + "   " + V$
	FOR J = Y + 1 TO V - 1 : MID$(M$(J), X - 2, 5) = T$ : NEXT
	HX(R) = X : HY(R) = (Y + V) \ 2
	C1 = X - 2 : C2 = X + 2 : R1 = Y + 1 : R2 = V - 1 : GOTO 840
210	FOR J = Y + 1 TO G : MID$(M$(J), X - 2 * S, 1) = V$ : NEXT
	FOR J = Y + 1 TO G - 2 : MID$(M$(J), X + 2 * S, 1) = V$ : NEXT
	FOR J = G + 2 TO V - 1 : MID$(M$(J), U - 2 * S, 1) = V$ : NEXT
	FOR J = G TO V - 1 : MID$(M$(J), U + 2 * S, 1) = V$ : NEXT
	HX(R) = X : HY(R) = G
	C1 = X - 2 : C2 = X + 2 : R1 = Y + 1 : R2 = G + 1 : GOSUB 840
	C1 = U - 2 : C2 = U + 2 : R1 = G - 1 : R2 = V - 1 : GOSUB 840
	IF S > 0 THEN C1 = X - 2
	IF S < 0 THEN C2 = X + 2
	R1 = G - 1 : R2 = G + 1 : GOSUB 840 : T$ = STRING$(ABS(U - X) - 1, H$)
	IF S = 1 THEN T$ = CHR$(192) + T$ + CHR$(191)
	IF S < 0 THEN T$ = CHR$(218) + T$ + CHR$(217)
	IF X > U THEN X = U
	MID$(M$(G + 1), X - 2 * S) = T$ : MID$(M$(G - 1), X + 2 * S) = T$
	RETURN
	' Send a fireball or arrow (PC$) from (X,Y) in direction (DX,DY), a
	' cell at a time, through floor and blank cells, until it hits the
	' player (see 560), a monster (see 550), or anything else
300	X = X + DX : Y = Y + DY : IF X = PX AND Y = PY THEN GOTO 560
	T$ = MID$(M$(Y), X, 1) : IF INSTR(MC$, T$) THEN U = X : V = Y : GOSUB 870 : GOTO 550
	IF T$ <> "." AND T$ <> " " THEN RETURN
	LOCATE Y + 1, X : PRINT PC$; : SOUND 32767, 1 : GOSUB 800 : GOTO 300
	' Make a door in wall W of room R, 2 or more cells from its corners,
	' with a corner on either side (see Q$, and blank columns between them
	' in a top or bottom wall); it's the room's entrance
	' (EX,EY) if W is WA, or else its exit (LX,LY).  The first room's
	' entrance and the last room's exit are stairs instead, which have no
	' corners.
420	X = X1(R) : IF W = 4 THEN X = X2(R)
	Y = Y1(R) : IF W = 2 THEN Y = Y2(R)
	IF W = 2 OR W = 3 THEN X = X + 4 + 2 * FNR(RW - 4) : GOTO 425
	Y = Y + 2 + FNR(RH - 4)
425	MID$(M$(Y), X, 1) = " "
	IF W = WA THEN EX(R) = X : EY(R) = Y ELSE LX(R) = X : LY(R) = Y
	IF R = 1 AND W = WA THEN MID$(M$(Y), X, 1) = "<" : RETURN
	IF R = N AND W <> WA THEN MID$(M$(Y), X, 1) = ">" : RETURN
	K$ = MID$(Q$, 2 * W - 1, 1) : T$ = MID$(Q$, 2 * W, 1)
	IF W = 2 OR W = 3 THEN MID$(M$(Y), X - 2) = K$ + "   " + T$ : RETURN
	MID$(M$(Y - 1), X, 1) = K$ : MID$(M$(Y + 1), X, 1) = T$
	RETURN
	' Choose a cell (X,Y) in room R for Q + 1 cells across (U is 1) or
	' down (V is 1), with a cell of floor between them and the walls, and
	' set F unless all of them, and every cell next to them, are floor
450	X = X1(R) + 4 + 2 * FNR(RW - 4 - Q * U)
	Y = Y1(R) + 2 + FNR(RH - 4 - Q * V)
	F = 0 : T$ = LEFT$(F$, 5 + 2 * Q * U)
	FOR I = Y - 1 TO Y + 1 + Q * V
	IF MID$(M$(I), X - 2, LEN(T$)) <> T$ THEN F = 1
	NEXT
	RETURN
	' Choose a floor cell (X,Y) in room R, in up to 3 tries (F is set if
	' none of them is floor)
460	Q = 3
461	X = X1(R) + 2 + 2 * FNR(RW - 2) : Y = Y1(R) + 1 + FNR(RH - 2)
	F = MID$(M$(Y), X, 1) <> "." : Q = Q - 1 : IF F AND Q THEN GOTO 461
	Q = 0 : RETURN
	' Make a monster at (X,Y), on the cell that's there, from region R, of
	' one of the first L + 1 types
465	MK = MK + 1 : MX(MK) = X : MY(MK) = Y : MU(MK) = ASC(MID$(M$(Y), X, 1)) : MR(MK) = R
	Z = 1 + FNR(L + 1) : IF Z > 4 THEN Z = 1 + FNR(4)
	MT(MK) = Z : MH(MK) = VAL(MID$("2359", Z, 1)) + L \ 4 : MW(MK) = 0
	MID$(M$(Y), X, 1) = MID$(MC$, Z, 1) : RETURN
	' Pick up item Z (1-3 for food, armor, or a bow) at (X,Y): food gives
	' back 10 strength (up to 20), armor takes 5-10 blows, and a bow (or
	' another one) comes with 3-5 arrows
470	MID$(M$(Y), X, 1) = "." : T$ = "You eat some food."
	IF Z = 1 THEN ST = ST + 10 : IF ST > 20 THEN ST = 20
	IF Z = 2 THEN AR = AR + 5 + FNR(6) : T$ = "You put on some armor."
	IF Z = 3 THEN Z = 3 + FNR(3) : AW = AW + Z : T$ = MID$(STR$(Z), 2) + " arrows."
	IF Z > 2 AND BW = 0 THEN BW = 1 : T$ = "a bow and " + T$
	IF Z > 2 THEN T$ = "You find " + T$
	GOTO 520
	' Display the game's messages (M1$) and the level (at the right) on
	' the top row, and the player's strength, armor, and arrows and a hint
	' about the keys (M2$, at the right) on the bottom row, whenever they
	' change (LT$ and LB$)
500	T$ = LEFT$(M1$ + B$, 71) + RIGHT$(" Level" + STR$(L), 8)
	IF T$ <> LT$ THEN LT$ = T$ : LOCATE 1, 1 : PRINT T$;
	T$ = "Str" + STR$(ST) + "(20)" : IF AR THEN T$ = T$ + "  Armor" + STR$(AR)
	IF BW THEN T$ = T$ + "  Arrows" + STR$(AW)
	T$ = LEFT$(T$ + B$, 79 - LEN(M2$)) + M2$
	IF T$ <> LB$ THEN LB$ = T$ : LOCATE 24, 1 : PRINT T$;
	RETURN
	' Add T$ to this turn's messages
520	M1$ = M1$ + T$ + "  " : RETURN
	' A stone crushes monster J at (U,V) (KT counts the monsters killed)
545	KT = KT + 1 : Z = MT(J) : GOSUB 880 : MX(J) = 0 : MID$(M$(V), U, 1) = "."
	T$ = "The stone crushes the " + KN$ + "!" : GOTO 520
	' Monster J is hit, losing HD strength, and wakes up, or it dies
550	MH(J) = MH(J) - HD : MW(J) = 1 : Z = MT(J) : GOSUB 880
	T$ = "The " + KN$ + " is hit." : IF MH(J) > 0 THEN GOTO 520
	X = MX(J) : Y = MY(J) : MX(J) = 0 : MID$(M$(Y), X, 1) = CHR$(MU(J)) : GOSUB 800 : KT = KT + 1
	T$ = "The " + KN$ + " dies." : GOTO 520
	' The player is hit by KN$, losing HD strength (half as much, if it has
	' armor, which takes the blow), and dies (E is 2) when it has none left
560	T$ = "The " + KN$ + " hits you." : GOSUB 520 : SOUND 200, 1
	IF AR THEN HD = HD \ 2 : AR = AR - 1 : IF AR = 0 THEN T$ = "Your armor falls apart!" : GOSUB 520
	ST = ST - HD : IF ST < 1 THEN ST = 0 : E = 2
	RETURN
	' Get a key (K$, unless we have one) and its move (D, and DX and DY),
	' if any: an arrow key is a null and a scan code, or one of the codes
	' in C$ (from a VT100), and M is followed by two of them (unless MM is
	' set; see 595)
590	IF K$ = "" THEN K$ = INPUT$(1)
	IF K$ = CHR$(0) THEN K$ = K$ + INPUT$(1)
	D = INSTR(C$, K$) : IF ASC(K$) = 0 THEN D = INSTR("KPHM", RIGHT$(K$, 1))
	IF D = 0 AND MM = 0 AND UCASE$(K$) = "M" THEN GOSUB 595
	IF D = 0 THEN RETURN
	DX = 2 * (ASC(MID$("01120202", D, 1)) - 49)
	DY = ASC(MID$("12010022", D, 1)) - 49
	RETURN
	' Get two arrow keys (QD is the first move, QX and QY its direction),
	' and add their directions for the move (D), which is 0 if either one
	' isn't an arrow key (a key that isn't ends it) or they're opposites;
	' K$ is empty, so the key does nothing else (M3$ keeps the hint)
595	MM = 1 : M3$ = M2$ : M2$ = "Press two arrow keys..." : GOSUB 500 : LOCATE PY + 1, PX
	K$ = "" : GOSUB 590 : QD = D : QX = DX : QY = DY : K$ = "" : IF QD THEN GOSUB 590
	MM = 0 : M2$ = M3$ : K$ = "" : IF QD = 0 OR D = 0 THEN D = 0 : RETURN
	D = VAL(MID$("536104728", 3 * SGN(QY + DY) + SGN(QX + DX) + 5, 1)) : RETURN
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
	'      (see 700)
	'   3: objects (stones) of its map for session X, in D more bytes
	'      (see 720), and Y is the next object, or 0 if there are no more
	'
	' A player on our map is displayed there (OX and OY; see 660), and
	' pushes our stone, too, if it's there.  If we're starting (PX is 0),
	' the first player to reply gives us its map (JN is its session
	' number, and JR is set); if we're arriving by the stairs or R (ZA),
	' the first player on our map gives us its objects (see 620).
600	K$ = INKEY$ : IF K$ <> "" THEN RETURN
	IF LOC(2) = 0 THEN GOTO 600
610	Z$ = INPUT$(9, #2) : S = ASC(Z$) AND 63 : ZT = ASC(Z$) \ 64
	ZS = CVL(MID$(Z$, 2, 4)) : X = ASC(MID$(Z$, 7, 1)) : Y = ASC(MID$(Z$, 8, 1))
	D = ASC(RIGHT$(Z$, 1)) : IF ZT = 1 THEN GOSUB 685
	IF ZT < 2 AND PX = 0 AND X > 0 AND JN = 0 THEN SEED = ZS : L = ASC(MID$(Z$, 6, 1)) : JN = S : JR = 1
	ZM = (ZS = SEED) AND (ASC(MID$(Z$, 6, 1)) = (L AND 255))
	IF ZT > 1 THEN GOTO 700
	IF ZM = 0 THEN X = 0
	IF ZA AND X > 0 AND JN = 0 THEN JN = S
	IF OX(S) THEN U = X : V = Y : X = OX(S) : Y = OY(S) : GOSUB 800 : X = U : Y = V
	OX(S) = X : OY(S) = Y
	IF X = 0 OR D = 0 OR PX = 0 THEN RETURN
	DX = 2 * (ASC(MID$("01120202", D, 1)) - 49)
	DY = ASC(MID$("12010022", D, 1)) - 49
	X = X + DX : Y = Y + DY : IF MID$(M$(Y), X, 1) <> "O" THEN RETURN
	IF MID$(M$(Y + DY), X + DX, 1) = "." THEN GOSUB 65
	RETURN
	' Get the objects of the map we're joining from that BROGUE (JN; see
	' 700), up to 40 at a time (ZK is the next one, and ZR is set when
	' they come), asking for each group up to 3 times, a second apart;
	' the first group replaces our objects (ZC is set to clear them)
620	ZK = 1 : ZC = 1
621	ZN = 0
622	ZN = ZN + 1 : IF ZN > 3 THEN RETURN
	PRINT #2, CHR$(SN + 128) + MKL$(SEED) + CHR$(L AND 255) + CHR$(JN) + CHR$(ZK) + CHR$(0);
	ZR = 0 : T = TIMER
623	IF LOC(2) THEN GOSUB 610
	IF ZR AND ZK THEN GOTO 621
	IF ZR THEN RETURN
	IF ABS(TIMER - T) < 1 THEN GOTO 623
	GOTO 622
	' Wait up to a second for a player on the map we've arrived at by the
	' stairs (JN; see 610)
630	T = TIMER
631	IF LOC(2) THEN GOSUB 610
	IF JN = 0 AND ABS(TIMER - T) < 1 THEN GOTO 631
	ZA = 0 : RETURN
	' Start a BROGUE that's joining another on a random floor cell in the
	' first room where no other player is, and tell the others
640	RANDOMIZE
641	X = X1(1) + 2 + 2 * FNR((X2(1) - X1(1)) \ 2 - 1)
	Y = Y1(1) + 1 + FNR(Y2(1) - Y1(1) - 1) : F = 0
	FOR I = 1 TO 32 : IF OX(I) = X AND OY(I) = Y THEN F = 1
	NEXT
	IF F OR MID$(M$(Y), X, 1) <> "." THEN GOTO 641
	PX = X : PY = Y : JR = 0 : GOSUB 685 : U = PX : V = PY : GOSUB 810
	RETURN
	' Display the other players on our map, except where a stone is
660	FOR I = 1 TO 32 : X = OX(I) : Y = OY(I) : IF X = 0 THEN GOTO 665
	IF MID$(M$(Y), X, 1) <> "O" THEN LOCATE Y + 1, X : PRINT MID$(N$, I, 1);
665	NEXT
	RETURN
	' Ask the other BROGUEs who's there (they'll all reply), or send our
	' position (and the direction of a push, ZD; see 610) as one write,
	' so that each one gets all of it or none of it
680	FOR J = 1 TO 32 : OX(J) = 0 : NEXT : Z = 64
685	PRINT #2, CHR$(SN + Z) + MKL$(SEED) + CHR$(L AND 255) + CHR$(PX) + CHR$(PY) + CHR$(ZD);
	Z = 0 : ZD = 0
	RETURN
	' Send the objects of our map, from object ZQ on (see 750), to the
	' BROGUE that asked for them (S), if it asked us (X), up to 40 in one
	' message (D is the next one, or 0 if there are no more)
700	IF ZT = 3 THEN GOTO 720
	IF X <> SN OR ZM = 0 OR PX = 0 THEN RETURN
	ZQ = Y : IF ZQ = 1 THEN ZC = 0 : GOSUB 750
	T$ = MID$(TS$, 2 * ZQ - 1, 80) : D = ZQ + LEN(T$) \ 2
	IF 2 * D > LEN(TS$) THEN D = 0
	PRINT #2, CHR$(SN + 192) + MKL$(SEED) + CHR$(L AND 255) + CHR$(S) + CHR$(D) + CHR$(LEN(T$)) + T$;
	RETURN
	' Objects of the map we're joining, if they're the ones we asked for
	' (the next one, Y, is past ours, ZK): the first ones replace all of
	' ours
720	T$ = "" : IF D THEN T$ = INPUT$(D, #2)
	IF X <> SN OR S <> JN OR ZM = 0 OR (Y > 0 AND Y <= ZK) THEN RETURN
	ZK = Y : ZR = 1 : IF ZC THEN GOSUB 750
	FOR J = 1 TO LEN(T$) STEP 2
	X = ASC(MID$(T$, J, 1)) : Y = ASC(MID$(T$, J + 1, 1))
	MID$(M$(Y), X, 1) = "O" : GOSUB 800
	NEXT
	RETURN
	' Clear the objects (stones) in our map's rooms if ZC is set, or else
	' list them in TS$, 2 bytes each (the column and the row)
750	TS$ = ""
	FOR R = 1 TO N : FOR Y = Y1(R) + 1 TO Y2(R) - 1
	FOR X = X1(R) + 2 TO X2(R) - 2 STEP 2
	IF MID$(M$(Y), X, 1) <> "O" THEN GOTO 755
	IF ZC THEN MID$(M$(Y), X, 1) = "." : GOSUB 800
	IF ZC = 0 THEN TS$ = TS$ + CHR$(X) + CHR$(Y)
755	NEXT X, Y, R
	ZC = 0 : RETURN
	' Display cell (X,Y), or a blank if it's hidden (see HC$) and isn't
	' next to the player
800	O$ = MID$(M$(Y), X, 1)
	IF INSTR(HC$, MID$(DK$(Y), X, 1)) AND (ABS(X - PX) > 2 OR ABS(Y - PY) > 1) THEN O$ = " "
	LOCATE Y + 1, X : PRINT O$; : RETURN
	' Display the cells around (U,V) again, if any of them are hidden,
	' along with the columns between them (where a wall continues)
810	T$ = MID$(DK$(V - 1), U - 2, 5) + MID$(DK$(V), U - 2, 5) + MID$(DK$(V + 1), U - 2, 5)
	F = 0 : FOR J = 1 TO LEN(HC$) : IF INSTR(T$, MID$(HC$, J, 1)) THEN F = 1
	NEXT : IF F = 0 THEN RETURN
	FOR Y = V - 1 TO V + 1 : FOR X = U - 2 TO U + 2 : GOSUB 800 : NEXT X, Y
	RETURN
	' Display the map, except for the hidden cells, and the cells next to
	' the player
820	FOR Y = 1 TO 22 : T$ = M$(Y)
	FOR X = 1 TO 80 : IF INSTR(HC$, MID$(DK$(Y), X, 1)) THEN MID$(T$, X, 1) = " "
	NEXT
	IF T$ <> B$ THEN LOCATE Y + 1, 1 : PRINT LEFT$(T$, 80);
	NEXT : U = PX : V = PY : GOTO 810
	' Get the player's region (PR, or 0 if it's in none), and display it
	' if the player hasn't been in it yet
825	Z$ = MID$(DK$(PY), PX, 1) : PR = 0 : IF Z$ = " " THEN RETURN
	PR = (ASC(Z$) - 48) MOD 48 : Z$ = CHR$(48 + PR)
	' Display region Z$ (a number in DK$) if it's hidden, and remove it
	' from HC$: each run of its cells in a row is displayed at once
830	I = INSTR(HC$, Z$) : IF I = 0 THEN RETURN
	HC$ = LEFT$(HC$, I - 1) + MID$(HC$, I + 1)
	FOR Y = 1 TO 22 : X = INSTR(DK$(Y), Z$)
831	IF X = 0 THEN GOTO 834
	K = X
832	K = K + 1 : IF MID$(DK$(Y), K, 1) = Z$ THEN GOTO 832
	LOCATE Y + 1, X : PRINT MID$(M$(Y), X, K - X); : X = INSTR(K, DK$(Y), Z$) : GOTO 831
834	NEXT : RETURN
	' Mark columns C1-C2 of rows R1-R2 in DK$ with Z$
840	IF R1 > R2 THEN SWAP R1, R2
	FOR J = R1 TO R2 : MID$(DK$(J), C1) = STRING$(C2 - C1 + 1, Z$) : NEXT : RETURN
	' The monsters' turn: every monster in the player's region (PR; see
	' 825) wakes up, and every one that's awake fights the player if it's
	' next to it (a hit, 2 times in 3, takes 1 to the most for its type),
	' or else an imp in line with it throws a fireball half the time (it
	' takes 1-3), or moves a cell toward it (the diagonal, or else across
	' or down); a troll does any of these only every other turn (TN)
850	TN = TN + 1 : GOSUB 825
	FOR MI = 1 TO MK : GOSUB 851 : NEXT
	RETURN
851	X = MX(MI) : Y = MY(MI) : Z = MT(MI) : IF MR(MI) = PR THEN MW(MI) = 1
	IF X = 0 OR MW(MI) = 0 OR E THEN RETURN
	IF Z = 4 AND (TN AND 1) THEN RETURN
	U = PX - X : V = PY - Y : GOSUB 880
	IF ABS(U) < 3 AND ABS(V) < 2 THEN GOTO 856
	IF Z = 2 AND (U = 0 OR V = 0 OR ABS(U) = 2 * ABS(V)) AND FNR(2) = 0 THEN GOTO 857
	DX = 2 * SGN(U) : DY = SGN(V) : U = X + DX : V = Y + DY : GOSUB 860
	IF F = 0 AND DX <> 0 AND DY <> 0 THEN U = X + DX : V = Y : GOSUB 860 : IF F = 0 THEN U = X : V = Y + DY : GOSUB 860
	RETURN
856	IF FNR(3) THEN HD = 1 + FNR(VAL(MID$("1134", Z, 1))) : GOTO 560
	T$ = "The " + KN$ + " misses." : GOTO 520
857	DX = 2 * SGN(U) : DY = SGN(V) : KN$ = "fireball" : PC$ = "*" : HD = 1 + FNR(3) : GOTO 300
	' Move monster MI from (X,Y) to (U,V), if it's floor or blank (F is
	' set if it moves)
860	F = 0 : T$ = MID$(M$(V), U, 1) : IF T$ <> "." AND T$ <> " " THEN RETURN
	MID$(M$(Y), X, 1) = CHR$(MU(MI)) : GOSUB 800 : MU(MI) = ASC(T$)
	X = U : Y = V : MX(MI) = X : MY(MI) = Y : MID$(M$(Y), X, 1) = MID$(MC$, MT(MI), 1)
	GOSUB 800 : F = 1 : RETURN
	' Find the monster (J) at (U,V)
870	J = MK
871	IF J AND (MX(J) <> U OR MY(J) <> V) THEN J = J - 1 : GOTO 871
	RETURN
	' The name (KN$) of monster type Z
880	KN$ = MID$("rat   imp   goblintroll ", 6 * Z - 5, 6)
	KN$ = LEFT$(KN$, INSTR(KN$ + " ", " ") - 1) : RETURN
	' Display the keys and symbols (DATA) in a box in the middle of the
	' map rows (which VIEW PRINT lets CLS clear), until a key is pressed,
	' and then the map again
900	GOSUB 908 : RESTORE : Y = 4 : T$ = CHR$(218) + STRING$(60, H$) + CHR$(191) : GOSUB 905
	FOR I = 1 TO 14 : READ T$ : T$ = V$ + LEFT$("  " + T$ + B$, 60) + V$ : GOSUB 905 : NEXT
	T$ = CHR$(192) + STRING$(60, H$) + CHR$(217) : GOSUB 905
	K$ = "" : MM = 1 : GOSUB 590 : MM = 0 : GOSUB 908 : GOSUB 820 : GOTO 50
905	LOCATE Y, 10 : PRINT T$; : Y = Y + 1 : RETURN
908	VIEW PRINT 2 TO 23 : CLS : VIEW PRINT : RETURN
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
	DATA "               Press any key to continue"
990	END 80 ' BERR_USAGE
