---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a CD-ROM Drive, Dual Monitors, and Debugger
permalink: /machines/demos/bd/cdrom/dual/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-dual-2mb-cdrom.json
    debugger: true
    autoMount:
      A: "BASIC-DOS CD-ROM Dual-Monitor Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
