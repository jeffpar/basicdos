---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a Mouse and VT100 Debugger
permalink: /machines/demos/bd/mouse/386/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com2
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-1mb-mouse.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Mouse Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same COMPAQ DeskPro 386 as the [Serial Mouse](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger (the mouse is on COM1).  It boots the BASIC-DOS Mouse Debugger Demo diskette, which is the Mouse Demo diskette with DEBUG.COM loaded as a driver on COM2, so it runs PAINT.BAS too.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="deskpro386" %}

### Related Demo Options

- [IBM PC with Serial Mouse](../../pc/)
- [IBM PC with Serial Mouse and VT100 Debugger](../../pc/debug/)
- [IBM PC XT with Serial Mouse](../../xt/)
- [IBM PC XT with Serial Mouse and VT100 Debugger](../../xt/debug/)
- [IBM PC AT with Serial Mouse](../../at/)
- [IBM PC AT with Serial Mouse and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with Serial Mouse](../)
- **COMPAQ DeskPro 386 with Serial Mouse and VT100 Debugger**

### **CONFIG.SYS** from the BASIC-DOS Mouse Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-MOUSEDEBUG"] }}
```
