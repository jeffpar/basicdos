BASIC-DOS Build Tools
=====================

This is a collection of DOS-compatible tools used to build BASIC-DOS as well
as programs that run on BASIC-DOS.

Originally, these tools were run on MS-DOS (ie, MS-DOS 3.20) to build all
the BASIC-DOS binaries, but once BASIC-DOS was able to run the same tools, the
BASIC-DOS build process is now run entirely on BASIC-DOS.  You can do the
same on a BASIC-DOS hard disk with the BASIC-DOS sources in C:\SRC; just run
the MK.BAT file in that directory.

Either way, building BASIC-DOS (MKDOS.BAT on MS-DOS, MK.BAT on BASIC-DOS) runs
only MAKE, MASM5, LINK, CL (for SM.EXE), EXE2BIN, EXEMOD (for MSBASIC.EXE), and
MAPSYM, all from this collection: on BASIC-DOS, MK finds their BASIC-DOS
versions in TOOLS\BD, and on MS-DOS, the build disk's AUTOEXEC.BAT puts the
originals (D:\TOOLS\DOS) first in the PATH.

Over time, this collection has expanded to include some tools needed to
build protected-mode binaries, first in assembly (using Microsoft MASM 4.00)
and later in C (using Microsoft C 5.10), and a few vintage DOS tools that
aren't used to build anything (see Vintage DOS Tools, at the end).

Microsoft Macro Assembler Package, Version 4.00 (October 16, 1985)
------------------------------------------------------------------

These files were taken from this package:

    COUNT    ASM      5965  10-16-85   sample program (counts words in a file)
    CREF     EXE     15028  10-16-85   Cross-Reference Utility 4.00
    MAPSYM   EXE     18026  10-16-85   Symbol File Generator 4.00
    MASM     EXE     85566  10-16-85   Macro Assembler 4.00
    README   DOC      7630  10-16-85   Microsoft's release notes
    SYMDEB   EXE     37021  10-16-85   Symbolic Debug Utility 4.00

The package's other programs have been replaced by later versions (see the
C 5.10 and Windows 3.1 DDK sections below): MAKE.EXE (MAKE 4.00, 24300
bytes, 10-16-85), LINK.EXE (LINK 3.05, 43988 bytes), LIB.EXE (Library
Manager 3.02, 28716 bytes), EXEMOD.EXE (4.00, 11034 bytes), and EXEPACK.EXE
(4.00, 10848 bytes).

Building BASIC-DOS uses only MAPSYM from this package (and MASM5, below, in
place of MASM).  The other files are for use with other software: CREF is
an additional development tool, SYMDEB is a debugger (which the BASIC-DOS
Tests diskette has, too), COUNT.ASM is a sample, and README.DOC has
Microsoft's notes about the release.

Microsoft MS-DOS, Version 3.20 (July 7, 1986)
---------------------------------------------

One file was taken from this product:

    EXE2BIN  EXE      3050  07-07-86   EXE to binary (.COM) file converter

