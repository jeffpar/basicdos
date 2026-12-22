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
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-ega-1mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS 40-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
