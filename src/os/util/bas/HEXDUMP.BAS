	' HEXDUMP.BAS: displays a file in hexadecimal
	'
	'   HEXDUMP file [/S offset] [/N length]
	'
	' Each line shows 16 bytes in the format of DEBUG's DB command: an
	' address, the bytes in hex (with a dash after the 8th byte), and the
	' bytes as characters (with a period for each one outside 20h-7Eh).
	' The address is the file offset, as a segment (1000h for each 64K) and
	' an offset.  On a console narrower than those 75 columns (eg, 40),
	' each line shows 8 bytes (with the dash after the 4th), and the
	' address is the offset in hex (5 or more digits).  /S starts at a
	' decimal offset (default 0), and /N stops after length bytes (default:
	' the rest of the file); as in DEBUG, lines begin at multiples of their
	' size, so the first and last can be partial.
	' Options start with the switch char (W$), which is "/" unless
	' CONFIG.BD changes it (eg, to "-").
	'
	' The file (P$) is read as 128-byte random access records (R$), so a
	' line never spans two records.  Each line is a PRINTF of the address
	' and the bytes (B), using the format in F$ (which uses only the first
	' NB bytes), followed by their characters (L$); a partial line uses a
	' copy (G$) that prints spaces (%-2c of 32) in place of the bytes it
	' doesn't display.
	'
	DEFINT A-Z
	DIM B(16)
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	N = -1 : I = 1 : A$ = ARG$(1)
	WHILE A$ <> ""
	C$ = UCASE$(A$)
	IF C$ = W$ + "S" THEN I = I + 1 : S = VAL(ARG$(I)) : GOTO 10
	IF C$ = W$ + "N" THEN I = I + 1 : N = VAL(ARG$(I)) : GOTO 10
	' Any other option, or a second file, is an error
	IF LEFT$(C$, 1) = W$ OR P$ <> "" THEN GOTO 990
	P$ = C$
10	I = I + 1 : A$ = ARG$(I)
	WEND
	' So is a negative offset (but a negative length means the rest)
	IF P$ = "" THEN MS$ = "Missing filename" : GOTO 990
	IF S < 0 THEN MS$ = "Invalid offset" : GOTO 990
	' Lines have 16 bytes (NB), or 8 if the console (whose width IOCTL &HD1
	' gets) has fewer than 76 columns; output that isn't to a console (eg,
	' a file or pipe, which don't support IOCTL &HD1) gets 16
	NB = 16 : ON ERROR GOTO 910
	DOS &H44D1, 1 : IF (DOS(3) AND 255) < 76 THEN NB = 8
20	ON ERROR GOTO 900
	IF DIR$(P$, &H16) = "" THEN X = 53 : MS$ = "Unable to find " + P$ : GOTO 980 ' BERR_NOFILE
	ON ERROR GOTO 0
	OPEN P$ AS #1 LEN = 128 : FIELD #1, 128 AS R$
	' E is the offset after the last byte to display (0 if there are none)
	E = LOF(1) : IF N >= 0 AND N < E - S THEN E = S + N
	IF E <= S THEN E = 0
	' The address is a segment (M = 4096 per 64K) and offset, or with 8
	' bytes, the offset's high digits (M = 1) and low 4 digits; byte J's
	' "%02x" is at J * 5 + D, and the dash replaces the space after the
	' middle byte
	F$ = "%04x:%04x " : M = 4096 : IF NB = 8 THEN F$ = "%x%04x " : M = 1
	D = LEN(F$) - 4
	FOR J = 1 TO NB : F$ = F$ + "%02x " : NEXT
	MID$(F$, NB * 5 \ 2 + D + 4, 1) = "-" : F$ = F$ + " " : G$ = F$
	FOR R = S - S MOD NB TO E - 1 STEP NB
	K = R \ 128 + 1 : IF K <> K0 THEN GET #1, K : K0 = K
	L$ = MID$(R$, (R AND 127) + 1, NB)
	' Columns J1 through J2 are the bytes to display
	J1 = S - R + 1 : IF J1 < 1 THEN J1 = 1
	J2 = E - R : IF J2 > NB THEN J2 = NB
	IF J1 = 1 AND J2 = NB THEN GOTO 30
	FOR J = 1 TO NB
	IF J < J1 OR J > J2 THEN B(J) = 32 : MID$(L$, J, 1) = " " : MID$(G$, J * 5 + D, 4) = "%-2c"
	NEXT
30	FOR J = J1 TO J2
	B = ASC(MID$(L$, J, 1)) : B(J) = B
	IF B < 32 OR B > 126 THEN MID$(L$, J, 1) = "."
	NEXT
	PRINTF USING G$; (R \ 65536) * M, R AND 65535, B(1), B(2), B(3), B(4), B(5), B(6), B(7), B(8), B(9), B(10), B(11), B(12), B(13), B(14), B(15), B(16);
	PRINT L$
	IF J1 > 1 OR J2 < NB THEN G$ = F$
	NEXT
	CLOSE
	END
900	' DIR$ reports only an invalid drive
	X = 77 : MS$ = "Invalid drive" : GOTO 980 ' BERR_BADDRIVE
910	RESUME 20
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	IF MS$ = "" THEN MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOTO 980
