---
layout: page
title: BASIC-DOS on an IBM PC with Multiple Video Pages
permalink: /machines/demos/bd/p80/pc/
redirect_from:
  - /demos/bd/p80/pc/
  - /demos/p80/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-mda-64kb.json
    debugger: available
    sizeRAM: 256
    autoMount:
      A: "BASIC-DOS Multi-Page Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, a Monochrome Display, and two diskette drives.  It boots the BASIC-DOS Multi-Page Demo diskette and runs three full-screen consoles, but a monochrome adapter has memory for only one page, so the other two consoles get virtual pages (4,000 bytes each) in system memory instead; use **SHIFT-TAB** to switch between them, and the page of the console you switch to trades places with the page on the screen.  The other machines run this demo on a Color Display, with each console on its own page of video memory.

{% include machine.html id="ibm5150" name="IBM PC, 256Kb RAM, Dual Floppy Drives, MDA, No Ports" %}

{% capture options %}
### Related Demo Options

- **IBM PC with Multiple Video Pages**
- [IBM PC XT with Multiple Video Pages](../xt/)
- [IBM PC XT with Multiple Video Pages and VT100 Debugger](../xt/debug/)
- [IBM PC AT with Multiple Video Pages](../at/)
- [IBM PC AT with Multiple Video Pages and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with Multiple Video Pages](../386/)
- [COMPAQ DeskPro 386 with Multiple Video Pages and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
