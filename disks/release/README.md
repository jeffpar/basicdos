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
    config: /machines/pcx86/ibm/ibm-5150-cga-256kb-fpu.json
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

- The system files (BASDEV.COM, BASDOS.COM, and COMMAND.COM) and **CONFIG.BD** in the root directory
- **BD\\BIN**, with external BASIC-DOS binary utilities (eg, HELP, VI, DEBUG.COM, and assorted [filters](/docs/bdman/cmd/external/#filters))
- **BD\\BAS**, with external BASIC-DOS BASIC utilities (eg, ATTRIB, CHKDSK, FORMAT, MODE, SYS, and a few networking utilities)
- **BD\\SYS**, with installable device drivers (eg, VDISK.SYS, TCP.SYS, and SMB.SYS)

Disk 2 contains:

- **BD\\BAS**, with more BASIC utilities (COMP, DISKCOPY, HEXDUMP, LABEL, LS, TREE, VOL, and WEB), which you can run by typing their full path (eg, `B:\BD\BAS\TREE`)
- **BD\\FNT**, with fonts that MODE FONT loads (eg, OS2-0814.FNT, the font of OS/2 2.0's windowed sessions)
- **BD\\DLL**, with libraries that provide functions for protected-mode programs (see **LIBPATH** in CONFIG.BD)
- **BD\\DEMOS**, with assorted BASIC demo programs (eg, ATAXX.BAS, BROGUE.BAS, DALEKS.BAS, PRIMES.BAS, and TETRIS.BAS)
- **BD\\SAMPLES**, with copies of the BASIC samples from the original IBM PC DOS 1.00 diskette (eg, DONKEY.BAS)

The **PATH$** string variable normally contains **BD\\BIN** and **BD\\BAS**, so you can run programs in those directories by simply typing their name (eg, **HELP**), but any program can also be run by typing its full path (eg, `B:\BD\DEMOS\PRIMES`).

The release diskettes are available as raw images, which you can either copy to physical diskettes or load in most PC emulators:

- [BASICDOS-360K-DISK1](/disks/current/BASICDOS-360K-DISK1.img), Disk 1, for a 5.25-inch 360K diskette
- [BASICDOS-360K-DISK2](/disks/current/BASICDOS-360K-DISK2.img), Disk 2, for a 5.25-inch 360K diskette
- [BASICDOS-1440K](/disks/current/BASICDOS-1440K.img), for a 3.5-inch 1.44M diskette, with everything on Disks 1 and 2, plus BASDOS32.COM (the kernel that an 80386 or later loads instead, which supports [larger hard disk volumes](/docs/bdman/cmd/external/format/#large-volumes), including FAT32), and **SM**, a [graphical session manager](/machines/demos/bd/sm/) (a work in progress) for protected mode on machines with a VGA

### Directory of BASIC-DOS Disk 1

```
{{ site.data.pcx86.diskettes.listings["BASICDOS-360K-DISK1"].listing }}```

### Directory of BASIC-DOS Disk 2

```
{{ site.data.pcx86.diskettes.listings["BASICDOS-360K-DISK2"].listing }}```

### **CONFIG.BD** from BASIC-DOS Disk 1

Its [startup menus](/docs/bdman/cfg/#startup-menus) offer, on an 80286 or later, real mode (the default) or protected mode first, and then three choices in turn, each listing only what the machine supports (the items whose blocks' conditions it meets, eg, `[VT100:VIDEO+COM1+128K]` only with a video adapter, COM1, and at least 128K of memory): a console layout (a video console, the split-screen or multiple console demo, or an additional VT100 console on COM1), then networking, and then a debugger.  Installing the networking drivers loads the driver for whichever network adapter the machine has (an [RTL8139](/docs/bdman/cfg/#rtl8139), an [Intel PRO/100](/docs/bdman/cfg/#e100), or an [NE2000](/docs/bdman/cfg/#ne2000) at port 300h) and a [network drive](/docs/bdman/cfg/#smb), and the debugger is [DEBUG.COM](/docs/bdman/cmd/external/debug/)'s driver, on COM1 or COM2.  On a machine without a video adapter, the menus are on a VT100 connected to COM1, which is also the console.  The menus wait until you choose an item, or press **Enter** for the default.  The 1.44M diskette has the demos and libraries, too, so its own CONFIG.BD runs demos in those layouts.

```
{% include_relative CONFIG.BD %}
```

See the [BASIC-DOS Manual](/docs/bdman/) for more information, and the [Demos](/machines/demos/) for BASIC-DOS running in other configurations.
