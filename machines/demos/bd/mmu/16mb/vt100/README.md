---
layout: page
title: BASIC-DOS with Extended Memory (16Mb and VT100 Debugger)
permalink: /machines/demos/bd/mmu/16mb/vt100/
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
    config: /machines/pcx86/ibm/ibm-5170-ega-16mb.json
    debugger: available
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS Ext. Memory VT100 Demo"
      B: "BASIC-DOS Tests"
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 16Mb of memory (640K of conventional memory and 15,296K of extended memory, which ends where the ROM BIOS appears again, 64K below 16Mb), an Enhanced Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, a serial mouse on COM1, and a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Ext. Memory VT100 Demo diskette, which runs the same three consoles as the [Extended Memory (16Mb)](../) demo, each on its own page of video memory, and loads DEBUG.COM as a driver on COM2.  Use **SHIFT-TAB** to switch between them.

The diskette's CONFIG.SYS also loads [VDISK.SYS](/docs/bdman/cfg/#vdisk) on any machine with at least 13Mb of extended memory, so here, drive D: is a 2Mb RAM disk in extended memory; try copying files to it (eg, `COPY C:\DEMOS\*.* D:`), and then `DIR D:` and `CHKDSK D:`.

See [Protected-Mode Initialization](/docs/bdtech/mmu/#pminit) for more details.

{% include vt100-demo.html id="ibm5170" %}

The diskette's **CONFIG.SYS** defines three full-screen 80-column consoles, each running its own copy of COMMAND.COM: HELLO.BAT in the first, PIPES.BAT in the second, and PRIMES.BAS in the third, and its [COMMON:13M] block (see [Startup Menus](/docs/bdman/cfg/#startup-menus)) loads VDISK.SYS only on a machine with at least 13Mb of extended memory, so the [2Mb RAM](../../vt100/) demos boot the same diskette without one.  Each session's memory is in its own LDT (local descriptor table), so a session's programs can't name another session's memory.  Only the page of the console with keyboard focus is displayed, but every console keeps running.

The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Note that bypassing the diskette and booting from the hard disk will give you only one full-screen console, and no RAM disk.

Additional hardware options:

- [Extended Memory (16Mb and Debugger) on COMPAQ DeskPro 386](386/)

### **CONFIG.SYS** from the BASIC-DOS Ext. Memory VT100 Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-MMU"] }}
```
