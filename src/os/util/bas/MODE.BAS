	' MODE.BAS: sets a device's options, or prints its settings, or plays or
	' stops a sound
	'
	'   MODE [device:[options]]
	'
	' Without options, it prints the device's settings (in the form that sets
	' them), with the display adapter for CON: (eg, CON:80,25,ROM (VGA)).
	' Without a device, it prints them for every device.  A space after the
	' device's colon is accepted, too, as in DOS.
	'
	' CON: (display)
	'   cols[,rows[,font]]                    eg, CON:80,50
	'   [COLS=cols] [LINES=rows] [FONT=font]  columns, rows, and the font
	'                                         (EGA or VGA): a file, or an ID
	'                                         (whose file has the closest
	'                                         number of rows), or ROM for the
	'                                         adapter's own
	' COMn: (serial port)
	'   baud[,parity[,data[,stop]]]           eg, COM1:9600,N,8,1
	'   BAUD=baud [PARITY=parity] [DATA=data] [STOP=stop]
	' LPTn: (parallel port)
	'   [cols][,lines]                        printer columns (80 or 132)
	'   [COLS=cols] [LINES=lines]             and lines per inch (6 or 8)
	' Sound (no device)
	'   SOUND frequency[,duration]|OFF        plays a tone, or stops any
	'                                         sound
	'
	' A serial port is set by opening it with its parameters and an input
	' buffer length of 0, which initializes the port and releases it again
	' (a port that's already open, eg, the console, isn't changed).
	'
	DEFINT A-Z
	M$ = UCASE$(ARG$(1))
	IF M$ = "" THEN GOTO 1000
	IF M$ = "SOUND" THEN GOTO 400
	' The device's name (F$), and its first option (M$), which either follows
	' the colon or is the next argument; Q is the number of the one after it
	J = INSTR(M$, ":") : F$ = LEFT$(M$, J) : N$ = LEFT$(M$, 3)
	M$ = MID$(M$, J + 1) : Q = 2 : IF M$ = "" THEN M$ = UCASE$(ARG$(2)) : Q = 3
	IF F$ = "CON:" THEN GOTO 300
	MS$ = "device: " + ARG$(1)
	IF J <> 5 THEN GOTO 1990
	IF N$ <> "COM" AND N$ <> "LPT" THEN GOTO 1990
	IF M$ = "" THEN ON ERROR GOTO 900 : GOSUB 1200 : END
	IF N$ = "LPT" THEN GOTO 200
100	' Serial port: the parity, data bits, and stop bits default to N, 8,
	' and 1, and a two-digit baud rate is an abbreviation (eg, 96 for 9600,
	' or 19 for 19200).  The driver doesn't reject bad values, so check them
	O$ = "BAUD=PARITY=DATA=STOP=" : GOSUB 700
	GOSUB 500 : B$ = I$
	IF B$ = "19" THEN B$ = "19200"
	IF B$ = "11" THEN B$ = "110" ELSE IF LEN(B$) = 2 THEN B$ = B$ + "00"
	GOSUB 500 : P$ = I$ : IF P$ = "" THEN P$ = "N"
	GOSUB 500 : D$ = I$ : IF D$ = "" THEN D$ = "8"
	GOSUB 500 : S$ = I$ : IF S$ = "" THEN S$ = "1"
	MS$ = "settings" : IF R$ <> "" THEN GOTO 1990
	MS$ = "baud rate" : IF LEN(B$) > 5 THEN GOTO 1990
	N = VAL(B$) : IF B$ <> MID$(STR$(N), 2) OR N < 110 OR N > 19200 THEN GOTO 1990
	MS$ = "parity" : IF LEN(P$) <> 1 OR INSTR("NOE", P$) = 0 THEN GOTO 1990
	MS$ = "data or stop bits"
	IF D$ <> "7" AND D$ <> "8" OR S$ <> "1" AND S$ <> "2" THEN GOTO 1990
	OPEN F$ + B$ + "," + P$ + "," + D$ + "," + S$ + ",0" AS #1
	CLOSE #1
	END
200	' Printer: send the IBM/Epson codes for condensed (132 columns) or
	' normal (80 columns) print, and for 8 or 6 lines per inch
	O$ = "COLS=LINES=" : GOSUB 700
	GOSUB 500 : C$ = I$
	GOSUB 500 : L$ = I$
	MS$ = "settings" : IF R$ <> "" OR C$ + L$ = "" THEN GOTO 1990
	MS$ = "columns"
	IF C$ <> "" AND C$ <> "80" AND C$ <> "132" THEN GOTO 1990
	MS$ = "lines"
	IF L$ <> "" AND L$ <> "6" AND L$ <> "8" THEN GOTO 1990
	OPEN F$ FOR OUTPUT AS #1
	IF C$ = "132" THEN PRINT #1, CHR$(15);
	IF C$ = "80" THEN PRINT #1, CHR$(18);
	IF L$ = "8" THEN PRINT #1, CHR$(27); "0";
	IF L$ = "6" THEN PRINT #1, CHR$(27); "2";
	CLOSE #1
	' The driver remembers them for us (see 800), since a printer can't say
	N = VAL(L$) * 256 + VAL(C$) : GOSUB 800
	END
300	' Console: omitted options don't change (a font with a drive needs
	' quotes, since its colon would end the command)
	IF M$ = "" THEN GOSUB 1100 : END
	O$ = "COLS=LINES=FONT=" : GOSUB 700
	GOSUB 500 : C$ = I$
	GOSUB 500 : L$ = I$
	GOSUB 500 : F$ = I$
	MS$ = "settings" : IF R$ <> "" OR C$ + L$ + F$ = "" THEN GOTO 1990
	MS$ = "columns"
	IF C$ <> "" AND C$ <> "40" AND C$ <> "80" AND C$ <> "132" THEN GOTO 1990
	W = VAL(C$) : R = VAL(L$) : MS$ = "rows"
	IF L$ <> "" THEN IF L$ <> MID$(STR$(R), 2) OR R < 25 OR R > 50 AND R <> 60 THEN GOTO 1990
	IF LEFT$(F$, 1) = CHR$(34) THEN F$ = MID$(F$, 2, LEN(F$) - 2)
	X = F$ <> ""
	' IOCTL &HD1 gets the console's size (C columns and L rows), which
	' omitted options don't change, but a console that shares the screen
	' has fewer of both, and more than 25 rows need a mode set to keep them
	DOS &H44D1, 1 : C = DOS(3) AND 255 : L = DOS(3) \ 256
	S = W OR R : IF R = 0 AND L > 25 THEN R = L : S = 2
	IF W = 0 THEN W = 80 : IF C <= 40 THEN W = 40 ELSE IF C > 80 THEN W = 132
	IF X = 0 THEN GOTO 390
	OPEN "CON:" FOR OUTPUT AS #1
	IF F$ <> "ROM" THEN GOTO 350
	' The adapter's own fonts have only 25, 43, 50, or 60 rows, so the current
	' rows (S = 2) may have to change
	IOCTL #1, &HDE, 0, 0
	IF S = 2 AND R <> 43 AND R <> 50 AND R <> 60 THEN R = 25
	GOTO 380
350	' Font: a name without a path is in BD\FNT on the system drive.  The
	' adapter has V scan lines (a VGA sets bit 0 of 40:89h), and the font
	' has T rows to match (25 if there's no other number)
	DOS &H3704 : A = DOS(3) : P$ = CHR$(A AND 255)
	IF INSTR(F$, ":") = 0 AND INSTR(F$, P$) = 0 THEN F$ = CHR$(A \ 256) + ":" + P$ + "BD" + P$ + "FNT" + P$ + F$
	DEF SEG = &H40 : V = 350 : IF PEEK(&H89) AND 1 THEN V = 400
	DEF SEG : T = R : IF T = 0 THEN T = 25
	' O$ is the name without its path (which ends at I)
	I = LEN(F$)
360	IF I THEN IF INSTR(":" + P$, MID$(F$, I, 1)) = 0 THEN I = I - 1 : GOTO 360
	O$ = MID$(F$, I + 1) : IF INSTR(O$, ".") THEN GOTO 370
	' A name without an extension is an ID, whose fonts are IDhh.FNT (hh =
	' their lines, H): choose the one whose rows are closest to T, or if
	' there are two, the one with more lines (M)
	K = 0 : M = 0 : B = 99
	J = LEN(F$) - I + 6 : G$ = DIR$(F$ + "??.FNT")
	WHILE G$ <> ""
	H = CVL(MID$(G$, 6)) \ 256 : IF LEN(G$) - 9 = J THEN K = 1 ELSE H = 0
	IF H * 25 <= V AND (H >= 8 OR H > 0 AND T = 25) THEN GOSUB 600 : D = ABS(N - T) : IF D < B OR D = B AND H > M THEN B = D : M = H : U$ = LEFT$(F$, I) + MID$(G$, 10)
	G$ = DIR$
	WEND
	IF K = 0 THEN F$ = O$ : ERROR 53 ' BERR_NOFILE
	IF M = 0 THEN ERROR 5 ' BERR_ILLFUNC (they're all too tall)
	F$ = U$
