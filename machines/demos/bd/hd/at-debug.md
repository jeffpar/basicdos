---
layout: page
title: BASIC-DOS on an IBM PC AT with Debugger on Serial Port
permalink: /machines/demos/bd/hd/at/debug/
redirect_from:
  - /machines/demos/bd/mmu/vt100/
  - /demos/bd/mmu/vt100/
  - /demos/mmu/vt100/
  - /machines/demos/bd/debug/at/
  - /demos/bd/debug/at/
  - /demos/debug/at/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com2
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-ega-640kb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, an Enhanced Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS Serial Debugger Demo diskette with a local console and a debugger on a DEC VT100 connected to COM2 at 9600 baud.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include vt100-demo.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- [IBM PC with VT100 Debugger](../../../mouse/pc/debug/)
- [IBM PC XT with 20Mb Hard Disk](../../xt/)
- [IBM PC XT with VT100 Debugger](../../xt/debug/)
- [IBM PC AT with 20Mb Hard Disk](../)
- **IBM PC AT with VT100 Debugger**
- [IBM PC AT with 20Mb Hard Disk and VT100 Console](../vt100/)
- [IBM PC AT with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](../vt100/debug/)
- [IBM PC AT with Empty Hard Disk](../47mb/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../../386/)
- [COMPAQ DeskPro 386 with VT100 Debugger](../../386/debug/)
{% endcapture %}
{% include_relative _debug.md hw="at" options=options %}
