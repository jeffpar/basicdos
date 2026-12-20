	' CDTESTS.BAS: runs the programs on a CD-ROM, to test BASIC-DOS's
	' robustness
	'
	'   CDTESTS [/A:adapter] [/N] [/R] [/S:n] [/T:seconds]
	'     [drive:][path]filespec
	'
	' Its options come before filespec, as START's come before its program.
	' Unless /N is given, it first asks PCjs (with a DOS statement that
	' PCjs answers; see intDOS() in its fdc.js) to load blank diskettes
	' into drives A: and B:.  Then, on the drive (D: if none is given),
	' which should already hold a CD-ROM, the directory (path, or the
	' drive's current directory) and every directory below it are visited,
	' in order, and each COM, EXE, and BAS file that matches filespec (eg,
	' *.* for all of them, or *.BAS for just BAS files) is run, from its
	' own directory, in a new session, by START (an EXE with V86 MSDOS,
	' unless /R is given to run it directly, and a BAS with a new COMMAND),
	' which runs until it ends, or with /T, until it ends or the time runs
	' out, when it's ended with KILL.  /A puts their consoles on another
	' adapter, as START's /A does (eg, /A:CGA, so that they run on the
	' Color Display while this runs on the Monochrome Display, or with
	' START's settings, /A:CGA,40,12 for smaller consoles).  Each program's
	' number, name, and how it ended are displayed and added to
	' \CDTESTS.LOG on the current drive, and /S:n skips the first n
	' programs (eg, to continue after the one that stopped a previous run).
	' Since nothing is known about the programs, nothing passes or fails:
	' the test is that the system keeps running.
	'
	' The directories being walked are kept as in TREE.BAS: each level (L)
	' has its path (P$), where its subdirectory names begin in N$ (B), how
	' many there are (C), and which is next (I).
	'
	DEFINT A-Z : DEFDBL T
	DIM P$(16), B(16), C(16), I(16), N$(400), F$(200)
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	S$ = "" : AD$ = "" : U = 1 : R = 0 : K = 0 : SE = 0
	J = 1 : A$ = UCASE$(ARG$(1))
	WHILE A$ <> ""
	' Nothing can follow the filespec
	IF S$ <> "" THEN GOTO 990
	IF A$ = W$ + "N" THEN U = 0 : GOTO 5
	IF A$ = W$ + "R" THEN R = 1 : GOTO 5
	Y$ = LEFT$(A$, 3) : V = VAL(MID$(A$, 4))
	IF Y$ = W$ + "S:" THEN K = V : GOTO 5
	' A time of 0 (or none) is invalid
	IF Y$ = W$ + "T:" AND V > 0 THEN SE = V : GOTO 5
	' START checks /A only when it runs a program, so check its adapter's
	' name now (its settings, if any, follow a comma)
	V$ = MID$(A$, 4) + "," : V$ = " " + LEFT$(V$, INSTR(V$, ",") - 1) + " "
	V = INSTR(" MDA CGA COM1 COM2 COM3 COM4 ", V$)
	IF Y$ = W$ + "A:" AND V THEN AD$ = A$ : GOTO 5
	' Any other option, or an invalid time, is an error
	IF LEFT$(A$, 1) = W$ THEN GOTO 990
	S$ = A$
5	J = J + 1 : A$ = UCASE$(ARG$(J))
	WEND
	PC$ = MID$(CURDIR$, 3, 1) : CD$ = LEFT$(CURDIR$, 2)
	G$ = CD$ + PC$ + "CDTESTS.LOG" : X$ = CD$ + PC$ + "CDTESTS.TMP"
	IF S$ = "" THEN GOTO 990
	D$ = "D:" : IF MID$(S$, 2, 1) <> ":" THEN GOTO 6
	D$ = LEFT$(S$, 2) : S$ = MID$(S$, 3)
