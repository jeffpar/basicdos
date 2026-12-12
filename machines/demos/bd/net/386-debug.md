---
layout: page
title: BASIC-DOS Networking on a COMPAQ DeskPro 386 with VT100 Debugger
permalink: /machines/demos/bd/net/386/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com3
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-2mb-e100.json
    debugger: available
    connection: com3->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Networking Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same COMPAQ DeskPro 386 as the [Networking](../) demo, plus a DEC VT100 on COM3 for BASIC-DOS's own debugger (the modem is on COM2).  It boots the BASIC-DOS Networking Debugger Demo diskette, which is the Networking Demo diskette with DEBUG.COM loaded as a driver on COM3.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include vt100-demo.html id="deskpro386" %}
{% include modem.html id="deskpro386" nic="e100" %}

### Related Demo Options

- [IBM PC with Networking](../../pc/)
- [IBM PC with Networking and VT100 Debugger](../../pc/debug/)
- [IBM PC XT with Networking](../../xt/)
- [IBM PC XT with Networking and VT100 Debugger](../../xt/debug/)
- [IBM PC AT with Networking](../../at/)
- [IBM PC AT with Networking and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with Networking](../)
- **COMPAQ DeskPro 386 with Networking and VT100 Debugger**
- [COMPAQ DeskPro 386 with NE2000 Networking](../ne2000/)

### **CONFIG.SYS** from the BASIC-DOS Networking Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-NETDEBUG"] }}
```
