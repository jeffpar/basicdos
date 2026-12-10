---
layout: page
title: BASIC-DOS Networking on an IBM PC XT
permalink: /machines/demos/bd/net/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, a 20Mb hard disk, and a Hayes-compatible modem on COM2.  The boot sector displays `Diskette loading...`; press **V** for verbose driver messages, or **?** for the option to skip drivers.

{% include machine.html id="ibm5160" %}
{% include modem.html id="ibm5160" %}

Additional hardware options:

- [Networking on IBM PC](../pc/)
- [Networking on IBM PC AT](../at/)
- [Networking on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="xt" %}
