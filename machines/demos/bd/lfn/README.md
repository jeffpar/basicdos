---
layout: page
title: BASIC-DOS Long Filenames on a COMPAQ DeskPro 386
permalink: /machines/demos/bd/lfn/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-1mb.json
    debugger: available
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Long Filenames Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 1Mb of memory (640K of it conventional memory), a VGA Color Display, a 1.44Mb and a 1.2Mb diskette drive, a 20Mb hard disk, an empty 68Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS Long Filenames Demo diskette, with release Disk 2 in drive B:.

{% include machine.html id="deskpro386" %}

On an 80386, BASIC-DOS loads BASDOS32.COM, which supports long filenames on FAT volumes (see [Disk Commands](/docs/bdman/cmd/disk/)).  The diskette's **CONFIG.BD** starts in its **My Documents** folder and lists it; type `TYPE "Read Me First.txt"` for commands to try.

### Related Demo Options

- **COMPAQ DeskPro 386 with Long Filenames**
- [COMPAQ DeskPro 386 with Long Filenames and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../hd/386/)
- [COMPAQ DeskPro 386 running BASIC-DOS Session Manager](../sm/)

### **CONFIG.BD** from the BASIC-DOS Long Filenames Demo Diskette

```
{% include_relative CONFIG.BD %}
```
{% include listings.html %}
