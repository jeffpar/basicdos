---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a Single Console and Debugger
permalink: /machines/demos/bd/s80/386/debugger/
redirect_from:
  - /demos/bd/s80/386/debugger/
  - /demos/s80/386/debugger/
  - /machines/demos/bd/mouse/386/debugger/
  - /demos/bd/mouse/386/debugger/
  - /demos/mouse/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-cga-1mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
