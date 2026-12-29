	' WEB.BAS: browses the web (as it was)
	'
	'   WEB [/D:date] [[http://]host[:port][/path]]
	'
	' Gets a web page through the TCP device (as FETCH does), and displays
	' it as text, a screenful at a time, with a number before each link
	' (eg, [1]).  At the prompt below each screenful, ENTER displays the
	' next, - the previous, a link's number or an address goes to that
	' page, B goes back to the last page, and Q quits.  /D:yyyy[-mm[-dd]]
	' asks for pages as they were on that date, with an Accept-Datetime
	' header (RFC 7089), which the network's gateway answers with the
	' Internet Archive's nearest capture of any host's page (see
	' tools/net/gateway.js).  If the output isn't a console, the page and a
	' list of its links are displayed, and WEB ends.  Options start with
	' the switch char (W$).
	'
	' A response is read into S$ as it arrives (at most 255 bytes at a
	' time), its headers first (HM = 1 until they end), and then its body:
	' text (T$) is added to the line being built (O$) a word at a time,
	' wrapped to fit the console's width (WD), and tags end lines or
	' paragraphs, start links (whose addresses are in L$, NK of them), and
	' so on.  The page's lines are in P$ (NL of them), and the addresses of
	' the pages displayed are in H$ (HN of them), the last being the
	' current page's.  Until the first page is displayed (F = 0), a failure
	' ends WEB, with its error number; after that, it's displayed with the
	' prompt.
	'
	DEFINT A-Z
	DIM P$(1000), L$(500), H$(20)
	DOS &H3700 : W$ = CHR$(DOS(3) AND 255)
	C$ = CHR$(13) + CHR$(10) : G$ = CHR$(9) + CHR$(10) + CHR$(13)
	' Entities have the codes of their characters in ISO 8859-1, which X$
	' translates to the PC's characters (from 160 on)
	E$ = " amp38 lt60 gt62 quot34 apos39 nbsp160 copy169 reg174 deg176 middot183 laquo171 raquo187"
	E$ = E$ + " frac12189 cent162 pound163 yen165 eacute233 egrave232 aacute225 agrave224 ccedil231"
	E$ = E$ + " ntilde241 ouml246 uuml252 auml228 szlig223 mdash151 ndash150 bull149 "
	Y$ = "FFAD9B9C3F9D7C152263A6AEAA2D522DF8F1FD3327E614FA2C31A7AFACAB3FA8"
	Y$ = Y$ + "414141418E8F9280459045454949494944A54F4F4F4F99784F5555559A593FE1"
	Y$ = Y$ + "85A08361848691878A8288898DA18C8B3FA495A2936F94F66F97A39681793F98"
	FOR I = 1 TO 191 STEP 2
	X$ = X$ + CHR$(VAL("&H" + MID$(Y$, I, 2)))
	NEXT
	I = 1 : A$ = ARG$(1)
	WHILE A$ <> ""
	IF UCASE$(LEFT$(A$, 3)) = W$ + "D:" AND D$ = "" THEN GOSUB 800 : GOTO 2
	' Any other option (or a second date), or a second address, is an error
	IF LEFT$(A$, 1) = W$ OR U$ <> "" THEN GOTO 990
	U$ = A$
2	I = I + 1 : A$ = ARG$(I)
	WEND
	' Pages fit the console (C columns by R rows), and output that isn't to
	' a console (which doesn't support IOCTL &HD1) gets the whole page
	' (R = 0)
	C = 80
	ON ERROR GOTO 910
	DOS &H44D1, 1 : C = DOS(3) AND 255 : R = DOS(3) \ 256
4	ON ERROR GOTO 900
	WD = C - 1
	IF U$ <> "" THEN 10
	IF R = 0 THEN MS$ = "Missing address" : GOTO 990
	GOTO 30
