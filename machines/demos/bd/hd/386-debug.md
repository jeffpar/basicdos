---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with Debugger on Serial Port
permalink: /machines/demos/bd/hd/386/debug/
redirect_from:
  - /machines/demos/bd/mmu/vt100/386/
  - /demos/bd/mmu/vt100/386/
  - /demos/mmu/vt100/386/
  - /machines/demos/bd/debug/386/
  - /demos/bd/debug/386/
  - /demos/debug/386/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com2
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-1mb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 1Mb of memory (640K of it conventional memory), a VGA Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS Serial Debugger Demo diskette with a local console and a debugger on a DEC VT100 connected to COM2 at 9600 baud.  Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Like the PC AT, the DeskPro 386 has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include vt100-demo.html id="deskpro386" %}

{% capture options %}
### Related Demo Options

- [IBM PC with VT100 Debugger](../../../mouse/pc/debug/)
- [IBM PC XT with 20Mb Hard Disk](../../xt/)
- [IBM PC XT with VT100 Debugger](../../xt/debug/)
- [IBM PC AT with 20Mb Hard Disk](../../at/)
- [IBM PC AT with VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../)
- **COMPAQ DeskPro 386 with VT100 Debugger**
- [COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Console](../vt100/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk, VT100 Console, and VT100 Debugger](../vt100/debug/)
{% endcapture %}
{% include_relative _debug.md hw="386" options=options %}
