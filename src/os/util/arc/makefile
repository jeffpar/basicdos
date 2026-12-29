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
# change to one rebuilds only the modules that use it (INCS is the ones that
# most modules use).  mk.sh and mkdos.sh keep the lists up to date (see
# tools/misc/mkdeps.js in the repository).
#
INCS=ARC.INC ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC

OBJ\ARCHIVE.OBJ: ARCHIVE.ASM $(INCS) ..\..\INC\CHKDOS.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCDIR.OBJ: ARCDIR.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCSORT.OBJ: ARCSORT.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCIO.OBJ: ARCIO.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\UNARC.OBJ: UNARC.ASM ARC.INC ..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\UNZIP.OBJ: UNZIP.ASM ARC.INC ..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCADD.OBJ: ARCADD.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCENC.OBJ: ARCENC.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCIMG.OBJ: ARCIMG.ASM ARC.INC ..\..\INC\DISK.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARC7Z.OBJ: ARC7Z.ASM ARC7Z.INC ARC.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\UN7Z.OBJ: UN7Z.ASM ARC7Z.INC ARC.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCDATA.OBJ: ARCDATA.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCHIVE.COM: OBJ\ARCHIVE.OBJ OBJ\ARCDIR.OBJ OBJ\ARCSORT.OBJ OBJ\ARCIO.OBJ \
	OBJ\UNARC.OBJ OBJ\UNZIP.OBJ OBJ\ARCADD.OBJ OBJ\ARCENC.OBJ \
	OBJ\ARCIMG.OBJ OBJ\ARC7Z.OBJ OBJ\UN7Z.OBJ OBJ\ARCDATA.OBJ MAKEFILE \
	ARCHIVE.LRF
	$(LINK) @ARCHIVE.LRF
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
