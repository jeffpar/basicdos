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
      A: "BASIC-DOS Mouse Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5170" %}
