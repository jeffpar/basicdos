---
layout: page
title: BASIC-DOS Networking on an IBM PC XT with Debugger
permalink: /machines/demos/bd/net/xt/debugger/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-640kb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5160" %}
{% include modem.html id="ibm5160" %}
