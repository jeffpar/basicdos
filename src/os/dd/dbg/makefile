#
# BASIC-DOS Serial Debugger (DEBUG.COM) Makefile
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
# change to one rebuilds only the modules that use it (INCS is the ones that
# most modules use).  mk.sh and mkdos.sh keep the lists up to date (see
# tools/misc/mkdeps.js in the repository).
#
INCS=..\..\INC\BIOS.INC ..\..\INC\CPU.INC ..\..\INC\DEV.INC \
	..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC \
	..\..\INC\UART.INC

OBJ\DBGDEV.OBJ: DBGDEV.ASM $(INCS) ..\..\INC\V86.INC
	$(ASM) $(AFLAGS) DBGDEV.ASM,$@,$(LST);

OBJ\DBGVEC.OBJ: DBGVEC.ASM ..\..\INC\BIOS.INC ..\..\INC\CPU.INC \
	..\..\INC\DEVAPI.INC ..\..\INC\DOS.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) DBGVEC.ASM,$@,$(LST);

OBJ\DBGDIS.OBJ: DBGDIS.ASM ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) DBGDIS.ASM,$@,$(LST);

OBJ\DBGCMD.OBJ: DBGCMD.ASM $(INCS) ..\..\INC\DISK.INC ..\..\INC\DOS.INC
	$(ASM) $(AFLAGS) DBGCMD.ASM,$@,$(LST);

OBJ\DBGMAP.OBJ: DBGMAP.ASM $(INCS) ..\..\INC\8086.INC ..\..\INC\V86.INC
	$(ASM) $(AFLAGS) DBGMAP.ASM,$@,$(LST);

OBJ\DBGSYM.OBJ: DBGSYM.ASM ..\..\INC\CPU.INC ..\..\INC\DEV.INC \
	..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC \
	..\..\INC\SYM.INC ..\..\INC\SYMAPI.INC ..\..\INC\V86.INC
	$(ASM) $(AFLAGS) DBGSYM.ASM,$@,$(LST);

OBJ\DBGINIT.OBJ: DBGINIT.ASM $(INCS) DEBUG.INC ..\..\INC\CHKDOS.INC \
	..\..\INC\SYM.INC ..\..\INC\SYMAPI.INC ..\..\INC\VERSION.INC
	$(ASM) $(AFLAGS) DBGINIT.ASM,$@,$(LST);

OBJ\DBGR3.OBJ: DBGR3.ASM DEBUG.INC ..\..\INC\CPU.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\LELOAD.INC ..\..\INC\MACROS.INC ..\..\INC\SYM.INC \
	..\..\INC\V86.INC
	$(ASM) $(AFLAGS) DBGR3.ASM,$@,$(LST);

#
# DBGINIT.OBJ and DBGR3.OBJ must come last, in that order, since a driver
# keeps only the code of the modules before them (up to resident_end, which
# is at the start of DBGINIT.OBJ), and DBGR3.OBJ ends with the COMDATA.
#
OBJ\DEBUG.COM: OBJ\DBGDEV.OBJ OBJ\DBGVEC.OBJ OBJ\DBGDIS.OBJ OBJ\DBGCMD.OBJ \
	OBJ\DBGMAP.OBJ OBJ\DBGSYM.OBJ OBJ\DBGINIT.OBJ OBJ\DBGR3.OBJ \
	MAKEFILE DEBUG.LRF
	$(LINK) @$*.LRF
	$(EXE2BIN) OBJ\DBGDEV.EXE $@
	DEL OBJ\DBGDEV.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
