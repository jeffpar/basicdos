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
    config: /machines/pcx86/ibm/5160/ibm-5160-dual-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Multi-Console Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5160" %}
