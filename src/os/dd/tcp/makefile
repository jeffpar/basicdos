#
# BASIC-DOS TCP/IP Driver (TCP.SYS) Makefile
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
# change to one rebuilds only the modules that use it.  mk.sh and mkdos.sh keep
# the lists up to date (see tools/misc/mkdeps.js in the repository).
#

OBJ\TCP.OBJ: TCP.ASM TCP.INC ..\..\INC\BIOS.INC ..\..\INC\CPU.INC \
	..\..\INC\DEV.INC ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\ETH.INC ..\..\INC\MACROS.INC ..\..\INC\UART.INC
	$(ASM) $(AFLAGS) TCP.ASM,$@,$(LST);

OBJ\TCPNET.OBJ: TCPNET.ASM TCP.INC ..\..\INC\BIOS.INC ..\..\INC\CPU.INC \
	..\..\INC\DEV.INC ..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC \
	..\..\INC\ETH.INC ..\..\INC\MACROS.INC ..\..\INC\UART.INC
	$(ASM) $(AFLAGS) TCPNET.ASM,$@,$(LST);

OBJ\TCP.SYS: OBJ\TCP.OBJ OBJ\TCPNET.OBJ MAKEFILE
	$(LINK) OBJ\TCP+OBJ\TCPNET,OBJ\TCP.EXE,OBJ\TCP.MAP/MAP;
	$(EXE2BIN) OBJ\TCP.EXE $@
	DEL OBJ\TCP.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
