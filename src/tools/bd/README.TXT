BASIC-DOS Versions
==================

On a BASIC-DOS hard disk, MASM, MASM5, MAKE, LINK, EXEMOD, MAPSYM, EXE2BIN,
and the C compiler (CL, C1, C2, and C3) in TOOLS\BIN are BASIC-DOS versions of
the original DOS tools (see DOS.TXT) that run in protected mode, too; their
banners end in "BD" (eg, "Version 5.10BD").  The C libraries in TOOLS\LIB are
BASIC-DOS versions as well.  For the details, and for how to build C programs,
see README.md in the src/tools/bd folder of the BASIC-DOS repository
(https://github.com/jeffpar/basicdos), and the sample in TOOLS\DEMOS\HELLO.

CL386, its passes (C1_386, C2_386, and C3_386), and MASM386 in TOOLS\BIN are
BASIC-DOS versions of the OS/2 tools (see OS2.TXT), too, with two changes
(their banners are unchanged).  CL386 and C1_386 each imported an OS/2
function by name, and the BASIC-DOS program loader knows a library's functions
only by number, so the files name that number instead.  And the DOS stub of
each one, which runs it in real mode, finds the program's file on BASIC-DOS.
LINK386 is the original.  CL386 and its passes need an 80286 or later, and the
programs that they build need an 80386.

BDC.EXE in TOOLS\BIN isn't one of the original tools: it's a small, fast C
compiler written for BASIC-DOS, with its source in TOOLS\BDC.  Its object
files link with the Microsoft C libraries, as "MAKE MAKEBDC" in
TOOLS\DEMOS\HELLO and SUCKS shows (the makefiles there use Microsoft C).
"MAKE MAKE386" in TOOLS\BDC builds a 32-bit BDC with the 386 C compiler and
copies it to TOOLS\BIN\BDC.EXE, replacing the 16-bit one; it compiles the
same object files, but it runs only on an 80386 in protected mode.

STUB.EXE in TOOLS\BIN isn't one of the original tools either: it copies an
NE program, replacing the MZ stub that LINK gave it with the BASIC-DOS NE
loader stub, so that the copy runs in real mode, too, like the BASIC-DOS
versions above:

    STUB HELLO.NE HELLO.EXE

The stub loads only NE programs whose segments are FIXED, with no imports, as
LINK builds C programs with definitions files like those in TOOLS\DEMOS\HELLO
(STUB doesn't check).  STUB is itself a C program built that way, with its
source in TOOLS\STUB: STUB.C, and NESTUB.ASM, the stub's code, which STUB.EXE
holds as a far data segment.  "MAKE MAKEFILE" there builds it with Microsoft
C, MASM, and LINK, and then uses the STUB.EXE in TOOLS\BIN to add the stub to
the new one.

The makefiles in TOOLS\BDC and TOOLS\DEMOS put what they build in subfolders:
MAKEFILE in BIN, MAKEBDC in BDC, and MAKE386 in 386, each of which has the
.DEF files for the programs built there.
