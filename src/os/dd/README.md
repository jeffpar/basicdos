## BASIC-DOS Installable Device Drivers

This directory contains the installable device drivers, which CONFIG.SYS loads with `DEVICE=` lines.  Each driver has its own subdirectory, with its own makefile and `OBJ` folder; [dbg](dbg/) is the serial debugger (`DEBUG.COM`), and [vdisk](vdisk/) is the RAM disk (`VDISK.SYS`).
