{% if include.debug %}Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/{{ include.hw }}/debug/) demo for more of its commands).

{% endif %}The CD-ROM drive starts with PC-SIG Library CD-ROM 8th Edition (April 1990) loaded (from **Early CD-ROMs**).  To change discs, choose **CD1** in the drive list and choose a disc (or **None**), which loads it (choose the same disc again to reload it); or choose **Remote Disc** and enter the URL of any ISO or BIN file (an Internet Archive download URL is read through the same proxy as the discs listed here); or use **Choose Image** and **Mount** to load an ISO or BIN file from your computer (for a BIN/CUE pair, choose the BIN file).  A disc loaded either way is added to the list.  The discs are grouped (choose a group to open it, and choose it again to close it):

- **PCjs**: four discs that PCjs hosts: Microsoft Bookshelf for Windows (1991), Microsoft Programmer's Library 1.0 (1988), which uses the High Sierra file system (the predecessor of ISO 9660), Pandora's Box (1999), and The Way Things Work (1994)
- **Internet Archive**: 1,000 of the oldest [Internet Archive](https://archive.org/) shareware, reference, programming, and magazine discs (published from 1985 through 1997), read as they're needed, in groups by subject (eg, **Archives and BBS Collections** has **Simtel20 MS-DOS Archive (December 1992)**), except that the discs from before 1990 are in **Early CD-ROMs**, with names that end with their month and year of publication

A CD-ROM is read-only, so you can list, change to, read, and copy its directories and files (eg, `DIR E:`, `CD E:\SAMPCODE`, `TYPE E:\README.DOC`, or `COPY E:\README.DOC C:\`), and run its programs, but commands that would change it fail.  {% if include.hw == "at" %}Most programs on these discs are DOS EXE files, which run only in real mode on an 80286 (eg, `E:PKUNZIP -v E:INDEX.ZIP` on the Simtel20 disc){% if include.debug %}, so in this demo, which runs in protected mode, they fail with `Unable to load` (press **R** at the boot message to run in real mode instead){% endif %}.  {% endif %}On the Simtel discs, run `MSDOS GO` rather than `GO`, so that VIEW can unzip the files you select ({% if include.hw == "386" %}MSDOS runs it in a V86 machine, on a console of its own; {% endif %}see [MSDOS](/docs/bdman/cmd/external/msdos/)).  See [CD-ROM Drives](/docs/bdman/intro/#cd-rom-drives) for details.

The hard disk is the same 20Mb hard disk as the [20Mb Drive](/machines/demos/bd/hd/{{ include.hw }}/) demo; any changes you make to it are lost when you leave the page, unless you first choose **HD1** in the drive list and click **Save** to download it as an IMG file.

To test how BASIC-DOS copes with the programs on a disc, run `\TESTS\MISC\CDTESTS E:*.* /T:10` from drive C:, which runs each COM, EXE, and BAS file on the disc in drive E: in a session of its own, ending any that's still running after 10 seconds (`E:*.BAS` runs just the BAS files, and `E:CLOCK*.BAS` just those whose names start with CLOCK){% if include.hw == "at" %} (with `/R` on the PC AT, which runs EXE files without V86 machines, in real mode){% endif %}; see [CDTESTS](/docs/bdtech/dev/#cdtests).{% if include.dual %}  Here, type `\TESTS\MISC\CDTESTS E:*.* /A:CGA /T:10{% if include.hw == "at" %} /R{% endif %}` on the Monochrome Display, and each program runs on a new console on the Color Display (see [START](/docs/bdman/cmd/system/#start)), while the list of programs and how each one ended stays in view.{% endif %}

{{ include.options }}

{% if include.dual %}
### **CONFIG.BD** from the BASIC-DOS CD-ROM Dual-Monitor Demo Diskette

```
{% include_relative dual/CONFIG.BD %}
```
{% endif %}{% if include.debug %}
### **CONFIG.BD** from the BASIC-DOS Serial Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-DEBUG"] }}
```
{% endif %}
{% include listings.html %}
