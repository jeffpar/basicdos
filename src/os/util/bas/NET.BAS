	' NET.BAS: connects the network drive to a share, or prints statistics
	'
	'   NET USE [drive: \\host\share [password | *] [/U:user] | drive: /D]
	'   NET STAT
	'
	' SMB.SYS's device reports the drive's connection (reading SMB: returns
	' "E: \\HOST\SHARE", or just "E:"), connects it (opening
	' SMB:drive:\\host\share, and then if the server needs them, a blank,
	' a user, a tab, and a password), and disconnects it (SMB:drive:).
	' Opening TCP: loads TCP.SYS.  DOS errors say more than OPEN's (DOS(0)
	' is 32 for open files).  P is the step that an error is in.
	'
	' IOCTL code 3 of TCP: returns the statistics (S$; see tcp_stat in
	' tcp.asm): 4 addresses, our Ethernet address (zero on a serial link),
	' and 16-bit counters: 9 from the adapter (see ETHS in eth.inc) at 23,
	' and 23 from TCP.SYS (see NET_STATS) at 41.
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	IF UCASE$(ARG$(1)) = "STAT" THEN 500
	A$ = ARG$(1) : IF A$ = "" THEN MS$ = "Missing command" : GOTO 990
	IF UCASE$(A$) <> "USE" THEN 990
	I = 2 : A$ = ARG$(2)
	WHILE A$ <> ""
	IF UCASE$(A$) = W$ + "D" AND D = 0 THEN D = 1 : GOTO 10
	IF UCASE$(LEFT$(A$, 3)) = W$ + "U:" AND U$ = "" THEN U$ = UCASE$(MID$(A$, 4)) : IF U$ <> "" THEN 10
	' Any other option, or an extra operand, is an error
	IF LEFT$(A$, 1) = W$ OR P$ <> "" THEN 990
	IF V$ = "" THEN V$ = UCASE$(A$) ELSE IF S$ = "" THEN S$ = A$ ELSE P$ = A$
10	I = I + 1 : A$ = ARG$(I)
	WEND
	' A drive is a letter and a colon, with either a share or the switch
	IF V$ = "" THEN IF D OR U$ <> "" THEN MS$ = "Missing drive" : GOTO 990 ELSE 20
	A$ = V$ : IF LEN(A$) <> 2 OR RIGHT$(A$, 1) <> ":" THEN 990
	IF S$ = "" AND D = 0 THEN MS$ = "Missing share" : GOTO 990
	A$ = W$ + "D" : IF D AND (S$ <> "" OR U$ <> "") THEN 990
	IF LEN(U$) > 20 OR LEN(P$) > 20 THEN MS$ = "User or password too long" : GOTO 990
20	ON ERROR GOTO 900
	OPEN "SMB:" FOR INPUT AS #1
	LINE INPUT #1, L$
	CLOSE #1
	IF V$ = "" THEN PRINT L$ : END
	P = 2
	IF D THEN DOS &H3D00, 0, 0, "SMB:" + V$ : DOS &H3E00, DOS(0) : END
	' A share's name has two backslashes, a host, a backslash, and a name
	K = INSTR(3, S$, "\")
	A$ = S$ : IF LEFT$(S$, 2) <> "\\" OR K < 4 OR K = LEN(S$) THEN 990
	H$ = MID$(S$, 3, K - 3)
	IF P$ = "*" THEN GOSUB 100
	IF U$ <> "" OR P$ <> "" THEN X$ = " " + U$
	IF P$ <> "" THEN X$ = X$ + CHR$(9) + P$
	P = 3
	OPEN "TCP:" AS #1
	CLOSE #1
	P = 2
	DOS &H3D00, 0, 0, "SMB:" + V$ + S$ + X$
	DOS &H3E00, DOS(0)
	END
100	' Ask for a password (P$), without displaying it
	PRINT "Password: "; : P$ = ""
110	K$ = INKEY$ : IF LEN(K$) <> 1 THEN 110
	IF K$ = CHR$(13) THEN PRINT : RETURN
	IF K$ = CHR$(8) OR K$ = CHR$(127) THEN P$ = LEFT$(P$, LEN(P$) + (P$ <> "")) : GOTO 110
	IF K$ >= " " AND LEN(P$) < 20 THEN P$ = P$ + K$
	GOTO 110
500	A$ = ARG$(2) : IF A$ <> "" THEN 990
	DEF U(N) = CVL(MID$(S$, N, 2) + MKI$(0))
	DEF DN$(N) = MID$(STR$(ASC(MID$(S$, N, 1))), 2)
	DEF IP$(N) = DN$(N) + "." + DN$(N + 1) + "." + DN$(N + 2) + "." + DN$(N + 3)
	DEF HX$(N) = RIGHT$(HEX$(256 + ASC(MID$(S$, N, 1))), 2)
	P = 3 : ON ERROR GOTO 900
	OPEN "TCP:" AS #1
	S$ = IOCTL$(1, 3)
	CLOSE #1
	ON ERROR GOTO 0
	F$ = "%-12s%s"
	PRINTF USING F$; "Address"; IP$(1)
	PRINTF USING F$; "Mask"; IP$(5)
	PRINTF USING F$; "Gateway"; IP$(9)
	PRINTF USING F$; "Name server"; IP$(13)
	E = CVL(MID$(S$, 17, 4)) OR CVI(MID$(S$, 21, 2))
	IF E = 0 THEN PRINTF USING F$; "Adapter"; "none (serial link)" : GOTO 510
	PRINTF USING F$; "Adapter"; HX$(17) + ":" + HX$(18) + ":" + HX$(19) + ":" + HX$(20) + ":" + HX$(21) + ":" + HX$(22)
	' The counts' table fits a 40-column console
510	F$ = "%-4s%10d%10d%10d"
	PRINT
	PRINTF USING "%-4s%10s%10s%10s"; ""; "Received"; "Sent"; "Errors"
	IF E THEN PRINTF USING F$; "ETH"; U(23); U(25); U(27) + U(31) + U(33)
	PRINTF USING F$; "IP"; U(41); U(43); U(45)
	PRINTF USING F$; "ICMP"; U(55); U(57); U(59)
	PRINTF USING F$; "UDP"; U(67); U(69); U(71)
	PRINTF USING F$; "TCP"; U(73); U(75); U(77)
	PRINTF USING "%-4s%10d%10d"; "ARP"; U(83); U(85)
	PRINT
	IF E THEN PRINTF USING "ETH: %d collisions, %d missed, %d overflows, %d bad frames%nERR: %d send errors, %d CRC errors, %d alignment errors"; U(29); U(35); U(37); U(39); U(27); U(33); U(31)
	PRINTF USING "IP: %d not ours, %d fragments, %d other protocols, %d resends"; U(47); U(49); U(51); U(53)
	PRINTF USING "ICMP: %d unreachable, %d time exceeded, %d other"; U(61); U(63); U(65)
	PRINTF USING "TCP: %d resets, %d dropped (no connection, or out of order)"; U(79); U(81)
	END
900	' Report a runtime error, whose number (ERR) is the exit code
	X = ERR : Y = (DOS(0) = 32) : CLOSE
	MS$ = "Unable to connect " + V$
	IF X = 53 THEN MS$ = "Unable to find " + H$ ' BERR_NOFILE
	IF X = 61 THEN MS$ = "Disk full" ' BERR_DISKFULL
	IF X = 70 THEN MS$ = "Access denied to " + S$ : IF Y THEN MS$ = "Files are open on " + V$ ' BERR_ACCESS
	IF X = 71 THEN MS$ = "Unable to connect to " + H$ ' BERR_NOTREADY
	IF X = 75 THEN MS$ = "Unable to find " + S$ ' BERR_PATHFILE
	IF X = 77 THEN MS$ = "Invalid drive" ' BERR_BADDRIVE
	IF P = 0 THEN MS$ = "SMB.SYS not installed"
	IF P = 3 THEN MS$ = "Unable to load TCP.SYS" : IF X = 53 THEN MS$ = "Unable to find TCP.SYS"
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	IF MS$ = "" THEN MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOTO 980
