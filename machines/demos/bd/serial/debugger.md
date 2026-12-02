---
layout: page
title: BASIC-DOS with a Serial Port and Debugger
permalink: /machines/demos/bd/serial/debugger/
redirect_from:
  - /demos/bd/serial/debugger/
  - /demos/serial/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-serial-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS HD Serial Port"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5160" %}
