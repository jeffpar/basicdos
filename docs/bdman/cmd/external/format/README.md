---
layout: sheet
title: FORMAT
permalink: /docs/bdman/cmd/external/format/
---

{% include header.html %}

> FORMAT *drive*: [/S] [/V[:*label*]] [/F:*size*] [/1] [/8]

Formats the diskette or hard disk volume in *drive*.  FORMAT can't format the current drive, or the system drive (the drive that COMMAND.COM was loaded from), which supplies the boot sector.

- `/S` runs [SYS](../sys/) when the format is complete, to make the volume bootable: SYS copies the system files and the rest of the system drive's BD directory, and creates a CONFIG.BD
- `/V` gives the new volume a label, which FORMAT asks for (pressing ENTER leaves it without one), and `/V:`*label* gives it that label; a label has up to 11 characters, and can't include `* ? / \ | . , ; : + = [ ] < >` or `"`
- `/F:`*size* selects a diskette's size: `360`, `720`, `1200`, or `1440`
- `/1` formats one side of a 360K diskette
- `/8` formats 8 sectors per track on a 360K diskette, for PC DOS 1.x

### Diskettes

FORMAT prompts for the diskette, formats and verifies every track (with the diskette driver's [IOCTL](../../basic/#ioctl) requests), writes the boot sector (a copy of the system drive's, with the new diskette's parameters), the two FATs, and the root directory, gives the diskette a label (for `/V`), runs SYS (for `/S`), reports the space on the diskette, and asks whether to format another.

| Switches | Size | Cylinders | Sides | Sectors per track | Cluster size | Root entries |
|----------|------|-----------|-------|-------------------|--------------|--------------|
| `/F:360` | 360K | 40 | 2 | 9 | 1K | 112 |
| `/F:360 /1` | 180K | 40 | 1 | 9 | 512 | 64 |
| `/F:360 /8` | 320K | 40 | 2 | 8 | 1K | 112 |
| `/F:360 /1 /8` | 160K | 40 | 1 | 8 | 512 | 64 |
| `/F:720` | 720K | 80 | 2 | 9 | 1K | 112 |
| `/F:1200` | 1.2M | 80 | 2 | 15 | 512 | 224 |
| `/F:1440` | 1.44M | 80 | 2 | 18 | 512 | 224 |

Without `/F`, FORMAT uses the drive's own size, which the BIOS of a PC AT (or later) reports, and a PC or XT doesn't (so 360K).  On a machine whose BIOS reports a drive's size, `/F:360` needs a 5.25-inch drive, `/F:720` a 3.5-inch drive, `/F:1200` a high-capacity 5.25-inch drive, and `/F:1440` a 1.44M drive (which also formats 720K diskettes, with `/F:720`).  Cluster sizes and root directory sizes follow the PC DOS 2.x rules, with 12-bit FATs, except that 1.2M and 1.44M diskettes get PC DOS 3.x's layout.

A write-protected diskette, an empty drive, or a track that can't be formatted (`Track` *n* `bad - disk unusable`) ends the format.

	FORMAT B: /V:WORK
	Insert new diskette for drive B:
	and strike any key when ready
	Formatting...Format complete

	 362496 bytes total disk space
	 362496 bytes available on disk

	Format another (Y/N)?

### Hard Disks

For a hard disk drive, FORMAT first displays the disk's geometry and partition table (each partition's type, starting sector, size, and drive letter, if it's a FAT volume).

If the disk has FAT volumes, FORMAT formats the drive named on the command line (or if that drive is the whole disk, asks which volume to format), after a warning that all data on the drive will be lost.  The volume's boot sector displays `Hard disk loading...` instead of a diskette's `Diskette loading...` (see [Starting BASIC-DOS](../../../intro/#starting-basic-dos)).  If the disk has no FAT volumes, there's nothing to format, which FORMAT reports.

If the disk has no partition table (eg, a new hard disk, which BASIC-DOS gives a drive letter anyway, with "unknown media"), FORMAT offers to create one, with a single volume (starting at the second track and ending at a cylinder boundary) of the size you choose in Mb, up to 32Mb (65535 sectors) or the size of the disk; it then writes a master boot record (with the hard disk driver's boot code) and formats the new volume.  With the 80386 kernel (see [Large Volumes](#large-volumes)), the volume can be as large as the disk, and one over 32Mb is a FAT32 volume.

A volume's layout depends on its size.  Up to 32680 sectors, it follows the PC DOS 2.x rules; a larger volume gets a 16-bit FAT, as PC DOS 3.x did.

| Volume size | Cluster size | Root entries | FAT |
|-------------|--------------|--------------|-----|
| Up to 256K | 512 | 64 | 12-bit |
| Up to 1Mb | 1K | 112 | 12-bit |
| Up to 4Mb | 2K | 256 | 12-bit |
| Up to 32680 sectors (about 16Mb) | 4K | 512 | 12-bit |
| Up to 65535 sectors (32Mb) | 2K | 512 | 16-bit |
| Over 32Mb, an existing FAT16 partition | 2K, doubled until there are at most 65524 clusters | 512 | 16-bit |
| Over 32Mb, a new partition, up to 260Mb | 512 | Not limited | 32-bit |
| Over 260Mb, a new partition | 4K | Not limited | 32-bit |

Hard disk volumes aren't verified, and extended partitions aren't supported.

### Large Volumes

BASDOS.COM, the kernel that every BASIC-DOS startup diskette has, supports volumes of up to 65535 sectors (32Mb), like PC DOS 3.x.  On an 80386 or later, if the startup drive's root directory also has BASDOS32.COM (as the 1.44M release diskette does), BASIC-DOS loads it instead.  BASDOS32.COM also supports larger FAT16 volumes (eg, those created by a later DOS) and FAT32 volumes, up to the hard disk driver's limit of 1024 cylinders (eg, about 8Gb with 255 heads and 63 sectors per track).  Without it, a larger volume is "unknown media", and FORMAT displays `Drive` *drive* `requires BASDOS32.COM`.

A new partition over 32Mb is a FAT32 volume, whose root directory has no fixed size.  Its first 32 sectors are reserved: the boot sector, the FSINFO sector (which records the number of free clusters), the rest of the boot code (sector 3), and copies of the boot sector and FSINFO (sectors 6 and 7).  `/S` makes it bootable on an 80386 or later (on an earlier PC, its boot code displays `80386 required`); since its boot code is different, FORMAT and SYS take it from BOOT32.BIN, in the system drive's BD\SYS directory, and when the system drive is a FAT32 volume, they take other volumes' boot code from BOOT16.BIN there.

An existing FAT16 partition over 32Mb stays FAT16, with clusters large enough to need no more than 65524 of them, but its boot sector can't load BASIC-DOS, so it's for data only: `/S` displays `Cannot transfer the system to a FAT16 volume over 32Mb`, without formatting it.

### Messages

- `Cannot format the current drive`
- `Cannot format the system drive`
- `Cannot format drive` *drive* `(files are open)`
- `Drive` *drive* `can't format` *size*`K diskettes`: the drive's size doesn't allow it
- `Invalid size (use /F:360, /F:720, /F:1200, or /F:1440)`, or for a new hard disk volume, `Invalid size`
- `Drive` *drive* `requires BASDOS32.COM`, for a volume over 32Mb when BASDOS.COM is running
- `Cannot transfer the system to a FAT16 volume over 32Mb`, for `/S`
- `Unable to find` *file*, if the system drive doesn't have the BOOT32.BIN or BOOT16.BIN that it needs
- `No such volume`: the drive you chose isn't one of the disk's volumes
- `/1 and /8 are only for 360K`
- `Write protect error`
- `Drive not ready`
- `Track` *n* `bad - disk unusable`
- `Invalid drive`
- `Too many characters in volume label` or `Invalid characters in volume label`: FORMAT then asks for the label
- `Unable to copy` *file*, from SYS (for `/S`): the file couldn't be copied (eg, because the volume is full), and the rest aren't copied, but the volume is still bootable if it has the three system files, which are copied first
- `Format failed (error` *n*`)`, for any other error

A missing drive, an unknown switch, or a second drive is a [usage error](../../#usage-errors).

Source: [FORMAT.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/FORMAT.BAS)

{% include footer.html prev="FIND:../find/" next="HELP:../help/" %}
