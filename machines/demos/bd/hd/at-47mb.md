---
layout: page
title: BASIC-DOS on an IBM PC AT with an Empty Hard Disk
permalink: /machines/demos/bd/hd/at/47mb/
redirect_from:
  - /machines/demos/bd/mmu/47mb/
  - /machines/demos/bd/mmu/vt100/47mb/
  - /demos/bd/mmu/vt100/47mb/
  - /demos/mmu/vt100/47mb/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com2
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-ega-2mb-47mb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Serial Debugger Demo"
      B: "BASIC-DOS Tests"
---

The machine below is an IBM PC AT (Model 5170) with the original 1984 ROM BIOS, a 6Mhz 80286, 2Mb of memory (640K of conventional memory and 1408K of extended memory), an Enhanced Color Display, two 1.2Mb diskette drives, an empty (unpartitioned and unformatted) 47Mb hard disk, a serial mouse on COM1, and a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Serial Debugger Demo diskette, which runs one console and loads DEBUG.COM as a driver on COM2.

See [Protected-Mode Initialization](/docs/bdtech/mmu/#pminit) for more details.

{% include vt100-demo.html id="ibm5170" %}

To set up the hard disk, type `FORMAT C: /S`: since the disk has no partition table, FORMAT offers to create one, with a single volume of up to 32Mb, and then formats the volume and copies the system files to it.  Then reset the machine and press **Esc** at the boot message to boot from the hard disk.  Changes to the hard disk are lost when you leave the page; use **Save HD** to download a copy as an IMG file.

The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette.

All related demo options:

- **IBM PC AT with Empty Hard Disk**
- [IBM PC AT with 20Mb Hard Disk](../)
- [IBM PC AT with VT100 Debugger](../debug/)

### **CONFIG.SYS** from the BASIC-DOS Serial Debugger Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-DEBUG"] }}
```
