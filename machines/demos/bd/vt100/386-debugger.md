---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a VT100 Terminal and Debugger
permalink: /machines/demos/bd/vt100/386/debugger/
redirect_from:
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
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-1mb.json
    debugger: true
    connection: com1->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD VT100"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include vt100-demo.html id="deskpro386" %}
