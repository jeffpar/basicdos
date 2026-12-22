---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with Single Console and VT100 Debugger
permalink: /machines/demos/bd/s80/386/debug/
redirect_from:
  - /machines/demos/bd/mouse/386/debug/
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
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-cga-1mb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

The machine below is the same COMPAQ DeskPro 386 as the [Single Console](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Serial Debugger Demo diskette, which runs one console and loads DEBUG.COM as a driver on COM2.

{% include vt100-demo.html id="deskpro386" %}

Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

### Related Demo Options

- [IBM PC with Single Console](../../pc/)
- [IBM PC XT with Single Console](../../xt/)
- [IBM PC AT with Single Console](../../at/)
- [COMPAQ DeskPro 386 with Single Console](../)
- **COMPAQ DeskPro 386 with Single Console and VT100 Debugger**

### **CONFIG.BD** from the BASIC-DOS Serial Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-DEBUG"] }}
```
{% include listings.html %}
