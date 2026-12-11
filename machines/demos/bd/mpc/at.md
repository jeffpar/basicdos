---
layout: page
title: BASIC-DOS on a Multimedia IBM PC AT
permalink: /machines/demos/bd/mpc/at/
redirect_from:
  - /machines/demos/bd/wolf3d/at/
  - /demos/bd/wolf3d/at/
  - /demos/wolf3d/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-vga-16mb-cdrom.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Wolf3D Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) equipped as a multimedia PC, with a 6Mhz 80286, 16Mb of memory (640K of conventional memory and 15,296K of extended memory), a VGA Color Display, a Sound Blaster, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an ATAPI CD-ROM drive (drive D:), and a serial mouse on COM1.  It boots the BASIC-DOS Wolf3D Demo diskette, which runs BASIC-DOS in real mode with its shell on the hard disk (drive C:), and then runs WOLF3D.BAT, which runs the shareware version (1.4) of [Wolfenstein 3D](https://www.pcjs.org/software/pcx86/game/id/wolf3d/) from the hard disk's DEMOS\WOLF3D directory.

{% include machine.html id="ibm5170" %}

Click the screen to give the game the keyboard.  Press any key to get past the opening screens, use the arrow keys to move, **Ctrl** to fire, **Space** to open doors, and **Esc** for the menu; quitting the game returns to the BASIC-DOS prompt.  Any changes you make to the hard disk are lost when you leave the page.

{% capture options %}
### Related Demo Options

- **Multimedia IBM PC AT**
- [Multimedia IBM PC AT with VT100 Debugger](debug/)
- [Multimedia COMPAQ DeskPro 386](../386/)
- [Multimedia COMPAQ DeskPro 386 with VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
