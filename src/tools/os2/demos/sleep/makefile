#
# Builds SLEEP.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
sleep.exe: sleep.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 sleep.c
	link sleep,sleep,sleep.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym sleep.map
	del sleep.obj
	del sleep.map
