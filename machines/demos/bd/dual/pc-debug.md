---
layout: page
title: BASIC-DOS on an IBM PC with Dual Monitors and VT100 Debugger
permalink: /machines/demos/bd/dual/pc/debug/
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
    config: /machines/pcx86/ibm/ibm-5150-dual-128kb.json
    sizeRAM: 256
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Dual-Monitor Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC as the [Dual Monitors](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Dual-Monitor Debugger Demo diskette, which runs the demo's full-screen consoles on both monitors (PRIMES.BAS on one, and DONKEY.BAS on the other), and loads DEBUG.COM as a driver on COM2.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="ibm5150" %}

All related demo options:

- [IBM PC with Dual Monitors](../)
- **IBM PC with Dual Monitors and VT100 Debugger**
- [IBM PC XT with Dual Monitors](../../xt/)
- [IBM PC XT with Dual Monitors and VT100 Debugger](../../xt/debug/)
- [IBM PC AT with Dual Monitors](../../at/)
- [IBM PC AT with Dual Monitors and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with Dual Monitors](../../386/)
- [COMPAQ DeskPro 386 with Dual Monitors and VT100 Debugger](../../386/debug/)

### **CONFIG.SYS** from the BASIC-DOS Dual-Monitor Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-DUALDEBUG"] }}
```
