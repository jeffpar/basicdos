---
layout: page
title: BASIC-DOS Networking on an IBM PC AT
permalink: /machines/demos/bd/net/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-2mb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 2Mb of memory (640K of conventional memory and 1408K of extended memory), a Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, a serial mouse on COM1, a Hayes-compatible modem on COM2, and an NE2000 network adapter.  The boot sector displays `Diskette loading...`; press **V** for verbose driver messages, or **?** for the option to skip drivers.

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" nic="ne2000" %}

{% capture options %}
### Related Demo Options

- [IBM PC with Networking](../pc/)
- [IBM PC with Networking and VT100 Debugger](../pc/debug/)
- [IBM PC XT with Networking](../xt/)
- [IBM PC XT with Networking and VT100 Debugger](../xt/debug/)
- **IBM PC AT with Networking**
- [IBM PC AT with Networking and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with Networking](../386/)
- [COMPAQ DeskPro 386 with Networking and VT100 Debugger](../386/debug/)
- [COMPAQ DeskPro 386 with NE2000 Networking](../386/ne2000/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