10	' Load the page at U$ (A$ without any http:// or https://), from host
	' HO$ at port PO$, whose path is PA$ (and whose full address is AD$)
	A$ = U$ : K = INSTR(A$, "://")
	IF K = 5 OR K = 6 THEN A$ = MID$(A$, K + 3)
	K = INSTR(A$, "/") : IF K = 0 THEN K = LEN(A$) + 1
	HO$ = LEFT$(A$, K - 1) : PA$ = MID$(A$, K)
	IF PA$ = "" THEN PA$ = "/"
	PO$ = "80" : K = INSTR(HO$, ":")
	IF K THEN PO$ = MID$(HO$, K + 1) : HO$ = LEFT$(HO$, K - 1)
	' A missing host or an invalid port (eg, from "ftp://") is an error
	IF HO$ = "" OR VAL(PO$) < 1 OR VAL(PO$) > 65535 THEN 920
	AD$ = "http://" + HO$ : IF PO$ <> "80" THEN AD$ = AD$ + ":" + PO$
	AD$ = AD$ + PA$ : S$ = "" : HM = 1 : ST = 0 : CL$ = "" : M$ = "" : TY$ = ""
	IF R THEN PRINT "Loading "; AD$
	OPEN "TCP:" + HO$ + ":" + PO$ AS #1
	PRINT #1, "GET "; PA$; " HTTP/1.0"; C$; "Host: "; HO$; C$; D$; C$;
