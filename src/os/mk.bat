	@ECHO OFF
	REM Usage: MK [FINAL or DEBUG] [CLEAN] (the default is the mode of the
	REM BASIC-DOS that's running, which DOS function 30h returns in CL, so
	REM a hard disk with DEBUG binaries builds DEBUG ones; CLEAN deletes
	REM everything in each OBJ folder for a clean build).
	REM Builds BASIC-DOS on BASIC-DOS (eg, in SRC on BASICDOS-20MB).
	REM NOTE: MAKE can't tell when the mode changes, so use CLEAN to
	REM rebuild everything in a new mode.  ERRORLEVEL is 1 if MK fails
	REM (E saves it, since a command that works, like CD, resets it).
	M$ = UCASE$(ARG$(1))
	DOS &H3000 : IF M$ = "" AND (DOS(2) AND 1) THEN M$ = "DEBUG"
	IF M$ = "" THEN M$ = "FINAL"
	IF M$ <> "FINAL" AND M$ <> "DEBUG" THEN 200
	C$ = UCASE$(ARG$(2))
	IF C$ <> "" AND C$ <> "CLEAN" THEN 200
	REM If the tools aren't in PATH$ (eg, after booting a diskette),
	REM add ..\TOOLS\BIN, using CURDIR$ there for its full path.
	D$ = CURDIR$ : T = INSTR(UCASE$(PATH$), "\TOOLS\BIN") = 0
	IF T THEN T = EXISTS("..\TOOLS\BIN\MAKE.EXE")
	IF T THEN CD ..\TOOLS\BIN : PATH$ = PATH$ + ";" + CURDIR$ : CD D$
	CD BOOT : GOSUB 300
	IF E = 0 THEN OBJ\WBOOT OBJ\BOOT1.COM OBJ\BOOT2.COM /N : E = ERRORLEVEL
	IF E = 0 THEN CD ..\DEV : GOSUB 300 : CD ..
	IF E = 0 THEN CD DD\DBG : GOSUB 300 : CD ..
	IF E = 0 THEN CD TCP : GOSUB 300 : CD ..
	IF E = 0 THEN CD SMB : GOSUB 300 : CD ..
	IF E = 0 THEN CD NE2000 : GOSUB 300 : CD ..
	IF E = 0 THEN CD E100 : GOSUB 300 : CD ..
	IF E = 0 THEN CD RTL8139 : GOSUB 300 : CD ..
	IF E = 0 THEN CD VDISK : GOSUB 300 : CD ..\..
	IF E = 0 THEN CD DOS : GOSUB 300 : CD ..
	IF E = 0 THEN CD DOS32 : GOSUB 300 : CD ..
	IF E = 0 THEN CD CMD : GOSUB 300 : CD ..
	IF E = 0 THEN CD UTIL\MISC : GOSUB 300 : CD ..
	IF E = 0 THEN CD MSDOS : GOSUB 300 : CD ..
	IF E = 0 THEN CD VI : GOSUB 300 : CD ..
	IF E = 0 THEN CD V86 : GOSUB 300 : CD ..
	IF E = 0 THEN CD SERVER : GOSUB 300 : CD ..
	IF E = 0 THEN CD ARC : GOSUB 300 : CD ..\..
	IF E = 0 THEN CD DLL\OS2 : GOSUB 300 : CD ..
	IF E = 0 THEN CD GFX : GOSUB 300 : CD ..\..
	IF E = 0 THEN CD SM : GOSUB 300
	CD ..
	IF E THEN PRINT "MK failed" : END 1
	END
200	PRINT "Usage: MK [FINAL or DEBUG] [CLEAN]"
	END 1
300	IF NOT EXISTS("OBJ") THEN MD OBJ
	IF C$ = "CLEAN" THEN GOSUB 400
	IF M$ = "DEBUG" THEN MAKE REL=DEBUG MAKEFILE : GOTO 310
	MAKE REL=FINAL MAKEFILE
310	E = ERRORLEVEL
	RETURN
400	T$ = ".OBJ.COM.OVL.EXE.DLL.SYS.MAP.SYM.LST.BIN"
	FOR I = 1 TO LEN(T$) STEP 4
	F$ = "OBJ\*" + MID$(T$,I,4)
	IF EXISTS(F$) THEN DEL F$
	NEXT
	RETURN
