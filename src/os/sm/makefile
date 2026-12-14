#
# BASIC-DOS Session Manager Makefile
#
# @author Jeff Parsons <Jeff@pcjs.org>
# @copyright (c) 2026 Jeff Parsons
# @license MIT <https://basicdos.com/LICENSE.txt>
#
# This file is part of BASIC-DOS, a pcjs.org retro-programming project
#
# SM.EXE is a Microsoft C 4.00 program (see TOOLS\BD\DEMOS\HELLO\MAKEFILE
# for what CL and LINK4 do), with its system calls in SMLIB.ASM and its
# drawing functions in GFX.DLL (see SM.DEF's IMPORTS).  It runs only in
# protected mode, so it has no NE loader stub.
# CINC names the C include files, and BDLIB and MSLIB the libraries (the
# BASIC-DOS libraries first, then Microsoft's, for LIBH.LIB); a macro can't
# end with a backslash, which MAKE takes as a line continuation.
#
ASM=MASM5
AFLAGS=/MX /R /D$(REL) /I..\INC
CC=CL
CINC=..\..\TOOLS\DOS\INCLUDE
CFLAGS=/c /FPa /Gs /IINC /I$(CINC)
LINK4=LINK4
BDLIB=..\..\TOOLS\BD\LIB
MSLIB=..\..\TOOLS\DOS\LIB
#
# Use LST=NUL to turn listings off and LST=OBJ\$*.LST to turn them on.
#
LST=NUL

#
# Every module depends on OBJ\INCS, a file that's re-created whenever any
# include file changes, so that every module is rebuilt then, too.
#
OBJ\INCS: ..\INC\DEVAPI.INC ..\INC\DOSAPI.INC ..\INC\MACROS.INC \
	..\INC\SM.INC INC\SM.H
	VER > OBJ\INCS

OBJ\SMLIB.OBJ: SMLIB.ASM OBJ\INCS
	$(ASM) $(AFLAGS) $*.ASM,OBJ\$*.OBJ,$(LST);

OBJ\SM.OBJ: SM.C OBJ\INCS
	$(CC) $(CFLAGS) /FoOBJ\SM.OBJ SM.C

OBJ\SM.EXE: OBJ\SM.OBJ OBJ\SMLIB.OBJ SM.DEF
	$(LINK4) OBJ\SM+OBJ\SMLIB,OBJ\SM.EXE/ALIGN:16,NUL,$(BDLIB)\+$(MSLIB)\,SM.DEF;
