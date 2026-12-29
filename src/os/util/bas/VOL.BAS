	' VOL.BAS: displays the volume label of a drive
	'
	'   VOL [drive:]
	'
	' The label is found with DIR$ (attribute 8 finds only the volume
	' label), which returns it in NAME.EXT form, so its first 8 characters
	' are put back together with the rest.
	'
	DEFINT A-Z
	D$ = UCASE$(ARG$(1)) : IF D$ = "" THEN D$ = LEFT$(CURDIR$, 2)
	IF LEN(D$) <> 2 OR RIGHT$(D$, 1) <> ":" THEN GOTO 990
	ON ERROR GOTO 900
	F$ = DIR$(D$ + MID$(CURDIR$, 3, 1) + "*.*", 8)
	ON ERROR GOTO 0
	IF F$ = "" THEN PRINT "Volume in drive "; LEFT$(D$, 1); " has no label" : END
	N$ = MID$(F$, 10) : I = INSTR(N$, ".")
	IF I THEN N$ = LEFT$(LEFT$(N$, I - 1) + SPACE$(8), 8) + MID$(N$, I + 1)
	PRINT "Volume in drive "; LEFT$(D$, 1); " is "; N$
	END
900	' DIR$ reports only an invalid drive
	X = 77 : MS$ = "Invalid drive" ' BERR_BADDRIVE
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	MS$ = "Invalid argument: " + D$ : IF LEFT$(D$, 1) = W$ THEN MS$ = "Invalid switch: " + D$
	GOTO 980
