	' LABEL.BAS: creates, changes, or deletes a drive's volume label
	'
	'   LABEL [drive:][label]
	'
	' Without a label, LABEL displays the current one and asks for a new
	' one (ENTER deletes the current label, after asking first).  A label
	' has up to 11 characters, which can't include any of these:
	' * ? / \ | . , ; : + = [ ] < > or ".
	'
	' The label is a root directory entry with attribute 8, so LABEL opens
	' the volume with 32-byte records (one per directory entry), finds the
	' root directory from the boot sector, and replaces the current label's
	' entry (or the first free entry) directly.
	'
	DEFINT A-Z
	A$ = UCASE$(ARG$) : D$ = LEFT$(CURDIR$, 2)
	IF MID$(A$, 2, 1) = ":" THEN D$ = LEFT$(A$, 2) : A$ = MID$(A$, 3)
	WHILE LEFT$(A$, 1) = " " : A$ = MID$(A$, 2) : WEND
	DOS &H3700 : IF LEFT$(A$, 1) = CHR$(DOS(3) AND 255) THEN GOTO 990
	ON ERROR GOTO 900
	GOSUB 80
	IF A$ <> "" THEN GOTO 20
	PRINT "Volume in drive "; LEFT$(D$, 1);
	IF L$ = "" THEN PRINT " has no label" ELSE PRINT " is "; L$
	LINE INPUT "Volume label (11 characters, ENTER for none)? "; A$
	A$ = UCASE$(A$)
	IF A$ <> "" OR L$ = "" THEN GOTO 20
10	INPUT "Delete current volume label (Y/N)"; C$ : C$ = UCASE$(C$)
	IF C$ = "N" THEN END
	IF C$ <> "Y" THEN GOTO 10
20	IF LEN(A$) > 11 THEN MS$ = "Too many characters in volume label" : GOTO 970
	FOR I = 1 TO LEN(A$)
	IF INSTR("*?/\|.,;:+=[]<>" + CHR$(34), MID$(A$, I, 1)) THEN GOTO 910
	NEXT
	IF A$ = "" AND L$ = "" THEN END
	' Find the root directory (R records into the volume, with NR entries):
	' the boot sector gives the bytes per sector, reserved sectors, number
	' of FATs, root directory entries, and sectors per FAT; if that's zero,
	' it's a FAT32 volume, whose root directory is a chain of clusters (RC
	' is the next one, and NR is the entries in each) that follows the FATs
	' (which begin F0 records into the volume) like any other
	OPEN D$ AS #1 LEN = 32
	FIELD #1, 32 AS E$
	GET #1, 1
	S = CVI(MID$(E$, 12, 2)) \ 32 : NR = CVI(MID$(E$, 18, 2))
	F0 = CVI(MID$(E$, 15, 2)) * S : NF = ASC(MID$(E$, 17)) * S
	R = F0 + NF * CVI(MID$(E$, 23, 2)) : RC = 0
	IF R > F0 THEN GOTO 22
	NR = ASC(MID$(E$, 14)) * S
	GET #1, 2 : RC = CVL(MID$(E$, 13, 4))
	R0 = F0 + NF * CVL(MID$(E$, 5, 4)) - 2 * NR : R = R0 + RC * NR
	' Look for the current label's entry (LE) and the first free one (FE):
	' E5h means deleted, and 0 means that it and the rest are unused
22	LE = 0 : FE = 0
25	FOR I = R + 1 TO R + NR
	GET #1, I
	C = ASC(E$) : Y = ASC(MID$(E$, 12))
	IF (C = 0 OR C = &HE5) AND FE = 0 THEN FE = I
	IF C = 0 THEN GOTO 30
	IF C <> &HE5 AND (Y AND 8) <> 0 AND Y <> 15 THEN LE = I
	NEXT
	IF RC = 0 THEN GOTO 30
	GET #1, F0 + RC \ 8 + 1
	RC = CVL(MID$(E$, (RC AND 7) * 4 + 1, 4)) AND &HFFFFFFF : R = R0 + RC * NR
	IF RC < &HFFFFFF8 THEN GOTO 25
30	IF A$ <> "" THEN GOTO 40
	IF LE THEN GET #1, LE : LSET E$ = CHR$(&HE5) + MID$(E$, 2) : PUT #1, LE
	CLOSE
	END
40	IF LE THEN FE = LE
	IF FE = 0 THEN MS$ = "Root directory full" : CLOSE : GOTO 970
	' The new entry has the label, attribute 8, the current time and date,
	' and no clusters or size
	T$ = TIME$ : Y$ = DATE$
	T = VAL(T$) * 2048 + VAL(MID$(T$, 4)) * 32 + VAL(MID$(T$, 7)) \ 2
	Y = (VAL(MID$(Y$, 7)) - 1980) * 512 + VAL(Y$) * 32 + VAL(MID$(Y$, 4))
	E2$ = MKI$(T) + MKI$(Y) + MKI$(0) + MKL$(0)
	LSET E$ = LEFT$(A$ + SPACE$(11), 11) + CHR$(8) + STRING$(10, 0) + E2$
	PUT #1, FE
	CLOSE
	END
80	' Get the current label (L$, or empty if none), which DIR$ (attribute 8
	' finds only the label) returns in NAME.EXT form
	F$ = DIR$(D$ + MID$(CURDIR$, 3, 1) + "*.*", 8)
	L$ = MID$(F$, 10) : I = INSTR(L$, ".")
	IF I THEN L$ = LEFT$(LEFT$(L$, I - 1) + SPACE$(8), 8) + MID$(L$, I + 1)
	RETURN
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE : X = ERR
	MS$ = "Unable to label drive " + D$ + " (error" + STR$(X) + ")"
	IF X = 70 THEN MS$ = "Write protect error" ' BERR_ACCESS
	IF X = 71 THEN MS$ = "Drive not ready" ' BERR_NOTREADY
	IF X = 77 THEN MS$ = "Invalid drive" ' BERR_BADDRIVE
	GOTO 980
910	MS$ = "Invalid characters in volume label"
970	X = 1
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	MS$ = "Invalid switch: " + A$
	GOTO 980
