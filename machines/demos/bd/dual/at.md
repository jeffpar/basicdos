---
layout: page
title: BASIC-DOS on an IBM PC AT with Dual Monitors
permalink: /machines/demos/bd/dual/at/
redirect_from:
  - /demos/bd/dual/at/
  - /demos/dual/at/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5170-dual-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS Dual-Monitor Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC AT (Model 5170) with a 6Mhz 80286, 640K of memory, two monitors (a Monochrome Display and a Color Display), a 1.2Mb and a 1.44Mb diskette drive, and a 20Mb hard disk.  It boots the BASIC-DOS Dual-Monitor Demo diskette and runs one console on each monitor: PRIMES.BAS on the Monochrome Display and DONKEY.BAS (from release Disk 2 in drive B:) on the Color Display.  The boot sector first displays `Diskette loading...` on the Monochrome Display; press any key (or wait 2 seconds) to boot from the diskette, or press **Esc** to boot from the hard disk instead.  Unlike the PC and PC XT, the PC AT has a battery-powered real-time clock, so BASIC-DOS starts with the current date and time (type `DATE` or `TIME` to see them).

{% include machine.html id="ibm5170" %}

Use **SHIFT-TAB** to move keyboard focus from one console to the next.  For even more consoles, try the [Dueling Monitors](../multi/at/) demo, which runs FOUR consoles, two on each monitor.

{% capture options %}
### Related Demo Options

- [IBM PC with Dual Monitors](../pc/)
- [IBM PC with Dual Monitors and VT100 Debugger](../pc/debug/)
- [IBM PC XT with Dual Monitors](../xt/)
- [IBM PC XT with Dual Monitors and VT100 Debugger](../xt/debug/)
- **IBM PC AT with Dual Monitors**
- [IBM PC AT with Dual Monitors and VT100 Debugger](debug/)
- [IBM PC AT with Dueling Monitors](../multi/at/)
- [IBM PC AT with CD-ROM and Dual Monitors](../../cdrom/dual/at/)
- [COMPAQ DeskPro 386 with Dual Monitors](../386/)
- [COMPAQ DeskPro 386 with Dual Monitors and VT100 Debugger](../386/debug/)
{% endcapture %}
{% include_relative _overview.md hw="at" options=options %}
