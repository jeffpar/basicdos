---
layout: page
title: BASIC-DOS on an IBM PC AT with a Single Console
permalink: /machines/demos/bd/s80/at/
redirect_from:
  - /demos/bd/s80/at/
  - /demos/s80/at/
  - /machines/demos/bd/mouse/at/
  - /demos/bd/mouse/at/
  - /demos/mouse/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 (whose BASIC samples include DONKEY.BAS) in drive B:.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

Use the **MEM** command to display current memory usage.

{% capture options %}
### Related Demo Options

- [IBM PC with Single Console](../pc/)
- [IBM PC XT with Single Console](../xt/)
- **IBM PC AT with Single Console**
- [IBM PC AT with Single Console and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with Single Console](../386/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
