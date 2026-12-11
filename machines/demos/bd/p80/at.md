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
    config: /machines/pcx86/ibm/ibm-5170-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Multi-Page Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS Multi-Page Demo diskette and runs Multiple Video Pages, each on its own page of video memory; use **SHIFT-TAB** to switch between them.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- [IBM PC with Multiple Video Pages](../pc/)
- [IBM PC XT with Multiple Video Pages](../xt/)
- [IBM PC XT with Multiple Video Pages and VT100 Debugger](../xt/debug/)
- **IBM PC AT with Multiple Video Pages**
- [IBM PC AT with Multiple Video Pages and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with Multiple Video Pages](../386/)
- [COMPAQ DeskPro 386 with Multiple Video Pages and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
