---
layout: page
title: BASIC-DOS on an IBM PC AT with 20Mb Hard Disk
permalink: /machines/demos/bd/hd/at/
redirect_from:
  - /machines/demos/bd/mmu/
  - /demos/bd/mmu/
  - /demos/mmu/
  - /demos/bd/hd/at/
  - /demos/hd/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-2mb.json
    debugger: available
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 2Mb of memory (640K of conventional memory and 1408K of extended memory), an Enhanced Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, an empty 62Mb hard disk, a serial mouse on COM1, and an NE2000 network adapter.  It has no diskettes loaded; instead, it boots BASIC-DOS from its hard disk (drive C:), whose [startup menus](/docs/bdman/cfg/#startup-menus) offer real or protected mode, a console layout, a debugger, and networking: press **Enter** at each one for the default, which is one full-screen 80x25 console in protected mode, without networking drivers.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}
{% include modem.html id="ibm5170" nic="ne2000" %}

Any changes you make to the hard disk are lost when you leave the page, unless you first choose **HD1** in the drive list and click **Save** to download the hard disk as an IMG file.

{% capture options %}
### Related Demo Options

- [IBM PC XT with 20Mb Hard Disk](../xt/)
- **IBM PC AT with 20Mb Hard Disk**
- [IBM PC AT with 20Mb Hard Disk and VT100 Debugger](debug/)
- [IBM PC AT with 20Mb Hard Disk and VT100 Console](vt100/)
- [IBM PC AT with Empty Hard Disk](47mb/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../386/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