6	' The filespec (FS$) follows the path's last backslash, if any
	J = 0 : V = INSTR(S$, PC$)
	WHILE V
	J = V : V = INSTR(J + 1, S$, PC$)
	WEND
	FS$ = MID$(S$, J + 1) : S$ = LEFT$(S$, J)
	IF FS$ = "" THEN GOTO 990
	IF U = 0 THEN GOTO 8
	U = 2 : ON ERROR GOTO 900
	' Blank diskettes in A: and B: keep a program that looks for a diskette
	' from stopping every session at a critical error prompt (eg, "Not
	' ready error reading drive A"), which only the user could answer
	A$ = "A:" : R$ = "Empty Diskette (1.2M)" : GOSUB 80
	A$ = "B:" : R$ = "Empty Diskette (1.44M)" : GOSUB 80
	U = 1
	' Read both diskettes, and then record drive A:'s media state (in the
	' BIOS data area at 40:90h), which each program should leave alone (see
	' line 400)
	E$ = DIR$("A:*.*") : E$ = DIR$("B:*.*")
	DEF SEG = 0 : MA = PEEK(&H490) : DEF SEG
	' Make the drive current, so that each program's directory can be made
	' current, too (a new session gets our current drive and directories)
8	ON ERROR GOTO 900
	' Selecting a drive that doesn't exist is error 53, but DIR$ says 77
	E$ = DIR$(D$ + "*.*", &H16)
	DOS &HE00, 0, 0, ASC(D$) - 65
	' A path that doesn't start at the root starts at the drive's current
	' directory (and so does no path at all), which is restored at the end
	OD$ = CURDIR$ : Y$ = MID$(OD$, 3) : IF LEN(Y$) > 1 THEN Y$ = Y$ + PC$
	IF LEFT$(S$, 1) <> PC$ THEN S$ = Y$ + S$
	N = 0 : L = 0 : P$(0) = D$ + S$ : B(0) = 0
	' Check that the directory exists (DIR$ just finds nothing if not)
	H$ = P$(0) : IF LEN(H$) > 3 THEN H$ = LEFT$(H$, LEN(H$) - 1)
	DOS &H3B00, 0, 0, H$
	GOSUB 50
	' Visit the next subdirectory at level L, or if there are no more, go
	' back to the previous level
10	IF I(L) < C(L) THEN GOTO 20
	L = L - 1
	IF L >= 0 THEN GOTO 10
	GOSUB 300
	PRINT "CDTESTS visited"; N; "programs" :>> G$
	PRINT "CDTESTS visited"; N; "programs"
	END
20	J = B(L) + I(L) : I(L) = I(L) + 1
	IF L = 16 THEN GOTO 10
	P$(L + 1) = P$(L) + N$(J) + PC$ : B(L + 1) = B(L) + C(L) : L = L + 1
	GOSUB 50
	GOTO 10
50	' List the subdirectories (in N$, starting at B(L)) and the programs
	' that match FS$ (in F$) of P$(L), and then run the programs
	C(L) = 0 : I(L) = 0 : M = 0
	E$ = DIR$(P$(L) + "*.*", &H16)
	WHILE E$ <> ""
	A$ = MID$(E$, 10)
	IF (ASC(E$) AND &H10) = 0 OR A$ = "." OR A$ = ".." THEN GOTO 55
	IF B(L) + C(L) < 400 THEN N$(B(L) + C(L)) = A$ : C(L) = C(L) + 1
55	E$ = DIR$
	WEND
	E$ = DIR$(P$(L) + FS$, 6)
	WHILE E$ <> ""
	A$ = MID$(E$, 10) : Y$ = MID$(A$, INSTR(A$ + ".", ".") + 1)
	IF Y$ <> "COM" AND Y$ <> "EXE" AND Y$ <> "BAS" OR M = 200 THEN GOTO 60
	F$(M) = A$ : M = M + 1
60	E$ = DIR$
	WEND
	IF M = 0 THEN RETURN
	H$ = P$(L) : IF LEN(H$) > 3 THEN H$ = LEFT$(H$, LEN(H$) - 1)
	DOS &H3B00, 0, 0, H$
	FOR E = 0 TO M - 1
	N = N + 1 : IF N > K THEN GOSUB 100
	NEXT
	RETURN
80	' Ask PCjs to load disk R$ into drive A$ (an error if it can't)
	Y$ = "LOAD " + A$ + " " + R$
	DOS &H7F00, &H4350, &H534A, Y$
	RETURN
100	' Run program F$(E), and wait for its session to end, or end it
	H$ = F$(E) : Q$ = "#" + MID$(STR$(N), 2) + " " + P$(L) + H$
	PRINT Q$ :>> G$
	PRINT Q$; : GOSUB 200 : O$ = Z$
	Y$ = RIGHT$(H$, 3) : TS = TIMER
	IF AD$ <> "" THEN GOTO 105
	IF Y$ <> "EXE" OR R THEN START H$ ELSE START V86 MSDOS H$
	GOTO 106
105	' START's switches can't be variables, but a program's arguments can
	IF Y$ <> "EXE" OR R THEN COMMAND.COM /C START AD$ H$ : GOTO 106
	COMMAND.COM /C START AD$ V86 MSDOS H$
106	IF ERRORLEVEL THEN Q$ = "not started" : GOTO 150
	' The new session is the one that START didn't list before
	GOSUB 200 : Q = 0 : J = 2
	WHILE J < LEN(Z$)
	E2 = INSTR(J, Z$, " ") : Y$ = MID$(Z$, J - 1, E2 - J + 2)
	IF INSTR(O$, Y$) = 0 THEN Q = VAL(Y$)
	J = E2 + 1
	WEND
	Q$ = " " + MID$(STR$(Q), 2) + " "
	' Wait for the session to end, or for the time to run out
110	IF Q = 0 OR INSTR(Z$, Q$) = 0 THEN Q$ = "ended" : GOTO 150
	IF TIMER < TS THEN TS = TS - 86400
	' Without /T, wait until the session ends
	IF SE > 0 AND TIMER - TS >= SE THEN GOTO 120
	' Sleep for a second with DOS, rather than loading SLEEP.COM
	DOS &H9900, 0, 0, 1000 ' DOS_UTL_SLEEP
	GOSUB 200 : GOTO 110
