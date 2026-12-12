---
layout: page
title: BASIC-DOS on an IBM PC with Two 80-Column Consoles
permalink: /machines/demos/bd/d80/pc/
redirect_from:
  - /demos/bd/d80/pc/
  - /demos/d80/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-cga-256kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS 80-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, a Color Display, and two diskette drives.  It boots the BASIC-DOS 80-Column Demo diskette and runs two 80-column consoles, one above the other; use **SHIFT-TAB** to toggle focus.

{% include machine.html id="ibm5150" %}

{% capture options %}
### Related Demo Options

- **IBM PC with 80-Column Consoles**
- [IBM PC with 80-Column Consoles and VT100 Debugger](debug/)
- [IBM PC XT with 80-Column Consoles](../xt/)
- [IBM PC XT with 80-Column Consoles and VT100 Debugger](../xt/debug/)
- [IBM PC AT with 80-Column Consoles](../at/)
- [IBM PC AT with 80-Column Consoles and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with 80-Column Consoles](../386/)
- [COMPAQ DeskPro 386 with 80-Column Consoles and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
