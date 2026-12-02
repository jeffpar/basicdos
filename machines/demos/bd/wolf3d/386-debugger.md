---
layout: page
title: Wolfenstein 3D on a COMPAQ DeskPro 386 Running BASIC-DOS with Debugger
permalink: /machines/demos/bd/wolf3d/386/debugger/
redirect_from:
  - /demos/bd/wolf3d/386/debugger/
  - /demos/wolf3d/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-2mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Wolf3D"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="deskpro386" %}
