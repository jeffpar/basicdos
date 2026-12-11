---
layout: page
title: BASIC-DOS on an IBM PC with Two 80-Column Consoles and VT100 Debugger
permalink: /machines/demos/bd/d80/pc/debug/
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
    config: /machines/pcx86/ibm/ibm-5150-cga-128kb.json
    sizeRAM: 256
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS 80-Column Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC as the [80-Col Split Screen](../) demo, but with 256K of memory instead of 128K (with DEBUG.COM loaded, 128K leaves too little for the demo's consoles), plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS 80-Column Debugger Demo diskette, which runs the demo's two 80-column consoles, one above the other (use **SHIFT-TAB** to toggle focus), and loads DEBUG.COM as a driver on COM2.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="ibm5150" %}

All related demo options:

- [IBM PC with 80-Column Consoles](../)
- **IBM PC with 80-Column Consoles and VT100 Debugger**
- [IBM PC XT with 80-Column Consoles](../../xt/)
- [IBM PC XT with 80-Column Consoles and VT100 Debugger](../../xt/debug/)
- [IBM PC AT with 80-Column Consoles](../../at/)
- [IBM PC AT with 80-Column Consoles and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with 80-Column Consoles](../../386/)
- [COMPAQ DeskPro 386 with 80-Column Consoles and VT100 Debugger](../../386/debug/)

### **CONFIG.SYS** from the BASIC-DOS 80-Column Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-D80DEBUG"] }}
```