20	IF EOF(1) THEN 25
	N = 255 - LEN(S$) : IF N > LOC(1) THEN N = LOC(1)
	S$ = S$ + INPUT$(N, #1)
	IF HM = 0 THEN 22
	GOSUB 200 : IF HM THEN 20
	' The headers have ended, so check the status code (eg, 200 in
	' "HTTP/1.0 200 OK") and the type (any text, but HTML is formatted)
	IF ST < 200 OR ST > 299 THEN 930
	IF TY$ <> "" AND UCASE$(LEFT$(TY$, 5)) <> "TEXT/" THEN 940
	PM = INSTR(UCASE$(TY$), "TEXT/HTML") = 0 : GOSUB 150
22	GOSUB 300 : GOTO 20
25	CLOSE
	IF HM THEN IF ST THEN 930 ELSE 950
	IF Z = 0 AND LEFT$(S$, 1) <> "<" THEN T$ = S$ : GOSUB 400
	GOSUB 610
	' The page goes on the history (H$), unless it came from there (BK)
	IF BK THEN HN = HN - 1 : GOTO 28
	IF HN < 20 THEN 27
	FOR I = 1 TO 19
	H$(I) = H$(I + 1)
	NEXT
	HN = 19
27	HN = HN + 1 : H$(HN) = U$
28	TP = 1
	IF R THEN 30
	FOR I = 1 TO NL
	PRINT P$(I)
	NEXT
	IF NK THEN PRINT : PRINT "Links:"
	FOR I = 1 TO NK
	V$ = L$(I) : GOSUB 700 : IF V$ = "" THEN V$ = L$(I)
	PRINT "["; MID$(STR$(I), 2); "] "; V$
	NEXT
	END
30	' Display the page from line TP, and the prompt (after any message,
	' MS$)
	CLS : F = 1 : BK = 0
	FOR I = TP TO TP + R - 2
	IF I <= NL THEN PRINT P$(I)
	NEXT
	IF MS$ <> "" THEN PRINT MS$; " "; : MS$ = ""
	I = TP + R - 2 : IF I > NL THEN I = NL
	PRINT MID$(STR$(I), 2); "/"; MID$(STR$(NL), 2); " #,URL,-,B,Q? ";
	LINE INPUT A$
	IF A$ = "" AND TP + R - 1 <= NL THEN TP = TP + R - 1
	IF A$ = "-" THEN TP = TP - R + 1 : IF TP < 1 THEN TP = 1
	IF A$ = "" OR A$ = "-" THEN 30
	K$ = UCASE$(A$)
	IF K$ = "Q" THEN END
	IF K$ = "B" THEN IF HN > 1 THEN U$ = H$(HN - 1) : BK = 1 : GOTO 10 ELSE 30
	' A number is a link's (which goes to that page, if it's a web page)
	K = VAL(A$) : U$ = A$
	IF K = 0 OR MID$(STR$(K), 2) <> A$ THEN 10
	IF K > NK THEN 30
	V$ = L$(K) : GOSUB 700 : U$ = V$
	IF V$ <> "" THEN 10
	MS$ = "Unable to find " + L$(K) : GOTO 30
150	' Begin the page, with its address (B$, which links are relative to, as
	' the gateway gave it if it's a capture of another page) and the date
	' of its capture
	NL = 0 : NK = 0 : O$ = "" : SP = 0 : Z = 0 : PR = PM : B$ = AD$
	IF CL$ <> "" THEN B$ = CL$
	IF LCASE$(LEFT$(B$, 8)) = "https://" THEN B$ = "http://" + MID$(B$, 9)
	IF INSTR(8, B$, "/") = 0 THEN B$ = B$ + "/"
	A$ = B$ : IF M$ <> "" THEN A$ = A$ + " (" + MID$(M$, 6, 11) + ")"
	GOSUB 450 : GOTO 600
200	' Process each complete header line in S$ (the first is the status
	' line, SL$); a line too long to keep is ignored
	K = INSTR(S$, C$)
	IF K = 0 THEN IF LEN(S$) = 255 THEN S$ = ""
	IF K = 0 THEN RETURN
	A$ = LEFT$(S$, K - 1) : S$ = MID$(S$, K + 2)
	IF A$ = "" THEN HM = 0 : RETURN
	IF ST THEN 210
	' A response without a status line has no headers, either
	IF LEFT$(A$, 5) <> "HTTP/" THEN HM = 0 : RETURN
	SL$ = A$ : ST = VAL(MID$(A$, INSTR(A$, " "))) : GOTO 200
210	K$ = UCASE$(LEFT$(A$, 17))
	IF K$ = "CONTENT-LOCATION:" THEN CL$ = MID$(A$, 19)
	IF K$ = "MEMENTO-DATETIME:" THEN M$ = MID$(A$, 19)
	IF LEFT$(K$, 13) = "CONTENT-TYPE:" THEN TY$ = MID$(A$, 15)
	GOTO 200
300	' Process S$: text and tags, or text being skipped (Z = 1 to the end of
	' a tag too long for S$, 2 to the end of a comment, or 3 to the end of
	' a script or style, whose end tag is K$)
	IF PM THEN T$ = S$ : S$ = "" : GOTO 400
	IF Z = 0 THEN 320
	IF Z = 1 THEN K = INSTR(S$, ">") : J = 1
	IF Z = 2 THEN K = INSTR(S$, "-->") : J = 3
	IF Z = 3 THEN K = INSTR(LCASE$(S$), K$) : J = 0
	IF K THEN S$ = MID$(S$, K + J) : Z = 0 : GOTO 320
	' Keep only what could be the start of the end
	S$ = RIGHT$(S$, 8) : RETURN
320	' Add the text up to the next tag, except an entity that the next read
	' may complete
	K = INSTR(S$, "<")
	IF K = 0 THEN K = LEN(S$) + 1 : A$ = RIGHT$(S$, 9) : J = INSTR(A$, "&")
	IF K > LEN(S$) THEN IF J THEN IF INSTR(J, A$, ";") = 0 THEN K = K - LEN(A$) + J - 1
	IF K > 1 THEN T$ = LEFT$(S$, K - 1) : S$ = MID$(S$, K) : GOSUB 400
	IF LEFT$(S$, 1) <> "<" OR LEN(S$) < 4 THEN RETURN
	IF LEFT$(S$, 4) = "<!--" THEN S$ = MID$(S$, 5) : Z = 2 : GOTO 300
	' A "<" that doesn't start a tag (eg, in "a < b") is text
	IF INSTR("/!ABCDEFGHIJKLMNOPQRSTUVWXYZ", UCASE$(MID$(S$, 2, 1))) = 0 THEN 330
	K = INSTR(S$, ">")
	IF K = 0 THEN IF LEN(S$) < 255 THEN RETURN
	' A tag too long for S$ is processed as far as it goes (stopping at
	' 254, since MID$ can't start past 255), and the rest of it is skipped
	IF K = 0 THEN K = 254 : Z = 1
	A$ = MID$(S$, 2, K - 2) : S$ = MID$(S$, K + 1)
	GOSUB 500 : GOTO 300
