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
# OBJ\INCS is a file that's re-created whenever any include file
# changes, so that the modules are rebuilt then, too.
#
OBJ\INCS: TCP.INC ..\..\INC\BIOS.INC ..\..\INC\CPU.INC ..\..\INC\DEV.INC \
	..\..\INC\DEVAPI.INC ..\..\INC\DOSAPI.INC ..\..\INC\ETH.INC \
	..\..\INC\MACROS.INC ..\..\INC\UART.INC
	VER > OBJ\INCS

OBJ\TCP.OBJ: TCP.ASM OBJ\INCS
	$(ASM) $(AFLAGS) TCP.ASM,$@,$(LST);

OBJ\TCPNET.OBJ: TCPNET.ASM OBJ\INCS
	$(ASM) $(AFLAGS) TCPNET.ASM,$@,$(LST);

OBJ\TCP.SYS: OBJ\TCP.OBJ OBJ\TCPNET.OBJ MAKEFILE
	$(LINK) OBJ\TCP+OBJ\TCPNET,OBJ\TCP.EXE,OBJ\TCP.MAP/MAP;
	$(EXE2BIN) OBJ\TCP.EXE $@
	DEL OBJ\TCP.EXE
	CD OBJ
	$(MAPSYM) $*.MAP
	CD ..
