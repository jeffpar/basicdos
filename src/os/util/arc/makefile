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
# ARCHIVE.COM depends on OBJ\INCS, a file that's re-created whenever any
# include file changes (MAKE has no pseudo-targets, and MS-DOS's COPY would
# keep the old file's time).
#
OBJ\INCS: ARC.INC ..\..\INC\CHKDOS.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC
	VER > OBJ\INCS

OBJ\ARCHIVE.OBJ: ARCHIVE.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCDIR.OBJ: ARCDIR.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCSORT.OBJ: ARCSORT.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCIO.OBJ: ARCIO.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\UNARC.OBJ: UNARC.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\UNZIP.OBJ: UNZIP.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCADD.OBJ: ARCADD.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCENC.OBJ: ARCENC.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCIMG.OBJ: ARCIMG.ASM OBJ\INCS ..\..\INC\DISK.INC
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCDATA.OBJ: ARCDATA.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,$@,$(LST);

OBJ\ARCHIVE.COM: OBJ\ARCHIVE.OBJ OBJ\ARCDIR.OBJ OBJ\ARCSORT.OBJ OBJ\ARCIO.OBJ \
	OBJ\UNARC.OBJ OBJ\UNZIP.OBJ OBJ\ARCADD.OBJ OBJ\ARCENC.OBJ \
	OBJ\ARCIMG.OBJ OBJ\ARCDATA.OBJ MAKEFILE ARCHIVE.LRF
	$(LINK) @ARCHIVE.LRF
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
