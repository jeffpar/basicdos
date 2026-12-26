---
layout: page
title: BASIC-DOS on an IBM PC XT with 640K and a Monochrome Display
permalink: /machines/demos/bd/m64/xt/
redirect_from:
  - /demos/bd/m64/xt/
  - /demos/m64/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-mda-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS HD Real Mode Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, a Monochrome Display, two diskette drives, a 20Mb hard disk, an empty 25Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS HD Real Mode Demo diskette and runs a single 80-column console, which starts on drive C:, the hard disk, with the BASIC-DOS source code, tests, and tools.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

Unlike the 64K version of this demo, there's room for all of COMMAND.COM and the FPU driver, so floating-point, the sound and file statements, and LOAD's support for tokenized BAS files (like the originals on the PC DOS 1.00 diskette) are all available; the graphics statements are too, but without a graphics adapter, they report `Illegal function call`.  To build BASIC-DOS, type `CD \SRC` and then `MK` to rebuild whatever has changed, or `MK FINAL CLEAN` to rebuild everything.

Any changes you make to the hard disk are lost when you leave the page, unless you first choose **HD1** in the drive list and click **Save** to download the hard disk as an IMG file.

### Related Demo Options

- [IBM PC with Monochrome Display](../pc/)
- **IBM PC XT with Monochrome Display**
- [IBM PC XT with Monochrome Display and VT100 Debugger](debug/)

{% include_relative _overview.md hw="xt" %}
