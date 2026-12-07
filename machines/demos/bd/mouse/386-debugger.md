---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a Mouse and Debugger
permalink: /machines/demos/bd/mouse/386/debugger/
redirect_from:
  - /demos/bd/mouse/386/debugger/
  - /demos/mouse/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-1mb-mouse.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Mouse Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
