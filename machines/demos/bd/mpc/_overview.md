This demo runs a real DOS program, Wolfenstein 3D, on BASIC-DOS.  The game is an LZEXE-compressed EXE file built with Borland C++, so it exercises BASIC-DOS's EXE loader, its DOS file functions (open, read, seek, findfirst, and IOCTL), its memory functions (allocate, free, and resize), and its interrupt vector functions, while the game itself takes over the keyboard, the timer, the VGA, and the Sound Blaster directly.

The WOLF3D.BAT file in the BD\DEMOS directory changes to BD\DEMOS\WOLF3D, runs WOLF3D.EXE, and returns to the root directory {% if include.hw == "386" %}(right away, since the game runs in a session of its own){% else %}when the game exits{% endif %}.  The game needs roughly 528K of free conventional memory{% if include.hw == "386" %}, which its V86 machine has{% else %}, so BASIC-DOS gives it all the memory it asks for, less 64K for every other session that has a program loaded{% endif %}.  The hard disk is the same BASICDOS-20MB disk that the [20Mb Hard Disk](/machines/demos/bd/hd/{{ include.hw }}/) demo uses, and the machine boots a diskette whose CONFIG.BD runs BASIC-DOS in real mode on an 80286 (with a `CPU=8088` line) and in protected mode on an 80386, since the game, like any MZ EXE file, runs only in real mode or in a V86 machine{% if include.hw == "386" %}: in protected mode, BASIC-DOS runs it in a V86 machine, on a console of its own (see [MSDOS](/docs/bdman/cmd/external/msdos/)){% endif %}.

After you quit the game, the CD-ROM drive (drive E:) has the same discs as the [CD-ROM](/machines/demos/bd/cdrom/{{ include.hw }}/) demo, and {% if include.hw == "386" %}DOS programs on the discs run in V86 machines, too{% else %}since this machine runs in real mode, DOS programs on the discs can run, too{% endif %}.

{{ include.options }}

### **CONFIG.BD** from the BASIC-DOS Wolf3D Demo Diskette

```
{% include_relative CONFIG.BD %}
```
{% include listings.html %}
