#
# Builds SUCKS1.EXE and SUCKS2.EXE, two programs that play Ataxx (see
# README.TXT), three times each: in BIN with Microsoft C 5.10, in BDC with
# BDC, the BASIC-DOS C compiler, and in BIN32 with the Microsoft 386 C
# Compiler.  SUCKS2 uses bit boards.
#
# Run "MAKE MAKEFILE" in this folder (TOOLS\DEMOS\SUCKS on a BASIC-DOS hard
# disk), with TOOLS\BIN in PATH$, or MK in the DEMOS folder, which builds
# HELLO, too; see ..\hello\makefile for what the steps do.  CL386 needs an
# 80286 or later; on an 8088, MAKE warns that BIN32's programs weren't built.
#
# The C files are the originals, unchanged.
#
bin\sucks1.obj: sucks1.c
	cl /c /FPa /I..\..\inc /Fobin\sucks1.obj sucks1.c

bin\sucks1.exe: bin\sucks1.obj bin\sucks1.def
	link bin\sucks1,bin\sucks1.ne,bin\sucks1.map/map,..\..\lib\,bin\sucks1.def
	stub bin\sucks1.ne bin\sucks1.exe
	cd bin
	mapsym sucks1.map
	cd ..

bin\sucks2.obj: sucks2.c
	cl /c /FPa /I..\..\inc /Fobin\sucks2.obj sucks2.c

bin\sucks2.exe: bin\sucks2.obj bin\sucks2.def
	link bin\sucks2,bin\sucks2.ne,bin\sucks2.map/map,..\..\lib\,bin\sucks2.def
	stub bin\sucks2.ne bin\sucks2.exe
	cd bin
	mapsym sucks2.map
	cd ..

#
# BDC compiles several times faster than Microsoft C, but its code is larger
# and slower.
#
bdc\sucks1.obj: sucks1.c
	bdc /I..\..\inc /Fobdc\sucks1.obj sucks1.c

bdc\sucks1.exe: bdc\sucks1.obj bdc\sucks1.def
	link bdc\sucks1,bdc\sucks1.ne,bdc\sucks1.map/map,..\..\lib\,bdc\sucks1.def
	stub bdc\sucks1.ne bdc\sucks1.exe
	cd bdc
	mapsym sucks1.map
	cd ..

bdc\sucks2.obj: sucks2.c
	bdc /I..\..\inc /Fobdc\sucks2.obj sucks2.c

bdc\sucks2.exe: bdc\sucks2.obj bdc\sucks2.def
	link bdc\sucks2,bdc\sucks2.ne,bdc\sucks2.map/map,..\..\lib\,bdc\sucks2.def
	stub bdc\sucks2.ne bdc\sucks2.exe
	cd bdc
	mapsym sucks2.map
	cd ..

#
# These are 32-bit programs, which run on an 80386 in protected mode.
#
bin32\sucks1.obj: sucks1.c
	cl386 /c /I..\..\inc32 /Fobin32\sucks1.obj sucks1.c

bin32\sucks1.exe: bin32\sucks1.obj bin32\sucks1.def
	link386 /NOE ..\..\lib32\bdcrt386 bin32\sucks1,bin32\sucks1,bin32\sucks1.map/map,..\..\lib32\,bin32\sucks1.def
	cd bin32
	mapsym32 sucks1.map
	cd ..

bin32\sucks2.obj: sucks2.c
	cl386 /c /I..\..\inc32 /Fobin32\sucks2.obj sucks2.c

bin32\sucks2.exe: bin32\sucks2.obj bin32\sucks2.def
	link386 /NOE ..\..\lib32\bdcrt386 bin32\sucks2,bin32\sucks2,bin32\sucks2.map/map,..\..\lib32\,bin32\sucks2.def
	cd bin32
	mapsym32 sucks2.map
	cd ..
