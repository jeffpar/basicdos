---
layout: page
title: BASIC-DOS on an IBM PC AT with a Single Console and Debugger
permalink: /machines/demos/bd/s80/at/debugger/
redirect_from:
  - /demos/bd/s80/at/debugger/
  - /demos/s80/at/debugger/
  - /machines/demos/bd/mouse/at/debugger/
  - /demos/bd/mouse/at/debugger/
  - /demos/mouse/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-cga-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5170" %}
