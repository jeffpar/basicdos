#
# Builds QHTYPE.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
qhtype.exe: qhtype.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 qhtype.c
	link qhtype,qhtype,qhtype.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym qhtype.map
	del qhtype.obj
	del qhtype.map
