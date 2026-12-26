---
layout: page
title: BASIC-DOS on an IBM PC XT with Two 80-Column Consoles
permalink: /machines/demos/bd/d80/xt/
redirect_from:
  - /demos/bd/d80/xt/
  - /demos/d80/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS 80-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, a 20Mb hard disk, an empty 25Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS 80-Column Demo diskette and runs two 80-column consoles, one above the other.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

Use **SHIFT-TAB** to toggle focus.

{% capture options %}
### Related Demo Options

- [IBM PC with 80-Column Consoles](../pc/)
- **IBM PC XT with 80-Column Consoles**
- [IBM PC XT with 80-Column Consoles and VT100 Debugger](debug/)
- [IBM PC XT with Parallel Printer](../../parallel/)
- [IBM PC XT with Serial Console](../../serial/)
- [IBM PC AT with 80-Column Consoles](../at/)
- [COMPAQ DeskPro 386 with 80-Column Consoles](../386/)
{% endcapture %}
{% include_relative _overview.md hw="xt" options=options %}
