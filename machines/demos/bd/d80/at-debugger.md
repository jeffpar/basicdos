---
layout: page
title: BASIC-DOS on an IBM PC AT with Two 80-Column Consoles and Debugger
permalink: /machines/demos/bd/d80/at/debugger/
redirect_from:
  - /demos/bd/d80/at/debugger/
  - /demos/d80/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS 80-Cols"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

{% include machine.html id="ibm5170" %}
