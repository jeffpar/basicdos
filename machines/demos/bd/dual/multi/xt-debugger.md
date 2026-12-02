---
layout: page
title: BASIC-DOS on an IBM PC XT with Dual Monitors, Consoles, and Debugger
permalink: /machines/demos/bd/dual/multi/xt/debugger/
redirect_from:
  - /demos/bd/dual/multi/xt/debugger/
  - /demos/dual/multi/xt/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-dual-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Multi-Console"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5160" %}
