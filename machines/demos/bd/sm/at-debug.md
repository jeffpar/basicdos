---
layout: page
title: BASIC-DOS Session Manager on an IBM PC AT with VT100 Debugger
permalink: /machines/demos/bd/sm/at/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5170.com2
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-2mb.json
    debugger: available
    connection: com2->vt100.serialPort
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Session Manager Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same IBM PC AT as the [Session Manager](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Session Manager Debugger Demo diskette, which starts SM.EXE with **DONKEY.BAS** in its first room, as the demo does (press the space bar to play, and **SHIFT-TAB** to return to SM), and loads DEBUG.COM as a driver on COM2.

{% include vt100-demo.html id="ibm5170" %}

Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).  The diskette has a [symbol file](/docs/bdman/cmd/external/debug/#symbols) for the system, every driver, and every program and library on it, so the debugger can display and accept the symbols of the kernel, SM.EXE, GFX.DLL, and COMMAND.COM (eg, `LM` lists the loaded modules, and `U SM!_main` disassembles SM's main routine).

### Related Demo Options

- [IBM PC AT running BASIC-DOS Session Manager](../)
- **IBM PC AT running BASIC-DOS Session Manager and VT100 Debugger**
- [COMPAQ DeskPro 386 running BASIC-DOS Session Manager](../../)
- [COMPAQ DeskPro 386 running BASIC-DOS Session Manager and VT100 Debugger](../../debug/)
- [IBM PC AT with 20Mb Hard Disk and VT100 Debugger](../../../hd/at/debug/)

### **CONFIG.BD** from the BASIC-DOS Session Manager Debugger Demo Diskette

```
{% include_relative debug/CONFIG.BD %}
```
{% include listings.html %}
