---
layout: page
title: BASIC-DOS on an IBM PC AT with 16Mb of Memory and Debugger
permalink: /machines/demos/bd/mmu/16mb/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-ega-16mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Ext. Memory Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5170" %}
