---
layout: page
title: BASIC-DOS on an IBM PC XT with a Single Console
permalink: /machines/demos/bd/s80/xt/
redirect_from:
  - /demos/bd/s80/xt/
  - /demos/s80/xt/
  - /machines/demos/bd/mouse/xt/
  - /demos/bd/mouse/xt/
  - /demos/mouse/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, a 20Mb hard disk, an empty 25Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 (whose BASIC samples include DONKEY.BAS) in drive B:.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

Use the **MEM** command to display current memory usage.

{% capture options %}
### Related Demo Options

- [IBM PC with Single Console](../pc/)
- **IBM PC XT with Single Console**
- [IBM PC XT with Single Console and VT100 Debugger](debug/)
- [IBM PC XT with Parallel Printer](../../parallel/)
- [IBM PC XT with Serial Console](../../serial/)
- [IBM PC AT with Single Console](../at/)
- [COMPAQ DeskPro 386 with Single Console](../386/)
{% endcapture %}
{% include_relative _overview.md hw="xt" options=options %}
