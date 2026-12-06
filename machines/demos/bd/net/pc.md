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
      A: "BASIC-DOS Networking"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 640K of memory, a Color Display, two diskette drives, and a Hayes-compatible modem on COM2.  It boots the BASIC-DOS Networking diskette, which runs a single 80-column console, with the PC DOS 1.00 diskette in drive B:.  This page is the other end of the modem: a small network whose web server has this site's pages, and every other site's pages as the Internet Archive captured them.

{% include machine.html id="ibm5150" name="IBM PC, 640Kb RAM, Dual Floppy Drives, CGA" %}
{% include modem.html id="ibm5150" %}

Additional hardware options:

- [Networking on IBM PC XT](../xt/)
- [Networking on IBM PC AT](../at/)
- [Networking on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="pc" %}
