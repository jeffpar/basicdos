## BASIC-DOS Build Tools

[README.TXT](README.TXT) (which a BASIC-DOS hard disk has in **TOOLS**) introduces the tools.  Each folder here has a README.TXT that describes where its tools came from (and is on the hard disk, too), and the ones with more to explain have a README.md:

- [dos](dos/): the original DOS tools ([README.TXT](dos/README.TXT), or **TOOLS\\DOS.TXT**)
- [os2](os2/): the OS/2 tools and demos ([README.TXT](os2/README.TXT), or **TOOLS\\OS2.TXT**), and how the 386 C compiler builds BASIC-DOS programs ([README.md](os2/README.md))
- [bd](bd/): the BASIC-DOS versions of the tools ([README.TXT](bd/README.TXT), or **TOOLS\\BD.TXT**), how they were made, and how to build C programs with them ([README.md](bd/README.md))

### Layout

| Folder | On the hard disk | Contents |
| --- | --- | --- |
| [dos/bin](dos/bin/) | TOOLS\\BIN | The original tools, unmodified (its C compiler, LIB, MAKE, EXEMOD, and EXEPACK are Microsoft C 5.10's; see [C 5.10](bd/README.md#c-510)) |
| [dos/inc](dos/inc/) | TOOLS\\INC | The C compiler's include files (C 5.10's) |
| [dos/lib](dos/lib/) | | The C compiler's libraries (C 5.10's), unmodified; the libraries in `bd/lib` are made from them |
| [os2/inc](os2/inc/) | TOOLS\\INC\\OS2 | OS/2 1.x's include files, for 16-bit programs (the MS OS/2 SDK 1.02's) |
| [os2/lib](os2/lib/) | TOOLS\\LIB\\OS2 | The C library for 16-bit OS/2 programs, and DOSCALLS.LIB (the MS OS/2 SDK 1.02's), unmodified |
| [os2/bin](os2/bin/) | | For tools that build 16-bit OS/2 programs (none so far: `bd/bin` has the ones that the demos use) |
| [os2/demos](os2/demos/) | TOOLS\\DEMOS\\OS2 | 16-bit OS/2 programs that also run on BASIC-DOS, each in a folder with a makefile, and MK.BAT, which builds them all (see its [README](os2/demos/README.md)) |
| [os2/bin32](os2/bin32/) | TOOLS\\BIN | The Microsoft 386 C Compiler (CL386 and its passes) and LINK386, and MASM386, unmodified |
| [os2/inc32](os2/inc32/) | TOOLS\\INC32 | The 386 C compiler's include files |
| [os2/lib32](os2/lib32/) | TOOLS\\LIB32 | The 386 C compiler's library (LIBC.LIB), unmodified |
| [bd/bin](bd/bin/) | TOOLS\\BIN | BASIC-DOS versions of the tools, and STUB.EXE |
| [bd/bin32](bd/bin32/) | TOOLS\\BIN | BASIC-DOS versions of the tools in `os2/bin32` (all but LINK386, which needs no changes) |
| [bd/lib](bd/lib/) | TOOLS\\LIB | The BASIC-DOS C libraries, one for each memory model (SLIBCA.LIB, MLIBCA.LIB, CLIBCA.LIB, and LLIBCA.LIB) |
| [bd/lib32](bd/lib32/) | TOOLS\\LIB32 | The startup code for 32-bit C programs (BDCRT386.OBJ) |
| [bd/crt](bd/crt/) | TOOLS\\CRT | The startup code for C programs (`bdcrt0.asm`, and `bdcrt386.asm` for 32-bit programs) |
| [bd/fp](bd/fp/) | TOOLS\\FP | Floating point for C programs (`bdfp.asm`, `bdmath.c`), and a test (`fptest.c`) |
| [bd/stub](bd/stub/) | TOOLS\\STUB | The NE loader stub (`nestub.asm`, `NESTUB.BIN`) and STUB.EXE's source |
| [bd/bdc](bd/bdc/) | TOOLS\\BDC | The source of BDC.EXE, the BASIC-DOS C compiler (see [BDC](bd/README.md#bdc)), with a makefile that builds it with Microsoft C 5.10 (in its `bin` folder), and `MAKE386`, which builds a 32-bit version with the 386 C compiler (in `bin32`) |
| [bd/demos/hello](bd/demos/hello/) | TOOLS\\DEMOS\\HELLO | A C sample, with a makefile that explains each step (and `MAKEBDC` and `MAKE386`, which build it with BDC and the 386 C compiler); each makefile's files go in a folder of its own (`bin`, `bdc`, or `bin32`), which has the .DEF file that it links with |
| [bd/demos/sucks](bd/demos/sucks/) | TOOLS\\DEMOS\\SUCKS | Two C programs from 1993 that play Ataxx (see its [README](bd/demos/sucks/README.md)), one makefile builds both with Microsoft C 5.10, another (`MAKE MAKEBDC`) with BDC, and a third (`MAKE MAKE386`) with the 386 C compiler, in folders laid out like HELLO's |

The hard disk's **TOOLS\\BIN** gets the files in `dos/bin` and `os2/bin32`, overlaid with those in `bd/bin` and `bd/bin32`, **TOOLS\\LIB** gets `bd/lib`, and **TOOLS\\LIB32** gets `os2/lib32` and `bd/lib32` (see [disks.json](../../disks/disks.json)); `mk.sh` gets the same result by searching `bd/bin` before `dos/bin`.
