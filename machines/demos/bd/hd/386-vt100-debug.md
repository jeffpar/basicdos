---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with 20Mb Hard Disk, VT100 Console, and VT100 Debugger
permalink: /machines/demos/bd/hd/386/vt100/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Terminal (COM1)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com1
  - id: vt100b
    type: vt100
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100b.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com2
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-1mb.json
    debugger: available
    connection: com1->vt100.serialPort,com2->vt100b.serialPort
    autoMount:
      A: "BASIC-DOS HD VT100 Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same COMPAQ DeskPro 386 as the [VT100 Console](../) demo, plus a second DEC VT100, on COM2, for BASIC-DOS's own debugger.  It boots the BASIC-DOS HD VT100 Debugger Demo diskette, which runs a console on the local display and one on the VT100 connected to COM1, both with their shells on the hard disk, and loads DEBUG.COM as a driver on COM2.  Wait for the debugger's startup message on the debugger VT100 (on the right), then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="deskpro386" terminal2="vt100b" %}

All related demo options:

- [IBM PC XT with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](../../../xt/vt100/debug/)
- [IBM PC XT with 20Mb Hard Disk and VT100 Console](../../../xt/vt100/)
- [IBM PC AT with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](../../../at/vt100/debug/)
- [IBM PC AT with 20Mb Hard Disk and VT100 Console](../../../at/vt100/)
- **COMPAQ DeskPro 386 with 20Mb Hard Disk, VT100 Console, and VT100 Debugger**
- [COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Console](../)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../../)
- [COMPAQ DeskPro 386 with VT100 Debugger](../../debug/)

### **CONFIG.SYS** from the BASIC-DOS HD VT100 Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-VTDEBUG"] }}
```
