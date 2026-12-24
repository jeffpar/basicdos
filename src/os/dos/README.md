## BASIC-DOS Kernel

This directory contains the sources for `BASDOS.COM`, the BASIC-DOS kernel and second system file: the DOS interrupt entry points (`dosints.asm`), file, disk, FAT, and buffer services, memory, process, and session management, the NE and LE program loaders (`neload.asm`, with `nelib.asm` for its libraries, and `leload.asm`), support for ring 3 programs and protected-mode faults, and system initialization (`sysinit.asm`, which processes CONFIG.BD, and `drvinit.asm`, which loads installable device drivers), and `devload.asm`, which loads a device's driver from BD\SYS the first time the device is opened.

The [dos32](../dos32/) makefile assembles the same modules with `DOS32` defined to build `BASDOS32.COM`, the kernel for 80386 systems, plus `fat32.asm` and `lfn.asm` (long filenames), which only that kernel has.  [basdos.lrf](basdos.lrf) gives the link order.  `sprintf.asm` is also linked into a few test programs in [tests](../../tests/).
