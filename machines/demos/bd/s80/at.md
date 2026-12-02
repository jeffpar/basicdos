---
layout: page
title: BASIC-DOS on an IBM PC AT with a Single Console
permalink: /machines/demos/bd/s80/at/
redirect_from:
  - /demos/bd/s80/at/
  - /demos/s80/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-640kb-fpu.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286 with an 80287, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS Single diskette and runs a single 80-column console, with the PC DOS 1.00 diskette (whose BASIC samples include DONKEY.BAS) in drive B:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

Use the **MEM** command to display current memory usage.

Additional hardware options:

- [Single Console on IBM PC](../pc/)
- [Single Console on IBM PC XT](../xt/)
- [Single Console on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="at" %}
