---
layout: page
title: BASIC-DOS Networking on an IBM PC XT with VT100 and PCjs Debuggers
permalink: /machines/demos/bd/net/xt/debug/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (COM3)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5160.com3
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-640kb.json
    debugger: true
    connection: com3->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Networking Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include vt100-demo.html id="ibm5160" %}
{% include modem.html id="ibm5160" %}
