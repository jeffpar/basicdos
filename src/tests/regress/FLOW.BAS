10 REM FLOW.BAS: BASIC-DOS control flow tests (prints "failed" on error)
20 DEFINT A-Z
25 A = 1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(1+(2*3))))))))))))))))))))))))))))))
26 IF A <> 36 THEN PRINT "type stack boundary failed" : FAILS = FAILS + 1
30 T = 0 : FOR I = 1 TO 10 : T = T + I : NEXT I
40 IF T <> 55 OR I <> 11 THEN PRINT "FOR failed:"; T; I : FAILS = FAILS + 1
50 T = 0 : FOR I = 10 TO 1 STEP -3 : T = T + I : NEXT
60 IF T <> 22 OR I <> -2 THEN PRINT "FOR STEP failed:"; T; I : FAILS = FAILS + 1
70 T = 0 : FOR I = 5 TO 4 : T = 1 : NEXT
80 IF T <> 0 OR I <> 5 THEN PRINT "FOR skip failed" : FAILS = FAILS + 1
90 N = 3 : T = 0 : FOR I = 1 TO N : N = 10 : T = T + 1 : NEXT
100 IF T <> 3 THEN PRINT "FOR limit failed:"; T : FAILS = FAILS + 1
110 D# = 0 : FOR X# = 0 TO 1 STEP .25 : D# = D# + X# : NEXT X#
120 IF D# <> 2.5 OR X# <> 1.25 THEN PRINT "FOR double failed" : FAILS = FAILS + 1
130 T = 0 : FOR I = 1 TO 3 : FOR J = 1 TO I : T = T + 1 : NEXT J, I
140 IF T <> 6 THEN PRINT "nested FOR failed:"; T : FAILS = FAILS + 1
150 T = 0 : FOR I = 1 TO 4 : FOR J = 1 TO 4 : IF J > I THEN GOTO 170
160 T = T + 1
170 NEXT J, I : GOTO 190
180 REM unreachable
190 IF T <> 10 THEN PRINT "GOTO in FOR failed:"; T : FAILS = FAILS + 1
192 T = 0 : FOR I = 1 TO 4 : IF I <> 3 THEN NEXT ELSE T = I
194 IF T <> 3 OR I <> 3 THEN PRINT "NEXT ELSE failed:"; T; I : FAILS = FAILS + 1
196 T = 0 : FOR I = 1 TO 4 : IF I <> 9 THEN NEXT ELSE T = I
198 IF T <> 0 OR I <> 5 THEN PRINT "NEXT ELSE end failed:"; T; I : FAILS = FAILS + 1
200 N = 0 : WHILE N < 5 : N = N + 1 : WEND
210 IF N <> 5 THEN PRINT "WHILE failed" : FAILS = FAILS + 1
220 N = 0 : T = 0 : WHILE N < 3 : M = 0 : WHILE M < 2 : M = M + 1 : T = T + 1 : WEND : N = N + 1 : WEND
230 IF T <> 6 THEN PRINT "nested WHILE failed:"; T : FAILS = FAILS + 1
240 S$ = "" : WHILE LEN(S$) < 4 : S$ = S$ + "X" : WEND
250 IF S$ <> "XXXX" THEN PRINT "WHILE string failed" : FAILS = FAILS + 1
260 N = 0 : WHILE 0 : N = 1 : WEND
270 IF N <> 0 THEN PRINT "WHILE skip failed" : FAILS = FAILS + 1
280 R = 0 : GOSUB 3460
290 IF R <> 1 THEN PRINT "GOSUB failed" : FAILS = FAILS + 1
300 F = 1 : K = 6 : GOSUB 3470
310 IF F <> 720 THEN PRINT "recursive GOSUB failed:"; F : FAILS = FAILS + 1
320 T = 0 : FOR I = 1 TO 5 : ON I GOSUB 3490, 3500 : NEXT
330 IF T <> 11 THEN PRINT "ON GOSUB failed:"; T : FAILS = FAILS + 1
340 ON 2 GOTO 3510, 3520
350 PRINT "ON GOTO failed" : FAILS = FAILS + 1
360 X = 0 : ON 3 GOTO 3510, 3510 : X = 1
370 IF X <> 1 THEN PRINT "ON range failed" : FAILS = FAILS + 1
380 DEF SUMTO(N)
390 S = 0 : FOR Q = 1 TO N : S = S + Q : NEXT
400 RETURN S
410 IF SUMTO(4) <> 10 THEN PRINT "FOR in DEF failed" : FAILS = FAILS + 1
420 P = P + 1
430 P = P + 1
440 P = P + 1
450 P = P + 1
460 P = P + 1
470 P = P + 1
480 P = P + 1
490 P = P + 1
500 P = P + 1
510 P = P + 1
520 P = P + 1
530 P = P + 1
540 P = P + 1
550 P = P + 1
560 P = P + 1
570 P = P + 1
580 P = P + 1
590 P = P + 1
600 P = P + 1
610 P = P + 1
620 P = P + 1
630 P = P + 1
640 P = P + 1
650 P = P + 1
660 P = P + 1
670 P = P + 1
680 P = P + 1
690 P = P + 1
700 P = P + 1
710 P = P + 1
720 P = P + 1
730 P = P + 1
740 P = P + 1
750 P = P + 1
760 P = P + 1
770 P = P + 1
780 P = P + 1
790 P = P + 1
800 P = P + 1
810 P = P + 1
820 P = P + 1
830 P = P + 1
840 P = P + 1
850 P = P + 1
860 P = P + 1
870 P = P + 1
880 P = P + 1
890 P = P + 1
900 P = P + 1
910 P = P + 1
920 P = P + 1
930 P = P + 1
940 P = P + 1
950 P = P + 1
960 P = P + 1
970 P = P + 1
980 P = P + 1
990 P = P + 1
1000 P = P + 1
1010 P = P + 1
1020 P = P + 1
1030 P = P + 1
1040 P = P + 1
1050 P = P + 1
1060 P = P + 1
1070 P = P + 1
1080 P = P + 1
1090 P = P + 1
1100 P = P + 1
1110 P = P + 1
1120 P = P + 1
1130 P = P + 1
1140 P = P + 1
1150 P = P + 1
1160 P = P + 1
1170 P = P + 1
1180 P = P + 1
1190 P = P + 1
1200 P = P + 1
1210 P = P + 1
1220 P = P + 1
1230 P = P + 1
1240 P = P + 1
1250 P = P + 1
1260 P = P + 1
1270 P = P + 1
1280 P = P + 1
1290 P = P + 1
1300 P = P + 1
1310 P = P + 1
1320 P = P + 1
1330 P = P + 1
1340 P = P + 1
1350 P = P + 1
1360 P = P + 1
1370 P = P + 1
1380 P = P + 1
1390 P = P + 1
1400 P = P + 1
1410 P = P + 1
1420 P = P + 1
1430 P = P + 1
1440 P = P + 1
1450 P = P + 1
1460 P = P + 1
1470 P = P + 1
1480 P = P + 1
1490 P = P + 1
1500 P = P + 1
1510 P = P + 1
1520 P = P + 1
1530 P = P + 1
1540 P = P + 1
1550 P = P + 1
1560 P = P + 1
1570 P = P + 1
1580 P = P + 1
1590 P = P + 1
1600 P = P + 1
1610 P = P + 1
1620 P = P + 1
1630 P = P + 1
1640 P = P + 1
1650 P = P + 1
1660 P = P + 1
1670 P = P + 1
1680 P = P + 1
1690 P = P + 1
1700 P = P + 1
1710 P = P + 1
1720 P = P + 1
1730 P = P + 1
1740 P = P + 1
1750 P = P + 1
1760 P = P + 1
1770 P = P + 1
1780 P = P + 1
1790 P = P + 1
1800 P = P + 1
1810 P = P + 1
1820 P = P + 1
1830 P = P + 1
1840 P = P + 1
1850 P = P + 1
1860 P = P + 1
1870 P = P + 1
1880 P = P + 1
1890 P = P + 1
1900 P = P + 1
1910 P = P + 1
1920 GOTO 1940
1930 PRINT "far GOTO failed" : FAILS = FAILS + 1
1940 P = P + 1
1950 P = P + 1
1960 P = P + 1
1970 P = P + 1
1980 P = P + 1
1990 P = P + 1
2000 P = P + 1
2010 P = P + 1
2020 P = P + 1
2030 P = P + 1
2040 P = P + 1
2050 P = P + 1
2060 P = P + 1
2070 P = P + 1
2080 P = P + 1
2090 P = P + 1
2100 P = P + 1
2110 P = P + 1
2120 P = P + 1
2130 P = P + 1
2140 P = P + 1
2150 P = P + 1
2160 P = P + 1
2170 P = P + 1
2180 P = P + 1
2190 P = P + 1
2200 P = P + 1
2210 P = P + 1
2220 P = P + 1
2230 P = P + 1
2240 P = P + 1
2250 P = P + 1
2260 P = P + 1
2270 P = P + 1
2280 P = P + 1
2290 P = P + 1
2300 P = P + 1
2310 P = P + 1
2320 P = P + 1
2330 P = P + 1
2340 P = P + 1
2350 P = P + 1
2360 P = P + 1
2370 P = P + 1
2380 P = P + 1
2390 P = P + 1
2400 P = P + 1
2410 P = P + 1
2420 P = P + 1
2430 P = P + 1
2440 P = P + 1
2450 P = P + 1
2460 P = P + 1
2470 P = P + 1
2480 P = P + 1
2490 P = P + 1
2500 P = P + 1
2510 P = P + 1
2520 P = P + 1
2530 P = P + 1
2540 P = P + 1
2550 P = P + 1
2560 P = P + 1
2570 P = P + 1
2580 P = P + 1
2590 P = P + 1
2600 P = P + 1
2610 P = P + 1
2620 P = P + 1
2630 P = P + 1
2640 P = P + 1
2650 P = P + 1
2660 P = P + 1
2670 P = P + 1
2680 P = P + 1
2690 P = P + 1
2700 P = P + 1
2710 P = P + 1
2720 P = P + 1
2730 P = P + 1
2740 P = P + 1
2750 P = P + 1
2760 P = P + 1
2770 P = P + 1
2780 P = P + 1
2790 P = P + 1
2800 P = P + 1
2810 P = P + 1
2820 P = P + 1
2830 P = P + 1
2840 P = P + 1
2850 P = P + 1
2860 P = P + 1
2870 P = P + 1
2880 P = P + 1
2890 P = P + 1
2900 P = P + 1
2910 P = P + 1
2920 P = P + 1
2930 P = P + 1
2940 P = P + 1
2950 P = P + 1
2960 P = P + 1
2970 P = P + 1
2980 P = P + 1
2990 P = P + 1
3000 P = P + 1
3010 P = P + 1
3020 P = P + 1
3030 P = P + 1
3040 P = P + 1
3050 P = P + 1
3060 P = P + 1
3070 P = P + 1
3080 P = P + 1
3090 P = P + 1
3100 P = P + 1
3110 P = P + 1
3120 P = P + 1
3130 P = P + 1
3140 P = P + 1
3150 P = P + 1
3160 P = P + 1
3170 P = P + 1
3180 P = P + 1
3190 P = P + 1
3200 P = P + 1
3210 P = P + 1
3220 P = P + 1
3230 P = P + 1
3240 P = P + 1
3250 P = P + 1
3260 P = P + 1
3270 P = P + 1
3280 P = P + 1
3290 P = P + 1
3300 P = P + 1
3310 P = P + 1
3320 P = P + 1
3330 P = P + 1
3340 P = P + 1
3350 P = P + 1
3360 P = P + 1
3370 P = P + 1
3380 P = P + 1
3390 P = P + 1
3400 P = P + 1
3410 P = P + 1
3420 P = P + 1
3430 P = P + 1
3440 IF P <> 300 THEN PRINT "padding failed" : FAILS = FAILS + 1
3441 IF SGN(-3) <> -1 OR SGN(0) <> 0 OR SGN(2) <> 1 THEN PRINT "SGN failed" : FAILS = FAILS + 1
3442 IF CINT(2.4) <> 2 OR CINT(-2.6) <> -3 THEN PRINT "CINT failed" : FAILS = FAILS + 1
3443 X = 5 : Y = 7 : SWAP X, Y : IF X <> 7 OR Y <> 5 THEN PRINT "SWAP failed" : FAILS = FAILS + 1
3444 RANDOMIZE 9 : A# = RND : RANDOMIZE 9 : IF RND <> A# THEN PRINT "RANDOMIZE failed" : FAILS = FAILS + 1
3445 ON ERROR GOTO 3525 : ERROR 12
3446 IF E <> 3445 THEN PRINT "ERL failed" : FAILS = FAILS + 1
3447 ON ERROR GOTO 0
3448 GOSUB 3540
3449 GOSUB 3800 : GOSUB 4000 : GOSUB 4100 : GOSUB 4400 : GOSUB 4800
3450 GOTO 3530
3460 R = R + 1 : RETURN
3470 IF K <= 1 THEN RETURN
3480 F = F * K : K = K - 1 : GOSUB 3470 : RETURN
3490 T = T + 1 : RETURN
3500 T = T + 10 : RETURN
3510 PRINT "ON GOTO wrong target" : FAILS = FAILS + 1 : GOTO 3530
3520 GOTO 360
3525 E = ERL : RESUME 3446
3530 IF FAILS THEN PRINT "FLOW failed" ELSE PRINT "FLOW passed"
3535 END
3540 REM Arithmetic edge cases (shifts, RND signs, signed zero)
3550 X = 305419896
3560 IF (X << 0) <> X OR (X >> 0) <> X THEN PRINT "positive zero shift failed" : FAILS = FAILS + 1
3570 X = -305419896
3580 IF (X << 0) <> X OR (X >> 0) <> X THEN PRINT "negative zero shift failed" : FAILS = FAILS + 1
3590 IF (1 << 1) <> 2 OR (2 >> 1) <> 1 OR (-2 >> 1) <> -1 THEN PRINT "one bit shift failed" : FAILS = FAILS + 1
3600 X = -2147483647 - 1 : IF (1 << 31) <> X OR (X >> 31) <> -1 THEN PRINT "31 bit shift failed" : FAILS = FAILS + 1
3610 IF (1 << 32) <> 0 OR (-1 >> 32) <> 0 THEN PRINT "32 bit shift failed" : FAILS = FAILS + 1
3620 RESTORE 3750 : FOR J = 1 TO 4 : READ N
3630 RANDOMIZE 9 : A = RND%(1) : RANDOMIZE 9 : IF RND%(N) <> A THEN PRINT "RND% positive arg failed:"; N : FAILS = FAILS + 1
3640 RANDOMIZE 9 : A# = RND(1) : RANDOMIZE 9 : IF RND(N) <> A# THEN PRINT "RND positive arg failed:"; N : FAILS = FAILS + 1
3650 NEXT J
3660 RANDOMIZE 9 : A = RND%(1) : IF RND%(0) <> A THEN PRINT "RND% zero arg failed" : FAILS = FAILS + 1
3670 RANDOMIZE 9 : A# = RND(1) : IF RND(0) <> A# THEN PRINT "RND zero arg failed" : FAILS = FAILS + 1
3680 A = RND%(-32768) : B = RND%(1) : IF RND%(-32768) <> A THEN PRINT "RND% negative arg failed" : FAILS = FAILS + 1
3690 A# = RND(-65536) : B# = RND(1) : IF RND(-65536) <> A# THEN PRINT "RND negative arg failed" : FAILS = FAILS + 1
3700 Z# = CVD(STRING$(7,0) + CHR$(128))
3710 IF SGN(Z#) <> 0 OR SGN(-Z#) <> 0 THEN PRINT "SGN signed zero failed" : FAILS = FAILS + 1
3711 E = 0 : ON ERROR GOTO 3730 : X = 7 \ Z%
3712 IF E <> 11 THEN PRINT "\ by zero failed:"; E : FAILS = FAILS + 1
3713 E = 0 : ON ERROR GOTO 3740 : X = 7 MOD Z%
3714 IF E <> 11 THEN PRINT "MOD by zero failed:"; E : FAILS = FAILS + 1
3715 ON ERROR GOTO 0
3720 RETURN
3730 E = ERR : RESUME 3712
3740 E = ERR : RESUME 3714
3750 DATA 32768, 65535, 98304, 2147483647
3800 REM RESUME line
3810 ON ERROR GOTO 3990
3820 N = 0 : T = 0 : GOSUB 3985 : T = T + 1
3830 IF N <> 1 OR T <> 2 THEN PRINT "RESUME line in GOSUB failed:"; N; T : FAILS = FAILS + 1
3840 N = 0 : E = 0 : RESUME 3850
3850 IF N <> 1 OR E <> 20 THEN PRINT "RESUME without error failed:"; N; E : FAILS = FAILS + 1
3860 ON ERROR GOTO 0 : RETURN
3985 ERROR 11 : T = 9 : RETURN
3987 T = T + 1 : RETURN
3990 N = N + 1 : E = ERR : IF E = 11 THEN RESUME 3987
3995 RESUME 3850
4000 REM DEF redefinition
4010 DEF RDF(X) = X + 1
4020 GOSUB 4080
4030 DEF RDF(X) = X + 2
4040 DEF RDF(X) = X + 3
4050 GOSUB 4080 : IF R <> 6 THEN PRINT "DEF redefinition failed:"; R : FAILS = FAILS + 1
4060 IF RDF(5) <> 8 THEN PRINT "DEF new definition failed" : FAILS = FAILS + 1
4070 RETURN
4080 R = RDF(5) : RETURN
4100 REM DEF blocks
4110 DEF SGN3(X)
4120 IF X < 0 THEN RETURN -1 ELSE IF X = 0 THEN RETURN 0
4130 RETURN 1
4140 IF SGN3(-5) <> -1 OR SGN3(0) <> 0 OR SGN3(7) <> 1 THEN PRINT "IF RETURN failed" : FAILS = FAILS + 1
4150 DEF ROOT(V)
4160 FOR Q = 1 TO 9 : IF Q * Q = V THEN RETURN Q
4170 NEXT
4180 RETURN 0
4190 IF ROOT(49) <> 7 OR ROOT(50) <> 0 THEN PRINT "RETURN in FOR failed" : FAILS = FAILS + 1
4200 DEF ADDT(N)
4210 T = T + N
4220 RETURN 0
4230 DEF BUMP
4240 R = 0 : GOSUB 3460 : ON R GOSUB 4350 : GOSUB 4350
4250 RETURN 0
4260 DEF KEEP$(A$)
4270 K$ = A$ + "!"
4280 RETURN K$
4290 DEF HALF#(X#)
4300 H# = X# / 2
4310 RETURN H#
4320 T = 0 : ADDT(5) : ADDT(T * 2) : BUMP : KEEP$("OK") : HALF#(5)
4330 IF T <> 115 OR R <> 1 OR K$ <> "OK!" OR H# <> 2.5 THEN PRINT "call as command failed:"; T : FAILS = FAILS + 1
4340 RETURN
4350 T = T + 50 : RETURN
4400 REM LOCAL
4410 DEF SUMSQ(N)
4420 LOCAL I, S
4430 FOR I = 1 TO N : S = S + I * I : NEXT
4440 RETURN S
4450 I = 77 : S = 5
4460 IF SUMSQ(3) <> 14 OR SUMSQ(4) <> 30 OR I <> 77 OR S <> 5 THEN PRINT "LOCAL long failed" : FAILS = FAILS + 1
4470 DEF REV$(A$)
4480 LOCAL R$, J
4490 FOR J = LEN(A$) TO 1 STEP -1 : R$ = R$ + MID$(A$, J, 1) : NEXT
4500 RETURN R$
4510 R$ = "KEEP" : J = 3 : A$ = STRING$(90, "A")
4520 FOR Z = 1 TO 40 : IF REV$(A$ + "B") <> "B" + A$ THEN Z = 99
4530 NEXT
4540 IF Z <> 41 OR REV$("ABC") <> "CBA" OR R$ <> "KEEP" OR J <> 3 THEN PRINT "LOCAL string failed" : FAILS = FAILS + 1
4550 DEF AVG#(A#, B#)
4560 LOCAL T#, F#
4570 T# = A# + B# : FOR F# = 0.5 TO 1.5 : T# = T# + F# : NEXT
4580 RETURN (T# - 2) / 2
4590 T# = 9 : IF AVG#(1, 2) <> 1.5 OR T# <> 9 THEN PRINT "LOCAL double failed" : FAILS = FAILS + 1
4600 DEF CNT
4610 LOCAL C, C$ : LOCAL G$
4620 C = C + 1 : C$ = "AB" : G$ = "L" + STR$(C)
4630 SWAP G$, W$
4640 RETURN C + LEN(G$) + LEN(C$)
4650 DEF OUTER(N)
4660 LOCAL K
4670 K = N * 2
4680 RETURN K + SUMSQ(N) + CNT + K
4690 W$ = "WW" : IF OUTER(3) <> 31 OR W$ <> "L 1" THEN PRINT "LOCAL nesting failed:"; W$ : FAILS = FAILS + 1
4700 RETURN
4800 REM recursion
4810 DEF PT(A, A$) = A + LEN(A$)
4820 DEF FIB#(N#)
4830 IF N# < 2 THEN RETURN N#
4840 RETURN FIB#(N# - 1) + FIB#(N# - 2)
4850 DEF RV$(A$)
4860 IF LEN(A$) < 2 THEN RETURN A$
4870 RETURN RV$(MID$(A$, 2)) + LEFT$(A$, 1)
4880 DEF TREE(N)
4890 LOCAL I, T
4900 IF N = 0 THEN RETURN 1
4910 FOR I = 1 TO 3 : T = T + TREE(N - 1) : NEXT
4920 RETURN T + I
4930 IF PT(2,"XYZ") <> 5 OR FIB#(6) <> 8 OR RV$("ABC") <> "CBA" OR TREE(3) <> 79 THEN PRINT "recursion failed" : FAILS = FAILS + 1
4940 DEF DEEP(N)
4950 RETURN DEEP(N)
4960 E = 0 : ON ERROR GOTO 4990 : X = DEEP(1)
4970 ON ERROR GOTO 0 : IF E <> 7 THEN PRINT "recursion limit failed" : FAILS = FAILS + 1
4980 RETURN
4990 E = ERR : RESUME 4970
