---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 and PCjs Debuggers
permalink: /machines/demos/bd/hd/386/debug/debugger/
redirect_from:
  - /machines/demos/bd/debug/386/debugger/
  - /demos/bd/debug/386/debugger/
  - /demos/debug/386/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com2
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-1mb.json
    debugger: true
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

{% include vt100-demo.html id="deskpro386" %}
