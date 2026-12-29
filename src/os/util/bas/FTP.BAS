	' FTP.BAS: gets files from an FTP server
	'
	'   FTP [host]
	'
	' Connects to an FTP server through the TCP device (as FETCH does),
	' logs in (as anonymous, by default), and runs the commands typed at
	' its prompt (? lists them), displaying the server's replies.  Data
	' connections (#2) are passive, and GET writes a file (#3).  After the
	' first prompt (F = 1), a failure is displayed, and FTP continues.
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	C$ = CHR$(13) + CHR$(10) : TY$ = "I"
	H$ = ARG$(1)
	' A switch (FTP has none), or a second operand, is an error
	A$ = H$ : IF LEFT$(A$, 1) = W$ THEN GOTO 990
	A$ = ARG$(2) : IF A$ <> "" THEN GOTO 990
	ON ERROR GOTO 900
	IF H$ <> "" THEN GOSUB 200
10	F = 1 : PRINT "ftp> "; : LINE INPUT A$
	GOSUB 500
	IF K$ = "" THEN 10
	IF K$ = "?" THEN PRINT "OPEN USER DIR LS CD PWD GET ASCII BINARY CLOSE QUIT" : GOTO 10
	IF K$ = "QUIT" OR K$ = "BYE" THEN GOSUB 250 : END
	IF K$ = "CLOSE" THEN GOSUB 250 : GOTO 10
	IF K$ = "OPEN" AND N = 2 THEN GOSUB 250 : H$ = P$ : GOSUB 200 : GOTO 10
	IF K$ = "ASCII" THEN TY$ = "A" : GOTO 20
	IF K$ = "BINARY" THEN TY$ = "I" : GOTO 20
	IF CN = 0 AND INSTR(" USER CD PWD DIR LS GET ", " " + K$ + " ") THEN MS$ = "Not connected" : GOSUB 980 : GOTO 10
	IF K$ = "USER" AND N = 2 THEN U$ = P$ : GOSUB 210 : GOTO 10
	IF K$ = "CD" AND N = 2 THEN X$ = "CWD " + P$ : GOSUB 100 : GOTO 10
	IF K$ = "PWD" AND N = 1 THEN X$ = "PWD" : GOSUB 100 : GOTO 10
	IF K$ = "GET" AND N > 1 AND N < 4 THEN 24
	IF (K$ = "DIR" OR K$ = "LS") AND N < 3 THEN 25
	MS$ = "Invalid command" : GOSUB 980 : GOTO 10
20	' The type is sent now, if there's a connection, or else after logging
	' in
	IF CN THEN X$ = "TYPE " + TY$ : GOSUB 100
	GOTO 10
24	D$ = "RETR " + P$ : F$ = Q$
	IF F$ = "" THEN GOSUB 400
	GOTO 300
25	D$ = "LIST" : IF K$ = "LS" THEN D$ = "NLST"
	IF N = 2 THEN D$ = D$ + " " + P$
	F$ = "" : GOTO 300
100	' Send command X$, and then (or from 110, without one) read its reply,
	' displaying its lines: L$ is its last line, whose code is RC (a reply
	' whose first line starts "nnn-" continues to a line that starts
	' "nnn ")
	PRINT #1, X$; C$;
110	Y$ = ""
120	K = INSTR(R$, C$) : IF K THEN 130
	IF EOF(1) THEN 140
	N = 255 - LEN(R$) : IF N > LOC(1) THEN N = LOC(1)
	' A line too long to keep is displayed in pieces
	IF N = 0 THEN PRINT R$ : R$ = "" : GOTO 120
	R$ = R$ + INPUT$(N, #1) : GOTO 120
130	L$ = LEFT$(R$, K - 1) : R$ = MID$(R$, K + 2) : PRINT L$
	IF Y$ = "" THEN IF MID$(L$, 4, 1) = "-" THEN Y$ = LEFT$(L$, 3) + " " : GOTO 120
	IF Y$ <> "" AND LEFT$(L$, 4) <> Y$ THEN 120
	RC = VAL(LEFT$(L$, 3)) : RETURN
140	' The server closed the connection
	CLOSE #1 : CN = 0 : RC = 0 : PRINT "Connection closed" : RETURN
200	' Connect to host H$ (CN = 1), and log in
	OPEN "TCP:" + H$ + ":21" AS #1 : CN = 1 : R$ = ""
	GOSUB 110 : IF RC <> 220 THEN 250
	PRINT "User (anonymous): "; : LINE INPUT U$
	IF U$ = "" THEN U$ = "anonymous"
210	' Log in as U$ (asking for a password, unless it's anonymous), and then
	' set the type
	X$ = "USER " + U$ : GOSUB 100 : IF RC <> 331 THEN 220
	X$ = "guest@"
	IF LCASE$(U$) <> "anonymous" THEN PRINT "Password: "; : LINE INPUT X$
	X$ = "PASS " + X$ : GOSUB 100
