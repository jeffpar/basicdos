## BASIC-DOS Build Tools

[README.TXT](README.TXT) (which a BASIC-DOS hard disk has in **TOOLS**) describes where the original tools came from.  This page describes what BASIC-DOS has done with them: the protected-mode versions of the tools, the libraries and startup code for C programs, and how all of that is built.

### Layout

| Folder | On the hard disk | Contents |
| --- | --- | --- |
| [dos](dos/) | TOOLS\\BIN | The original tools, unmodified (its C compiler, LIB, MAKE, EXEMOD, and EXEPACK are Microsoft C 5.10's; see [C 5.10](#c-510)) |
| [dos/include](dos/include/) | TOOLS\\INCLUDE | The C compiler's include files (C 5.10's) |
| [dos/lib](dos/lib/) | | The C compiler's libraries (C 5.10's), unmodified; the libraries in `bd/lib` are made from them |
| [os2](os2/) | TOOLS\\BIN | The Microsoft 386 C Compiler (CL386 and its passes) and LINK386, and MASM386, unmodified |
| [os2/include](os2/include/) | TOOLS\\INCLUDE\\386 | The 386 C compiler's include files |
| [os2/lib](os2/lib/) | TOOLS\\LIB\\386 | The 386 C compiler's library (LIBC.LIB), unmodified |
| [bd](bd/) | TOOLS\\BIN | BASIC-DOS versions of the tools, and STUB.EXE |
| [bd/lib](bd/lib/) | TOOLS\\LIB | The BASIC-DOS C libraries, one for each memory model (SLIBCA.LIB, MLIBCA.LIB, CLIBCA.LIB, and LLIBCA.LIB) |
| [bd/lib/386](bd/lib/386/) | TOOLS\\LIB\\386 | The startup code for 32-bit C programs (BDCRT386.OBJ) |
| [bd/crt](bd/crt/) | TOOLS\\CRT | The startup code for C programs (`bdcrt0.asm`, and `bdcrt386.asm` for 32-bit programs) |
| [bd/fp](bd/fp/) | TOOLS\\FP | Floating point for C programs (`bdfp.asm`, `bdmath.c`), and a test (`fptest.c`) |
| [bd/stub](bd/stub/) | TOOLS\\STUB | The NE loader stub (`nestub.asm`, `NESTUB.BIN`) and STUB.EXE's source |
| [bd/bdc](bd/bdc/) | TOOLS\\BDC | The source of BDC.EXE, the BASIC-DOS C compiler (see [BDC](#bdc)), with a makefile that builds it with Microsoft C 5.10 (in its `bin` folder), and `MAKE386`, which builds a 32-bit version with the 386 C compiler (in `386`) |
| [bd/demos/hello](bd/demos/hello/) | TOOLS\\DEMOS\\HELLO | A C sample, with a makefile that explains each step (and `MAKEBDC` and `MAKE386`, which build it with BDC and the 386 C compiler); each makefile's files go in a folder of its own (`bin`, `bdc`, or `386`), which has the .DEF file that it links with |
| [bd/demos/sucks](bd/demos/sucks/) | TOOLS\\DEMOS\\SUCKS | Two C programs from 1993 that play Ataxx (see its [README](bd/demos/sucks/README.md)), one makefile builds both with Microsoft C 5.10, another (`MAKE MAKEBDC`) with BDC, and a third (`MAKE MAKE386`) with the 386 C compiler, in folders laid out like HELLO's |

The hard disk's **TOOLS\\BIN** gets the files in `dos` and `os2`, overlaid with those in `bd`, **TOOLS\\LIB** gets `bd/lib`, and **TOOLS\\LIB\\386** gets `os2/lib` and `bd/lib/386` (see [disks.json](../../disks/disks.json)); `mk.sh` gets the same result by searching `bd` before `dos`.

### Protected-Mode Tools

MASM, MASM5, MAKE, LINK, EXEMOD, MAPSYM, and EXE2BIN in `bd` are the originals converted from MZ to NE executables (MAKE 4.07 and EXEMOD 4.02 are the ones that came with C 5.10).  One difference is deliberate: the original MAKE prints warning U4000 for every target that doesn't exist yet, which is every target in a clean build, and the conversion doesn't.  The original also redirects a command's input and output itself (`<` and `>`), with a DOS function that BASIC-DOS doesn't have (46h), so the conversion runs such a command with COMMAND /C, as MAKE 4.02 did.  And MAKE's and EXEMOD's banners don't start with a blank line, as the originals' do.  They perform the same as the originals: BASIC-DOS builds itself with them, in either mode, and the binaries are the same as those of an MS-DOS build.

Protected-mode BASIC-DOS runs the NE images at ring 3, and in real mode, an NE loader stub, in place of the MZ image, runs the same NE image.  The NE images have fixed code and data segments, translate the MZ segment relocations to NE relocations, replace privileged CLI and STI instructions where necessary, and adapt the programs' real-mode memory setup.  Their banners end in "BD" (eg, "Version 4.00BD") to identify the conversions, except for EXE2BIN, which has no banner.

MASM5 assembles the same object files as the original; its listings differ only in the banner, and in the far memory reported free.  The conversions' data segments are always 64K, whereas the originals use less when memory is short, so in real mode, MAKE and MASM together need about 229K.

The C compiler (Microsoft C 5.10's CL, C1, C2, and C3) is converted, too, and compiles the same object files as the original, in either mode (in real mode, it runs in 640K).  Its messages come from the originals' .ERR files, which the programs find through the PATH.  In addition to the changes above:

- CL and C1 build include file paths with `\` instead of `/`, so `/I` works (BASIC-DOS doesn't accept `/` in a path).
- CL passes each pass its arguments in the environment (`MSC_CMD_FLAGS`), so it copies the environment it builds to a block of its own for the pass.
- Each pass has several code and data segments, which become NE segments with the same offsets.
- Each pass contains Microsoft's 8087 emulator (for floating-point constants), which uses INT 34h through 3Dh; ring 3 programs can't issue or hook those, so the passes issue INT 3 instead, followed by the second byte of the original INT, and the emulator hooks only INT 3.  C3's emulator would use an 8087 if it found one, by replacing each INT with the instruction it stands for, so it never finds one.

[tools/misc/mkne.js](../../tools/misc/mkne.js) makes all the conversions from their originals: run `node tools/misc/mkne.js` to rebuild them.

### C 5.10

Microsoft C 5.10 replaced C 4.00: `dos` has its CL, C1, C2, and C3 (and their .ERR files), its LIB, MAKE, EXEMOD, and EXEPACK, its include files, and its libraries, and `bd` has the compiler's conversions and the libraries made from the originals (see [Building the Libraries](#building-the-libraries)).  The MS-DOS build (`mkdos.sh`, whose PATH has **TOOLS\\DOS**) compiles SM.EXE with the originals, and `mk.sh` and the makefiles in `bd` compile with the conversions (BDC.EXE and STUB.EXE are built with them); the object files, and SM.EXE, are the same either way.

C 5.10 accepts what C 4.00 didn't (function definitions that declare their parameters inside the parentheses, and `//` comments), so [bd/demos/sucks](bd/demos/sucks/) has the original SUCKS sources (the ones in [dos/demos](dos/demos/)), unchanged; its STDLIB.H also has the `max` that `sucks1.c` uses.  What else changed with it:

- Its object files name one default library (SLIBCA for the small model with `/FPa`), which Microsoft's SETUP built by combining the C library (SLIBCR), the alternate math library (SLIBFA), and the helper library (LIBH), where C 4.00's named three.  The libraries in `bd/lib` are that combination, so LINK needs only their folder.
- Its floating-point code calls a few functions that C 4.00's didn't: `__fcompp` (a comparison followed by an unsigned jump, where `__fcmp` is followed by a signed one, with the operands in the other order), `__fldz`, `__ftst`, `__fabs`, `__fxch`, and `__fldt`, `__fstt`, and `__fsttp` (for 10-byte temporaries); [bdfp.asm](bd/fp/bdfp.asm) has them all.  It also shifts longs inline, so it doesn't call the long shift helpers.
- Its library's `%g` follows the ANSI rule (the precision is the number of significant digits), so [fptest.c](bd/fp/fptest.c) prints `-3.33333` and `0.0001234` where C 4.00's library printed `-3.333333` and `0.000123`; the test's other results are the same.
- Its include files declare many more functions, with their parameters, and use the `interrupt` keyword, so BDC's table of prototypes is larger than it was, and BDC ignores that keyword.

### The 386 C Compiler

The compiler comes from the Microsoft OS/2 2.00 SDK (Pre-Release 2, June 1990); images of all 26 of its diskettes are in [tools/os2/2.0/pr2/disks](../../tools/os2/2.0/pr2/disks/), outside this folder because the build puts all of `src` on a 30Mb drive.  Their JSON versions, in [disks/historical/os2/2.0/pr2](../../disks/historical/os2/2.0/pr2/), are in the diskette lists of the machines with 1.2M drives (eg, the PC AT and DeskPro 386 demos).

CL386 (in `os2`) and its passes are 16-bit OS/2 programs, like LINK386, and protected-mode BASIC-DOS runs them the same way: as NE programs that import OS/2's functions from the libraries in BD\\DLL.  C2_386 and C3_386 run unmodified in protected mode.  CL386 and C1_386 each import one function (NLS's DosGetDBCSEv) by name, which the NE loader doesn't support, so their versions in `bd` import it by ordinal instead; [tools/misc/os2bd.js](../../tools/misc/os2bd.js) makes them (`node tools/misc/os2bd.js src/tools/os2/CL386.EXE src/tools/bd/CL386.EXE`, and likewise for C1_386.EXE), changing only those relocation records and the DOS stub (and C2_386 and C3_386 have versions in `bd` with only the stub changed).  The stub (BIND's real-mode loader) finds its own file on DOS 2.x by the name that BIND recorded (eg, "clb") and, through PATH, by the module name (eg, "CL", which finds Microsoft C's CL.EXE), and two bugs keep its PATH search from finding anything, so os2bd.js gives it the output file's name for both and fixes the bugs.  With those stubs, CL386 and MASM386 run in real mode, too, although the compiler's passes are 80286 code (on an 8088, C1_386 exits at once without compiling anything), so CL386 needs an 80286 or later (eg, a PC AT with `CPU=8088`).  Running the compiler took a few more DOSCALLS functions, an environment for the programs that DosExecPgm runs (CL386 passes each pass its options in `MSC_CMD_FLAGS`, and finds the passes through `PATH`, which BASIC-DOS's environment has), and a loader that accepts a "bound" OS/2 program and skips its floating-point (operating system) fixups; see the technical reference.

The compiler's include files ([os2/include](os2/include/)) and library ([os2/lib](os2/lib/)'s LIBC.LIB) come from the kit's third LANG diskette, unmodified.  The library is for OS/2 2.0: its startup module (crt0) expects OS/2's entry state, and its other modules call OS/2 2.0 functions; stdio (including fopen and remove), the heap, and exiting need thirteen of them (DOS32OPEN, DOS32CLOSE, DOS32READ, DOS32WRITE, DOS32SETFILEPTR, DOS32SETFILESIZE, DOS32QUERYHTYPE, DOS32QUERYPATHINFO, DOS32DELETE, DOS32ALLOCMEM, DOS32SETMEM, DOS32FREEMEM, and DOS32EXIT).  [bdcrt386.asm](bd/crt/bdcrt386.asm) replaces crt0 and provides those functions as DOS calls (and getch and intdos, which the library lacks), so a program is linked with BDCRT386.OBJ first, then its own object files, and then the unmodified library:

    CL386 /c /I\TOOLS\INCLUDE\386 /Fo386\HELLO.OBJ HELLO.C
    LINK386 /NOE \TOOLS\LIB\386\BDCRT386 386\HELLO,386\HELLO,NUL,\TOOLS\LIB\386\,386\HELLO.DEF;

