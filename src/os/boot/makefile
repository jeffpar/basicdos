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
AFLAGS=/MX /R /D$(REL) /I..\INC
#
# Use LST=NUL to turn listings off and LST=OBJ\$*.LST to turn them on.
#
LST=NUL

#
# Every module depends on OBJ\INCS, a file that's re-created whenever
# any include file changes, so that every module is rebuilt then, too (MAKE
# has no pseudo-targets, and MS-DOS's COPY would keep the old file's time).
# The exception is VERSION.INC: only the modules that include it depend on
# it, so that a new version rebuilds only those.
#
OBJ\INCS: ..\INC\8086.INC ..\INC\BIOS.INC ..\INC\CPU.INC ..\INC\DEV.INC \
	..\INC\DEVAPI.INC ..\INC\DISK.INC ..\INC\DOS.INC ..\INC\DOSAPI.INC \
	..\INC\FPU.INC ..\INC\MACROS.INC ..\INC\PARSER.INC ..\INC\UART.INC \
	..\INC\UTIL.INC
	VER > OBJ\INCS

#
# Inference rules in the DOS MAKE utility apparently work only if the files
# are in the same folder.  So for now, each dependency must copy these rules.
#
.ASM.COM:
	$(ASM) $(AFLAGS) $*.ASM,$*.OBJ,$(LST);
	$(LINK) $*.OBJ,$*.EXE,$*.MAP/MAP;
	$(EXE2BIN) $*.EXE $@
	DEL $*.OBJ
	DEL $*.EXE

OBJ\BOOT.COM: BOOT.ASM OBJ\INCS ..\INC\VERSION.INC
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE

OBJ\BOOT1.COM: OBJ\BOOT.COM
	COPY OBJ\BOOT.COM $@

OBJ\WBOOT.COM: WBOOT.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE

#
# BOOT16.BIN is the same boot sector as BOOT1.COM, which SYS and FORMAT write
# to a FAT12 or FAT16 volume when the system drive's boot sector is BOOT32's.
#
OBJ\BOOT16.BIN: OBJ\BOOT.COM OBJ\WBOOT.COM
	COPY OBJ\BOOT.COM $@
	OBJ\WBOOT $@ OBJ\BOOT16B.COM /N
	DEL OBJ\BOOT16B.COM

#
# BOOT32.BIN is the boot sector for FAT32 volumes, followed by the rest of its
# boot code (see BOOT32.ASM), without the space that WBOOT removes between them.
#
OBJ\BOOT32.BIN: BOOT32.ASM OBJ\INCS ..\INC\VERSION.INC OBJ\WBOOT.COM
	$(ASM) $(AFLAGS) /DDOS32 BOOT32.ASM,OBJ\BOOT32.OBJ,$(LST);
	$(LINK) OBJ\BOOT32.OBJ,OBJ\BOOT32.EXE,OBJ\BOOT32.MAP/MAP;
	$(EXE2BIN) OBJ\BOOT32.EXE OBJ\BOOT32A.COM
	OBJ\WBOOT OBJ\BOOT32A.COM OBJ\BOOT32B.COM /N
	COPY /B OBJ\BOOT32A.COM+OBJ\BOOT32B.COM $@
	DEL OBJ\BOOT32.OBJ
	DEL OBJ\BOOT32.EXE
	DEL OBJ\BOOT32A.COM
	DEL OBJ\BOOT32B.COM
