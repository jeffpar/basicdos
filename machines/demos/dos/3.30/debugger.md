---
layout: page
title: MS-DOS 3.30 on an IBM PC AT with Debugger
permalink: /machines/demos/dos/3.30/debugger/
machines:
  - id: ibm5170
    type: pcx86
    config: /machines/pcx86/ibm/5170/ibm-5170-ega-640kb.json
    debugger: true
    drives: '[{name:"MS-DOS 3.30 (10Mb)",type:1,path:"/disks/historical/dos/MSDOS330-C400.json"},{name:"62Mb Hard Disk",type:4}]'
    floppies: "[1440,1440]"
    autoMount:
      A:
        path: /disks/current/BASICDOS-1440K.json
---

The machine below is an IBM PC AT (Model 5170) with 640K of memory, an EGA, two 1.44Mb diskette drives, a serial mouse on COM1, an empty 62Mb hard disk (drive 2), and a 10Mb hard disk with MS-DOS 3.30, Microsoft C 4.00 (in `C:\TOOLS\C4BIN`), and the Microsoft Macro Assembler 4.00 (in `C:\TOOLS\MASM4`).

The [BASIC-DOS Release](/disks/release/) 1.44M diskette is in drive A:, so to boot MS-DOS from the hard disk, press **Esc** at the `Diskette loading...` message.  Otherwise, the machine boots BASIC-DOS from the diskette, if you press **Enter** at each of its menus (`Use hard disk` works only after you add BASIC-DOS to the hard disk).

{% include machine.html id="ibm5170" %}

### Dual-Booting BASIC-DOS

To add BASIC-DOS to the hard disk:

1. Let the machine boot the diskette, and press **Enter** at each menu.
2. Type `SYS C: /D` (and then `Y`), which copies BASIC-DOS's system files and **BD** directory, creates `C:\CONFIG.BD`, and saves the MS-DOS boot sector as `C:\PCBOOT.BIN`.
3. Unload the diskette and type `EXIT /R` (and then `Y`) to restart the machine.

The hard disk now boots BASIC-DOS, unless you press **Esc** at the `Hard disk loading...` message, which boots MS-DOS.
