#
# Builds GETENV.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
getenv.exe: getenv.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 getenv.c
	link getenv,getenv,nul,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	del getenv.obj
