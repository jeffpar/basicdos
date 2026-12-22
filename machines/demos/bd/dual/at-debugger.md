---
layout: page
title: BASIC-DOS on an IBM PC AT with Dual Monitors and Debugger
permalink: /machines/demos/bd/dual/at/debugger/
redirect_from:
  - /demos/bd/dual/at/debugger/
  - /demos/dual/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-dual-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Dual-Monitor Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5170" %}
