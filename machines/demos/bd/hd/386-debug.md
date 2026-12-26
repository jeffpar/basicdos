---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Debugger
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
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com2
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-1mb.json
    debugger: available
    connection: com2->vt100.serialPort
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 1Mb of memory (640K of it conventional memory), a VGA Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 68Mb hard disk, and a serial mouse on COM1.  A DEC VT100 is connected to COM2 at 9600 baud.  The machine has no diskettes loaded; instead, it boots BASIC-DOS from its hard disk (drive C:), whose [startup menus](/docs/bdman/cfg/#startup-menus) offer real or protected mode, a console layout, a debugger, and networking: press **Enter** at each one for the default, except at the debugger's menu, where `Install debugger on COM2` loads DEBUG.COM as a device driver that uses the VT100.  Like the PC AT, the DeskPro 386 has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include vt100-demo.html id="deskpro386" %}

Once the debugger's startup message appears on the VT100, click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume.  The hard disk has a [symbol file](/docs/bdman/cmd/external/debug/#symbols) for the system, every driver, and every program, so the debugger can display and accept their symbols (eg, `LM` lists the loaded modules, and `U COMMAND!cmdDir` disassembles one of COMMAND's routines).

{% capture options %}
### Related Demo Options

- [IBM PC XT with 20Mb Hard Disk](../../xt/)
- [IBM PC AT with 20Mb Hard Disk](../../at/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../)
- **COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Debugger**
- [COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Console](../vt100/)
{% endcapture %}
{% include_relative _debug.md hw="386" options=options %}
