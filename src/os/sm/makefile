#
# BASIC-DOS Session Manager Makefile
#
# @author Jeff Parsons <Jeff@pcjs.org>
# @copyright (c) 2026 Jeff Parsons
# @license MIT <https://basicdos.com/LICENSE.txt>
#
# This file is part of BASIC-DOS, a pcjs.org retro-programming project
#
# SM.EXE is a Microsoft C 4.00 program (see TOOLS\BD\DEMOS\HELLO\MAKEFILE
# for what CL and LINK4 do), with its system calls in SMLIB.ASM and its
# drawing functions in GFX.DLL (see SM.DEF's IMPORTS).  It runs only in
# protected mode, so its stub isn't the NE loader stub, but PMSTUB.EXE (see
# PMSTUB.ASM), which LINK builds and SM.DEF names.
# TOOLS is the tools folder, whose C include files and libraries are in
# DOS\INCLUDE, BD\LIB, and DOS\LIB when MKDOS.BAT or mk.sh builds this (the
# BASIC-DOS libraries first, then Microsoft's, for LIBH.LIB), or in INCLUDE
# and LIB when MK.BAT builds it in SRC on BASICDOS-20MB (where BASIC-DOS's
# libraries replace Microsoft's), so CL and LINK4 get both sets of folders.
# A macro can't end with a backslash, which MAKE takes as a continuation.
#
ASM=MASM5
AFLAGS=/MX /R /D$(REL) /I..\INC
CC=CL
TOOLS=..\..\TOOLS
CFLAGS=/c /FPa /Gs /IINC /I$(TOOLS)\DOS\INCLUDE /I$(TOOLS)\INCLUDE
LINK4=LINK4
LIBS=$(TOOLS)\BD\LIB\+$(TOOLS)\DOS\LIB\+$(TOOLS)\LIB
#
# Use LST=NUL to turn listings off and LST=OBJ\$*.LST to turn them on.
#
LST=NUL

#
# Every module depends on OBJ\INCS, a file that's re-created whenever any
# include file changes, so that every module is rebuilt then, too.
#
OBJ\INCS: ..\INC\DEVAPI.INC ..\INC\DOSAPI.INC ..\INC\MACROS.INC \
	..\INC\SM.INC INC\SM.H
	VER > OBJ\INCS

OBJ\SMLIB.OBJ: SMLIB.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);

OBJ\SM.OBJ: SM.C OBJ\INCS
	$(CC) $(CFLAGS) /FoOBJ\SM.OBJ SM.C

OBJ\PMSTUB.EXE: PMSTUB.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	LINK OBJ\$*.OBJ,$@;

OBJ\SM.EXE: OBJ\SM.OBJ OBJ\SMLIB.OBJ OBJ\PMSTUB.EXE SM.DEF
	$(LINK4) OBJ\SM+OBJ\SMLIB,OBJ\SM.EXE/ALIGN:16,NUL,$(LIBS)\,SM.DEF;
