---
layout: page
title: BASIC-DOS on an IBM PC AT with Two 40-Column Consoles
permalink: /machines/demos/bd/d40/at/
redirect_from:
  - /demos/bd/d40/at/
  - /demos/d40/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS 40-Cols"
      B:
        name: "PC DOS 2.00 (Disk 1)"
        path: "/diskettes/pcx86/sys/dos/ibm/2.00/PCDOS200-DISK1.json"
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS 40-Cols diskette and runs two 40-column consoles side by side; use **SHIFT-TAB** to toggle focus.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

Additional hardware options:

- [40-Column Consoles on IBM PC](../pc/)
- [40-Column Consoles on IBM PC XT](../xt/)
- [40-Column Consoles on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="at" %}