330	T$ = "<" : S$ = MID$(S$, 2) : GOSUB 400 : GOTO 320
400	' Add text T$ to the page (unless it's plain text, after replacing its
	' entities), as words separated by whitespace, or as preformatted text
	IF PM THEN 440
	GOSUB 470
	IF PR THEN 440
	GOSUB 460
410	IF T$ = "" THEN RETURN
	IF LEFT$(T$, 1) = " " THEN SP = 1 : T$ = MID$(T$, 2) : GOTO 410
	K = INSTR(T$, " ") : IF K = 0 THEN K = LEN(T$) + 1
	A$ = LEFT$(T$, K - 1) : T$ = MID$(T$, K)
	IF O$ = "" THEN SP = 0
	IF LEN(O$) + SP + LEN(A$) > WD THEN GOSUB 610
	IF SP THEN O$ = O$ + " "
	SP = 0 : GOSUB 450 : GOTO 410
440	' Preformatted text keeps its spaces and line breaks, and its tabs stop
	' every 8 columns
	IF T$ = "" THEN RETURN
	K = LEN(T$) + 1
	FOR I = 1 TO 3
	J = INSTR(T$, MID$(G$, I, 1)) : IF J THEN IF J < K THEN K = J
	NEXT
	A$ = LEFT$(T$, K - 1) : GOSUB 450
	IF K > LEN(T$) THEN RETURN
	J = ASC(MID$(T$, K)) : T$ = MID$(T$, K + 1)
	IF J = 9 THEN A$ = SPACE$(8 - (LEN(O$) MOD 8)) : GOSUB 450
	IF J = 10 THEN GOSUB 615
	GOTO 440
450	' Append A$ to the line, storing the line each time it's full
	X = WD - LEN(O$) : O$ = O$ + LEFT$(A$, X) : A$ = MID$(A$, X + 1)
	IF A$ = "" THEN RETURN
	GOSUB 615 : GOTO 450
460	' Change each tab, LF, or CR in T$ to a space
	FOR I = 1 TO 3
	Y$ = MID$(G$, I, 1) : K = INSTR(T$, Y$)
	WHILE K
	MID$(T$, K, 1) = " " : K = INSTR(K, T$, Y$)
	WEND
	NEXT
	RETURN
470	' Replace each entity in T$ (eg, &amp; or &#38;) with its character (or
	' a "?" if the PC doesn't have it); 145-151 are Windows' quotes and
	' dashes
	K = 0
475	K = INSTR(K + 1, T$, "&") : IF K = 0 THEN RETURN
	J = INSTR(K, T$, ";") : IF J = 0 OR J - K > 8 THEN 475
	Y$ = MID$(T$, K + 1, J - K - 1) : X = 0
	IF LEFT$(Y$, 1) = "#" THEN IF LEN(Y$) < 6 THEN X = VAL(MID$(Y$, 2))
	I = INSTR(E$, " " + Y$) : IF I THEN X = VAL(MID$(E$, I + LEN(Y$) + 1, 3))
	IF X = 0 THEN 475
	Y$ = "?"
	IF X > 31 AND X < 127 THEN Y$ = CHR$(X)
	IF X > 144 AND X < 152 THEN Y$ = MID$("''" + CHR$(34) + CHR$(34) + "*--", X - 144, 1)
	IF X > 159 AND X < 256 THEN Y$ = MID$(X$, X - 159, 1)
	IF X = 169 THEN Y$ = "(c)"
	IF X = 174 THEN Y$ = "(R)"
	T$ = LEFT$(T$, K - 1) + Y$ + MID$(T$, J + 1) : K = K + LEN(Y$) - 1
	GOTO 475
