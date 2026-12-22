---
layout: page
title: BASIC-DOS on an IBM PC with Two 80-Column Consoles and Debugger
permalink: /machines/demos/bd/d80/pc/debugger/
redirect_from:
  - /demos/bd/d80/pc/debugger/
  - /demos/d80/pc/debugger/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS 80-Column Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5150" %}
