---
layout: page
title: BASIC-DOS Networking on an IBM PC AT with Debugger
permalink: /machines/demos/bd/net/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-2mb.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Networking"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" nic="ne2000" %}
