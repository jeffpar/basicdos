#
# Builds FILELIST.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
filelist.exe: filelist.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 filelist.c
	link filelist,filelist,filelist.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym filelist.map
	del filelist.obj
	del filelist.map
