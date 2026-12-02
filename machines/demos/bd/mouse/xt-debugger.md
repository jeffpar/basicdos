---
layout: page
title: BASIC-DOS on an IBM PC XT with a Mouse and Debugger
permalink: /machines/demos/bd/mouse/xt/debugger/
redirect_from:
  - /demos/bd/mouse/xt/debugger/
  - /demos/mouse/xt/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-ega-640kb-mouse.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Mouse"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5160" %}
