---
layout: page
title: BASIC-DOS on a COMPAQ Portable with Debugger
permalink: /machines/demos/bd/portable/debugger/
redirect_from: /demos/bd/portable/debugger/
machines:
  - id: compaq
    type: pcx86
    config: /machines/pcx86/compaq/portable/compaq-portable-vdu-256kb.json
    debugger: true
    autoMount:
      A:
        path: /disks/current/BASICDOS-360K-DISK1.json
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="compaq" %}
