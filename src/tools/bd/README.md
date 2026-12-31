## BASIC-DOS Versions of the Tools

[README.TXT](README.TXT) (**TOOLS\\BIN\\BD.TXT** on a BASIC-DOS hard disk) lists the BASIC-DOS versions of the tools.  This page describes how they were made from the originals in [dos](../dos/), the libraries and startup code for C programs, and how all of that is built.  The OS/2 tools, which BASIC-DOS runs with only small changes, are in [os2/bin32](../os2/bin32/), and are described with [the 386 C compiler](../os2/README.md#the-386-c-compiler).

### Protected-Mode Tools

MASM, MASM5, MAKE, LINK, EXEMOD, MAPSYM, and EXE2BIN in `bd/bin` are the originals converted from MZ to NE executables (MAKE 4.07 and EXEMOD 4.02 are the ones that came with C 5.10).  One difference is deliberate: the original MAKE prints warning U4000 for every target that doesn't exist yet, which is every target in a clean build, and the conversion doesn't.  The original also redirects a command's input and output itself (`<` and `>`), with a DOS function that BASIC-DOS doesn't have (46h), so the conversion runs such a command with COMMAND /C, as MAKE 4.02 did.  And MAKE's and EXEMOD's banners don't start with a blank line, as the originals' do.  They perform the same as the originals: BASIC-DOS builds itself with them, in either mode, and the binaries are the same as those of an MS-DOS build.

Protected-mode BASIC-DOS runs the NE images at ring 3, and in real mode, an NE loader stub, in place of the MZ image, runs the same NE image.  The NE images have fixed code and data segments, translate the MZ segment relocations to NE relocations, replace privileged CLI and STI instructions where necessary, and adapt the programs' real-mode memory setup.  Their banners end in "BD" (eg, "Version 4.00BD") to identify the conversions, except for EXE2BIN, which has no banner.

MASM5 assembles the same object files as the original; its listings differ only in the banner, and in the far memory reported free.  The conversions' data segments are always 64K, whereas the originals use less when memory is short, so in real mode, MAKE and MASM together need about 229K.

The C compiler (Microsoft C 5.10's CL, C1, C2, and C3) is converted, too, and compiles the same object files as the original, in either mode (in real mode, it runs in 640K).  Its messages come from the originals' .ERR files, which the programs find through the PATH.  In addition to the changes above:

- CL and C1 build include file paths with `\` instead of `/`, so `/I` works (BASIC-DOS doesn't accept `/` in a path).
- CL passes each pass its arguments in the environment (`MSC_CMD_FLAGS`), so it copies the environment it builds to a block of its own for the pass.
- Each pass has several code and data segments, which become NE segments with the same offsets.
- Each pass contains Microsoft's 8087 emulator (for floating-point constants), which uses INT 34h through 3Dh; ring 3 programs can't issue or hook those, so the passes issue INT 3 instead, followed by the second byte of the original INT, and the emulator hooks only INT 3.  C3's emulator would use an 8087 if it found one, by replacing each INT with the instruction it stands for, so it never finds one.

[tools/misc/mkne.js](../../../tools/misc/mkne.js) makes all the conversions from their originals: run `node tools/misc/mkne.js` to rebuild them.

### C 5.10

Microsoft C 5.10 replaced C 4.00: `dos` has its CL, C1, C2, and C3 (and their .ERR files), LIB, MAKE, EXEMOD, and EXEPACK (in `dos/bin`), its include files, and its libraries, and `bd` has the compiler's conversions and the libraries made from the originals (see [Building the Libraries](#building-the-libraries)).  The MS-DOS build (`mkdos.sh`, whose PATH has **TOOLS\\DOS\\BIN**) compiles SM.EXE with the originals, and `mk.sh` and the makefiles in `bd` compile with the conversions (BDC.EXE and STUB.EXE are built with them); the object files, and SM.EXE, are the same either way.

C 5.10 accepts what C 4.00 didn't (function definitions that declare their parameters inside the parentheses, and `//` comments), so [bd/demos/sucks](demos/sucks/) has the original SUCKS sources (the ones in [dos/demos](../dos/demos/)), unchanged; its STDLIB.H also has the `max` that `sucks1.c` uses.  What else changed with it:

- Its object files name one default library (SLIBCA for the small model with `/FPa`), which Microsoft's SETUP built by combining the C library (SLIBCR), the alternate math library (SLIBFA), and the helper library (LIBH), where C 4.00's named three.  The libraries in `bd/lib` are that combination, so LINK needs only their folder.
- Its floating-point code calls a few functions that C 4.00's didn't: `__fcompp` (a comparison followed by an unsigned jump, where `__fcmp` is followed by a signed one, with the operands in the other order), `__fldz`, `__ftst`, `__fabs`, `__fxch`, and `__fldt`, `__fstt`, and `__fsttp` (for 10-byte temporaries); [bdfp.asm](fp/bdfp.asm) has them all.  It also shifts longs inline, so it doesn't call the long shift helpers.
- Its library's `%g` follows the ANSI rule (the precision is the number of significant digits), so [fptest.c](fp/fptest.c) prints `-3.33333` and `0.0001234` where C 4.00's library printed `-3.333333` and `0.000123`; the test's other results are the same.
- Its include files declare many more functions, with their parameters, and use the `interrupt` keyword, so BDC's table of prototypes is larger than it was, and BDC ignores that keyword.

### C Programs

C programs for protected mode are NE programs, which LINK builds from a module definitions file.  The compiler's libraries start a program with real-mode code (it sizes the data segment with segment arithmetic, shrinks the program's memory, and disables interrupts), so `bd/lib` has BASIC-DOS versions of the four C libraries (SLIBCA.LIB, MLIBCA.LIB, CLIBCA.LIB, and LLIBCA.LIB), in which the startup module (crt0) has been replaced with [bdcrt0.asm](crt/bdcrt0.asm), which also replaces the stdalloc module, and the brkctl module with [bdbrk.asm](crt/bdbrk.asm); they're otherwise the same.

To build a program on a BASIC-DOS hard disk (eg, HELLO.C, small model):

    CL /c /FPa /I\TOOLS\INC HELLO.C
    LINK HELLO,HELLO.NE,NUL,\TOOLS\LIB\,HELLO.DEF
    STUB HELLO.NE HELLO.EXE

where HELLO.DEF contains these lines (the heap and the stack share the sum of the two sizes; see `bdcrt0.asm`):

    NAME HELLO
    PROTMODE
    CODE FIXED
    DATA FIXED
    STACKSIZE 2048
    HEAPSIZE 8192

HELLO.NE runs in protected mode only.  STUB copies an NE program, replacing its MZ stub with the BASIC-DOS NE loader stub, and the copy runs in real mode, too, like the tools above.  [bd/demos/hello](demos/hello/) has that sample, with a makefile that explains each step (`MAKE MAKEFILE` builds it with Microsoft C and BDC, `MAKE MAKE32` with the 386 C compiler, and `MK` in **TOOLS\\DEMOS** runs both, and builds SUCKS and MBROT, too; it skips `MAKE32` on an 8088, since that compiler's passes need an 80286 or later).

[bd/demos/mbrot](demos/mbrot/) draws graphics: in protected mode, where a program can't call the BIOS, it calls GFX.DLL, whose functions `GFX.H` (in **TOOLS\\INC**) declares and its .DEF file imports.  The stub can't load libraries, but it can load a program that imports them, as long as the program doesn't call them in real mode; there, MBROT calls the VKD driver's drawing entry (see `_gfxentry` in [iter.asm](demos/mbrot/iter.asm)), or the BIOS on another DOS.

STUB is itself a C program built that way (see [bd/stub](stub/)), and it writes the same file as `node tools/misc/mkne.js --stub in.exe out.exe` on the host.  Its copy of the stub's code comes from `nestub.asm`, which is also the source of `NESTUB.BIN`, the copy that mkne.js uses.

Always compile with `/FPa`, even a program with no floating point: an object file compiled without it asks the linker for a library that uses the 8087 emulator (eg, SLIBCE.LIB), which isn't provided.

Limitations: the heap can't grow beyond the DEF file's sizes (the loader gives DGROUP a fixed size), so a malloc that doesn't fit returns NULL (Microsoft's brkctl and stdalloc grew DGROUP with real-mode segment arithmetic, which made such a malloc fault in protected mode), and spawn and exec haven't been adapted (see CL's changes above).

