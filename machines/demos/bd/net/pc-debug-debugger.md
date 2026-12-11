---
layout: page
title: BASIC-DOS Networking on an IBM PC with VT100 and PCjs Debuggers
permalink: /machines/demos/bd/net/pc/debug/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5150.com1
  - id: ibm5150
    type: pcx86
    name: IBM PC, 640Kb RAM, Dual Floppy Drives, CGA
    sizeRAM: 640
    config: /machines/pcx86/ibm/ibm-5150-cga-128kb.json
    debugger: true
    connection: com1->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Networking Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include vt100-demo.html id="ibm5150" %}
{% include modem.html id="ibm5150" %}
