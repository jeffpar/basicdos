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
# Every module depends on OBJ\INCS, a file that's re-created whenever
# any include file changes, so that every module is rebuilt then, too (MAKE
# has no pseudo-targets, and MS-DOS's COPY would keep the old file's time).
# The exception is VERSION.INC: only the modules that include it depend on
# it, so that a new version rebuilds only those.
#
OBJ\INCS: VI.INC ..\..\INC\8086.INC ..\..\INC\BIOS.INC ..\..\INC\CHKDOS.INC \
	..\..\INC\CPU.INC ..\..\INC\DEV.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DISK.INC ..\..\INC\DOS.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\FPU.INC ..\..\INC\MACROS.INC ..\..\INC\PARSER.INC \
	..\..\INC\UART.INC ..\..\INC\UTIL.INC
	VER > OBJ\INCS

#
# Inference rules in the DOS MAKE utility apparently work only if the files
# are in the same folder.  So for now, each dependency must copy these rules.
#
OBJ\VI.COM: VI.ASM VIBUF.ASM VICMD.ASM VIMOVE.ASM OBJ\INCS
	$(ASM) $(AFLAGS) VI.ASM,OBJ\VI.OBJ,$(LST);
	$(ASM) $(AFLAGS) VIBUF.ASM,OBJ\VIBUF.OBJ,$(LST);
	$(ASM) $(AFLAGS) VICMD.ASM,OBJ\VICMD.OBJ,$(LST);
	$(ASM) $(AFLAGS) VIMOVE.ASM,OBJ\VIMOVE.OBJ,$(LST);
	$(LINK) OBJ\VI.OBJ+OBJ\VIBUF.OBJ+OBJ\VICMD.OBJ+OBJ\VIMOVE.OBJ,OBJ\VI.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\VI.EXE $@
	DEL OBJ\VI.OBJ
	DEL OBJ\VIBUF.OBJ
	DEL OBJ\VICMD.OBJ
	DEL OBJ\VIMOVE.OBJ
	DEL OBJ\VI.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
