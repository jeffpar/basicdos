#
# Builds HELLO.EXE, a 16-bit OS/2 program that runs on OS/2 1.x and 2.x and,
# in protected mode, on BASIC-DOS.
#
# Run "MAKE MAKEFILE" in this folder, with TOOLS\BIN in PATH$, on BASIC-DOS
# (or run MK in the folder above, to build all the OS/2 demos).  The steps are
# the same for every demo:
#
#   1. CL compiles it (/c means compile only, since CL would run LINK).  /AL
#      selects the large memory model, whose pointers are all far pointers,
#      which is what OS/2's functions take; /G2 generates 80286 code, since
#      any machine that runs OS/2 has at least that; /Gs omits stack checks,
#      which SETVEC's exception handler requires; /Zl omits the name of a
#      default library, since CL's own is for BASIC-DOS programs; and /I
#      names the folder with OS/2's include files, so that nothing comes from
#      TOOLS\INC itself.
#
#   2. LINK links it with OS/2's C library in ..\..\..\LIB\OS2 (the trailing
#      "\" makes it a folder to search): LLIBC, LLIBCP (the part that's for
#      protected mode), and LIBH (its helper functions), and DOSCALLS.LIB,
#      which turns each call to an OS/2 function into a reference to an
#      ordinal in DOSCALLS.DLL.  ..\OS2.DEF makes it an OS/2 program, and
#      /map lists its public symbols in a map file.
#
#   3. MAPSYM makes a symbol file (HELLO.SYM) from the map file, for DEBUG.
#
hello.exe: hello.c ..\os2.def
	cl /c /AL /G2 /Gs /Zl /I..\..\..\inc\os2 hello.c
	link hello,hello,hello.map/map,..\..\..\lib\os2\+llibc+llibcp+libh+doscalls,..\os2.def;
	mapsym hello.map
	del hello.obj
	del hello.map
