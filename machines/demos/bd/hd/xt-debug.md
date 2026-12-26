---
layout: page
title: BASIC-DOS on an IBM PC XT with 20Mb Hard Disk and VT100 Debugger
permalink: /machines/demos/bd/hd/xt/debug/
redirect_from:
  - /machines/demos/bd/debug/xt/
  - /demos/bd/debug/xt/
  - /demos/debug/xt/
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
    config: /machines/pcx86/ibm/5160/ibm-5160-ega-640kb.json
    debugger: available
    connection: com2->vt100.serialPort
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, an Enhanced Color Display, two diskette drives, a 20Mb hard disk, an empty 25Mb hard disk, and a serial mouse on COM1.  A DEC VT100 is connected to COM2 at 9600 baud.  The machine has no diskettes loaded; instead, it boots BASIC-DOS from its hard disk (drive C:), whose [startup menus](/docs/bdman/cfg/#startup-menus) offer a console layout, a debugger, and networking: press **Enter** at each one for the default, except at the debugger's menu, where `Install debugger on COM2` loads DEBUG.COM as a device driver that uses the VT100.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include vt100-demo.html id="ibm5160" %}

Once the debugger's startup message appears on the VT100, click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume.  The hard disk has a [symbol file](/docs/bdman/cmd/external/debug/#symbols) for the system, every driver, and every program, so the debugger can display and accept their symbols (eg, `LM` lists the loaded modules, and `U COMMAND!cmdDir` disassembles one of COMMAND's routines).

{% capture options %}
### Related Demo Options

- [IBM PC XT with 20Mb Hard Disk](../)
- **IBM PC XT with 20Mb Hard Disk and VT100 Debugger**
- [IBM PC XT with 20Mb Hard Disk and VT100 Console](../vt100/)
- [IBM PC AT with 20Mb Hard Disk](../../at/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../../386/)
{% endcapture %}
{% include_relative _debug.md hw="xt" options=options %}
