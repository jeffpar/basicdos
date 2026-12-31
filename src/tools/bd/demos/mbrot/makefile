#
# Builds BIN\MBROT.EXE with Microsoft C 5.10; it runs in protected mode and
# real mode.
#
# Run "MAKE MAKEFILE" in this folder, with TOOLS\BIN in PATH$, or MK in the
# DEMOS folder, which builds HELLO and SUCKS, too.  See HELLO's makefile for
# what each step does.
#
# Unlike HELLO, it has no BDC version, since BDC has no floating point, and no
# MAKE32, since a 32-bit program can't call GFX.DLL, which does its drawing in
# protected mode.  BIN\MBROT.DEF imports the functions that it calls there
# (see GFX.H in TOOLS\INC); in real mode, where the stub can't load a library,
# it never calls them, and uses the console's drawing entry (or the BIOS)
# instead.
#
# ITER.ASM has its inner loops, for MASM (/MX because C's names are
# case-sensitive).
#
# DEFS selects MBROT.C's BASIC-DOS code; without it, MBROT.C is the original
# program, from 1986.  To build that instead, delete BIN\MBROT.OBJ, and run
# "MAKE DEFS=/DORIGINAL MAKEFILE" (any other definition replaces BASICDOS).  It
# uses only the BIOS, so it needs real mode (eg, CPU=8088 in BDSYS).
#
DEFS=/DBASICDOS

bin\iter.obj: iter.asm
	masm /mx iter,bin\iter;

bin\mbrot.obj: mbrot.c ..\..\inc\gfx.h
	cl /c /FPa $(DEFS) /I..\..\inc /Fobin\mbrot.obj mbrot.c

bin\mbrot.exe: bin\mbrot.obj bin\iter.obj bin\mbrot.def
	link bin\mbrot+bin\iter,bin\mbrot.ne,bin\mbrot.map/map,..\..\lib\,bin\mbrot.def
	stub bin\mbrot.ne bin\mbrot.exe
	cd bin
	mapsym mbrot.map
	cd ..
