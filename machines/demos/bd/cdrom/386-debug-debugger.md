---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with CD-ROM and VT100 and PCjs Debuggers
permalink: /machines/demos/bd/cdrom/386/debug/debugger/
redirect_from:
  - /machines/demos/bd/cdrom/debug/386/debugger/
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
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-2mb-cdrom.json
    debugger: true
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include vt100-demo.html id="deskpro386" %}
