---
layout: page
title: BASIC-DOS on an IBM PC with Single Console and VT100 and PCjs Debuggers
permalink: /machines/demos/bd/s80/pc/debug/debugger/
redirect_from:
  - /machines/demos/bd/mouse/pc/debug/debugger/
  - /machines/demos/bd/debug/pc/debugger/
  - /demos/bd/debug/pc/debugger/
  - /demos/debug/pc/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5150.com2
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb.json
    debugger: true
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

{% include vt100-demo.html id="ibm5150" %}
