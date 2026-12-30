	' FORMAT.BAS: formats a diskette or a hard disk volume for BASIC-DOS
	'
	'   FORMAT drive: [/S] [/V[:label]] [/F:size] [/1] [/8] [/A:size] [/R:entries]
	'     [/FAT16]
	'   FORMAT file [size] [/V[:label]] [/A:size] [/R:entries]
	'
	' /S runs SYS to transfer the system to the new volume (see SYS.BAS),
	' and /V gives the volume a label (asked for, unless given as
	' /V:label).  A diskette's size is 360, 720, 1200, or 1440 (K), with
	' /F:size, or by default, the drive's own (360K on a PC or XT, whose
	' BIOS doesn't report it); with 360K, /1 formats one side, and /8
	' formats 8 sectors per track (for PC DOS 1.x).  /A and /R replace the
	' cluster size (in bytes) and root directory entries of a hard disk
	' volume's layout (see 50).  Options start with the switch char (W$),
	' "/" unless BDSYS changes it.
	'
	' A file (anything but a drive) is a disk image of size K (see 500),
	' which VDISK.SYS and MOUNT can use.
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
	' create one (IOCTL &HF4) with a volume of the requested size, and any
	' space that's left can become more partitions, to format later.
	'
	' A new volume over 32Mb is a FAT32 volume (F3), or with /FAT16 (FA),
	' or without BDOS32.SYS (K3), which FAT32 requires, a FAT16 volume;
	' an existing partition keeps its type.
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	D$ = "" : S = 0 : H = 2 : T = 9 : V = 0 : VC$ = "" : FS = 0
	AK = -1 : RE = -1 : IZ = 0 : FA = 0
	I = 1 : A$ = UCASE$(ARG$(1))
	WHILE A$ <> ""
	O$ = "" : IF LEFT$(A$, 1) = W$ THEN O$ = MID$(A$, 2)
	IF O$ = "S" THEN S = 1 : GOTO 5
	IF O$ = "1" THEN H = 1 : GOTO 5
	IF O$ = "8" THEN T = 8 : GOTO 5
	IF O$ = "V" THEN V = 1 : GOTO 5
	IF O$ = "FAT16" THEN FA = 1 : GOTO 5
	IF LEFT$(O$, 2) = "V:" THEN V = 1 : VC$ = MID$(O$, 3) : GOTO 5
	IF LEFT$(O$, 2) = "F:" THEN FS = VAL(MID$(O$, 3)) : GOTO 5
	IF LEFT$(O$, 2) = "A:" THEN AK = VAL(MID$(O$, 3)) : GOTO 5
	IF LEFT$(O$, 2) = "R:" THEN RE = VAL(MID$(O$, 3)) : GOTO 5
	' Any other option is an error, and so is a third operand, or a second
	' one after a drive: the first is a drive or a file, and a file's size
	' (a number, in K) can follow it
	IF O$ <> "" THEN GOTO 990
	IF D$ = "" THEN D$ = A$ : GOTO 5
	IF IZ OR LEN(D$) = 2 AND RIGHT$(D$, 1) = ":" THEN GOTO 990
	IZ = VAL(A$) : IF IZ < 1 OR STR$(IZ) <> " " + A$ THEN GOTO 990
5	I = I + 1 : A$ = UCASE$(ARG$(I))
	WEND
	IF D$ = "" THEN MS$ = "Missing drive or file" : GOTO 990
	IM = (LEN(D$) <> 2 OR RIGHT$(D$, 1) <> ":")
	' /S, /F, /1, /8, and /FAT16 are only for drives
	IF IM AND (S OR FS OR FA OR H = 1 OR T = 8) THEN MS$ = "Invalid switch for a file" : GOTO 990
	' /A:size must be a power of two from 512 to 32768 (bytes), which
	' becomes AK sectors per cluster, and /R:entries must fill whole sectors
	' (a multiple of 16), up to 1024
	IF AK < 0 THEN AK = 0 : GOTO 8
	A = AK \ 512 : IF A * 512 <> AK OR A < 1 OR A > 64 OR (A AND (A - 1)) THEN MS$ = "Invalid cluster size" : GOTO 990
	AK = A
