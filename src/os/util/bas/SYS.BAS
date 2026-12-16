	' SYS.BAS: transfers the system files to a drive, making it bootable
	'
	'   SYS drive: [/D]
	'
	' Copies BASDEV.COM and BASDOS.COM to the root of drive D$, and
	' COMMAND.COM to D$'s BD\BIN, from the same places on the system drive
	' (V$, which COMMAND.COM was loaded from), replacing any copies there,
	' makes them read-only (BASDEV and BASDOS hidden system files, too),
	' and gives D$'s boot sector V$'s boot code, keeping D$'s BPB.  The
	' boot code follows the system files' FAT chains, so they can be
	' anywhere on D$.  If D$ already has all of that, nothing is changed.
	' If D$'s root has a COMMAND.COM, D$ probably boots another DOS, so SYS
	' asks before changing anything.  The boot sector is written last, in
	' case anything else fails.  Just before that, /D saves D$'s old boot
	' sector as PCBOOT.BIN (which must not already exist), which
	' BASIC-DOS boots instead when ESC is pressed at a hard disk's boot
	' message (see pc_boot in devinit.asm).  Options start with the switch
	' char (W$), "/" unless CONFIG.BD changes it.
	'
	' /N removes the boot message and its wait (without /N, they're
	' restored).  It's intentionally undocumented, because it can cause
	' problems: without the wait, there's no time to press ESC, so there's
	' no way to dual-boot.
	'
	' The BPB ends with the drive, sectors per cylinder, and first root
	' directory and data sectors, which the boot code relies on, so they're
	' recalculated from the rest of D$'s BPB (which another DOS may have
	' written).
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	Y$ = CHR$(13) + CHR$(10) : Z$ = CHR$(0) + CHR$(1)
	D$ = "" : C$ = Y$ : I = 1 : A$ = UCASE$(ARG$(1))
	WHILE A$ <> ""
	IF A$ = W$ + "N" THEN C$ = Z$ : GOTO 10
	' X is 1 once /D is given, so a second /D is an error
	IF A$ = W$ + "D" AND X = 0 THEN X = 1 : GOTO 10
	' Any other option, or a second drive (or anything else), is an error
	IF LEN(A$) <> 2 OR RIGHT$(A$, 1) <> ":" OR D$ <> "" THEN GOTO 990
	D$ = A$
10	I = I + 1 : A$ = UCASE$(ARG$(I))
	WEND
	IF D$ = "" THEN GOTO 990
	' DOS function &H3704 returns the system drive (DH) and path char (DL)
	DOS &H3704 : A = DOS(3) : V$ = CHR$(A \ 256) + ":" : PC$ = CHR$(A AND 255)
	IF D$ = V$ THEN PRINT "Cannot transfer the system to the system drive" : END 1
	ON ERROR GOTO 900
	' Read the system drive's boot sector (records of 255, 255, and 2
	' bytes)
	OPEN V$ AS #1 LEN = 255
	FIELD #1, 255 AS R$
	GET #1, 1 : B1$ = R$ : GET #1, 2 : B2$ = R$ : GET #1, 3 : B3$ = LEFT$(R$, 2)
	CLOSE #1
	' The boot code must be our version (K$, including any revision letter
	' that DOS returns in CH), whose number is followed by the CR,LF (Y$)
	' before the boot message, or by 0,1 (Z$), which ends the string before
	' the message and makes the boot code wait 1 tick instead; the system
	' drive's copy could be either, or could be other boot code, which we
	' can't use
	DOS &H3000 : A = DOS(0)
	K$ = CHR$(48 + (A AND 255)) + "." + RIGHT$(STR$(100 + A \ 256), 2)
	A = DOS(2) \ 256 : IF A THEN K$ = K$ + CHR$(A)
	P = INSTR(B2$, K$ + Y$) : IF P = 0 THEN P = INSTR(B2$, K$ + Z$)
	IF P = 0 THEN PRINT "Drive "; V$; " doesn't have BASIC-DOS "; K$; " boot code" : END 1
	MID$(B2$, P + LEN(K$), 2) = C$
	' Check D$'s BPB: 512-byte sectors and a FAT media ID
	OPEN D$ AS #1 LEN = 255
	FIELD #1, 255 AS R$
	GET #1, 1 : T$ = R$ : GET #1, 2 : T2$ = R$ : GET #1, 3 : T3$ = LEFT$(R$, 2)
	CLOSE #1
	IF CVI(MID$(T$, 12, 2)) <> 512 OR ASC(MID$(T$, 22)) < &HF0 THEN GOTO 910
	' The 20-character boot message after the CR,LF (or 0,1) names D$'s
	' media, so a hard disk volume (media ID F8h) gets the hard disk
	' message (the diskette message starts with a CR, to make it 20
	' characters, too)
	M$ = CHR$(13) + "Diskette loading..."
	IF ASC(MID$(T$, 22)) = &HF8 THEN M$ = "Hard disk loading..."
	MID$(B2$, P + LEN(K$) + 2) = M$
	' Build the new boot sector: the boot code with D$'s BPB
	' Before DOS 3.3, the hidden sector count was only a word, followed by
	' the boot drive (80h), which can't be part of a valid 32-bit count
	N$ = MID$(T$, 4, 33)
	IF ASC(MID$(N$, 28)) > 127 THEN MID$(N$, 28, 2) = MKI$(0)
	H = CVI(MID$(T$, 27, 2)) * CVI(MID$(T$, 25, 2))
	R = CVI(MID$(T$, 15, 2)) + ASC(MID$(T$, 17)) * CVI(MID$(T$, 23, 2))
	B = R + (CVI(MID$(T$, 18, 2)) * 32 + 511) \ 512
	B1$ = LEFT$(B1$, 3) + N$ + CHR$(0) + MKI$(H) + MKI$(R) + MKI$(B) + MID$(B1$, 44)
	' With /D, D$ can't already have a PCBOOT.BIN (Q$), which could be the
	' only copy of another DOS's boot sector, or our boot code (with
	' BASDEV.COM's name), which isn't worth saving
	G$ = PC$ + "BD" + PC$ + "BIN" + PC$ : Q$ = D$ + PC$ + "PCBOOT.BIN"
	IF X = 0 THEN GOTO 100
	IF EXISTS(Q$) THEN PRINT "Drive "; D$; " already has dual-boot" : END 1
	IF INSTR(T$, "BASDEV  COM") THEN GOTO 920
	' If D$ already has this boot sector, compare the system files, too, up
	' to the first difference (a different boot sector always needs SYS)
100	IF B1$ <> T$ OR B2$ <> T2$ OR B3$ <> T3$ THEN GOTO 200
	FOR I = 1 TO 3
	GOSUB 500
	IF NOT EXISTS(F$) THEN GOTO 200
	OPEN S$ AS #1 LEN = 255 : FIELD #1, 255 AS R$
	OPEN F$ AS #2 LEN = 255 : FIELD #2, 255 AS R2$
	L = LOF(1) : IF L <> LOF(2) THEN GOTO 200
	FOR J = 1 TO (L + 254) \ 255
	GET #1, J : GET #2, J
	IF R$ <> R2$ THEN GOTO 200
	NEXT
	CLOSE
	NEXT
	GOTO 920
	' If D$'s root has a COMMAND.COM, ask first, until Y or N is entered
200	CLOSE : RESTORE
	IF NOT EXISTS(D$ + PC$ + "COMMAND.COM") THEN GOTO 300
	PRINT "This command will modify start-up files on drive "; D$
210	INPUT "Are you sure (Y/N)"; A$ : A$ = UCASE$(A$)
	IF A$ = "N" THEN END
	IF A$ <> "Y" THEN GOTO 210
	' Create D$'s BD\BIN folder (see G$) for COMMAND.COM, if needed
300	A$ = D$ + PC$ + "BD" : IF NOT EXISTS(A$) THEN DOS &H3900, 0, 0, A$
	A$ = A$ + PC$ + "BIN" : IF NOT EXISTS(A$) THEN DOS &H3900, 0, 0, A$
	' Copy each system file (first clearing the attributes of any copy
	' that's already there, so it can be replaced), and set its attributes
	' (DOS function &H4301: 1 = read-only, 2 = hidden, 4 = system)
	FOR I = 1 TO 3
	GOSUB 500
	IF EXISTS(F$) THEN DOS &H4301, 0, 0, F$
	COPY S$ F$
	IF ERRORLEVEL THEN PRINT "Unable to copy "; N$ : END 1
	DOS &H4301, 0, A, F$
	NEXT
	' With /D, save D$'s boot sector (read first, since D$ can't be open
	' while the file is) as a read-only hidden system file
	IF X = 0 THEN GOTO 400
	DIM X$(4)
	OPEN D$ AS #1 LEN = 128 : FIELD #1, 128 AS R$
	FOR I = 1 TO 4 : GET #1, I : X$(I) = R$ : NEXT
	CLOSE #1
	OPEN Q$ AS #1 LEN = 128 : FIELD #1, 128 AS R$
	FOR I = 1 TO 4 : LSET R$ = X$(I) : PUT #1, I : NEXT
	CLOSE #1
	DOS &H4301, 0, 7, Q$
	' Write the new boot sector (its signature is at the start of record 3,
	' followed by the start of D$'s first FAT)
400	OPEN D$ AS #1 LEN = 255
	FIELD #1, 255 AS R$
	GET #1, 3 : B3$ = B3$ + MID$(R$, 3)
	LSET R$ = B1$ : PUT #1, 1
	LSET R$ = B2$ : PUT #1, 2
	LSET R$ = B3$ : PUT #1, 3
	CLOSE #1
	PRINT "System transferred"
	END
	' Get system file I's name (N$) and attributes (A), and its path on D$
	' (F$) and V$ (S$); only COMMAND.COM is in BD\BIN
500	READ N$, A : H$ = PC$ : IF I = 3 THEN H$ = G$
	F$ = D$ + H$ + N$ : S$ = V$ + H$ + N$
	RETURN
	DATA "BASDEV.COM", 7, "BASDOS.COM", 7, "COMMAND.COM", 1
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE
	IF ERR = 70 THEN PRINT "Write protect error" : END ERR ' BERR_ACCESS
	IF ERR = 71 THEN PRINT "Drive not ready" : END ERR ' BERR_NOTREADY
	IF ERR = 77 THEN PRINT "Invalid drive" : END ERR ' BERR_BADDRIVE
	PRINT "Unable to transfer the system (error"; ERR; ")" : END ERR
910	PRINT "Drive "; D$; " doesn't have a FAT volume" : END 1
920	PRINT "Drive "; D$; " already contains BASIC-DOS" : END 1
990	END 80 ' BERR_USAGE
