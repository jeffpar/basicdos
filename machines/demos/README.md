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
| 3. Color Graphics | [128K, CGA](bd/s80/pc/) | [640K, CGA](bd/s80/xt/) | [640K, CGA](bd/s80/at/) | [1Mb, CGA](bd/s80/386/) |
| 4. Coprocessor | [128K, CGA, 8087](bd/fpu/pc/) | [640K, CGA, 8087](bd/fpu/xt/) | [640K, CGA, 80287](bd/fpu/at/) | [1Mb, VGA, 80387](bd/fpu/386/) |
| 5. 40-Col Split Screen | [128K, CGA](bd/d40/pc/) | [640K, CGA](bd/d40/xt/) | [640K, CGA](bd/d40/at/) | [1Mb, VGA](bd/d40/386/) |
| 6. 80-Col Split Screen | [128K, CGA](bd/d80/pc/) | [640K, CGA](bd/d80/xt/) | [640K, CGA](bd/d80/at/) | [1Mb, VGA](bd/d80/386/) |
| 7. Multiple Pages | [256K, MDA](bd/p80/pc/) | [640K, CGA](bd/p80/xt/) | [640K, CGA](bd/p80/at/) | [1Mb, VGA](bd/p80/386/) |
| 8. Dual Monitors | [256K, MDA, CGA](bd/dual/pc/) | [640K, MDA, CGA](bd/dual/xt/) | [640K, MDA, CGA](bd/dual/at/) | [1Mb, MDA, CGA](bd/dual/386/) |
| 9. Serial Mouse | [256K, EGA, Mouse](bd/mouse/pc/) | [640K, EGA, Mouse](bd/mouse/xt/) | [640K, EGA, Mouse](bd/mouse/at/) | [1Mb, VGA, Mouse](bd/mouse/386/) |
| 10. Hard Disk | | [640K, EGA](bd/hd/xt/) | [640K, EGA](bd/hd/at/) | [1Mb, VGA](bd/hd/386/) |
| 11. CD-ROM | | | [640K, VGA, CD-ROM](bd/cdrom/at/) | [2Mb, VGA, CD-ROM](bd/cdrom/386/) |
| 12. CD-ROM with Dual Monitors | | | [640K, MDA, CGA, CD-ROM](bd/cdrom/dual/at/) | [2Mb, MDA, CGA, CD-ROM](bd/cdrom/dual/386/) |
| 13. Networking | [640K, CGA, Modem](bd/net/pc/) | [640K, CGA, Modem](bd/net/xt/) | [2Mb, CGA, NE2000](bd/net/at/) | [2Mb, VGA, E100](bd/net/386/) |
| 14. Shared Network Drive | | | [2 x 2Mb, CGA, NE2000](bd/net/shared/at/) | [2 x 2Mb, VGA, E100](bd/net/shared/386/) |
| 15. Multimedia PC | | | [16Mb, VGA, Sound, CD-ROM](bd/mpc/at/) | [16Mb, VGA, Sound, CD-ROM](bd/mpc/386/) |

To compare BASIC-DOS features to other systems, check out these featured [PCjs](https://www.pcjs.org) demos:

- [IBM PC running PC DOS 1.00](dos/1.00/)
- [IBM PC running PC DOS 2.00](dos/2.00/)
- [DEC VT100 Terminal connected to SDF.ORG](misc/sdf/)
- [COMPAQ DeskPro 386 running Microsoft OS/2 2.0](os2/2.0/)

The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to continue.  The PC XT, PC AT, and DeskPro 386 machines also have the 20Mb BASIC-DOS hard disk (drive C:), so when they boot a diskette, you can press **Esc** to boot from the hard disk instead.  On a PC AT or DeskPro 386, the demos run in protected mode (and on the DeskPro 386, with the 80386's features), except the Multimedia PC, whose Wolfenstein 3D needs real mode, and the PC AT's CD-ROM demos (other than its VT100 Debugger configuration, which runs in protected mode, for comparison), which run in real mode so that DOS programs on the discs run; press **R** to run any other demo in real mode instead.

A *VT100 Console* is a BASIC-DOS session on a DEC VT100 terminal, which you can type commands at, while a *VT100 Debugger* runs DEBUG.COM, BASIC-DOS's own debugger, on a VT100 connected to COM2 (or to COM1, on a Networking machine, whose modem is on COM2).  Each demo page's *All related demo options* list (which includes the page itself) has setups that aren't in this table, such as VT100 Debugger versions of most of the machines, and VT100 Console versions of the Hard Disk machines.  Most demos also have a page with the PCjs debugger, which is part of the emulator; its machine starts halted, so press **Run** to start it.

In the demos with multiple consoles, use **SHIFT-TAB** to toggle keyboard focus between consoles.

Press **CTRL-ALT-/** to show or hide the messages PCjs displays while starting a machine (and any since).  A machine with a serial mouse captures the browser's pointer (when you click its screen) only while a program is using the mouse, from MOUSE ON until MOUSE OFF or the end of the program.