500	' Process a tag (A$, eg, "A HREF=x" or "/A"), whose name is N$ (with a
	' space on each side), and which is an end tag if E is set
	E = LEFT$(A$, 1) = "/" : IF E THEN A$ = MID$(A$, 2)
	T$ = A$ : GOSUB 460 : A$ = T$
	K = INSTR(A$, " ") : IF K = 0 THEN K = LEN(A$) + 1
	N$ = " " + LCASE$(LEFT$(A$, K - 1)) + " "
	IF RIGHT$(N$, 2) = "/ " THEN N$ = LEFT$(N$, LEN(N$) - 2) + " "
	' Some tags begin and end paragraphs, and others, lines
	IF INSTR(" p h1 h2 h3 h4 h5 h6 ul ol dl table title blockquote pre center form hr ", N$) THEN GOSUB 600
	IF INSTR(" br li tr dt dd div option address ", N$) THEN GOSUB 610
	IF N$ = " td " OR N$ = " th " THEN SP = 1
	IF E THEN IF N$ = " pre " THEN PR = PM
	IF E THEN RETURN
	IF N$ = " pre " THEN PR = 1
	IF N$ = " li " THEN A$ = "* " : GOSUB 450
	IF N$ = " hr " THEN A$ = STRING$(WD, "-") : GOSUB 450 : GOSUB 600
	IF N$ = " script " OR N$ = " style " THEN Z = 3 : K$ = "</" + MID$(N$, 2, LEN(N$) - 2)
	IF N$ = " img " THEN X$ = " alt=" : GOSUB 550 : IF V$ <> "" THEN T$ = "[" + V$ + "]" : GOSUB 400
	' A link's number goes before its text (or for an image map's area, its
	' alt text)
	IF N$ <> " a " AND N$ <> " area " OR NK = 500 THEN RETURN
	X$ = " href=" : GOSUB 550 : IF V$ = "" THEN RETURN
	T$ = V$ : GOSUB 470 : NK = NK + 1 : L$(NK) = T$
	T$ = "[" + MID$(STR$(NK), 2) + "]"
	IF N$ = " area " THEN X$ = " alt=" : GOSUB 550 : T$ = T$ + LEFT$(V$, 60) + " "
	GOTO 400
550	' Get the value (V$) of tag A$'s attribute X$ (eg, " href=")
	V$ = "" : K = INSTR(LCASE$(A$), X$) : IF K = 0 THEN RETURN
	V$ = MID$(A$, K + LEN(X$)) : Y$ = LEFT$(V$, 1)
	IF Y$ = CHR$(34) OR Y$ = "'" THEN V$ = MID$(V$, 2) ELSE Y$ = " "
	K = INSTR(V$, Y$) : IF K THEN V$ = LEFT$(V$, K - 1)
	RETURN
600	' End a paragraph: end the line, and add a blank line (unless there is
	' one already, or no line at all)
	GOSUB 610 : IF NL THEN IF P$(NL) <> "" THEN GOSUB 615
	RETURN
610	' End the line (unless it's empty)
	IF O$ = "" THEN RETURN
615	' Store the line, unless the page is full (whose last line says so)
	IF NL < 999 THEN NL = NL + 1 : P$(NL) = O$ ELSE NL = 1000 : P$(NL) = "(Page too long)"
	O$ = "" : SP = 0 : RETURN
