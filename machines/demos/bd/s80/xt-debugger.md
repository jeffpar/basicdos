---
layout: page
title: BASIC-DOS on an IBM PC XT with a Single Console and Debugger
permalink: /machines/demos/bd/s80/xt/debugger/
redirect_from:
  - /demos/bd/s80/xt/debugger/
  - /demos/s80/xt/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb-fpu.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Single"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5160" %}
