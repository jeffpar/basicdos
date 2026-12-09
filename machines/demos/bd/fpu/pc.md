---
layout: page
title: BASIC-DOS on an IBM PC with a Math Coprocessor
permalink: /machines/demos/bd/fpu/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-cga-128kb-fpu.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088 and an 8087 math coprocessor, 128K of memory, a Color Display, and two diskette drives.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 in drive B:.

{% include machine.html id="ibm5150" %}

Additional hardware options:

- [Coprocessor on IBM PC XT](../xt/)
- [Coprocessor on IBM PC AT](../at/)
- [Coprocessor on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="pc" %}
