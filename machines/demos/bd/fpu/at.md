---
layout: page
title: BASIC-DOS on an IBM PC AT with a Math Coprocessor
permalink: /machines/demos/bd/fpu/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-cga-640kb-fpu.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286 and an 80287 math coprocessor, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 in drive B:.

{% include machine.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- [IBM PC with Coprocessor](../pc/)
- [IBM PC XT with Coprocessor](../xt/)
- **IBM PC AT with Coprocessor**
- [IBM PC AT with Coprocessor and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with Coprocessor](../386/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
