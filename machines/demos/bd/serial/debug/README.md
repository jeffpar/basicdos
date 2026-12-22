---
layout: page
title: BASIC-DOS on an IBM PC XT with Serial Console and VT100 Debugger
permalink: /machines/demos/bd/serial/debug/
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
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-serial-640kb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD Serial Port Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC XT as the [Serial Console](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS HD Serial Port Debugger Demo diskette, which runs a console on the Color Display and one on COM1 (the **Serial Display** pane below the machine), both with their shells on the hard disk, and loads DEBUG.COM as a driver on COM2.

<style>
#ibm5160 .pcjs-serial .pcjs-title { float: none; }
#ibm5160 .pcjs-serial .pcjs-control { float: none; clear: both; width: 100%; }
#ibm5160 .pcjs-serial textarea { display: block; box-sizing: border-box; margin: 0; padding: 4px; border: 1px solid #666; font-family: monospace; color: #eee; background: #111; }
</style>

{% include vt100-demo.html id="ibm5160" %}

<script src="/assets/js/serial-terminal.js" defer></script>

Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).

### Related Demo Options

- [IBM PC XT with Serial Console](../)
- **IBM PC XT with Serial Console and VT100 Debugger**
- [IBM PC XT with Single Console](../../s80/xt/)
- [IBM PC XT with Coprocessor](../../fpu/xt/)
- [IBM PC XT with 40-Column Consoles](../../d40/xt/)
- [IBM PC XT with 80-Column Consoles](../../d80/xt/)
- [IBM PC XT with Multiple Video Pages](../../p80/xt/)
- [IBM PC XT with Networking](../../net/xt/)
- [IBM PC XT with Parallel Printer](../../parallel/)

### **CONFIG.BD** from the BASIC-DOS HD Serial Port Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-SERDEBUG"] }}
```
{% include listings.html %}
