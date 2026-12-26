---
layout: page
title: BASIC-DOS on an IBM PC AT with 640K, No Video, and Two VT100 Terminals
permalink: /machines/demos/bd/term/at/
redirect_from:
  - /demos/bd/term/at/
  - /demos/term/at/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Terminal (COM1)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com1
  - id: vt100b
    type: vt100
    name: DEC VT100 Terminal (COM2)
    config: /machines/dec/vt100/vt100b.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com2
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-novideo-640kb.json
    debugger: available
    connection: com1->vt100.serialPort,com2->vt100b.serialPort
    autoMount:
      A: "BASIC-DOS HD Multi-Terminal Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, two serial ports, and no video adapter: its only displays are two DEC VT100 terminals, one connected to COM1 and the other to COM2, at 9600 baud.  It boots the BASIC-DOS HD Multi-Terminal Demo diskette and runs a console on each VT100, both starting on drive C:, the hard disk, with the BASIC-DOS source code, tests, and tools.

{% include vt100-demo.html id="ibm5170" headless=true terminal2="vt100b" %}

Wait a few seconds for the BASIC-DOS banner to appear on both VT100s, then click either one and type a command, such as `DIR` or `PRINT "Hello from the VT100"`.  Each VT100 has its own keyboard, so there's no need for **SHIFT-TAB**: click a terminal's screen to type at it.  The PC has no screen of its own, so its diskette drive, hard disk, and Reset controls are below the VT100s.

Any changes you make to the hard disk are lost when you leave the page, unless you first choose **HD1** in the drive list and click **Save** to download the hard disk as an IMG file.

Both VT100s have DEC's Advanced Video Option (AVO), which gives them bold, blinking, and underlined characters, and 24 rows in 132-column mode (try `WIDTH 132`).  The [Hard Disk](../../hd/at/) demo's [VT100 Console](../../hd/at/vt100/noavo/) configuration also has a VT100 without the AVO.

### Related Demo Options

- [IBM PC with VT100 Console](../pc/)
- [IBM PC XT with VT100 Console](../xt/)
- **IBM PC AT with VT100 Console**

{% include_relative _overview.md hw="at" %}
