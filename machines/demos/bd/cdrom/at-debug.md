---
layout: page
title: BASIC-DOS on an IBM PC AT with a CD-ROM Drive and Debugger on VT100
permalink: /machines/demos/bd/cdrom/at/debug/
redirect_from:
  - /machines/demos/bd/cdrom/debug/at/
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
    config: /machines/pcx86/ibm/ibm-5170-vga-640kb-cdrom.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a VGA Color Display, a Sound Blaster, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an ATAPI CD-ROM drive, a serial mouse on COM1, and a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Serial Debugger Demo diskette, which loads DEBUG.COM as a driver on COM2 and runs BASIC-DOS in protected mode, with the hard disk's folders (on drive C:) in PATH$, and the CD-ROM drive is drive D:.  To compare the two modes on the same hardware, the [CD-ROM](../) demo runs BASIC-DOS in real mode.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, press **R** to boot it in real mode instead, or press **Esc** to boot from the hard disk instead, without the debugger.

{% include vt100-demo.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- [IBM PC AT with CD-ROM](../)
- **IBM PC AT with CD-ROM and VT100 Debugger**
- [IBM PC AT with CD-ROM and Dual Monitors](../../dual/at/)
- [COMPAQ DeskPro 386 with CD-ROM](../../386/)
- [COMPAQ DeskPro 386 with CD-ROM and VT100 Debugger](../../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="at" debug=true options=options %}
