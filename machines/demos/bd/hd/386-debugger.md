---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with 20Mb Hard Disk and Debugger
permalink: /machines/demos/bd/hd/386/debugger/
redirect_from:
  - /demos/bd/hd/386/debugger/
  - /demos/hd/386/debugger/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-1mb.json
    debugger: true
---

{% include machine.html id="deskpro386" %}
{% include modem.html id="deskpro386" nic="ne2000" %}
