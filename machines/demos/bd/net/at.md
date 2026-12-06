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
      A: "BASIC-DOS Networking"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 2Mb of memory (640K of conventional memory and 1408K of extended memory), a Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, a serial mouse on COM1, a Hayes-compatible modem on COM2, and an NE2000 network adapter.  It boots the BASIC-DOS Networking diskette, which runs a single 80-column console, with the PC DOS 1.00 diskette in drive B:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time.  This page is the other end of the NE2000: a small network whose web server has this site's pages, and every other site's pages as the Internet Archive captured them.

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" nic="ne2000" %}

Additional hardware options:

- [Networking on IBM PC](../pc/)
- [Networking on IBM PC XT](../xt/)
- [Networking on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="at" %}
