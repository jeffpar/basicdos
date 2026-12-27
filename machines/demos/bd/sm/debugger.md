---
layout: page
title: BASIC-DOS Session Manager on a COMPAQ DeskPro 386 with Debugger
permalink: /machines/demos/bd/sm/debugger/
redirect_from: /demos/bd/sm/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-4mb.json
    debugger: true
    drives: '[{name:"BASIC-DOS 20Mb Hard Disk",type:2,path:"/disks/current/BASICDOS-20MB.json"},{name:"68Mb Hard Disk",type:4}]'
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Session Manager Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

{% include machine.html id="deskpro386" %}
