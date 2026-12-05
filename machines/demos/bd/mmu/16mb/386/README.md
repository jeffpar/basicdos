---
layout: page
title: BASIC-DOS with Extended Memory (16Mb) on a COMPAQ DeskPro 386
permalink: /machines/demos/bd/mmu/16mb/386/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/compaq-deskpro386-vga-16mb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Extended Memory"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 16Mb of memory (640K of conventional memory and 14,976K of extended memory, plus 384K that ends at 16Mb: the last 128K holds the ROM BIOS's copy of the ROMs, and BASIC-DOS uses the other 256K, at FA0000h), a VGA Color Display, a Sound Blaster, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.

It boots the same BASIC-DOS diskette as the [PC AT](../) demo, automatically enabling all the enhanced features of the 80386, including 32-bit segments, paging, and V86 machines, which [V86](/docs/bdman/cmd/external/v86/) uses to run real-mode programs.  Use **SHIFT-TAB** to switch between consoles.  See [The CPU Drivers](/docs/bdtech/mmu/#cpu) and [Protected-Mode Initialization](/docs/bdtech/mmu/#pminit) for more details.

The diskette's CONFIG.SYS also loads [VDISK.SYS](/docs/bdman/cfg/#vdisk) on any machine with at least 13Mb of extended memory, so here, drive D: is a 12Mb RAM disk in extended memory; try copying files to it (eg, `COPY C:\DEMOS\*.* D:`), and then `DIR D:` and `CHKDSK D:`.

{% include machine.html id="deskpro386" %}

The diskette's **CONFIG.SYS** defines three full-screen 80-column consoles, each running its own copy of COMMAND.COM: HELLO.BAT in the first, FIBO.BAT in the second, and PRIMES.BAS in the third, and its [COMMON:13M] block (see [Startup Menus](/docs/bdman/cfg/#startup-menus)) loads VDISK.SYS only on a machine with at least 13Mb of extended memory, so the [2Mb RAM](../../386/) demos boot the same diskette without one.  Each session's memory is in its own LDT (local descriptor table), so a session's programs can't name another session's memory.  Only the page of the console with keyboard focus is displayed, but every console keeps running.

The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Note that bypassing the diskette and booting from the hard disk will give you only one full-screen console, and no RAM disk.

Additional hardware options:

- [Extended Memory (16Mb) on IBM PC AT](../)

### **CONFIG.SYS** from the BASIC-DOS Extended Memory Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-P80PM"] }}
```
