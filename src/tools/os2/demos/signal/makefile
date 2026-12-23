#
# Builds SIGNAL.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
signal.exe: signal.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 signal.c
	link signal,signal,signal.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym signal.map
	del signal.obj
	del signal.map
