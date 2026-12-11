---
layout: page
title: BASIC-DOS on an IBM PC AT with a Single Console
permalink: /machines/demos/bd/s80/at/
redirect_from:
  - /demos/bd/s80/at/
  - /demos/s80/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 (whose BASIC samples include DONKEY.BAS) in drive B:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

Use the **MEM** command to display current memory usage.

{% capture options %}
### Related Demo Options

- [IBM PC with Single Console](../pc/)
- [IBM PC with Single Console and VT100 Debugger](../pc/debug/)
- [IBM PC XT with Single Console](../xt/)
- [IBM PC XT with Single Console and VT100 Debugger](../xt/debug/)
- **IBM PC AT with Single Console**
- [IBM PC AT with Single Console and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with Single Console](../386/)
- [COMPAQ DeskPro 386 with Single Console and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
