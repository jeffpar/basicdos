	' SYS.BAS: transfers the system files to a drive, making it bootable
	'
	'   SYS drive: [/N]
	'
	' Copies BASDEV.COM, BASDOS.COM, and COMMAND.COM from the root
	' directory of the system drive (V$, which COMMAND.COM was loaded from)
	' to the root directory of drive D$ (replacing any copies already
	' there), makes them read-only (and BASDEV and BASDOS hidden system
	' files, too), and then gives D$'s boot sector the system drive's boot
	' code, keeping D$'s BPB (its disk parameters).  The boot code follows
	' the system files' FAT chains, so they can be anywhere on D$.  /N
	' removes the boot message and its wait, and without /N, they're
	' restored.  Options start with the switch char (W$), which is "/"
	' unless CONFIG.SYS changes it (eg, to "-").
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
	IF A$ = W$ + "N" THEN C$ = Z$ : GOTO 5
	' Any other option, or a second drive (or anything else), is an error
	IF LEN(A$) <> 2 OR RIGHT$(A$, 1) <> ":" OR D$ <> "" THEN GOTO 990
	D$ = A$
5	I = I + 1 : A$ = UCASE$(ARG$(I))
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
	GET #1, 1 : T$ = R$
	CLOSE #1
	IF CVI(MID$(T$, 12, 2)) <> 512 OR ASC(MID$(T$, 22)) < &HF0 THEN GOTO 910
	' The 20-character boot message after the CR,LF (or 0,1) names D$'s
	' media, so a hard disk volume (media ID F8h) gets the hard disk
	' message (the diskette message starts with a CR, to make it 20
	' characters, too)
	M$ = CHR$(13) + "Diskette loading..."
	IF ASC(MID$(T$, 22)) = &HF8 THEN M$ = "Hard disk loading..."
	MID$(B2$, P + LEN(K$) + 2) = M$
	' Copy each system file (first clearing the attributes of any copy
	' that's already there, so it can be replaced), and set its attributes
	' (DOS function &H4301: 1 = read-only, 2 = hidden, 4 = system)
	FOR I = 1 TO 3
	READ N$, A
	F$ = D$ + PC$ + N$ : S$ = V$ + PC$ + N$ : Q$ = D$ + PC$
	IF EXISTS(F$) THEN DOS &H4301, 0, 0, F$
	COPY S$ Q$
	IF ERRORLEVEL THEN PRINT "Unable to copy "; N$ : END 1
	DOS &H4301, 0, A, F$
	NEXT
	DATA "BASDEV.COM", 7, "BASDOS.COM", 7, "COMMAND.COM", 1
	' Build the new boot sector: the boot code (and its signature, at the
	' start of record 3) with D$'s BPB, and write it back, along with the
	' rest of D$'s record 3 (the start of its first FAT)
	H = CVI(MID$(T$, 27, 2)) * CVI(MID$(T$, 25, 2))
	R = CVI(MID$(T$, 15, 2)) + ASC(MID$(T$, 17)) * CVI(MID$(T$, 23, 2))
	B = R + (CVI(MID$(T$, 18, 2)) * 32 + 511) \ 512
	P$ = MID$(T$, 4, 33) + CHR$(0) + MKI$(H) + MKI$(R) + MKI$(B)
	OPEN D$ AS #1 LEN = 255
	FIELD #1, 255 AS R$
	GET #1, 3 : B3$ = B3$ + MID$(R$, 3)
	LSET R$ = LEFT$(B1$, 3) + P$ + MID$(B1$, 44) : PUT #1, 1
	LSET R$ = B2$ : PUT #1, 2
	LSET R$ = B3$ : PUT #1, 3
	CLOSE #1
	PRINT "System transferred"
	END
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE
	IF ERR = 70 THEN PRINT "Write protect error" : END ERR ' BERR_ACCESS
	IF ERR = 71 THEN PRINT "Drive not ready" : END ERR ' BERR_NOTREADY
	IF ERR = 77 THEN PRINT "Invalid drive" : END ERR ' BERR_BADDRIVE
	PRINT "Unable to transfer the system (error"; ERR; ")" : END ERR
910	PRINT "Drive "; D$; " doesn't have a FAT volume" : END 1
990	END 80 ' BERR_USAGE
