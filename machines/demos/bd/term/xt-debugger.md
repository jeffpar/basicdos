---
layout: page
title: BASIC-DOS on an IBM PC XT with 640K, No Video, a VT100 Terminal, and Debugger
permalink: /machines/demos/bd/term/xt/debugger/
redirect_from:
  - /demos/bd/term/xt/debugger/
  - /demos/term/xt/debugger/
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
    config: /machines/pcx86/ibm/ibm-5160-novideo-640kb.json
    debugger: true
    connection: com1->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD Terminal"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include vt100-demo.html id="ibm5160" headless=true %}
{% include claude.html id="ibm5160" %}
