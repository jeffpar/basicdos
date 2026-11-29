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
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a VGA Color Display, a Sound Blaster, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, and an ATAPI CD-ROM drive.  It boots BASIC-DOS from its hard disk (drive C:), and the CD-ROM drive is drive D:.

{% include machine.html id="ibm5170" %}
{% include claude.html id="ibm5170" %}

Additional hardware options:

- [CD-ROM Drive on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="at" %}
