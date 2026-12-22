---
layout: page
title: BASIC-DOS on an IBM PC XT with a Serial Console and Debugger
permalink: /machines/demos/bd/serial/debugger/
redirect_from:
  - /demos/bd/serial/debugger/
  - /demos/serial/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-serial-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS HD Serial Port Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5160" %}
