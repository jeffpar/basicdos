---
layout: page
title: BASIC-DOS on an IBM PC with Debugger on Serial Port
permalink: /machines/demos/bd/debug/pc/
redirect_from:
  - /demos/bd/debug/pc/
  - /demos/debug/pc/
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
    config: /machines/pcx86/ibm/ibm-5150-ega-256kb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, an Enhanced Color Display, and two diskette drives.  It boots the BASIC-DOS Serial Debugger Demo diskette with a local console and a debugger on a DEC VT100 connected to COM2 at 9600 baud.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume.

{% include vt100-demo.html id="ibm5150" %}

Additional hardware options:

- [Debugger (VT100) on IBM PC XT](../xt/)
- [Debugger (VT100) on IBM PC AT](../at/)
- [Debugger (VT100) on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="pc" %}
