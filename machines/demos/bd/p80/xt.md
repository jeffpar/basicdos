---
layout: page
title: BASIC-DOS on an IBM PC XT with Multiple Video Pages
permalink: /machines/demos/bd/p80/xt/
redirect_from:
  - /demos/bd/p80/xt/
  - /demos/p80/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Multi-Page Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, and a 20Mb hard disk.  It boots the BASIC-DOS Multi-Page Demo diskette and runs Multiple Video Pages, each on its own page of video memory; use **SHIFT-TAB** to switch between them.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

{% capture options %}
### Related Demo Options

- [IBM PC with Multiple Video Pages](../pc/)
- **IBM PC XT with Multiple Video Pages**
- [IBM PC XT with Multiple Video Pages and VT100 Debugger](debug/)
- [IBM PC XT with Parallel Printer on LPT1](../../parallel/)
- [IBM PC XT with Serial Console on COM1](../../serial/)
- [IBM PC AT with Multiple Video Pages](../at/)
- [IBM PC AT with Multiple Video Pages and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with Multiple Video Pages](../386/)
- [COMPAQ DeskPro 386 with Multiple Video Pages and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="xt" options=options %}
