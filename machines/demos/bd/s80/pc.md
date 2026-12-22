---
layout: page
title: BASIC-DOS on an IBM PC with a Single Console
permalink: /machines/demos/bd/s80/pc/
redirect_from:
  - /demos/bd/s80/pc/
  - /demos/s80/pc/
  - /machines/demos/bd/mouse/pc/
  - /demos/bd/mouse/pc/
  - /demos/mouse/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, a Color Display, two diskette drives, and a serial mouse on COM1.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 (whose BASIC samples include DONKEY.BAS) in drive B:.

{% include machine.html id="ibm5150" %}

Use the **MEM** command to display current memory usage.

{% capture options %}
### Related Demo Options

- **IBM PC with Single Console**
- [IBM PC with Single Console and VT100 Debugger](debug/)
- [IBM PC XT with Single Console](../xt/)
- [IBM PC AT with Single Console](../at/)
- [COMPAQ DeskPro 386 with Single Console](../386/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
