	' NET.BAS: connects the network drive to a share, or prints statistics
	'
	'   NET USE [drive: \\host\share | drive: /D]
	'   NET STAT
	'
	' The network drive is SMB.SYS's (which a DEVICE= line loads), whose
	' device reports, connects, and disconnects it: reading SMB: returns
	' its connection (eg, "E: \\HOST\SHARE", or just "E:" with none), which
	' NET USE alone displays, opening SMB:drive:\\host\share connects it,
	' and opening SMB:drive: disconnects it.  A connection needs TCP.SYS,
	' which the kernel loads the first time a TCP: device is opened, so NET
	' first opens a connection to the host's port 445 (which also checks
	' that the host answers), and closes it once the drive has its own.
	' These opens use the DOS statement, whose errors say more than OPEN's
	' (eg, 75 when there's no such share); P is the step that an error is
	' in (0 for the first read of SMB:, 1 for the TCP: open, and 2 for the
	' SMB: open).
	'
	' NET STAT opens TCP: alone (which loads TCP.SYS, if it isn't loaded
	' yet), and prints the network's settings and counters, which IOCTL
	' code 3 (IOCTL_RCVCDATA) returns as S$ (see tcp_stat in tcp.asm): 4
	' addresses (ours, the mask, the gateway, and the name server), our
	' Ethernet address (zero on a serial link), and 16-bit counters (which
	' U reads as unsigned): 9 from the adapter (see ETHS in eth.inc) at 23,
	' and 23 from TCP.SYS (see NET_STATS) at 41.
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	IF UCASE$(ARG$(1)) = "STAT" THEN 500
	IF UCASE$(ARG$(1)) <> "USE" THEN 990
	I = 2 : A$ = ARG$(2)
	WHILE A$ <> ""
	IF UCASE$(A$) = W$ + "D" AND D = 0 THEN D = 1 : GOTO 10
	' Any other option, or an extra operand, is an error
	IF LEFT$(A$, 1) = W$ OR S$ <> "" THEN 990
	IF V$ = "" THEN V$ = UCASE$(A$) ELSE S$ = A$
10	I = I + 1 : A$ = ARG$(I)
	WEND
	' A drive is a letter and a colon, with either a share or the switch
	IF V$ = "" THEN IF D THEN 990 ELSE 20
	IF LEN(V$) <> 2 OR RIGHT$(V$, 1) <> ":" THEN 990
	IF (S$ = "") = (D = 0) THEN 990
20	ON ERROR GOTO 900
	OPEN "SMB:" FOR INPUT AS #1
	LINE INPUT #1, L$
	CLOSE #1
	IF V$ = "" THEN PRINT L$ : END
	P = 2
	IF D THEN DOS &H3D00, 0, 0, "SMB:" + V$ : DOS &H3E00, DOS(0) : END
	' A share's name has two backslashes, a host, a backslash, and a name
	K = INSTR(3, S$, "\")
	IF LEFT$(S$, 2) <> "\\" OR K < 4 OR K = LEN(S$) THEN 990
	H$ = MID$(S$, 3, K - 3)
	P = 1
	DOS &H3D02, 0, 0, "TCP:" + H$ + ":445"
	T = DOS(0)
	P = 2
	DOS &H3D00, 0, 0, "SMB:" + V$ + S$
	DOS &H3E00, DOS(0)
	DOS &H3E00, T
	END
500	IF ARG$(2) <> "" THEN 990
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
510	F$ = "%-9s%10d%10d%10d"
	PRINT
	PRINTF USING "%-9s%10s%10s%10s"; ""; "Received"; "Sent"; "Errors"
	IF E THEN PRINTF USING F$; "Ethernet"; U(23); U(25); U(27) + U(31) + U(33)
	PRINTF USING F$; "IP"; U(41); U(43); U(45)
	PRINTF USING F$; "ICMP"; U(55); U(57); U(59)
	PRINTF USING F$; "UDP"; U(67); U(69); U(71)
	PRINTF USING F$; "TCP"; U(73); U(75); U(77)
	PRINTF USING "%-9s%10d%10d"; "ARP"; U(83); U(85)
	PRINT
	IF E THEN PRINTF USING "Ethernet: %d collisions, %d missed, %d overflows, %d bad frames%nErrors: %d send errors, %d CRC errors, %d alignment errors"; U(29); U(35); U(37); U(39); U(27); U(33); U(31)
	PRINTF USING "IP: %d not ours, %d fragments, %d other protocols, %d resends"; U(47); U(49); U(51); U(53)
	PRINTF USING "ICMP: %d unreachable, %d time exceeded, %d other"; U(61); U(63); U(65)
	PRINTF USING "TCP: %d resets, %d dropped (no connection, or out of order)"; U(79); U(81)
	END
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE
	IF P = 3 AND ERR = 53 THEN PRINT "Unable to find TCP.SYS" : END ERR ' BERR_NOFILE
	IF P = 3 THEN PRINT "Unable to load TCP.SYS" : END ERR
	IF P = 0 THEN PRINT "SMB.SYS not installed" : END ERR
	IF P = 1 AND ERR = 53 THEN PRINT "Unable to find "; H$ : END ERR ' BERR_NOFILE
	IF P = 1 OR ERR = 71 THEN PRINT "Unable to connect to "; H$ : END ERR ' BERR_NOTREADY
	IF ERR = 75 THEN PRINT "Unable to find "; S$ : END ERR ' BERR_PATHFILE
	IF ERR = 77 THEN PRINT "Invalid drive" : END ERR ' BERR_BADDRIVE
	IF ERR = 70 THEN PRINT "Files are open on "; V$ : END ERR ' BERR_ACCESS
	PRINT "Unable to connect "; V$ : END ERR
990	END 80 ' BERR_USAGE
