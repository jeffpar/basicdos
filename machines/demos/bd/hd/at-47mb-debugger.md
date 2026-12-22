---
layout: page
title: BASIC-DOS on an IBM PC AT with an Empty Hard Disk and PCjs Debugger
permalink: /machines/demos/bd/hd/at/47mb/debugger/
redirect_from:
  - /machines/demos/bd/mmu/47mb/debugger/
  - /machines/demos/bd/mmu/vt100/47mb/debugger/
  - /demos/bd/mmu/vt100/47mb/debugger/
  - /demos/mmu/vt100/47mb/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com2
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-2mb-47mb.json
    debugger: true
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

{% include vt100-demo.html id="ibm5170" %}
