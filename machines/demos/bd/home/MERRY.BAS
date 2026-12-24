	' MERRY.BAS: a Christmas tree for the BASIC-DOS home page
	'
	' Draws a greeting on row 1 of an 80-column color console, a star, a
	' tree with a trunk, and presents, which end on row 23, so that the
	' prompt that follows the program doesn't scroll anything away.
	'
	' The tree is three tiers of needles: the first DATA line has each
	' tier's rows, the half-width (H) of its first row, and how much
	' wider each row is than the last.  The needles mostly lean away from
	' the middle (L$ for the left half and R$ for the right), a garland
	' crosses each tier (the other way in the second one), and every row
	' gets an ornament (one of O$, in a random bright color) for every 6
	' columns or so; about half of them are lights, which blink (16 added
	' to the color), and go on blinking after the program ends.  Snow
	' (one of F$) falls on either side.
	'
	' The other DATA lines have each present's column, the width of each
	' half of it (beside the ribbon), the rows below its lid, and the
	' colors of the box and the ribbon.
	'
	DEFINT A-Z
	IF ARG$(1) <> "" THEN GOTO 990
	DEF FNR(N) = RND% MOD N
	' The BIOS tick count, which RANDOMIZE uses by default, is the same
	' every time a web page's machine starts, but the time of day isn't
	RANDOMIZE TIMER * 100
	L$ = "/////////////\\^" : R$ = "\\\\\\\\\\\\\//'"
	O$ = "oO@*0" + CHR$(4) + CHR$(15) : F$ = ".'.*"
	COLOR 7, 0 : CLS : LOCATE 1, 18, 0
	S$ = "Merry Christmas"
	FOR I = 1 TO 15 : COLOR 12 - 2 * (I AND 1)
	PRINT MID$(S$, I, 1); : NEXT
	COLOR 15 : PRINT " from "; : COLOR 14 : PRINT "BASICDOS.COM";
	COLOR 15 : PRINT " and "; : COLOR 11 : PRINT "PCJS.ORG";
	COLOR 30 : LOCATE 2, 39 : PRINT "\|/"; : LOCATE 3, 37 : PRINT "-->";
	COLOR 14 : PRINT "*"; : COLOR 30 : PRINT "<--";
	Y = 4
	FOR T = 1 TO 3 : READ N, H, S
	FOR I = 1 TO N : GOSUB 100 : Y = Y + 1 : H = H + S : NEXT I, T
	DATA 5, 1, 2, 6, 4, 3, 6, 10, 4
	COLOR 6
	FOR Y = 21 TO 23 : LOCATE Y, 39 : PRINT "|##|"; : NEXT
	FOR P = 1 TO 6 : READ X, K, B, C, D : GOSUB 200 : NEXT
	DATA 12,3,2,12,14, 22,2,1,11,13, 30,2,2,14,9
	DATA 44,2,1,13,15, 52,4,2,9,14, 64,1,2,15,12
	COLOR 14, 0 : LOCATE 24, 1, 1 : END
	' Draw row I of tier T (which has N rows) at Y, where the tree is H
	' columns wide on each side of the middle, and then its part of the
	' garland (G columns, X columns from the edge), its ornaments, and 2
	' snowflakes on either side
100	T$ = "" : W = 2 * H - 2
	FOR J = 1 TO H - 1 : T$ = T$ + MID$(L$, 1 + FNR(16), 1) : NEXT
	FOR J = 1 TO H - 1 : T$ = T$ + MID$(R$, 1 + FNR(16), 1) : NEXT
	LOCATE Y, 41 - H : COLOR 10 : PRINT "/"; : COLOR 2 : PRINT T$;
	COLOR 10 : PRINT "\";
	X = (I - 1) * W \ N : G = I * W \ N - X : IF T = 2 THEN X = W - X - G
	COLOR 14 : LOCATE Y, 42 - H + X : PRINT STRING$(G, "~");
	FOR J = 1 TO W \ 6
	C = 9 + FNR(7) : IF C = 10 THEN C = 12
	COLOR C + 16 * FNR(2) : LOCATE Y, 42 - H + FNR(W)
	PRINT MID$(O$, 1 + FNR(7), 1);
	NEXT
	FOR J = 0 TO 3
	COLOR 7 + 8 * FNR(2) : X = 1 + FNR(38 - H) : IF J > 1 THEN X = 80 - X
	LOCATE Y, X : PRINT MID$(F$, 1 + FNR(4), 1);
	NEXT
	RETURN
	' Draw a present at column X, on rows 23-B through 23: its lid (with
	' a bow) and B rows below it, each with K columns on either side of
	' the ribbon, in colors C (the box) and D (the ribbon)
200	FOR I = 0 TO B
	U$ = " " : IF I = 0 OR I = B THEN U$ = "_"
	E$ = "|" : Q$ = "||" : IF I = 0 THEN E$ = "" : Q$ = "\/"
	COLOR C : LOCATE 23 - B + I, X - (I = 0)
	PRINT E$; STRING$(K, U$); : COLOR D : PRINT Q$;
	COLOR C : PRINT STRING$(K, U$); E$;
	NEXT
	RETURN
990	END 80 ' BERR_USAGE
