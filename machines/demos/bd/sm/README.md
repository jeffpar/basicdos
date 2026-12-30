---
layout: page
title: BASIC-DOS Session Manager on a COMPAQ DeskPro 386
permalink: /machines/demos/bd/sm/
redirect_from: /demos/bd/sm/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-4mb.json
    debugger: available
    drives: '[{name:"BASIC-DOS 20Mb Hard Disk",type:2,path:"/disks/current/BASICDOS-20MB.json"},{name:"68Mb Hard Disk",type:4}]'
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Session Manager Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 4Mb of memory (640K of it conventional memory), a VGA Color Display, a 1.44Mb and a 1.2Mb diskette drive, a 20Mb hard disk, an empty 68Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS Session Manager Demo diskette (a 1.44M diskette), with release Disk 2 in drive B:.  On an 80386, BASIC-DOS loads BDOS32.SYS, the BASIC Disk Operating System that also supports [long filenames](/docs/bdman/cmd/disk/), from the diskette.

{% include machine.html id="deskpro386" %}

{% capture options %}
### Related Demo Options

- [IBM PC AT running BASIC-DOS Session Manager](at/)
- **COMPAQ DeskPro 386 running BASIC-DOS Session Manager**
- [COMPAQ DeskPro 386 running BASIC-DOS Session Manager and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../hd/386/)
- [COMPAQ DeskPro 386 with Long Filenames](../lfn/)
- [COMPAQ DeskPro 386 running Microsoft OS/2 2.0](../../os2/2.0/)
{% endcapture %}
{% include_relative _overview.md hw="386" options=options %}
