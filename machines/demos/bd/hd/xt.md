---
layout: page
title: BASIC-DOS on an IBM PC XT with 20Mb Hard Disk
permalink: /machines/demos/bd/hd/xt/
redirect_from:
  - /demos/bd/hd/xt/
  - /demos/hd/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-ega-640kb.json
    debugger: available
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, an Enhanced Color Display, two diskette drives, a 20Mb hard disk, an empty 25Mb hard disk, and a serial mouse on COM1.  It has no diskettes loaded; instead, it boots BASIC-DOS from its hard disk (drive C:), whose [startup menus](/docs/bdman/cfg/#startup-menus) offer a console layout, a debugger, and networking: press **Enter** at each one for the default, which is one full-screen 80x25 console without networking drivers.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}
{% include modem.html id="ibm5160" %}

Any changes you make to the hard disk are lost when you leave the page, unless you first choose **HD1** in the drive list and click **Save** to download the hard disk as an IMG file.

{% capture options %}
### Related Demo Options

- **IBM PC XT with 20Mb Hard Disk**
- [IBM PC XT with 20Mb Hard Disk and VT100 Debugger](debug/)
- [IBM PC XT with 20Mb Hard Disk and VT100 Console](vt100/)
- [IBM PC AT with 20Mb Hard Disk](../at/)
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../386/)
{% endcapture %}
{% include_relative _overview.md hw="xt" options=options %}
