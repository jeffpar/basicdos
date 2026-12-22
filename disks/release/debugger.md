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
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb-fpu.json
    debugger: true
    autoMount:
      A:
        path: /disks/current/BASICDOS-360K-DISK1.json
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5150" %}
