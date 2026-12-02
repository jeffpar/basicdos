---
layout: page
title: BASIC-DOS on an IBM PC XT with Multiple Video Pages and Debugger
permalink: /machines/demos/bd/p80/xt/debugger/
redirect_from:
  - /demos/bd/p80/xt/debugger/
  - /demos/p80/xt/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Multi-Page"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

{% include machine.html id="ibm5160" %}
