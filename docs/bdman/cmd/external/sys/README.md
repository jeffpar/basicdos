---
layout: sheet
title: SYS
permalink: /docs/bdman/cmd/external/sys/
---

{% include header.html %}

> SYS *drive*: [/D]

Makes *drive* bootable without reformatting it: SYS copies BASDEV.COM and BASDOS.COM from the root directory of the system drive (the drive that COMMAND.COM was loaded from) to the root directory of *drive*, and COMMAND.COM from the system drive's BD\BIN directory to *drive*'s (creating it, if needed), replacing any copies already there, makes them read-only (and BASDEV.COM and BASDOS.COM hidden system files), and gives *drive*'s boot sector the system drive's boot code, keeping *drive*'s disk parameters.

Since the boot code follows the system files' cluster chains, they don't have to be the first files on the drive, or contiguous, so SYS works on any FAT volume with room for them (including one formatted by another DOS).

If *drive*'s root directory has a COMMAND.COM, *drive* probably boots another DOS, so before changing anything, SYS displays `This command will modify start-up files on drive` *drive* and asks `Are you sure (Y/N)? `, until you answer Y or N.  To be able to boot the other DOS afterward, use `/D`.

SYS writes the boot sector last, so if it can't copy a file (eg, because *drive* is full), the boot sector is unchanged.  If *drive* already has the same boot sector and identical copies of all three files, SYS changes nothing and displays `Drive` *drive* `already contains BASIC-DOS`.

### Dual Booting

`/D` lets a hard disk volume that another DOS (eg, PC DOS) boots from boot BASIC-DOS too: after copying the files, and before changing *drive*'s boot sector, SYS saves a copy of it in *drive*'s root directory as PCBOOT.BIN (a read-only hidden system file).  Then, pressing **Esc** at the volume's boot message (`Hard disk loading...`) boots that copy instead of BASIC-DOS.  BASIC-DOS's own files don't conflict with the other DOS's: its configuration file is CONFIG.BD, and its COMMAND.COM is in BD\BIN, so SYS leaves the root directory's CONFIG.SYS and COMMAND.COM alone.  If PCBOOT.BIN is missing, or its first sector doesn't end with a boot signature (55h AAh), **Esc** is ignored and BASIC-DOS boots as usual.  **Esc** at a diskette's boot message still boots from the hard disk instead, so a diskette's PCBOOT.BIN is never used.

SYS without `/D` leaves any PCBOOT.BIN alone, so it can update the BASIC-DOS files of a volume that dual boots.  `/D` is an error if *drive* already has a PCBOOT.BIN, which SYS never replaces, or BASIC-DOS boot code, since there's no other boot sector to save.

### Messages

- `System transferred`, if SYS succeeds
- `Cannot transfer the system to the system drive`
- `Drive` *drive* `doesn't have a FAT volume`
- `Drive` *drive* `doesn't have BASIC-DOS` *version* `boot code`, for the system drive, if its boot code isn't the running version of BASIC-DOS
- `Drive` *drive* `already has dual-boot`, for `/D`, if it has a PCBOOT.BIN
- `Drive` *drive* `already contains BASIC-DOS`, if there's nothing to change, or for `/D`, if it has BASIC-DOS boot code
- `Unable to copy` *file*
- `Write protect error`
- `Drive not ready`
- `Invalid drive`
- `Unable to transfer the system (error` *n*`)`, for any other error

A missing drive, an unknown switch, a repeated `/D`, or any other argument that isn't a single drive is a [usage error](../../#usage-errors).

Source: [SYS.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/SYS.BAS)

{% include footer.html prev="SORT:../sort/" next="TEE:../tee/" %}
