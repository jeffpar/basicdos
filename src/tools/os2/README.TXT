OS/2 Tools and Programs
=======================

These are the OS/2 tools that build 32-bit programs for BASIC-DOS, and the
OS/2 programs that run on BASIC-DOS, and where they came from.  README.TXT
(in TOOLS) describes the rest of the collection.

Microsoft OS/2 2.00 Software Development Kit, Pre-Release 2 (June 1, 1990)
--------------------------------------------------------------------------

These files were taken from the kit's first two "SDK LANG" diskettes (their
BIN folders), except for LINK386, which is from the first "SDK TK" diskette
(its OS2BIN folder, where it's the compressed file LINK386.EX@, which the
kit's UNPACK expands), MAPSYM32, which is from the first "SDK DBG" diskette
(its DEBUG folder, where it's MAPSYM.EXE), and the include files and library,
which are from the third "SDK LANG" diskette:

    LINK386  EXE    133102  05-30-90   Linear-Executable Linker 1.01.015
    MAPSYM32 EXE     38061  06-01-90   Symbol File Generator 5.01
    CL386    EXE     42705  06-01-90   386 C Compiler 1.00.075 (the driver)
    CL386    ERR      1465  06-01-90   its error messages
    CL386    MSG      2146  06-01-90   its help text (CL386 /HELP)
    C1_386   EXE    155328  06-01-90   its first pass (preprocessor, parser)
    C1_386   ERR     19951  06-01-90   the first pass's error messages
    C2_386   EXE    256985  06-01-90   its second pass (code generator)
    C3_386   EXE    132172  06-01-90   its third pass (optimizer, object file)
    C23_386  ERR      3260  06-01-90   the other passes' error messages
    MASM386  EXE    125156  06-01-90   Macro Assembler 5.10A.15
    INC32    <DIR>                     its include files (25, and 5 in SYS)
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
object files that LINK386 links.  MASM386 assembles the same 80386 code as
MASM5 (see DOS.TXT).  LINK386, CL386, and CL386's passes are
16-bit OS/2 1.x programs (CL386 and its passes have DOS stubs that run them
on DOS, too; they have been tried on MS-DOS 3.20), and CL386 passes each pass
its options in an environment string (MSC_CMD_FLAGS), and looks for the
passes in the current directory and then in PATH.

On a BASIC-DOS hard disk, all but LINK386 and MAPSYM32 have two small changes,
so that they run on BASIC-DOS (they still run on OS/2 and MS-DOS, too, and
their sizes and banners are the same).  CL386 and C1_386 each imported an OS/2
function by name, and the BASIC-DOS program loader knows a library's functions
only by number, so the files name that number instead.  And the DOS stub of
each one, which runs it in real mode, finds the program's file on BASIC-DOS.
CL386 and its passes need an 80286 or later, and the programs that they build
need an 80386.

On BASIC-DOS, they run in protected mode as the OS/2 programs that they are
(so their banners have no "BD"): the NE loader starts each with OS/2's
registers, and the OS/2 functions that they import are in the libraries in
BD\DLL (DOSCALLS.DLL, KBDCALLS.DLL, MSG.DLL, and NLS.DLL; see the BASIC-DOS
technical reference).

The include files are in TOOLS\INC32 (and its SYS folder), and LIBC.LIB
is in TOOLS\LIB32.  The library is for OS/2 2.0: its startup code expects
OS/2's, and the rest of it calls a few OS/2 2.0 functions, so a program for
BASIC-DOS is linked with BDCRT386.OBJ (in TOOLS\LIB32, too) first, which
replaces the startup code and makes those functions DOS calls (see
TOOLS\CRT\BDCRT386.ASM, the makefiles in TOOLS\DEMOS\HELLO and SUCKS, and
MAKE386 in TOOLS\BDC):

    CL386 /c /I\TOOLS\INC32 PROG.C
    LINK386 /NOE \TOOLS\LIB32\BDCRT386 PROG,,NUL,\TOOLS\LIB32\,PROG.DEF;

MAPSYM32 is the kit's MAPSYM, renamed, since the MAPSYM in TOOLS\BIN is the
one for LINK's maps (see DOS.TXT).  It makes a symbol file (for DEBUG) from a
map file that LINK386 wrote (with /MAP), as MAPSYM does from LINK's: it reads
maps whose offsets are 32 bits, which MAPSYM 4.00 can't (it also reads LINK's
maps, but BASIC-DOS uses MAPSYM for those).  The file has a 16-bit value for
each symbol, except in a segment with a symbol above 64K, whose values are
all 32 bits.  It writes the file in the current directory:

    LINK386 PROG,,PROG.MAP/MAP,,PROG.DEF;
    MAPSYM32 PROG.MAP

It's a 16-bit OS/2 program with a DOS stub, like CL386, and runs in protected
mode or real mode.  It has the second of those changes only: its DOS stub
finds the program's file on BASIC-DOS, by its new name.

The BASIC-DOS repository has images of all 26 of the kit's diskettes, in
tools/os2/2.0/pr2/disks (MSOS2-2.0-PR2-*.img: the system's INSTALL and
DISK1-8, DEBUG1-2, LANG1-6, TOOLKIT1-5, and NET1-4); they're not on the
BASIC-DOS disks.

Microsoft OS/2 1.02 Software Development Kit (December 15, 1987)
---------------------------------------------------------------

TOOLS\DEMOS\OS2 has 16-bit OS/2 programs that also run on BASIC-DOS: the same
EXE file runs on OS/2 1.x and 2.x and, in protected mode, on BASIC-DOS, whose
DOSCALLS.DLL turns OS/2's functions into DOS functions.  Each is in a folder
of its own, where "MAKE MAKEFILE" builds it, and MK (in TOOLS\DEMOS\OS2)
builds them all, with the C compiler and LINK in TOOLS\BIN.

The programs are from the kit, unmodified, except for FCOPY, which was
written for BASIC-DOS:

    ALLOC [n]                 allocates segments of memory, and frees them
    DATETIME                  displays the date and time, sets another one,
                              displays that, and sets the original again
    FCOPY source target       copies a file, with its date and time
    FILELIST [-1al] [names]   lists files
    GETENV                    displays the start of the environment
    HELLO                     displays "hello, world"
    MACHMODE                  displays the machine's mode
    MOVE filespec directory   moves files to another directory
    QHTYPE                    tells a file's handle from a device's
    REALLOC                   changes a segment's size (displays nothing)
    SETMAXFH [n]              asks for more file handles (at most 20 here)
    SETVEC                    handles a divide error
    SIGNAL                    handles CTRL-C (a space, then Enter, ends it)
    SLEEP [ms]                waits (for 2000 milliseconds, by default)
    VERSION                   displays the system's version

TOOLS\INC\OS2 and TOOLS\LIB\OS2 are for these programs only: they have the
kit's include files, its C library for the large memory model (LLIBC.LIB,
LLIBCP.LIB, and LIBH.LIB), and DOSCALLS.LIB, all unmodified.
