---
layout: page
title: BASIC-DOS on an IBM PC AT with a Math Coprocessor
permalink: /machines/demos/bd/fpu/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-cga-640kb-fpu.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single Screen Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286 and an 80287 math coprocessor, 640K of memory, a Color Display, a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS Single Screen Demo diskette and runs a single 80-column console, with release Disk 2 in drive B:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.

{% include machine.html id="ibm5170" %}

Additional hardware options:

- [Coprocessor on IBM PC](../pc/)
- [Coprocessor on IBM PC XT](../xt/)
- [Coprocessor on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="at" %}
