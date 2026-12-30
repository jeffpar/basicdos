---
layout: page
title: BASIC-DOS Session Manager on a COMPAQ DeskPro 386 with VT100 Debugger
permalink: /machines/demos/bd/sm/debug/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->deskpro386.com2
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-4mb.json
    debugger: available
    connection: com2->vt100.serialPort
    drives: '[{name:"BASIC-DOS 20Mb Hard Disk",type:2,path:"/disks/current/BASICDOS-20MB.json"},{name:"68Mb Hard Disk",type:4}]'
    floppies: "[1440,1200]"
    autoMount:
      A: "BASIC-DOS Session Manager Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is the same COMPAQ DeskPro 386 as the [Session Manager](../) demo, plus a DEC VT100 on COM2 for BASIC-DOS's own debugger.  It boots the BASIC-DOS Session Manager Debugger Demo diskette, which starts SM.EXE with **DONKEY.BAS**, as the demo does (press the space bar to play, and **SHIFT-TAB** to select the next session), and loads DEBUG.COM as a driver on COM2.

{% include vt100-demo.html id="deskpro386" %}

Wait for the debugger's startup message on the VT100, then click its screen and press **Ctrl-C** to stop the machine; type `?` for help, or `G` to resume (see the [VT100 Debugger](/machines/demos/bd/hd/xt/debug/) demo for more of its commands).  The diskette has a [symbol file](/docs/bdman/cmd/external/debug/#symbols) for the system (including BDOS32.SYS, the BASIC Disk Operating System that an 80386 loads), every driver, and every program and library on it, so the debugger can display and accept the symbols of the kernel, SM.EXE, GFX.DLL, and COMMAND.COM (eg, `LM` lists the loaded modules, and `U SM!_main` disassembles SM's main routine).

### Related Demo Options

- [IBM PC AT running BASIC-DOS Session Manager](../at/)
- [IBM PC AT running BASIC-DOS Session Manager and VT100 Debugger](../at/debug/)
- [COMPAQ DeskPro 386 running BASIC-DOS Session Manager](../)
- **COMPAQ DeskPro 386 running BASIC-DOS Session Manager and VT100 Debugger**
- [COMPAQ DeskPro 386 with 20Mb Hard Disk and VT100 Debugger](../../hd/386/debug/)

### **BDCONF** from the BASIC-DOS Session Manager Debugger Demo Diskette

```
{% include_relative debug/BDCONF %}
```
{% include listings.html %}
