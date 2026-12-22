---
layout: page
title: BASIC-DOS on an IBM PC XT with Two 40-Column Consoles and VT100 Debugger
permalink: /machines/demos/bd/d40/xt/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5160.com2
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-640kb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS 40-Column Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC XT as the [40-Col Split Screen](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS 40-Column Debugger Demo diskette, which runs the demo's two 40-column consoles side by side, and loads DEBUG.COM as a driver on COM2.

{% include vt100-demo.html id="ibm5160" %}

Use **SHIFT-TAB** to toggle focus.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

### Related Demo Options

- [IBM PC with 40-Column Consoles](../../pc/)
- [IBM PC XT with 40-Column Consoles](../)
- **IBM PC XT with 40-Column Consoles and VT100 Debugger**
- [IBM PC XT with Parallel Printer](../../../parallel/)
- [IBM PC XT with Serial Console](../../../serial/)
- [IBM PC AT with 40-Column Consoles](../../at/)
- [COMPAQ DeskPro 386 with 40-Column Consoles](../../386/)

### **CONFIG.BD** from the BASIC-DOS 40-Column Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-D40DEBUG"] }}
```
{% include listings.html %}
