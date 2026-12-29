	' TOUCH.BAS: updates the date and time of files
	'
	'   TOUCH filespec...
	'
	' Gives each file matching a filespec (including hidden and system
	' files, but not directories) the current date and time.  A file that
	' doesn't exist is created, with nothing in it, unless its filespec has
	' wildcards.
	'
	' A$ is the current filespec (argument I), and N$ the file to update.
	' If A$ has wildcards, F$ is N$'s DIR$ string; otherwise, F$ is empty,
	' and C is 1 until creating N$ has been tried.  X is the exit code.
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	' TOUCH has no switches, so check for any before changing any files
	I = 1 : A$ = ARG$(1)
	IF A$ = "" THEN MS$ = "Missing filename" : GOTO 990
	WHILE A$ <> ""
	IF LEFT$(A$, 1) = W$ THEN GOTO 990
	I = I + 1 : A$ = ARG$(I)
	WEND
	PC$ = MID$(CURDIR$, 3, 1)
	' Get the date (D) and time (T) in directory format
	D$ = DATE$ : T$ = TIME$
	D = (VAL(MID$(D$, 7)) - 1980) * 512 + VAL(D$) * 32 + VAL(MID$(D$, 4))
	T = VAL(T$) * 2048 + VAL(MID$(T$, 4)) * 32 + VAL(MID$(T$, 7)) \ 2
	ON ERROR GOTO 900
	I = 0
10	I = I + 1 : A$ = ARG$(I) : N$ = A$ : F$ = "" : C = 1
	IF A$ = "" THEN END X
	' A name ending with a colon is a drive or device, not a file, so it's
	' searched for, like one with wildcards, instead of being opened
	IF INSTR(A$, "*") = 0 AND INSTR(A$, "?") = 0 AND RIGHT$(A$, 1) <> ":" THEN GOTO 30
	C = 0 : F$ = DIR$(A$, 6)
	IF F$ = "" THEN MS$ = "Unable to find " + A$ : GOSUB 980 : X = 53 : GOTO 10 ' BERR_NOFILE
	' P$ is the directory part of the filespec, which each name is added to
	FOR J = LEN(A$) TO 1 STEP -1
	IF MID$(A$, J, 1) = PC$ OR MID$(A$, J, 1) = ":" THEN GOTO 20
	NEXT
20	P$ = LEFT$(A$, J)
	N$ = P$ + MID$(F$, 10)
	' Open the file for writing (which fails if it's read-only), and set
	' its date and time, which are written when it's closed
30	DOS &H3D02, 0, 0, N$
40	H = DOS(0) : DOS &H5701, H, T, D : DOS &H3E00, H
50	IF F$ <> "" THEN F$ = DIR$ : IF F$ <> "" THEN GOTO 20
	GOTO 10
60	DOS &H3C00, 0, 0, N$ : GOTO 40
900	' Create a file that wasn't found; otherwise, report the runtime error,
	' whose number (ERR) is the exit code (X), and go on to the next file
	IF ERR = 53 AND C THEN C = 0 : RESUME 60 ' BERR_NOFILE
	X = ERR : MS$ = "Unable to write " + N$
	IF X = 71 THEN MS$ = "Drive not ready" ' BERR_NOTREADY
	IF X = 75 THEN MS$ = "Unable to find " + N$ ' BERR_PATHFILE
	IF X = 77 THEN MS$ = "Invalid drive" ' BERR_BADDRIVE
	GOSUB 980
	IF X = 71 OR X = 77 THEN RESUME 10 ELSE RESUME 50
980	' Display MS$ on STDERR (since STDOUT may be redirected)
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	RETURN
990	IF MS$ = "" THEN MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOSUB 980
	END 80 ' BERR_USAGE
