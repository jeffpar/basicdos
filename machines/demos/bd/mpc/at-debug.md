---
layout: page
title: BASIC-DOS on a Multimedia IBM PC AT with VT100 Debugger
permalink: /machines/demos/bd/mpc/at/debug/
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
    config: /machines/pcx86/ibm/ibm-5170-vga-16mb-cdrom.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same [Multimedia IBM PC AT](../) (16Mb of memory, a VGA Color Display, a Sound Blaster, a 20Mb hard disk, an ATAPI CD-ROM drive, and a serial mouse on COM1), plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Serial Debugger Demo diskette, which loads DEBUG.COM as a driver on COM2 and runs BASIC-DOS in protected mode, with the hard disk's folders (on drive C:) in PATH$, and the CD-ROM drive is drive D:.  Wolfenstein 3D, like any MZ EXE file, runs only in real mode on an 80286, and even in real mode (press **R** at the boot message), it reports that there isn't enough memory, since it needs about 528K of free conventional memory, and the debugger and this diskette's configuration use some of that; play it on the [Multimedia IBM PC AT](../) page, or on the [Multimedia COMPAQ DeskPro 386 with VT100 Debugger](../../386/debug/), which runs it in a V86 machine.

{% include vt100-demo.html id="ibm5170" %}

Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](../../../hd/at/debug/) demo for more of its commands).

All related demo options:

- [Multimedia IBM PC AT](../)
- **Multimedia IBM PC AT with VT100 Debugger**
- [Multimedia COMPAQ DeskPro 386](../../386/)
- [Multimedia COMPAQ DeskPro 386 with VT100 Debugger](../../386/debug/)

### **CONFIG.SYS** from the BASIC-DOS Serial Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-DEBUG"] }}
```