370	' A font is 256 characters, each with H = LOF / 256 lines, which go to
	' the console (IOCTL &HDE) in records of up to 255 bytes (the most a
	' string holds), with H + 128 if it's for more than 25 rows
	OPEN F$ FOR INPUT AS #2 : J = LOF(2) : CLOSE #2
	H = J \ 256 : IF H = 0 OR H > 16 OR J MOD 256 THEN ERROR 5 ' BERR_ILLFUNC
	GOSUB 600 : J = H * 256 : IF T > 25 AND N > 25 THEN J = J - 32768 : R = N ELSE IF R THEN R = 25
	N = 255 \ H
	OPEN F$ AS #2 LEN = N * H : FIELD #2, N * H AS D$
	FOR I = 0 TO 255 STEP N : GET #2 : IOCTL #1, &HDE, D$, J + I : NEXT
	' With no lines, the record is the font's name, for 1100
	IOCTL #1, &HDE, LEFT$(O$, 15), &H8000
380	CLOSE
	IF S = 0 THEN END
390	' WIDTH does nothing if the mode and rows don't change, so select 25 rows
	' first if there's a font to load for more
	IF X AND R > 25 THEN WIDTH W, 25
	IF R THEN WIDTH W, R ELSE WIDTH W
	' Like PC DOS, clear the screen with the default colors (white on
	' black, and a white border), even if the mode didn't change
	COLOR 7, 0, 7 : CLS
	END
