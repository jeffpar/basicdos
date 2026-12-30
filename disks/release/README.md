---
layout: page
title: BASIC-DOS Release Diskettes
permalink: /disks/release/
redirect_from:
  - /download/
  - /downloads/
  - /disks/downloads/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/5150/ibm-5150-cga-256kb-fpu.json
    debugger: available
    autoMount:
      A:
        path: /disks/current/BASICDOS-360K-DISK1.json
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The current BASIC-DOS release comes on two 360K diskettes (or one 1.44Mb diskette), with everything you need to try BASIC-DOS.

The PCjs machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088 with an 8087, 256K of memory, a Color Display, two diskette drives, and a serial mouse on COM1, with BASIC-DOS Disk 1 in drive A: and BASIC-DOS Disk 2 in drive B:.  The machine boots Disk 1, whose startup menu offers machine-appropriate configuration options.  Once you're at the prompt (eg, `<A:\>`), type **HELP** for a list of commands, and **DIR** to list the files on the diskette.

{% include machine.html id="ibm5150" %}

Disk 1 contains:

- The system files, BDIO.SYS (BASIC Device I/O), BDOS.SYS (BASIC Disk Operating System), BDOS32.SYS (the version of BDOS.SYS that an 80386 or later loads instead, which supports [larger hard disk volumes](/docs/bdman/cmd/external/format/#large-volumes), including FAT32), and BDBOOT32.SYS (the boot code that FORMAT and SYS use for FAT32 volumes), and **BDSYS** in the root directory
- **BD\\BIN**, with COMMAND.COM and external BASIC-DOS binary utilities (eg, HELP, ARCHIVE, DEBUG.COM, and assorted [filters](/docs/bdman/cmd/external/#filters))
- **BD\\SYS**, with installable device drivers (eg, VDISK.SYS, TCP.SYS, and SMB.SYS)

Disk 2 contains:

- **BD\\BIN**, with three more binary utilities: [SERVER](/docs/bdman/cmd/external/server/), [SM](/docs/bdman/cmd/external/sm/), and [VI](/docs/bdman/cmd/external/vi/)
- **BD\\BAS**, with external BASIC-DOS BASIC utilities (ATTRIB, CHKDSK, COMP, DISKCOPY, FETCH, FORMAT, FTP, HEXDUMP, LABEL, LS, MODE, NET, PING, SYS, TERM, TOUCH, TREE, VOL, and WEB), which you can run by typing their full path (eg, `B:\BD\BAS\TREE`)
- **BD\\FNT**, with fonts that MODE loads (eg, `MODE CON: FONT="B:\BD\FNT\OS2"`)
- **BD\\DLL**, with libraries that provide functions for protected-mode programs (see **LIBPATH** in BDSYS)
- **BD\\DEMOS**, with assorted BASIC demo programs (eg, ATAXX.BAS, BROGUE.BAS, DALEKS.BAS, PRIMES.BAS, and TETRIS.BAS)
- **BD\\SAMPLES**, with copies of the BASIC samples from the original IBM PC DOS 1.00 diskette (eg, DONKEY.BAS)

Disk 1 sets the **PATH$** string variable to its **BD\\BIN**, so you can run the programs in that directory by simply typing their name (eg, **HELP**), but any program can also be run by typing its full path (eg, `B:\BD\DEMOS\PRIMES`).  To run Disk 2's utilities by name, too, type `PATH$ = PATH$ + ";B:\BD\BIN;B:\BD\BAS"`.

The release diskettes are available as raw images, which you can either copy to physical diskettes or load in most PC emulators:

- [BASICDOS-360K-DISK1](/disks/current/BASICDOS-360K-DISK1.img), Disk 1, for a 5.25-inch 360K diskette
- [BASICDOS-360K-DISK2](/disks/current/BASICDOS-360K-DISK2.img), Disk 2, for a 5.25-inch 360K diskette
- [BASICDOS-1440K](/disks/current/BASICDOS-1440K.img), for a 3.5-inch 1.44M diskette, with everything on Disks 1 and 2
- [BASICDOS-1440K-DEBUG](/disks/current/BASICDOS-1440K-DEBUG.img), the same 1.44M diskette with the DEBUG versions of the system files and programs (which check more and report more), each with its symbol file (eg, **BD\\BIN\\FIND.SYM**), for [DEBUG](/docs/bdman/cmd/external/debug/#symbols)

### Directory of BASIC-DOS Disk 1

```
{{ site.data.pcx86.diskettes.listings["BASICDOS-360K-DISK1"].listing }}```

### Directory of BASIC-DOS Disk 2

```
{{ site.data.pcx86.diskettes.listings["BASICDOS-360K-DISK2"].listing }}```

### **BDSYS** from BASIC-DOS Disk 1

Its [startup menus](/docs/bdman/cfg/#startup-menus) offer, on an 80286 or later, real mode (the default) or protected mode first, and then three choices in turn, each listing only what the machine supports (the items whose blocks' conditions it meets, eg, `[SER1:VIDEO+COM1+128K]` only with a video adapter, COM1, and at least 128K of memory): a console layout (a video console, the split-screen or multiple console demo, or "Serial console options", a submenu that adds a serial console, for a VT100 or a program that emulates one, on COM1, COM2, or COM3), then networking, and then a debugger.  Installing the networking drivers loads the driver for whichever network adapter the machine has (an [RTL8139](/docs/bdman/cfg/#rtl8139), an [Intel PRO/100](/docs/bdman/cfg/#e100), or an [NE2000](/docs/bdman/cfg/#ne2000) at port 300h) and a [network drive](/docs/bdman/cfg/#smb), and the debugger is [DEBUG.COM](/docs/bdman/cmd/external/debug/)'s driver, on COM1, COM2, or COM3.  On a machine without a video adapter, the menus are on a VT100 connected to COM1, which is also the console.  The menus wait until you choose an item, or press **Enter** for the default.  The 1.44M diskette has the demos and libraries, too, so its own BDSYS runs demos in those layouts.

```
{% include_relative BDSYS %}
```

See the [BASIC-DOS Manual](/docs/bdman/) for more information, and the [Demos](/machines/demos/) for BASIC-DOS running in other configurations.
