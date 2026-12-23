#
# BASIC-DOS NE2000 Driver (NE2000.SYS) Makefile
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
# OBJ\INCS is a file that's re-created whenever any include file
# changes, so that the module is rebuilt then, too.
#
OBJ\INCS: ..\..\INC\DEV.INC ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\ETH.INC ..\..\INC\MACROS.INC ..\..\INC\VERSION.INC \
	NE2000.INC
	VER > OBJ\INCS

OBJ\NE2000.OBJ: NE2000.ASM OBJ\INCS
	$(ASM) $(AFLAGS) NE2000.ASM,$@,$(LST);

OBJ\NE2000.SYS: OBJ\NE2000.OBJ MAKEFILE
	$(LINK) OBJ\NE2000,OBJ\NE2000.EXE,OBJ\NE2000.MAP/MAP;
	$(EXE2BIN) OBJ\NE2000.EXE $@
	DEL OBJ\NE2000.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
