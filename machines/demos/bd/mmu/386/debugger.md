---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with Extended Memory and Debugger
permalink: /machines/demos/bd/mmu/386/debugger/
redirect_from:
  - /demos/bd/mmu/386/debugger/
  - /demos/mmu/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-2mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Extended Memory"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

{% include machine.html id="deskpro386" %}
