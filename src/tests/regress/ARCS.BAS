	REM ARCS.BAS: tests DIR, COPY, TYPE, and LOAD of archives, which run
	REM ARCHIVE.COM, DIR /V, COPY to new archives, and DIR, COPY, and LOAD
	REM of a disk image.
	REM ARCS.ZIP and ARCS.ARC have copies of one text file, each stored or
	REM compressed with a different method (its name says which; SHRINK2 is
	REM PKZIP 0.92's), and PKZIP 1.02 and ARC 5.12 can extract them all.
	FAILS = 0
	V$ = " "
	DIR ARCS.ZIP\ /S > ARCS.TMP
	IF ERRORLEVEL THEN DEL ARCS.TMP : PRINT "ARCS skipped (unable to run ARCHIVE)" : END
	M$ = "DIR /S" : W = 8 : GOSUB 100
	IF L$ <> "       8 total      14,064 bytes total" THEN PRINT "DIR totals failed" : FAILS = FAILS + 1
	DIR ARCS.ZIP\*.TXT > ARCS.TMP
	M$ = "DIR root" : W = 7 : GOSUB 100
	DIR ARCS.ZIP\S*.TXT > ARCS.TMP
	M$ = "DIR wildcard" : W = 2 : GOSUB 100
	DIR ARCS.ZIP\*.TXT /S /V > ARCS.TMP
	V$ = " 98045851"
	M$ = "DIR /S/V" : W = 8 : GOSUB 100
	DIR ARCS.ZIP\IMPLODE.TXT /V > ARCS.TMP
	V$ = "        (868) 98045851 10-01-89"
	M$ = "DIR compressed size" : W = 1 : GOSUB 100
	V$ = " 98045851"
	F$ = "ARCS.ARC\"
	DIR F$/V > ARCS.TMP
	M$ = "DIR variable" : W = 8 : GOSUB 100
	DIR ARCS.ZIP\ /S /N /R /F > ARCS.TMP
	OPEN "ARCS.TMP" FOR INPUT AS #1
	LINE INPUT #1, A$
	WHILE NOT EOF(1) : B$ = L$ : LINE INPUT #1, L$ : WEND
	CLOSE #1
	IF RIGHT$(A$, 19) <> "\ARCS.ZIP\STORE.TXT" OR RIGHT$(B$, 16) <> "\SUB\SHRINK2.TXT" THEN PRINT "DIR sort failed" : FAILS = FAILS + 1
	IF L$ <> "       8 total      14,064 bytes total" THEN PRINT "DIR /F totals failed" : FAILS = FAILS + 1
	DIR ARCS.BAS\
	IF ERRORLEVEL = 0 THEN PRINT "DIR bad archive failed" : FAILS = FAILS + 1
	COPY ARCS.ZIP\ ARCT /S
	IF ERRORLEVEL THEN PRINT "COPY /S failed" : FAILS = FAILS + 1
	COPY ARCS.ARC\ ARCT
	IF ERRORLEVEL THEN PRINT "COPY failed" : FAILS = FAILS + 1
	COPY ARCS.ZIP\SUB\SHRINK2.TXT ARCT\ONE.TXT
	IF ERRORLEVEL THEN PRINT "COPY file failed" : FAILS = FAILS + 1
	DIR ARCT /S /V > ARCS.TMP
	M$ = "DIR /V" : W = 17 : GOSUB 100
	REM Compress ARCT's files into new archives, which DIR /V checks
	COPY ARCT ARCN.ZIP\ /S
	IF ERRORLEVEL THEN PRINT "COPY to ZIP failed" : FAILS = FAILS + 1
	COPY ARCT\*.TXT ARCN.ARC\
	IF ERRORLEVEL THEN PRINT "COPY to ARC failed" : FAILS = FAILS + 1
	COPY ARCT\ONE.TXT ARCN.ARC\
	IF ERRORLEVEL THEN PRINT "COPY replace failed" : FAILS = FAILS + 1
	COPY ARCT\ONE.TXT ARCN.ARC\SUB\
	IF ERRORLEVEL = 0 THEN PRINT "COPY ARC directory failed" : FAILS = FAILS + 1
	DIR ARCN.ZIP\ /S /V > ARCS.TMP
	M$ = "DIR new ZIP" : W = 17 : GOSUB 100
	DIR ARCN.ARC\ /V > ARCS.TMP
	M$ = "DIR new ARC" : W = 16 : GOSUB 100
	DIR ARCN.ZIP\STORE.TXT /V > ARCS.TMP
	V$ = "       (1008) 98045851"
	M$ = "DIR shrunk size" : W = 1 : GOSUB 100
	DIR ARCN.ARC\STORE.TXT /V > ARCS.TMP
	V$ = "        (947) 98045851"
	M$ = "DIR crunched size" : W = 1 : GOSUB 100
	REM Make a disk image (with FORMAT, and MOUNT on the VDISK drive D:),
	REM whose output also checks that FORMAT can read the system volume
	REM while a file on it (ARCS.TMP) is open for writing
	FORMAT ARCN.IMG 160 > ARCS.TMP
	IF ERRORLEVEL THEN PRINT "FORMAT image failed" : FAILS = FAILS + 1
	MOUNT D: ARCN.IMG
	IF ERRORLEVEL THEN PRINT "ARCS image skipped (no VDISK drive D:)" ELSE GOSUB 300
	DEL ARCN.IMG
	GOSUB 400
	DEL ARCN.ZIP
	DEL ARCN.ARC
	REM TYPE's output must match, too
	TYPE ARCS.ZIP\IMPLODE.TXT > ARCS.TMP
	F$ = "ARCS.TMP" : GOSUB 200
	TYPE ARCS.ARC\CRUNCH8.TXT > ARCS.TMP
	IF ERRORLEVEL THEN PRINT "TYPE failed" : FAILS = FAILS + 1
	GOSUB 200
	TYPE ARCS.ZIP\NONE.TXT > ARCS.TMP
	IF ERRORLEVEL = 0 THEN PRINT "TYPE missing file failed" : FAILS = FAILS + 1
	DEL ARCS.TMP
	REM Every copy must match ARCT\STORE.TXT, which is deleted last
	READ F$
	WHILE F$ <> ""
	F$ = "ARCT\" + F$ : GOSUB 200
	DEL F$
	READ F$
	WEND
	DEL ARCT\STORE.TXT
	RD ARCT\SUB
	RD ARCT
	IF ERRORLEVEL THEN PRINT "RD failed" : FAILS = FAILS + 1
	IF FAILS THEN PRINT "ARCS failed" ELSE PRINT "ARCS passed"
	END
	DATA "SHRINK.TXT", "REDUCE1.TXT", "REDUCE2.TXT", "REDUCE3.TXT"
	DATA "REDUCE4.TXT", "IMPLODE.TXT", "SUB\SHRINK2.TXT", "ONE.TXT"
	DATA "STORE1.TXT", "STORE2.TXT", "PACK3.TXT", "SQUEEZE4.TXT"
	DATA "CRUNCH5.TXT", "CRUNCH6.TXT", "CRUNCH7.TXT", "CRUNCH8.TXT"
	DATA ""
	REM Count the files (all 1758 bytes) listed in ARCS.TMP whose lines
	REM contain V$ (eg, a CRC); W is how many there should be.  L$ is
	REM the last line (the grand totals, with /S)
100	N = 0
	OPEN "ARCS.TMP" FOR INPUT AS #1
	WHILE NOT EOF(1)
	LINE INPUT #1, L$
	IF MID$(L$, 10, 14) = "TXT       1758" AND INSTR(L$, V$) THEN N = N + 1
	WEND
	CLOSE #1
	IF N <> W THEN PRINT M$; " failed:"; N; "files" : FAILS = FAILS + 1
	RETURN
	REM Compare F$ with ARCT\STORE.TXT
200	OPEN F$ FOR INPUT AS #1
	OPEN "ARCT\STORE.TXT" FOR INPUT AS #2
	D = LOF(1) <> LOF(2)
	WHILE NOT (D OR EOF(1))
	LINE INPUT #1, A$
	LINE INPUT #2, B$
	D = A$ <> B$
	WEND
	CLOSE
	IF D THEN PRINT F$; " failed" : FAILS = FAILS + 1
	RETURN
	REM Copy ARCT's files to drive D:, and then check them in its image
300	COPY ARCT D:\ /S > ARCS.TMP
	IF ERRORLEVEL THEN PRINT "COPY to D: failed" : FAILS = FAILS + 1
	MOUNT D: /D
	V$ = " 98045851"
	DIR ARCN.IMG\ /S /V > ARCS.TMP
	M$ = "DIR image" : W = 17 : GOSUB 100
	COPY ARCN.IMG\SUB\SHRINK2.TXT ARCT\IMAGE.TXT
	F$ = "ARCT\IMAGE.TXT" : GOSUB 200
	DEL F$
	A$ = "ARCN.IMG\SUB\SHRINK2.TXT" : GOSUB 500
	COPY ARCT\ONE.TXT ARCN.IMG\
	IF ERRORLEVEL = 0 THEN PRINT "COPY into image failed" : FAILS = FAILS + 1
	REM Change ONE.TXT's size in the image to 4000000001, to check that DIR
	REM can list a file that has more clusters than fit in 16 bits
	OPEN "ARCN.IMG" FOR RANDOM AS #1 LEN = 32
	FIELD #1, 11 AS N$, 17 AS X$, 4 AS Z$
	FOR I = 1 TO 200
	GET #1, I
	IF N$ = "ONE     TXT" THEN LSET Z$ = MKL$(-294967295) : PUT #1, I
	NEXT
	CLOSE #1
	MOUNT D: ARCN.IMG
	DIR D:\ONE.TXT > ARCS.TMP
	DIR D:\ONE.TXT /F >> ARCS.TMP
	MOUNT D: /D
	N = 0
	OPEN "ARCS.TMP" FOR INPUT AS #1
	WHILE NOT EOF(1)
	LINE INPUT #1, L$
	IF LEFT$(L$, 23) = "ONE      TXT 4000000001" OR INSTR(L$, " 4,000,000,001 bytes") THEN N = N + 1
	WEND
	CLOSE #1
	IF N <> 3 THEN PRINT "DIR large file failed" : FAILS = FAILS + 1
	RETURN
	REM Test LOAD, including a tokenized program (LET A=26 and PRINT A)
	REM with a CTRL-Z in it (26), and more data after it than a pipe can
	REM hold, which LOAD must find without an extension
400	A$ = "ARCS.ZIP\IMPLODE.TXT" : GOSUB 500
	A$ = "ARCS.ARC\CRUNCH8.TXT" : GOSUB 500
	F$ = "ARCT\TOKENS.BAS"
	OPEN F$ FOR OUTPUT AS #1
	PRINT #1, CHR$(255); MKI$(1); MKI$(10); CHR$(136); " A"; CHR$(231); CHR$(15); CHR$(26); CHR$(0);
	PRINT #1, MKI$(1); MKI$(20); CHR$(145); " A"; CHR$(0); MKI$(0);
	FOR I = 1 TO 4 : PRINT #1, STRING$(250, 26); : NEXT
	CLOSE #1
	COPY F$ ARCN.ZIP\
	DEL F$
	REM A LOAD that fails must leave the program alone
	OPEN "ARCS.TMP" FOR OUTPUT AS #1
	PRINT #1, "LOAD ARCN.ZIP\TOKENS"
	PRINT #1, "LOAD ARCN.ZIP\NONE"
	PRINT #1, "IF ERRORLEVEL THEN SAVE ARCT\LOAD.TXT"
	PRINT #1, "EXIT"
	CLOSE #1
	COMMAND < ARCS.TMP > ARCT\LOAD.OUT
	OPEN "ARCT\LOAD.TXT" FOR INPUT AS #1
	LINE INPUT #1, A$
	LINE INPUT #1, B$
	CLOSE #1
	IF A$ <> "10 LET A=26" OR B$ <> "20 PRINT A" THEN PRINT "LOAD tokens failed" : FAILS = FAILS + 1
	DEL ARCT\LOAD.TXT
	REM A program with a line over 255 characters can't be run, but LOAD
	REM loads the rest of it
	F$ = "ARCT\LONG.BAS"
	OPEN F$ FOR OUTPUT AS #1
	PRINT #1, "10 REM "; STRING$(250, "X")
	PRINT #1, "20 PRINT A"
	CLOSE #1
	ARCT\LONG.BAS
	IF ERRORLEVEL = 0 THEN PRINT "long line run failed" : FAILS = FAILS + 1
	COPY F$ ARCN.ZIP\
	DEL F$
	OPEN "ARCS.TMP" FOR OUTPUT AS #1
	PRINT #1, "LOAD ARCN.ZIP\LONG"
	PRINT #1, "IF ERRORLEVEL THEN SAVE ARCT\LOAD.TXT"
	PRINT #1, "EXIT"
	CLOSE #1
	COMMAND < ARCS.TMP > ARCT\LOAD.OUT
	OPEN "ARCT\LOAD.TXT" FOR INPUT AS #1
	IF LOF(1) <> 269 THEN PRINT "LOAD long line failed" : FAILS = FAILS + 1
	CLOSE #1
	DEL ARCT\LOAD.TXT
	DEL ARCT\LOAD.OUT
	RETURN
	REM LOAD A$ (a copy of ARCT\STORE.TXT) and check it.  LOAD can't be
	REM used in a program, so another COMMAND loads it, and then saves it
500	OPEN "ARCS.TMP" FOR OUTPUT AS #1
	PRINT #1, "LOAD "; A$
	PRINT #1, "SAVE ARCT\LOAD.TXT"
	PRINT #1, "EXIT"
	CLOSE #1
	COMMAND < ARCS.TMP > ARCT\LOAD.OUT
	F$ = "ARCT\LOAD.TXT" : GOSUB 200
	DEL F$
	DEL ARCT\LOAD.OUT
	RETURN
