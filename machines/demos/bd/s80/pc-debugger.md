---
layout: page
title: BASIC-DOS on an IBM PC with Debugger
permalink: /machines/demos/bd/s80/pc/debugger/
redirect_from:
  - /demos/bd/s80/pc/debugger/
  - /demos/s80/pc/debugger/
  - /machines/demos/bd/mouse/pc/debugger/
  - /demos/bd/mouse/pc/debugger/
  - /demos/mouse/pc/debugger/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5150" %}
