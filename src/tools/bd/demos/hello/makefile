#
# Builds HELLO.EXE twice, with a different C compiler each time, and with
# each version's files in a folder of its own:
#
#   BIN     Microsoft C 5.10; it runs in protected mode and real mode
#   BDC     BDC, the BASIC-DOS C compiler (see TOOLS\BDC); so does this one
#
# MAKE32 builds it a third time, in BIN32, with the Microsoft 386 C Compiler.
#
# Run "MAKE MAKEFILE" in this folder, with TOOLS\BIN in PATH$, or MK in the
# DEMOS folder, which builds SUCKS and MBROT, too, and on an 80286 or later,
# runs HELLO's and SUCKS' MAKE32.
#
# The steps for BIN are:
#
#   1. CL compiles HELLO.C (/c means compile only, since CL would run LINK)
#      to BIN\HELLO.OBJ (/Fo names the object file).  BASIC-DOS has no
#      INCLUDE variable, so /I names the include folder.  /FPa selects the
#      alternate math library, the only floating point that works in
#      protected mode; use it even if a program has none, since it also
#      determines which library the object file asks for (SLIBCA).  For
#      another memory model, add /AM, /AC, or /AL (LINK then uses that
#      model's library: MLIBCA, CLIBCA, or LLIBCA).
#
#   2. LINK links BIN\HELLO.OBJ with the library in ..\..\LIB (the
#      trailing "\" makes it a folder to search), making an NE program, as
#      BIN\HELLO.DEF asks.  That file must have PROTMODE, CODE FIXED, DATA
#      FIXED, STACKSIZE (2048 or more), and HEAPSIZE statements.  The NE file
#      runs in protected mode.
#
#   3. STUB copies BIN\HELLO.NE to BIN\HELLO.EXE with the NE loader stub,
#      which makes it run in real mode, too.
#
#   4. MAPSYM makes a symbol file (BIN\HELLO.SYM, for DEBUG) from the map
#      file that LINK wrote (/map lists the program's public symbols in
#      it); it writes the file in the current directory, hence the CDs.
#
bin\hello.obj: hello.c
	cl /c /FPa /I..\..\inc /Fobin\hello.obj hello.c

bin\hello.exe: bin\hello.obj bin\hello.def
	link bin\hello,bin\hello.ne,bin\hello.map/map,..\..\lib\,bin\hello.def
	stub bin\hello.ne bin\hello.exe
	cd bin
	mapsym hello.map
	cd ..

#
# The steps for BDC are the same.  BDC takes CL's /I and /Fo, but it has no
# floating point, so it needs no /FPa, and it only compiles, so it needs no
# /c.
#
bdc\hello.obj: hello.c
	bdc /I..\..\inc /Fobdc\hello.obj hello.c

bdc\hello.exe: bdc\hello.obj bdc\hello.def
	link bdc\hello,bdc\hello.ne,bdc\hello.map/map,..\..\lib\,bdc\hello.def
	stub bdc\hello.ne bdc\hello.exe
	cd bdc
	mapsym hello.map
	cd ..
