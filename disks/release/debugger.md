---
layout: page
title: BASIC-DOS Release with Debugger
permalink: /disks/release/debugger/
redirect_from:
  - /download/debugger/
  - /downloads/debugger/
  - /disks/downloads/debugger/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-cga-128kb-fpu.json
    debugger: true
    autoMount:
      A:
        path: /disks/current/BASICDOS-360K.json
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include machine.html id="ibm5150" %}