220	IF RC = 230 THEN X$ = "TYPE " + TY$ : GOSUB 100
	RETURN
250	' Close the connection, if any
	IF CN THEN X$ = "QUIT" : GOSUB 100 : CLOSE #1 : CN = 0
	RETURN
300	' Open a passive data connection (#2) to the address in the reply to
	' PASV ("227 ... (h1,h2,h3,h4,p1,p2)"), send command D$, and read the
	' data to its end (XF = 1 until then), displaying it, or writing it to
	' file F$ (#3)
	X$ = "PASV" : GOSUB 100 : IF RC <> 227 THEN 10
	S$ = MID$(L$, INSTR(L$, "(") + 1) : A$ = ""
	FOR I = 1 TO 4
	K = INSTR(S$, ",") : A$ = A$ + "." + LEFT$(S$, K - 1) : S$ = MID$(S$, K + 1)
	NEXT
	P! = VAL(S$) * 256 + VAL(MID$(S$, INSTR(S$, ",") + 1))
	OPEN "TCP:" + MID$(A$, 2) + ":" + MID$(STR$(P!), 2) AS #2
	X$ = D$ : GOSUB 100
	IF RC <> 125 AND RC <> 150 THEN CLOSE #2 : GOTO 10
	XF = 1 : N! = 0
	IF F$ <> "" THEN OPEN F$ FOR OUTPUT AS #3
310	IF EOF(2) THEN 320
	S$ = INPUT$(LOC(2), #2) : N! = N! + LEN(S$)
	IF F$ = "" THEN PRINT S$; ELSE PRINT #3, S$;
	GOTO 310
320	CLOSE #2
	IF F$ <> "" THEN CLOSE #3 : PRINT N!; "bytes received"
330	XF = 0 : GOSUB 110 : GOTO 10
400	' Make a local file name (F$) from the remote file's name (P$): its
	' last part, cut to 8 characters before its first "." and 3 after its
	' last
	A$ = P$
410	K = INSTR(A$, "/") : IF K THEN A$ = MID$(A$, K + 1) : GOTO 410
	K = INSTR(A$ + ".", ".") : F$ = LEFT$(A$, K - 1) : F$ = LEFT$(F$, 8) : J = K
420	X = INSTR(J + 1, A$, ".") : IF X THEN J = X : GOTO 420
	IF J < LEN(A$) THEN F$ = F$ + "." + LEFT$(MID$(A$, J + 1), 3)
	RETURN
500	' Split A$ into words (N of them): the command (K$, in upper case), and
	' the first two operands (P$ and Q$)
	K$ = "" : P$ = "" : Q$ = "" : N = 0
510	IF LEFT$(A$, 1) = " " THEN A$ = MID$(A$, 2) : GOTO 510
	IF A$ = "" THEN RETURN
	K = INSTR(A$ + " ", " ") : Y$ = LEFT$(A$, K - 1) : A$ = MID$(A$, K)
	N = N + 1
	IF N = 1 THEN K$ = UCASE$(Y$)
	IF N = 2 THEN P$ = Y$
	IF N = 3 THEN Q$ = Y$
	GOTO 510
900	' A failure during a transfer (XF = 1) closes its connection and file
	' (keeping what was received) and reads the reply; any other failure
	' closes the connection, and before the first prompt (F = 0), ends FTP,
	' with the error number as its exit code
	X = ERR : MS$ = "Connection closed"
	IF XF THEN IF F$ <> "" THEN MS$ = "Unable to write " + F$
	IF X = 24 THEN MS$ = "Device timeout" ' BERR_TIMEOUT
	IF X = 61 THEN MS$ = "Disk full" ' BERR_DISKFULL
	IF X = 68 THEN MS$ = "Unable to connect to " + H$ ' BERR_NODEVICE
	IF X = 70 THEN MS$ = "Write protect error" ' BERR_ACCESS
	IF X = 71 THEN MS$ = "Drive not ready" ' BERR_NOTREADY
	IF X = 77 THEN MS$ = "Invalid drive" ' BERR_BADDRIVE
	GOSUB 980
	IF XF THEN CLOSE #2, #3 : RESUME 330
	CLOSE : CN = 0
	IF F THEN RESUME 10
	END X
980	' Display MS$ on STDERR (since STDOUT may be redirected)
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	RETURN
990	MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOSUB 980
	END 80 ' BERR_USAGE
