---
layout: page
title: BASIC-DOS on an IBM PC XT with a VT100 Terminal
permalink: /machines/demos/bd/hd/xt/vt100/
redirect_from:
  - /machines/demos/bd/vt100/xt/
  - /demos/bd/vt100/xt/
  - /demos/vt100/xt/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5160.com1
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-ega-640kb.json
    debugger: available
    connection: com1->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD VT100 Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, an Enhanced Color Display, two diskette drives, and a 20Mb hard disk.  It boots the BASIC-DOS HD VT100 Demo diskette and runs two independent consoles: an 80x25 console on the Enhanced Color Display, and a console on a DEC VT100 terminal connected to COM1.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include vt100-demo.html id="ibm5160" %}

Press any key on the Enhanced Color Display at the boot message (or wait 2 seconds) to start the diskette.  Then click the VT100 screen and type a command, such as `DIR` or `PRINT "Hello from the VT100"`; click the Enhanced Color Display to use the local console.  Changes to the hard disk are lost when you leave the page.

The VT100 has DEC's Advanced Video Option (AVO), which gives it bold, blinking, and underlined characters, and 24 rows in 132-column mode (try `WIDTH 132`).  A [VT100 without the AVO](noavo/) is also available.

{% capture options %}
### Related Demo Options

- **IBM PC XT with 20Mb Hard Disk and VT100 Console**
- [IBM PC XT with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](debug/)
- [IBM PC XT with 20Mb Hard Disk](../)
- [IBM PC XT with VT100 Debugger](../debug/)
- [IBM PC AT with 20Mb Hard Disk and VT100 Console](../../at/vt100/)
- [IBM PC AT with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](../../at/vt100/debug/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Console](../../386/vt100/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](../../386/vt100/debug/)
{% endcapture %}
{% include_relative _vt100.md hw="xt" options=options %}
