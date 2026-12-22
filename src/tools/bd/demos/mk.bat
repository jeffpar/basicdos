	@ECHO OFF
	REM Usage: MK
	REM Builds the C demos (HELLO and SUCKS, in TOOLS\DEMOS on
	REM BASICDOS-20MB), each with the makefile in its folder.  If one
	REM fails, MK still builds the other, and ERRORLEVEL is 1.
	REM If the tools aren't in PATH$ (eg, after booting a diskette),
	REM add ..\BIN, using CURDIR$ there for its full path.
	D$ = CURDIR$ : T = INSTR(UCASE$(PATH$), "\TOOLS\BIN") = 0
	IF T THEN CD ..\BIN : PATH$ = PATH$ + ";" + CURDIR$ : CD D$
	FOR I = 1 TO 2
	READ N$
	CD N$
	MAKE MAKEFILE
	IF ERRORLEVEL THEN E = 1
	CD D$
	NEXT
	IF E THEN PRINT "MK failed" : END 1
	DATA HELLO, SUCKS
