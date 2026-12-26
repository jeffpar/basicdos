---
layout: page
title: BASIC-DOS on an IBM PC XT with 640K, No Video, and a VT100 Terminal
permalink: /machines/demos/bd/term/xt/
redirect_from:
  - /demos/bd/term/xt/
  - /demos/term/xt/
machines:
  - id: vt100
    type: vt100
    name: DEC VT100 Terminal
    config: /machines/dec/vt100/vt100.json
    avo: true
    layout: /_includes/machines/vt100/vt100-display.html
    compiled: true
    connection: serialPort->ibm5160.com1
  - id: ibm5160
    type: pcx86
    config: /machines/pcx86/ibm/5160/ibm-5160-novideo-640kb.json
    debugger: available
    connection: com1->vt100.serialPort
    autoMount:
      A: "BASIC-DOS HD Terminal Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is an IBM PC XT (Model 5160) with a 4.77Mhz 8088, 640K of memory, two diskette drives, a 20Mb hard disk, an empty 25Mb hard disk, two serial ports, and no video adapter: its only display is a DEC VT100 terminal connected to COM1 at 9600 baud.  It boots the BASIC-DOS HD Terminal Demo diskette and runs a single console on the VT100, which starts on drive C:, the hard disk, with the BASIC-DOS source code, tests, and tools.

{% include vt100-demo.html id="ibm5160" headless=true %}
{% include modem.html id="ibm5160" %}

Wait a few seconds for the BASIC-DOS banner to appear on the VT100 (with no display, the boot sector's `Diskette loading...` message isn't visible, so it waits 2 seconds before booting the diskette), then type a command, such as `DIR` or `PRINT "Hello from the VT100"` (the VT100 has keyboard focus when the page loads; click its screen to give it focus again).  The PC XT has no clock to keep the date and time, so PCjs supplies them at startup.  The PC has no screen of its own, so its diskette drive, hard disk, and Reset controls are below the VT100.

Type `CLAUDE` to ask Claude questions; the page connects COM2 to Claude, and asks for your Claude API key, or you can add it to the page's address as `#claudekey=` followed by the key (see [CLAUDE](/docs/bdman/cmd/external/claude/)).

Any changes you make to the hard disk are lost when you leave the page, unless you first choose **HD1** in the drive list and click **Save** to download the hard disk as an IMG file.

The VT100 has DEC's Advanced Video Option (AVO), which gives it bold, blinking, and underlined characters, and 24 rows in 132-column mode (try `WIDTH 132`).  The [Hard Disk](../../hd/xt/) demo's [VT100 Console](../../hd/xt/vt100/noavo/) configuration also has a VT100 without the AVO.

### Related Demo Options

- [IBM PC with VT100 Console](../pc/)
- **IBM PC XT with VT100 Console**
- [IBM PC AT with VT100 Console](../at/)

{% include_relative _overview.md hw="xt" %}
