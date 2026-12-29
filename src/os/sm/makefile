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
# DOS\INC and BD\LIB when MKDOS.BAT or mk.sh builds this, or in INC
# and LIB when MK.BAT builds it in SRC on BASICDOS-20MB, so CL and LINK get
# both sets of folders.
#
ASM=MASM5
AFLAGS=/MX /R /D$(REL) /I..\INC
CC=CL
TOOLS=..\..\TOOLS
CFLAGS=/c /FPa /Gs /IINC /I$(TOOLS)\DOS\INC /I$(TOOLS)\INC
LINK=LINK
LIBS=$(TOOLS)\BD\LIB\+$(TOOLS)\LIB
#
# Use LST=NUL to turn listings off and LST=OBJ\$*.LST to turn them on.
#
LST=NUL
#
# MAPSYM writes a program's symbol file (for DEBUG) in the current directory,
# from its MAP file, so each rule runs it in OBJ.
#
MAPSYM=MAPSYM

#
# Each module's rule lists every include file that the module uses, so that a
# change to one rebuilds only the modules that use it (INCS is the ones that
# most modules use).  mk.sh and mkdos.sh keep the lists up to date (see
# tools/misc/mkdeps.js in the repository).
#
INCS=

OBJ\SMLIB.OBJ: SMLIB.ASM ..\INC\DEVAPI.INC ..\INC\DOSAPI.INC \
	..\INC\MACROS.INC ..\INC\SM.INC
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);

OBJ\SM.OBJ: SM.C INC\SM.H
	$(CC) $(CFLAGS) /FoOBJ\SM.OBJ SM.C

OBJ\PMSTUB.EXE: PMSTUB.ASM ..\INC\DOSAPI.INC ..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,$@;

OBJ\SM.EXE: OBJ\SM.OBJ OBJ\SMLIB.OBJ OBJ\PMSTUB.EXE SM.DEF
	$(LINK) OBJ\SM+OBJ\SMLIB,OBJ\SM.EXE/ALIGN:16,OBJ\$*.MAP/MAP,$(LIBS)\,SM.DEF;
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
