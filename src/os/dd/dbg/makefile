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
# Every module depends on OBJ\INCS, a file that's re-created whenever
# any include file changes, so that every module is rebuilt then, too (MAKE
# has no pseudo-targets, and MS-DOS's COPY would keep the old file's time).
# The exception is VERSION.INC: only the modules that include it depend on
# it, so that a new version rebuilds only those.
#
OBJ\INCS: ..\..\INC\8086.INC ..\..\INC\BIOS.INC ..\..\INC\CHKDOS.INC \
	..\..\INC\CPU.INC ..\..\INC\DEV.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DISK.INC ..\..\INC\DOS.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\FPU.INC ..\..\INC\MACROS.INC ..\..\INC\PARSER.INC \
	..\..\INC\SYM.INC ..\..\INC\SYMAPI.INC ..\..\INC\UART.INC \
	..\..\INC\UTIL.INC ..\..\INC\V86.INC
	VER > OBJ\INCS

OBJ\DBGDEV.OBJ: DBGDEV.ASM OBJ\INCS
	$(ASM) $(AFLAGS) DBGDEV.ASM,$@,$(LST);

OBJ\DBGVEC.OBJ: DBGVEC.ASM OBJ\INCS
	$(ASM) $(AFLAGS) DBGVEC.ASM,$@,$(LST);

OBJ\DBGDIS.OBJ: DBGDIS.ASM OBJ\INCS
	$(ASM) $(AFLAGS) DBGDIS.ASM,$@,$(LST);

OBJ\DBGCMD.OBJ: DBGCMD.ASM OBJ\INCS
	$(ASM) $(AFLAGS) DBGCMD.ASM,$@,$(LST);

OBJ\DBGMAP.OBJ: DBGMAP.ASM OBJ\INCS
	$(ASM) $(AFLAGS) DBGMAP.ASM,$@,$(LST);

OBJ\DBGSYM.OBJ: DBGSYM.ASM OBJ\INCS
	$(ASM) $(AFLAGS) DBGSYM.ASM,$@,$(LST);

OBJ\DBGINIT.OBJ: DBGINIT.ASM DEBUG.INC OBJ\INCS ..\..\INC\VERSION.INC
	$(ASM) $(AFLAGS) DBGINIT.ASM,$@,$(LST);

OBJ\DBGR3.OBJ: DBGR3.ASM DEBUG.INC ..\..\INC\LELOAD.INC OBJ\INCS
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
