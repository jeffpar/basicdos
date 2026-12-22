## OS/2 Demos

This folder contains 16-bit OS/2 programs, in C, that also run on BASIC-DOS: the same EXE file runs on OS/2 1.x and 2.x and, in protected mode, on BASIC-DOS (on an 80286 or later), whose [DOSCALLS.DLL](../../../os/dll/os2/) turns each OS/2 function that they call into DOS (INT 21h) functions.  All of them have been run on BASIC-DOS, OS/2 1.0, and a pre-release of OS/2 2.0 (whose command interpreter has a MOVE command of its own, so MOVE.EXE needs another name there).

On the BASICDOS-20MB hard disk, this folder is **TOOLS\\DEMOS\\OS2**.  To build all the demos there, on BASIC-DOS, in protected mode:

    CD \TOOLS\DEMOS\OS2
    MK

Or to build only one, run `MAKE MAKEFILE` in its folder, with **TOOLS\\BIN** in PATH$.  HELLO's [makefile](hello/makefile) explains each step.  The makefiles use the C compiler and LINK in **TOOLS\\BIN** (Microsoft C 5.10's), but OS/2's include files and libraries have folders of their own, so that nothing is shared with BASIC-DOS's C programs, or with the 32-bit tools in [bin32](../bin32/).

### The Programs

| Program | OS/2 functions | DOS functions |
| --- | --- | --- |
| [ALLOC](alloc/alloc.c) [*n*] | DosAllocSeg, DosFreeSeg | 48h, 49h |
| [DATETIME](datetime/datetime.c) | DosGetDateTime, DosSetDateTime | 2Ah, 2Ch, 2Bh, 2Dh |
| [FCOPY](fcopy/fcopy.c) *source* *target* | DosOpen, DosRead, DosWrite, DosClose, DosChgFilePtr, DosNewSize, DosQFileInfo, DosSetFileInfo, DosQCurDisk, DosQCurDir, DosAllocSeg, DosFreeSeg, DosExit | 3Ch, 3Dh, 3Fh, 40h, 3Eh, 42h, 57h, 19h, 47h, 48h, 49h, 4Ch |
| [FILELIST](filelist/filelist.c) [-1al] [*names*] | DosFindFirst, DosFindNext, DosFindClose | 4Eh, 4Fh |
| [GETENV](getenv/getenv.c) | DosGetEnv | None (the PSP's environment) |
| [HELLO](hello/hello.c) | None of its own (the C library calls DosWrite) | 40h |
| [MACHMODE](machmode/machmode.c) | DosGetMachineMode | None |
| [MOVE](move/move.c) *filespec* *directory* | DosFindFirst, DosFindNext, DosFindClose, DosMove | 4Eh, 4Fh, 56h |
| [QHTYPE](qhtype/qhtype.c) | DosOpen, DosClose, DosDelete, DosQHandType | 3Ch, 3Dh, 3Eh, 41h, 44h |
| [REALLOC](realloc/realloc.c) | DosAllocSeg, DosReallocSeg (it displays nothing) | 48h, 4Ah |
| [SETMAXFH](setmaxfh/setmaxfh.c) [*n*] | DosSetMaxFH | None |
| [SETVEC](setvec/setvec.c) | DosSetVec (a handler for divide errors, in C) | 35h, 25h |
| [SIGNAL](signal/signal.c) | DosSetSigHandler (a handler for CTRL-C, in C) | 25h (for INT 23h) |
| [SLEEP](sleep/sleep.c) [*ms*] | DosSleep | None (DOS_UTL_SLEEP, a BASIC-DOS utility function) |
| [VERSION](version/version.c) | DosGetVersion | 30h |

FCOPY was written for BASIC-DOS, to show the file functions that the others don't.  The rest are Microsoft's, unmodified, from the MS OS/2 SDK 1.02 (December 1987): FILELIST is from its EXAMPLE1 diskette, and the others are from the `DEMOS\EXAMPLES` folders of its TOOLKIT1 and TOOLKIT2 diskettes, whose images are in the diskette lists of the [pcjs.org](https://www.pcjs.org) machines.

Three of them behave differently on BASIC-DOS:

- SETMAXFH fails (with error 4) for more than 20 handles, which is all that a BASIC-DOS program can have.
- DATETIME displays a time zone of -1 (none) even after it sets one, since BASIC-DOS doesn't have time zones.
- SIGNAL displays `dossetsighandler failed 209` once, when it asks for a signal that BASIC-DOS doesn't have (SIGTERM), and then works normally.

The SDK has many other examples, but most of them need OS/2 features that BASIC-DOS doesn't have (eg, threads, semaphores, and queues) or modules that it doesn't provide (eg, VIOCALLS).  The [Technical Reference](../../../../docs/bdtech/mmu/) lists the functions that DOSCALLS.DLL has.

[FIND16](../../../os/sdk/) (in **SRC\\SDK**) is an OS/2 program written in assembly language, which is much smaller, since it has no C library.

### Include Files and Libraries

All of these are also from the MS OS/2 SDK 1.02, unmodified:

- [inc](../inc/) (**TOOLS\\INC\\OS2** on the hard disk) has DOSCALLS.H and SUBCALLS.H, which declare OS/2's functions and structures, and the C library's include files that the demos use.
- [lib](../lib/) (**TOOLS\\LIB\\OS2**) has LLIBC.LIB, LLIBCP.LIB (its protected-mode part), and LIBH.LIB (its helper functions), which are the C library for the large memory model, and DOSCALLS.LIB, an import library, which gives LINK the ordinal of each function in DOSCALLS.DLL.  The SDK's API.LIB, which its BIND utility used to make programs that also run on DOS, isn't needed: in real mode, the programs only say that they can't run.
