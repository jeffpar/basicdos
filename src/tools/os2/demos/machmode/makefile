#
# Builds MACHMODE.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
machmode.exe: machmode.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 machmode.c
	link machmode,machmode,machmode.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym machmode.map
	del machmode.obj
	del machmode.map
