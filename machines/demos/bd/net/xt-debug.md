---
layout: page
title: BASIC-DOS Networking on an IBM PC XT with VT100 Debugger
permalink: /machines/demos/bd/net/xt/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5160.com3
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb.json
    debugger: available
    connection: com3->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Networking Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC XT as the [Networking](../) demo, plus a DEC VT100 on COM3 for BASIC-DOS's own debugger (the modem is on COM2).  It boots the BASIC-DOS Networking Debugger Demo diskette, which is the Networking Demo diskette with DEBUG.COM loaded as a driver on COM3.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="ibm5160" %}
{% include modem.html id="ibm5160" %}

### Related Demo Options

- [IBM PC with Networking](../../pc/)
- [IBM PC with Networking and VT100 Debugger](../../pc/debug/)
- [IBM PC XT with Networking](../)
- **IBM PC XT with Networking and VT100 Debugger**
- [IBM PC AT with Networking](../../at/)
- [IBM PC AT with Networking and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with Networking](../../386/)
- [COMPAQ DeskPro 386 with Networking and VT100 Debugger](../../386/debug/)
- [COMPAQ DeskPro 386 with NE2000 Networking](../../386/ne2000/)

### **CONFIG.SYS** from the BASIC-DOS Networking Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-NETDEBUG"] }}
```
