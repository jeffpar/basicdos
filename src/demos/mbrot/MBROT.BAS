	' MBROT.BAS: graphs the Mandelbrot set, like MBROT.C (with the same
	' prompts and graph-files)
	'
	' U and V are the graph's center, W its width, R its height (as a
	' fraction of W), P its percentage of the screen, M the most
	' iterations of a point, and K how many each color spans.  It has H
	' columns and L rows, starting at G and O.  If Z is true, X, Y, and
	' what's computed from them are integers, in units of 1/4096.
	'
	' A double-click zooms in on a point, and Esc ends the program.
	'
	DEFINT A-Z
	DEFDBL P-W
	DIM T(8), X(639), N(160), D(640)
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	' T has the values of the switches in K1$
	K1$ = "XYWMPRJG"
	FOR I = 1 TO 8 : READ T(I) : NEXT
	DATA -.75, 0, 2.5, 1000, 100, .7, 0, 0
	I = 1 : A$ = ARG$(1)
	WHILE A$ <> ""
	IF LEFT$(A$, 1) = W$ GOTO 10
	IF F$ <> "" GOTO 990
	F$ = UCASE$(A$) : GOTO 30
10	K$ = UCASE$(MID$(A$, 2, 1)) : B$ = UCASE$(MID$(A$, 3))
	IF K$ = "" OR INSTR(K1$ + "CBNST", K$) = 0 OR INSTR(S$, K$) GOTO 990
	S$ = S$ + K$ : N = INSTR(K1$, K$)
	IF N GOTO 20
	IF K$ + B$ = "CU" THEN CU = 1 : B$ = ""
	IF B$ = "" THEN GOTO 30 ELSE GOTO 990
20	IF LEFT$(B$, 1) = ":" THEN B$ = MID$(B$, 2)
	C = 0 : D = 0
	FOR J = 1 TO LEN(B$)
	E = INSTR("-.0123456789", MID$(B$, J, 1))
	IF E = 0 OR (E = 1 AND J > 1) GOTO 990
	D = D - (E = 2) : C = C - (E > 2)
	NEXT
	IF C = 0 OR D > 1 GOTO 990
	T = VAL(B$) : GOSUB 600 : IF E GOTO 990
	T(N) = T
30	I = I + 1 : A$ = ARG$(I)
	WEND
	BA = INSTR(S$, "B") : CR = INSTR(S$, "C") : ND = INSTR(S$, "N")
	SA = INSTR(S$, "S")
	' Find the best mode (BM), like /G, or 0 if there's none (IOCTL &HDA
	' fails on a terminal); under 80 columns, use 1 (the rest need the
	' entire screen)
	T$ = "Monochrome"
	ON ERROR GOTO 910
	DOS &H44DA, 1 : IF (DOS(3) AND 255) = 7 GOTO 40
	DOS &H44D1, 1 : C1 = DOS(3) AND 255
	T$ = "Color w/CGA" : BM = 1
	DOS &H44DA, 1, 5, 14 : IF DOS(3) = 14 THEN T$ = "Color w/EGA" : BM = 4
	DOS &H44DA, 1, 5, 16
	IF DOS(3) = 16 THEN T$ = "Enhanced Color w/EGA" : BM = 5
	DOS &H44DA, 1, 5, 18 : IF DOS(3) = 18 THEN T$ = "Color w/VGA" : BM = 6
40	ON ERROR GOTO 0 : IF BM = 0 AND ND = 0 GOTO 960
	T1$ = "Mandelbrot Microscope"
	T2$ = "Version 3.01 by Jeff Parsons  August, 1986"
	IF T(8) = 0 THEN T(8) = BM : IF BM = 0 OR C1 < 80 THEN T(8) = 1
	IF BA THEN IF F$ <> "" THEN GOSUB 700
	IF BA GOTO 100
	PRINT T1$ : PRINT T2$ : PRINT
	PRINT "Display type: "; T$ : PRINT
50	IF F$ <> "" GOTO 60
	LINE INPUT "Name of graph-file: ", F$ : F$ = UCASE$(F$)
	IF F$ = "" THEN PRINT : GOTO 70
60	GOSUB 700 : IF F$ = "" GOTO 50
70	FOR N = 1 TO 6
	READ Q$
80	IF INSTR(S$, MID$(K1$, N, 1)) GOTO 90
	PRINT Q$; : LINE INPUT ": ", A$
	IF A$ = "" GOTO 90
	T = VAL(A$) : GOSUB 600 : IF E GOTO 80
	T(N) = T
90	NEXT
	DATA X of center, Y of center, Width of window, Max iterations [1000]
	DATA Percentage of screen [100%], Vertical/horizontal ratio [0.70]

100	' Start a new graph-file, and set the mode (F1 is its last color)
	U = T(1) : V = T(2) : W = T(3) : M = T(4) : P = T(5) : R = T(6)
	K = T(7) : GM = T(8) : IF CR = 0 OR F$ = "" GOTO 110
	ON ERROR GOTO 920
	OPEN F$ FOR OUTPUT AS #1
	PRINT #1, "Requires "; T1$; CHR$(10); T2$; CHR$(10); CHR$(26);
	PRINT #1, MKI$(GM); MKI$(0); MKD$(U); MKD$(V); MKD$(W); MKD$(P);
	PRINT #1, MKD$(R); MKI$(M); MKI$(K); MKI$(15);
	FOR I = 0 TO 15 : PRINT #1, CHR$(I + (I AND 8)); : NEXT
	PRINT #1, MKI$(0); MKI$(0);
110	IF K = 0 THEN K = 1
	RESTORE 120
	FOR I = 1 TO GM : READ F, H, L, F1 : NEXT
120	DATA 1, 320, 200, 3, 2, 640, 200, 1, 13, 320, 200, 15
	DATA 14, 640, 200, 15, 16, 640, 350, 15, 18, 640, 480, 15
	IF ND THEN PRINT : PRINT "Computing now..." : GOTO 130
	ON ERROR GOTO 930
	SCREEN F : CLS
	' Modes 3 and 4 have no pointer (so MOUSE returns zeros)
	IF GM < 3 OR GM > 4 THEN MOUSE ON : A2 = -9
130	G = H : O = L : S = SQR(P / 100) : H = INT(H * S) : L = INT(L * S)
	G = (G - H) \ 2 : O = (O - L) \ 2

200	' Compute and draw each row (J).  PX is the first column's x, PG and PH
	' are the spacing, and MI is true if the bottom half mirrors the top.
	Q1 = TIMER : NP = 0
	Z = SA = 0 AND W / H >= 1 / 512
	IF ABS(U) + W / 2 > 7.9 OR ABS(V) + W * R / 2 > 7.9 THEN Z = 0
	PX = U - W / 2 : PG = W / H : PH = W * R / L : PE = 4
	IF Z = 0 GOTO 210
	S = PX * 4096 : T = PG * 4096
	FOR I = 0 TO H - 1 : X(I) = CINT(S) : S = S + T : NEXT
210	RF = F$ <> "" AND CR = 0
	MI = V = 0 AND F$ = "" AND SA = 0
	L1 = L - 1 : IF MI THEN L1 = L \ 2
	S1 = 0 : ON ERROR GOTO 920
	FOR J = 0 TO L1
	Q = V + W * R / 2 - J * PH : S = Q * Q
	' XR is where the formulas end, and Y2 the mirror image's row
	XR = 1536
	IF Z = 0 GOTO 220
	Y = CINT(Q * 4096) : D = Y * Y >> 12 : IF D > 1728 THEN XR = -32768
220	Y1 = O + J : Y2 = -1
	IF MI AND J > 0 AND L - J <> J THEN Y2 = O + L - J
	GOSUB 400
	GOSUB 800 : IF E GOTO 260
	IF INKEY$ = CHR$(27) THEN END
	IF ND = 0 GOTO 230
	WHILE S1 * (L1 + 1) < 79 * (J + 1) : PRINT "*"; : S1 = S1 + 1 : WEND
230	NEXT
	ON ERROR GOTO 0
	CLOSE
	Q1 = TIMER - Q1 : IF Q1 < 0 THEN Q1 = Q1 + 86400
	T1 = INSTR(S$, "T") : IF ND THEN PRINT : GOTO 250
	WHILE INKEY$ <> "" : WEND
240	GOSUB 800 : IF E GOTO 260
	IF INKEY$ = "" GOTO 240
	IF T1 THEN SCREEN 0 : WIDTH C1
250	IF T1 = 0 THEN END
	PRINTF USING "Time: %.2f seconds (%d of %d points"; Q1; NP; H * L;
	PRINT " computed)"
	END
	' Graph that point (N must be zeros for the first row)
260	T(1) = PX + (A2 - G) * PG
	T(2) = V + W * R / 2 - (B2 - O) * PH
	T(3) = W / 2 : F$ = "" : CLOSE
	FOR I = 0 TO 160 : N(I) = 0 : NEXT
	GOTO 100

300	' Set N to the iterations of the point in column I, or M if it's in the
	' set.  Its two largest parts (a disk, and the cardioid) have formulas.
	NP = NP + 1 : IF Z = 0 GOTO 350
	X = X(I) : IF X >= XR GOTO 320
	N = M
	IF X >= -3072 GOTO 310
	A = X + 4096 : IF (A * A >> 12) + D < 256 THEN RETURN
	GOTO 320
310	A = X - 1024 : B = (A * A >> 12) + D
	IF (B * (B + A) >> 10) < D THEN RETURN
	' Do two iterations at a time, after the first.  If A and B repeat an
	' older value (A1 and B1), they always will, so it's in the set.
320	A = X : B = Y : C = A * A : E = B * B : A1 = 0 : B1 = 0 : N1 = 8
	FOR N = 2 TO M STEP 2
	IF C + E >= 67108864 THEN N = N - 1 : RETURN
	B = (A * B >> 11) + Y : A = (C - E >> 12) + X : C = A * A : E = B * B
	IF C + E >= 67108864 THEN RETURN
	B = (A * B >> 11) + Y : A = (C - E >> 12) + X
	IF A = A1 THEN IF B = B1 THEN N = M : RETURN
	IF N = N1 THEN A1 = A : B1 = B : N1 = N1 + N1
	C = A * A : E = B * B
	NEXT
	N = M : RETURN
	' Do the same for the point at T and Q, with doubles
350	T = PX + I * PG : N = M
	IF SA GOTO 360
	PA = T - .25 : PB = PA * PA + S
	IF PB * (PB + PA) < S / 4 OR (T + 1) * (T + 1) + S < .0625 THEN RETURN
360	PA = T : PB = Q : PC = T * T : PD = S
	FOR N = 1 TO M - 1
	IF PC + PD >= PE THEN RETURN
	PB = (PA + PA) * PB + Q : PA = PC - PD + T
	PC = PA * PA : PD = PB * PB
	NEXT
	RETURN

400	' Compute every 4th point of a row, and those in between only if the
	' points on either side, or above, differ.  N(C) is what points C * 4
	' to C * 4 + 4 above all were, or 0 if they differed.
	N0 = 0 : I0 = 0 : IF RF OR SA GOTO 450
	I = 0 : GOSUB 300 : N0 = N : N2 = N : C2 = 0
	FOR I1 = 0 TO H - 2 STEP 4
	I = I1 + 4 : IF I >= H THEN I = H - 1
	I2 = I : GOSUB 300
	IF N = N2 THEN IF N(C2) = N GOTO 420
	N3 = N : N4 = N : IF N <> N2 THEN N4 = 0
	FOR I = I1 + 1 TO I2 - 1
	GOSUB 300
	IF N <> N0 THEN GOSUB 500
	IF N <> N2 THEN N4 = 0
	NEXT
	N = N3 : N(C2) = N4 : N2 = N
	IF N <> N0 THEN GOSUB 500
420	C2 = C2 + 1
	NEXT
430	I = H : N = 0 : GOSUB 500
	' Draw the row all at once, since LINE stops the mouse pointer
	I0 = 0
	FOR I1 = 0 TO D1 - 1
	I = D(I1) >> 4 : C = D(I1) AND 15 : IF C = 0 GOTO 440
	LINE (G + I0, Y1)-(G + I - 1, Y1), C
	IF Y2 >= 0 THEN LINE (G + I0, Y2)-(G + I - 1, Y2), C
440	I0 = I
	NEXT
	D1 = 0
	RETURN
	' Read points from the graph-file, and add any that are missing
450	FOR I = 0 TO H - 1
	IF RF = 0 GOTO 470
	IF L2 > 1 GOTO 460
	N = 0 : GOSUB 500 : RF = 0 : CR = 1
	CLOSE #1 : OPEN F$ FOR APPEND AS #1 : GOTO 470
460	N = CVI(INPUT$(2, #1)) AND 65535 : L2 = L2 - 2 : GOTO 480
470	GOSUB 300
480	IF N <> N0 THEN GOSUB 500
	NEXT
	GOTO 430

500	' Save (and write) a run of points with N0 iterations, from I0 to I: D
	' has each run's I * 16, plus its color (0 if in the set)
	IF I = I0 GOTO 520
	IF CR = 0 OR F$ = "" GOTO 510
	A$ = MKI$(N0) : FOR C = I0 TO I - 1 : PRINT #1, A$; : NEXT
510	IF ND GOTO 520
	C = 0 : IF N0 < M THEN C = (N0 - 1) \ K MOD F1 + 1
	D(D1) = I * 16 + C : D1 = D1 + 1
520	N0 = N : I0 = I
	RETURN

600	' Set E if T isn't valid for switch N
	E = 0 : IF N > 2 THEN E = T <= 0
	IF N = 4 OR N > 6 THEN E = E OR T <> INT(T) OR T > 32767
	IF N = 5 THEN E = T < .01 OR T > 100
	IF N = 6 THEN E = E OR T > 1
	IF N = 8 THEN E = E OR T > 6
	RETURN

700	' Open F$ and get its values, or if it's new, set CR; if we can't,
	' clear F$ (or with /B, end)
	IF CU THEN RETURN
	E = EXISTS(F$)
	IF CR GOTO 710
	IF E GOTO 730
	A$ = " does not exist" : Q$ = ", create? " : GOTO 720
710	IF E = 0 THEN RETURN
	A$ = " exists" : Q$ = ", overwrite? "
720	PRINT "File "; F$; A$; : IF BA THEN PRINT : END 2
	PRINT Q$; : K$ = INPUT$(1) : PRINT K$ : PRINT
	IF K$ = "Y" OR K$ = "y" THEN CR = 1 ELSE F$ = ""
	RETURN
730	OPEN F$ FOR INPUT AS #1
	N = LEN(T1$) + LEN(T2$) + 12 : L2 = LOF(1) - N - 70 : A$ = ""
	IF L2 >= 0 THEN A$ = INPUT$(N, #1)
	IF MID$(A$, 10, LEN(T1$)) = T1$ GOTO 740
	CLOSE #1
	PRINT "Invalid graph file "; F$ : IF BA THEN END 2
	PRINT : F$ = "" : RETURN
740	T(8) = CVI(INPUT$(2, #1)) : A$ = INPUT$(2, #1)
	FOR I = 1 TO 6
	IF I <> 4 THEN T(I) = CVD(INPUT$(8, #1))
	NEXT
	N = CVI(INPUT$(2, #1)) AND 65535 : IF INSTR(S$, "M") = 0 THEN T(4) = N
	N = CVI(INPUT$(2, #1)) : IF T(7) = 0 THEN T(7) = N
	A$ = INPUT$(22, #1) : S$ = S$ + "XYWMPR"
	IF BA THEN RETURN
	PRINTF USING "Graph mode: %d%nCenter x: %f"; CINT(T(8)); T(1)
	PRINTF USING "Center y: %f%nWidth: %f%nPercentage: %f"; T(2); T(3); T(5)
	PRINTF USING "Ratio: %f%nMax iterations: %d%n"; T(6); CINT(T(4))
	PRINT "Press any key to continue...";
	A$ = INPUT$(1) : PRINT
	RETURN

800	' Set E if a point (A2 and B2) was clicked twice (at any speed, since
	' we check only once a row)
	E = 0
810	C = MOUSE(0) : IF C = 0 OR E THEN RETURN
	IF C > 1 GOTO 810
	E = ABS(MOUSE(1) - A2) < 4 AND ABS(MOUSE(2) - B2) < 4
	A2 = MOUSE(1) : B2 = MOUSE(2) : GOTO 810

910	RESUME 40
920	RESUME 940
930	RESUME 950
940	IF ND = 0 THEN SCREEN 0
	PRINT "Cannot write to file "; F$ : END 2
950	PRINT "Display mode"; GM; "is not available" : END 3
960	PRINT "MBROT requires a color display (CGA, EGA, or VGA)" : END 3
990	PRINT "Usage: MBROT [graph-file] ["; W$; "option[:value]]..."
	RESTORE 990
	FOR I = 1 TO 13 : READ Q$ : PRINT "  "; W$; Q$ : NEXT
	END 1
	DATA "X:n  center (-.75)", "Y:n  center (0)", "W:n  width (2.5)"
	DATA "P:n  percent of screen (100)", "R:n  height/width (.7)"
	DATA "M:n  most iterations (1000)", "J:n  iterations per color (1)"
	DATA "G:n  mode, 1-6 (the best)", "C    create file (CU replaces it)"
	DATA "B    don't ask for any of these", "N    don't display"
	DATA "S    standard algorithm (slow)", "T    display time"
