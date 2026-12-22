---
layout: page
title: BASIC-DOS on an IBM PC XT with Two 40-Column Consoles and Debugger
permalink: /machines/demos/bd/d40/xt/debugger/
redirect_from:
  - /demos/bd/d40/xt/debugger/
  - /demos/d40/xt/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS 40-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5160" %}
