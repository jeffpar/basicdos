---
layout: page
title: BASIC-DOS on an IBM PC XT with Two 40-Column Consoles
permalink: /machines/demos/bd/d40/xt/
redirect_from:
  - /demos/bd/d40/xt/
  - /demos/d40/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS 40-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, a 20Mb hard disk, an empty 25Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS 40-Column Demo diskette and runs two 40-column consoles side by side.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

Use **SHIFT-TAB** to toggle focus.

{% capture options %}
### Related Demo Options

- [IBM PC with 40-Column Consoles](../pc/)
- **IBM PC XT with 40-Column Consoles**
- [IBM PC XT with 40-Column Consoles and VT100 Debugger](debug/)
- [IBM PC XT with Parallel Printer](../../parallel/)
- [IBM PC XT with Serial Console](../../serial/)
- [IBM PC AT with 40-Column Consoles](../at/)
- [COMPAQ DeskPro 386 with 40-Column Consoles](../386/)
{% endcapture %}
{% include_relative _overview.md hw="xt" options=options %}
