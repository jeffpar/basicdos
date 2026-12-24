---
layout: page
title: BASIC-DOS on an IBM PC XT with 20Mb Hard Disk, VT100 Console, and Debugger
permalink: /machines/demos/bd/hd/xt/vt100/debugger/
redirect_from:
  - /machines/demos/bd/vt100/xt/debugger/
  - /demos/bd/vt100/xt/debugger/
  - /demos/vt100/xt/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5160.com1
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-ega-640kb-nomouse.json
    debugger: true
    connection: com1->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD VT100 Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include vt100-demo.html id="ibm5160" %}
