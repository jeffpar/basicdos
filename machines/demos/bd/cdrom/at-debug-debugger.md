---
layout: page
title: BASIC-DOS on an IBM PC AT with CD-ROM and VT100 and PCjs Debuggers
permalink: /machines/demos/bd/cdrom/at/debug/debugger/
redirect_from:
  - /machines/demos/bd/cdrom/debug/at/debugger/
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
    config: /machines/pcx86/ibm/5170/ibm-5170-vga-640kb-cdrom.json
    debugger: true
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include vt100-demo.html id="ibm5170" %}
