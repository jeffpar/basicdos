---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a Single Console and Debugger
permalink: /machines/demos/bd/s80/386/debugger/
redirect_from:
  - /demos/bd/s80/386/debugger/
  - /demos/s80/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-1mb-fpu.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Single"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="deskpro386" %}
