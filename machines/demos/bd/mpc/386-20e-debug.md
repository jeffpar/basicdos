---
layout: page
title: BASIC-DOS on a Multimedia COMPAQ DeskPro 386/20e with VT100 Debugger
permalink: /machines/demos/bd/mpc/386/20e/debug/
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
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-20e-vga-16mb-cdrom.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same [Multimedia COMPAQ DeskPro 386/20e](../) (16Mb of memory, a VGA Color Display, a Sound Blaster, a 20Mb hard disk, an empty 68Mb hard disk, an ATAPI CD-ROM drive, and a PS/2 mouse), plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Serial Debugger Demo diskette, which loads DEBUG.COM as a driver on COM2 and runs BASIC-DOS in protected mode, with the hard disk's folders (on drive C:) in PATH$, and the CD-ROM drive is drive E:.

{% include vt100-demo.html id="deskpro386" %}

Type `WOLF3D` to play Wolfenstein 3D: since it's an MZ EXE file, BASIC-DOS runs it in a V86 machine, on a console of its own (see [MSDOS](/docs/bdman/cmd/external/msdos/)).

Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/386/debug/) demo for more of its commands).

### Related Demo Options

- [Multimedia IBM PC AT](../../../at/)
- [Multimedia COMPAQ DeskPro 386](../../)
- [Multimedia COMPAQ DeskPro 386/20e](../)
- **Multimedia COMPAQ DeskPro 386/20e with VT100 Debugger**

### **CONFIG.BD** from the BASIC-DOS Serial Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-DEBUG"] }}
```
{% include listings.html %}
