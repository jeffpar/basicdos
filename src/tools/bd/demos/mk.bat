	@ECHO OFF
	REM Usage: MK
	REM Builds the C demos (HELLO, SUCKS, and MBROT, in TOOLS\DEMOS on
	REM BASICDOS-20MB), each with the makefiles in its folder: MAKEFILE
	REM and, on an 80286 or later, any MAKE32 (the 386 C compiler needs
	REM one; DOS function 30h returns the processor's type in bits 6-7
	REM of CL).  ERRORLEVEL is 1 if MK fails.
	REM If the tools aren't in PATH$ (eg, after booting a diskette),
	REM add ..\BIN, using CURDIR$ there for its full path.
	D$ = CURDIR$ : T = INSTR(UCASE$(PATH$), "\TOOLS\BIN") = 0
	IF T THEN CD ..\BIN : PATH$ = PATH$ + ";" + CURDIR$ : CD D$
	DOS &H3000 : C = DOS(2) AND 128
	FOR I = 1 TO 3
	READ N$, M
	CD N$
	MAKE MAKEFILE
	E = ERRORLEVEL
	IF E = 0 AND C AND M THEN MAKE MAKE32 : E = ERRORLEVEL
	CD D$
	IF E THEN PRINT "MK failed" : END 1
	NEXT
	REM Each folder's name, and -1 if it has a MAKE32
	DATA HELLO, -1, SUCKS, -1, MBROT, 0
