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
    config: /machines/pcx86/ibm/ibm-5150-cga-128kb-fpu.json
    debugger: available
    autoMount:
      A:
        path: /disks/current/BASICDOS-360K-DISK1.json
      B:
        path: /disks/current/BASICDOS-360K-DISK2.json
---

The BASIC-DOS release is two 360K diskettes, with everything you need to try BASIC-DOS.  Disk 1, which boots BASIC-DOS, has:

- The system files (BASDEV.COM, BASDOS.COM, and COMMAND.COM) and **CONFIG.SYS** in the root directory
- **EXT\\CMD**, with the external BASIC-DOS utilities that are assembly language programs (eg, HELP, VI, DEBUG.COM, and the [filters](/docs/bdman/cmd/external/#filters)), and HELP.TXT
- **EXT\\BAS**, with the external BASIC-DOS utilities written in BASIC (eg, ATTRIB, CHKDSK, FORMAT, LS, MODE, and the networking utilities, such as FTP and NET)
- **EXT\\SYS**, with the installable device drivers (eg, VDISK.SYS, and the networking drivers, such as TCP.SYS and SMB.SYS) and fonts

Disk 2, which goes in drive B:, has:

- **EXT\\DLL**, with the libraries that protected-mode EXE programs can import functions from (Disk 1's CONFIG.SYS sets LIBPATH to **B:\\EXT\\DLL**)
- **DEMOS**, with the demo programs (eg, HELLO.BAT, PRIMES.BAS, ATAXX.BAS, BROGUE.BAS, DALEKS.BAS, and TETRIS.BAS)
- **SAMPLES**, with text copies of the BASIC samples from the IBM PC DOS 1.00 diskette (eg, DONKEY.BAS)

Those directories aren't in PATH$, so run a demo with its full name (eg, `B:\DEMOS\PRIMES`), or make its directory the current one first (eg, `B:` and `CD \SAMPLES`, and then `DONKEY`).

Download them as raw diskette images, which most PC emulators can boot, or which can be written to physical diskettes; the 1.44M diskette has the files of both:

- [BASICDOS-360K-DISK1](/disks/current/BASICDOS-360K-DISK1.img), Disk 1, for a 5.25-inch 360K diskette
- [BASICDOS-360K-DISK2](/disks/current/BASICDOS-360K-DISK2.img), Disk 2, for a 5.25-inch 360K diskette
- [BASICDOS-1440K](/disks/current/BASICDOS-1440K.img), for a 3.5-inch 1.44M diskette

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088 with an 8087, 128K of memory, a Color Display, and two diskette drives, with Disk 1 in drive A: and Disk 2 in drive B:.  It boots Disk 1, whose startup menu offers the configurations that the machine's hardware supports (eg, two 40-column consoles on its Color Display); type a choice's number and press **Enter**, or just press **Enter** for the first one, a single 80-column console.  Type **HELP** for a list of commands, **DIR** to list the files on the diskette, **B:\\DEMOS\\PRIMES** to run PRIMES.BAS, or **B:\\SAMPLES\\DONKEY** to run DONKEY.BAS.

{% include machine.html id="ibm5150" %}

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
