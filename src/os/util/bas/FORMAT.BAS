	' FORMAT.BAS: formats a diskette or a hard disk volume for BASIC-DOS
	'
	'   FORMAT drive: [/S] [/V[:label]] [/F:size] [/1] [/8]
	'
	' /S copies the system files from the system drive (COMMAND.COM to a
	' new BD\BIN folder) and makes them read-only (BASDEV.COM and
	' BASDOS.COM hidden system files, too), and /V gives the volume a
	' label (asked for, unless given as /V:label).  A diskette's size is
	' 360, 720, or 1200 (K), with /F:size, or by default, the drive's own
	' (360K on a PC or XT, whose BIOS doesn't report it); with 360K, /1
	' formats one side, and /8 formats 8 sectors per track (for PC DOS
	' 1.x).  Options start with the switch char (W$), "/" unless CONFIG.BD
	' changes it.
	'
	' The drive's volume is opened for writing (an unformatted diskette or
	' a new hard disk has "unknown media", but can still be opened), and
	' the diskette driver formats and verifies each track (IOCTL &HF2),
	' after it's given the new diskette's BPB (IOCTL &HF1); then the boot
	' sector (copied from the system drive, with the new BPB), the FATs,
	' and the root directory are written to the volume as one stream of
	' bytes (see 50 for the cluster and root directory sizes).
	'
	' A hard disk's partition table is displayed first (IOCTL$ &HF3): if it
	' has FAT volumes, one of them is formatted (as above, without track
	' formatting), and if it has no partition table, FORMAT offers to
	' create one (IOCTL &HF4) with a single volume of the requested size.
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	D$ = "" : S = 0 : H = 2 : T = 9 : V = 0 : VC$ = "" : FS = 0
	I = 1 : A$ = UCASE$(ARG$(1))
	WHILE A$ <> ""
	O$ = "" : IF LEFT$(A$, 1) = W$ THEN O$ = MID$(A$, 2)
	IF O$ = "S" THEN S = 1 : GOTO 5
	IF O$ = "1" THEN H = 1 : GOTO 5
	IF O$ = "8" THEN T = 8 : GOTO 5
	IF O$ = "V" THEN V = 1 : GOTO 5
	IF LEFT$(O$, 2) = "V:" THEN V = 1 : VC$ = MID$(O$, 3) : GOTO 5
	IF LEFT$(O$, 2) = "F:" THEN FS = VAL(MID$(O$, 3)) : GOTO 5
	' Any other option, or a second drive (or anything else), is an error
	IF LEN(A$) <> 2 OR RIGHT$(A$, 1) <> ":" OR D$ <> "" THEN GOTO 990
	D$ = A$
5	I = I + 1 : A$ = UCASE$(ARG$(I))
	WEND
	IF D$ = "" THEN GOTO 990
	IF FS AND FS <> 360 AND FS <> 720 AND FS <> 1200 THEN GOTO 920
	IF FS > 360 AND (H = 1 OR T = 8) THEN PRINT W$; "1 and "; W$; "8 are only for 360K" : END 1
	' The system drive (V$, which COMMAND.COM was loaded from) and its path
	' char (PC$) come from DOS function &H3704 (in DH and DL)
	DOS &H3704 : A = DOS(3) : V$ = CHR$(A \ 256) + ":" : PC$ = CHR$(A AND 255)
	IF D$ = LEFT$(CURDIR$, 2) THEN PRINT "Cannot format the current drive" : END 1
	IF D$ = V$ THEN PRINT "Cannot format the system drive" : END 1
	Z = 0 : U = 0
	ON ERROR GOTO 900
	OPEN D$ FOR OUTPUT AS #1
	P$ = IOCTL$(1, &HF3)
	IF LEN(P$) > 1 THEN GOTO 100
	' A diskette drive's IOCTL &HF3 returns its type (DT), if the BIOS
	' knows it: 1 (360K), 2 (1.2M), 3 (720K), or 4 (1.44M, which formats
	' 720K)
	DT = 0 : IF P$ <> "" THEN DT = ASC(P$)
	IF FS = 0 AND DT = 2 THEN FS = 1200
	IF FS = 0 AND DT >= 3 THEN FS = 720
	IF FS = 0 THEN FS = 360
	IF DT AND ((FS = 1200 AND DT <> 2) OR (FS = 720 AND DT < 3)) THEN GOTO 910
	IF FS = 360 AND DT >= 3 THEN GOTO 910
	' Diskette geometry: CY cylinders, H heads, T sectors per track, and N
	' sectors; the media ID is FE (1 head, 8 sectors), FF (2, 8),
	' FC (1, 9), FD (2, 9), or F9 (720K or 1.2M)
	CY = 40
	IF FS = 720 THEN CY = 80
	IF FS = 1200 THEN CY = 80 : T = 15
	N = CY * H * T : HS = 0
	M = &HFC - 2 * (T = 8) - (H = 2) : IF CY = 80 THEN M = &HF9
10	PRINT "Insert new diskette for drive "; D$
	PRINT "and strike any key when ready"
	GOSUB 60
	GOSUB 50
	PRINT "Formatting...";
	Z = 1
	FOR C = 0 TO CY - 1 : FOR I = 0 TO H - 1 : IOCTL #1, &HF2, C, I : NEXT : NEXT
	Z = 0
	GOSUB 70
	GOSUB 80
	PRINT
	PRINT "Format another (Y/N)? ";
	GOSUB 60
	PRINT A$
	IF A$ <> "Y" THEN END
	CLOSE
	OPEN D$ FOR OUTPUT AS #1
	GOTO 10
	DATA "BASDEV.COM", 7, "BASDOS.COM", 7, "COMMAND.COM", 1
50	' Choose the cluster size (K sectors), root directory entries (E), and
	' FAT size (F sectors) for N sectors: PC DOS 2.x used 1-sector clusters
	' and 64 entries up to 256K, 2 and 112 up to 1Mb, 4 and 256 up to 4Mb,
	' 8 and 512 up to 16Mb, and 16 and 1024 above that; with 12-bit FAT
	' entries for an even number of clusters, from the sectors on the
	' volume (an overestimate, like PC DOS 2.x).  Larger hard disk volumes
	' (more than 32680 sectors) get 2K clusters and a 16-bit FAT, like PC
	' DOS 3.x.  The root directory (R sectors) follows the two FATs, so B
	' sectors are used by the system, and the FAT ID (Y bytes) begins each
	' FAT.
	K = 1 : E = 64 : Y = 3
	IF N > 512 THEN K = 2 : E = 112
	IF N > 2048 THEN K = 4 : E = 256
	IF N > 8192 THEN K = 8 : E = 512
	IF N > 32768 THEN K = 16 : E = 1024
	F = ((((N + K - 1) \ K + 1) AND -2) * 3 \ 2 + 511) \ 512
	IF N > 32680 THEN K = 4 : E = 512 : Y = 4 : F = ((N \ K + 2) * 2 + 511) \ 512
	' A 1.2M diskette gets PC DOS 3.x's layout: 1-sector clusters, 224 root
	' entries, and 7-sector FATs
	IF N = 2400 AND HS = 0 THEN K = 1 : E = 224 : F = 7
	R = E \ 16 : B = 1 + 2 * F + R
	' Copy the boot sector from the system drive, replacing its BPB; the
	' BPB ends with the drive, sectors per cylinder, and first root
	' directory and data sectors, which the boot code relies on; then give
	' the volume the BPB (so that it can be written, if its media was
	' unknown)
	OPEN V$ AS #2 LEN = 255
	FIELD #2, 255 AS R$
	GET #2, 1 : B1$ = R$
	GET #2, 2 : B2$ = R$
	GET #2, 3 : B3$ = LEFT$(R$, 2)
	CLOSE #2
	P$ = MID$(B1$, 4, 8) + MKI$(512) + CHR$(K) + MKI$(1) + CHR$(2) + MKI$(E)
	P$ = P$ + MKI$(N) + CHR$(M) + MKI$(F) + MKI$(T) + MKI$(H) + MKL$(HS) + MKL$(0)
	P$ = P$ + CHR$(0) + MKI$(H * T) + MKI$(1 + 2 * F) + MKI$(B)
	B1$ = LEFT$(B1$, 3) + P$ + MID$(B1$, 44)
	' The boot message (either of these 20-character strings, since the
	' diskette message starts with a CR) names the volume's media, so a
	' hard disk volume (media ID F8h) gets J$
	G$ = CHR$(13) + "Diskette loading..." : J$ = "Hard disk loading..."
	J = INSTR(B2$, G$) + INSTR(B2$, J$)
	IF M = &HF8 THEN G$ = J$
	IF J THEN B2$ = LEFT$(B2$, J - 1) + G$ + MID$(B2$, J + 20)
	IOCTL #1, &HF1, P$
	RETURN
60	' Wait for a key (in A$), discarding any keys already typed
	WHILE INKEY$ <> "" : WEND
	A$ = ""
	WHILE A$ = "" : A$ = UCASE$(INKEY$) : WEND
	RETURN
70	' Write the boot sector, the FATs (each begins with the media ID and
	' FFh bytes), and the empty root directory, then close the volume
	' (which rebuilds its BPB from the new boot sector)
	Z$ = STRING$(255, 0)
	PRINT #1, B1$; B2$; B3$;
	FOR I = 1 TO 2
	PRINT #1, CHR$(M); STRING$(Y - 1, 255); : L = F * 512 - Y : GOSUB 75
	NEXT
	L = R * 512 : GOSUB 75
	CLOSE #1
	PRINT "Format complete"
	RETURN
75	' Write L zero bytes to the volume
	WHILE L > 255 : PRINT #1, Z$; : L = L - 255 : WEND
	IF L > 0 THEN PRINT #1, LEFT$(Z$, L);
	RETURN
80	' Copy the system files (/S), setting their attributes (DOS function
	' &H4301: 1 = read-only, 2 = hidden, 4 = system) and adding their sizes
	' (rounded up to clusters) to U, and report the space on the volume
	ON ERROR GOTO 0
	SC = 0 : IF S = 0 THEN GOTO 85
	' COMMAND.COM goes in a new BD\BIN folder (H$); G$ is each file's
	' folder, and U starts with the folders' clusters
	H$ = D$ + PC$ + "BD" : DOS &H3900, 0, 0, H$
	H$ = H$ + PC$ + "BIN" : DOS &H3900, 0, 0, H$
	H$ = MID$(H$, 3) + PC$ : G$ = PC$ : U = 2 * K * 512
	RESTORE
	FOR I = 1 TO 3
	READ N$, A
	IF I = 3 THEN G$ = H$
	F$ = V$ + G$ + N$ : Q$ = D$ + G$ + N$
	COPY F$ Q$
	IF ERRORLEVEL THEN PRINT "Unable to copy "; F$ : GOTO 85
	DOS &H4301, 0, A, Q$ : SC = SC + 1
	OPEN F$ FOR INPUT AS #2
	L = LOF(2) + K * 512 - 1
	U = U + L - L MOD (K * 512)
	CLOSE #2
	NEXT
	PRINT "System transferred"
85	IF V THEN GOSUB 400
	PRINT
	L = ((N - B) \ K) * K * 512
	PRINT L; "bytes total disk space"
	IF S THEN PRINT U; "bytes used by system"
	PRINT L - U; "bytes available on disk"
	RETURN
100	' Hard disk: P$ holds the disk's cylinders, heads, and sectors per
	' track, its BIOS drive number, whether its MBR is valid, the drive
	' letter of each partition (0 if it isn't a volume), and the partition
	' table, so display the table, with the size of each partition in Mb
	CY = CVI(LEFT$(P$, 2)) : H = ASC(MID$(P$, 3)) : T = ASC(MID$(P$, 4))
	PRINT "Disk"; ASC(MID$(P$, 5)) - 127; "has"; CY; "cylinders,"; H; "heads,";
	PRINT " and"; T; "sectors per track ("; (CY * H * T) \ 2048; "Mb)"
	IF ASC(MID$(P$, 6)) = 0 THEN PRINT "and no partition table" : GOTO 200
	PRINT
	PRINT "Partition  Type    Start  Sectors   Size  Drive"
	NV = 0
	FOR I = 0 TO 3
	E$ = MID$(P$, 11 + I * 16, 16)
	Y = ASC(MID$(E$, 5))
	IF Y = 0 THEN GOTO 110
	T$ = RIGHT$("  " + HEX$(Y), 2) + "h  "
	IF Y = 1 THEN T$ = "FAT12" ELSE IF Y = 4 THEN T$ = "FAT16"
	L$ = MID$(P$, 7 + I, 1)
	IF L$ = CHR$(0) THEN L$ = "" ELSE NV = NV + 1 : L$ = L$ + ":"
	SS = CVL(MID$(E$, 9, 4)) : NS = CVL(MID$(E$, 13, 4))
	PRINT "    "; I + 1; "     "; T$; RIGHT$(SPACE$(8) + STR$(SS), 8);
	PRINT RIGHT$(SPACE$(9) + STR$(NS), 9);
	PRINT RIGHT$(SPACE$(4) + STR$((NS + 1024) \ 2048), 4); " Mb  "; L$
