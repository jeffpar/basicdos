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
# Each module's rule lists every include file that the module uses, so that a
# change to one rebuilds only the modules that use it (INCS is the ones that
# most modules use).  mk.sh and mkdos.sh keep the lists up to date (see
# tools/misc/mkdeps.js in the repository).
#
INCS=..\INC\BIOS.INC ..\INC\DEVAPI.INC ..\INC\MACROS.INC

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

OBJ\BOOT.COM: BOOT.ASM $(INCS) ..\INC\DISK.INC ..\INC\VERSION.INC
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE

OBJ\BOOT1.COM: OBJ\BOOT.COM
	COPY OBJ\BOOT.COM $@

OBJ\WBOOT.COM: WBOOT.ASM $(INCS) ..\INC\DOSAPI.INC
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
OBJ\BOOT32.BIN: BOOT32.ASM $(INCS) ..\INC\DISK.INC ..\INC\DOS.INC \
	..\INC\VERSION.INC OBJ\WBOOT.COM
	$(ASM) $(AFLAGS) /DDOS32 BOOT32.ASM,OBJ\BOOT32.OBJ,$(LST);
	$(LINK) OBJ\BOOT32.OBJ,OBJ\BOOT32.EXE,OBJ\BOOT32.MAP/MAP;
	$(EXE2BIN) OBJ\BOOT32.EXE OBJ\BOOT32A.COM
	OBJ\WBOOT OBJ\BOOT32A.COM OBJ\BOOT32B.COM /N
	COPY /B OBJ\BOOT32A.COM+OBJ\BOOT32B.COM $@
	DEL OBJ\BOOT32.OBJ
	DEL OBJ\BOOT32.EXE
	DEL OBJ\BOOT32A.COM
	DEL OBJ\BOOT32B.COM
