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

- The system files (BASDEV.COM, BASDOS.COM, and COMMAND.COM) and **CONFIG.SYS** in the root directory
- **EXT\\BIN**, with external BASIC-DOS binary utilities (eg, HELP, VI, DEBUG.COM, and assorted [filters](/docs/bdman/cmd/external/#filters))
- **EXT\\BAS**, with external BASIC-DOS BASIC utilities (eg, ATTRIB, CHKDSK, FORMAT, LS, MODE, and a few networking utilities)
- **EXT\\SYS**, with installable device drivers (eg, VDISK.SYS, TCP.SYS, and SMB.SYS)

Disk 2 contains:

- **EXT\\BAS**, with HEXDUMP.BAS, which displays a file in hexadecimal
- **EXT\\FNT**, with fonts that MODE FONT loads (eg, OS2-0814.FNT, the font of OS/2 2.0's windowed sessions)
- **EXT\\DLL**, with libraries that provide functions for protected-mode programs (see **LIBPATH** in CONFIG.SYS)
- **DEMOS**, with assorted BASIC demo programs (eg, ATAXX.BAS, BROGUE.BAS, DALEKS.BAS, PRIMES.BAS, and TETRIS.BAS)
- **SAMPLES**, with copies of the BASIC samples from the original IBM PC DOS 1.00 diskette (eg, DONKEY.BAS)

The **PATH$** string variable normally contains **EXT\\BIN** and **EXT\\BAS**, so you can run programs in those directories by simply typing their name (eg, **HELP**), but any program can also be run by typing its full path (eg, `B:\DEMOS\PRIMES`).

The release diskettes are available as raw images, which you can either copy to physical diskettes or load in most PC emulators:

- [BASICDOS-360K-DISK1](/disks/current/BASICDOS-360K-DISK1.img), Disk 1, for a 5.25-inch 360K diskette
- [BASICDOS-360K-DISK2](/disks/current/BASICDOS-360K-DISK2.img), Disk 2, for a 5.25-inch 360K diskette
- [BASICDOS-1440K](/disks/current/BASICDOS-1440K.img), for a 3.5-inch 1.44M diskette

### Directory of BASIC-DOS Disk 1

```
{{ site.data.pcx86.diskettes.listings["BASICDOS-360K-DISK1"].listing }}```

### Directory of BASIC-DOS Disk 2

```
{{ site.data.pcx86.diskettes.listings["BASICDOS-360K-DISK2"].listing }}```

### **CONFIG.SYS** from BASIC-DOS Disk 1

Its [startup menus](/docs/bdman/cfg/#startup-menus) offer most of the [Demos](/machines/demos/) configurations: on an 80286 or later, protected or real mode first, and then each configuration whose block's conditions the machine meets (eg, `[DUAL:MDA+CGA+256K]` only with both an MDA and a CGA, and at least 256K of memory).  On a machine without a video adapter, the menus are on a VT100 connected to COM1.  Their demos, and the libraries (LIBPATH), are on Disk 2 in drive B: (the 1.44M diskette's copy uses drive A: instead).

```
{% include_relative CONFIG.SYS %}
```

See the [BASIC-DOS Manual](/docs/bdman/) for more information, and the [Demos](/machines/demos/) for BASIC-DOS running in other configurations.
