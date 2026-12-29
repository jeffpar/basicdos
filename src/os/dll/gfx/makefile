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
# LINK builds NE libraries (the DLL files that the NE loader looks for in
# the system drive's BD\DLL directory, or the one that LIBPATH= names).
# GFX.DLL has graphical functions and components (see SM.INC).
#
LINK=LINK
AFLAGS=/MX /R /D$(REL) /I..\..\INC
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
# change to one rebuilds only the modules that use it.  mk.sh and mkdos.sh keep
# the lists up to date (see tools/misc/mkdeps.js in the repository).
#

#
# The library's module definitions file names it (LIBRARY) and lists the
# functions it exports, with their ordinals.
#
OBJ\GFX.DLL: GFX.ASM ..\..\INC\BIOS.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC ..\..\INC\SM.INC GFX.DEF
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,$@/ALIGN:16,OBJ\$*.MAP/MAP,,$*.DEF;
	DEL OBJ\$*.OBJ
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