110	NEXT
	PRINT
	IF NV = 0 THEN PRINT "The disk has no FAT volumes to format" : END 1
	' Format one of the disk's volumes: D$'s if it's one, otherwise ask
	I = INSTR(MID$(P$, 7, 4), LEFT$(D$, 1))
	IF I > 0 OR NV = 1 THEN GOTO 120
	PRINT "Format which drive";
	FOR I = 0 TO 3
	IF MID$(P$, 7 + I, 1) <> CHR$(0) THEN PRINT " "; MID$(P$, 7 + I, 1); ":";
	NEXT
	PRINT "? ";
	GOSUB 60 : PRINT A$
	I = INSTR(MID$(P$, 7, 4), A$)
	IF I = 0 THEN PRINT "No such volume" : END 1
120	IF I = 0 THEN I = 1 : WHILE MID$(P$, 6 + I, 1) = CHR$(0) : I = I + 1 : WEND
	A$ = MID$(P$, 6 + I, 1) + ":"
	IF A$ <> D$ THEN CLOSE #1 : D$ = A$ : OPEN D$ FOR OUTPUT AS #1
	E$ = MID$(P$, 11 + (I - 1) * 16, 16)
	PRINT "WARNING: all data on drive "; D$; " will be lost!"
	PRINT "Proceed with format (Y/N)? ";
	GOSUB 60 : PRINT A$
	IF A$ <> "Y" THEN END
	GOTO 300
