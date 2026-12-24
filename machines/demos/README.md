---
layout: page
title: BASIC-DOS Demos
permalink: /machines/demos/
redirect_from: /demos/
---

Check out the [BASIC-DOS Release Diskettes](/disks/release/) or browse our collection of [BASIC-DOS Software Demos](/src/demos).

## BASIC-DOS Hardware Demos

Each demo below is featured on up to four generations of PC hardware:

  - The 1981 IBM PC (Model 5150) with a 4.77Mhz 8088 and 5.25-inch floppy drives
  - The 1983 IBM PC XT (Model 5160), which added hard disk support to the IBM PC
  - The 1984 IBM PC AT (Model 5170), with a 6Mhz 80286 and support for up to 16Mb
  - The 1986 COMPAQ DeskPro 386, featuring a 16Mhz 80386

You can also check this box <label><input type="checkbox" id="bdRelease"> to replace any machine's demo diskette with the [BASIC-DOS Release Diskettes](/disks/release/).</label>

<script>
  //
  // When the box is checked, each machine link in the table gets an autoMount parameter that loads the
  // current BASIC-DOS Release Diskettes, Disk 1 in drive A and Disk 2 in drive B (PCjs reads machine
  // parameters from the page's URL).
  //
  (function() {
    var box = document.getElementById("bdRelease");
    var mount = '{A:{path:"/disks/current/BASICDOS-360K-DISK1.json"},B:{path:"/disks/current/BASICDOS-360K-DISK2.json"}}';
    function update() {
      document.querySelectorAll("table a[href]").forEach(function(a) {
        var url = new URL(a.href, location.href);
        if (box.checked) url.searchParams.set("autoMount", mount); else url.searchParams.delete("autoMount");
        a.href = url.href;
      });
    }
    box.addEventListener("change", update);
    window.addEventListener("pageshow", update);     // (a browser may restore the box when returning to the page)
  })();
</script>

| Demo | IBM PC | IBM PC XT | IBM PC AT | COMPAQ DeskPro 386 |
|------|--------|-----------|-----------|--------------------|
| 1. Monochrome | [64K, MDA](bd/m64/pc/) | [640K, MDA](bd/m64/xt/) | | |
| 2. VT100 Console | [64K, VT100](bd/term/pc/) | [640K, VT100](bd/term/xt/) | [640K, VT100x2](bd/term/at/) | |
| 3. Color Graphics | [256K, CGA](bd/s80/pc/) | [640K, CGA](bd/s80/xt/) | [640K, CGA](bd/s80/at/) | [1Mb, CGA](bd/s80/386/) |
| 4. Coprocessor | [256K, CGA, 8087](bd/fpu/pc/) | [640K, CGA, 8087](bd/fpu/xt/) | [640K, CGA, 80287](bd/fpu/at/) | [1Mb, EGA, 80387](bd/fpu/386/) |
| 5. 40-Col Split Screen | [256K, CGA](bd/d40/pc/) | [640K, CGA](bd/d40/xt/) | [640K, CGA](bd/d40/at/) | [1Mb, EGA](bd/d40/386/) |
| 6. 80-Col Split Screen | [256K, CGA](bd/d80/pc/) | [640K, CGA](bd/d80/xt/) | [640K, CGA](bd/d80/at/) | [1Mb, EGA](bd/d80/386/) |
| 7. Multiple Pages | [256K, MDA](bd/p80/pc/) | [640K, CGA](bd/p80/xt/) | [640K, CGA](bd/p80/at/) | [1Mb, EGA](bd/p80/386/) |
| 8. Dual Monitors | [256K, MDA, CGA](bd/dual/pc/) | [640K, MDA, CGA](bd/dual/xt/) | [640K, MDA, CGA](bd/dual/at/) | [1Mb, MDA, CGA](bd/dual/386/) |
| 9. Hard Disk | | [640K, EGA](bd/hd/xt/) | [640K, EGA](bd/hd/at/) | [1Mb, VGA](bd/hd/386/) |
| 10. CD-ROM | | | [640K, VGA, CD](bd/cdrom/at/) | [2Mb, VGA, CD](bd/cdrom/386/) |
| 11. CD-ROM Multi-Monitor | | | [640K, MDA, CGA, CD](bd/cdrom/dual/at/) | [2Mb, MDA, CGA, CD](bd/cdrom/dual/386/) |
| 12. Networking | [640K, CGA, Modem](bd/net/pc/) | [640K, CGA, Modem](bd/net/xt/) | [2Mb, EGA, NE2000](bd/net/at/) | [2Mb, VGA, E100](bd/net/386/) |
| 13. Shared Network Drive | | | [2 x 2Mb, EGA, NE2000](bd/net/shared/at/) | [2 x 2Mb, VGA, E100](bd/net/shared/386/) |
| 14. Multimedia PC | | | [16Mb, VGA, CD, SB](bd/mpc/at/) | [16Mb, VGA, CD, SB](bd/mpc/386/) |

