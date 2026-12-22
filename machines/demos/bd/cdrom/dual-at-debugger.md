---
layout: page
title: BASIC-DOS on an IBM PC AT with a CD-ROM Drive, Dual Monitors, and Debugger
permalink: /machines/demos/bd/cdrom/dual/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-dual-640kb-cdrom.json
    debugger: true
    autoMount:
      A: "BASIC-DOS CD-ROM Dual-Monitor Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5170" %}
