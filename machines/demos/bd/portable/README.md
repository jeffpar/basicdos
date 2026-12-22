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
      A:
        path: /disks/current/BASICDOS-360K-DISK1.json
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the first COMPAQ Portable, with a 4.77Mhz 8088, 256K of memory, a built-in monochrome display that also supports graphics, two 360K diskette drives, and a serial mouse on COM1.  It boots BASIC-DOS [Release](/disks/release/) Disk 1, with Disk 2 in drive B:.

{% include machine.html id="compaq" %}

COMPAQ's first computer, announced in November 1982, was a 28-pound "luggable" that ran the IBM PC's software.  IBM made you choose between a Monochrome Display, with sharp text but no graphics, and a Color/Graphics Adapter, with graphics but coarser text.  COMPAQ's 9-inch green screen did both: its display board draws text with the Monochrome Display's 9x14 characters, and switches to the CGA's graphics modes, in shades of green, when a program asks for them.

The Release Diskette's startup menus offer configurations that suit the machine; press **Enter** at each one (or wait) for a BASIC-DOS prompt.  To see the display's two sides, list a directory with `DIR`, and then type `B:\BD\DEMOS\PAINT` to draw with the mouse (press **Esc** to exit).

### Related Demo Options

- **COMPAQ Portable running BASIC-DOS**
- [IBM PC running the BASIC-DOS Release Diskettes](/disks/release/)
- [IBM PC with Monochrome Display](../m64/pc/)
- [IBM PC with Color Graphics](../s80/pc/)

### **CONFIG.BD** from BASIC-DOS Disk 1

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-DISK1"] }}
```
{% include listings.html %}