EXE2BIN was never part of the MASM package; it came with DOS.  Unlike the
EXE2BINs of DOS 1.x, 2.x, and 3.0x, whose 128-byte stacks are too small for
BASIC-DOS (which runs INT 21h functions on the caller's stack), this one has
a 362-byte stack.  It also insists on running on DOS 3.20 exactly (it follows
its DOS version call with "XCHG AH,AL" and "CMP AX,0314h"), so BASIC-DOS
recognizes that code and reports the version it's looking for; see
DOS_MSC_GETVER in the BASIC-DOS technical reference.  The file is unmodified.

Some of the other tools have small stacks, too (MAPSYM's SP is 80h), but
BASIC-DOS has built itself with them without trouble.

Microsoft C Optimizing Compiler, Version 5.10 (March 7, 1988)
-------------------------------------------------------------

These files were taken from this product's diskettes (SETUP, COMPILER1,
COMPILER2, UTILITIES1, INCLUDE, LIBSM, LIBLC, and LIBFP):

    CL       EXE     31329  03-07-88   C Optimizing Compiler 5.10 (the driver)
    CL       ERR      2276  03-07-88   its error messages
    C1       EXE    114521  03-07-88   its first pass (preprocessor, parser)
    C1       ERR     14393  03-07-88   the first pass's error messages
    C2       EXE    202919  03-07-88   its second pass (code generator)
    C3       EXE    125221  03-07-88   its third pass (optimizer, object file)
    C23      ERR      3272  03-07-88   the other passes' error messages
    EXEMOD   EXE     12336  03-07-88   EXE File Header Utility 4.02
    EXEPACK  EXE     14803  03-07-88   EXE File Compression Utility 4.06
    LIB      EXE     34895  03-07-88   Library Manager 3.11
    MAKE     EXE     23675  03-07-88   Program Maintenance Utility 4.07
    INCLUDE  <DIR>                     its include files (27, and 5 in SYS)
    LIB      <DIR>                     its libraries (9 of them)

CL, C1, C2, and C3 are the C compiler: CL runs the three passes, and then
LINK (unless /c is specified), and each program reads its messages from an
.ERR file, which it finds through the PATH.  These replaced C 4.00's (CL,
C1, C2, and C3 of 06-27-86), and the BASIC-DOS versions in TOOLS\BIN on a
BASIC-DOS hard disk (see BASIC-DOS Versions, below) are made from them.  The
originals build the path of an include file with "/", which BASIC-DOS
doesn't accept in a path; the BASIC-DOS versions use "\".  BASIC-DOS has no
INCLUDE, LIB, or TMP environment variables, so use /I for the include files,
give LINK the libraries' path, and expect temporary files in the current
directory.  CL's /HELP needs the product's CL.HLP, which isn't included.

C 5.10 accepts what C 4.00 doesn't: function definitions that declare their
parameters inside the parentheses, and comments that start with two slashes.

INCLUDE has the compiler's include files, and LIB has its libraries for the
small, medium, compact, and large memory models (S, M, C, and L): the C
libraries (SLIBCR.LIB, etc), the alternate math libraries (SLIBFA.LIB, etc),
and the helper library (LIBH.LIB).  Microsoft's SETUP combined those three
into the one library that an object file asks for (eg, SLIBCA.LIB, for the
small model and /FPa), and the libraries in TOOLS\LIB on a BASIC-DOS hard
disk are that combination, with BASIC-DOS versions of a few modules (see
BASIC-DOS Versions, below); the originals aren't on the disk.  The
floating-point libraries (SLIBFP.LIB, etc), the 8087 emulator (EM.LIB), the
8087 library (87.LIB), and GRAPHICS.LIB aren't included: their floating
point is the emulator's INT 34h through 3Dh instructions, which don't work
in protected mode.  So always compile with /FPa, even a program with no
floating point.

LIB 3.11 replaces the MASM package's LIB 3.02, which can't remove or replace
the modules of these libraries.

MAKE 4.07 replaces the MASM package's MAKE 4.00, which runs every command
through COMMAND /C; MAKE 4.07 runs programs directly, which is faster and
needs less memory (as did C 4.00's MAKE 4.02, which was used until C 5.10
replaced that product here).  It reads the same makefiles, and it prints a
warning (U4000) for each target that doesn't exist yet, as it builds it;
the BASIC-DOS version doesn't print that warning.
EXEMOD 4.02 and EXEPACK 4.06 replace the MASM package's 4.00 versions.

Microsoft OS/2 2.00 Software Development Kit, Pre-Release 2 (June 1, 1990)
--------------------------------------------------------------------------

