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
# These provide OS/2 1.x functions (see OS2.INC).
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
# Every module depends on OBJ\INCS, a file that's re-created whenever
# any include file changes, so that every module is rebuilt then, too (MAKE
# has no pseudo-targets, and MS-DOS's COPY would keep the old file's time).
# The exception is VERSION.INC: only the modules that include it depend on
# it, so that a new version rebuilds only those.
#
OBJ\INCS: ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC ..\..\INC\OS2.INC
	VER > OBJ\INCS

#
# Each library has a module definitions file that names it (LIBRARY) and
# lists the functions it exports, with their ordinals.
#
OBJ\DOSCALLS.DLL: DOSCALLS.ASM DOSCALLS.DEF OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,$@/ALIGN:16,OBJ\$*.MAP/MAP,,$*.DEF;
	DEL OBJ\$*.OBJ
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\KBDCALLS.DLL: KBDCALLS.ASM KBDCALLS.DEF OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,$@/ALIGN:16,OBJ\$*.MAP/MAP,,$*.DEF;
	DEL OBJ\$*.OBJ
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\MSG.DLL: MSG.ASM MSG.DEF OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,$@/ALIGN:16,OBJ\$*.MAP/MAP,,$*.DEF;
	DEL OBJ\$*.OBJ
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\NLS.DLL: NLS.ASM NLS.DEF OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,$@/ALIGN:16,OBJ\$*.MAP/MAP,,$*.DEF;
	DEL OBJ\$*.OBJ
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
