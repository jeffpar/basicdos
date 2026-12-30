	' MBROT.BAS: graphs the Mandelbrot set, in the best mode available: SCREEN
	' 18 (640x480) on a VGA, 16 (640x350) or 14 (640x200) on an EGA, all with
	' 16 colors, or 1 (320x200, 4 colors) on a CGA, or in a window
	'
	'   MBROT [/X:x] [/Y:y] [/W:width] [/P:percent] [/R:ratio] [/M:limit]
	'         [/J:n]
	'
	' This is a BASIC version of MBROT.C (see TOOLS\DEMOS\MBROT on the hard
	' disk), with the same defaults, except for the limit.
	'
	' The graph's center is U and V, W is its width, and R its height as a
	' fraction of W.  P is the percentage of the screen it uses, M is the
	' most iterations of a point, and K is how many iterations each color
	' spans.  H and L are its columns and rows, and G and O the first ones.
	' SCREEN F has A columns, B rows, and F1 colors besides black.
	'
	' If the points are far enough apart (Z is true), X, Y, and everything
	' computed from them are integers, in units of 1/4096, which are much
	' faster than the doubles that a smaller graph needs.
	'
	DEFINT A-Z
	DEFDBL P-W
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	U = -.75 : V = 0 : W = 2.5 : P = 100 : R = .7 : M = 100 : K = 1
	I = 1 : A$ = ARG$(1)
	WHILE A$ <> ""
	' Each switch can appear once (S$ has the ones that did), and its value
	' is a number: digits (C), with a minus sign first and one period (D)
	K$ = UCASE$(MID$(A$, 2, 1)) : N = INSTR("XYWPRMJ", K$)
	IF LEFT$(A$, 1) <> W$ OR N = 0 OR MID$(A$, 3, 1) <> ":" THEN GOTO 990
	IF INSTR(S$, K$) THEN GOTO 990
	S$ = S$ + K$ : B$ = MID$(A$, 4) : C = 0 : D = 0
	FOR J = 1 TO LEN(B$)
	E = INSTR("-.0123456789", MID$(B$, J, 1))
	IF E = 0 OR (E = 1 AND J > 1) THEN GOTO 990
	IF E = 2 THEN D = D + 1
	IF E > 2 THEN C = C + 1
	NEXT
	IF C = 0 OR D > 1 THEN GOTO 990
	T = VAL(B$)
	IF N > 2 AND T <= 0 THEN GOTO 990
	IF N > 5 AND (T <> INT(T) OR T > 32767) THEN GOTO 990
	IF N = 1 THEN U = T
	IF N = 2 THEN V = T
	IF N = 3 THEN W = T
	IF N = 4 THEN P = T
	IF N = 5 THEN R = T
	IF N = 6 THEN M = T
	IF N = 7 THEN K = T
	I = I + 1 : A$ = ARG$(I)
	WEND
	IF P < .01 OR P > 100 OR R > 1 THEN GOTO 990
	' A window of the Session Manager has fewer than 80 columns (C, from IOCTL
	' &HD1), and any mode but SCREEN 1 would wait for the entire screen there
	DOS &H44D1, 1 : C = DOS(3) AND 255
	ON ERROR GOTO 900
10	READ F, A, B, F1 : IF C < 80 AND F > 1 THEN GOTO 10
	SCREEN F
	ON ERROR GOTO 0
	S = SQR(P / 100) : H = INT(A * S) : L = INT(B * S)
	G = (A - H) \ 2 : O = (B - L) \ 2
	Z = W / H >= 1 / 512 AND ABS(U) + W / 2 <= 8 AND ABS(V) + W / 2 <= 8
	DIM X(639)
	FOR I = 0 TO H - 1
	X(I) = CINT((U + W * (I / H - .5)) * 4096)
	NEXT
	FOR J = 0 TO L - 1
	Q = V + W * R * (.5 - J / L)
	IF Z THEN Y = CINT(Q * 4096) : D = Y * Y \ 4096
	FOR I = 0 TO H - 1
	IF Z THEN GOSUB 100 ELSE GOSUB 200
	IF N < M THEN PSET (G + I, O + J), (N - 1) \ K MOD F1 + 1
	NEXT
	NEXT
	A$ = INPUT$(1)
	END
100	' Sets N to the iterations of the point at X(I) and Y, or M if it's in
	' the set.  The two largest parts of the set (the disk on the left, and
	' the cardioid) have formulas, so their points need no iterations.
	X = X(I) : N = M
	A = X + 4096
	IF A * A \ 4096 + D < 256 THEN RETURN
	A = X - 1024 : B = A * A \ 4096 + D
	IF B < 8192 THEN IF B * (B + A) \ 1024 < D THEN RETURN
	A = 0 : B = 0 : C = 0 : E = 0 : N = 0
	WHILE C + E < 16384 AND N < M
	B = A * B \ 2048 + Y : A = C - E + X
	C = A * A \ 4096 : E = B * B \ 4096 : N = N + 1
	WEND
	RETURN
200	' Does the same for the point in column I and at Q, with doubles
	T = U + W * (I / H - .5) : N = M
	S = Q * Q
	IF (T + 1) * (T + 1) + S < .0625 THEN RETURN
	PA = (T - .25) * (T - .25) + S
	IF PA * (PA + T - .25) < S / 4 THEN RETURN
	PA = 0 : PB = 0 : PC = 0 : PD = 0 : N = 0
	WHILE PC + PD < 4 AND N < M
	PB = 2 * PA * PB + Q : PA = PC - PD + T
	PC = PA * PA : PD = PB * PB : N = N + 1
	WEND
	RETURN
900	IF F <> 1 THEN RESUME 10
	PRINT "MBROT requires a color display"
	END 5 ' BERR_ILLFUNC
	DATA 18, 640, 480, 15, 16, 640, 350, 15, 14, 640, 200, 15, 1, 320, 200, 3
990	PRINT "Usage: MBROT ["; W$; "option:value]..."
	PRINT "  "; W$; "X:x        center of the graph (-.75)"
	PRINT "  "; W$; "Y:y        (0)"
	PRINT "  "; W$; "W:width    width of the graph (2.5)"
	PRINT "  "; W$; "P:percent  how much of the screen to use (100)"
	PRINT "  "; W$; "R:ratio    height, as a fraction of its width (.7)"
	PRINT "  "; W$; "M:limit    most iterations of a point (100)"
	PRINT "  "; W$; "J:n        iterations for each color (1)"
	END 1
