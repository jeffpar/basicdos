---
layout: page
title: BASIC-DOS Networking on an IBM PC with VT100 Debugger
permalink: /machines/demos/bd/net/pc/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5150.com3
  - id: ibm5150
    type: pcx86
    name: IBM PC, 640Kb RAM, Dual Floppy Drives, CGA
    sizeRAM: 640
    config: /machines/pcx86/ibm/ibm-5150-cga-256kb.json
    debugger: available
    connection: com3->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Networking Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC as the [Networking](../) demo, plus a DEC VT100 on COM3 for BASIC-DOS's own debugger (the modem is on COM2).  It boots the BASIC-DOS Networking Debugger Demo diskette, which is the Networking Demo diskette with DEBUG.COM loaded as a driver on COM3.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="ibm5150" %}
{% include modem.html id="ibm5150" %}

### Related Demo Options

- [IBM PC with Networking](../)
- **IBM PC with Networking and VT100 Debugger**
- [IBM PC XT with Networking](../../xt/)
- [IBM PC XT with Networking and VT100 Debugger](../../xt/debug/)
- [IBM PC AT with Networking](../../at/)
- [IBM PC AT with Networking and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with Networking](../../386/)
- [COMPAQ DeskPro 386 with Networking and VT100 Debugger](../../386/debug/)
- [COMPAQ DeskPro 386 with NE2000 Networking](../../386/ne2000/)

### **CONFIG.SYS** from the BASIC-DOS Networking Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-NETDEBUG"] }}
```
