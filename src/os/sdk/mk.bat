	@ECHO OFF
	REM Usage: MK [FINAL or DEBUG] [CLEAN] (the default is the mode of the
	REM BASIC-DOS that's running, which DOS function 30h returns in CL, so
	REM a hard disk with DEBUG binaries builds DEBUG ones; CLEAN deletes
	REM the programs, and any files that a failed build left, for a clean
	REM build).
	REM Builds the SDK programs (MEM32.EXE, FIND16.EXE, and FIND32.EXE) on
	REM BASIC-DOS (in SRC\SDK on BASICDOS-20MB), in protected mode.
	REM NOTE: MAKE can't tell when the mode changes, so use CLEAN to
	REM rebuild everything in a new mode.  ERRORLEVEL is 1 if MK fails.
	M$ = UCASE$(ARG$(1))
	DOS &H3000 : IF M$ = "" AND (DOS(2) AND 1) THEN M$ = "DEBUG"
	IF M$ = "" THEN M$ = "FINAL"
	IF M$ <> "FINAL" AND M$ <> "DEBUG" THEN 200
	C$ = UCASE$(ARG$(2))
	IF C$ <> "" AND C$ <> "CLEAN" THEN 200
	REM If the tools aren't in PATH$ (eg, after booting a diskette),
	REM add ..\..\TOOLS\BIN, using CURDIR$ there for its full path.
	D$ = CURDIR$ : T = INSTR(UCASE$(PATH$), "\TOOLS\BIN") = 0
	IF T THEN T = EXISTS("..\..\TOOLS\BIN\MAKE.EXE")
	IF T THEN CD ..\..\TOOLS\BIN : PATH$ = PATH$ + ";" + CURDIR$ : CD D$
	IF C$ = "CLEAN" THEN GOSUB 300
	IF M$ = "DEBUG" THEN MAKE REL=DEBUG MAKEFILE : GOTO 100
	MAKE REL=FINAL MAKEFILE
100	IF ERRORLEVEL THEN PRINT "MK failed" : END 1
	END
200	PRINT "Usage: MK [FINAL or DEBUG] [CLEAN]"
	END 1
300	T$ = ".EXE.OBJ.STB.MAP.SYM"
	FOR I = 1 TO LEN(T$) STEP 4
	F$ = "*" + MID$(T$,I,4)
	IF EXISTS(F$) THEN DEL F$
	NEXT
	RETURN
