---
layout: page
title: BASIC-DOS on an IBM PC with a Mouse
permalink: /machines/demos/bd/mouse/pc/
redirect_from:
  - /demos/bd/mouse/pc/
  - /demos/mouse/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-ega-256kb-mouse.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Mouse Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, an Enhanced Color Display, and two diskette drives, plus a serial mouse on COM1.  It boots the BASIC-DOS Mouse Demo diskette, whose CONFIG.SYS runs PAINT.BAS.  Click the screen to capture the mouse, and hold the left button down to draw; press **Esc** twice to exit.

{% include machine.html id="ibm5150" %}

{% capture options %}
### Related Demo Options

- **IBM PC with Serial Mouse**
- [IBM PC with Serial Mouse and VT100 Debugger](debug/)
- [IBM PC XT with Serial Mouse](../xt/)
- [IBM PC XT with Serial Mouse and VT100 Debugger](../xt/debug/)
- [IBM PC AT with Serial Mouse](../at/)
- [IBM PC AT with Serial Mouse and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 with Serial Mouse](../386/)
- [COMPAQ DeskPro 386 with Serial Mouse and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="pc" options=options %}
