---
layout: page
title: BASIC-DOS on an IBM PC AT with Multiple Video Pages
permalink: /machines/demos/bd/p80/at/
redirect_from:
  - /demos/bd/p80/at/
  - /demos/p80/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Multi-Page Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS Multi-Page Demo diskette and runs Multiple Video Pages, each on its own page of video memory.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

Use **SHIFT-TAB** to switch between them.

{% capture options %}
### Related Demo Options

- [IBM PC with Multiple Video Pages](../pc/)
- [IBM PC XT with Multiple Video Pages](../xt/)
- **IBM PC AT with Multiple Video Pages**
- [IBM PC AT with Multiple Video Pages and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with Multiple Video Pages](../386/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
