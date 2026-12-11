---
layout: page
title: BASIC-DOS on an IBM PC XT with Multiple Video Pages and VT100 Debugger
permalink: /machines/demos/bd/p80/xt/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5160.com2
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Multi-Page Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC XT as the [Multiple Pages](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Multi-Page Debugger Demo diskette, which runs the demo's three consoles on video pages 0, 1, and 2, and loads DEBUG.COM as a driver on COM2.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="ibm5160" %}

All related demo options:

- [IBM PC with Multiple Video Pages](../../pc/)
- [IBM PC XT with Multiple Video Pages](../)
- **IBM PC XT with Multiple Video Pages and VT100 Debugger**
- [IBM PC AT with Multiple Video Pages](../../at/)
- [IBM PC AT with Multiple Video Pages and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with Multiple Video Pages](../../386/)
- [COMPAQ DeskPro 386 with Multiple Video Pages and VT100 Debugger](../../386/debug/)

### **CONFIG.SYS** from the BASIC-DOS Multi-Page Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-P80DEBUG"] }}
```
