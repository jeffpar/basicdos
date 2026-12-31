---
layout: page
title: BASIC-DOS on an IBM PC AT with a CD-ROM Drive and Dual Monitors
permalink: /machines/demos/bd/cdrom/dual/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-dual-2mb-cdrom.json
    debugger: available
    autoMount:
      A: "BASIC-DOS CD-ROM Dual-Monitor Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 2Mb of memory (640K of conventional memory and 1408K of extended memory), two monitors (a Monochrome Display and a Color Display), a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, an ATAPI CD-ROM drive, and a serial mouse on COM1.  It boots the BASIC-DOS CD-ROM Dual-Monitor Demo diskette, which runs BASIC-DOS in real mode, so DOS programs on the discs can run, with a shell on the hard disk (drive C:) on each monitor, and the CD-ROM drive is drive E:.

Pressing **Esc** at the boot message boots from the hard disk, whose [startup menus](/docs/bdman/cfg/#startup-menus) run BASIC-DOS in protected mode by default (press **Enter** at each one).

{% include machine.html id="ibm5170" %}

The Monochrome Display's console starts with the keyboard focus; use **SHIFT-TAB** to move it from one console to the next.

{% capture options %}
### Related Demo Options

- **IBM PC AT with CD-ROM and Dual Monitors**
- [IBM PC AT with CD-ROM, Dual Monitors, and VT100 Debugger](debug/)
- [IBM PC AT with CD-ROM](../../at/)
- [IBM PC AT with Dual Monitors](../../../dual/at/)
- [COMPAQ DeskPro 386 with CD-ROM and Dual Monitors](../386/)
{% endcapture %}
{% include_relative _overview.md hw="at" dual=true options=options %}