400	' Sound: OFF turns off the sound, whichever session started it (with
	' DOS_UTL_SOUND's AL = 1); otherwise, play frequency (37-32767 Hz) for
	' duration clock ticks (1-65535, 18.2 per second), by default the
	' longest (about an hour), unless MODE SOUND OFF stops it sooner
	MS$ = "sound"
	R$ = UCASE$(ARG$(2)) + "," : IF ARG$(3) <> "" THEN GOTO 1990
	GOSUB 500 : F$ = I$ : GOSUB 500 : D$ = I$ : IF R$ <> "" THEN GOTO 1990
	IF F$ = "OFF" AND D$ = "" THEN DOS &HA601 : END ' DOS_UTL_SOUND
	MS$ = "frequency"
	F = VAL(F$) : D = 65535 : IF D$ <> "" THEN D = VAL(D$)
	IF F$ <> MID$(STR$(F), 2) OR F < 37 OR F > 32767 THEN GOTO 1990
	MS$ = "duration"
	IF D$ <> "" AND D$ <> MID$(STR$(D), 2) THEN GOTO 1990
	IF D < 1 OR D > 65535 THEN GOTO 1990
	DOS &HA600, 0, D, 1193182 \ F ' DOS_UTL_SOUND
	END
500	' Return the next comma-separated item of R$ in I$
	I = INSTR(R$, ",")
	IF I = 0 THEN I$ = "" : RETURN
	I$ = LEFT$(R$, I - 1) : R$ = MID$(R$, I + 1)
	RETURN
600	' Return the rows (N) of a font with H lines: a VGA displays 350 scan lines
	' for 43 rows and 480 for 60, which give 8-line characters exactly that many
	N = V \ H : IF H = 8 AND (T = 43 OR T = 60 AND V = 400) THEN N = T
	RETURN
700	' Return a device's options in R$, as items for 500: either M$ alone, or
	' if it has a keyword (eg, BAUD=9600), it and the arguments after it, in
	' any order, once each, whose keywords are in O$
	R$ = M$ + "," : N = Q
	IF INSTR(M$, "=") = 0 THEN GOTO 720
	R$ = "" : N = Q - 1
	WHILE O$ <> ""
	J = INSTR(O$, "=") : K$ = LEFT$(O$, J) : O$ = MID$(O$, J + 1)
	I = Q : A$ = M$
