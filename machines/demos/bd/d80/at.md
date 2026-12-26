---
layout: page
title: BASIC-DOS on an IBM PC AT with Two 80-Column Consoles
permalink: /machines/demos/bd/d80/at/
redirect_from:
  - /demos/bd/d80/at/
  - /demos/d80/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS 80-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS 80-Column Demo diskette and runs two 80-column consoles, one above the other.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

Use **SHIFT-TAB** to toggle focus.

{% capture options %}
### Related Demo Options

- [IBM PC with 80-Column Consoles](../pc/)
- [IBM PC XT with 80-Column Consoles](../xt/)
- **IBM PC AT with 80-Column Consoles**
- [IBM PC AT with 80-Column Consoles and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with 80-Column Consoles](../386/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
