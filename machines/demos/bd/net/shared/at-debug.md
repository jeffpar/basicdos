---
layout: page
title: BASIC-DOS Shared Network Drive on Two IBM PC ATs with VT100 Debugger
permalink: /machines/demos/bd/net/shared/at/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (left machine)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com3
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-2mb.json
    connection: com3->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Networking Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
    autoType: 'NET USE D: \\\\BASICDOS.COM\\WORK\r'
  - id: ibm5170b
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-2mb.json
    autoMount:
      A: "BASIC-DOS Networking Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
    autoType: 'NET USE D: \\\\BASICDOS.COM\\WORK\r'
---

The machines below are the same two IBM PC ATs as the [Shared Network Drive](../) demo, plus a DEC VT100 on the left machine's COM3 for BASIC-DOS's own debugger (the modem is on COM2).  The left machine boots the BASIC-DOS Networking Debugger Demo diskette, which is the Networking Demo diskette with DEBUG.COM loaded as a driver on COM3, and the right machine boots the Networking Demo diskette.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the left machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

{% include pc-pair.html id="ibm5170" id2="ibm5170b" %}
{% include modem.html id="ibm5170" nic="ne2000" %}
{% include modem.html id="ibm5170b" nic="ne2000" %}

{% include vt100-demo.html %}

### Related Demo Options

- [IBM PC AT with Shared Network Drive](../)
- **IBM PC AT with Shared Network Drive and VT100 Debugger**
- [COMPAQ DeskPro 386 with Shared Network Drive](../../386/)
- [COMPAQ DeskPro 386 with Shared Network Drive and VT100 Debugger](../../386/debug/)
- [COMPAQ DeskPro 386 with NE2000 Shared Network Drive](../../386/ne2000/)

### **CONFIG.SYS** from the BASIC-DOS Networking Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-NETDEBUG"] }}
```
