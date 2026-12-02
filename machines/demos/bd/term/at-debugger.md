---
layout: page
title: BASIC-DOS on an IBM PC AT with 640K, No Video, Two VT100 Terminals, and Debugger
permalink: /machines/demos/bd/term/at/debugger/
redirect_from:
  - /demos/bd/term/at/debugger/
  - /demos/term/at/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Terminal (COM1)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com1
  - id: vt100b
    type: vt100
    name: DEC VT100 Terminal (COM2)
    config: /machines/dec/vt100/vt100b.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com2
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-novideo-640kb.json
    debugger: true
    connection: com1->vt100.serialPort,com2->vt100b.serialPort
    autoMount:
      A: "BASIC-DOS HD Multi-Terminal"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

{% include vt100-demo.html id="ibm5170" headless=true terminal2="vt100b" %}
