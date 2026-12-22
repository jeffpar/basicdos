---
layout: page
title: BASIC-DOS Networking on an IBM PC AT with Debugger
permalink: /machines/demos/bd/net/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-2mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" nic="ne2000" %}
