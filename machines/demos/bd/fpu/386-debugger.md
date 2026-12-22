---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a Math Coprocessor and Debugger
permalink: /machines/demos/bd/fpu/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-ega-1mb-fpu.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
