---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with Multiple Video Pages and Debugger
permalink: /machines/demos/bd/p80/386/debugger/
redirect_from:
  - /demos/bd/p80/386/debugger/
  - /demos/p80/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-1mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Multi-Page"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

{% include machine.html id="deskpro386" %}
