---
layout: page
title: BASIC-DOS Session Manager on a COMPAQ DeskPro 386 with VT100 and PCjs Debuggers
permalink: /machines/demos/bd/sm/debug/debugger/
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
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-4mb.json
    debugger: true
    connection: com2->vt100.serialPort
    drives: '[{name:"BASIC-DOS 20Mb Hard Disk",type:2,path:"/disks/current/BASICDOS-20MB.json"},{name:"68Mb Hard Disk",type:4}]'
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Session Manager Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include vt100-demo.html id="deskpro386" %}
