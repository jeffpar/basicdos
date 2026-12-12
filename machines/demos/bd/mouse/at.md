---
layout: page
title: BASIC-DOS on an IBM PC AT with a Mouse
permalink: /machines/demos/bd/mouse/at/
redirect_from:
  - /demos/bd/mouse/at/
  - /demos/mouse/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-ega-640kb-mouse.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Mouse Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, an Enhanced Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk, plus a serial mouse on COM1.  It boots the BASIC-DOS Mouse Demo diskette, whose CONFIG.SYS runs PAINT.BAS.  Click the screen to capture the mouse, and hold the left button down to draw; press **Esc** twice to exit.

{% include machine.html id="ibm5170" %}

{% capture options %}
### Related Demo Options

- [IBM PC with Serial Mouse](../pc/)
- [IBM PC with Serial Mouse and VT100 Debugger](../pc/debug/)
- [IBM PC XT with Serial Mouse](../xt/)
- [IBM PC XT with Serial Mouse and VT100 Debugger](../xt/debug/)
- **IBM PC AT with Serial Mouse**
- [IBM PC AT with Serial Mouse and VT100 Debugger](debug/)
- [COMPAQ DeskPro 386 with Serial Mouse](../386/)
- [COMPAQ DeskPro 386 with Serial Mouse and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
