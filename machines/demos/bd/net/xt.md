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
      A: "BASIC-DOS Networking"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, a 20Mb hard disk, and a Hayes-compatible modem on COM2.  It boots the BASIC-DOS Networking diskette, which runs a single 80-column console, with the PC DOS 1.00 diskette in drive B:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.  This page is the other end of the modem: a small network whose web server has this site's pages, and every other site's pages as the Internet Archive captured them.

{% include machine.html id="ibm5160" %}
{% include modem.html id="ibm5160" %}

Additional hardware options:

- [Networking on IBM PC](../pc/)
- [Networking on IBM PC AT](../at/)
- [Networking on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="xt" %}
