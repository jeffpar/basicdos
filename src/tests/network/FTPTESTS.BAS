	' FTPTESTS.BAS: tests the network gateway's FTP server
	'
	'   FTPTESTS [host]
	'
	' Connects to the FTP server (ftp.bitsavers.org by default) through the
	' TCP device, sends each command in the DATA statements, and checks
	' that its reply has the expected code (E$); a PASV reply opens the data
	' connection (#2) to the port it gives, and a 150 reply reads that
	' connection to its end, displaying a listing (but not a file) and
	' checking the number of bytes (N!) against the expected count, if any.
	' Any difference displays the reply and ends with exit code 1; a
	' successful test ends with "FTP test passed".
	'
	' The files are bitsavers.org's (see the gateway's FTP server in the
	' BASIC-DOS technical reference), so the test reads only one small
	' piece of one file (with REST).
	'
	DEFINT A-Z
	C$ = CHR$(13) + CHR$(10)
	H$ = ARG$(1) : IF H$ = "" THEN H$ = "ftp.bitsavers.org"
	ON ERROR GOTO 900
	OPEN "TCP:" + H$ + ":21" AS #1
	E$ = "220" : GOSUB 100
	' Each command is followed by its reply code and its data's byte count
	' (-1 for any count, or 0 if it has no data)
10	READ A$, E$, D! : IF A$ = "" THEN 40
	PRINT "> "; A$
	PRINT #1, A$; C$;
	GOSUB 100
	IF E$ = "227" THEN GOSUB 200
	IF E$ = "150" THEN GOSUB 300
	GOTO 10
40	CLOSE
	PRINT "FTP test passed"
	END
100	' Read a reply's lines (until one that doesn't continue: "nnn text"),
	' and check its code
	K = INSTR(R$, C$) : IF K THEN 110
	IF EOF(1) THEN L$ = "(no reply)" : GOTO 910
	R$ = R$ + INPUT$(LOC(1), #1) : GOTO 100
110	L$ = LEFT$(R$, K - 1) : R$ = MID$(R$, K + 2) : PRINT L$
	IF MID$(L$, 4, 1) = "-" THEN 100
	IF LEFT$(L$, 3) <> E$ THEN 910
	RETURN
200	' Connect to the passive address in "227 ... (h1,h2,h3,h4,p1,p2)."
	S$ = MID$(L$, INSTR(L$, "(") + 1) : A$ = ""
	FOR I = 1 TO 4
	K = INSTR(S$, ",") : A$ = A$ + "." + LEFT$(S$, K - 1) : S$ = MID$(S$, K + 1)
	NEXT
	P! = VAL(S$) * 256 + VAL(MID$(S$, INSTR(S$, ",") + 1))
	OPEN "TCP:" + MID$(A$, 2) + ":" + MID$(STR$(P!), 2) AS #2
	RETURN
300	' Read the data connection to its end (displaying a listing), check
	' its byte count, and then the transfer's final reply
	N! = 0 : SH = INSTR(L$, "file list")
310	IF EOF(2) THEN 320
	D$ = INPUT$(LOC(2), #2) : N! = N! + LEN(D$)
	IF SH THEN PRINT D$;
	GOTO 310
320	CLOSE #2 : PRINT N!; "bytes"
	IF D! >= 0 AND N! <> D! THEN L$ = "(expected" + STR$(D!) + " bytes)" : GOTO 910
	E$ = "226" : GOSUB 100
	RETURN
	DATA "USER anonymous","331",0, "PASS ftptest@","230",0, "SYST","215",0
	DATA "CWD /bits/ibm/pc","250",0, "PWD","257",0
	DATA "PASV","227",0, "NLST *.zip","150",-1
	DATA "CWD nowhere","550",0, "STOR x","550",0
	DATA "CWD p-system","250",0, "TYPE I","200",0, "SIZE p-system_rel_1.zip","213",0
	DATA "PASV","227",0, "REST 1310814","350",0, "RETR p-system_rel_1.zip","150",20000
	DATA "QUIT","221",0, "","",0
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE
	IF ERR = 68 THEN PRINT "Unable to connect to "; H$ : END ERR ' BERR_NODEVICE
	PRINT "Error"; ERR : END ERR
910	CLOSE : PRINT "Expected "; E$; ": "; L$ : END 1