These files were taken from the kit's first two "SDK LANG" diskettes (their
BIN folders), except for LINK386, which is from the first "SDK TK" diskette
(its OS2BIN folder, where it's the compressed file LINK386.EX@, which the
kit's UNPACK expands), and the include files and library, which are from the
third "SDK LANG" diskette:

    LINK386  EXE    133102  05-30-90   Linear-Executable Linker 1.01.015
    CL386    EXE     42705  06-01-90   386 C Compiler 1.00.075 (the driver)
    CL386    ERR      1465  06-01-90   its error messages
    CL386    MSG      2146  06-01-90   its help text (CL386 /HELP)
    C1_386   EXE    155328  06-01-90   its first pass (preprocessor, parser)
    C1_386   ERR     19951  06-01-90   the first pass's error messages
    C2_386   EXE    256985  06-01-90   its second pass (code generator)
    C3_386   EXE    132172  06-01-90   its third pass (optimizer, object file)
    C23_386  ERR      3260  06-01-90   the other passes' error messages
    MASM386  EXE    125156  06-01-90   Macro Assembler 5.10A.15
    INCLUDE  <DIR>                     its include files (25, and 5 in SYS)
    LIBC     LIB    151469  06-01-90   its C library

LINK386 links 32-bit object files into a "linear executable" (LE) file, of
4K pages and 32-bit fixups, as a paging loader needs.  A definitions file
selects the kind of LE file: EXETYPE OS2 (with NAME) makes a program, and
NAME's WINDOWCOMPAT says what kind of program, which this LINK386 otherwise
warns about.  It gives each of a program's objects (its code, data, and
stack) an address that's a multiple of 64K, where the DDK's LINK386 used
the next 4K; BASIC-DOS loads a program's objects one after another either
way, so a program needs no more memory for it.

CL386 is Microsoft's first C compiler for the 80386, which was never released
as a product: it compiles C to 32-bit code for a flat address space, as 32-bit
object files that LINK386 links.  LINK386, CL386, and CL386's passes are
16-bit OS/2 1.x programs (CL386 and its passes have DOS stubs that run them
on DOS, too; they have been tried on MS-DOS 3.20), and CL386 passes each pass
its options in an environment string (MSC_CMD_FLAGS), and looks for the
passes in the current directory and then in PATH.

On BASIC-DOS, they run in protected mode as the OS/2 programs that they are
(so their banners have no "BD"): the NE loader starts each with OS/2's
registers, and the OS/2 functions that they import are in the libraries in
BD\DLL (DOSCALLS.DLL, KBDCALLS.DLL, MSG.DLL, and NLS.DLL; see the BASIC-DOS
technical reference).

The include files are in TOOLS\INCLUDE\386 (and its SYS folder), and LIBC.LIB
is in TOOLS\LIB\386.  The library is for OS/2 2.0: its startup code expects
OS/2's, and the rest of it calls a few OS/2 2.0 functions, so a program for
BASIC-DOS is linked with BDCRT386.OBJ (in TOOLS\LIB\386, too) first, which
replaces the startup code and makes those functions DOS calls (see
TOOLS\CRT\BDCRT386.ASM, and MAKE386 in TOOLS\DEMOS\HELLO and SUCKS and in
TOOLS\BDC):

    CL386 /c /I\TOOLS\INCLUDE\386 PROG.C
    LINK386 /NOE \TOOLS\LIB\386\BDCRT386 PROG,,NUL,\TOOLS\LIB\386\,PROG.DEF;

The BASIC-DOS repository has images of all 26 of the kit's diskettes, in
tools/os2/2.0/pr2/disks (MSOS2-2.0-PR2-*.img: the system's INSTALL and
DISK1-8, DEBUG1-2, LANG1-6, TOOLKIT1-5, and NET1-4); they're not on the
BASIC-DOS disks.

Microsoft Windows 3.1 Device Development Kit (March 1992)
--------------------------------------------------------

Two files were taken from the DDK's 386\TOOLS folder, which has the tools for
building Windows 386 enhanced mode virtual devices (VxDs):

    MASM5    EXE    111396  01-05-92   Macro Assembler 5.10B
    LINK     EXE    107920  01-05-92   Segmented-Executable Linker 5.01.17

MASM5 assembles 80386 code: .386P sources with 32-bit (USE32) segments, as
32-bit object files for LINK386 (see the previous section).  The DDK has a
LINK386 of its own (1.00.058, 123008 bytes, 01-05-92), which BASIC-DOS used
until the OS/2 SDK's replaced it.

