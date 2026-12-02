---
layout: page
title: Wolfenstein 3D on an IBM PC AT Running BASIC-DOS with Debugger
permalink: /machines/demos/bd/wolf3d/at/debugger/
redirect_from:
  - /demos/bd/wolf3d/at/debugger/
  - /demos/wolf3d/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-vga-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Wolf3D"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5170" %}
