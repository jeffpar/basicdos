---
layout: sheet
title: CHKDSK
permalink: /docs/bdman/cmd/external/chkdsk/
---

{% include header.html %}

> CHKDSK [*drive*:] [/V]

Checks the FAT and directories of *drive* (or the current drive): every file's and directory's cluster chain is followed, and any problems are reported.  Then CHKDSK reports the volume label (with its date and time), the number of clusters, with their size and the type of FAT (as [FORMAT](../format/) does), and the space on the drive: the total, the bad sectors, the hidden files, directories, and user files (each in whole clusters), the lost clusters, and the space available.  A FAT32 volume's root directory uses clusters, too, so they're included with the directories' (although it isn't counted as one of them).  Lines that would report nothing (eg, bad sectors, on most disks) aren't displayed.

`/V` lists the name of every file and directory as it's checked (a directory's subdirectories are checked after all of its files, starting with the last one).

	CHKDSK A:
	Volume BD-D40      created 10-23-2026 12:08a
	          354 1024-byte FAT12 clusters
	      362,496 bytes total disk space
	       46,080 bytes in 2 hidden files
	        3,072 bytes in 3 directories
	      214,016 bytes in 53 user files
	       99,328 bytes available on disk

Unlike PC DOS, CHKDSK only reports problems (there's no `/F` to fix them), and it doesn't report memory (see [MEM](../../system/#mem)).

### Problems

CHKDSK can report these problems with a drive, and if it reports any of them, it follows them with `Errors found (CHKDSK reports them, but can't fix them)`:

- *file* `is cross-linked on cluster` *n*: the chain shares a cluster with another chain
- *file* `allocation error (size` *n* `but` *n* `clusters)`: the chain doesn't match the file's size
- *file* `has an invalid cluster` *n*: the chain contains a cluster that isn't on the drive
- *n* `lost clusters found in` *n* `chains`: these clusters are in use, but in no file's chain

### Limits and Other Messages

CHKDSK reads the volume directly (see [OPEN](../../basic/#open)).  It can check any number of directories, but while it checks one, it can keep track of no more than about 300 others that it has found and not checked yet, and it reports any more than that (*path* `not checked (too many subdirectories)`).  The clusters of a directory that wasn't checked would look lost, so CHKDSK then displays `Not all directories were checked, so lost clusters aren't reported`, and doesn't report any.

CHKDSK keeps the entire FAT in an array if the volume has no more than about 16,000 clusters (eg, a 32Mb volume with 2K clusters).  For a larger volume (eg, a FAT32 volume; see [Large Volumes](../format/#large-volumes)), it reads each FAT entry from the volume when it needs it, which is slower, and keeps a bit for each cluster in memory instead (eg, 160K for a 5Gb volume with 4K clusters).  That limits it to volumes with just under 2,048,000 clusters (about 7.8Gb, with 4K clusters).

CHKDSK can't check a drive if it finds one of these problems:

- `Drive not ready`
- `Invalid drive`
- `Not enough memory`
- `Drive` *drive* `has too many clusters`
- `Drive` *drive* `doesn't have a FAT volume`
- `Unable to check drive` *drive* `(error` *n*`)`, for any other error

Any argument other than a drive and `/V`, or more than one drive, is a [usage error](../../#usage-errors).

ERRORLEVEL is set to 0 if CHKDSK checked the entire volume and found no problems, to the [runtime error](../../#exit-codes) number if the drive couldn't be read (eg, 71 for `Drive not ready`, or 7 if there isn't enough memory or it has too many clusters), and otherwise to 1.

Source: [CHKDSK.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/CHKDSK.BAS)

{% include footer.html prev="ATTRIB:../attrib/" next="CLAUDE:../claude/" %}
