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
# Each module's rule lists every include file that the module uses, so that a
# change to one rebuilds only the modules that use it (INCS is the ones that
# most modules use).  mk.sh and mkdos.sh keep the lists up to date (see
# tools/misc/mkdeps.js in the repository).
#
INCS=UTILPROC.INC UTILVARS.INC ..\..\INC\CHKDOS.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC ..\..\INC\UTIL.INC

#
# Inference rules in the DOS MAKE utility apparently work only if the files
# are in the same folder.  So for now, each dependency must copy these rules.
#
OBJ\FIND.COM: FIND.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\HELP.COM: HELP.ASM ..\..\INC\CHKDOS.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\MORE.COM: MORE.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\MOUNT.COM: MOUNT.ASM ..\..\INC\CHKDOS.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\SED.COM: SED.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\SLEEP.COM: SLEEP.ASM ..\..\INC\CHKDOS.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\SORT.COM: SORT.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\TEE.COM: TEE.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\TR.COM: TR.ASM ..\..\INC\CHKDOS.INC ..\..\INC\DEVAPI.INC \
	..\..\INC\DOSAPI.INC ..\..\INC\MACROS.INC
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\UNIQ.COM: UNIQ.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..

OBJ\WC.COM: WC.ASM $(INCS)
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);
	$(LINK) OBJ\$*.OBJ,OBJ\$*.EXE,OBJ\$*.MAP/MAP;
	$(EXE2BIN) OBJ\$*.EXE $@
	DEL OBJ\$*.OBJ
	DEL OBJ\$*.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
