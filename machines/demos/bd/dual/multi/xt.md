---
layout: page
title: BASIC-DOS on an IBM PC XT with Dueling Monitors
permalink: /machines/demos/bd/dual/multi/xt/
redirect_from:
  - /demos/bd/dual/multi/xt/
  - /demos/dual/multi/xt/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-dual-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Multi-Console"
      B:
        name: "PC DOS 1.00"
        path: "/diskettes/pcx86/sys/dos/ibm/1.00/PCDOS100.json"
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, two monitors (a Monochrome Display and a Color Display), two diskette drives, and a 20Mb hard disk.  It boots the BASIC-DOS Multi-Console diskette and runs FOUR consoles, two on each monitor.  The boot sector first displays `Diskette loading...` on the Monochrome Display; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

{% include machine.html id="ibm5160" %}

Use **SHIFT-TAB** to move keyboard focus from one console to the next.

Additional hardware options:

- [Dueling Monitors on IBM PC](../pc/)
- [Dueling Monitors on IBM PC AT](../at/)
- [Dueling Monitors on COMPAQ DeskPro 386](../386/)

Additional IBM PC XT configurations:

- [Two Consoles on Two Monitors](../../xt/)

{% include_relative _overview.md hw="xt" %}
