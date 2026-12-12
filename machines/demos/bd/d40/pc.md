---
layout: page
title: BASIC-DOS on an IBM PC with Two 40-Column Consoles
permalink: /machines/demos/bd/d40/pc/
redirect_from:
  - /demos/bd/d40/pc/
  - /demos/d40/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-cga-256kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS 40-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, a Color Display, and two diskette drives.  It boots the BASIC-DOS 40-Column Demo diskette and runs two 40-column consoles side by side; use **SHIFT-TAB** to toggle focus.

{% include machine.html id="ibm5150" %}

{% capture options %}
### Related Demo Options

- **IBM PC with 40-Column Consoles**
- [IBM PC with 40-Column Consoles and VT100 Debugger](debug/)
- [IBM PC XT with 40-Column Consoles](../xt/)
- [IBM PC XT with 40-Column Consoles and VT100 Debugger](../xt/debug/)
- [IBM PC AT with 40-Column Consoles](../at/)
- [IBM PC AT with 40-Column Consoles and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with 40-Column Consoles](../386/)
- [COMPAQ DeskPro 386 with 40-Column Consoles and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
