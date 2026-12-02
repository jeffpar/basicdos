---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with Two 40-Column Consoles and Debugger
permalink: /machines/demos/bd/d40/386/debugger/
redirect_from:
  - /demos/bd/d40/386/debugger/
  - /demos/d40/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-1mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS 40-Cols"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

{% include machine.html id="deskpro386" %}
