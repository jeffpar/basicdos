---
layout: page
title: BASIC-DOS with a Parallel Port
permalink: /machines/demos/bd/parallel/
redirect_from:
  - /demos/bd/parallel/
  - /demos/parallel/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-parallel-640kb.json
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

This IBM PC XT boots the BASIC-DOS Single Screen Demo diskette and runs a single 80x25 console on the Color Display, with its parallel port (LPT1) connected to the **Printer** pane, which shows everything the machine prints.  BASIC-DOS's printer device, PRN, is LPT1.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

Type `LPRINT "Hello from LPT1"`, or enter a few program lines and type `LLIST`, or run `B:\SAMPLES\CALENDAR` (one of the PC DOS 1.00 samples, on release Disk 2 in drive B:) and choose a year to print a two-month-per-page calendar.  Since the Printer pane is plain text, it shows control characters by name (eg, `<ESC>` for the escape sequences that CALENDAR sends to IBM's printer) and the printer's block graphics characters as asterisks.

<style>
#ibm5160 .pcjs-chassis { display: flow-root; }
#ibm5160 .pcjs-video { float: left; width: 49%; }
#ibm5160 .pcjs-parallel { float: right; width: 49%; }
#ibm5160 .pcjs-parallel .pcjs-title { float: none; }
#ibm5160 .pcjs-parallel .pcjs-control { float: none; clear: both; width: 100%; }
#ibm5160 .pcjs-parallel textarea { display: block; box-sizing: border-box; margin: 0; padding: 4px; border: 1px solid #666; font-family: monospace; color: #111; background: #f4f1e8; }
#ibm5160 .pcjs-fdc { clear: both; }
@media (max-width: 700px) {
  #ibm5160 .pcjs-video, #ibm5160 .pcjs-parallel { float: none; width: 100%; }
}
</style>

{% include machine.html id="ibm5160" %}

<script src="/assets/js/serial-terminal.js" defer></script>

Press any key at the boot message (or wait 2 seconds) to start the diskette, or press **Esc** to boot from the [hard disk](../hd/xt/) instead.

If there's no printer (eg, on a machine without a parallel port), LPRINT, LLIST, and PRINT # to PRN report "Device timeout", as in Microsoft BASIC.

All related demo options:

- **IBM PC XT with Parallel Printer on LPT1**
- [IBM PC XT with Parallel Printer on LPT1 and VT100 Debugger](debug/)
- [IBM PC XT with 40-Column Consoles](../d40/xt/)
- [IBM PC XT with 80-Column Consoles](../d80/xt/)
- [IBM PC XT with Multiple Video Pages](../p80/xt/)
- [IBM PC XT with Serial Console on COM1](../serial/)
- [IBM PC XT with Serial Console on COM1 and VT100 Debugger](../serial/debug/)

### **CONFIG.SYS** from the BASIC-DOS Single Screen Demo Diskette

```
{{ site.data.pcx86.diskettes.basic-dos["@configs"]["BASICDOS-360K-S80"] }}
```
