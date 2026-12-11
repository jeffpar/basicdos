---
layout: page
title: BASIC-DOS on an IBM PC with Debugger on Serial Port
permalink: /machines/demos/bd/mouse/pc/debug/
redirect_from:
  - /machines/demos/bd/debug/pc/
  - /demos/bd/debug/pc/
  - /demos/debug/pc/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5150.com2
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-ega-256kb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, an Enhanced Color Display, and two diskette drives, like the [Serial Mouse](../) demo's machine, but with a DEC VT100 on COM2 instead of the mouse.  It boots the BASIC-DOS Serial Debugger Demo diskette with a local console and a debugger on the VT100, at 9600 baud.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume.

{% include vt100-demo.html id="ibm5150" %}

See the [VT100 Debugger](../../../hd/xt/debug/) demo on the IBM PC XT for the debugger's commands.

All related demo options:

- [IBM PC with Serial Mouse](../)
- **IBM PC with VT100 Debugger**
- [IBM PC XT with VT100 Debugger](../../../hd/xt/debug/)
- [IBM PC AT with VT100 Debugger](../../../hd/at/debug/)
- [COMPAQ DeskPro 386 with VT100 Debugger](../../../hd/386/debug/)

### **CONFIG.SYS** from the BASIC-DOS Serial Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-DEBUG"] }}
```
