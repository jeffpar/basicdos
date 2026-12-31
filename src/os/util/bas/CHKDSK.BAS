	' CHKDSK.BAS: checks a drive's FAT and directories, and its space usage
	'
	'   CHKDSK [drive:] [/V]
	'
	' Every file's and directory's cluster chain is followed (and /V lists
	' them), to find chains that are cross-linked (sharing a cluster), that
	' don't match the file's size, or that contain invalid clusters, and
	' finally, lost clusters (in use, but in no chain).  CHKDSK only
	' reports these problems; it doesn't fix them (there's no /F).  Options
	' start with the switch char (W$), which is "/" unless BDSYS
	' changes it (eg, to "-").
	'
	' The volume is read directly: first with 32-byte records, for the boot
	' sector's BPB and the FAT, which is decoded 192 bytes at a time (Z$)
	' into an array with an element per cluster (FT); and then with
	' 224-byte records (7 directory entries each), for the directories.
	' Records are numbered from 1 to 16777215, so to read sectors beyond the
	' first 2Gb of a volume, IOCTL 1 makes a multiple of 2Gb (sector BS) its
	' origin (which requires BDOS32.SYS, as such a volume does).  Each FT
	' element also has a flag above its FAT entry: 65536 if the cluster is
	' in a chain.
	'
	' An array can't have more than about 16370 elements, so with more
	' clusters (BG), FAT entries are read from the volume (see 600), and a
	' bitmap (32 clusters per element) replaces FT's flags.  It's divided
	' into arrays of up to 16000 elements (B0 to B3, as many as the volume
	' needs), which limits it to 2,048,000 clusters.  A FAT32 root
	' directory is a chain of clusters, too, starting with cluster RC.
	'
	DEFINT A-Z
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	D$ = "" : V = 0 : I = 1 : A$ = UCASE$(ARG$(1))
	WHILE A$ <> ""
	IF A$ = W$ + "V" THEN V = 1 : GOTO 5
	' Any other option, or a second drive (or anything else), is an error
	IF LEN(A$) <> 2 OR RIGHT$(A$, 1) <> ":" OR D$ <> "" THEN GOTO 990
	D$ = A$
5	I = I + 1 : A$ = UCASE$(ARG$(I))
	WEND
	IF D$ = "" THEN D$ = LEFT$(CURDIR$, 2)
	PC$ = MID$(CURDIR$, 3, 1)
	ON ERROR GOTO 900
	' From the BPB: the cluster size (K sectors, CB bytes), the first FAT
	' sector (F0), FAT sectors (FS), the root directory (R0, with RS
	' sectors), the first data sector (DB), and the number of clusters
	' (NC); a FAT32 volume has no 16-bit FAT size, but a 32-bit one
	OPEN D$ AS #1 LEN = 32
	FIELD #1, 32 AS E$
	GET #1, 1
	IF CVI(MID$(E$, 12, 2)) <> 512 OR ASC(MID$(E$, 22)) < &HF0 THEN GOTO 910
	K = ASC(MID$(E$, 14)) : CB = K * 512 : F0 = CVI(MID$(E$, 15, 2))
	FS = CVI(MID$(E$, 23, 2)) : NT = ASC(MID$(E$, 17))
	RS = (CVI(MID$(E$, 18, 2)) * 32 + 511) \ 512
	N = CVI(MID$(E$, 20, 2)) AND &HFFFF : RC = 0
	GET #1, 2 : IF N = 0 THEN N = CVL(LEFT$(E$, 4))
	IF FS = 0 THEN FS = CVL(MID$(E$, 5, 4)) : RC = CVL(MID$(E$, 13, 4))
	R0 = F0 + NT * FS : DB = R0 + RS : NC = (N - DB) \ K
	' A FAT with fewer than 4085 clusters has 12-bit entries (with end of
	' chain at FF8h or above, and FF7h for a bad cluster), and the entries
	' (EM is their mask) of one with more are EB bytes
	F16 = (NC >= 4085) : EC = &HFF8 : BC = &HFF7 : EM = 4095 : EB = 2
	IF F16 THEN EC = &HFFF8 : BC = &HFFF7 : EM = &HFFFF
	IF RC THEN EC = &HFFFFFF8 : BC = &HFFFFFF7 : EM = &HFFFFFFF : EB = 4
	BG = (NC > 16000) : IF BG THEN GOTO 9
	' Decode the FAT, 192 bytes (M entries) at a time: in a 12-bit FAT,
	' each pair of entries takes 3 bytes (decoded from 4, so a byte is
	' added for the last pair), and in a 16-bit FAT, each entry takes 2
	DIM FT(NC + 2)
	C = 0 : R = F0 * 16
	WHILE C <= NC + 1
	Z$ = ""
	FOR J = 1 TO 6
	R = R + 1
	IF R <= (F0 + FS) * 16 THEN GET #1, R : Z$ = Z$ + E$
	NEXT
	M = NC + 2 - C
	IF F16 THEN GOTO 7
	Z$ = Z$ + CHR$(0)
	IF M > 128 THEN M = 128
	FOR J = 1 TO 3 * ((M + 1) \ 2) STEP 3
	G = CVL(MID$(Z$, J, 4))
	FT(C) = G AND 4095 : FT(C + 1) = (G >> 12) AND 4095 : C = C + 2
	NEXT
	GOTO 8
7	IF M > 96 THEN M = 96
	FOR J = 1 TO M * 2 STEP 2
	FT(C) = CVI(MID$(Z$, J, 2)) AND &HFFFF : C = C + 1
	NEXT
8	WEND
	GOTO 10
9	U = (NC + 1) \ 32
	IF U > 63999 THEN X = 7 : MS$ = "Drive " + D$ + " has too many clusters" : GOTO 980
	J = U : GOSUB 800 : DIM B0(J)
	IF U > 15999 THEN J = U - 16000 : GOSUB 800 : DIM B1(J)
	IF U > 31999 THEN J = U - 32000 : GOSUB 800 : DIM B2(J)
	IF U > 47999 THEN DIM B3(U - 48000)
10	CLOSE #1
	OPEN D$ AS #1 LEN = 224
	FIELD #1, 224 AS E$
	LR = 0 : BS = 0
	' Walk the directories, starting with the root (cluster 0), keeping a
	' stack of the subdirectories found (QC = first cluster, QP$ = path);
	' DP$ is the path of the one being read
	DIM QC(300), QP$(300)
	QC(0) = RC : QP$(0) = D$ + PC$ : QN = 1
	NH = 0 : LH = 0 : ND = 0 : LD = 0 : NU = 0 : LU = 0 : ER = 0 : VL$ = ""
	' A FAT32 root directory's clusters are in a chain, too, so they're
	' included with the other directories' (but it's not counted as one)
	IF RC THEN C0 = RC : N$ = QP$(0) : GOSUB 400 : LD = L
11	IF QN = 0 THEN GOTO 40
	QN = QN - 1 : DP$ = QP$(QN)
	DC = QC(QN) : DJ = 0 : DS = DB + (DC - 2) * K : DN = K
	IF DC = 0 THEN DS = R0 : DN = RS
12	GOSUB 200
	IF Q$ = "" THEN GOTO 11
	C = ASC(Q$) : IF C = 0 THEN GOTO 11
	A = ASC(MID$(Q$, 12)) : IF C = &HE5 OR A = 15 THEN GOTO 12
	IF A AND 8 THEN VL$ = Q$ : GOTO 12
	IF C = 46 THEN GOTO 12
	X$ = LEFT$(Q$, 8) : GOSUB 500 : N$ = X$
	X$ = MID$(Q$, 9, 3) : GOSUB 500 : IF X$ <> "" THEN N$ = N$ + "." + X$
	N$ = DP$ + N$
	C0 = CVI(MID$(Q$, 27, 2)) AND &HFFFF : S = CVL(MID$(Q$, 29, 4))
	IF RC THEN C0 = C0 + (CVI(MID$(Q$, 21, 2)) AND &HFFFF) * 65536
	IF V THEN PRINT N$
	GOSUB 400
	IF A AND 16 THEN GOTO 20
	IF (S + CB - 1) \ CB = L THEN GOTO 15
	PRINT N$; " allocation error (size"; S; "but"; L; "clusters)" : ER = ER + 1
15	IF A AND 2 THEN NH = NH + 1 : LH = LH + L : GOTO 12
	NU = NU + 1 : LU = LU + L
	GOTO 12
20	ND = ND + 1 : LD = LD + L
	' A directory without a valid first cluster can't be read
	IF L = 0 THEN GOTO 12
	IF QN > 300 THEN PRINT N$; " not checked (too many subdirectories)" : QX = 1 : GOTO 12
	QC(QN) = C0 : QP$(QN) = N$ + PC$ : QN = QN + 1
	GOTO 12
	' Count the free and bad clusters, the lost ones (in use, but in no
	' chain), and the lost chains (lost clusters that lead to no other)
40	NF = 0 : NB = 0 : NL = 0 : NX = 0 : Z$ = STRING$(224, 0)
	FOR C = 2 TO NC + 1
	GOSUB 600
	' If a record on a large volume has only free clusters, skip it
	IF OG <> 1 OR C + 224 \ EB > NC + 2 THEN GOTO 42
	IF E$ = Z$ THEN NF = NF + 224 \ EB : C = C + 224 \ EB - 1 : GOTO 50
42	IF F = 0 THEN NF = NF + 1 : GOTO 50
	IF F = BC THEN NB = NB + 1 : GOTO 50
	IF M THEN GOTO 50
	NL = NL + 1 : P = C
	IF F < 2 OR F > NC + 1 THEN GOTO 45
	C = F : GOSUB 600 : C = P
	IF M = 0 AND F <> 0 AND F <> BC THEN GOTO 50
45	NX = NX + 1
50	NEXT
	' Clusters of a directory that wasn't checked would look lost
	IF QX THEN PRINT "Not all directories were checked, so lost clusters aren't reported" : NL = 0
	IF NL = 0 THEN GOTO 65
	PRINT NL; "lost clusters found in"; NX; "chains" : ER = ER + 1
65	CLOSE #1
	IF ER THEN PRINT "Errors found (CHKDSK reports them, but can't fix them)"
	' Report the label (with its date and time), the type of FAT and its
	' clusters (as FORMAT does), and the space on the volume, after a blank
	' line if anything (files or problems) was listed above
	IF ER OR QX OR V THEN PRINT
	IF VL$ = "" THEN GOTO 70
	T = CVI(MID$(VL$, 23, 2)) AND &HFFFF : Y = CVI(MID$(VL$, 25, 2)) AND &HFFFF
	H = T \ 2048 : A$ = "a" : IF H >= 12 THEN A$ = "p"
	MO = (Y \ 32) AND 15 : DY = Y AND 31 : YR = Y \ 512 + 1980
	HR = (H + 11) MOD 12 + 1 : MI = (T \ 32) AND 63
	PRINTF USING "Volume %s created %02d-%02d-%d %2d:%02d%s"; LEFT$(VL$, 11), MO, DY, YR, HR, MI, A$
70	A$ = "12" : IF RC THEN A$ = "32" ELSE IF F16 THEN A$ = "16"
	PRINTF USING "%13,d %d-byte FAT%s clusters"; NC, CB, A$
	L = NC : T$ = " total disk space" : GOSUB 700
	IF NB THEN L = NB : T$ = " in bad sectors" : GOSUB 700
	IF NH THEN L = LH : T$ = " in" + STR$(NH) + " hidden files" : GOSUB 700
	IF ND + LD THEN L = LD : T$ = " in" + STR$(ND) + " directories" : GOSUB 700
	IF NU THEN L = LU : T$ = " in" + STR$(NU) + " user files" : GOSUB 700
	IF NL THEN L = NL : T$ = " in" + STR$(NL) + " lost clusters" : GOSUB 700
	L = NF : T$ = " available on disk" : GOSUB 700
	' Problems found, or an incomplete check, set ERRORLEVEL
	IF ER OR QX THEN END 1
	END
200	' Get the next entry (Q$) of the directory being read (empty at its
	' end): DC is its current cluster (0 for the root), DS the current
	' sector, DN the sectors left in DC (or the root), and DJ the next of
	' the sector's 16 entries
	IF DJ < 16 THEN GOTO 210
	DJ = 0 : DS = DS + 1 : DN = DN - 1
	IF DN > 0 THEN GOTO 210
	Q$ = "" : IF DC = 0 THEN RETURN
	C = DC : GOSUB 600 : DC = F
	IF DC < 2 OR DC > NC + 1 THEN RETURN
	DS = DB + (DC - 2) * K : DN = K
	' The entry is O entries into the volume, and each record has 7
210	N = DS AND &H7FC00000 : IF N <> BS THEN GOSUB 230
	O = (DS - BS) * 16 + DJ : DJ = DJ + 1
	R = O \ 7 + 1
	IF R <> LR THEN GET #1, R : LR = R
	Q$ = MID$(E$, (O MOD 7) * 32 + 1, 32)
	RETURN
230	' Make sector N (a multiple of 65536) the volume's origin (BS), which
	' record 1 begins with
	IOCTL #1, 1, N \ 65536 : BS = N : LR = 0
	RETURN
400	' Follow the chain that starts with cluster C0 (for N$), counting its
	' clusters (L) and marking each one in FT, and report a cluster that's
	' already marked (cross-linked) or invalid
	L = 0 : C = C0
	WHILE C >= 2 AND C <= NC + 1
	GOSUB 600
	IF M = 0 THEN GOTO 410
	PRINT N$; " is cross-linked on cluster"; C : ER = ER + 1
	RETURN
410	IF BG THEN GOSUB 630 ELSE FT(C) = G + 65536
	L = L + 1 : C = F
	WEND
	IF L = 0 AND C = 0 THEN RETURN
	IF C < EC THEN PRINT N$; " has an invalid cluster"; C : ER = ER + 1
	RETURN
500	' Remove the trailing spaces of X$
	WHILE RIGHT$(X$, 1) = " " : X$ = LEFT$(X$, LEN(X$) - 1) : WEND
	RETURN
600	' Get cluster C's FAT entry (F) and whether it's in a chain (M), from
	' FT (G is the element), or from the FAT on the volume (the record with
	' the entry, OG bytes into the volume, unless it's the last one read,
	' LR) and the bitmap (bit BT of element U)
	IF BG THEN GOTO 610
	G = FT(C) : F = G AND 65535 : M = G AND 65536
	RETURN
610	IF BS THEN N = 0 : GOSUB 230
	OG = F0 * 512 + C * EB : RG = OG \ 224 + 1 : OG = OG MOD 224 + 1
	IF RG <> LR THEN GET #1, RG : LR = RG
	IF EB = 2 THEN F = CVI(MID$(E$, OG, 2)) AND EM ELSE F = CVL(MID$(E$, OG, 4)) AND EM
	U = C >> 5 : BT = 1 << (C AND 31)
	IF U < 16000 THEN M = B0(U) AND BT : RETURN
	IF U < 32000 THEN M = B1(U - 16000) AND BT : RETURN
	IF U < 48000 THEN M = B2(U - 32000) AND BT : RETURN
	M = B3(U - 48000) AND BT
	RETURN
630	' Set the bit that 600 just got
	IF U < 16000 THEN B0(U) = B0(U) OR BT : RETURN
	IF U < 32000 THEN B1(U - 16000) = B1(U - 16000) OR BT : RETURN
	IF U < 48000 THEN B2(U - 32000) = B2(U - 32000) OR BT : RETURN
	B3(U - 48000) = B3(U - 48000) OR BT
	RETURN
700	' Print the size of L clusters, followed by T$.  A volume can be larger
	' than 2Gb, so the thousands (TH) are separate from the rest (RM)
	RM = (L MOD 1000) * CB : TH = (L \ 1000) * CB + RM \ 1000
	IF TH THEN PRINTF USING "%9,d,%03d bytes%s"; TH, RM MOD 1000, T$ ELSE PRINTF USING "%13d bytes%s"; RM, T$
	RETURN
800	' Limit J to the last element of one of the bitmap's arrays
	IF J > 15999 THEN J = 15999
	RETURN
900	' Report a runtime error, whose number (ERR) is the exit code
	CLOSE : X = ERR
	MS$ = "Unable to check drive " + D$ + " (error" + STR$(X) + ")"
	IF X = 7 THEN MS$ = "Not enough memory" ' BERR_NOMEMORY
	IF X = 61 THEN MS$ = "Disk full" ' BERR_DISKFULL
	IF X = 71 THEN MS$ = "Drive not ready" ' BERR_NOTREADY
	IF X = 77 THEN MS$ = "Invalid drive" ' BERR_BADDRIVE
	GOTO 980
910	X = 1 : MS$ = "Drive " + D$ + " doesn't have a FAT volume"
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOTO 980