8	IF RE >= 0 AND (RE < 16 OR RE > 1024 OR (RE AND 15) <> 0) THEN MS$ = "Invalid number of entries" : GOTO 990
	IF FS AND FS <> 360 AND FS <> 720 AND FS <> 1200 AND FS <> 1440 THEN GOTO 920
	IF FS > 360 AND (H = 1 OR T = 8) THEN MS$ = W$ + "1 and " + W$ + "8 are only for 360K" : GOTO 970
	' The system drive (V$, which COMMAND.COM was loaded from) and its path
	' char (PC$) come from DOS function &H3704 (in DH and DL)
	DOS &H3704 : A = DOS(3) : V$ = CHR$(A \ 256) + ":" : PC$ = CHR$(A AND 255)
	IF D$ = LEFT$(CURDIR$, 2) THEN MS$ = "Cannot format the current drive" : GOTO 970
	IF D$ = V$ THEN MS$ = "Cannot format the system drive" : GOTO 970
	Z = 0 : F3 = 0 : RS = 1
	DEF SEG = 0 : K3 = (PEEK(&H51C) = 3) : DEF SEG
	ON ERROR GOTO 900
	IF IM THEN GOTO 500
	OPEN D$ FOR OUTPUT AS #1
	P$ = IOCTL$(1, &HF3)
	IF LEN(P$) > 1 THEN GOTO 100
	' A diskette's layout is fixed (PC DOS 2.x knew one only by its media
	' ID), so /A, /R, and /FAT16 are only for hard disk volumes
	IF AK > 0 OR RE > 0 OR FA THEN MS$ = "Invalid switch for a diskette" : GOTO 990
	' A diskette drive's IOCTL &HF3 returns its type (DT), if the BIOS
	' knows it: 1 (360K), 2 (1.2M), 3 (720K), or 4 (1.44M, which also
	' formats 720K)
	DT = 0 : IF P$ <> "" THEN DT = ASC(P$)
	' A VDISK.SYS drive's type has its top bit set (&H81 for a RAM disk or
	' &H82 for a disk image), and FORMAT can't format one
	IF DT > 127 THEN ERROR 5
	IF FS = 0 AND DT = 2 THEN FS = 1200
	IF FS = 0 AND DT = 3 THEN FS = 720
	IF FS = 0 AND DT >= 4 THEN FS = 1440
	IF FS = 0 THEN FS = 360
	IF DT AND ((FS = 1200 AND DT <> 2) OR (FS = 720 AND DT < 3)) THEN GOTO 910
	IF DT AND FS = 1440 AND DT < 4 THEN GOTO 910
	IF FS = 360 AND DT >= 3 THEN GOTO 910
	GOSUB 40
10	PRINT "Insert new diskette for drive "; D$
	PRINT "and strike any key when ready"
	GOSUB 60
	GOSUB 50
	GOSUB 53
	PRINT "Formatting...";
	Z = 1
	FOR C = 0 TO CY - 1 : FOR I = 0 TO H - 1 : IOCTL #1, &HF2, C, I : NEXT : NEXT
	Z = 0
	GOSUB 70
	GOSUB 80
	PRINT
	PR$ = "Format another" : GOSUB 65
	IF A$ = "N" THEN END X
	CLOSE
	OPEN D$ FOR OUTPUT AS #1
	GOTO 10
40	' Diskette geometry (for FS K, with H heads and T sectors per track for
	' 360K): CY cylinders, H heads, T sectors per track, and N sectors; the
	' media ID is FE (1 head, 8 sectors), FF (2, 8), FC (1, 9), FD (2, 9),
	' F9 (720K or 1.2M), or F0 (1.44M)
	CY = 40
	IF FS >= 720 THEN CY = 80
	IF FS = 1200 THEN T = 15
	IF FS = 1440 THEN T = 18
	N = CY * H * T : HS = 0
	M = &HFC - 2 * (T = 8) - (H = 2) : IF CY = 80 THEN M = &HF9
	IF T = 18 THEN M = &HF0
	RETURN
50	' Choose the cluster size (K sectors), root directory entries (E), and
	' FAT size (F sectors) for N sectors: PC DOS 2.x used 1-sector clusters
	' and 64 entries up to 256K, 2 and 112 up to 1Mb, 4 and 256 up to 4Mb,
	' and 8 and 512 up to 32680 sectors (about 16Mb); with 12-bit FAT
	' entries for an even number of clusters, from the sectors on the
	' volume (an overestimate, like PC DOS 2.x).  Larger hard disk volumes
	' get 2K clusters and a 16-bit FAT, like PC DOS 3.x (or larger ones, if
	' needed).  The root directory (R sectors) follows the RS reserved
	' sectors and the two FATs, so B sectors are used by the system, and the
	' FAT ID (Y bytes) begins each FAT.  FAT32 has 32 reserved sectors and
	' 1-sector clusters (8 over 260Mb).
	K = 1 : E = 64 : Y = 3
	IF N > 512 THEN K = 2 : E = 112
	IF N > 2048 THEN K = 4 : E = 256
	IF N > 8192 THEN K = 8 : E = 512
	IF N <= 32680 THEN GOTO 51
	K = 4 : E = 512 : Y = 4 : WHILE N \ K > 65524 : K = K * 2 : WEND
	IF F3 = 0 THEN GOTO 51
	K = 1 : E = 0 : RS = 32 : IF N > 532480 THEN K = 8
51	' /A and /R replace the cluster size and root entries (a FAT32 root
	' directory has no fixed size), before the FAT is sized
	IF AK THEN K = AK
	IF RE > 0 AND F3 THEN MS$ = "Invalid switch for FAT32: " + W$ + "R" : GOTO 990
	IF RE > 0 THEN E = RE
	F = ((((N + K - 1) \ K + 1) AND -2) * 3 \ 2 + 511) \ 512
	IF Y = 4 THEN F = ((N \ K + 2) * 2 + 511) \ 512
	IF F3 THEN F = ((N \ K + 2) * 4 + 511) \ 512
	' A 1.2M or 1.44M diskette gets PC DOS 3.x's layout: 1-sector clusters,
	' 224 root entries, and 7-sector (or for 1.44M, 9-sector) FATs
	IF N = 2400 AND HS = 0 THEN K = 1 : E = 224 : F = 7
	IF N = 2880 AND HS = 0 THEN K = 1 : E = 224 : F = 9
	R = E \ 16 : B = RS + 2 * F + R : CN = (N - B) \ K
	IF K > 64 OR CN < 1 OR (F3 <> 0 AND CN < 65525) THEN GOTO 930
	' The clusters must suit the FAT, which PC DOS 3.x chooses by the
	' number of sectors: a FAT12 volume (up to 32680 sectors) must have
	' fewer than 4085 clusters, and a FAT16 volume 4085 to 65524 (only /A
	' can make them unsuitable)
	IF Y = 3 AND CN > 4084 OR F3 = 0 AND Y = 4 AND (CN < 4085 OR CN > 65524) THEN GOTO 940
	RETURN
53	'
	' Copy the boot sector from the system drive, replacing its BPB; the
	' BPB ends with the drive, sectors per cylinder, and first root
	' directory and data sectors, which the boot code relies on; then give
	' the volume (but not an image file) the BPB (so that it can be
	' written, if its media was unknown).  If either volume is FAT32, the
	' boot code is in BDBOOT32.SYS (see SYS.BAS)
	A$ = V$ : GOSUB 95
	A$ = V$ + PC$ + "BDBOOT32.SYS"
	IF F3 OR CVI(MID$(B1$, 23, 2)) = 0 THEN GOSUB 95
	N1 = N : N2 = 0 : F1 = F : IF N > 65535 THEN N1 = 0 : N2 = N
	IF F3 THEN F1 = 0
	P$ = MID$(B1$, 4, 8) + MKI$(512) + CHR$(K) + MKI$(RS) + CHR$(2) + MKI$(E)
	P$ = P$ + MKI$(N1) + CHR$(M) + MKI$(F1) + MKI$(T) + MKI$(H) + MKL$(HS) + MKL$(N2)
	IF F3 THEN GOTO 54
	P$ = P$ + CHR$(0) + MKI$(H * T) + MKI$(1 + 2 * F) + MKI$(B)
	GOTO 56
	' FAT32's BPB adds the FAT size, the root cluster (2), the FSINFO (1)
	' and backup (6) sectors, the drive, serial number, label, and type
54	GOSUB 420
	P$ = P$ + MKL$(F) + MKL$(0) + MKL$(2) + MKI$(1) + MKI$(6) + STRING$(12, 0)
	P$ = P$ + MKI$(&H80) + CHR$(&H29) + MKI$(TM) + MKI$(DM)
	P$ = P$ + "NO NAME    FAT32   "
56	B1$ = LEFT$(B1$, 3) + P$ + MID$(B1$, 4 + LEN(P$))
	' The boot message (either of these 20-character strings, since the
	' diskette message starts with a CR) names the volume's media, so a
	' hard disk volume (media ID F8h) gets J$
	G$ = CHR$(13) + "Diskette loading..." : J$ = "Hard disk loading..."
	J = INSTR(B2$, G$) + INSTR(B2$, J$)
	IF M = &HF8 THEN G$ = J$
	IF J THEN B2$ = LEFT$(B2$, J - 1) + G$ + MID$(B2$, J + 20)
	IF IM = 0 THEN IOCTL #1, &HF1, P$
	RETURN
60	' Wait for a key (in A$), discarding any keys already typed
	WHILE INKEY$ <> "" : WEND
	A$ = ""
	WHILE A$ = "" : A$ = UCASE$(INKEY$) : WEND
	RETURN
65	' Ask PR$, until Y or N is entered (in A$)
	PRINT PR$; " (Y/N)";
	INPUT A$ : A$ = UCASE$(A$)
	IF A$ <> "Y" AND A$ <> "N" THEN GOTO 65
	RETURN
70	' Write the boot sector, the FATs (each begins with the media ID and
	' FFh bytes), and the empty root directory, then close the volume
	' (which rebuilds its BPB from the new boot sector)
	Z$ = STRING$(255, 0)
	PRINT #1, B1$; B2$; B3$;
	Y$ = CHR$(M) + STRING$(Y - 1, 255) : L = R * 512
	IF F3 = 0 THEN GOTO 72
	' FAT32: FSINFO, boot code (sector 3), copies of sectors 0 and 1 (6
	' and 7), and an entry in each FAT for the root's cluster
	GOSUB 78 : L = 512 : GOSUB 75
	PRINT #1, B4$; B5$; B6$; : L = 1024 : GOSUB 75
	PRINT #1, B1$; B2$; B3$; : GOSUB 78 : L = (RS - 8) * 512 : GOSUB 75
	Y$ = MKL$(&HFFFFFF8) + MKL$(&HFFFFFFF) + MKL$(&HFFFFFFF) : L = K * 512
72	RL = L
	FOR I = 1 TO 2
	PRINT #1, Y$; : L = F * 512 - LEN(Y$) : GOSUB 75
	NEXT
	' PC DOS 1.x needs every unused entry in the root directory of an
	' 8-sector diskette (media ID FE or FF) to start with E5h, not 00h
	L = RL : IF M < &HFE THEN GOTO 73
	FOR I = 1 TO E : PRINT #1, CHR$(229); LEFT$(Z$, 31); : NEXT : L = 0
73	GOSUB 75
	CLOSE #1
	' An image file needs all N sectors (see make_image in VDISK.SYS), so
	' write its last 128 bytes, which allocates the rest
	IF IM THEN OPEN D$ AS #1 LEN = 128 : FIELD #1, 128 AS Q$ : LSET Q$ = Z$ : PUT #1, N * 4 : CLOSE #1
	PRINT "Format complete"
	RETURN
75	' Write L zero bytes to the volume
	WHILE L > 255 : PRINT #1, Z$; : L = L - 255 : WEND
	IF L > 0 THEN PRINT #1, LEFT$(Z$, L);
	RETURN
78	' Write FSINFO (its free clusters, and the next one to use)
	PRINT #1, "RRaA"; : L = 480 : GOSUB 75
	PRINT #1, "rrAa"; MKL$(CN - 1); MKL$(3); STRING$(14, 0); CHR$(85); CHR$(170);
	RETURN
80	' Label the volume (/V), run SYS to transfer the system (/S), whose
	' exit code (X) is ours, too, and report the space on the volume (DOS
	' function &H3600 returns the available clusters in BX, or for FAT32,
	' FSINFO); SYS's /F switch copies only the files, since the boot
	' sector is already there
	ON ERROR GOTO 0
	IF V THEN GOSUB 400
	X = 0 : U = 0 : IF F3 THEN CN = CN - 1
	IF S = 0 THEN GOTO 85
	O$ = W$ + "F"
	' PATH$ may not have our folder, where SYS is, too, if we were run by
	' path (eg, B:\BD\BAS\FORMAT), so add it (all but our name) until then
	PA$ = PATH$ : A$ = ";" + ARG$(0) : I = LEN(A$)
	WHILE INSTR(";:/\", MID$(A$, I, 1)) = 0 : I = I - 1 : WEND
	PATH$ = PA$ + LEFT$(A$, I)
	SYS D$ O$
	X = ERRORLEVEL
	PATH$ = PA$
	DOS &H3600, 0, 0, ASC(D$) - 64 : U = CN - (DOS(1) AND 65535)
	IF F3 = 0 THEN GOTO 85
	' The free count is at offset 1E8h of sector 1
	OPEN D$ AS #2 LEN = 8 : FIELD #2, 4 AS Q$
	GET #2, 126 : U = CN - CVL(Q$)
	CLOSE #2
85	' Report the layout (see 50)
	Y$ = "12" : IF Y = 4 THEN Y$ = "16"
	IF F3 THEN Y$ = "32"
	PRINTF USING "%13,d %d-byte FAT%s clusters"; CN, K * 512, Y$
	C = CN : T$ = "total disk space" : GOSUB 88
	IF S THEN C = U : T$ = "used by system" : GOSUB 88
	C = CN - U : T$ = "available on disk"
88	' Print the size of C clusters, followed by T$.  A volume can be larger
	' than 2Gb, so the thousands (TH) are separate from the rest (RM)
	RM = (C MOD 1000) * K * 512 : TH = (C \ 1000) * K * 512 + RM \ 1000
	IF TH THEN PRINTF USING "%9,d,%03d bytes %s"; TH, RM MOD 1000, T$ ELSE PRINTF USING "%13d bytes %s"; RM, T$
	RETURN
90	' Warn that the data X$ (on a drive or in a file) will be lost, and
	' end unless Y is typed
	PRINT "WARNING: all data "; X$; " will be lost!"
	PR$ = "Proceed with format" : GOSUB 65
	IF A$ = "N" THEN END
	RETURN
95	' Read boot code from a drive or file (A$; see 800 in SYS.BAS)
	IF LEN(A$) > 2 AND NOT EXISTS(A$) THEN PRINT : MS$ = "Unable to find " + A$ : GOTO 970
	OPEN A$ AS #2 LEN = 255
	FIELD #2, 255 AS R$
	GET #2, 1 : B1$ = R$ : GET #2, 2 : B2$ = R$
	GET #2, 3 : B3$ = LEFT$(R$, 2)
	IF LEN(A$) = 2 THEN GOTO 97
	IF F3 THEN GOTO 96
	B1$ = MID$(R$, 3) : GET #2, 4 : B1$ = B1$ + LEFT$(R$, 2)
	B2$ = MID$(R$, 3) : GET #2, 5 : B2$ = B2$ + LEFT$(R$, 2)
	B3$ = MID$(R$, 3, 2) : GOTO 97
96	GET #2, 5 : B4$ = MID$(R$, 5) : GET #2, 6 : B5$ = R$
	GET #2, 7 : B6$ = LEFT$(R$, 6)
97	CLOSE #2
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
	PRINT "Partition  Type   Start     Sectors   Size     Drive"
	NV = 0
	FOR I = 0 TO 3
	E$ = MID$(P$, 11 + I * 16, 16)
	Y = ASC(MID$(E$, 5))
	IF Y = 0 THEN GOTO 110
	T$ = HEX$(Y) + "h"
	IF Y = 1 THEN T$ = "FAT12" ELSE IF Y = 4 OR Y = 6 OR Y = 14 THEN T$ = "FAT16"
	IF Y = 11 OR Y = 12 THEN T$ = "FAT32"
	L$ = MID$(P$, 7 + I, 1)
	IF L$ = CHR$(0) THEN L$ = "" ELSE NV = NV + 1 : L$ = L$ + ":"
	SS = CVL(MID$(E$, 9, 4)) : NS = CVL(MID$(E$, 13, 4))
	PRINTF USING "%-11d%-7s%-10d%-10d%-9s%s"; I + 1, T$, SS, NS, MID$(STR$((NS + 1024) \ 2048), 2) + " Mb", L$
110	NEXT
	PRINT
	IF NV = 0 THEN MS$ = "The disk has no FAT volumes to format" : GOTO 970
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
	IF I = 0 THEN MS$ = "No such volume" : GOTO 970
120	IF I = 0 THEN I = 1 : WHILE MID$(P$, 6 + I, 1) = CHR$(0) : I = I + 1 : WEND
	A$ = MID$(P$, 6 + I, 1) + ":"
	IF A$ <> D$ THEN CLOSE #1 : D$ = A$ : OPEN D$ FOR OUTPUT AS #1
	E$ = MID$(P$, 11 + (I - 1) * 16, 16)
	Y = ASC(MID$(E$, 5)) : F3 = (Y = 11 OR Y = 12)
	IF F3 AND K3 = 0 THEN MS$ = "Drive " + D$ + " requires BDOS32.SYS" : GOTO 970
	IF F3 AND FA THEN MS$ = "Drive " + D$ + " is a FAT32 partition" : GOTO 970
	GOSUB 310
	X$ = "on drive " + D$ : GOSUB 90
	GOTO 300
200	' Create a partition table with one volume: the volume starts at the
	' second track (the first holds the MBR) and ends at a cylinder
	' boundary, and it can't have more than LM sectors: there's no limit
	' for FAT32, but it's 65524 of the largest clusters (2Gb) for FAT16
	PR$ = "Create a partition table" : GOSUB 65
	IF A$ = "N" THEN END
	IF K3 = 0 THEN FA = 1
	CS = H * T : LM = CY * CS : IF FA THEN LM = 65524 * 64
	MC = (LM + T) \ CS : IF MC > CY THEN MC = CY
	MM = (MC * CS - T) \ 2048
	PRINT "Size of the volume in Mb (1-"; MID$(STR$(MM), 2); ", ENTER for largest)";
	INPUT L$
	C = MC
	IF L$ <> "" THEN L = VAL(L$) : C = (L * 2048 + T) \ CS
	IF C < 1 OR C > MC THEN GOTO 930
	E$ = "" : CF = 0 : GOSUB 320 : F3 = (Y = 11)
	' The rest of the disk (if it's at least 1Mb) can become up to three
	' more partitions, which have no drive letters until the system
	' restarts, and then have "unknown media" until they're formatted
	NX = 0
	WHILE LEN(E$) < 64 AND (CY - CF) * CS >= 2048
	C = CY - CF : GOSUB 320 : NX = NX + N
	WEND
	IF NX = 0 THEN GOTO 210
	PR$ = "Add partitions for another" + STR$(NX \ 2048) + " Mb" : GOSUB 65
	IF A$ = "N" THEN E$ = LEFT$(E$, 16)
210	GOSUB 310
	IOCTL #1, &HF4, E$ + STRING$(64 - LEN(E$), 0)
	PRINT "Partition table created"
300	' Format the hard disk volume, which needs no track formatting
	PRINT "Formatting...";
	GOSUB 53
	GOSUB 70
	GOSUB 80
	' Any partitions that were added aren't drives until the system restarts
	IF LEN(E$) > 16 THEN PRINT : PRINT "Restart the system (EXIT "; W$; "R) to format additional drive(s)"
	END X
310	' Choose the layout (see 50) of the hard disk volume described by the
	' entry in E$ (HS = its first sector, N = its size), before anything is
	' written to the disk
	HS = CVL(MID$(E$, 9, 4)) : N = CVL(MID$(E$, 13, 4)) : M = &HF8
	GOTO 50
320	' Add an entry to the partition table (E$) for a volume of C cylinders,
	' starting with cylinder CF (or after the first track of cylinder 0), or
	' as many as LM allows (see 200); one that's barely over 32Mb is too
	' small for FAT32, so it's limited to 32Mb
	HS = CF * CS : IF CF = 0 THEN HS = T
	N = (CF + C) * CS - HS
	A = LM : IF FA = 0 AND N < 66600 THEN A = 65535
	IF N > A THEN C = (A + HS - CF * CS) \ CS : GOTO 320
	' The entry has the status (80h = active, for the first volume), the CHS
	' address of the first and last sectors (head, sector in bits 0-5 and
	' cylinder bits 8-9 in bits 6-7, and cylinder bits 0-7), the type (01h =
	' FAT12, 04h = FAT16, 06h = FAT16 over 32Mb, 0Bh = FAT32), and the
	' starting LBA and sector count
	Y = 1 : IF N > 32680 THEN Y = 4
	IF N > 65535 THEN Y = 11 : IF FA THEN Y = 6
	A = (CF = 0)
	E$ = E$ + CHR$(A AND 128) + CHR$(A AND 1) + CHR$(1 + (CF \ 256) * 64) + CHR$(CF AND 255)
	CF = CF + C : A = CF - 1
	E$ = E$ + CHR$(Y) + CHR$(H - 1) + CHR$(T + (A \ 256) * 64) + CHR$(A AND 255)
	E$ = E$ + MKL$(HS) + MKL$(N)
	RETURN
400	' Give the volume a label (VC$, from /V:label, or one that's typed),
	' with a root directory entry that has attribute 8 (the first entry)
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
409	GOSUB 420
	OPEN D$ AS #2 LEN = 32
	FIELD #2, 32 AS Q$
	Q2$ = MKI$(TM) + MKI$(DM) + MKI$(0) + MKL$(0)
	LSET Q$ = LEFT$(VL$ + SPACE$(11), 11) + CHR$(8) + STRING$(10, 0) + Q2$
	PUT #2, (RS + 2 * F) * 16 + 1
	CLOSE #2
	RETURN
410	VL$ = "" : GOTO 401
420	' Get the time (TM) and date (DM), as a directory entry has them
	T$ = TIME$ : Y$ = DATE$
	TM = VAL(T$) * 2048 + VAL(MID$(T$, 4)) * 32 + VAL(MID$(T$, 7)) \ 2
	DM = (VAL(MID$(Y$, 7)) - 1980) * 512 + VAL(Y$) * 32 + VAL(MID$(Y$, 4))
	RETURN
500	' Format a disk image file (D$), which keeps its size, unless a size
	' (IZ, in K) is given, which a new file needs; an existing file's data
	' is lost, so there's a warning.  The size of a diskette (160, 180, 320,
	' 360, 720, 1200, or 1440) gets that diskette's layout (see 40), and
	' any other size, up to 65535 sectors (VDISK.SYS's limit), a hard disk
	' volume's (see 50), with 17 sectors per track and 4 heads, which only
	' its BPB records
	N = IZ * 2 : EX = EXISTS(D$)
	IF N = 0 AND EX = 0 THEN MS$ = "Missing size" : GOTO 990
	IF N = 0 THEN OPEN D$ FOR INPUT AS #1 : N = LOF(1) \ 512 : CLOSE #1
	IF N < 1 OR N > 65535 THEN GOTO 930
	FS = N \ 2
	IF FS = 160 OR FS = 180 THEN H = 1
	IF FS = 160 OR FS = 320 THEN T = 8
	IF H = 1 OR T = 8 THEN FS = 360
	IF FS = 360 OR FS = 720 OR FS = 1200 OR FS = 1440 THEN GOSUB 40 : GOTO 510
	T = 17 : H = 4 : M = &HF8 : FS = 0
	' /A and /R are only for a hard disk volume's layout
510	IF FS > 0 AND (AK > 0 OR RE > 0) THEN MS$ = "Invalid switch for a diskette" : GOTO 990
	GOSUB 50
	X$ = "in " + D$ : IF EX THEN GOSUB 90
	' The boot sector comes first, since the system drive's volume can't be
	' opened while a file on it (eg, the image) is open
	GOSUB 53
	OPEN D$ FOR OUTPUT AS #1
	PRINT "Formatting...";
	GOSUB 70
	GOSUB 80
	END X
900	' Report a runtime error (eg, a write-protected diskette), whose number
	' (ERR) is the exit code
	CLOSE : X = ERR
	PRINT
	G$ = "drive " + D$ + " (files are open)" : IF IM THEN G$ = D$ + " (file is open)"
	MS$ = "Format failed (error" + STR$(X) + ")"
	IF X = 55 THEN MS$ = "Cannot format " + G$ ' BERR_FILEOPEN
	IF X = 61 THEN MS$ = "Disk full" ' BERR_DISKFULL
	IF X = 70 THEN MS$ = "Write protect error" : IF IM THEN MS$ = "Access denied to " + D$ ' BERR_ACCESS
	IF X = 71 THEN MS$ = "Drive not ready" ' BERR_NOTREADY
	IF X = 72 AND Z THEN MS$ = "Track" + STR$(C) + " bad - disk unusable" ' BERR_MEDIA
	IF X = 75 THEN MS$ = "Unable to find " + D$ ' BERR_PATHFILE
	IF X = 77 THEN MS$ = "Invalid drive" ' BERR_BADDRIVE
	GOTO 980
910	MS$ = "Drive " + D$ + " can't format" + STR$(FS) + "K diskettes" : GOTO 970
920	MS$ = "Invalid size (use " + W$ + "F:360, " + W$ + "F:720, " + W$ + "F:1200, or " + W$ + "F:1440)"
	GOTO 970
930	MS$ = "Invalid size" : GOTO 970
940	MS$ = "Invalid cluster size"
970	X = 1
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	IF MS$ = "" THEN MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOTO 980
