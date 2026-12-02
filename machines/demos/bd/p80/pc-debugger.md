---
layout: page
title: BASIC-DOS on an IBM PC with Multiple Video Pages and Debugger
permalink: /machines/demos/bd/p80/pc/debugger/
redirect_from:
  - /demos/bd/p80/pc/debugger/
  - /demos/p80/pc/debugger/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-mda-64kb.json
    debugger: true
    sizeRAM: 256
    autoMount:
      A: "BASIC-DOS Multi-Page"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

{% include machine.html id="ibm5150" name="IBM PC, 256Kb RAM, Dual Floppy Drives, MDA, No Ports" %}