To compare BASIC-DOS features to other systems, check out these featured [PCjs](https://www.pcjs.org) demos:

- [IBM PC running PC DOS 1.00](dos/1.00/)
- [IBM PC running PC DOS 2.00](dos/2.00/)
- [IBM PC AT running MS-DOS 3.30](dos/3.30/)
- [COMPAQ Portable running BASIC-DOS](bd/portable/)
- [COMPAQ DeskPro 386 running Microsoft OS/2 2.0](os2/2.0/)
- [COMPAQ DeskPro 386 running BASIC-DOS Session Manager](bd/sm/)
- [COMPAQ DeskPro 386 running BASIC-DOS with Long Filenames](bd/lfn/)
- [DEC VT100 Terminal connected to SDF.ORG](misc/sdf/)

To use symbolic debugging with the built-in DEBUG.COM driver, try the following machines.  Each has a VT100 for the debugger, and boots directly from the 20Mb hard disk, which has a [symbol file](/docs/bdman/cmd/external/debug/#symbols) for the system and for every driver and program on it; choose `Install debugger on COM2` from the hard disk's startup menus:

- [BASIC-DOS on an IBM PC XT with 20Mb Hard Disk and VT100 Debugger](bd/hd/xt/debug/)
- [BASIC-DOS on an IBM PC AT with 20Mb Hard Disk and VT100 Debugger](bd/hd/at/debug/)
- [BASIC-DOS on a COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Debugger](bd/hd/386/debug/)

When the boot sector displays `Diskette loading...`, you can press a key or wait 2 seconds to continue.  The XT, AT, and 386 machines also have the 20Mb BASIC-DOS hard disk (drive C:), so when they boot a diskette, you can press **Esc** to boot from the hard disk instead.

On a PC AT or DeskPro 386, most demos run in protected mode (and on the DeskPro 386, with the 80386's features, so DOS programs run in V86 machines).  Exceptions include the PC AT CD-ROM and Multimedia demos, which default to real-mode to provide better DOS compatibility.  However, you can always press **P** at the "loading..." prompt to select protected-mode or **R** to select real-mode.

Most demos also include a VT100 configuration, with a DEC VT100 terminal connected to a serial port (COM1 or COM2).  Those with a *VT100 Console* are running a BASIC-DOS session on the terminal, while those with a *VT100 Debugger* are running DEBUG.COM, a full-featured debugger that comes with BASIC-DOS.  You will find the VT100 options listed in each demo page's *Related Demo Options*.

In demos with multiple consoles, use **SHIFT-TAB** to toggle keyboard focus between consoles.

Demos also include a `[Debugger]` link to a machine that includes the PCjs debugger, which allows you to debug the entire machine, even machines running DEBUG.COM, in case you need to debug the BASIC-DOS debugger.  Those machines start halted, so press the **Run** button to start them.

Press **CTRL-ALT-/** to show or hide the messages PCjs displays while starting a machine (and any since).  Most of the machines have a serial mouse on COM1 (type `PAINT` to draw with it); a machine captures the browser's pointer (when you click its screen) only while a program is using the mouse, from MOUSE ON until MOUSE OFF or the end of the program.
