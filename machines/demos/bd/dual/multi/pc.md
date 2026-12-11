---
layout: page
title: BASIC-DOS on an IBM PC with Dueling Monitors
permalink: /machines/demos/bd/dual/multi/pc/
redirect_from:
  - /demos/bd/dual/multi/pc/
  - /demos/dual/multi/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-dual-128kb.json
    debugger: available
    sizeRAM: 256
    autoMount:
      A: "BASIC-DOS Multi-Console Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, two monitors (a Monochrome Display and a Color Display), and two diskette drives.  It boots the BASIC-DOS Multi-Console Demo diskette and runs FOUR consoles, two on each monitor.

{% include machine.html id="ibm5150" name="IBM PC, 256Kb RAM, Dual Floppy Drives, MDA and CGA" %}

Use **SHIFT-TAB** to move keyboard focus from one console to the next.

{% capture options %}
### Related Demo Options

- **IBM PC with Dueling Monitors**
- [IBM PC with Dual Monitors](../../pc/)
- [IBM PC with Dual Monitors and VT100 Debugger](../../pc/debug/)
- [IBM PC XT with Dueling Monitors](../xt/)
- [IBM PC XT with Dual Monitors and VT100 Debugger](../../xt/debug/)
- [IBM PC AT with Dueling Monitors](../at/)
- [IBM PC AT with Dual Monitors and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with Dueling Monitors](../386/)
- [COMPAQ DeskPro 386 with Dual Monitors and VT100 Debugger](../../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