### BDC

BDC.EXE is a small, fast, single-pass C compiler written for BASIC-DOS.  Microsoft C runs four programs for every source file (CL, C1, C2, and C3), which pass intermediate files to each other; BDC is one 53K program that reads a source file and writes its object file.  On an IBM PC XT, it compiles the two programs in [bd/demos/sucks](demos/sucks/) in 29 seconds, and Microsoft C 4.00 takes about three and a half minutes; with linking, BDC's half of the folder's makefile takes 49 seconds, and Microsoft C's four minutes.  Its code is larger and slower than Microsoft C's (those programs' object files are about a third larger), since it does very little optimization.

BDC's object files follow Microsoft C 4.00's small model conventions (the same segments, names, calling sequence, and long arithmetic routines), so a program is linked with the same libraries, in the same way, and can mix object files from both compilers:

    BDC /I\TOOLS\INC HELLO.C
    LINK HELLO,HELLO.NE,NUL,\TOOLS\LIB\,HELLO.DEF
    STUB HELLO.NE HELLO.EXE

Its switches are `/I`*dir* (a directory to look for include files in), `/D`*name*[`=`*text*] (define a macro), `/FI`*file* (include a file ahead of the source file), and `/Fo`*file* (name the object file, which otherwise has the source file's name and goes in the current directory).  Without arguments, BDC displays its banner and prompts for the source and object filenames (an extension defaults to .C or .OBJ), and `/?` or `/help` (or an invalid command line) displays its usage.

Like Microsoft C 5.10, it accepts function definitions that declare their parameters inside the parentheses, and comments that start with two slashes.  It doesn't support floating point, bit fields, structures as arguments or return values, initializers for local arrays and structures, or any memory model but small.

BDC is written in C that both compilers accept (see [bd/bdc](bdc/); `MAKE MAKEFILE` there builds it with Microsoft C, whose smaller and faster code is what BDC.EXE contains).  It also compiles itself, and that copy of it compiles the same object files, as does the 32-bit version that `MAKE MAKE32` builds there with the 386 C compiler (and copies to TOOLS\\BIN\\BDC.EXE, replacing the 16-bit one; it runs only on an 80386 in protected mode).

BDC's tests are in [tools/bdc](../../../tools/bdc/), since they don't run on BASIC-DOS: `test.sh` builds BDC on this machine, compiles each test program with it, and runs the programs on MS-DOS in pc.js, comparing their output with that of the same programs compiled by Microsoft C; it also builds BDC there with Microsoft C and with itself, and checks that every copy compiles the same object files.  `mkbdc.sh` rebuilds BDC.EXE the same way.

### Floating Point

`/FPa` makes every floating-point operation a call to the alternate math library; the default (`/FPi`) produces the 8087 emulator's INT 34h through 3Dh instructions, which don't work at ring 3.  In the libraries in `bd/lib`, those calls, the C library's conversions (for printf, scanf, atof, etc), and the math functions use the FPU driver (see [bdfp.asm](fp/bdfp.asm) and [bdmath.c](fp/bdmath.c)).  So a C program's doubles are the same IEEE values as BASIC-DOS's, an 8087 is used if there is one, and a program without FPU ends with "Floating point not loaded".

Microsoft's alternate math libraries work in protected mode, too (they're all software, and need nothing from the system), but their arithmetic isn't IEEE arithmetic.  [fptest.c](fp/fptest.c) tests ours (`MAKE MAKEFILE` in its folder builds it).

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
