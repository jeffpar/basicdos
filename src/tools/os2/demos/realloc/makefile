#
# Builds REALLOC.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
realloc.exe: realloc.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 realloc.c
	link realloc,realloc,nul,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	del realloc.obj
