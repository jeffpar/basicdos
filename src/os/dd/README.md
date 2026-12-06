## BASIC-DOS Installable Device Drivers

This directory contains the installable device drivers, which CONFIG.SYS loads with `DEVICE=` lines, or which the kernel loads from **EXT\\SYS** (where they all go) the first time their device is opened.  Each driver has its own subdirectory, with its own makefile and `OBJ` folder; [dbg](dbg/) is the serial debugger (`DEBUG.COM`), [vdisk](vdisk/) is the RAM disk (`VDISK.SYS`), [tcp](tcp/) is the TCP/IP driver (`TCP.SYS`), and [ne2000](ne2000/) is the NE2000 network adapter driver (`NE2000.SYS`), which `TCP.SYS` uses when it's loaded.
