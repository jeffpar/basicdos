---
layout: sheet
title: FORMAT
permalink: /docs/bdman/cmd/external/format/
---

{% include header.html %}

> FORMAT *drive*: [/S] [/V[:*label*]] [/F:*size*] [/1] [/8] [/A:*size*] [/R:*entries*] [/FAT16]  
> FORMAT *file* [*size*] [/V[:*label*]] [/A:*size*] [/R:*entries*]

Formats the diskette or hard disk volume in *drive*, or makes *file* a [disk image](#disk-images) that [VDISK.SYS](../../../cfg/#vdisk) and [MOUNT](../mount/) can use.  FORMAT can't format the current drive, or the system drive (the drive that COMMAND.COM was loaded from), which supplies the boot sector.

- `/S` runs [SYS](../sys/) when the format is complete, to make the volume bootable: SYS copies the system files and the rest of the system drive's BD directory, and creates a BDSYS.  FORMAT finds SYS in the current directory, PATH$, or its own directory (eg, for `B:\BD\BAS\FORMAT C: /S`), which must still be there: if FORMAT is on the diskette in the drive to be formatted (eg, [release](/disks/release/) Disk 2, in drive B:), first copy SYS.BAS to the current directory (eg, `COPY B:\BD\BAS\SYS.BAS`)
- `/V` gives the new volume a label, which FORMAT asks for (pressing ENTER leaves it without one), and `/V:`*label* gives it that label; a label has up to 11 characters, and can't include `* ? / \ | . , ; : + = [ ] < >` or `"`
- `/F:`*size* selects a diskette's size: `360`, `720`, `1200`, or `1440`
- `/1` formats one side of a 360K diskette
- `/8` formats 8 sectors per track on a 360K diskette, for PC DOS 1.x, which also needs every unused root directory entry to start with E5h (the mark of a deleted entry), so FORMAT writes them that way (on a 160K or 320K disk image, too)
- `/A:`*size* replaces the cluster size of a hard disk volume or disk image, in bytes: a power of two from 512 to 32768 (see [Choosing a Layout](#choosing-a-layout))
- `/R:`*entries* replaces the number of entries in its root directory: a multiple of 16 (so that they fill whole sectors), up to 1024; a FAT32 volume's root directory has no fixed size, so `/R` doesn't go with one
- `/FAT16` makes any hard disk volumes over 32Mb that FORMAT creates FAT16 volumes, instead of FAT32 (see [Large Volumes](#large-volumes)); smaller volumes are the same with or without it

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
	          354 1024-byte FAT12 clusters
	      362,496 bytes total disk space
	      362,496 bytes available on disk

	Format another (Y/N)?

Every format ends with a report of the volume's clusters (their number, size, and FAT type) (see [Choosing a Layout](#choosing-a-layout)), followed by the space on the volume.

### Hard Disks

For a hard disk drive, FORMAT first displays the disk's geometry and partition table (each partition's type, starting sector, size, and drive letter, if it's a FAT volume).  For example:

	Partition  Type   Start     Sectors   Size     Drive
	1          FAT12  17        20723     10 Mb    C:
	2          FAT16  20740     41480     20 Mb    D:

A partition of any other type is listed by its number in hex (eg, `7h`).

If the disk has FAT volumes, FORMAT formats the drive named on the command line (or if that drive is the whole disk, asks which volume to format), after a warning that all data on the drive will be lost.  The volume's boot sector displays `Hard disk loading...` instead of a diskette's `Diskette loading...` (see [Starting BASIC-DOS](../../../intro/#starting-basic-dos)).  If the disk has no FAT volumes, there's nothing to format, which FORMAT reports.

If the disk has no partition table (eg, a new hard disk, which BASIC-DOS gives a drive letter anyway, with "unknown media"), FORMAT offers to create one, with a volume (starting at the second track and ending at a cylinder boundary) of the size you choose in Mb, up to the size of the disk; it then writes a master boot record (with the hard disk driver's boot code) and formats the new volume.  A volume over 32Mb is a FAT16 volume (up to 2Gb), or with the 80386 kernel, a FAT32 volume, unless you use `/FAT16` (see [Large Volumes](#large-volumes)).

If that leaves 1Mb or more of the disk unused, FORMAT also offers to add partitions for the rest: up to three more, each as large as possible (so usually, one is enough).  They're only placeholders: BASIC-DOS gives them drive letters when it starts, so restart it (with [EXIT /R](../../system/#exit)), and then format each one.  Until then, they have "unknown media".  For example, on a PC AT with a 62Mb second hard disk:

	FORMAT D:
	Disk 2 has 939 cylinders, 8 heads, and 17 sectors per track ( 62 Mb)
	and no partition table
	Create a partition table (Y/N)? Y
	Size of the volume in Mb (1-62, ENTER for largest)? 31
	Add partitions for another 31 Mb (Y/N)? Y
	Partition table created
	Formatting...Format complete
	       15,800 2048-byte FAT16 clusters
	   32,358,400 bytes total disk space
	   32,358,400 bytes available on disk

	Restart the system (EXIT /R) to format additional drive(s)

The new partitions' drive letters follow the first one's, so after the restart, any drives that had those letters (eg, a CD-ROM drive) have later ones.  FORMAT can't add partitions to a disk that already has a partition table.

A volume's layout depends on its size.  Up to 32680 sectors, it follows the PC DOS 2.x rules; a larger volume gets a 16-bit FAT, as PC DOS 3.x did.

| Volume size | Cluster size | Root entries | FAT |
|-------------|--------------|--------------|-----|
| Up to 256K | 512 | 64 | 12-bit |
| Up to 1Mb | 1K | 112 | 12-bit |
| Up to 4Mb | 2K | 256 | 12-bit |
| Up to 32680 sectors (about 16Mb) | 4K | 512 | 12-bit |
| Up to 65535 sectors (32Mb) | 2K | 512 | 16-bit |
| Over 32Mb, an existing FAT16 partition, or a new one without the 80386 kernel or with `/FAT16` | 2K, doubled until there are at most 65524 clusters | 512 | 16-bit |
| Over 32Mb, any other new partition, up to 260Mb | 512 | Not limited | 32-bit |
| Over 260Mb, any other new partition | 4K | Not limited | 32-bit |

Hard disk volumes aren't verified, and extended partitions aren't supported.

### Disk Images

With a *file* instead of a drive (anything but a drive letter and colon), FORMAT makes the file a disk image: a file that holds every sector of a volume, in order, which [VDISK.SYS](../../../cfg/#vdisk) or [MOUNT](../mount/) (eg, `MOUNT D: C:\IMAGES\WORK.IMG`) makes a drive.  *size* is the image's size in K, up to 32767 (just under 32Mb, the largest image VDISK.SYS can use).  A new file needs a *size*; an existing file keeps its size unless one is given, and since its data is lost, FORMAT first asks `Proceed with format (Y/N)?`.

An image of a diskette's size (160, 180, 320, 360, 720, 1200, or 1440) gets that diskette's layout, as if it had been formatted in a drive, so it can be used as a diskette image, too (eg, by PCjs).  Any other size gets a hard disk volume's layout (media ID F8h, with 17 sectors per track and 4 heads, which only its boot sector records).  Nothing is written to the image's data area (which holds whatever the hard disk's clusters held), only its boot sector, FATs, and root directory.

	FORMAT C:\IMAGES\WORK.IMG 2048 /V:WORK
	Formatting...Format complete
	        1,018 2048-byte FAT12 clusters
	    2,084,864 bytes total disk space
	    2,084,864 bytes available on disk

`/S`, `/F`, `/1`, `/8`, and `/FAT16` don't go with a *file*.  To make a bootable image, MOUNT it and run [SYS](../sys/) on its drive.

### Choosing a Layout

A volume's FAT type follows from its number of clusters: fewer than 4085 clusters need a 12-bit FAT, 4085 to 65524 a 16-bit FAT, and more a 32-bit FAT.  FORMAT chooses the cluster size and root directory size from the tables above (PC DOS 2.x's rules up to 32680 sectors, and PC DOS 3.x's beyond).  A diskette's layout is fixed, since early versions of DOS recognize a diskette only by its media ID, so `/A` and `/R` are only for hard disk volumes and disk images of other sizes (and `/FAT16` only for hard disks).

`/A` and `/R` change only the cluster size and the root directory size, and FORMAT still chooses the FAT type by the number of sectors, as PC DOS 3.x does when it reads a volume: a volume of up to 32680 sectors has a 12-bit FAT, so its clusters must be large enough that there are fewer than 4085 of them, and a larger volume has a 16-bit FAT, so its clusters must be small enough that there are at least 4085 (and no more than 65524).  Any other cluster size displays `Invalid cluster size`.  For example, a 4Mb image (8192 sectors) can have 1K clusters (`/A:1024`, 4075 of them) instead of 2K, but not 512-byte clusters, which would need a 16-bit FAT, and a 15Mb image can have only 4K or larger clusters.  Smaller clusters also make the FAT larger, and MS-DOS 3.30 can't boot from a volume whose FAT is over 64 sectors (32K).

### Large Volumes

BDOS.SYS, the BASIC Disk Operating System that every BASIC-DOS startup diskette has, supports FAT16 volumes of up to 2Gb on any PC, like COMPAQ DOS 3.31 and MS-DOS 4.0 (PC DOS 3.x's limit was 32Mb, or 65535 sectors).  On an 80386 or later, if the startup drive's root directory also has BDOS32.SYS (as release Disk 1, the 1.44M release diskette, and the demo hard disk do), BASIC-DOS loads it instead.  BDOS32.SYS also supports FAT32 volumes, and volumes that end beyond cylinder 1023 (eg, about 8Gb with 255 heads and 63 sectors per track, or 504Mb with 16 heads), if the BIOS has the INT 13h extensions, as most have since the mid-1990s.  Otherwise, those volumes are "unknown media", and for a FAT32 volume, FORMAT displays `Drive` *drive* `requires BDOS32.SYS`.

With BDOS32.SYS, a new partition over 32Mb is a FAT32 volume (without `/FAT16`), whose root directory has no fixed size.  Its first 32 sectors are reserved: the boot sector, the FSINFO sector (which records the number of free clusters), the rest of the boot code (sector 3), and copies of the boot sector and FSINFO (sectors 6 and 7).  `/S` makes it bootable on an 80386 or later (on an earlier PC, its boot code displays `80386 required`); since its boot code is different, FORMAT and SYS take it from BDBOOT32.SYS, in the system drive's root directory, and when the system drive is a FAT32 volume, they take other volumes' boot code from there, too.

With BDOS.SYS, or with `/FAT16`, new partitions over 32Mb are FAT16 volumes instead (type 06h), which COMPAQ DOS 3.31 and MS-DOS 4.0 or later can use, too, unlike FAT32 volumes.  `/FAT16` applies to every partition that FORMAT creates, but it can't change an existing FAT32 partition (`Drive` *drive* `is a FAT32 partition`).

An existing FAT16 partition over 32Mb stays FAT16.  Any FAT16 volume over 32Mb has clusters large enough to need no more than 65524 of them, and `/S` makes it bootable on any PC.  `/S` also copies BDOS32.SYS to it, if the system drive has it, for an 80386 or later.

### Messages

- `Cannot format the current drive`
- `Cannot format the system drive`
- `Cannot format drive` *drive* `(files are open)`, or for a disk image, *file* `(file is open)` (eg, a VDISK drive is using it)
- `Access denied to` *file*: the disk image is read-only
- `Unable to find` *file*: the disk image's directory doesn't exist
- `Disk full`: there isn't room for the disk image
- `Drive` *drive* `can't format` *size*`K diskettes`: the drive's size doesn't allow it
- `Invalid size (use /F:360, /F:720, /F:1200, or /F:1440)`, or for a new hard disk volume or disk image, `Invalid size`
- `Invalid cluster size`: `/A` gives the volume too many or too few clusters for its FAT type (see [Choosing a Layout](#choosing-a-layout))
- `Drive` *drive* `requires BDOS32.SYS`, for a FAT32 volume when BDOS.SYS is running
- `Drive` *drive* `is a FAT32 partition`, for `/FAT16`
- `Unable to find` *file*, if the system drive doesn't have the BDBOOT32.SYS that it needs
- `No such volume`: the drive you chose isn't one of the disk's volumes
- `/1 and /8 are only for 360K`
- `Write protect error`
- `Drive not ready`
- `Track` *n* `bad - disk unusable`
- `Invalid drive`
- `Too many characters in volume label` or `Invalid characters in volume label`: FORMAT then asks for the label
- `Unable to copy` *file*, from SYS (for `/S`): the file couldn't be copied (eg, because the volume is full), and the rest aren't copied, but the volume is still bootable if it has the three system files, which are copied first
- `Format failed (error` *n*`)`, for any other error

A missing drive, an unknown switch, a second drive, a new disk image without a *size*, or a switch that doesn't go with the volume (eg, `/A` with a diskette, or `/S` with a disk image) is a [usage error](../../#usage-errors).

Source: [FORMAT.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/FORMAT.BAS)

{% include footer.html prev="FIND:../find/" next="HELP:../help/" %}
