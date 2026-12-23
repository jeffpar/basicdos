#
# Builds FCOPY.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
fcopy.exe: fcopy.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 fcopy.c
	link fcopy,fcopy,fcopy.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym fcopy.map
	del fcopy.obj
	del fcopy.map
