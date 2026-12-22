	@ECHO OFF
	REM Usage: MK
	REM Builds the OS/2 demos (in TOOLS\DEMOS\OS2 on BASICDOS-20MB), each
	REM with the makefile in its folder, in protected mode.  ERRORLEVEL is
	REM 1 if MK fails.
	REM If the tools aren't in PATH$ (eg, after booting a diskette),
	REM add ..\..\BIN, using CURDIR$ there for its full path.
	D$ = CURDIR$ : T = INSTR(UCASE$(PATH$), "\TOOLS\BIN") = 0
	IF T THEN CD ..\..\BIN : PATH$ = PATH$ + ";" + CURDIR$ : CD D$
	FOR I = 1 TO 15
	READ N$
	CD N$
	MAKE MAKEFILE
	E = ERRORLEVEL
	CD D$
	IF E THEN PRINT "MK failed" : END 1
	NEXT
	DATA ALLOC, DATETIME, FCOPY, FILELIST, GETENV, HELLO
	DATA MACHMODE, MOVE, QHTYPE, REALLOC, SETMAXFH, SETVEC
	DATA SIGNAL, SLEEP, VERSION
