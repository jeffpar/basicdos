---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with CD-ROM, Dual Monitors, and VT100 Debugger
permalink: /machines/demos/bd/cdrom/dual/386/debug/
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
    config: /machines/pcx86/compaq/compaq-deskpro386-dual-2mb-cdrom.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS CD-ROM Dual-Monitor Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same COMPAQ DeskPro 386 as the [CD-ROM with Dual Monitors](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS CD-ROM Dual-Monitor Debugger Demo diskette, which runs the demo's configuration (a shell on the hard disk, drive C:, on each monitor, in protected mode) and loads DEBUG.COM as a driver on COM2, and the CD-ROM drive is drive D:.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="deskpro386" %}

All related demo options:

- [IBM PC AT with CD-ROM and Dual Monitors](../../at/)
- [IBM PC AT with CD-ROM, Dual Monitors, and VT100 Debugger](../../at/debug/)
- **COMPAQ DeskPro 386 with CD-ROM, Dual Monitors, and VT100 Debugger**
- [COMPAQ DeskPro 386 with CD-ROM and Dual Monitors](../)

### **CONFIG.SYS** from the BASIC-DOS CD-ROM Dual-Monitor Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-CDDUALDEBUG"] }}
```
