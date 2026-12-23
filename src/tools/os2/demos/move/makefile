#
# Builds MOVE.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
move.exe: move.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 move.c
	link move,move,move.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym move.map
	del move.obj
	del move.map
