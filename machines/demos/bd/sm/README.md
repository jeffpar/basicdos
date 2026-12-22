---
layout: page
title: BASIC-DOS Session Manager on a COMPAQ DeskPro 386
permalink: /machines/demos/bd/sm/
redirect_from: /demos/bd/sm/
machines:
  - id: deskpro386
    type: pcx86
    config: /machines/pcx86/compaq/deskpro386/compaq-deskpro386-vga-4mb.json
    debugger: available
    drives: '[{name:"BASICDOS-20MB",type:2,path:"/disks/current/BASICDOS-20MB.json"}]'
    autoMount:
      A: "BASIC-DOS Session Manager Demo"
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The machine below is a COMPAQ DeskPro 386 with a 16Mhz 80386, 4Mb of memory (640K of it conventional memory), a VGA Color Display, a 1.2Mb and a 1.44Mb diskette drive, a 20Mb hard disk, and a serial mouse on COM1.  It boots the BASIC-DOS Session Manager Demo diskette, with release Disk 2 in drive B:.

{% include machine.html id="deskpro386" %}

The diskette's **CONFIG.BD** starts only **SM.EXE**, the BASIC-DOS Session Manager (a work in progress), as its SHELL, so every other room starts out empty.  Click an empty room to draft a new one: pick one of the three programs offered (BASIC programs, or **COMMAND**, which starts a BASIC-DOS prompt), and it starts in a new session, in that room.  When a BASIC program ends, press any key to close its session, which empties the room (in a **COMMAND** room, type **EXIT**).  SM switches the VGA to its 640x480 graphics mode and draws the system as the blueprint of a house, with each session in a room and SM's own session in the Entrance Hall.  Click a room (or select it with the arrow keys and press **Enter**) to show its console in the window at the top right and type in its session; press **SHIFT-TAB** to return to SM, and again to switch the screen to the next console.  Click the screen to capture the mouse, and press **Esc** to release it (SM itself ignores **Esc** here, since it's the SHELL, and its exit would close its session).

### Related Demo Options

- **COMPAQ DeskPro 386 running BASIC-DOS Session Manager**
- [COMPAQ DeskPro 386 with 20Mb Hard Disk](../hd/386/)
- [COMPAQ DeskPro 386 with Long Filenames](../lfn/)
- [COMPAQ DeskPro 386 running Microsoft OS/2 2.0](../../os2/2.0/)

### **CONFIG.BD** from the BASIC-DOS Session Manager Demo Diskette

```
{% include_relative CONFIG.BD %}
```
{% include listings.html %}
