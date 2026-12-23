#
# Builds ALLOC.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
alloc.exe: alloc.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 alloc.c
	link alloc,alloc,alloc.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym alloc.map
	del alloc.obj
	del alloc.map
