---
layout: page
title: BASIC-DOS on an IBM PC AT with Dueling Monitors and Debugger
permalink: /machines/demos/bd/dual/multi/at/debugger/
redirect_from:
  - /demos/bd/dual/multi/at/debugger/
  - /demos/dual/multi/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-dual-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Multi-Console"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5170" %}
