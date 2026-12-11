---
layout: page
title: BASIC-DOS on an IBM PC AT with a CD-ROM Drive
permalink: /machines/demos/bd/cdrom/at/
redirect_from:
  - /demos/bd/cdrom/at/
  - /demos/cdrom/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-vga-640kb-cdrom.json
    debugger: available
    autoMount:
      A: "BASIC-DOS HD Real Mode Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a VGA Color Display, a Sound Blaster, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an ATAPI CD-ROM drive, and a serial mouse on COM1.  It boots the BASIC-DOS HD Real Mode Demo diskette, which runs BASIC-DOS in real mode with its shell on the hard disk (drive C:), so DOS programs on the discs can run, and the CD-ROM drive is drive D:.  To compare the two modes on the same hardware, the [VT100 Debugger](debug/) configuration runs BASIC-DOS in protected mode.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead, in protected mode.

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- **IBM PC AT with CD-ROM**
- [IBM PC AT with CD-ROM and VT100 Debugger](debug/)
- [IBM PC AT with CD-ROM and Dual Monitors](../dual/at/)
- [COMPAQ DeskPro 386 with CD-ROM](../386/)
- [COMPAQ DeskPro 386 with CD-ROM and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
