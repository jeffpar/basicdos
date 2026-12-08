---
layout: page
title: BASIC-DOS Shared Network Drive on Two IBM PC ATs
permalink: /machines/demos/bd/net/shared/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-2mb.json
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
    autoType: 'NET USE D: \\\\BASICDOS.COM\\WORK\r'
  - id: ibm5170b
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-2mb.json
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
    autoType: 'NET USE D: \\\\BASICDOS.COM\\WORK\r'
---

The machines below are two IBM PC ATs (Model 5170), each with a 6Mhz 80286, 2Mb of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, a serial mouse on COM1, a Hayes-compatible modem on COM2, and an NE2000 network adapter.  Each boots the BASIC-DOS Networking Demo diskette, with release Disk 2 in drive B:, and then connects its network drive (D:) to the same share on the network's server.

{% include pc-pair.html id="ibm5170" id2="ibm5170b" %}
{% include modem.html id="ibm5170" nic="ne2000" %}
{% include modem.html id="ibm5170b" nic="ne2000" %}

Additional hardware options:

- [Shared Network Drive on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="at" %}
