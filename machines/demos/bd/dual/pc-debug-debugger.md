---
layout: page
title: BASIC-DOS on an IBM PC with Dual Monitors and VT100 and PCjs Debuggers
permalink: /machines/demos/bd/dual/pc/debug/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5150.com2
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-dual-128kb.json
    sizeRAM: 256
    debugger: true
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Dual-Monitor Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include vt100-demo.html id="ibm5150" %}
