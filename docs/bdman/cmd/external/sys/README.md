---
layout: sheet
title: SYS
permalink: /docs/bdman/cmd/external/sys/
---

{% include header.html %}

> SYS *drive*: [/B] [/D]

Makes *drive* bootable, and ready to use, without reformatting it.  From the system drive (the drive that COMMAND.COM was loaded from), SYS:

1. creates a BDSYS in the root directory of *drive*, unless it already has one, that sets PATH$ to the BIN, BAS, DEMOS, and SAMPLES directories in *drive*'s BD directory, and starts one session
2. copies BDIO.SYS (BASIC Device I/O) and BDOS.SYS (BASIC Disk Operating System) to the root directory of *drive* (as read-only hidden system files), and BDOS32.SYS, the BASIC Disk Operating System for an 80386 or later, and its FAT32 boot code, BDBOOT32.SYS (see [Large Volumes](../format/#large-volumes)), if the system drive has them and *drive* is larger than a 720K diskette (or is a FAT32 volume, which requires them)
3. creates BD and its BIN, BAS, DLL, FNT, SYS, DEMOS, and SAMPLES directories (even those that the system drive doesn't have), and copies their files, displaying the name of each directory: BIN first (normally starting with COMMAND.COM), and then BAS, SYS, DLL, FNT, DEMOS, and SAMPLES, so that if *drive* runs out of room, it has the most important files, followed by anything else in BD (eg, BD\DEMOS\WOLF3D); symbol files (*.SYM, which the hard disk and the DEBUG release diskette have for [DEBUG](../debug/#symbols)) aren't copied
4. gives *drive*'s boot sector the system drive's boot code, keeping *drive*'s disk parameters

SYS replaces any copies of the files that are already there.  After `SYS C:`, for example, C:\BDSYS is:

	PATH$="C:\BD\BIN;C:\BD\BAS;C:\BD\DEMOS;C:\BD\SAMPLES"
	SHELL=BD\BIN\COMMAND.COM

A diskette's BDSYS always uses drive A:, since that's the drive it will boot from.

`/B` updates only the boot sector: SYS copies no files, and doesn't create a BDSYS.

SYS copies only what the system drive has.  [Release](/disks/release/) Disk 1 has no BASIC utilities (including SYS), demos, samples, fonts, or libraries (or SERVER, SM, and VI), so to set up a hard disk with Disk 1 in drive A: and Disk 2 in drive B:, run `B:\BD\BAS\SYS C:`, and then copy Disk 2's BD directories, too (`COPY B:\BD C:\BD /S`); the 1.44M release diskette has everything, so SYS copies it all.  A system drive's BD directory can also be too big for *drive* (eg, a hard disk's, for a 360K diskette), and then SYS reports the first file that doesn't fit (`Insufficient disk space` and `Unable to copy` *file*) and ends.

Since the boot code follows the system files' cluster chains, they don't have to be the first files on the drive, or contiguous, so SYS works on any FAT volume with room for them (including one formatted by another DOS), of any size.  A FAT32 volume gets the FAT32 boot code in the system drive's BDBOOT32.SYS, which also uses the volume's sector 3, and boots only on an 80386 or later; if the system drive is a FAT32 volume, any other volume gets its boot code from BDBOOT32.SYS, too.

If *drive*'s root directory has a COMMAND.COM, *drive* probably boots another DOS, so before changing anything, SYS displays `This command will modify start-up files on drive` *drive* and asks `Are you sure (Y/N)? `, until you answer Y or N.  To be able to boot the other DOS afterward, use `/D`.

SYS writes the boot sector last, so if it can't copy a file (eg, because *drive* is full), the boot sector is unchanged (and `SYS` *drive* `/B` can still make *drive* bootable, if it has the three system files).  If *drive* already has the same boot sector, identical copies of the three system files, and a BDSYS (or for `/B`, just the same boot sector), SYS changes nothing and displays `Drive` *drive* `already contains BASIC-DOS`.

### Updating an Older Version

BDIO.SYS, BDOS.SYS, and BDOS32.SYS were named BDIO.COM, BDSYS.COM, and BDSYS32.COM in BASIC-DOS 2.35 and 2.35A, and BASDEV.COM, BASDOS.COM, and BASDOS32.COM before that.  BDSYS was named BDCONF in BASIC-DOS 2.35 through 2.36, and CONFIG.BD before that.  SYS doesn't look for the old names, so to keep a *drive*'s settings, copy its BDCONF (or CONFIG.BD) to BDSYS before running SYS (eg, `COPY C:\BDCONF C:\BDSYS`); otherwise, SYS creates a new BDSYS.  BASIC-DOS no longer uses the old files, so afterward, you can delete them (the old system files are read-only and hidden, so first use, eg, `ATTRIB -RHS C:\BDIO.COM`).

### Dual Booting

`/D` lets a hard disk volume that another DOS (eg, PC DOS) boots from boot BASIC-DOS too: after copying the files, and before changing *drive*'s boot sector, SYS saves a copy of it in *drive*'s root directory as PCBOOT.SYS (a read-only hidden system file).  Then, pressing **Esc** at the volume's boot message (`Hard disk loading...`) boots that copy instead of BASIC-DOS.  BASIC-DOS's own files don't conflict with the other DOS's: its configuration file is BDSYS, and its COMMAND.COM is in BD\BIN, so SYS leaves the root directory's CONFIG.SYS and COMMAND.COM alone.  If PCBOOT.SYS is missing, or its first sector doesn't end with a boot signature (55h AAh), **Esc** is ignored and BASIC-DOS boots as usual.  **Esc** at a diskette's boot message still boots from the hard disk instead, so a diskette's PCBOOT.SYS is never used.

SYS without `/D` leaves any PCBOOT.SYS alone, so it can update the BASIC-DOS files of a volume that dual boots.  `/D` is an error if *drive* already has a PCBOOT.SYS, which SYS never replaces, or BASIC-DOS boot code, since there's no other boot sector to save.

### Messages

- `Copying` *directory*, for each directory that SYS copies
- `System transferred`, if SYS succeeds
- `Cannot transfer the system to the system drive`
- `Unable to find` *file*, if the system drive doesn't have the BDBOOT32.SYS that it needs
- `Drive` *drive* `doesn't have a FAT volume`
- `Drive` *drive* `doesn't have BASIC-DOS` *version* `boot code`, for the system drive, if its boot code isn't the running version of BASIC-DOS
- `Drive` *drive* `already has dual-boot`, for `/D`, if it has a PCBOOT.SYS
- `Drive` *drive* `already contains BASIC-DOS`, if there's nothing to change, or for `/D`, if it has BASIC-DOS boot code
- `Unable to copy` *file*
- `Write protect error`
- `Drive not ready`
- `Invalid drive`
- `Unable to transfer the system (error` *n*`)`, for any other error

A missing drive, an unknown switch, a repeated switch, or any other argument that isn't a single drive is a [usage error](../../#usage-errors).

Source: [SYS.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/SYS.BAS)

{% include footer.html prev="SORT:../sort/" next="TEE:../tee/" %}
