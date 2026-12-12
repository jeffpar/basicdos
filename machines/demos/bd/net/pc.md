---
layout: page
title: BASIC-DOS Networking on an IBM PC
permalink: /machines/demos/bd/net/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-cga-256kb.json
    debugger: available
    sizeRAM: 640
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, and a Hayes-compatible modem on COM2.  The boot sector displays `Diskette loading...`; press **V** for verbose driver messages, or **?** for the option to skip drivers.

{% include machine.html id="ibm5150" name="IBM PC, 640Kb RAM, Dual Floppy Drives, CGA" %}
{% include modem.html id="ibm5150" %}

{% capture options %}
### Related Demo Options

- **IBM PC with Networking**
- [IBM PC with Networking and VT100 Debugger](debug/)
- [IBM PC XT with Networking](../xt/)
- [IBM PC XT with Networking and VT100 Debugger](../xt/debug/)
- [IBM PC AT with Networking](../at/)
- [IBM PC AT with Networking and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with Networking](../386/)
- [COMPAQ DeskPro 386 with Networking and VT100 Debugger](../386/debug/)
- [COMPAQ DeskPro 386 with NE2000 Networking](../386/ne2000/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
