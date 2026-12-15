---
layout: sheet
title: SYS
permalink: /docs/bdman/cmd/external/sys/
---

{% include header.html %}

> SYS *drive*: [/D] [/N]

Makes *drive* bootable without reformatting it: SYS copies BASDEV.COM and BASDOS.COM from the root directory of the system drive (the drive that COMMAND.COM was loaded from) to the root directory of *drive*, and COMMAND.COM from the system drive's BD\BIN directory to *drive*'s (creating it, if needed), replacing any copies already there, makes them read-only (and BASDEV.COM and BASDOS.COM hidden system files), and gives *drive*'s boot sector the system drive's boot code, keeping *drive*'s disk parameters.

Since the boot code follows the system files' cluster chains, they don't have to be the first files on the drive, or contiguous, so SYS works on any FAT volume with room for them (including one formatted by another DOS).

### Dual Booting

`/D` lets a hard disk volume that another DOS (eg, PC DOS) boots from boot BASIC-DOS too: before changing *drive*'s boot sector, SYS saves a copy of it in *drive*'s root directory as PCBOOT.BIN (a read-only hidden system file).  Then, pressing **Esc** at the volume's boot message (`Hard disk loading...`) boots that copy instead of BASIC-DOS.  BASIC-DOS's own files don't conflict with the other DOS's: its configuration file is CONFIG.BD, and its COMMAND.COM is in BD\BIN, so SYS leaves the root directory's CONFIG.SYS and COMMAND.COM alone.  If PCBOOT.BIN is missing, or its first sector doesn't end with a boot signature (55h AAh), **Esc** is ignored and BASIC-DOS boots as usual.  **Esc** at a diskette's boot message still boots from the hard disk instead, so a diskette's PCBOOT.BIN is never used.

SYS without `/D` leaves any PCBOOT.BIN alone, so it can update the BASIC-DOS files of a volume that dual boots.  `/D` on a volume that already has BASIC-DOS boot code is an error, since it would replace the saved boot sector with BASIC-DOS's own.

### Removing the Boot Message

`/N` makes *drive* boot without displaying its boot message (`Diskette loading...`, or `Hard disk loading...` on a hard disk volume, which SYS sets either way) or waiting 2 seconds for a key.  It's the only way to do this, since the message appears before CONFIG.BD is read.  SYS without `/N` restores the message and the wait, regardless of what the system drive's boot code does.

The boot code still checks once for a key, so **Esc**, `P`, `R`, or `-` still work if you press one while the machine is starting up, after its keyboard test.  Pressing a key too early, or holding one down from the start, stops the self-test with a `301` keyboard error.  For settings that apply to every boot, use [CPU=](../../../cfg/#cpu) and [SWITCHAR=](../../../cfg/#switchar) instead.

[FORMAT /S](../format/) also copies the system drive's boot code, so a disk formatted that way boots the same way as the system drive.

### Messages

- `System transferred`, if SYS succeeds
- `Cannot transfer the system to the system drive`
- `Drive` *drive* `doesn't have a FAT volume`
- `Drive` *drive* `doesn't have BASIC-DOS` *version* `boot code`, for the system drive, if its boot code isn't the running version of BASIC-DOS
- `Drive` *drive* `already has BASIC-DOS boot code`, for `/D`
- `Unable to copy` *file*
- `Write protect error`
- `Drive not ready`
- `Invalid drive`
- `Unable to transfer the system (error` *n*`)`, for any other error

A missing drive, an unknown switch, a repeated `/D`, or any other argument that isn't a single drive is a [usage error](../../#usage-errors).

Source: [SYS.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/SYS.BAS)

{% include footer.html prev="SORT:../sort/" next="TEE:../tee/" %}
