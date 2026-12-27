---
layout: sheet
title: TOUCH
permalink: /docs/bdman/cmd/external/touch/
---

{% include header.html %}

> TOUCH *filespec*...

Gives each file matching a *filespec* the current date and time, without changing its contents.  Hidden and system files are included, but directories aren't.  A *filespec* that has no wildcards and doesn't exist is created, as an empty file.

	TOUCH *.BAS
	TOUCH NOTES.TXT B:\TODO.TXT

TOUCH displays nothing unless there's a problem, in which case it continues with the next file, and ERRORLEVEL is set to the last problem's [exit code](../../#exit-codes):

| Message | ERRORLEVEL | Reason |
|---------|------------|--------|
| `Unable to find` *filespec* | 53 or 75 | No file matches its wildcards, its directory doesn't exist, or it's only a drive or device (eg, `C:`) |
| `Unable to write` *file* | 70 (usually) | The file is read-only (see [ATTRIB](../attrib/)) or open, or it's the name of a directory, or the disk is write-protected |
| `Drive not ready` | 71 | There's no diskette in the drive |
| `Invalid drive` | 77 | The drive doesn't exist |

A missing *filespec*, or a switch (TOUCH has none), is a [usage error](../../#usage-errors), and no files are changed.

Like any other change to a file, TOUCH sets its archive attribute.

Source: [TOUCH.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/TOUCH.BAS)

{% include footer.html prev="TEE:../tee/" next="TR:../tr/" %}
