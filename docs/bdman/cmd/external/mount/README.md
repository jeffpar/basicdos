---
layout: sheet
title: MOUNT
permalink: /docs/bdman/cmd/external/mount/
---

{% include header.html %}

> MOUNT *drive*: *size* [*sectorsize*] [*entries*] [/E[:*max*]] [/V]  
> MOUNT *drive*: *file* [/R] [/V]  
> MOUNT *drive*: /D

MOUNT gives a [VDISK.SYS](../../../cfg/#vdisk) drive a new disk while the system is running: a RAM disk of *size* K, or the disk image in *file* (a full path, or one from the current drive and directory), using the same arguments and switches as a VDISK.SYS line in CONFIG.BD (eg, `MOUNT D: 360` or `MOUNT D: C:\IMAGES\DISK1.IMG /R`).  Any disk the drive had is replaced: a RAM disk's files are lost, and a disk image is closed.  MOUNT with /D (like NET USE's /D) empties a drive, so that using it is a `Not ready` error until MOUNT gives it another disk.  [FORMAT](../format/#disk-images) makes new disk images (eg, `FORMAT C:\IMAGES\WORK.IMG 2048` for a 2Mb one).  To read the files in a disk image without a drive (eg, an image on a diskette or a network drive, which VDISK.SYS can't use), see [Disk Images](../archive/#disk-images).

The drive must be one that a VDISK.SYS line made; any other drive is an `Invalid drive`.  A VDISK.SYS line with no arguments (`DEVICE=BD\SYS\VDISK.SYS`) makes an empty drive, which uses no memory for a disk until MOUNT gives it one, so CONFIG.BD can provide drives for MOUNT without setting aside memory that may never be needed.

MOUNT doesn't work while a file on the drive is open, including a disk image that another VDISK drive is using; that displays `Cannot mount drive D: (files are open)` (or `Cannot unmount` with /D), and the drive is unchanged.  If MOUNT can't make the new disk, the drive keeps its old disk: a file that can't be found displays `Unable to find` and the file's name, and a file that isn't a disk image VDISK.SYS can use, or a lack of memory for a RAM disk, displays `Unable to load`.  As on a VDISK.SYS line, a RAM disk is made smaller if there isn't enough memory for *size* (at least 64K of conventional memory is left free).

MOUNT reloads VDISK.SYS from BD\\SYS on the startup drive (where VDISK.SYS must be, or it displays `Unable to find VDISK.SYS`) to check the arguments and make the disk; the copy is freed when it's done.  The disk's memory (or its disk image, which is an open file) belongs to the system, not to the program that ran MOUNT, so it remains until the drive is given another disk or emptied.

Missing or extra arguments, or a switch that doesn't go with the other arguments (eg, `/R` with a *size*, or /D with anything but the drive), are a [usage error](../../#usage-errors).

Source: [mount.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/misc/mount.asm)

{% include footer.html prev="MORE:../more/" next="MSDOS:../msdos/" %}
