---
layout: page
title: BASIC-DOS Networking on a COMPAQ DeskPro 386 with Debugger
permalink: /machines/demos/bd/net/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-2mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Networking"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="deskpro386" %}
{% include modem.html id="deskpro386" nic="ne2000" %}