`/NOE` keeps LINK386 from loading the library's crt0 anyway (the extended dictionary lists it with the modules that refer to its data).  The startup code makes an OS/2-style environment block (the environment strings, then the program's name, which is "C", and the command tail) for the library's argv and environ code, and gives out the program's memory from its end, which is the only place that it can grow (DOS_MEM_ALLOC adds to it): the heap reserves regions and commits them a piece at a time, so it gets 64K regions instead of the library's 4Mb ones, since memory given out after a region (eg, the heap's own descriptors) needs the whole region to be there first.  A program that calls a library function needing any other OS/2 function (eg, rename, which calls DOS32MOVE) gets unresolved externals from LINK386.  The demos' `MAKE386` makefiles build them this way (in their `386` folders), as does the one in [bd/bdc](bd/bdc/) (which also copies its `386\\BDC.EXE` to TOOLS\\BIN\\BDC.EXE), and BDCRT386.OBJ was assembled with `MASM5 /MX BDCRT386.ASM,BDCRT386.OBJ,NUL;`.

`os2` also has the kit's assembler, MASM386.EXE (Macro Assembler 5.10A.15, 125,156 bytes, 06-01-90, from the first LANG diskette's BIN folder), which is in **TOOLS\\BIN** too, although MASM5 does everything it does (it has no `.MODEL FLAT` either), in either mode.  It's an OS/2 1.x program that runs unmodified on BASIC-DOS in protected mode (every DOSCALLS function it imports is in DOSCALLS.DLL), and its object file for `bdcrt386.asm` is byte for byte the same as MASM5's.  In real mode, the original's stub (like CL386's) displays "SYS2090", since it looks for MASM.EXE, so the version in `bd` (`node tools/misc/os2bd.js src/tools/os2/MASM386.EXE src/tools/bd/MASM386.EXE`) has the fixed stub, and runs in either mode.

