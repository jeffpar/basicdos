---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a CD-ROM Drive and Debugger on VT100
permalink: /machines/demos/bd/cdrom/386/debug/
redirect_from:
  - /machines/demos/bd/cdrom/debug/386/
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
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-2mb-cdrom.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 2Mb of memory (640K of conventional memory and 1Mb of extended memory), a VGA Color Display, a Sound Blaster, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an ATAPI CD-ROM drive, a serial mouse on COM1, and a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Serial Debugger Demo diskette, which loads DEBUG.COM as a driver on COM2 and runs BASIC-DOS in protected mode, with the hard disk's folders (on drive C:) in PATH$, and the CD-ROM drive is drive D:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead, without the debugger.

{% include vt100-demo.html id="deskpro386" %}

{% capture options %}
### Related Demo Options

- [IBM PC AT with CD-ROM](../../at/)
- [IBM PC AT with CD-ROM and VT100 Debugger](../../at/debug/)
- [COMPAQ DeskPro 386 with CD-ROM](../)
- **COMPAQ DeskPro 386 with CD-ROM and VT100 Debugger**
- [COMPAQ DeskPro 386 with CD-ROM and Dual Monitors](../../dual/386/)
{% endcapture %}
{% include_relative _overview.md hw="386" debug=true options=options %}
