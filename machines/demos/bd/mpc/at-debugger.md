---
layout: page
title: BASIC-DOS on a Multimedia IBM PC AT with Debugger
permalink: /machines/demos/bd/mpc/at/debugger/
redirect_from:
  - /machines/demos/bd/wolf3d/at/debugger/
  - /demos/bd/wolf3d/at/debugger/
  - /demos/wolf3d/at/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-vga-16mb-cdrom.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Wolf3D Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="ibm5170" %}
