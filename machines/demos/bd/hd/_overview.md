These machines have no diskettes loaded; instead, they boot BASIC-DOS from a 20Mb hard disk (drive C:), whose [startup menus](/docs/bdman/cfg/#startup-menus) offer the same choices as the 1.44M release diskette's.

The hard disk has the system files and BDCONF in the root directory (including BDOS32.SYS, the BASIC Disk Operating System that an 80386 loads, which supports [long filenames](/docs/bdman/cmd/disk/)), along with these subdirectories:

- **BD** contains everything else that BASIC-DOS comes with, starting with the BASIC-DOS utilities: assembly language programs (eg, FIND, MORE, SORT, and DEBUG.COM, and HELP.COM with HELP.TXT) in **BD\\BIN**, and BASIC programs (eg, FORMAT.BAS and LS.BAS) in **BD\\BAS**
- **BD\\DEMOS** contains the programs that the demos run (eg, HELLO.BAT, PAINT.BAS, PRIMES.BAS, and JIVE.EXE), along with BROGUE.BAS, and its WOLF3D subdirectory contains the shareware version of Wolfenstein 3D (type `WOLF3D` to run it)
- **BD\\SAMPLES** contains text copies of the PC DOS 1.00 BASIC samples (type `CD \BD\SAMPLES` and then `SAMPLES` for their menu, or the name of one, such as `CIRCLE`)
- **SRC** contains the BASIC-DOS source code and its build outputs (type `CD \SRC` and then `MK` to rebuild whatever has changed, or `MK FINAL CLEAN` to rebuild everything)
- **TESTS** contains BENCH.BAS, STRESS.BAT, and REGRESS.BAT, which runs the regression tests in its **REGRESS** subdirectory (eg, DOSTESTS.COM; type `CD \TESTS` and then `REGRESS`); its **MISC** subdirectory has other test programs (eg, GFXTESTS.BAS, and the BAT and EXE versions of PRIMES)
- **TOOLS\BIN** contains MASM5, MASM, LINK, MAKE, EXE2BIN, and the other tools used to build BASIC-DOS, along with DISKREAD.COM, DISKWRIT.COM, SYMDEB.EXE, and MSBASIC.EXE

BDCONF sets PATH$ to:

    C:\BD\BIN;C:\BD\BAS;
    C:\BD\DEMOS;C:\BD\SAMPLES;C:\TOOLS\BIN

so programs in those directories (including the PC DOS 1.00 BASIC samples in C:\BD\SAMPLES) can be run from anywhere.  Its startup menus, each of which lists only what the machine supports, are:

1. On an 80286 or later, real mode or protected mode (the default is the most protected mode that the processor has)
2. A console layout: one video console (the default), whose SHELL line runs `HELLO.BAT` to display a colorful greeting; the split-screen demo; the multiple console demo; or a video console and another on a terminal connected to COM1, COM2, or COM3 (one item for each port that the machine has; the terminal is a VT100, or a program that emulates one, at 9600 baud)
3. No debugger (the default), or [DEBUG](/docs/bdman/cmd/external/debug/) as a driver, on a terminal connected to COM1, COM2, or COM3 (eg, the VT100 on the [Networking](/machines/demos/bd/net/386/debug/) demos' debugger pages); the debugger is installed before the other drivers, and since the hard disk has a [symbol file](/docs/bdman/cmd/external/debug/#symbols) for the system, every driver, and every program, it can display and accept their symbols (eg, `LM`, or `U COMMAND!cmdDir`)
4. No networking (the default), or the networking drivers, each of which is installed only if the machine has its adapter

Pressing **Enter** at a menu selects its default, and none of the menus has a time limit.

Type `CLAUDE` to ask Claude questions; the page asks for your Claude API key, or you can add it to the page's address as `#claudekey=` followed by the key (see [CLAUDE](/docs/bdman/cmd/external/claude/)).

The machine's second hard disk (drive D:) is empty, with no partition table, so that you can try FORMAT: type `FORMAT D:`, and it offers to create a partition table, and then formats the volume.  {% if include.hw == "xt" %}It's a 25Mb disk, the largest that the PC XT's hard disk controller supports.{% elsif include.hw == "at" %}It's a 62Mb disk, but the largest volume that BASIC-DOS supports on an 80286 is 32Mb, so FORMAT leaves the rest of the disk unused.{% else %}It's a 68Mb disk, and since BDOS32.SYS supports volumes over 32Mb, FORMAT makes the whole disk a FAT32 volume (see [Large Volumes](/docs/bdman/cmd/external/format/#large-volumes)).{% endif %}

Any changes you make to the hard disks are lost when you leave the page, unless you first choose **HD1** (or **HD2**, for drive D:) in the drive list and click **Save** to download that hard disk as an IMG file.

{{ include.options }}

### **BDCONF** from the BASICDOS-20MB Hard Disk

```
{% include_relative BDCONF %}
```
{% include listings.html %}

{% comment %}

Use the following page parameter to add MSDOS320-C400 as drive D:

    drives: '[{name:"BASIC-DOS 20Mb Hard Disk",type:3,path:"/disks/current/BASICDOS-20MB.json"},{name:"MSDOS320-C400",type:3,path:"/disks/historical/dos/MSDOS320-C400.json"}]'

(on an IBM PC AT or COMPAQ DeskPro 386, use drive type 2 for BASICDOS-20MB)

{% endcomment %}
