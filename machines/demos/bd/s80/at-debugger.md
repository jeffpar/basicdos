---
layout: page
title: BASIC-DOS on an IBM PC AT with a Single Console and Debugger
permalink: /machines/demos/bd/s80/at/debugger/
redirect_from:
  - /demos/bd/s80/at/debugger/
  - /demos/s80/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-640kb-fpu.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Single"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5170" %}