[FIND32](../os/sdk/) in the SDK folder is an example of the other approach, without the library: `find32.c` is compiled with `/Zl` (and `/Gs`, since there's no stack probe) and linked with `crt32.asm` (startup code, which calls `main(argc, argv)`, and a few functions that make DOS calls) and `crt32.h`, built by the SDK makefile on a BASIC-DOS hard disk.  Either way, the result is an LE program, which needs an 80386, although the compiler itself runs on an 80286.

### C Programs

C programs for protected mode are NE programs, which LINK builds from a module definitions file.  The compiler's libraries start a program with real-mode code (it sizes the data segment with segment arithmetic, shrinks the program's memory, and disables interrupts), so `bd/lib` has BASIC-DOS versions of the four C libraries (SLIBCA.LIB, MLIBCA.LIB, CLIBCA.LIB, and LLIBCA.LIB), in which the startup module (crt0) has been replaced with [bdcrt0.asm](bd/crt/bdcrt0.asm), which also replaces the stdalloc module, and the brkctl module with [bdbrk.asm](bd/crt/bdbrk.asm); they're otherwise the same.

To build a program on a BASIC-DOS hard disk (eg, HELLO.C, small model):

    CL /c /FPa /I\TOOLS\INCLUDE HELLO.C
    LINK HELLO,HELLO.NE,NUL,\TOOLS\LIB\,HELLO.DEF
    STUB HELLO.NE HELLO.EXE

