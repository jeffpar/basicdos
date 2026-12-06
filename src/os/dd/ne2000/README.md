## BASIC-DOS NE2000 Driver

This directory contains the source for `NE2000.SYS`, the driver for a Novell NE2000 (or compatible) Ethernet adapter, which a `DEVICE=` line in CONFIG.SYS loads (eg, `DEVICE=EXT\\SYS\\NE2000.SYS`, optionally followed by the adapter's port in hex; 300 by default).  If no adapter answers, the driver isn't installed, so the same CONFIG.SYS works on machines without one.

The driver is a character device named `ETH`, but it fails every request; instead, [TCP.SYS](../tcp/) finds it in the driver list and calls the far entries that follow its header (see `ETHX` in `eth.inc` in [inc](../../inc/)), to send frames and to read received frames from the adapter's memory a piece at a time, so the driver needs no frame buffer.  It polls instead of using the adapter's interrupt.  `ne2000.inc` has the DP8390 definitions that only this driver uses.
