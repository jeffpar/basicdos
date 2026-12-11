---
layout: page
title: BASIC-DOS on an IBM PC XT with a Math Coprocessor
permalink: /machines/demos/bd/fpu/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb-fpu.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088 and an 8087 math coprocessor, 640K of memory, a Color Display, two diskette drives, and a 20Mb hard disk.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 in drive B:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.

{% include machine.html id="ibm5160" %}

{% capture options %}
### Related Demo Options

- [IBM PC with Coprocessor](../pc/)
- [IBM PC with Coprocessor and VT100 Debugger](../pc/debug/)
- **IBM PC XT with Coprocessor**
- [IBM PC XT with Coprocessor and VT100 Debugger](debug/)
- [IBM PC AT with Coprocessor](../at/)
- [IBM PC AT with Coprocessor and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with Coprocessor](../386/)
- [COMPAQ DeskPro 386 with Coprocessor and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="xt" options=options %}
