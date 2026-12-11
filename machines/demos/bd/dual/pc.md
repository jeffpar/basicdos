---
layout: page
title: BASIC-DOS on an IBM PC with Dual Monitors
permalink: /machines/demos/bd/dual/pc/
redirect_from:
  - /demos/bd/dual/pc/
  - /demos/dual/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-dual-128kb.json
    debugger: available
    sizeRAM: 256
    autoMount:
      A: "BASIC-DOS Dual-Monitor Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, two monitors (a Monochrome Display and a Color Display), and two diskette drives.  It boots the BASIC-DOS Dual-Monitor Demo diskette and runs one console on each monitor: PRIMES.BAS on the Monochrome Display and DONKEY.BAS (from release Disk 2 in drive B:) on the Color Display.

{% include machine.html id="ibm5150" name="IBM PC, 256Kb RAM, Dual Floppy Drives, MDA and CGA" %}

Use **SHIFT-TAB** to move keyboard focus from one console to the next.  For even more consoles, try the [Dueling Monitors](../multi/pc/) demo, which runs FOUR consoles, two on each monitor.

{% capture options %}
### Related Demo Options

- **IBM PC with Dual Monitors**
- [IBM PC with Dual Monitors and VT100 Debugger](debug/)
- [IBM PC with Dueling Monitors](../multi/pc/)
- [IBM PC XT with Dual Monitors](../xt/)
- [IBM PC XT with Dual Monitors and VT100 Debugger](../xt/debug/)
- [IBM PC AT with Dual Monitors](../at/)
- [IBM PC AT with Dual Monitors and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with Dual Monitors](../386/)
- [COMPAQ DeskPro 386 with Dual Monitors and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
