	' NET.BAS: connects the network drive to a share
	'
	'   NET USE [drive: \\host\share | drive: /D]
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
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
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
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE
	IF P = 0 THEN PRINT "SMB.SYS not installed" : END ERR
	IF P = 1 AND ERR = 53 THEN PRINT "Unable to find "; H$ : END ERR ' BERR_NOFILE
	IF P = 1 OR ERR = 71 THEN PRINT "Unable to connect to "; H$ : END ERR ' BERR_NOTREADY
	IF ERR = 75 THEN PRINT "Unable to find "; S$ : END ERR ' BERR_PATHFILE
	IF ERR = 77 THEN PRINT "Invalid drive" : END ERR ' BERR_BADDRIVE
	IF ERR = 70 THEN PRINT "Files are open on "; V$ : END ERR ' BERR_ACCESS
	PRINT "Unable to connect "; V$ : END ERR
990	END 80 ' BERR_USAGE
