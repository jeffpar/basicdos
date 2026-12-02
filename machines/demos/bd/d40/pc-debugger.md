---
layout: page
title: BASIC-DOS on an IBM PC with Two 40-Column Consoles and Debugger
permalink: /machines/demos/bd/d40/pc/debugger/
redirect_from:
  - /demos/bd/d40/pc/debugger/
  - /demos/d40/pc/debugger/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-cga-128kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS 40-Cols"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

{% include machine.html id="ibm5150" %}
