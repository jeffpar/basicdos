---
layout: page
title: BASIC-DOS on an IBM PC XT with a Single Console
permalink: /machines/demos/bd/s80/xt/
redirect_from:
  - /demos/bd/s80/xt/
  - /demos/s80/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, and a 20Mb hard disk.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 (whose BASIC samples include DONKEY.BAS) in drive B:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

Use the **MEM** command to display current memory usage.

{% capture options %}
### Related Demo Options

- [IBM PC with Single Console](../pc/)
- [IBM PC with Single Console and VT100 Debugger](../pc/debug/)
- **IBM PC XT with Single Console**
- [IBM PC XT with Single Console and VT100 Debugger](debug/)
- [IBM PC AT with Single Console](../at/)
- [IBM PC AT with Single Console and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with Single Console](../386/)
- [COMPAQ DeskPro 386 with Single Console and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="xt" options=options %}
