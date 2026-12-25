---
layout: page
title: BASIC-DOS Long Filenames on a COMPAQ DeskPro 386 with Debugger
permalink: /machines/demos/bd/lfn/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-1mb.json
    debugger: true
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Long Filenames Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
