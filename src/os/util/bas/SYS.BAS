	' SYS.BAS: transfers the system to a drive, making it bootable
	'
	'   SYS drive: [/B] [/D]
	'
	' Creates a BDSYS on drive D$ that sets PATH$ to D$'s BD folders,
	' unless D$ already has a BDSYS.  Then copies BDIO.SYS,
	' BDOS.SYS, BDOS32.SYS, BDBOOT32.SYS, and BD from the system drive
	' (V$, which COMMAND.COM was loaded from), replacing any copies on D$,
	' and gives D$'s boot sector V$'s boot code, keeping D$'s BPB.
	' BD\BIN\COMMAND.COM is normally the first file in the BD folder, so
	' it's copied next after those.  BDOS32.SYS (for an 80386) and
	' BDBOOT32.SYS (its FAT32 boot code) are copied only if V$ has them, to
	' a FAT32 volume or one over 720K.  Symbol files
	' (*.SYM, which a hard disk has for DEBUG) aren't copied.
	' /B updates only the boot sector.
	' The boot code follows the system files' FAT chains, so they can be
	' anywhere on D$.  If D$ already has the boot sector, the system files,
	' and a BDSYS, nothing is changed.  If D$'s root has a COMMAND.COM,
	' D$ probably boots another DOS, so SYS asks before changing anything.
	' The boot sector is written last, in case anything else fails.  Just
	' before that, /D saves D$'s old boot sector as PCBOOT.SYS (which must
	' not already exist), which BASIC-DOS boots instead when ESC is pressed
	' at a hard disk's boot message (see pc_boot in devinit.asm).  Options
	' start with the switch char (W$), "/" unless BDSYS changes it.
	'
	' /N removes the boot message and its wait (without /N, they're
	' restored).  It's intentionally undocumented, because it can cause
	' problems: without the wait, there's no time to press ESC, so there's
	' no way to dual-boot.
	'
	' /F, also undocumented, copies the files without writing the boot
	' sector.  It's for FORMAT /S, which has just written the same one.
	'
	' The BPB ends with the drive, sectors per cylinder, and first root
	' directory and data sectors, which the boot code relies on, so they're
	' recalculated from the rest of D$'s BPB (which another DOS may have
	' written).
	'
	' A FAT32 volume has a longer BPB, without those, and gets its boot
	' code from BDBOOT32.SYS: the first sector, and the third, which goes in
	' sector 3.  If V$ is FAT32, any other volume gets the second.
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	Y$ = CHR$(13) + CHR$(10) : Z$ = CHR$(0) + CHR$(1)
	D$ = "" : C$ = Y$ : I = 1 : A$ = UCASE$(ARG$(1))
	WHILE A$ <> ""
	IF A$ = W$ + "N" THEN C$ = Z$ : GOTO 10
	' BO is 1 once /B is given (or 2 for /F), and X is 1 once /D is, so
	' repeating one (or using both /B and /F) is an error
	IF A$ = W$ + "B" AND BO = 0 THEN BO = 1 : GOTO 10
	IF A$ = W$ + "F" AND BO = 0 THEN BO = 2 : GOTO 10
	IF A$ = W$ + "D" AND X = 0 THEN X = 1 : GOTO 10
	' Any other option, or a second drive (or anything else), is an error
	IF LEN(A$) <> 2 OR RIGHT$(A$, 1) <> ":" OR D$ <> "" THEN GOTO 990
	D$ = A$
10	I = I + 1 : A$ = UCASE$(ARG$(I))
	WEND
	IF D$ = "" THEN MS$ = "Missing drive" : GOTO 990
	' DOS function &H3704 returns the system drive (DH) and path char (DL)
	DOS &H3704 : A = DOS(3) : V$ = CHR$(A \ 256) + ":" : PC$ = CHR$(A AND 255)
	IF D$ = V$ THEN MS$ = "Cannot transfer the system to the system drive" : GOTO 970
	ON ERROR GOTO 900
	' Check D$'s BPB: 512-byte sectors and a FAT media ID.  If it has no
	' 16-bit FAT size, it's a FAT32 volume (F), and if it has no 16-bit
	' volume size, either, it's large; T4$ through T6$ are its sector 3
	OPEN D$ AS #1 LEN = 255
	FIELD #1, 255 AS R$
	GET #1, 1 : T$ = R$ : GET #1, 2 : T2$ = R$ : GET #1, 3 : T3$ = LEFT$(R$, 2)
	GET #1, 7 : T4$ = MID$(R$, 7) : GET #1, 8 : T5$ = R$
	GET #1, 9 : T6$ = LEFT$(R$, 8)
	CLOSE #1
	IF CVI(MID$(T$, 12, 2)) <> 512 OR ASC(MID$(T$, 22)) < &HF0 THEN GOTO 910
	F = (CVI(MID$(T$, 23, 2)) = 0) : N = CVI(MID$(T$, 20, 2)) AND &HFFFF
	' Read the boot code: the system drive's boot sector, unless one of the
	' drives is a FAT32 volume and the other isn't, or D$ needs sector 3
	A$ = V$ : GOSUB 800
	A$ = V$ + PC$ + "BDBOOT32.SYS"
	IF F OR CVI(MID$(B1$, 23, 2)) = 0 THEN GOSUB 800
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
	IF P = 0 THEN MS$ = "Drive " + V$ + " doesn't have BASIC-DOS " + K$ + " boot code" : GOTO 970
	MID$(B2$, P + LEN(K$), 2) = C$
	' The 20-character boot message after the CR,LF (or 0,1) names D$'s
	' media, so a hard disk volume (media ID F8h) gets the hard disk
	' message (the diskette message starts with a CR, to make it 20
	' characters, too)
	M$ = CHR$(13) + "Diskette loading..."
	IF ASC(MID$(T$, 22)) = &HF8 THEN M$ = "Hard disk loading..."
	MID$(B2$, P + LEN(K$) + 2) = M$
	' Build the new boot sector: the boot code with D$'s BPB.
	' Before DOS 3.3, the hidden sector count was only a word, followed by
	' the boot drive (80h), which can't be part of a valid 32-bit count
	IF F THEN B1$ = LEFT$(B1$, 3) + MID$(T$, 4, 87) + MID$(B1$, 91) : GOTO 50
	N$ = MID$(T$, 4, 33)
	IF ASC(MID$(N$, 28)) > 127 THEN MID$(N$, 28, 2) = MKI$(0)
	H = CVI(MID$(T$, 27, 2)) * CVI(MID$(T$, 25, 2))
	R = CVI(MID$(T$, 15, 2)) + ASC(MID$(T$, 17)) * CVI(MID$(T$, 23, 2))
	B = R + (CVI(MID$(T$, 18, 2)) * 32 + 511) \ 512
	B1$ = LEFT$(B1$, 3) + N$ + CHR$(0) + MKI$(H) + MKI$(R) + MKI$(B) + MID$(B1$, 44)
	' With /D, D$ can't already have a PCBOOT.SYS (Q$), which could be the
	' only copy of another DOS's boot sector, or our boot code (with our
	' name), which isn't worth saving
50	Q$ = D$ + PC$ + "PCBOOT.SYS"
	IF X = 0 THEN GOTO 100
	IF EXISTS(Q$) THEN MS$ = "Drive " + D$ + " already has dual-boot" : GOTO 970
	IF INSTR(T$, "BDIO    ") OR INSTR(T2$, "BASIC-DOS") THEN GOTO 920
	' If D$ already has this boot sector, compare the system files, too, up
	' to the first difference (a different boot sector always needs SYS,
	' and so does a missing BDSYS (J$))
100	G$ = PC$ + "BD" + PC$ + "BIN" : J$ = D$ + PC$ + "BDSYS"
	' X3 is 1 if D$ needs BDOS32.SYS and BDBOOT32.SYS, too (N is 0 if D$
	' is over 32Mb)
	X3 = 0 : IF F OR ((N = 0 OR N > 1440) AND EXISTS(V$ + PC$ + "BDOS32.SYS")) THEN X3 = 1
	IF BO = 2 THEN GOTO 300
	IF B1$ <> T$ OR B2$ <> T2$ OR B3$ <> T3$ THEN GOTO 200
	IF F <> 0 AND (B4$ <> T4$ OR B5$ <> T5$ OR B6$ <> T6$) THEN GOTO 200
	IF BO THEN GOTO 920
	IF NOT EXISTS(J$) THEN GOTO 200
	FOR I = 1 TO 5
	GOSUB 500
	IF X3 = 0 AND (I = 3 OR I = 4) THEN GOTO 110
	IF NOT EXISTS(F$) THEN GOTO 200
	OPEN S$ AS #1 LEN = 255 : FIELD #1, 255 AS R$
	OPEN F$ AS #2 LEN = 255 : FIELD #2, 255 AS R2$
	L = LOF(1) : IF L <> LOF(2) THEN GOTO 200
	FOR J = 1 TO (L + 254) \ 255
	GET #1, J : GET #2, J
	IF R$ <> R2$ THEN GOTO 200
	NEXT
	CLOSE
110	NEXT
	GOTO 920
	' If D$'s root has a COMMAND.COM, ask first, until Y or N is entered
200	CLOSE : RESTORE
	IF NOT EXISTS(D$ + PC$ + "COMMAND.COM") THEN GOTO 300
	PRINT "This command will modify start-up files on drive "; D$
210	INPUT "Are you sure (Y/N)"; A$ : A$ = UCASE$(A$)
	IF A$ = "N" THEN END
	IF A$ <> "Y" THEN GOTO 210
	' Create BDSYS first, so that D$ has one even if the files don't
	' all fit; its folders are on the drive that D$ will be when it boots,
	' which is A: for a diskette (a media ID other than F8h), and only a
	' SHELL line's session gets PATH$
300	IF BO = 1 THEN GOTO 380
	IF EXISTS(J$) THEN GOTO 310
	P$ = D$ : IF ASC(MID$(T$, 22)) <> &HF8 THEN P$ = "A:"
	P$ = P$ + "\BD\"
	OPEN J$ FOR OUTPUT AS #1
	PRINT #1, "PATH$="; CHR$(34); P$; "BIN;"; P$; "BAS;"; P$; "DEMOS;";
	PRINT #1, P$; "SAMPLES"; CHR$(34)
	PRINT #1, "SHELL=BD\BIN\COMMAND.COM"
	CLOSE #1
310	' Copy the system files (but skip COMMAND.COM, which is copied with
	' the rest of BD\BIN)
	FOR I = 1 TO 5 : GOSUB 500 : IF I < 3 + 2 * X3 THEN GOSUB 600
	NEXT
	' Create the BD folders in DATA order, even those that V$ doesn't have,
	' and list them in U$ in the order to copy them (the number after each
	' name), so that if D$ fills up, it has the most important ones
	DIM U$(63), E$(511)
	H$ = PC$ + "BD" : GOSUB 700
	FOR I = 1 TO 7
	READ N$, J
	H$ = PC$ + "BD" + PC$ + N$ : GOSUB 700
	U$(J) = H$
	NEXT
	' Copy the N folders in U$, ending with BD itself, and then any others
	' that are found in those (eg, DEMOS\WOLF3D); E$ has the K files in
	' folder I (as DIR$ returned them, all found first, since COPY ends a
	' DIR$ search)
	U$(8) = PC$ + "BD" : N = 8 : I = 1
320	H$ = U$(I) : GOSUB 700
	K = 0 : A$ = DIR$(V$ + H$ + PC$ + "*.*", &H16)
	WHILE A$ <> ""
	N$ = MID$(A$, 10)
	' Skip a symbol file
	IF UCASE$(RIGHT$(N$, 4)) = ".SYM" THEN GOTO 330
	IF (ASC(A$) AND &H10) = 0 THEN K = K + 1 : E$(K) = A$ : GOTO 330
	IF LEFT$(N$, 1) = "." THEN GOTO 330
	IF I = 8 AND INSTR(" BIN BAS SYS DLL FNT DEMOS SAMPLES ", " " + N$ + " ") THEN GOTO 330
	N = N + 1 : U$(N) = H$ + PC$ + N$
330	A$ = DIR$
	WEND
	IF K THEN PRINT "Copying "; V$; H$
	FOR J = 1 TO K
	A = ASC(E$(J)) : N$ = MID$(E$(J), 10) : GOSUB 600
	NEXT
	I = I + 1 : IF I <= N THEN GOTO 320
	' With /D, save D$'s boot sector (read first, since D$ can't be open
	' while the file is) as a read-only hidden system file
380	IF X = 0 THEN GOTO 400
	DIM X$(4)
	OPEN D$ AS #1 LEN = 128 : FIELD #1, 128 AS R$
	FOR I = 1 TO 4 : GET #1, I : X$(I) = R$ : NEXT
	CLOSE #1
	OPEN Q$ AS #1 LEN = 128 : FIELD #1, 128 AS R$
	FOR I = 1 TO 4 : LSET R$ = X$(I) : PUT #1, I : NEXT
	CLOSE #1
	DOS &H4301, 0, 7, Q$
	' Write the new boot sector (its signature is at the start of record 3,
	' followed by the start of D$'s first FAT), after the rest of a FAT32
	' volume's boot code (sector 3 is in records 7 through 9)
400	IF BO = 2 THEN GOTO 410
	OPEN D$ AS #1 LEN = 255
	FIELD #1, 255 AS R$
	IF F = 0 THEN GOTO 405
	GET #1, 7 : LSET R$ = LEFT$(R$, 6) + B4$ : PUT #1, 7
	LSET R$ = B5$ : PUT #1, 8
	GET #1, 9 : LSET R$ = B6$ + MID$(R$, 9) : PUT #1, 9
405	GET #1, 3 : B3$ = B3$ + MID$(R$, 3)
	LSET R$ = B1$ : PUT #1, 1
	LSET R$ = B2$ : PUT #1, 2
	LSET R$ = B3$ : PUT #1, 3
	CLOSE #1
410	PRINT "System transferred"
	END
	' Get system file I's name (N$), attributes (A), and folder (H$, which
	' is the root, except for COMMAND.COM)
500	READ N$, A : H$ = "" : IF I = 5 THEN H$ = G$
	' Get the paths of file N$ in folder H$ on D$ (F$) and V$ (S$)
510	F$ = D$ + H$ + PC$ + N$ : S$ = V$ + H$ + PC$ + N$
	RETURN
	DATA "BDIO.SYS", 7, "BDOS.SYS", 7, "BDOS32.SYS", 7
	DATA "BDBOOT32.SYS", 7, "COMMAND.COM", 1
	DATA "BIN", 1, "BAS", 2, "DLL", 4, "FNT", 5, "SYS", 3
	DATA "DEMOS", 6, "SAMPLES", 7
	' Copy file N$ in folder H$ (first clearing the attributes of any copy
	' that's already there, so it can be replaced), and set its attributes
	' (DOS function &H4301: 1 = read-only, 2 = hidden, 4 = system)
600	GOSUB 510
	IF EXISTS(F$) THEN DOS &H4301, 0, 0, F$
	COPY S$ F$
	IF ERRORLEVEL THEN MS$ = "Unable to copy " + S$ : GOTO 970
	IF A AND 7 THEN DOS &H4301, 0, A, F$
	RETURN
	' Create folder H$ on D$, if needed
700	A$ = D$ + H$ : IF NOT EXISTS(A$) THEN DOS &H3900, 0, 0, A$
	RETURN
	' Read the boot sector (B1$, B2$, and B3$, which are 255, 255, and 2
	' bytes) of a drive (A$), or from BDBOOT32.SYS (A$), the first sector
	' for a FAT32 volume (F), with the third (B4$, B5$, and B6$, divided
	' like sector 3 is, into 249, 255, and 8 bytes; zeros replace any that
	' the file omits), or the second for any other
800	IF LEN(A$) > 2 AND NOT EXISTS(A$) THEN MS$ = "Unable to find " + A$ : GOTO 970
	OPEN A$ AS #1 LEN = 255
	FIELD #1, 255 AS R$
	GET #1, 1 : B1$ = R$ : GET #1, 2 : B2$ = R$
	GET #1, 3 : B3$ = LEFT$(R$, 2)
	IF LEN(A$) = 2 THEN GOTO 820
	IF F THEN GOTO 810
	B1$ = MID$(R$, 3) : GET #1, 4 : B1$ = B1$ + LEFT$(R$, 2)
	B2$ = MID$(R$, 3) : GET #1, 5 : B2$ = B2$ + LEFT$(R$, 2)
	B3$ = MID$(R$, 3, 2) : GOTO 820
810	GET #1, 5 : B4$ = MID$(R$, 5, 249) : B5$ = MID$(R$, 254)
	GET #1, 6 : B5$ = B5$ + LEFT$(R$, 253) : B6$ = MID$(R$, 254)
	GET #1, 7 : B6$ = B6$ + LEFT$(R$, 6)
820	CLOSE #1
	RETURN
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE : X = ERR
	MS$ = "Unable to transfer the system (error" + STR$(X) + ")"
	IF X = 70 THEN MS$ = "Write protect error" ' BERR_ACCESS
	IF X = 71 THEN MS$ = "Drive not ready" ' BERR_NOTREADY
	IF X = 77 THEN MS$ = "Invalid drive" ' BERR_BADDRIVE
	GOTO 980
910	MS$ = "Drive " + D$ + " doesn't have a FAT volume" : GOTO 970
920	MS$ = "Drive " + D$ + " already contains BASIC-DOS"
970	X = 1
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	IF MS$ = "" THEN MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOTO 980
