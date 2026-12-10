---
layout: page
title: BASIC-DOS Networking on an IBM PC
permalink: /machines/demos/bd/net/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-cga-128kb.json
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

Additional hardware options:

- [Networking on IBM PC XT](../xt/)
- [Networking on IBM PC AT](../at/)
- [Networking on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="pc" %}
