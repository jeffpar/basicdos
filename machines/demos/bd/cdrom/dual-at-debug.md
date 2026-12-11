---
layout: page
title: BASIC-DOS on an IBM PC AT with CD-ROM, Dual Monitors, and VT100 Debugger
permalink: /machines/demos/bd/cdrom/dual/at/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com2
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-dual-640kb-cdrom.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS CD-ROM Dual-Monitor Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC AT as the [CD-ROM with Dual Monitors](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS CD-ROM Dual-Monitor Debugger Demo diskette, which runs the demo's configuration (a shell on the hard disk, drive C:, on each monitor, in real mode, as on the demo) and loads DEBUG.COM as a driver on COM2, and the CD-ROM drive is drive D:.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="ibm5170" %}

All related demo options:

- **IBM PC AT with CD-ROM, Dual Monitors, and VT100 Debugger**
- [IBM PC AT with CD-ROM and Dual Monitors](../)
- [COMPAQ DeskPro 386 with CD-ROM and Dual Monitors](../../386/)
- [COMPAQ DeskPro 386 with CD-ROM, Dual Monitors, and VT100 Debugger](../../386/debug/)

### **CONFIG.SYS** from the BASIC-DOS CD-ROM Dual-Monitor Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-CDDUALDEBUG"] }}
```
