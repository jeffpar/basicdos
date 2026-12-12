---
layout: page
title: BASIC-DOS on an IBM PC with a Mouse and VT100 Debugger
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
    config: /machines/pcx86/ibm/ibm-5150-ega-256kb-mouse.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Mouse Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC as the [Serial Mouse](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger (the mouse is on COM1).  It boots the BASIC-DOS Mouse Debugger Demo diskette, which is the Mouse Demo diskette with DEBUG.COM loaded as a driver on COM2, so it runs PAINT.BAS too.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="ibm5150" %}

### Related Demo Options

- [IBM PC with Serial Mouse](../)
- **IBM PC with Serial Mouse and VT100 Debugger**
- [IBM PC XT with Serial Mouse](../../xt/)
- [IBM PC XT with Serial Mouse and VT100 Debugger](../../xt/debug/)
- [IBM PC AT with Serial Mouse](../../at/)
- [IBM PC AT with Serial Mouse and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with Serial Mouse](../../386/)
- [COMPAQ DeskPro 386 with Serial Mouse and VT100 Debugger](../../386/debug/)

### **CONFIG.SYS** from the BASIC-DOS Mouse Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-MOUSEDEBUG"] }}
```
