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
    config: /machines/pcx86/ibm/5170/ibm-5170-vga-2mb-cdrom.json
    debugger: available
    autoMount:
      A: "BASIC-DOS HD Real Mode Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 2Mb of memory (640K of conventional memory and 1408K of extended memory), a VGA Color Display, a Sound Blaster, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, an ATAPI CD-ROM drive, and a serial mouse on COM1.  It boots the BASIC-DOS HD Real Mode Demo diskette, which runs BASIC-DOS in real mode with its shell on the hard disk (drive C:), so DOS programs on the discs can run, and the CD-ROM drive is drive E:.  To compare the two modes on the same hardware, the [VT100 Debugger](debug/) configuration runs BASIC-DOS in protected mode.

Pressing **Esc** at the boot message boots from the hard disk, whose [startup menus](/docs/bdman/cfg/#startup-menus) run BASIC-DOS in protected mode by default (press **Enter** at each one).

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- **IBM PC AT with CD-ROM**
- [IBM PC AT with CD-ROM and VT100 Debugger](debug/)
- [IBM PC AT with CD-ROM and Dual Monitors](../dual/at/)
- [COMPAQ DeskPro 386 with CD-ROM](../386/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
