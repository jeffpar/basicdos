The CD-ROM drive starts with Microsoft Programmer's Library 1.0 (1988) loaded.  To change discs, choose **CD-ROM** in the diskette drive list, choose a disc (or **None**), and click **Load**; or choose **URL...**, click **Load**, and enter the URL of any ISO file (an Internet Archive download URL is read through the same proxy as the discs listed here).  The discs are:

- From the PCjs CD-ROM collection, listed first, with names that start with **[PCjs]**: Microsoft Programmer's Library 1.0 (1988), which uses the High Sierra file system (the predecessor of ISO 9660)
- From the [Internet Archive](https://archive.org/), read as they're needed: nearly 1,000 shareware, programming, and magazine discs published from 1985 through 1999, in alphabetical order, whose names end with their month and year of publication (eg, **Simtel20 MS-DOS Archive (December 1992)**)

A CD-ROM is read-only, so you can list, change to, read, and copy its directories and files (eg, `DIR D:`, `CD D:\SAMPCODE`, `TYPE D:\README.DOC`, or `COPY D:\README.DOC C:\`), and run its programs, but commands that would change it fail.  {% if include.hw == "at" %}Most programs on these discs are DOS EXE files, which run only in real mode on an 80286 (eg, `D:PKUNZIP -v D:INDEX.ZIP` on the Simtel20 disc).  {% endif %}See [CD-ROM Drives](/docs/bdman/intro/#cd-rom-drives) for details.

The hard disk is the same 20Mb hard disk as the [20Mb Drive](../../hd/{{ include.hw }}/) demo; any changes you make to it are lost when you leave the page, unless you first click **Save HD** to download it as an IMG file.
