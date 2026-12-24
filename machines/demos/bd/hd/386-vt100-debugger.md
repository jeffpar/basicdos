---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with 20Mb Hard Disk, VT100 Console, and Debugger
permalink: /machines/demos/bd/hd/386/vt100/debugger/
redirect_from:
  - /machines/demos/bd/vt100/386/debugger/
  - /demos/bd/vt100/386/debugger/
  - /demos/vt100/386/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com1
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-1mb-nomouse.json
    debugger: true
    connection: com1->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD VT100 Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include vt100-demo.html id="deskpro386" %}
