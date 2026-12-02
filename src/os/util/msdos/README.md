## BASIC-DOS MSDOS Utility

This directory contains the source for `MSDOS.COM` (`MSDOS [version] [program [arguments]]`), which runs a command (or a COMMAND shell) with DOS services that some real-mode programs need but BASIC-DOS doesn't provide itself, by hooking INT 21h (eg, Load Overlay, a DOS version, and full program names in environments) and INT 2Fh (the MSCDEX functions, if there's a CD-ROM drive, and the batch file functions with which COMMAND lets it run BAT files as DOS does).  In protected mode on an 80386, it runs itself in a V86 machine.
