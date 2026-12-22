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
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-ega-1mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Multi-Page Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
