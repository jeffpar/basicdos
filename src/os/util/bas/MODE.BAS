	' MODE.BAS: sets the display, a serial port, or a printer, or plays or
	' stops a sound
	'
	'   MODE [video options|serial port options|parallel port options|
	'         sound options]
	'
	' Video options:
	'   40|80|132|BW40|BW80|CO40|CO80|MONO[,rows] [FONT=file|id|ROM]
	'                                         columns (and color), rows, and
	'                                         the font (EGA or VGA) that has
	'                                         the closest number of rows, or
	'                                         the adapter's own (ROM)
	'   CON: [COLS=columns] [LINES=rows] [FONT=file|id|ROM]
	'                                         the same, without color
	' Serial port options:
	'   COMn:baud[,parity[,data[,stop]]]      eg, COM1:9600,N,8,1
	'   COMn: BAUD=baud [PARITY=parity] [DATA=data] [STOP=stop]
	' Parallel port options:
	'   LPTn:[cols][,lines]                   printer columns (80 or 132)
	'                                         and lines per inch (6 or 8)
	'   LPTn: [COLS=cols] [LINES=lines]       the same
	' Sound options:
	'   SOUND frequency[,duration]|OFF        plays a tone, or stops any
	'                                         sound
	'
	' A serial port is set by opening it with its parameters and an input
	' buffer length of 0, which initializes the port and releases it again
	' (a port that's already open, eg, the console, isn't changed).
	'
	' The console knows which rows the display adapter supports (43 needs
	' an EGA or VGA, and 50 needs a VGA), and anything else that it can't
	' display (eg, 40 columns on an MDA, or 132 on anything but a VT100
	' terminal) is an error, too.  As in PC DOS, BW and CO are only for a
	' color adapter, and MONO (80 columns) is only for an MDA.
	'
	DEFINT A-Z
	' The display's options: columns, rows, whether there's a font, and the
	' form (0 for CON:, or 1 for a mode, 2 if it's BW, 3 if it's CO, or -1
	' if it's MONO)
	W = 0 : R = 0 : X = 0 : Q = 0 : F$ = ""
	M$ = UCASE$(ARG$(1))
	IF M$ = "CON:" THEN GOTO 300
	IF LEFT$(M$, 3) = "COM" THEN GOTO 100
	IF LEFT$(M$, 3) = "LPT" THEN GOTO 200
	IF M$ = "SOUND" THEN GOTO 400
	R$ = M$ + ","
	GOSUB 500 : M$ = I$
	GOSUB 500 : L$ = I$
	IF R$ <> "" THEN GOTO 990
	W$ = RIGHT$(M$, 2)
	IF M$ = "132" THEN W$ = M$ : M$ = "80"
	IF M$ = "MONO" THEN W$ = "80" : M$ = W$ : Q = -1
	IF W$ <> "40" AND W$ <> "80" AND W$ <> "132" THEN GOTO 990
	IF LEN(M$) <> 2 AND LEFT$(M$, 2) <> "BW" AND LEFT$(M$, 2) <> "CO" THEN GOTO 990
	IF L$ <> "" THEN IF LEN(L$) <> 2 THEN GOTO 990 ELSE R = VAL(L$) : IF L$ <> MID$(STR$(R), 2) OR R < 25 OR R > 50 THEN GOTO 990
	W = VAL(W$) : IF Q = 0 THEN Q = 1
	IF LEFT$(M$, 2) = "BW" THEN Q = 2
	IF LEFT$(M$, 2) = "CO" THEN Q = 3
	GOTO 300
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
	IF R$ <> "" OR LEN(B$) > 5 THEN GOTO 990
	N = VAL(B$) : IF B$ <> MID$(STR$(N), 2) OR N < 110 OR N > 19200 THEN GOTO 990
	IF LEN(P$) <> 1 OR INSTR("NOE", P$) = 0 THEN GOTO 990
	IF D$ <> "7" AND D$ <> "8" OR S$ <> "1" AND S$ <> "2" THEN GOTO 990
	OPEN F$ + B$ + "," + P$ + "," + D$ + "," + S$ + ",0" AS #1
	CLOSE #1
	END
