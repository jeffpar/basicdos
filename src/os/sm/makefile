#
# BASIC-DOS Session Manager Makefile
#
# @author Jeff Parsons <Jeff@pcjs.org>
# @copyright (c) 2026 Jeff Parsons
# @license MIT <https://basicdos.com/LICENSE.txt>
#
# This file is part of BASIC-DOS, a pcjs.org retro-programming project
#
# SM.EXE is a Microsoft C program (see TOOLS\BD\DEMOS\HELLO\MAKEFILE
# for what CL and LINK do), with its system calls in SMLIB.ASM and its
# drawing functions in GFX.DLL (see SM.DEF's IMPORTS).  It runs only in
# protected mode, so its stub isn't the NE loader stub, but PMSTUB.EXE (see
# PMSTUB.ASM), which LINK builds and SM.DEF names.
# TOOLS is the tools folder, whose C include files and libraries are in
# DOS\INCLUDE and BD\LIB when MKDOS.BAT or mk.sh builds this, or in INCLUDE
# and LIB when MK.BAT builds it in SRC on BASICDOS-20MB, so CL and LINK get
# both sets of folders.
#
ASM=MASM5
AFLAGS=/MX /R /D$(REL) /I..\INC
CC=CL
TOOLS=..\..\TOOLS
CFLAGS=/c /FPa /Gs /IINC /I$(TOOLS)\DOS\INCLUDE /I$(TOOLS)\INCLUDE
LINK=LINK
LIBS=$(TOOLS)\BD\LIB\+$(TOOLS)\LIB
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
	$(LINK) OBJ\$*.OBJ,$@;

OBJ\SM.EXE: OBJ\SM.OBJ OBJ\SMLIB.OBJ OBJ\PMSTUB.EXE SM.DEF
	$(LINK) OBJ\SM+OBJ\SMLIB,OBJ\SM.EXE/ALIGN:16,NUL,$(LIBS)\,SM.DEF;
