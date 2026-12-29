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

OBJ\MSDOS.OBJ: MSDOS.ASM MSDOS.INC ..\..\INC\CHKDOS.INC ..\..\INC\CPU.INC \
	..\..\INC\DEV.INC ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\BATCH.OBJ: BATCH.ASM MSDOS.INC ..\..\INC\BIOS.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC ..\..\INC\PARSER.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\MSDOS.COM: OBJ\MSDOS.OBJ OBJ\BATCH.OBJ MAKEFILE
	$(LINK) OBJ\MSDOS.OBJ+OBJ\BATCH.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
