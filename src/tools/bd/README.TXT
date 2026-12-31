BASIC-DOS Versions
==================

On a BASIC-DOS hard disk, MASM, MASM5, MAKE, LINK, EXEMOD, MAPSYM, EXE2BIN,
and the C compiler (CL, C1, C2, and C3) in TOOLS\BIN are BASIC-DOS versions of
the original DOS tools (see DOS.TXT) that run in protected mode, too; their
banners end in "BD" (eg, "Version 5.10BD").  The C libraries in TOOLS\LIB are
BASIC-DOS versions as well.  For the details, and for how to build C programs,
see README.md in the src/tools/bd folder of the BASIC-DOS repository
(https://github.com/jeffpar/basicdos), and the sample in TOOLS\DEMOS\HELLO.

BDC.EXE in TOOLS\BIN isn't one of the original tools: it's a small, fast C
compiler written for BASIC-DOS, with its source in TOOLS\BDC.  Its object
files link with the Microsoft C libraries, as the makefiles in
TOOLS\DEMOS\HELLO and SUCKS show (MAKEFILE builds each program with both
16-bit compilers, and MAKE32 with the 386 C compiler, which needs an 80286
or later to build, and an 80386 to run; MK in TOOLS\DEMOS runs them all,
skipping MAKE32 on an 8088, and builds MBROT, which has only a Microsoft C
version).  "MAKE MAKE32" in TOOLS\BDC
builds a 32-bit BDC with the 386 C compiler and copies it to
TOOLS\BIN\BDC.EXE, replacing the 16-bit one; it compiles the same object
files, but it runs only on an 80386 in protected mode.

STUB.EXE in TOOLS\BIN isn't one of the original tools either: it copies an
NE program, replacing the MZ stub that LINK gave it with the BASIC-DOS NE
loader stub, so that the copy runs in real mode, too, like the BASIC-DOS
versions above:

    STUB HELLO.NE HELLO.EXE

The stub loads only NE programs whose segments are FIXED, as LINK builds C
programs with definitions files like those in TOOLS\DEMOS\HELLO (STUB doesn't
check).  It can't load any libraries that a program imports, so the program
must not call them in real mode: MBROT, in TOOLS\DEMOS\MBROT, draws with
GFX.DLL (see GFX.H in TOOLS\INC) in protected mode, and with the console
driver (or the BIOS, on another DOS) in real mode.  STUB is itself a C program
built that way, with its source in TOOLS\STUB: STUB.C, and NESTUB.ASM, the
stub's code, which STUB.EXE holds as a far data segment.  "MAKE MAKEFILE"
there builds it with Microsoft C, MASM, and LINK, and then uses the STUB.EXE
in TOOLS\BIN to add the stub to the new one.

The makefiles in TOOLS\BDC and TOOLS\DEMOS put what they build in subfolders:
BIN for Microsoft C, BDC for BDC, and BIN32 for the 386 C compiler, each of
which has the .DEF files for the programs built there.
