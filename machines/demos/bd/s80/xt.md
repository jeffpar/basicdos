---
layout: page
title: BASIC-DOS on an IBM PC XT with a Single Console
permalink: /machines/demos/bd/s80/xt/
redirect_from:
  - /demos/bd/s80/xt/
  - /demos/s80/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-640kb-fpu.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Single"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088 with an 8087, 640K of memory, a Color Display, two diskette drives, and a 20Mb hard disk.  It boots the BASIC-DOS Single diskette and runs a single 80-column console, with the PC DOS 1.00 diskette (whose BASIC samples include DONKEY.BAS) in drive B:.  The boot sector first displays `Diskette loading...`; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

Use the **MEM** command to display current memory usage.

Additional hardware options:

- [Single Console on IBM PC](../pc/)
- [Single Console on IBM PC AT](../at/)
- [Single Console on COMPAQ DeskPro 386](../386/)

{% include_relative _overview.md hw="xt" %}
