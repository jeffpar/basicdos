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
# SERVER.COM depends on OBJ\INCS, a file that's re-created whenever
# any include file changes (MAKE has no pseudo-targets, and MS-DOS's COPY
# would keep the old file's time).
#
OBJ\INCS: SERVER.INC ..\..\INC\CHKDOS.INC ..\..\INC\DEV.INC ..\..\INC\DISK.INC \
	..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC ..\..\INC\LMRESP.INC \
	..\..\INC\MACROS.INC
	VER > OBJ\INCS

OBJ\SERVER.OBJ: SERVER.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\SRVCMD.OBJ: SRVCMD.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\SERVER.COM: OBJ\SERVER.OBJ OBJ\SRVCMD.OBJ MAKEFILE
	$(LINK) OBJ\SERVER.OBJ+OBJ\SRVCMD.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