200	' Printer: send the IBM/Epson codes for condensed (132 columns) or
	' normal (80 columns) print, and for 8 or 6 lines per inch
	O$ = "COLS=LINES=" : GOSUB 700
	GOSUB 500 : C$ = I$
	GOSUB 500 : L$ = I$
	IF R$ <> "" OR C$ + L$ = "" THEN GOTO 990
	IF C$ <> "" AND C$ <> "80" AND C$ <> "132" THEN GOTO 990
	IF L$ <> "" AND L$ <> "6" AND L$ <> "8" THEN GOTO 990
	OPEN F$ FOR OUTPUT AS #1
	IF C$ = "132" THEN PRINT #1, CHR$(15);
	IF C$ = "80" THEN PRINT #1, CHR$(18);
	IF L$ = "8" THEN PRINT #1, CHR$(27); "0";
	IF L$ = "6" THEN PRINT #1, CHR$(27); "2";
	CLOSE #1
	END
300	' Console: options are separated by spaces, in any order, once each (a
	' FONT with a drive needs quotes, since its colon ends the command), and
	' only FONT can follow a mode
	I = 2
310	A$ = UCASE$(ARG$(I)) : IF A$ = "" THEN GOTO 330
	J = INSTR(A$, "=") : K$ = LEFT$(A$, J) : V$ = MID$(A$, J + 1)
	IF LEN(V$) > 1 AND LEFT$(V$, 1) = CHR$(34) THEN V$ = MID$(V$, 2, LEN(V$) - 2)
	IF K$ = "FONT=" AND X = 0 AND V$ <> "" THEN X = 1 : F$ = V$ : GOTO 320
	IF V$ = "132" AND K$ = "COLS=" AND W = 0 THEN W = 132 : GOTO 320
	IF LEN(V$) <> 2 THEN GOTO 990
	N = VAL(V$) : IF V$ <> MID$(STR$(N), 2) THEN GOTO 990
	IF K$ = "COLS=" AND W = 0 AND (N = 40 OR N = 80) THEN W = N : GOTO 320
	IF K$ <> "LINES=" OR Q OR R OR N < 25 OR N > 50 THEN GOTO 990
	R = N
320	I = I + 1 : GOTO 310
330	IF I = 2 AND Q = 0 THEN GOTO 990
	' IOCTL &HDA gets the console's video mode (J), which is always 7 on an
	' MDA (MONO), and never on a color adapter (BW and CO); a console that
	' has no mode (eg, a file) isn't an MDA
	J = 0 : ON ERROR GOTO 910 : DOS &H44DA, 1 : J = DOS(3) AND 255
340	ON ERROR GOTO 900
	IF Q < 0 AND J <> 7 OR Q > 1 AND J = 7 THEN ERROR 5 ' BERR_ILLFUNC
	IF Q AND X = 0 THEN GOTO 390
	' IOCTL &HD1 gets the console's size (C columns and L rows), which
	' omitted options don't change, but a console that shares the screen
	' has fewer of both, and more than 25 rows need a mode set to keep them
	DOS &H44D1, 1 : C = DOS(3) AND 255 : L = DOS(3) \ 256
	S = W OR R : IF R = 0 AND L > 25 THEN R = L : S = 2
	IF W = 0 THEN W = 80 : IF C <= 40 THEN W = 40 ELSE IF C > 80 THEN W = 132
	IF X = 0 THEN GOTO 390
	OPEN "CON:" FOR OUTPUT AS #1
	IF F$ <> "ROM" THEN GOTO 350
	' The adapter's own fonts have only 25, 43, or 50 rows, so the current
	' rows (S = 2) may have to change
	IOCTL #1, &HDE, 0, 0
	IF S = 2 AND R <> 43 AND R <> 50 THEN R = 25
	GOTO 380
350	' Font: a name without a path is in BD\FNT on the system drive.  The
	' adapter has V scan lines (a VGA sets bit 0 of 40:89h), and the font
	' has T rows to match (25 if there's no other number)
	DOS &H3704 : A = DOS(3) : P$ = CHR$(A AND 255)
	IF INSTR(F$, ":") = 0 AND INSTR(F$, P$) = 0 THEN F$ = CHR$(A \ 256) + ":" + P$ + "BD" + P$ + "FNT" + P$ + F$
	DEF SEG = &H40 : V = 350 : IF PEEK(&H89) AND 1 THEN V = 400
	DEF SEG : T = R : IF T = 0 THEN T = 25
	IF INSTR(F$, ".") THEN GOTO 370
	' A name without an extension is an ID, whose fonts are IDhh.FNT (hh =
	' their lines, H): choose the one whose rows are closest to T, or if
	' there are two, the one with more lines (M)
	I = LEN(F$) : K = 0 : M = 0 : B = 99
