---
layout: page
title: BASIC-DOS on a Multimedia COMPAQ DeskPro 386 with Debugger
permalink: /machines/demos/bd/mpc/386/debugger/
redirect_from:
  - /machines/demos/bd/wolf3d/386/debugger/
  - /demos/bd/wolf3d/386/debugger/
  - /demos/wolf3d/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-16mb-cdrom.json
    debugger: true
    autoMount:
      A: "BASIC-DOS Wolf3D Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