200	' Create a partition table with one volume: the volume starts at the
	' second track (the first holds the MBR) and ends at a cylinder
	' boundary, and like PC DOS, it can't have more than 65535 sectors
	' (32Mb)
	PRINT "Create a partition table (Y/N)? ";
	GOSUB 60 : PRINT A$
	IF A$ <> "Y" THEN END
	CS = H * T : MC = (65535 + T) \ CS
	IF MC > CY THEN MC = CY
	MM = (MC * CS - T) \ 2048
	PRINT "Size of the volume in Mb (1-"; MID$(STR$(MM), 2); ", ENTER for all)";
	INPUT L$
	C = MC
	IF L$ <> "" THEN L = VAL(L$) : C = (L * 2048 + T) \ CS
	IF C < 1 OR C > MC THEN PRINT "Invalid size" : END 1
	HS = T : N = C * CS - T
	' The entry has the status (80h = active), the CHS address of the first
	' and last sectors (head, sector in bits 0-5 and cylinder bits 8-9 in
	' bits 6-7, and cylinder bits 0-7), the type (01h = FAT12, 04h =
	' FAT16), and the starting LBA and sector count
	Y = 1 : IF N > 32680 THEN Y = 4
	E$ = CHR$(&H80) + CHR$(1) + CHR$(1) + CHR$(0) + CHR$(Y)
	E$ = E$ + CHR$(H - 1) + CHR$(T + ((C - 1) \ 256) * 64) + CHR$((C - 1) AND 255)
	E$ = E$ + MKL$(HS) + MKL$(N)
	IOCTL #1, &HF4, E$ + STRING$(48, 0)
	PRINT "Partition table created"
