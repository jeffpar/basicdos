#
# Builds SETVEC.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
setvec.exe: setvec.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 setvec.c
	link setvec,setvec,setvec.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym setvec.map
	del setvec.obj
	del setvec.map
