	' TERM.BAS: a terminal for a serial port (eg, a modem)
	'
	'   TERM [port]
	'
	' Opens a serial port (P$, COM2 by default, where the modem is, or eg,
	' COM1:9600,N,8,1), sends each key typed to it, and displays what it
	' receives, until CTRL-] ends TERM.  A port without settings gets
	' RTS/CTS flow control (and a 1K input buffer), so that the port stops
	' receiving whenever the console falls behind (eg, at 4.77 MHz),
	' instead of losing what it receives.  Escape sequences (ESC [ params
	' letter) that move the cursor (H, f, A-D), erase (J, K), or set colors
	' (m) are carried out, on a console of CO columns and RO rows, and any
	' other escape sequence is dropped; S$ keeps what has been received but
	' not displayed (eg, the start of a sequence).
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	E$ = CHR$(27) : FG = 7 : CO = 80 : RO = 25
	P$ = ARG$(1) : IF P$ = "" THEN P$ = "COM2"
	' A switch (TERM has none), a second operand, or a device that isn't a
	' COM port is an error
	A$ = P$ : IF UCASE$(LEFT$(A$, 3)) <> "COM" THEN GOTO 990
	A$ = ARG$(2) : IF A$ <> "" THEN GOTO 990
	IF INSTR(P$, ":") = 0 THEN P$ = P$ + ":9600,N,8,1,RTS,1024"
	ON ERROR GOTO 910
	DOS &H44D1, 1 : CO = DOS(3) AND 255 : RO = DOS(3) \ 256
2	ON ERROR GOTO 900
	OPEN P$ AS #1
	PRINT "TERM: "; LEFT$(P$, INSTR(P$, ":")); " (CTRL-] ends)"
10	K$ = INKEY$
	IF K$ = CHR$(29) THEN CLOSE : END
	IF LEN(K$) = 1 THEN PRINT #1, K$;
	IF EOF(1) THEN L = 0 : GOTO 10
	N = 255 - LEN(S$) : IF N > LOC(1) THEN N = LOC(1)
	S$ = S$ + INPUT$(N, #1)
20	K = INSTR(S$, E$)
	IF K = 0 THEN PRINT S$; : S$ = "" : GOTO 10
	PRINT LEFT$(S$, K - 1); : S$ = MID$(S$, K)
	' Wait for the rest of a sequence (up to 16 characters), whose last
	' character is at I; an ESC without "[" goes with the next character
	IF LEN(S$) < 2 THEN 10
	IF MID$(S$, 2, 1) <> "[" THEN S$ = MID$(S$, 3) : GOTO 20
	I = 3
25	IF I > LEN(S$) THEN IF I > 16 THEN S$ = MID$(S$, 2) : GOTO 20 ELSE 10
	IF ASC(MID$(S$, I, 1)) < 64 THEN I = I + 1 : GOTO 25
	A$ = MID$(S$, 3, I - 3) : F$ = MID$(S$, I, 1) : S$ = MID$(S$, I + 1)
	GOSUB 100 : GOTO 20
100	' Carry out sequence F$ with parameters A$ (eg, "12;40" for H), from
	' the cursor's row and column (R and C)
	R = CSRLIN : C = POS(0) : N = VAL(A$) : IF N < 1 THEN N = 1
	IF F$ = "A" THEN R = R - N
	IF F$ = "B" THEN R = R + N
	IF F$ = "C" THEN C = C + N
	IF F$ = "D" THEN C = C - N
	IF F$ = "H" OR F$ = "f" THEN R = N : C = VAL(MID$(A$, INSTR(A$ + ";", ";") + 1))
	IF F$ = "J" AND VAL(A$) = 2 THEN CLS : RETURN
	IF F$ = "K" THEN PRINT SPACE$(CO - C);
	IF F$ = "m" THEN 200
	' Keep the cursor on the console
	IF R < 1 THEN R = 1
	IF R > RO THEN R = RO
	IF C < 1 THEN C = 1
	IF C > CO THEN C = CO
	LOCATE R, C : RETURN
200	' Set the colors (each parameter: 0 resets, 1 is bold, 30-37 are the
	' foreground's, and 40-47 the background's, in ANSI's order, which X
	' changes to the PC's)
	A$ = A$ + ";"
210	N = VAL(A$) : A$ = MID$(A$, INSTR(A$, ";") + 1)
	X = VAL(MID$("04261537", N MOD 10 + 1, 1))
	IF N = 0 THEN FG = 7 : BG = 0 : B = 0
	IF N = 1 THEN B = 8
	IF N >= 30 AND N <= 37 THEN FG = X
	IF N >= 40 AND N <= 47 THEN BG = X
	IF A$ <> "" THEN 210
	COLOR FG + B, BG : RETURN
900	' Report a runtime error, whose number (ERR) is the exit code, unless
	' the port's buffer overflowed (BERR_DEVIO), which loses only some of
	' its input; L keeps that from being reported again until EOF
	IF ERR = 57 THEN IF L THEN RESUME 10 ELSE L = 1 : MS$ = "Device I/O error" : GOSUB 980 : RESUME 10
	CLOSE : X = ERR : MS$ = "Unable to use " + P$
	IF X = 24 THEN MS$ = "Device timeout" ' BERR_TIMEOUT
	IF X = 68 THEN MS$ = "Device unavailable" ' BERR_NODEVICE
	GOSUB 980
	END X
910	' Output that isn't to a console keeps the default size
	RESUME 2
980	' Display MS$ on STDERR (since STDOUT may be redirected)
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	RETURN
990	MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOSUB 980
	END 80 ' BERR_USAGE
