---
layout: page
title: BASIC-DOS on an IBM PC AT with a Mouse and Debugger
permalink: /machines/demos/bd/mouse/at/debugger/
redirect_from:
  - /demos/bd/mouse/at/debugger/
  - /demos/mouse/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-ega-640kb-mouse.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Mouse"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5170" %}
