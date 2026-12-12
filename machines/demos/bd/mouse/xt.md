---
layout: page
title: BASIC-DOS on an IBM PC XT with a Mouse
permalink: /machines/demos/bd/mouse/xt/
redirect_from:
  - /demos/bd/mouse/xt/
  - /demos/mouse/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-ega-640kb-mouse.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Mouse Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, an Enhanced Color Display, two diskette drives, and a 20Mb hard disk, plus a serial mouse on COM1.  It boots the BASIC-DOS Mouse Demo diskette, whose CONFIG.SYS runs PAINT.BAS.  Click the screen to capture the mouse, and hold the left button down to draw; press **Esc** twice to exit.   The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

{% capture options %}
### Related Demo Options

- [IBM PC with Serial Mouse](../pc/)
- [IBM PC with Serial Mouse and VT100 Debugger](../pc/debug/)
- **IBM PC XT with Serial Mouse**
- [IBM PC XT with Serial Mouse and VT100 Debugger](debug/)
- [IBM PC AT with Serial Mouse](../at/)
- [IBM PC AT with Serial Mouse and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with Serial Mouse](../386/)
- [COMPAQ DeskPro 386 with Serial Mouse and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="xt" options=options %}