700	' Make link V$ a web page's full address (or "" if it isn't one), using
	' the page's address (B$, eg, "http://host/dir/page.html"), whose host
	' ends at K and whose directory ends at the end of A$
	K = INSTR(V$, "#") : IF K THEN V$ = LEFT$(V$, K - 1)
	IF V$ = "" THEN V$ = B$ : RETURN
	A$ = LCASE$(LEFT$(V$, 8))
	IF LEFT$(A$, 7) = "http://" THEN RETURN
	IF A$ = "https://" THEN V$ = "http://" + MID$(V$, 9) : RETURN
	IF LEFT$(V$, 2) = "//" THEN V$ = "http:" + V$ : RETURN
	' Any other scheme (eg, mailto: or ftp:) isn't a web page
	K = INSTR(V$, ":") : IF K THEN IF K < INSTR(V$ + "/", "/") THEN V$ = "" : RETURN
	K = INSTR(8, B$, "/")
	IF LEFT$(V$, 1) = "/" THEN V$ = LEFT$(B$, K - 1) + V$ : RETURN
	A$ = B$ : GOSUB 750
720	IF LEFT$(V$, 2) = "./" THEN V$ = MID$(V$, 3) : GOTO 720
	IF LEFT$(V$, 3) <> "../" THEN V$ = A$ + V$ : RETURN
	V$ = MID$(V$, 4) : IF LEN(A$) > K THEN A$ = LEFT$(A$, LEN(A$) - 1) : GOSUB 750
	GOTO 720
750	' Remove what follows A$'s last "/" (at K or after)
	J = K
760	X = INSTR(J + 1, A$, "/") : IF X THEN J = X : GOTO 760
	A$ = LEFT$(A$, J) : RETURN
800	' Make the Accept-Datetime header (D$) for /D:yyyy[-mm[-dd]] (A$), with
	' its day of the week (from Sakamoto's method)
	MS$ = "Invalid date: " + MID$(A$, 4)
	Y$ = MID$(A$, 4) : K = LEN(Y$) : Y = VAL(LEFT$(Y$, 4)) : M = 1 : D = 1
	IF K <> 4 AND K <> 7 AND K <> 10 THEN 990
	IF K > 4 THEN M = VAL(MID$(Y$, 6, 2)) : IF MID$(Y$, 5, 1) <> "-" THEN 990
	IF K > 7 THEN D = VAL(MID$(Y$, 9, 2)) : IF MID$(Y$, 8, 1) <> "-" THEN 990
	IF Y < 1900 OR M < 1 OR M > 12 OR D < 1 OR D > 31 THEN 990
	MS$ = ""
	K = Y : IF M < 3 THEN K = K - 1
	K = (K + K \ 4 - K \ 100 + K \ 400 + VAL(MID$("032503514624", M, 1)) + D) MOD 7
	D$ = "Accept-Datetime: " + MID$("SunMonTueWedThuFriSat", K * 3 + 1, 3) + ", " + RIGHT$(STR$(100 + D), 2)
	D$ = D$ + " " + MID$("JanFebMarAprMayJunJulAugSepOctNovDec", M * 3 - 2, 3) + STR$(Y) + " 00:00:00 GMT" + C$
	RETURN
900	' Report a runtime error, whose number (ERR) is the exit code, unless a
	' page has been displayed
	CLOSE : X = ERR
	MS$ = "Unable to fetch " + U$
	IF X = 24 THEN MS$ = "Device timeout" ' BERR_TIMEOUT
	IF X = 61 THEN MS$ = "Disk full" ' BERR_DISKFULL
	IF X = 68 THEN MS$ = "Unable to connect to " + HO$ ' BERR_NODEVICE
	IF F THEN RESUME 30
	GOTO 980
910	RESUME 4
920	' An invalid address
	IF F = 0 THEN MS$ = "Invalid address: " + U$ : GOTO 990
	MS$ = "Unable to find " + U$ : GOTO 30
930	' A failed request (eg, "404 Not Found")
	CLOSE
	X = 1 : MS$ = MID$(SL$, INSTR(SL$, " ") + 1)
	IF ST = 404 THEN X = 53 : MS$ = "Unable to find " + U$ ' BERR_NOFILE
	IF F THEN 30
	GOTO 980
940	' A page that isn't text (eg, an image)
	CLOSE
	X = 1 : MS$ = "Unable to display " + U$
	IF F THEN 30
	GOTO 980
950	X = 1 : MS$ = "No response from " + HO$
	IF F THEN 30
980	' Display MS$ on STDERR (since STDOUT may be redirected), and end with
	' exit code X
	MS$ = MS$ + CHR$(13) + CHR$(10) : DOS &H4000, 2, LEN(MS$), MS$
	END X
990	X = 80 ' BERR_USAGE
	IF MS$ = "" THEN MS$ = "Invalid argument: " + A$ : IF LEFT$(A$, 1) = W$ THEN MS$ = "Invalid switch: " + A$
	GOTO 980
