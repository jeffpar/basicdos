	' FETCH.BAS: displays a web page
	'
	'   FETCH [/B] [/C[:device]] [/H] [http[s]://]host[:port][/path]
	'
	' Sends an HTTP/1.0 GET request for the path (default "/") to the host
	' (at port 80 by default) through the TCP device (see TCP.SYS, which
	' BASIC-DOS loads from BD\SYS the first time it's opened), and
	' displays the response's body, or with /H, the entire response (its
	' status line and headers, too).  Options start with the switch char
	' (W$).  An https:// address is the same as an http:// one: there's no
	' encryption here, but the gateway can get the page from a secure site.
	'
	' TCP.SYS uses a network adapter if there is one, or else a serial port
	' (and any modem on it, which it dials): /C:COMn is the port to use
	' (O$), and /C alone is TCP.SYS's own, which is also the default.
	'
	' The response is read as it arrives (LOC(1) bytes at a time, but no
	' more than R$ has room for).  T is what we're reading: 0 is headers, 1
	' is the beginning of the body (which R$ collects, to decide what the
	' body is), 2 is a binary body (or any body, with /B), which is
	' displayed as is, and 3 is text, whose lines all end with CR and LF.
	' The first line (L$) has the status code (eg, "HTTP/1.0 200 OK"), and
	' a blank line ends the headers, so until then, R$ keeps what has been
	' read (or once L$ is known, just its last 3 characters, in case the
	' blank line is split between reads).
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	C$ = CHR$(13) + CHR$(10)
	I = 1 : A$ = ARG$(1)
	WHILE A$ <> ""
	S$ = UCASE$(A$)
	IF S$ = W$ + "B" THEN B = 1 : GOTO 10
	IF S$ = W$ + "H" THEN H = 1 : GOTO 10
	IF S$ = W$ + "C" AND M = 0 THEN M = 1 : GOTO 10
	K = INSTR("COM1COM2COM3COM4", MID$(S$, 4))
	IF LEN(S$) = 7 AND LEFT$(S$, 3) = W$ + "C:" AND K MOD 4 = 1 AND M = 0 THEN M = 1 : O$ = "," + MID$(S$, 4) : GOTO 10
	' Any other option, or a second address, is an error
	IF LEFT$(A$, 1) = W$ OR U$ <> "" THEN GOTO 990
	U$ = A$
10	I = I + 1 : A$ = ARG$(I)
	WEND
	IF U$ = "" THEN MS$ = "Missing address" : GOTO 990
	A$ = U$
	IF UCASE$(LEFT$(U$, 7)) = "HTTP://" THEN U$ = MID$(U$, 8)
	IF UCASE$(LEFT$(U$, 8)) = "HTTPS://" THEN U$ = MID$(U$, 9)
	K = INSTR(U$ + "/", "/") : H$ = LEFT$(U$, K - 1) : P$ = MID$(U$, K)
	IF P$ = "" THEN P$ = "/"
	N$ = "80" : K = INSTR(H$, ":")
	IF K THEN N$ = MID$(H$, K + 1) : H$ = LEFT$(H$, K - 1)
	' So is a missing host or an invalid port (eg, from "ftp://")
	IF H$ = "" OR VAL(N$) < 1 OR VAL(N$) > 65535 THEN MS$ = "Invalid address: " + A$ : GOTO 990
	' Output is to a console (CO = 1) if it supports IOCTL &HD1
	ON ERROR GOTO 960
	DOS &H44D1, 1 : CO = 1
20	ON ERROR GOTO 900
	OPEN "TCP:" + H$ + ":" + N$ + O$ AS #1
	PRINT #1, "GET "; P$; " HTTP/1.0"; C$; "Host: "; H$; C$; C$;
40	IF EOF(1) THEN 50
	K = 254 - LEN(R$) : IF K > LOC(1) THEN K = LOC(1)
	A$ = INPUT$(K, #1)
	IF T = 2 THEN PRINT A$; : GOTO 40
	IF T = 3 THEN GOSUB 400 : GOTO 40
	R$ = R$ + A$
	IF T = 0 THEN GOSUB 100 ELSE IF LEN(R$) = 254 THEN GOSUB 300
	GOTO 40
	' The response may end with its headers, or before R$ is full
50	CLOSE
	IF T = 0 AND H = 0 THEN GOSUB 200
	IF T = 1 THEN GOSUB 300
	END
100	' Check for the end of the headers in R$ (which ends with A$, all that
	' /H hasn't displayed yet)
	IF L$ = "" THEN K = INSTR(R$, C$) : IF K THEN L$ = LEFT$(R$, K - 1)
	K = INSTR(R$, C$ + C$) : IF K THEN 110
	IF H THEN PRINT A$;
	IF L$ <> "" THEN R$ = RIGHT$(R$, 3) : RETURN
	IF LEN(R$) = 254 THEN 930
	RETURN
110	J = LEN(R$) - LEN(A$)
	IF H THEN PRINT MID$(R$, J + 1, K + 3 - J); ELSE GOSUB 200
	T = 1 : R$ = MID$(R$, K + 4)
	IF B THEN T = 2 : PRINT R$; : R$ = ""
	RETURN
200	' Check the status code (eg, 200 in "HTTP/1.0 200 OK")
	IF LEFT$(L$, 5) <> "HTTP/" THEN 930
	J = INSTR(L$, " ") : S = VAL(MID$(L$, J))
	IF S = 404 THEN 910
	IF S < 200 OR S > 299 THEN 920
	RETURN
300	' Decide what the body is, from its first characters (R$): text has no
	' control characters except BS through CR, CTRL-Z, and ESC (a PDF may
	' not have any others, either, until later), and then display them
	T = 3 : IF LEFT$(R$, 5) = "%PDF-" THEN T = 2
	FOR I = 1 TO LEN(R$)
	K = ASC(MID$(R$, I, 1))
	IF K < 8 OR K > 13 AND K < 26 OR K > 27 AND K < 32 THEN T = 2 : I = 254
	NEXT
	A$ = R$ : R$ = ""
	IF T = 3 THEN 400
	IF CO = 0 THEN 310
305	INPUT "Binary data detected, continue (Y/N)"; K$ : K$ = UCASE$(K$)
	IF K$ = "N" THEN CLOSE : END
	IF K$ <> "Y" THEN GOTO 305
310	PRINT A$; : RETURN
400	' Display text (A$), adding a CR before each LF that doesn't have one
	' (CR is true if the last character displayed was a CR)
	I = 1
410	IF I > LEN(A$) THEN RETURN
	K = INSTR(I, A$, CHR$(10))
	IF K = 0 THEN PRINT MID$(A$, I); : CR = (RIGHT$(A$, 1) = CHR$(13)) : RETURN
	IF K > I THEN CR = (MID$(A$, K - 1, 1) = CHR$(13))
	IF CR THEN PRINT MID$(A$, I, K - I + 1); ELSE PRINT MID$(A$, I, K - I); C$;
	CR = 0 : I = K + 1 : GOTO 410
900	' Report a runtime error, whose number (ERR) is the exit code
	X = ERR : MS$ = "Unable to fetch " + U$
	IF X = 24 THEN MS$ = "Device timeout" ' BERR_TIMEOUT
	IF X = 61 THEN MS$ = "Disk full" ' BERR_DISKFULL
	IF X = 68 THEN MS$ = "Unable to connect to " + H$ ' BERR_NODEVICE
	GOTO 980
910	X = 53 : MS$ = "Unable to find " + P$ : GOTO 980 ' BERR_NOFILE
920	X = 1 : MS$ = MID$(L$, J + 1) : GOTO 980
930	X = 1 : MS$ = "No response from " + H$ : GOTO 980
960	RESUME 20
980	' Every message goes to STDERR (2), since STDOUT may be the page's file
	CLOSE : MS$ = MS$ + C$ : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	IF MS$ = "" THEN MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOTO 980
