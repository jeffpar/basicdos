#
# BASIC-DOS SDK Makefile
#
# @author Jeff Parsons <Jeff@pcjs.org>
# @copyright (c) 2026 Jeff Parsons
# @license MIT <https://basicdos.com/LICENSE.txt>
#
# This file is part of BASIC-DOS, a pcjs.org retro-programming project
#
# Run MK in this directory (SRC\SDK on a BASIC-DOS hard disk), with TOOLS\BIN
# in PATH$, in protected mode; MK.BAT takes the same arguments as SRC's MK.BAT
# ([FINAL or DEBUG] [CLEAN]) and runs "MAKE REL=mode MAKEFILE".  The BASIC-DOS
# build doesn't build these programs: they're here to be built on BASIC-DOS.
#
# MEM32.EXE is a 32-bit LE program (see MEM32.DEF).  MASM5 (MASM 5.10B)
# assembles 80386 code, which MASM 4.00 can't, and LINK386 links it; LINK386
# warns that there's no automatic data segment, which a flat program doesn't
# need.  LINK386 is an OS/2 program, which BASIC-DOS runs only in protected
# mode (with the libraries in BD\DLL).
#
# FIND16.EXE is a 16-bit OS/2 1.x program (see FIND16.DEF), which also runs
# on OS/2: MASM5 assembles it twice, first with STUB defined, which LINK
# builds as the real-mode program (FIND16.STB) that LINK puts at the start
# of the NE file it builds from the second; MAPSYM makes its symbol file
# (FIND16.SYM, for DEBUG) from the map file that LINK writes.  MAPSYM32 (the
# OS/2 2.0 SDK's MAPSYM 5.01) does the same for the 32-bit programs: it reads
# LINK386's maps, whose offsets are 32 bits, which MAPSYM 4.00 can't.
#
# FIND32.EXE is a 32-bit LE program written in C (FIND32.C): CL386 (the
# Microsoft 386 C Compiler) compiles it without stack checks (/Gs) or library
# names (/Zl), MASM5 assembles its startup code and library (CRT32.ASM, whose
# functions CRT32.H declares), and LINK386 links the two, startup code first.
# CL386 looks for its passes (C1_386.EXE, C2_386.EXE, and C3_386.EXE) in the
# current directory, and BASIC-DOS finds them in PATH$.
#
# The system's include files are in ..\INC, so its macros are available (eg,
# DBGBRK and ASSERT, which assemble code only with "MAKE REL=DEBUG MAKEFILE").
#
REL=FINAL

MEM32.EXE: MEM32.ASM ..\INC\MACROS.INC MEM32.DEF
	MASM5 /D$(REL) /I..\INC $*.ASM,$*.OBJ,NUL;
	LINK386 $*.OBJ,$@,$*.MAP/MAP,,$*.DEF;
	MAPSYM32 $*.MAP
	DEL $*.OBJ
	DEL $*.MAP

FIND16.EXE: FIND16.ASM ..\INC\MACROS.INC ..\INC\OS2.INC FIND16.DEF
	MASM5 /D$(REL) /DSTUB /I..\INC $*.ASM,$*.OBJ,NUL;
	LINK $*.OBJ,$*.STB;
	MASM5 /D$(REL) /I..\INC $*.ASM,$*.OBJ,NUL;
	LINK $*.OBJ,$@/ALIGN:16,$*.MAP/MAP,,$*.DEF;
	MAPSYM $*.MAP
	DEL $*.OBJ
	DEL $*.STB
	DEL $*.MAP

FIND32.EXE: FIND32.C CRT32.ASM CRT32.H FIND32.DEF
	MASM5 CRT32.ASM,CRT32.OBJ,NUL;
	CL386 /c /Gs /Zl $*.C
	LINK386 CRT32.OBJ $*.OBJ,$@,$*.MAP/MAP,,$*.DEF;
	MAPSYM32 $*.MAP
	DEL CRT32.OBJ
	DEL $*.OBJ
	DEL $*.MAP
