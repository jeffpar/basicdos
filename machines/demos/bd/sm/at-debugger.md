---
layout: page
title: BASIC-DOS Session Manager on an IBM PC AT with Debugger
permalink: /machines/demos/bd/sm/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-2mb.json
    debugger: true
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Session Manager Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5170" %}
