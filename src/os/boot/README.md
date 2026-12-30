## BASIC-DOS Boot Code

`boot.asm` builds `BOOT.COM` (copied to `BOOT1.COM`), which contains the BASIC-DOS boot sector followed by the boot code that doesn't fit in it.  `wboot.asm` builds `WBOOT.COM`, which writes the first 512 bytes of `BOOT1.COM` to the boot sector of the diskette in drive A: (unless `/N` is given) and writes the rest to `BOOT2.COM`, which the [dev](../dev/) makefile puts at the start of `BDIO.SYS`.

`boot32.asm` builds the boot code of a FAT32 volume, which requires an 80386, and which SYS and FORMAT get from `BDBOOT32.SYS`: its first 512 bytes are the volume's boot sector, the next 512 are a copy of `BOOT1.COM`'s boot sector, and the rest is the FAT32 boot code that goes in the volume's reserved sector 3.  SYS and FORMAT normally give any other volume the system drive's own boot sector, but when the system drive is a FAT32 volume, they use the copy in `BDBOOT32.SYS`.  Every disk with `BDOS32.SYS` has `BDBOOT32.SYS` after it in the root directory.

`WBOOT.COM` is a build tool, not a distribution file.
