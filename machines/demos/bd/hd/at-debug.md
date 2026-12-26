---
layout: page
title: BASIC-DOS on an IBM PC AT with 20Mb Hard Disk and VT100 Debugger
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
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com2
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-2mb.json
    debugger: available
    connection: com2->vt100.serialPort
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 2Mb of memory (640K of conventional memory and 1408K of extended memory), an Enhanced Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, a serial mouse on COM1, and an NE2000 network adapter.  A DEC VT100 is connected to COM2 at 9600 baud.  The machine has no diskettes loaded; instead, it boots BASIC-DOS from its hard disk (drive C:), whose [startup menus](/docs/bdman/cfg/#startup-menus) offer real or protected mode, a console layout, a debugger, and networking: press **Enter** at each one for the default, except at the debugger's menu, where `Install debugger on COM2` loads DEBUG.COM as a device driver that uses the VT100.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include vt100-demo.html id="ibm5170" %}

Once the debugger's startup message appears on the VT100, click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume.  The hard disk has a [symbol file](/docs/bdman/cmd/external/debug/#symbols) for the system, every driver, and every program, so the debugger can display and accept their symbols (eg, `LM` lists the loaded modules, and `U COMMAND!cmdDir` disassembles one of COMMAND's routines).

{% capture options %}
### Related Demo Options

- [IBM PC XT with 20Mb Hard Disk](../../xt/)
- [IBM PC AT with 20Mb Hard Disk](../)
- **IBM PC AT with 20Mb Hard Disk and VT100 Debugger**
- [IBM PC AT with 20Mb Hard Disk and VT100 Console](../vt100/)
- [IBM PC AT with Empty Hard Disk](../47mb/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../../386/)
{% endcapture %}
{% include_relative _debug.md hw="at" options=options %}
