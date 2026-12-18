## BASIC-DOS Boot Code

`boot.asm` builds `BOOT.COM` (copied to `BOOT1.COM`), which contains the BASIC-DOS boot sector followed by the boot code that doesn't fit in it.  `wboot.asm` builds `WBOOT.COM`, which writes the first 512 bytes of `BOOT1.COM` to the boot sector of the diskette in drive A: (unless `/N` is given) and writes the rest to `BOOT2.COM`, which the [dev](../dev/) makefile puts at the start of `BASDEV.COM`.

`boot32.asm` builds `BOOT32.BIN`, the boot code of a FAT32 volume, which requires an 80386: its first 512 bytes are the volume's boot sector, and the rest goes in reserved sector 3.  `BOOT16.BIN` is a copy of `BOOT1.COM`'s boot sector, so that SYS and FORMAT can make a FAT12 or FAT16 volume bootable even when the system drive's boot sector is `BOOT32.BIN`'s.  Both go in BD\SYS on the 1.44M release diskette.

`WBOOT.COM` is a build tool, not a distribution file.