LINK is the DDK's LINK4.EXE, renamed (the DDK's 286\TOOLS folder has the same
file).  It replaced two linkers, the MASM 4.00 package's LINK 3.05 and the
C 4.00 product's LINK4 (Segmented-Executable Linker 5.00.12, 60006 bytes,
07-18-86, from its eighth diskette, "C WINDOWS").  It links MS-DOS programs
to the same bytes as LINK 3.05 (only its map files differ), and it links
"new executable" (NE) programs and libraries, which list each segment's type
(code or data), size, and relocations, as a protected-mode loader needs, from
a module definitions file (eg, TESTS\MISC\PRIMES.DEF).  It also accepts the
32-bit object records that MASM5 writes once a module uses .386, which LINK
3.05 and LINK4 reject.  Its NE files differ from LINK4's: their headers name
Windows as their operating system, unless an EXETYPE statement names another;
the stub it provides, when there's no STUB statement, says only that the
program can't run in DOS mode; and with DOSSEG (eg, in a C program), it
reserves the first 16 bytes of the code segment.  The file is unmodified.

The BASIC-DOS makefiles assemble with MASM5 (ASM=MASM5).  Everything except
BASDOS32, whose modules need MASM5's larger symbol space, still assembles with
MASM 4.00 (run MAKE with ASM=MASM), to the same binaries except for AND, OR,
and XOR with small immediates, which only MASM5 encodes in the shorter
(sign-extended byte) form.  The 80386 instructions in 16-bit code are still
DB bytes (or macros that write them), which MASM 4.00 also assembles.

BASIC-DOS Versions
------------------