710	IF A$ <> "" AND LEFT$(A$, J) <> K$ THEN A$ = UCASE$(ARG$(I)) : I = I + 1 : GOTO 710
	IF A$ <> "" THEN N = N + 1 : IF LEN(A$) = J THEN MS$ = "argument: " + A$ : GOTO 1990
	R$ = R$ + MID$(A$, J + 1) + ","
	WEND
	' Argument N follows the ones used, so if there is one, it's unknown or
	' repeated
720	MS$ = "argument: " + ARG$(N) : IF ARG$(N) <> "" THEN GOTO 1990
	ON ERROR GOTO 900
	RETURN
800	' Return port F$'s settings in P (IOCTL &HB3), after setting a printer's
	' to N (lines * 256 + columns, where 0 leaves one alone).  A "?" after a
	' serial port's name opens it without setting it
	DOS &H3D02, 0, 0, F$ + "?" : I = DOS(0)
	DOS &H44B3, I, N : P = DOS(3)
	DOS &H3E00, I
	RETURN
900	' Report a runtime error, whose number (E) is the exit code; a port that
	' doesn't exist is error 75 from DOS (see 800), but 68 from OPEN
	CLOSE
	E = ERR : IF E = 75 THEN E = 68 ' BERR_NODEVICE
	MS$ = "Unable to set the mode (error" + STR$(E) + ")"
	IF E = 5 THEN MS$ = "Illegal function call" ' BERR_ILLFUNC
	IF E = 53 OR E = 68 THEN MS$ = "Unable to find " + F$ ' BERR_NOFILE
	GOTO 1980
1000	' Print every device's settings, skipping any port that doesn't exist
	GOSUB 1100
	ON ERROR GOTO 1020
	FOR B = 1 TO 7
	F$ = "COM" + CHR$(48 + B) + ":" : IF B > 4 THEN F$ = "LPT" + CHR$(44 + B) + ":"
	GOSUB 1200
1010	NEXT
	END
1020	RESUME 1010
1100	' Print the console's size, font, and adapter, using STDERR (2), since
	' STDOUT may be a file or a pipe
	DOS &H44D1, 2 : C = DOS(3) AND 255 : L = DOS(3) \ 256
	PRINT "CON:"; MID$(STR$(C), 2); ","; MID$(STR$(L), 2);
	' IOCTL &HDA says (with CX = 5) whether the adapter has an EGA or VGA's
	' graphics mode, which is an error on a terminal (so ask here, not in a
	' subroutine), or returns the video mode, which is always 7 on an MDA, or
	' (with CX = 6) character I of the font's name, or 0 after the last one
	ON ERROR GOTO 1120 : A$ = "CGA" : F$ = "" : I = 0
	DOS &H44DA, 2, 5, 13 : IF DOS(3) = 13 THEN A$ = "EGA"
	DOS &H44DA, 2, 5, 18 : IF DOS(3) = 18 THEN A$ = "VGA"
	DOS &H44DA, 2 : IF (DOS(3) AND 255) = 7 THEN A$ = "MDA"
1110	DOS &H44DA, 2, 6, I : J = DOS(3)
	IF J THEN F$ = F$ + CHR$(J) : I = I + 1 : GOTO 1110
	IF F$ = "" THEN F$ = "ROM" ' (the adapter's own font)
	PRINT ","; F$; " ("; A$; ")"
	RETURN
1120	RESUME 1130
1130	PRINT ' (a terminal has no font or adapter)
	RETURN
1200	' Print port F$'s settings, in the form that sets them (a serial port's
	' are its divisor, V, and line control register, D)
	N = 0 : GOSUB 800 : PRINT F$;
	IF LEFT$(F$, 1) = "L" THEN PRINT MID$(STR$(P AND 255), 2); ","; MID$(STR$(P \ 256), 2) : RETURN
	V = P \ 32 : D = P AND 31 : IF V THEN V = 115200 \ V
	G$ = "N" : IF D AND 8 THEN G$ = "O" : IF D AND 16 THEN G$ = "E"
	PRINT MID$(STR$(V), 2); ","; G$; ","; CHR$(53 + (D AND 3)); ","; CHR$(49 + (D AND 4) \ 4)
	RETURN
1980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code E
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END E
1990	E = 80 ' BERR_USAGE
	MS$ = "Invalid " + MS$
	GOTO 1980
