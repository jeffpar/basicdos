---
layout: page
title: BASIC-DOS on an IBM PC with a Mouse and Debugger
permalink: /machines/demos/bd/mouse/pc/debugger/
redirect_from:
  - /demos/bd/mouse/pc/debugger/
  - /demos/mouse/pc/debugger/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-ega-256kb-mouse.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Mouse"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5150" %}
