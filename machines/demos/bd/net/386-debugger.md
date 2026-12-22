---
layout: page
title: BASIC-DOS Networking on a COMPAQ DeskPro 386 with Debugger
permalink: /machines/demos/bd/net/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-2mb-e100.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
{% include modem.html id="deskpro386" nic="e100" %}
