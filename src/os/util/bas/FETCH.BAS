	' FETCH.BAS: displays a web page
	'
	'   FETCH [/H] [http://]host[:port][/path]
	'
	' Sends an HTTP/1.0 GET request for the path (default "/") to the host
	' (at port 80 by default) through the TCP device (see TCP.SYS, which
	' BASIC-DOS loads from EXT\SYS the first time it's opened), and
	' displays the response's body, or with /H, the entire response (its
	' status line and headers, too).  Options start with the switch char
	' (W$).
	'
	' The response is read as it arrives (LOC(1) bytes, at most 255, at a
	' time).  Its first line (L$) has the status code (eg, "HTTP/1.0 200
	' OK"), and a blank line ends its headers, so until then, R$ keeps what
	' has been read (or once L$ is known, just its last 3 characters, in
	' case the blank line is split between reads).  B = 1 once the body
	' begins (or with /H, from the start).
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	C$ = CHR$(13) + CHR$(10)
	I = 1 : A$ = ARG$(1)
	WHILE A$ <> ""
	IF UCASE$(A$) = W$ + "H" THEN B = 1 : GOTO 10
	' Any other option, or a second address, is an error
	IF LEFT$(A$, 1) = W$ OR U$ <> "" THEN GOTO 990
	U$ = A$
10	I = I + 1 : A$ = ARG$(I)
	WEND
	IF UCASE$(LEFT$(U$, 7)) = "HTTP://" THEN U$ = MID$(U$, 8)
	K = INSTR(U$ + "/", "/") : H$ = LEFT$(U$, K - 1) : P$ = MID$(U$, K)
	IF P$ = "" THEN P$ = "/"
	N$ = "80" : K = INSTR(H$, ":")
	IF K THEN N$ = MID$(H$, K + 1) : H$ = LEFT$(H$, K - 1)
	' So is a missing host or an invalid port (eg, from "https://")
	IF H$ = "" OR VAL(N$) < 1 OR VAL(N$) > 65535 THEN GOTO 990
	ON ERROR GOTO 900
	OPEN "TCP:" + H$ + ":" + N$ AS #1
	PRINT #1, "GET "; P$; " HTTP/1.0"; C$; "Host: "; H$; C$; C$;
20	IF EOF(1) THEN 40
	A$ = INPUT$(LOC(1), #1)
	IF B THEN PRINT A$; : GOTO 20
	R$ = R$ + A$
	IF L$ = "" THEN K = INSTR(R$, C$) : IF K THEN L$ = LEFT$(R$, K - 1)
	K = INSTR(R$, C$ + C$)
	IF K THEN GOSUB 100 : B = 1 : PRINT MID$(R$, K + 4); : GOTO 20
	IF L$ <> "" THEN R$ = RIGHT$(R$, 3)
	GOTO 20
	' A response that ends with its headers still has a status to check
40	CLOSE
	IF B = 0 THEN GOSUB 100
	END
100	' Check the status code (eg, 200 in "HTTP/1.0 200 OK")
	IF LEFT$(L$, 5) <> "HTTP/" THEN 930
	J = INSTR(L$, " ") : S = VAL(MID$(L$, J))
	IF S = 404 THEN 910
	IF S < 200 OR S > 299 THEN 920
	RETURN
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE
	IF ERR = 24 THEN PRINT "Device timeout" : END ERR ' BERR_TIMEOUT
	IF ERR = 68 THEN PRINT "Unable to connect to "; H$ : END ERR ' BERR_NODEVICE
	PRINT "Unable to fetch "; U$ : END ERR
910	CLOSE : PRINT "Unable to find "; P$ : END 53 ' BERR_NOFILE
920	CLOSE : PRINT MID$(L$, J + 1) : END 1
930	CLOSE : PRINT "No response from "; H$ : END 1
990	END 80 ' BERR_USAGE
