#
# BASIC-DOS Makefile
#
# @author Jeff Parsons <Jeff@pcjs.org>
# @copyright (c) 2026 Jeff Parsons
# @license MIT <https://basicdos.com/LICENSE.txt>
#
# This file is part of BASIC-DOS, a pcjs.org retro-programming project
#
# MASM5 is MASM 5.10B; use ASM=MASM on MAKE's command line to assemble with
# MASM 4.00 instead.
#
ASM=MASM5
#
# LINK4 builds NE libraries (the DLL files that the NE loader looks for in
# the system drive's EXT\DLL directory, or the one that LIBPATH= names).
# GFX.DLL has graphical functions and components (see SM.INC).
#
LINK4=LINK4
AFLAGS=/MX /R /D$(REL) /I..\..\INC
#
# Use LST=NUL to turn listings off and LST=OBJ\$*.LST to turn them on.
#
LST=NUL

#
# Every module depends on OBJ\INCS, a file that's re-created whenever
# any include file changes, so that every module is rebuilt then, too (MAKE
# has no pseudo-targets, and MS-DOS's COPY would keep the old file's time).
#
OBJ\INCS: ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC ..\..\INC\SM.INC
	VER > OBJ\INCS

#
# The library's module definitions file names it (LIBRARY) and lists the
# functions it exports, with their ordinals.
#
OBJ\GFX.DLL: GFX.ASM GFX.DEF OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK4) OBJ\$*.OBJ,$@/ALIGN:16,NUL,,$*.DEF;
	DEL OBJ\$*.OBJ
