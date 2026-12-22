---
layout: page
title: BASIC-DOS on an IBM PC XT with Serial Console and VT100 and PCjs Debuggers
permalink: /machines/demos/bd/serial/debug/debugger/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Debugger Terminal (COM2)
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5160.com2
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-cga-serial-640kb.json
    debugger: true
    connection: com2->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD Serial Port Debugger Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

<style>
#ibm5160 .pcjs-serial .pcjs-title { float: none; }
#ibm5160 .pcjs-serial .pcjs-control { float: none; clear: both; width: 100%; }
#ibm5160 .pcjs-serial textarea { display: block; box-sizing: border-box; margin: 0; padding: 4px; border: 1px solid #666; font-family: monospace; color: #eee; background: #111; }
</style>

{% include vt100-demo.html id="ibm5160" %}

<script src="/assets/js/serial-terminal.js" defer></script>
