---
layout: page
title: BASIC-DOS on an IBM PC AT with a VT100 Terminal
permalink: /machines/demos/bd/hd/at/vt100/
redirect_from:
  - /machines/demos/bd/vt100/at/
  - /demos/bd/vt100/at/
  - /demos/vt100/at/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com1
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-ega-640kb.json
    debugger: available
    connection: com1->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD VT100 Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, an Enhanced Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS HD VT100 Demo diskette and runs two independent consoles: an 80x25 console on the Enhanced Color Display, and a console on a DEC VT100 terminal connected to COM1.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include vt100-demo.html id="ibm5170" %}

Press any key on the Enhanced Color Display at the boot message (or wait 2 seconds) to start the diskette.  Then click the VT100 screen and type a command, such as `DIR` or `PRINT "Hello from the VT100"`; click the Enhanced Color Display to use the local console.  Changes to the hard disk are lost when you leave the page.

The VT100 has DEC's Advanced Video Option (AVO), which gives it bold, blinking, and underlined characters, and 24 rows in 132-column mode (try `WIDTH 132`).  A [VT100 without the AVO](noavo/) is also available.

{% capture options %}
### Related Demo Options

- [IBM PC XT with 20Mb Hard Disk and VT100 Console](../../xt/vt100/)
- [IBM PC XT with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](../../xt/vt100/debug/)
- **IBM PC AT with 20Mb Hard Disk and VT100 Console**
- [IBM PC AT with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](debug/)
- [IBM PC AT with 20Mb Hard Disk](../)
- [IBM PC AT with VT100 Debugger](../debug/)
- [IBM PC AT with Empty Hard Disk](../47mb/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Console](../../386/vt100/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](../../386/vt100/debug/)
{% endcapture %}
{% include_relative _vt100.md hw="at" options=options %}
