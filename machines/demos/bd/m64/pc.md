---
layout: page
title: BASIC-DOS on an IBM PC with 64K and a Monochrome Display
permalink: /machines/demos/bd/m64/pc/
redirect_from:
  - /demos/bd/m64/pc/
  - /demos/m64/pc/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-mda-64kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Monochrome Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 64K of memory, a Monochrome Display (appropriate for a configuration without graphics), and two diskette drives.  It boots the BASIC-DOS Monochrome Demo diskette and runs a single 80-column console.  Use the **MEM** command to display current memory usage.

With only 64K of memory, there isn't room for all of COMMAND.COM, so BASIC-DOS loads only its *core*: the graphics statements (CIRCLE, DRAW, GET, LINE, PAINT, PRESET, PSET, and PUT), the sound statements (PLAY and SOUND), the file statements (eg, OPEN and CLOSE), less common statements and functions (eg, INKEY$, ON, PEEK, READ, RND, SCREEN, and TAB), LIST VARS, and LOAD's support for tokenized BAS files (like the originals on the PC DOS 1.00 diskette) are left out, and using one of them reports `Not enough memory`.

The FPU driver also unloads itself on a machine with 64K or less, so there is no floating-point: numbers are 32-bit integers, and numeric functions like SQR are unavailable.  VKD supports only one console there, with one more session for a pipe (eg, `DIR | MORE`), and DOS leaves out its FCB functions as well, so programs written for PC DOS 1.x, which use them for all their file access, won't run.

{% include machine.html id="ibm5150" %}

All related demo options:

- **IBM PC with Monochrome Display**
- [IBM PC XT with Monochrome Display](../xt/)
- [IBM PC XT with Monochrome Display and VT100 Debugger](../xt/debug/)

{% include_relative _overview.md hw="pc" %}
