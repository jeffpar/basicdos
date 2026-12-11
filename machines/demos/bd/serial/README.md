---
layout: page
title: BASIC-DOS with a Serial Port
permalink: /machines/demos/bd/serial/
redirect_from:
  - /demos/bd/serial/
  - /demos/serial/
machines:
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5160-cga-serial-640kb.json
    debugger: available
    autoMount:
      A: "BASIC-DOS HD Serial Port Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

This IBM PC XT boots the BASIC-DOS HD Serial Port Demo diskette and runs two independent consoles: an 80x25 console on the Color Display and a serial console on COM1 at 9600 baud, with no parity, eight data bits, and one stop bit.  The serial console uses the GENERIC terminal mode for this text pane.  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.

Click the **Serial Display** pane to the right of the machine and type a command, such as `DIR` or `PRINT "Hello from COM1"`.  Click the Color Display to use the local console, and try commands such as `DIR > COM1:` or `DIR > AUX:`.  Both consoles share the same hard disk.

<style>
#ibm5160 .pcjs-chassis { display: flow-root; }
#ibm5160 .pcjs-video { float: left; width: 49%; }
#ibm5160 .pcjs-serial { float: right; width: 49%; }
#ibm5160 .pcjs-serial .pcjs-title { float: none; }
#ibm5160 .pcjs-serial .pcjs-control { float: none; clear: both; width: 100%; }
#ibm5160 .pcjs-serial textarea { display: block; box-sizing: border-box; margin: 0; padding: 4px; border: 1px solid #666; font-family: monospace; color: #eee; background: #111; }
#ibm5160 .pcjs-fdc { clear: both; }
@media (max-width: 700px) {
  #ibm5160 .pcjs-video, #ibm5160 .pcjs-serial { float: none; width: 100%; }
}
</style>

{% include machine.html id="ibm5160" %}

<script src="/assets/js/serial-terminal.js" defer></script>

Press any key at the boot message (or wait 2 seconds) to start the diskette.  Its CONFIG.SYS creates both consoles and launches `C:COMMAND.COM` for each.  Each session starts on the drive named in its SHELL line, so both sessions start on C:.  The [hard disk](../hd/xt/) supplies programs and files.

Changes to the hard disk are lost when you leave the page.  Use **Save HD** to download a copy as an IMG file.

All related demo options:

- **IBM PC XT with Serial Console on COM1**
- [IBM PC XT with Serial Console on COM1 and VT100 Debugger](debug/)
- [IBM PC XT with 40-Column Consoles](../d40/xt/)
- [IBM PC XT with 80-Column Consoles](../d80/xt/)
- [IBM PC XT with Multiple Video Pages](../p80/xt/)
- [IBM PC XT with Parallel Printer on LPT1](../parallel/)
- [IBM PC XT with Parallel Printer on LPT1 and VT100 Debugger](../parallel/debug/)

### CONFIG.SYS from the BASIC-DOS HD Serial Port Demo diskette

```
{% include_relative CONFIG.SYS %}
```
