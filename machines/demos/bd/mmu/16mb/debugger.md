---
layout: page
title: BASIC-DOS on an IBM PC AT with 16Mb of Memory and Debugger
permalink: /machines/demos/bd/mmu/16mb/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-16mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Extended Memory"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

{% include machine.html id="ibm5170" %}
