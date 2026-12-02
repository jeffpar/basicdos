	' CDTEST.BAS: runs every program on a CD-ROM, to test BASIC-DOS's
	' robustness
	'
	'   CDTEST [drive:][path] [/N] [/R] [/S:n] [/T:seconds]
	'
	' Unless /N is given, it first asks PCjs (with a DOS statement that
	' PCjs answers; see intDOS() in its fdc.js) to load the PC-SIG Library
	' CD-ROM (8th Edition) into the drive (D: if none is given), and blank
	' diskettes into drives A: and B:.  Then every directory on the drive
	' (or below path) is visited, in order, and each COM, EXE, and BAS file
	' in it is run, from its own directory, in a new session (as START
	' would: an EXE with V86 MSDOS, unless /R is given for real mode, and a
	' BAS with COMMAND /C), which is ended with KILL if it's still running
	' after 10 seconds (or /T's).  Each program's number, name, and how it
	' ended are displayed and added to \CDTEST.LOG on the current drive,
	' and /S:n skips the first n programs (eg, to continue after the one
	' that stopped a previous run).  Since nothing is known about the
	' programs, nothing passes or fails: the test is that the system keeps
	' running.
	'
	' The directories being walked are kept as in TREE.BAS: each level (L)
	' has its path (P$), where its subdirectory names begin in N$ (B), how
	' many there are (C), and which is next (I).
	'
	DEFINT A-Z : DEFDBL T
	DIM P$(16), B(16), C(16), I(16), N$(400), F$(200)
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	S$ = "" : U = 1 : R = 0 : K = 0 : SE = 10
	J = 1 : A$ = UCASE$(ARG$(1))
	WHILE A$ <> ""
	IF A$ = W$ + "N" THEN U = 0 : GOTO 5
	IF A$ = W$ + "R" THEN R = 1 : GOTO 5
	Y$ = LEFT$(A$, 3) : V = VAL(MID$(A$, 4))
	IF Y$ = W$ + "S:" THEN K = V : GOTO 5
	IF Y$ = W$ + "T:" THEN SE = V : IF SE > 0 THEN GOTO 5
	' Any other option, a second path, or an invalid time is an error
	IF LEFT$(A$, 1) = W$ OR S$ <> "" OR SE < 1 THEN GOTO 990
	S$ = A$
5	J = J + 1 : A$ = UCASE$(ARG$(J))
	WEND
	PC$ = MID$(CURDIR$, 3, 1) : CD$ = LEFT$(CURDIR$, 2)
	G$ = CD$ + PC$ + "CDTEST.LOG" : X$ = CD$ + PC$ + "CDTEST.TMP"
	IF S$ = "" THEN S$ = "D:"
	IF MID$(S$, 2, 1) <> ":" THEN GOTO 990
	D$ = LEFT$(S$, 2) : IF LEN(S$) = 2 THEN S$ = S$ + PC$
	IF RIGHT$(S$, 1) <> PC$ THEN S$ = S$ + PC$
	IF U = 0 THEN GOTO 8
	U = 2 : ON ERROR GOTO 900
	A$ = D$ : R$ = "PC-SIG Library CD-ROM 8th Edition (April 1990)"
	GOSUB 80
	' Blank diskettes in A: and B: keep a program that looks for a diskette
	' from stopping every session at a critical error prompt (eg, "Not
	' ready error reading drive A"), which only the user could answer
	A$ = "A:" : R$ = "Empty Diskette (1.2M)" : GOSUB 80
	A$ = "B:" : R$ = "Empty Diskette (1.44M)" : GOSUB 80
	U = 1
	' Make the drive current, so that each program's directory can be made
	' current, too (a new session gets our current drive and directories)
8	ON ERROR GOTO 900
	DOS &HE00, 0, 0, ASC(D$) - 65
	N = 0 : L = 0 : P$(0) = S$ : B(0) = 0
	GOSUB 50
	' Visit the next subdirectory at level L, or if there are no more, go
	' back to the previous level
10	IF I(L) < C(L) THEN GOTO 20
	L = L - 1
	IF L >= 0 THEN GOTO 10
	DOS &HE00, 0, 0, ASC(CD$) - 65
	PRINT "CDTEST visited"; N; "programs" :>> G$
	PRINT "CDTEST visited"; N; "programs"
	END
20	J = B(L) + I(L) : I(L) = I(L) + 1
	IF L = 16 THEN GOTO 10
	P$(L + 1) = P$(L) + N$(J) + PC$ : B(L + 1) = B(L) + C(L) : L = L + 1
	GOSUB 50
	GOTO 10
50	' List the programs (in F$) and subdirectories (in N$, starting at
	' B(L)) of P$(L), and then run the programs
	C(L) = 0 : I(L) = 0 : M = 0
	E$ = DIR$(P$(L) + "*.*", &H16)
	WHILE E$ <> ""
	A$ = MID$(E$, 10)
	IF (ASC(E$) AND &H10) = 0 THEN GOTO 55
	IF A$ = "." OR A$ = ".." OR B(L) + C(L) >= 400 THEN GOTO 60
	N$(B(L) + C(L)) = A$ : C(L) = C(L) + 1
	GOTO 60
55	Y$ = MID$(A$, INSTR(A$ + ".", ".") + 1)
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
	IF Y$ = "COM" OR (Y$ = "EXE" AND R) THEN START H$
	IF Y$ = "EXE" AND R = 0 THEN START V86 MSDOS H$
	IF Y$ = "BAS" THEN START COMMAND /C H$
	IF ERRORLEVEL THEN Q$ = "not started" : GOTO 150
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
	IF TIMER - TS >= SE THEN GOTO 120
	SLEEP 1
	GOSUB 200 : GOTO 110
120	Q$ = MID$(STR$(Q), 2) : COMMAND /C KILL Q$
	' Wait for the session to close (up to 10 seconds), so that the next
	' session isn't mistaken for it
	Q$ = " " + Q$ + " " : V = 0
130	GOSUB 200 : IF INSTR(Z$, Q$) = 0 THEN Q$ = "killed" : GOTO 150
	V = V + 1 : IF V < 10 THEN SLEEP 1 : GOTO 130
	Q$ = "not killed"
150	Q$ = Q$ + " (" + MID$(STR$(INT(TIMER - TS)), 2) + "s)"
	PRINT ": "; Q$
	PRINT "  "; Q$ :>> G$
	RETURN
200	' List the numbers of the sessions with programs in Z$ (eg, " 1 3 ")
	START > X$
	OPEN X$ FOR INPUT AS #1 : Y$ = INPUT$(LOF(1), #1) : CLOSE #1
	Z$ = " " : J = 1
	WHILE J > 0 AND J < LEN(Y$)
	Z$ = Z$ + MID$(STR$(VAL(MID$(Y$, J + 1, 2))), 2) + " "
	J = INSTR(J, Y$, CHR$(10)) : IF J THEN J = J + 1
	WEND
	RETURN
900	CLOSE
	IF U = 2 THEN GOTO 910
	DOS &HE00, 0, 0, ASC(CD$) - 65
	PRINT "CDTEST error"; ERR; "at line"; ERL : END ERR
910	' A load failed
	Y$ = "Unable to load " + R$ + " without PCjs"
	IF ERR = 5 THEN PRINT Y$ : END ERR ' BERR_ILLFUNC
	IF ERR = 77 THEN PRINT "Invalid drive" : END ERR ' BERR_BADDRIVE
	PRINT "Unable to find "; R$ : END ERR ' BERR_NOFILE
990	END 80 ' BERR_USAGE