360	IF I THEN IF INSTR(":" + P$, MID$(F$, I, 1)) = 0 THEN I = I - 1 : GOTO 360
	J = LEN(F$) - I + 6 : G$ = DIR$(F$ + "??.FNT")
	WHILE G$ <> ""
	H = CVL(MID$(G$, 6)) \ 256 : IF LEN(G$) - 9 = J THEN K = 1 ELSE H = 0
	IF H * 25 <= V AND (H >= 8 OR H > 0 AND T = 25) THEN GOSUB 600 : D = ABS(N - T) : IF D < B OR D = B AND H > M THEN B = D : M = H : U$ = LEFT$(F$, I) + MID$(G$, 10)
	G$ = DIR$
	WEND
	IF K = 0 THEN F$ = MID$(F$, I + 1) : ERROR 53 ' BERR_NOFILE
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
380	CLOSE
	IF S = 0 THEN END
390	IF Q > 1 THEN SCREEN 0, Q - 2
	' WIDTH does nothing if the mode and rows don't change, so select 25 rows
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
	R$ = UCASE$(ARG$(2)) + "," : IF ARG$(3) <> "" THEN GOTO 990
	GOSUB 500 : F$ = I$ : GOSUB 500 : D$ = I$ : IF R$ <> "" THEN GOTO 990
	IF F$ = "OFF" AND D$ = "" THEN DOS &HA601 : END ' DOS_UTL_SOUND
	F = VAL(F$) : D = 65535 : IF D$ <> "" THEN D = VAL(D$)
	IF F$ <> MID$(STR$(F), 2) OR F < 37 OR F > 32767 THEN GOTO 990
	IF D$ <> "" AND D$ <> MID$(STR$(D), 2) THEN GOTO 990
	IF D < 1 OR D > 65535 THEN GOTO 990
	DOS &HA600, 0, D, 1193182 \ F ' DOS_UTL_SOUND
	END
500	' Return the next comma-separated item of R$ in I$
	I = INSTR(R$, ",")
	IF I = 0 THEN I$ = "" : RETURN
	I$ = LEFT$(R$, I - 1) : R$ = MID$(R$, I + 1)
	RETURN
600	' Return the rows (N) of a font with H lines: a VGA displays only 350 scan
	' lines for 43 rows, which give 8-line characters exactly that many
	N = V \ H : IF T = 43 AND H = 8 THEN N = 43
	RETURN
700	' Return a port's options in R$, as items for 500: either those after the
	' port's colon, or those that follow it as separate arguments (eg,
	' BAUD=9600), in any order, once each, whose keywords are in O$.  The
	' port's name is returned in F$
	IF MID$(M$, 5, 1) <> ":" THEN GOTO 990
	R$ = MID$(M$, 6) + "," : N = 2
	IF R$ <> "," THEN GOTO 720
	R$ = ""
	WHILE O$ <> ""
	J = INSTR(O$, "=") : K$ = LEFT$(O$, J) : O$ = MID$(O$, J + 1) : I = 2
710	A$ = UCASE$(ARG$(I)) : IF A$ <> "" AND LEFT$(A$, J) <> K$ THEN I = I + 1 : GOTO 710
	IF A$ <> "" THEN N = N + 1 : IF LEN(A$) = J THEN GOTO 990
	R$ = R$ + MID$(A$, J + 1) + ","
	WEND
	' N - 2 arguments were used, so any others are unknown or repeated
720	IF ARG$(N) <> "" THEN GOTO 990
	F$ = LEFT$(M$, 5) : ON ERROR GOTO 900
	RETURN
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE
	IF ERR = 5 THEN PRINT "Illegal function call" : END ERR ' BERR_ILLFUNC
	IF ERR = 53 OR ERR = 68 THEN PRINT "Unable to find "; F$ : END ERR ' BERR_NOFILE and BERR_NODEVICE
	PRINT "Unable to set the mode (error"; STR$(ERR); ")" : END ERR
910	RESUME 340
990	END 80 ' BERR_USAGE
