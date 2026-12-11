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
    config: /machines/pcx86/ibm/ibm-5170-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS 80-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS 80-Column Demo diskette and runs two 80-column consoles, one above the other; use **SHIFT-TAB** to toggle focus.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- [IBM PC with 80-Column Consoles](../pc/)
- [IBM PC with 80-Column Consoles and VT100 Debugger](../pc/debug/)
- [IBM PC XT with 80-Column Consoles](../xt/)
- [IBM PC XT with 80-Column Consoles and VT100 Debugger](../xt/debug/)
- **IBM PC AT with 80-Column Consoles**
- [IBM PC AT with 80-Column Consoles and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with 80-Column Consoles](../386/)
- [COMPAQ DeskPro 386 with 80-Column Consoles and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