where HELLO.DEF contains these lines (the heap and the stack share the sum of the two sizes; see `bdcrt0.asm`):

    NAME HELLO
    PROTMODE
    CODE FIXED
    DATA FIXED
    STACKSIZE 2048
    HEAPSIZE 8192

HELLO.NE runs in protected mode only.  STUB copies an NE program, replacing its MZ stub with the BASIC-DOS NE loader stub, and the copy runs in real mode, too, like the tools above.  [bd/demos/hello](bd/demos/hello/) has that sample, with a makefile that explains each step (`MAKE MAKEFILE` builds it).

STUB is itself a C program built that way (see [bd/stub](bd/stub/)), and it writes the same file as `node tools/misc/mkne.js --stub in.exe out.exe` on the host.  Its copy of the stub's code comes from `nestub.asm`, which is also the source of `NESTUB.BIN`, the copy that mkne.js uses.

Always compile with `/FPa`, even a program with no floating point: an object file compiled without it asks the linker for a library that uses the 8087 emulator (eg, SLIBCE.LIB), which isn't provided.

Limitations: the heap can't grow beyond the DEF file's sizes (the loader gives DGROUP a fixed size), so a malloc that doesn't fit returns NULL (Microsoft's brkctl and stdalloc grew DGROUP with real-mode segment arithmetic, which made such a malloc fault in protected mode), and spawn and exec haven't been adapted (see CL's changes above).

### BDC

