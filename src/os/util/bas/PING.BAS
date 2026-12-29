	' PING.BAS: sends echo requests to a host
	'
	'   PING [/N:count] host
	'
	' Opens TCP:host:PING (see TCP.SYS, which BASIC-DOS loads from BD\SYS
	' the first time it's opened), whose writes send ICMP echo requests
	' (with D$ as their data), and whose reads return the data of the echo
	' replies; it never waits, so LOC(1) is the number of bytes received,
	' if any.  Sends N requests (4 by default) a second apart, and reports
	' each reply and its time (TIMER counts 18.2 ticks a second, so times
	' are multiples of about 55ms), or no reply within a second.  The exit
	' code is 1 if no request was answered.  Options start with the switch
	' char (W$).
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	N = 4
	I = 1 : A$ = ARG$(1)
	WHILE A$ <> ""
	IF UCASE$(LEFT$(A$, 3)) <> W$ + "N:" OR C THEN 10
	N = VAL(MID$(A$, 4)) : C = 1
	IF N < 1 THEN 990
	GOTO 20
	' Any other option, or a second host, is an error
10	IF LEFT$(A$, 1) = W$ OR H$ <> "" THEN 990
	H$ = A$
20	I = I + 1 : A$ = ARG$(I)
	WEND
	IF H$ = "" THEN MS$ = "Missing host" : GOTO 990
	ON ERROR GOTO 900
	OPEN "TCP:" + H$ + ":PING" AS #1
	D$ = "abcdefghijklmnopqrstuvwabcdefghi"
	FOR K = 1 TO N
	T! = TIMER
	PRINT #1, D$;
	' TIMER restarts at midnight, so a smaller one ends the wait, too
30	IF LOC(1) THEN 40
	E! = TIMER - T!
	IF E! >= 0 AND E! < 1 THEN 30
	PRINT "No reply from "; H$
	GOTO 50
40	E! = TIMER - T!
	R$ = INPUT$(LOC(1), #1) : R = R + 1 : M = E! * 1000
	PRINTF USING "Reply from %s: bytes=%d time=%dms"; H$; LEN(R$); M
50	IF K = N THEN 60
	E! = TIMER - T!
	IF E! >= 0 AND E! < 1 THEN 50
60	NEXT
	CLOSE #1
	IF R = 0 THEN END 1
	END
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE : X = ERR : MS$ = "Unable to connect to " + H$
	IF X = 53 THEN MS$ = "Unable to find " + H$ ' BERR_NOFILE
	IF X = 61 THEN MS$ = "Disk full" ' BERR_DISKFULL
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	IF MS$ = "" THEN MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOTO 980
