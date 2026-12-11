---
layout: page
title: BASIC-DOS on a COMPAQ DeskPro 386 with a CD-ROM Drive and Dual Monitors
permalink: /machines/demos/bd/cdrom/dual/386/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-dual-2mb-cdrom.json
    debugger: available
    autoMount:
      A: "BASIC-DOS CD-ROM Dual-Monitor Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 2Mb of memory (640K of conventional memory and 1Mb of extended memory), two monitors (a Monochrome Display and a Color Display), a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, and an ATAPI CD-ROM drive.  It boots the BASIC-DOS CD-ROM Dual-Monitor Demo diskette, which runs BASIC-DOS in protected mode, where MSDOS runs DOS programs on the discs in V86 machines, with a shell on the hard disk (drive C:) on each monitor, and the CD-ROM drive is drive D:.  The boot sector first displays `Diskette loading...` on the Monochrome Display; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.

{% include machine.html id="deskpro386" %}

The Monochrome Display's console starts with the keyboard focus; use **SHIFT-TAB** to move it from one console to the next.

{% capture options %}
### Related Demo Options

- [IBM PC AT with CD-ROM and Dual Monitors](../at/)
- [IBM PC AT with CD-ROM, Dual Monitors, and VT100 Debugger](../at/debug/)
- **COMPAQ DeskPro 386 with CD-ROM and Dual Monitors**
- [COMPAQ DeskPro 386 with CD-ROM, Dual Monitors, and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with CD-ROM](../../386/)
- [COMPAQ DeskPro 386 with Dual Monitors](../../../dual/386/)
{% endcapture %}
{% include_relative _overview.md hw="386" dual=true options=options %}
