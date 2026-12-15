---
layout: page
title: BASIC-DOS Shared Network Drive on Two IBM PC ATs
permalink: /machines/demos/bd/net/shared/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-ega-2mb.json
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
    autoType: 'NET USE D: \\\\BASICDOS.COM\\WORK\r'
  - id: ibm5170b
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-ega-2mb.json
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
    autoType: 'NET USE D: \\\\BASICDOS.COM\\WORK\r'
---

The machines below are two IBM PC ATs (Model 5170), each with a 6Mhz 80286, 2Mb of memory, an Enhanced Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, a serial mouse on COM1, a Hayes-compatible modem on COM2, and an NE2000 network adapter.

The boot sector displays `Diskette loading...`; press **P** for protected-mode, **R** for real-mode (the default in this case), **V** for verbose driver messages, or **?** for the option to skip drivers.

{% include pc-pair.html id="ibm5170" id2="ibm5170b" %}
{% include modem.html id="ibm5170" nic="ne2000" %}
{% include modem.html id="ibm5170b" nic="ne2000" %}

{% capture options %}
### Related Demo Options

- **IBM PC AT with Shared Network Drive**
- [IBM PC AT with Shared Network Drive and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with Shared Network Drive](../386/)
- [COMPAQ DeskPro 386 with NE2000 Shared Network Drive](../386/ne2000/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
