---
layout: page
title: BASIC-DOS on an IBM PC with a Math Coprocessor
permalink: /machines/demos/bd/fpu/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb-fpu.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088 and an 8087 math coprocessor, 256K of memory, a Color Display, two diskette drives, and a serial mouse on COM1.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 in drive B:.

{% include machine.html id="ibm5150" %}

{% capture options %}
### Related Demo Options

- **IBM PC with Coprocessor**
- [IBM PC with Coprocessor and VT100 Debugger](debug/)
- [IBM PC XT with Coprocessor](../xt/)
- [IBM PC AT with Coprocessor](../at/)
- [COMPAQ DeskPro 386 with Coprocessor](../386/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
