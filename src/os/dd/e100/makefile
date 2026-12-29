#
# BASIC-DOS E100 Driver (E100.SYS) Makefile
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

OBJ\E100.OBJ: E100.ASM E100.INC ..\..\INC\BIOS.INC ..\..\INC\CPU.INC \
	..\..\INC\DEV.INC ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\ETH.INC ..\..\INC\MACROS.INC ..\..\INC\PCI.INC \
	..\..\INC\VERSION.INC
	$(ASM) $(AFLAGS) E100.ASM,$@,$(LST);

OBJ\E100.SYS: OBJ\E100.OBJ MAKEFILE
	$(LINK) OBJ\E100,OBJ\E100.EXE,OBJ\E100.MAP/MAP;
	$(EXE2BIN) OBJ\E100.EXE $@
	DEL OBJ\E100.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
