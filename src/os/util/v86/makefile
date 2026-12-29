#
# BASIC-DOS Makefile
#
# @author Jeff Parsons <Jeff@pcjs.org>
# @copyright (c) 2020-2026 Jeff Parsons
# @license MIT <https://basicdos.com/LICENSE.txt>
#
# This file is part of BASIC-DOS, a pcjs.org retro-programming project
#
# MASM5 is MASM 5.10B; use ASM=MASM on MAKE's command line to assemble with
# MASM 4.00 instead.
#
ASM=MASM5
LINK=LINK
EXE2BIN=EXE2BIN
AFLAGS=/MX /R /D$(REL) /I. /I..\..\INC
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
# V86UTIL.OBJ must be linked last, since the heap (VARS) follows it.
#
OBJ\V86.COM: V86.ASM V86BIOS.ASM V86DOS.ASM V86HW.ASM V86PROC.ASM V86UTIL.ASM \
	V86HOST.INC ..\..\INC\8086.INC ..\..\INC\BIOS.INC \
	..\..\INC\CHKDOS.INC ..\..\INC\CPU.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DOSAPI.INC ..\..\INC\FPU.INC ..\..\INC\MACROS.INC \
	..\..\INC\PARSER.INC ..\..\INC\SND.INC ..\..\INC\V86.INC MAKEFILE
	$(ASM) $(AFLAGS) V86.ASM,OBJ\V86.OBJ,$(LST);
	$(ASM) $(AFLAGS) V86BIOS.ASM,OBJ\V86BIOS.OBJ,$(LST);
	$(ASM) $(AFLAGS) V86DOS.ASM,OBJ\V86DOS.OBJ,$(LST);
	$(ASM) $(AFLAGS) V86HW.ASM,OBJ\V86HW.OBJ,$(LST);
	$(ASM) $(AFLAGS) V86PROC.ASM,OBJ\V86PROC.OBJ,$(LST);
	$(ASM) $(AFLAGS) V86UTIL.ASM,OBJ\V86UTIL.OBJ,$(LST);
	$(LINK) OBJ\V86+OBJ\V86BIOS+OBJ\V86DOS+OBJ\V86HW+OBJ\V86PROC+OBJ\V86UTIL,OBJ\V86.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\V86.EXE $@
	DEL OBJ\V86.OBJ
	DEL OBJ\V86BIOS.OBJ
	DEL OBJ\V86DOS.OBJ
	DEL OBJ\V86HW.OBJ
	DEL OBJ\V86PROC.OBJ
	DEL OBJ\V86UTIL.OBJ
	DEL OBJ\V86.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
