## BASIC-DOS OS/2 Libraries

This directory contains the NE libraries that provide OS/2 1.x functions to protected-mode NE programs (see `../../inc/os2.inc`): `DOSCALLS.DLL`, which turns OS/2's DOSCALLS functions into DOS calls, and `KBDCALLS.DLL`, `MSG.DLL`, and `NLS.DLL`, each with the one function that LINK386 imports from that module.  DOSCALLS's data is `DATA MULTIPLE`, so each session has its own copy (see [NE Libraries](../)).