Everything above describes the original files.  On a BASIC-DOS hard disk,
MASM, MASM5, MAKE, LINK, EXEMOD, MAPSYM, EXE2BIN, and the C compiler
(CL, C1, C2, and C3) in TOOLS\BIN are BASIC-DOS versions that run in protected
mode, too; their banners end in "BD" (eg, "Version 5.10BD").  The C
libraries in TOOLS\LIB are BASIC-DOS versions as well.  For
the details, and for how to build C programs, see README.md in the
src/tools folder of the BASIC-DOS repository
(https://github.com/jeffpar/basicdos), and the sample in TOOLS\DEMOS\HELLO.

CL386 and C1_386 in TOOLS\BIN are BASIC-DOS versions, too, with one change:
each imported an OS/2 function by name, and the BASIC-DOS program loader
knows a library's functions only by number, so the file names that number
instead (their banners are unchanged).  C2_386, C3_386, and LINK386 are the
originals, as is MASM386, the kit's assembler, which assembles the same
80386 code as MASM5.  All six run on BASIC-DOS in protected mode only, and
they run on any 80286 or later, although the programs they build need an
80386.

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

Vintage DOS Tools
-----------------

These are popular DOS programs of their day, unmodified, for use on BASIC-DOS
(they aren't used to build anything).  Like the build tools, they're in
TOOLS\BIN on a BASIC-DOS hard disk.

PKZIP 1.02 (October 1, 1989), from PKWARE's self-extracting archive:

    PKZ102   EXE    135808             PKWARE's distribution file

which was taken from the sdf.org archive's PCjr collection
(https://discmaster.textfiles.com/file/11833/sdf.org.zip/sdf.org/pub/
computers/pcjr/arc/PKZ102.EXE).  A hard disk has the files in it, rather
than PKZ102.EXE itself:

    PKZIP    EXE     31408  10-01-89   compresses files into a ZIP file
    PKUNZIP  EXE     22022  10-01-89   extracts files from a ZIP file
    ZIP2EXE  EXE      6906  10-01-89   makes a ZIP file self-extracting
    MAKESFX  COM       896  10-01-89   (used by ZIP2EXE)
    PKZIPFIX EXE      8926  07-21-89   repairs a damaged ZIP file
    BIOSFIX  COM       295  10-01-89   saves 80386 registers on INT 15h
    REZIP    ZIP     14592  10-01-89   Thomas Atkinson's REZIP (for 0.9x ZIPs)
    MANUAL   DOC    140355  07-21-89   PKZIP's manual
    WHATSNEW 102      5837  10-01-89   the changes in version 1.02
    APPNOTE  TXT     25662  07-21-89   the ZIP file format
    LICENSE  DOC      8959  07-21-89   PKWARE's licenses
    ORDER    DOC      4607  07-21-89   PKWARE's order form
    DEDICATE DOC       720  07-21-89   PKWARE's dedication
    OMBUDSMN ASP       595  07-21-89   the ASP ombudsman's statement
    README   DOC       873  10-01-89   how to extract PKZ102.EXE

except README.DOC, since TOOLS\BIN has the MASM package's README.DOC.  PKZIP
was shareware: LICENSE.DOC allows clubs and user groups to distribute it,
without a license, when the entire package and its documentation are
included, and no more than a nominal fee is charged; PKWARE's README.DOC asks
that PKZ102.EXE be distributed, rather than the individual files, which is
why the BASIC-DOS repository has PKZ102.EXE (in src/tools/dos, from which a
hard disk's files are extracted).

ARC 5.12 (February 5, 1986), System Enhancement Associates' archive utility:

    ARC      EXE     32512  02-05-86   ARC 5.12

Its banner says "ARC - Archive utility, Version 5.12, created on 02/05/86 at
22:22:01".  It was taken from the Shareware Grab Bag CD-ROM
(https://discmaster.textfiles.com/file/16616/Shareware Grab Bag.iso/014/
arc512.exe), where its name is ARC512.EXE, as SEA distributed it; it's
renamed ARC.EXE (as its usage line, "ARC {amufdxerplvtc}...", expects), but
otherwise unmodified.  The copies on the CAROUSEL and C.A.R.R.S. CD-ROMs and
in PCBOARD3.ZIP are identical (SHA-256 65c8724a09535ef40f7ba571741d4f3f4fd0
2c6c57c4134eedc0bee4f0aa7240).  ARC was shareware, too: SEA's documentation
(for ARC 5.0, which this file came without) grants a license to copy and
distribute it, provided that no fee is charged and ARC is distributed "ONLY
... in its original, unmodified state"; commercial and government use needed
a $35 license.

KA9Q NOS 951123 (November 23, 1995), Phil Karn's TCP/IP package:

    NET      EXE    157989  03-15-02   KA9Q NOS (compressed with PKLITE)

from netexe.zip, the "DOS executable" on Phil Karn's KA9Q NOS page
(https://www.ka9q.net/code/ka9qnos/), whose source (export.zip, for Borland
C++ 3.1) is there, too.  NOS is a complete TCP/IP system for DOS: it runs its
own sessions (eg, FTP and Telnet clients) and servers, and it has drivers
of its own, including SLIP on a COM port, so it needs no other networking
software.  This build is "Compiled for 386/486 CPU" (its banner says so), so
it needs an 80386.  NOS is copyrighted by Phil Karn, whose notice grants free
copying and use to radio amateurs and non-profit educational institutions;
his page offers it "for the diehards, and for historical interest".

For example, NOS can reach the BASIC-DOS network's FTP server
(ftp.bitsavers.org; see the FETCH page of the BASIC-DOS manual) through
SLIP on a COM2 that's connected to the network's gateway directly (eg, with
pc.js --com2; a demo page's COM2 has a modem, which would have to dial the
gateway first), with a startup file (eg, SLIP.NET) like this:

    ip address 10.0.2.15
    attach asy 0x2f8 3 slip sl0 2048 576 115200
    route add default sl0
    domain addserver 10.0.2.3

and then "NET SLIP.NET" and, at its "net>" prompt, "ftp ftp.bitsavers.org".
Its FTP client uses active (PORT) data connections, which the server
supports.  That has been tried on an 80386 in real mode (CPU=8088 in
CONFIG.BD).
