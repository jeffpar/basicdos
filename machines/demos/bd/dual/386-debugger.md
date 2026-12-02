---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with Dual Monitors and Debugger
permalink: /machines/demos/bd/dual/386/debugger/
redirect_from:
  - /demos/bd/dual/386/debugger/
  - /demos/dual/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-dual-1mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Dual Monitor"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="deskpro386" %}