300	' Format the hard disk volume described by the entry in E$ (HS = its
	' first sector, N = its size), which needs no track formatting
	HS = CVL(MID$(E$, 9, 4)) : N = CVL(MID$(E$, 13, 4)) : M = &HF8
	PRINT "Formatting...";
	GOSUB 50
	GOSUB 70
	GOSUB 80
	END
400	' Give the volume a label (VC$, from /V:label, or one that's typed),
	' with a root directory entry that has attribute 8, after the SC system
	' files
	VL$ = VC$
401	IF VL$ <> "" THEN GOTO 405
	LINE INPUT "Volume label (11 characters, ENTER for none)? "; VL$
405	VL$ = UCASE$(VL$) : IF VL$ = "" THEN RETURN
	IF LEN(VL$) > 11 THEN PRINT "Too many characters in volume label" : GOTO 410
	FOR I = 1 TO LEN(VL$)
	IF INSTR("*?/\|.,;:+=[]<>" + CHR$(34), MID$(VL$, I, 1)) THEN GOTO 408
	NEXT
	GOTO 409
408	PRINT "Invalid characters in volume label" : GOTO 410
409	T$ = TIME$ : Y$ = DATE$
	TM = VAL(T$) * 2048 + VAL(MID$(T$, 4)) * 32 + VAL(MID$(T$, 7)) \ 2
	DM = (VAL(MID$(Y$, 7)) - 1980) * 512 + VAL(Y$) * 32 + VAL(MID$(Y$, 4))
	OPEN D$ AS #2 LEN = 32
	FIELD #2, 32 AS Q$
	Q2$ = MKI$(TM) + MKI$(DM) + MKI$(0) + MKL$(0)
	LSET Q$ = LEFT$(VL$ + SPACE$(11), 11) + CHR$(8) + STRING$(10, 0) + Q2$
	PUT #2, (1 + 2 * F) * 16 + 1 + SC
	CLOSE #2
	RETURN
410	VL$ = "" : GOTO 401
900	' Report a runtime error (eg, a write-protected diskette), whose number
	' (ERR) is the exit code
	CLOSE
	PRINT
	IF ERR = 55 THEN PRINT "Cannot format drive "; D$; " (files are open)" : END ERR ' BERR_FILEOPEN
	IF ERR = 70 THEN PRINT "Write protect error" : END ERR ' BERR_ACCESS
	IF ERR = 71 THEN PRINT "Drive not ready" : END ERR ' BERR_NOTREADY
	IF ERR = 72 AND Z THEN PRINT "Track"; C; "bad - disk unusable" : END ERR ' BERR_MEDIA
	IF ERR = 77 THEN PRINT "Invalid drive" : END ERR ' BERR_BADDRIVE
	PRINT "Format failed (error"; ERR; ")" : END ERR
910	PRINT "Drive "; D$; " can't format" + STR$(FS) + "K diskettes" : END 1
920	PRINT "Invalid size (use "; W$; "F:360, "; W$; "F:720, or "; W$; "F:1200)" : END 1
990	END 80 ' BERR_USAGE
