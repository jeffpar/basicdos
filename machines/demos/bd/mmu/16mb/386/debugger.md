---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with 16Mb of Memory and Debugger
permalink: /machines/demos/bd/mmu/16mb/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-16mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Ext. Memory Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
