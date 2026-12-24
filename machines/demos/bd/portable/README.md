---
layout: page
title: BASIC-DOS on a COMPAQ Portable
permalink: /machines/demos/bd/portable/
redirect_from: /demos/bd/portable/
machines:
  - id: compaq
    type: pcx86
    config: /machines/pcx86/compaq/portable/compaq-portable-vdu-256kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS COMPAQ Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the first COMPAQ Portable, with a 4.77Mhz 8088, 256K of memory, a built-in monochrome display that also supports graphics, two 360K diskette drives, and a serial mouse on COM1.  It boots the BASIC-DOS COMPAQ Demo diskette, with [Release](/disks/release/) Disk 2 in drive B:, and runs the demonstration program from COMPAQ's MS-DOS 1.10 diskette.

{% include machine.html id="compaq" %}

COMPAQ's first computer, announced in November 1982, was a 28-pound "luggable" that ran the IBM PC's software.  IBM made you choose between a Monochrome Display, with sharp text but no graphics, and a Color/Graphics Adapter, with graphics but coarser text.  COMPAQ's 9-inch green screen did both: its display board draws text with the Monochrome Display's 9x14 characters, and switches to the CGA's graphics modes, in shades of green, when a program asks for them.

Press **Enter** at each startup menu to run COMPAQ's demonstration program: five programs written for COMPAQ BASIC, which BASIC-DOS runs unchanged (compare the [original](https://www.pcjs.org/machines/pcx86/compaq/portable/vdu/)).  QUIT returns to the BASIC-DOS prompt, where `DEMO` starts it again.

### Related Demo Options

- **COMPAQ Portable running BASIC-DOS**
- [IBM PC running the BASIC-DOS Release Diskettes](/disks/release/)
- [IBM PC with Monochrome Display](../m64/pc/)
- [IBM PC with Color Graphics](../s80/pc/)

### **CONFIG.BD** from the BASIC-DOS COMPAQ Demo diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-COMPAQ"] }}
```
{% include listings.html %}
