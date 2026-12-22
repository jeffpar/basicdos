---
layout: page
title: BASIC-DOS on an IBM PC XT with a Single Console and Debugger
permalink: /machines/demos/bd/s80/xt/debugger/
redirect_from:
  - /demos/bd/s80/xt/debugger/
  - /demos/s80/xt/debugger/
  - /machines/demos/bd/mouse/xt/debugger/
  - /demos/bd/mouse/xt/debugger/
  - /demos/mouse/xt/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5160" %}