BDC.EXE is a small, fast, single-pass C compiler written for BASIC-DOS.  Microsoft C runs four programs for every source file (CL, C1, C2, and C3), which pass intermediate files to each other; BDC is one 53K program that reads a source file and writes its object file.  On an IBM PC XT, it compiles the two programs in [bd/demos/sucks](bd/demos/sucks/) in 29 seconds, and Microsoft C 4.00 takes about three and a half minutes; with linking, the folder's `makebdc` makefile takes 49 seconds, and its Microsoft C makefile four minutes.  Its code is larger and slower than Microsoft C's (those programs' object files are about a third larger), since it does very little optimization.

BDC's object files follow Microsoft C 4.00's small model conventions (the same segments, names, calling sequence, and long arithmetic routines), so a program is linked with the same libraries, in the same way, and can mix object files from both compilers:

    BDC /I\TOOLS\INCLUDE HELLO.C
    LINK HELLO,HELLO.NE,NUL,\TOOLS\LIB\,HELLO.DEF
    STUB HELLO.NE HELLO.EXE

Its switches are `/I`*dir* (a directory to look for include files in), `/D`*name*[`=`*text*] (define a macro), `/FI`*file* (include a file ahead of the source file), and `/Fo`*file* (name the object file, which otherwise has the source file's name and goes in the current directory).  Without arguments, BDC displays its banner and prompts for the source and object filenames (an extension defaults to .C or .OBJ), and `/?` or `/help` (or an invalid command line) displays its usage.

Like Microsoft C 5.10, it accepts function definitions that declare their parameters inside the parentheses, and comments that start with two slashes.  It doesn't support floating point, bit fields, structures as arguments or return values, initializers for local arrays and structures, or any memory model but small.

BDC is written in C that both compilers accept (see [bd/bdc](bd/bdc/); `MAKE MAKEFILE` there builds it with Microsoft C, whose smaller and faster code is what BDC.EXE contains).  It also compiles itself, and that copy of it compiles the same object files, as does the 32-bit version that `MAKE MAKE386` builds there with the 386 C compiler (and copies to TOOLS\\BIN\\BDC.EXE, replacing the 16-bit one; it runs only on an 80386 in protected mode).

BDC's tests are in [tools/bdc](../../tools/bdc/), since they don't run on BASIC-DOS: `test.sh` builds BDC on this machine, compiles each test program with it, and runs the programs on MS-DOS in pc.js, comparing their output with that of the same programs compiled by Microsoft C; it also builds BDC there with Microsoft C and with itself, and checks that every copy compiles the same object files.  `mkbdc.sh` rebuilds BDC.EXE the same way.

### Floating Point

`/FPa` makes every floating-point operation a call to the alternate math library; the default (`/FPi`) produces the 8087 emulator's INT 34h through 3Dh instructions, which don't work at ring 3.  In the libraries in `bd/lib`, those calls, the C library's conversions (for printf, scanf, atof, etc), and the math functions use the FPU driver (see [bdfp.asm](bd/fp/bdfp.asm) and [bdmath.c](bd/fp/bdmath.c)).  So a C program's doubles are the same IEEE values as BASIC-DOS's, an 8087 is used if there is one, and a program without FPU ends with "Floating point not loaded".

Microsoft's alternate math libraries work in protected mode, too (they're all software, and need nothing from the system), but their arithmetic isn't IEEE arithmetic.  [fptest.c](bd/fp/fptest.c) tests ours (`MAKE MAKEFILE` in its folder builds it).

### Building the Libraries

The libraries in `bd/lib` were built on MS-DOS, from those in `dos/lib`, with these commands for each memory model (here, small; MASM5 because `bdcrt0.asm` uses DOSSEG, and LIB 3.11 because LIB 3.02 can't remove or replace these libraries' modules):

    MASM5 /MX /DMEM_S BDCRT0.ASM,CRT0.OBJ;
    MASM5 /MX /DMEM_S BDBRK.ASM,BRKCTL.OBJ;
    MASM5 /MX /DMEM_S /I\SRC\INC BDFP.ASM,BDFP.OBJ;
    CL /c /AS /FPa /Gs BDMATH.C
    COPY SLIBCR.LIB SLIBCA.LIB
    LIB SLIBCA +LIBH.LIB+SLIBFA.LIB;
    LIB @CA.RSP

The first LIB command is what Microsoft's SETUP did: it combines the C library, the helper library, and the alternate math library.  CA.RSP then replaces the startup and brkctl modules, and removes stdalloc and Microsoft's arithmetic, conversions, and math functions, adding ours (the alternate math modules that remain are fltuseda, fabs, matherr, huge, frexp, ixtomx, cixtomx, fpreset, arndfstr, fccvt, cabs, bessel, and hypot).  The names are the libraries' module names, which aren't always their source files' names (eg, ifcall for fcall.asm):

    SLIBCA.LIB
    -+CRT0-STDALLOC-+BRKCTL-ccall-ccallq-ccalle-ifcall-ixconv-ixcomp-i4math-i8math&
    -cfin-cfout-i8fin-i8fout-i8tmul-cdisp-csqrt-ctran-ctrig-ctriga-ctrigh-i8sqr&
    -i8help-i8comm-i8tran-i8powr-i8trhlp-i8trigh-i8trig-i8triga-i8triga2-ldexp&
    -modf-flrceil-fmod+BDFP+BDMATH
    NUL
    NEW\SLIBCA.LIB

`dos/lib` has only the nine of the compiler's libraries that are used: the four C libraries (SLIBCR.LIB, etc), the four alternate math libraries, and the helper library (LIBH.LIB).  The floating-point libraries (SLIBFP.LIB, etc), the 8087 emulator (EM.LIB), and the 8087 library (87.LIB) are the `/FPi` libraries.
