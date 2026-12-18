## BASIC-DOS 80386 Kernel

This directory builds `BASDOS32.COM`, the kernel that BASIC-DOS loads instead of `BASDOS.COM` on an 80386 or later, if the boot drive's root directory has it (see `pick_dos` in [devinit.asm](../dev/devinit.asm)).  It has no sources of its own: its makefile assembles the [dos](../dos/) modules with `DOS32` defined, plus `fat32.asm`, so the one set of sources serves both kernels.  With `DOS32` defined, the kernel uses 32-bit registers (through macros in [dos.inc](../inc/dos.inc) that emit operand-size prefixes, since LINK 3.05 can't link 32-bit segments), so it supports volumes with more than 65535 sectors and FAT32 volumes, whose cluster numbers are 32 bits.

[basdos32.lrf](basdos32.lrf) gives the link order, which is the same as [basdos.lrf](../dos/basdos.lrf), with `FAT32.OBJ` added; a module added to one belongs in the other, too.
