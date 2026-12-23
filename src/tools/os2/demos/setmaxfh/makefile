#
# Builds SETMAXFH.EXE, a 16-bit OS/2 program.  Run "MAKE MAKEFILE" in this
# folder, with TOOLS\BIN in PATH$ (HELLO's makefile explains each step).
#
setmaxfh.exe: setmaxfh.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 setmaxfh.c
	link setmaxfh,setmaxfh,setmaxfh.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym setmaxfh.map
	del setmaxfh.obj
	del setmaxfh.map
