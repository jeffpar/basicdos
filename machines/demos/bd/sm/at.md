---
layout: page
title: BASIC-DOS Session Manager on an IBM PC AT
permalink: /machines/demos/bd/sm/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-2mb.json
    debugger: available
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Session Manager Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 2Mb of memory (640K of conventional memory and 1408K of extended memory), an Enhanced Color Display, a 1.44Mb and a 1.2Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS Session Manager Demo diskette (a 1.44M diskette), with release Disk 2 in drive B:.

{% include machine.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- **IBM PC AT running BASIC-DOS Session Manager**
- [IBM PC AT running BASIC-DOS Session Manager and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 running BASIC-DOS Session Manager](../)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
