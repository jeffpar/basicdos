---
layout: page
title: BASIC-DOS Networking on an IBM PC with Debugger
permalink: /machines/demos/bd/net/pc/debugger/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb.json
    debugger: true
    sizeRAM: 640
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5150" name="IBM PC, 640Kb RAM, Dual Floppy Drives, CGA" %}
{% include modem.html id="ibm5150" %}
