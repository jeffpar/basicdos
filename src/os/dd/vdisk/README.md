## BASIC-DOS Virtual Disk Driver

This directory contains the source for `VDISK.SYS`, an installable block device driver (a `DEVICE=` line in CONFIG.SYS) that makes a RAM disk, as PC DOS's VDISK.SYS did, in conventional memory or, with `/E`, extended memory.  `vdisk.asm` is the entire driver: its resident request handler and BPB, followed by its initialization code, which parses the arguments, sizes the volume, allocates its memory from CPU, formats it, and reports the results.