120	Q$ = MID$(STR$(Q), 2) : COMMAND.COM /C KILL Q$
	' Wait for the session to close (up to 10 seconds), so that the next
	' session isn't mistaken for it
	Q$ = " " + Q$ + " " : V = 0
130	GOSUB 200 : IF INSTR(Z$, Q$) = 0 THEN Q$ = "killed" : GOTO 150
	V = V + 1 : IF V < 10 THEN DOS &H9900, 0, 0, 1000 : GOTO 130
	Q$ = "not killed"
150	Q$ = Q$ + " (" + MID$(STR$(INT(TIMER - TS)), 2) + "s)"
	PRINT ": "; Q$
	PRINT "  "; Q$ :>> G$
	IF MA THEN GOSUB 400
	RETURN
200	' List the numbers of the sessions with programs in Z$ (eg, " 1 3 ")
	START > X$
	OPEN X$ FOR INPUT AS #1 : Y$ = INPUT$(LOF(1), #1) : CLOSE #1
	' Skip the headings (each session's number ends in column 7, after
	' any "*", which we skip, too)
	Z$ = " " : J = INSTR(Y$, CHR$(10)) + 1
	WHILE J > 0 AND J < LEN(Y$)
	P = J + 5 - (MID$(Y$, J + 5, 1) = "*")
	Z$ = Z$ + MID$(STR$(VAL(MID$(Y$, P, 2))), 2) + " "
	J = INSTR(J, Y$, CHR$(10)) : IF J THEN J = J + 1
	WEND
	RETURN
300	' Restore the drive's current directory, and make ours current again
	IF OD$ <> "" THEN DOS &H3B00, 0, 0, OD$
	DOS &HE00, 0, 0, ASC(CD$) - 65
	RETURN
400	' Stop if a program changed drive A:'s media state (40:90h), or the
	' diskette parameter table that BASIC-DOS keeps at 0:522h (the INT 1Eh
	' vector must still point to it, and since BASIC-DOS sets its sectors
	' per track for every diskette transfer, that must be 15 or 18, for the
	' blank diskettes)
	DEF SEG = 0 : V = PEEK(&H490) : Y = PEEK(&H526)
	J = PEEK(&H78) + 256 * PEEK(&H79) + PEEK(&H7A) + PEEK(&H7B) : DEF SEG
	IF V = MA AND (Y = 15 OR Y = 18) AND J = &H522 THEN RETURN
	Y$ = "Diskette state changed: 40:90h = " + HEX$(V) + "h (was " + HEX$(MA)
	Y$ = Y$ + "h), sectors per track =" + STR$(Y) + ", INT 1Eh at " + HEX$(J)
	PRINT Y$ :>> G$
	PRINT Y$ : GOSUB 300 : END 1
900	CLOSE
	IF U = 2 THEN GOTO 910
	GOSUB 300
	Y$ = "Invalid drive " + D$ + " at line" + STR$(ERL)
	IF ERR = 77 THEN PRINT Y$ : END ERR ' BERR_BADDRIVE
	Y$ = "Unable to find " + P$(L)
	IF ERR = 75 AND P$(0) <> "" THEN PRINT Y$ : END ERR ' BERR_PATHFILE
	PRINT "CDTESTS error"; ERR; "at line"; ERL : END ERR
910	' A load failed
	Y$ = "Unable to load " + R$ + " without PCjs"
	IF ERR = 5 THEN PRINT Y$ : END ERR ' BERR_ILLFUNC
	Y$ = "Invalid drive " + A$ + " at line" + STR$(ERL)
	IF ERR = 77 THEN PRINT Y$ : END ERR ' BERR_BADDRIVE
	PRINT "Unable to find "; R$ : END ERR ' BERR_NOFILE
990	' CDTESTS isn't a distribution file, so HELP has no entry for it (and
	' END 80 would display just "Syntax error"); it displays its own usage
	PRINT "Usage: CDTESTS ["; W$; "A:adapter] ["; W$; "N] ["; W$; "R] [";
	PRINT W$; "S:n] ["; W$; "T:seconds]"
	PRINT "               [drive:][path]filespec"
	PRINT "Runs each COM, EXE, and BAS file that matches filespec (eg, *.*"
	PRINT "or *.BAS) in path (or the current directory) and below, on the"
	PRINT "drive (D: if none), each in a new session, with START."
	PRINT "Options:"
	PRINT "  "; W$; "A:adapter  Run them on adapter (eg, CGA or CGA,40,12)"
	PRINT "  "; W$; "N          Don't load blank diskettes"
	PRINT "  "; W$; "R          Run EXE files directly, not with MSDOS"
	PRINT "  "; W$; "S:n        Skip the first n programs"
	PRINT "  "; W$; "T:seconds  End each one after seconds"
	END 1
