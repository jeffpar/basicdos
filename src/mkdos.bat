ECHO OFF
REM Use MKDOS FINAL to create a non-debug release
IF "%1"=="quit" QUIT
IF "%1"=="QUIT" QUIT
IF EXIST CLEAN MKCLEAN %1
REM The tools (AUTOEXEC.BAT's PATH has an older version of MASM and C); only
REM STUB comes from BD\BIN, whose other tools are BASIC-DOS versions
PATH D:\TOOLS\DOS\BIN;%PATH%;D:\TOOLS\BD\BIN
CD OS\BOOT
IF "%1"=="" IF EXIST ..\..\MKFINAL MKDOS FINAL ALL
IF "%1"=="" MKDOS DEBUG ALL
IF "%1"=="debug" MKDOS DEBUG ALL
IF "%1"=="DEBUG" MKDOS DEBUG ALL
IF "%1"=="final" MKDOS FINAL ALL
IF "%1"=="FINAL" MKDOS FINAL ALL
CD ..\..
ECHO Usage: MKDOS [DEBUG or FINAL]
