---
layout: sheet
title: Configuring BASIC-DOS
permalink: /docs/bdman/cfg/
---

{% include header.html %}

### System Configuration

When BASIC-DOS starts, it automatically allocates enough memory for:

- Up to 20 open files at a time
- Up to 4 active sessions at a time
- 3 disk buffers (which hold recently used FAT, directory, and file sectors)

and it creates a single 80-column, 25-row console, running COMMAND.COM.

Those settings, along with others, can be changed through entries in a special file named **BDSYS** on your BASIC-DOS startup diskette.  Each entry is a line of the form *KEYWORD*=*value*.  Lines that don't begin with a recognized keyword (eg, lines beginning with REM) are ignored.

For example, if the following lines appear in **BDSYS**:

	FILES=30
	SESSIONS=8

then memory will be set aside for up to 30 simultaneous open files and up to 8 simultaneous active sessions.

The recognized keywords are:

- [AUX](#aux)
- [BUFFERS](#buffers)
- [CON](#con)
- [CPU](#cpu)
- [DEVICE](#device)
- [FILES](#files)
- [HOTKEY](#hotkey)
- [INCLUDE](#startup-menus)
- [LIBPATH](#libpath)
- [MEMSIZE](#memsize)
- [MENUDEFAULT](#startup-menus)
- [MENUITEM](#startup-menus)
- [PATHCHAR](#pathchar)
- [PRN](#prn)
- [RING](#ring)
- [SESSIONS](#sessions)
- [SHELL](#shell)
- [SKIP](#skip)
- [SUBMENU](#startup-menus)
- [SWITCHAR](#switchar)
- [SWITCHES](#switches)
- *name*$ (see [Variables](#variables))

One BDSYS can also hold several configurations, and offer a menu of them when BASIC-DOS starts (see [Startup Menus](#startup-menus)).

### AUX

> AUX=*device*

Sets the device that AUX refers to (eg, `AUX=COM2`, or with its settings, `AUX=COM2:1200,N,8,1`).  The default is COM1.  AUX isn't a driver, but a name for the device, which every session shares, along with its handle STDAUX (3).

AUX is opened after any [DEVICE](#device) drivers are loaded, so it can't be a port that a driver has claimed (eg, DEBUG.COM's port, or a serial mouse's).  If an AUX line's device can't be opened, a warning is displayed; then, as when there's no COM1, there's no AUX device: AUX can't be opened, and reading or writing STDAUX fails.

### BUFFERS

> BUFFERS=*n*

Sets the number of disk buffers, each of which holds one 512-byte sector of a FAT, a directory, or a file, so that recently used sectors don't have to be read again.  The default is 8, or 3 with 128K of memory or less, or 2 with 64K, and *n* can range from 2 to 32.  Each buffer beyond the first two uses 528 bytes of memory.  More buffers mainly help systems with multiple sessions (eg, sessions working in different directories).  The 64K default of 2 saves memory, but programs that read small amounts from two or more files at once (eg, COMP) become much slower; `BUFFERS=3` avoids that, for another 528 bytes.  For file data, only reads and writes of part of a sector use the buffers; whole sectors are transferred directly by the disk drivers.  A small write may not reach the disk until the file is closed, so close a program's files before turning the computer off.

### CON

> CON=VKD:*cols*,*rows*[,*border*[,*adapter*[,*focus*]]]  
> CON=COM*n*:*baud*,*parity*,*databits*,*stopbits*[,*options*]

Defines a console for a session: either a VKD console, which uses the video adapter and keyboard, or a COM console, which uses a serial port.  CON isn't a driver, but a name for the session's console, so a program that opens CON (or CON:) uses its session's console, whatever device it is.

A CON line defines the console of the session that the next [SHELL](#shell) line starts.  A SHELL line without a CON line before it (since the previous SHELL line) gets a full-screen console, as if `CON=VKD:80,25` had been specified, so CON lines are needed only for other consoles.  If several CON lines come before a SHELL line, the last one is used, and CON lines after the last SHELL line are ignored (unless there are no SHELL lines, in which case the last CON line is the console of the default SHELL).  If a console can't be opened (eg, its adapter or serial port doesn't exist, or a serial mouse is using the port), a warning is displayed (eg, `Warning: unable to open COM1:9600,N,8,1`), and startup continues: for the first SHELL line, `VKD:80,25` is used instead, and otherwise, that SHELL line is skipped.  To use a serial mouse's port for a console, connect the mouse to another port, or skip the mouse with [SKIP=MOUSE](#skip).

For a VKD console:

- *cols* and *rows* are the size of the console (16 to 80 columns and 4 to 25 rows)
- *border* is 1 to draw a border around the console, or 0 for none; a border uses the outermost rows and columns of the console
- *adapter* is 0 for the primary video adapter, 1 for a second adapter (eg, a machine with both an MDA and a CGA), or 2 for the adapter of the console that the session opening it is using (as [START](../cmd/system/#start) does, so that its new console is on the same monitor); it can also be named, as `MDA` or `CGA` (the color adapter, which can be an EGA or VGA), whichever of them is primary (eg, `CON=VKD:80,25,0,CGA`, as START's `/A:CGA` does)
- *focus* is 1 for the console to take the focus from the console that has it (the first console always gets the focus); when a console that took the focus closes, the focus goes back to the console it took it from (as for [START](../cmd/system/#start))

Consoles are positioned automatically, in the order of their CON lines.  Each adapter's first console starts at the top left corner of the screen, and each one after it starts below the previous one, or if the previous one reached the bottom of the screen, at the top of the screen, to its right.  A console that doesn't fit in the remaining space is made smaller to fit (but not below the minimum size, or the console isn't created).

Once a screen is full, the next console starts on another page of video memory (a CGA has 4, an MDA only 1), which is displayed whenever one of its consoles has the focus.  Once the adapter's pages are full, the next consoles go on virtual pages, each 4,000 bytes of system memory, up to 255 pages per adapter in all, so the number of consoles is limited only by memory and [SESSIONS](#sessions).  When a console on a virtual page gets the focus, its page trades places with the page on the screen, whose consoles move to the virtual page, and every console keeps running wherever its page is.  A console that starts a new page goes on the first page that no console is using, so the pages of closed consoles (eg, from [START](../cmd/system/#start)) are used again; so does a console whose position would be on a page that no console is using any more (eg, after a half-width console that START opened has closed, the next one starts at the left again).  A program on a virtual page that calls the video BIOS (INT 10h) directly to write characters writes them on the screen instead.

A COM console uses a serial port (eg, a terminal connected to COM1) for both input and output.  Its *options*, in any order, are:

- ANSI (the default) for a terminal that supports ANSI (VT100) cursor and erase sequences
- GENERIC for a terminal that supports only CR, LF, BACKSPACE, and TAB
- VT100, which is ANSI plus XON, auto-wrap, the VT100's own character attributes and line-drawing characters, and the VT100 key translations described below (eg, `CON=COM1:9600,N,8,1,VT100`)
- XON for XON/XOFF flow control: the terminal sends XOFF (CTRL-S) to stop output and XON (CTRL-Q) to resume it, and neither is ever treated as input (which a VT100 does when it falls behind, such as while smooth scrolling, so the VT100 type includes XON)
- RTS for RTS/CTS (hardware) flow control: RTS is raised to tell the terminal that BASIC-DOS is ready, and dropped whenever the port's input buffer is half full (so the terminal or modem stops sending until BASIC-DOS has read more of it), and output is held whenever the terminal drops CTS, resuming when CTS is raised again

A terminal is often still displaying text from before the system was started, so for the VT100 type, the driver clears the screen when the port is opened (as [CLS](../cmd/device/screen/#cls) would), and returns the terminal to 80 columns, with no character attributes and every row scrolling.  A VT100 also leaves auto-wrap off by default, so the driver turns it on then, and long lines wrap instead of being truncated at the last column.

A VT100 has no colors and no characters above 127, so for the VT100 type, [COLOR](../cmd/device/screen/#color) selects reverse video, underline, bold, and blink instead, and the PC's line-drawing characters (176-223, eg, `CHR$(196)`) are displayed with the VT100's special graphics characters: single and double lines are both drawn as single lines, and the shaded and solid blocks (176-178 and 219-223) as its checkerboard.  Other characters above 127 are displayed as whatever the terminal makes of them.

Every ANSI or VT100 terminal is assumed to have 24 rows and 80 columns (or for a VT100, 40 columns after [WIDTH 40](../cmd/device/screen/#width), which uses its double-width characters, or 132 columns after WIDTH 132, with 14 rows if the terminal reports that it has no Advanced Video Option); [LOCATE](../cmd/device/screen/#locate), [CLS](../cmd/device/screen/#cls), and [VIEW PRINT](../cmd/device/screen/#view-print) work there as they do on a video console, but the `SCREEN` function can't read characters back.  See [Serial Consoles](../../bdtech/dev/#serial-consoles) in the Technical Reference for a complete list of what BASIC's screen features do on a terminal, and which VT100 features BASIC-DOS uses.

The VT100 type also turns DELETE (7Fh) into BACKSPACE (08h), since on a VT100, DELETE is the key that erases the previous character, like the PC's BACKSPACE key; the VT100's BACK SPACE key (which is the same as **Ctrl-H**) does the same.  A VT100 has no key like the PC's DEL key, but **Ctrl-G** deletes the character at the cursor when [typing commands](../intro/#typing-commands).  And its cursor keys (which send ESC sequences) work like the PC's cursor keys, so an ESC on its own takes effect when the next key is pressed, and pressing ESC twice produces a single ESC.

Without XON, CTRL-S pauses output and any other key resumes it, except while a program is waiting for input, when CTRL-S is passed to the program.

An ANSI or VT100 terminal can have more than one console, although it shows only one at a time: [START](../cmd/system/#start), typed on a COM console, puts its new console on the same terminal, and **Ctrl-\\** (or the [HOTKEY](#hotkey) key) switches to the terminal's next console, whose screen is redrawn (which takes up to 2 seconds at 9600 baud).  A console that isn't being shown keeps running, and its output appears when you switch back to it.  With only one console on the terminal, **Ctrl-\\** is an ordinary key.

That requires a copy of each console's screen (about 2K of memory, and another 2K once the console uses [COLOR](../cmd/device/screen/#color)), so it's available only on a machine with more than 64K of memory, if at least 64K is free when the terminal's first console is opened, and its output buffer holds at least 96 characters (the default is 128); otherwise, START on that terminal fails (`Unable to load` *program*).  A screen is redrawn from what was written to it, so if a program sends the terminal its own escape sequences, the result may differ.

On any COM console, a BREAK (eg, from a VT100's BREAK key) works like **Ctrl-Break** and **Ctrl-Alt-Del** on a VKD console: it stops the current program, even one that never uses DOS (eg, an endless loop that CTRL-C can't stop).

Two consoles side by side, each 40 columns wide with a border:

	SESSIONS=4
	CON=VKD:40,25,1
	SHELL=BD\BIN\COMMAND.COM
	CON=VKD:40,25,1
	SHELL=BD\BIN\COMMAND.COM

Two full-screen consoles on a CGA, each on its own page:

	SHELL=BD\BIN\COMMAND.COM
	SHELL=BD\BIN\COMMAND.COM

The same lines on an MDA put the second console on a virtual page.

A machine with 64K of memory or less has only one VKD console (a second CON line's console can't be opened), since the driver doesn't keep its code for switching the focus or for virtual pages there.

### CPU

> CPU=8088
> CPU=80286
> CPU=80386

On an 80286 or later processor, BASIC-DOS runs in protected mode by default, and on an 80386 or later, it uses the 80386's features (see [Protected Mode](../../bdtech/mmu/#cpu)), unless there's a `CPU=80286` line, which limits it to the 80286's; `CPU=80386` is the same as no line.  Protected mode needs at least 256K of conventional memory (after any [MEMSIZE](#memsize) line), and any extended memory is a bonus; with less, or on an 8088 or 8086, BASIC-DOS runs in real mode.

`CPU=8088` runs BASIC-DOS in real mode, its most compatible mode (eg, MZ EXE files don't run in protected mode), and treats an 80286 or later processor as an 8088: the processor type is recorded as 8086/8088 (the actual type is still recorded too, so that DEBUG disassembles instructions as the processor runs them), extended memory isn't used, and the A20 address line stays disabled, so addresses wrap at 1Mb as they do on an 8088.  Pressing `R` at the boot message also selects real mode, and pressing `P` there overrides a `CPU=8088` line.

### DEVICE

> DEVICE=*filename* [*arguments*]

Loads an installable device driver, passing it any *arguments*.  DEVICE lines are processed in order, after the first console has been opened (so that any errors can be reported) and before any other consoles (and [AUX](#aux) and [PRN](#prn)) are opened.  If a driver can't be loaded, a warning is displayed (eg, `Warning: unable to find device DEBUG.COM`) and startup continues.  Pressing `V` at the boot message makes every driver that has a /V option ([E100.SYS](#e100), [NE2000.SYS](#ne2000), [RTL8139.SYS](#rtl8139), [SMB.SYS](#smb), and [VDISK.SYS](#vdisk)) act as if its line had /V, so that it displays what it found (or why it isn't loaded) without changing BDSYS; a [SWITCHES=/V](#switches) line does the same for the DEVICE lines after it.  Pressing `?` there does the same, and also steps through BDSYS before any of it is used: each line (except empty lines and REM lines) is displayed, followed by `? `, and pressing `N` skips the line, while any other key keeps it.  With a [startup menu](#startup-menus), the lines are those of the chosen configuration.

A block device driver's drives follow the others (eg, a RAM disk on a machine with drives A: through C: is D:), up to drive Z:.

BASIC-DOS includes several installable drivers.  Five are in the BD\\SYS directory: [VDISK.SYS](#vdisk), a RAM disk or disk image, [NE2000.SYS](#ne2000), [E100.SYS](#e100), and [RTL8139.SYS](#rtl8139), the drivers for NE2000, Intel PRO/100, and Realtek RTL8139 network adapters, and [SMB.SYS](#smb), a network drive.  [DEBUG.COM](../cmd/external/debug/), in BD\\BIN, is a debugger that runs on a terminal connected to a serial port; its argument is the port's settings, using the same format as a COM [CON](#con) (eg, `DEVICE=BD\BIN\DEBUG.COM COM2:9600,N,8,1`), and any switches after them are debugger commands.  The debugger claims the port, so no other program or console can open it.  See [Loading DEBUG as a Driver](../cmd/external/debug/#loading-debug-as-a-driver) for details.

Another driver, [TCP.SYS](#tcp) (the TCP/IP driver for `TCP:` connections), is also in BD\\SYS, where BASIC-DOS finds it the first time a program opens `TCP:`, so it needs a DEVICE= line only to change its settings.

#### VDISK.SYS {#vdisk}

> DEVICE=BD\\SYS\\VDISK.SYS [*size*] [*sectorsize*] [*entries*] [/E[:*max*]] [/V]  
> DEVICE=BD\\SYS\\VDISK.SYS *drive*:*file* [/R] [/V]

The first form makes a RAM disk (a *virtual disk*), as PC DOS's VDISK.SYS did: a drive whose files are kept in memory, so they're fast, and lost when the system is restarted.  Each VDISK line makes another drive, which is formatted (with a volume label of VDISK) when the system starts.  [MOUNT](../cmd/external/mount/) can give the drive a new disk (of either kind) later, or empty it.

- *size* is the disk's size in K.  It's reduced if there isn't that much memory: in conventional memory, at least 64K is left free.  Without a *size* (or any other arguments), the drive is empty, and using it is a `Not ready` error until MOUNT gives it a disk; PC DOS's VDISK made a 64K disk instead.
- *sectorsize* is accepted for compatibility, but sectors are always 512 bytes (PC DOS's default was 128).
- *entries* is the number of root directory entries (64 by default, 2-512), rounded up to fill a sector (16 entries).  A small disk may get fewer, so that it has room for files.
- `/E` puts the disk in extended memory, which needs an 80286 or later in protected mode, and *max* (1-8, or 8 by default) is accepted for compatibility (PC DOS's VDISK copied at most that many sectors at a time with interrupts disabled; BASIC-DOS copies with interrupts enabled).
- `/V` displays the disk's version, size, and drive when it's loaded (eg, `VDISK 2.15 2048K virtual disk D:`), followed by a blank line.

Only the numbers in the arguments count, in order, so words can describe them (eg, `DEVICE=BD\SYS\VDISK.SYS BUFFER=160 SECTOR=512 ENTRIES=32`), and any other switch is ignored.  If there isn't enough memory (or no drive letters are left), VDISK isn't installed, and with or without /V, it displays the same line, followed by `VDISK not installed - insufficient memory` and a blank line.  Each disk's memory is a memory block named VDISK (eg, in [DEBUG](../cmd/external/debug/)'s DM command). 

The second form makes a drive from a disk image: a file containing every sector of a disk, in order, such as an .IMG file made from a diskette.  The drive needs no memory for the disk itself, because its sectors are read from (and written to) the file on the hard disk, so changes to the drive are kept.  For example, `DEVICE=BD\SYS\VDISK.SYS C:\IMAGES\DISK1.IMG` makes the diskette in DISK1.IMG the next drive, and [LIST DRIVES](../cmd/system/#list) lists its type as `Image`.  [FORMAT](../cmd/external/format/#disk-images) makes new disk images, of any size up to 32767K.

- *drive*:*file* is the image's drive, path, and name; the drive letter is what distinguishes it from a RAM disk's arguments.  The file must be on a hard disk (not a diskette or a network drive), but DIR, COPY, and TYPE can read the files in an image anywhere (see [Disk Images](../cmd/external/archive/#disk-images)).
- `/R` makes the drive read-only, so that changing it is a `Write protect` error.  A file with the read-only [attribute](../cmd/external/attrib/) makes it read-only, too.
- `/V` displays the same line as for a RAM disk.

The image must have 512-byte sectors and a FAT12 or FAT16 volume that begins with its first sector (so not an image of a partitioned hard disk) and that's smaller than 32M.  160K and 320K images from DOS 1.x, which don't describe their format, work, too, but [CHKDSK](../cmd/external/chkdsk/) and [LABEL](../cmd/external/label/) can't use them.  If the file can't be found or used (or is in more than 93 pieces on the hard disk), a warning is displayed (eg, `Warning: unable to load image C:\IMAGES\DISK1.IMG`), and there's no drive.

While a drive uses it, the image is an open file (so it uses one of [FILES](#files)) that other programs can only read: it can't be deleted, renamed, or replaced, and programs that open files for writing, too (eg, [COMP](../cmd/external/comp/), or CHKDSK for the hard disk that the image is on), can't open it.

Each VDISK drive also uses about 1K of conventional memory for its driver and the drive's tables, whether or not it has a disk.  The BDSYS files on the release diskettes and the demo disks end with a block that gives a machine with at least 640K an empty VDISK drive for MOUNT (see [Conditions](#conditions)):

```
[COMMON:640K]
DEVICE=BD\SYS\VDISK.SYS
```


#### NE2000.SYS {#ne2000}

> DEVICE=BD\\SYS\\NE2000.SYS [*port*] [/P] [/V]

Loads the driver for a Novell NE2000 (or compatible) Ethernet adapter, whose *port* (in hexadecimal) is 300 unless one is given (eg, `DEVICE=BD\SYS\NE2000.SYS 320`).  If no adapter answers at that port, the driver isn't loaded (and nothing is displayed), so the same BDSYS works on machines with and without one.  With /V, the driver displays its version, port, and the adapter's address when it's loaded (eg, `NE2000 2.15 port 300h address 00:00:E8:50:43:4A`), followed by a blank line, which is the first thing to check on a real adapter: an address that's all zeros, all FFh, or different each time means the port is wrong or the adapter isn't working.  If the driver isn't loaded, /V displays why instead (eg, `NE2000 not installed - no adapter at 300h`, or `memory test failed at 300h`).  Any other argument is an error: the driver displays `NE2000 not installed - syntax error`, and isn't loaded.  The adapter can be in an 8-bit or a 16-bit slot (the driver uses word transfers if the adapter's memory works with them, and byte transfers otherwise), but an NE1000, which has half the memory, isn't supported (the driver isn't loaded).  The driver is a device named ETH:, but programs don't use it directly: [TCP.SYS](#tcp) finds it when it loads, and sends and receives its packets through the adapter instead of COM2.  The adapter receives the frames addressed to it, and broadcasts (which TCP.SYS needs for ARP and DHCP); with /P, it receives every frame on its network segment instead (promiscuous mode), including those addressed to other computers and to groups, for a program that reads frames through [`TCP::RAW`](../cmd/basic/#open) (TCP.SYS's own connections still ignore other computers' frames).  The driver doesn't use the adapter's interrupt, but on a real adapter, choose an IRQ that no other device uses (eg, not COM2's IRQ 3), since an adapter may drive its IRQ line even while its interrupts are off.  [NET STAT](../cmd/external/net/#stat) displays the adapter's counters, including frames received with CRC or alignment errors, frames it missed, and collisions, which point to a cabling problem.

#### E100.SYS {#e100}

> DEVICE=BD\\SYS\\E100.SYS [/P] [/V]

Loads the driver for an Intel EtherExpress PRO/100 Ethernet adapter (an 82557, 82558, or 82559, including the PRO/100+ and PRO/100 S, or an 82559ER or an ICH2's 82562), on an 80386 or later with a PCI bus.  The driver finds the adapter itself (on any of the first 16 PCI buses), so it has no *port* argument, and like [NE2000.SYS](#ne2000), if there's no adapter, the driver isn't loaded (and nothing is displayed), so the same BDSYS works on machines with and without one.  With /V, the driver displays its version, port, and the adapter's address when it's loaded (eg, `E100 2.15 port C000h address 00:A0:C9:50:43:4A`), followed by a blank line, or why it isn't loaded: `no adapter`, `insufficient memory` (the driver needs about 14K below 1Mb, for the adapter's frames), or `adapter not responding` (the adapter didn't finish its setup); any other argument is a syntax error.  With /P, the adapter receives every frame, as it does for [NE2000.SYS](#ne2000).  The adapter reads and writes that memory itself (it's a bus master), and the driver works in real mode and in protected mode.  It's a device named ETH:, which [TCP.SYS](#tcp) finds and uses the same way, and [NET STAT](../cmd/external/net/#stat) displays its counters.  The driver doesn't use the adapter's interrupt, and it uses the adapter's I/O ports, not its memory-mapped ones.

#### RTL8139.SYS {#rtl8139}

> DEVICE=BD\\SYS\\RTL8139.SYS [/P] [/V]

Loads the driver for a Realtek RTL8139 Ethernet adapter on an 80386 or later with a PCI bus.  Many inexpensive adapters use an RTL8139, including D-Link's DFE-530TX+ and DFE-538TX, the DFE-690TXD CardBus adapter, and SMC's 1211TX, and the driver recognizes all of those, and any with Realtek's own IDs.  (D-Link's DFE-530TX, without the +, is a different adapter, which isn't supported.)  Like [E100.SYS](#e100), the driver finds the adapter itself (on any of the first 16 PCI buses), so it has no *port* argument, and if there's no adapter, it isn't loaded (and nothing is displayed).  With /V, the driver displays its version, port, and the adapter's address when it's loaded (eg, `RTL8139 2.18 port D000h address 00:50:BA:50:43:4A`), followed by a blank line, or why it isn't loaded: `no adapter`, `insufficient memory` (the driver needs about 11K below 1Mb, for the adapter's frames), or `adapter not responding` (the adapter's reset didn't finish); any other argument is a syntax error.  With /P, the adapter receives every frame, as it does for [NE2000.SYS](#ne2000).  The driver works in real mode and in protected mode, and it doesn't use the adapter's interrupt.  It's a device named ETH:, which [TCP.SYS](#tcp) finds and uses the same way, and [NET STAT](../cmd/external/net/#stat) displays its counters.  Load only one network adapter's driver.

#### TCP.SYS {#tcp}

> DEVICE=BD\\SYS\\TCP.SYS [*settings*] [/I:*address*[/*bits*]] [/G:*address*] [/D:*address*]

Loads TCP.SYS, the TCP/IP driver for `TCP:` connections (see [FETCH](../cmd/external/fetch/#the-network)), at startup.  BASIC-DOS also loads it the first time a program opens `TCP:` (with no arguments), so a DEVICE= line is needed only to give it arguments:

- *settings* are a serial port's settings (eg, `COM1:9600,N,8,1`), for the port that the driver uses when there's no network adapter (COM2 at 115200 baud by default), unless a program names another port (eg, [FETCH /C:COM1](../cmd/external/fetch/#modems)).  It claims the port only while a connection is open, dialing the network first if a modem answers.
- `/I:` gives the PC's IP address, and optionally the network's prefix length in *bits*, from 1 to 32 (24 by default, which is a mask of 255.255.255.0; eg, `/I:192.168.1.50/24`).
- `/G:` gives the gateway's (router's) address, and `/D:` the name server's.

If NE2000.SYS, E100.SYS, or RTL8139.SYS was loaded first, TCP.SYS uses the adapter instead of a serial port, and unless `/I:` gives the PC's address, the first connection gets the address, mask, gateway, and name server from the network's DHCP server (keeping any that `/G:` or `/D:` gave), and keeps them until the system restarts (it doesn't renew them).  With `/I:`, or without an adapter, any address that isn't given is the PCjs network gateway's: the PC is 10.0.2.15 (with a mask of 255.255.255.0), the gateway is 10.0.2.2, and the name server is 10.0.2.3.  For example, on a home network whose router is 192.168.1.1:

    DEVICE=BD\SYS\NE2000.SYS
    DEVICE=BD\SYS\TCP.SYS /I:192.168.1.50 /G:192.168.1.1 /D:192.168.1.1

Any other argument (eg, another switch, or an address that isn't 4 numbers from 0 to 255) is an error: the driver displays `TCP not installed - syntax error`, and isn't loaded.

TCP.SYS answers ICMP echo requests (pings) to its address while a program is using the network (eg, [PING](../cmd/external/ping/), or a connection's READ), and [NET STAT](../cmd/external/net/#stat) displays its addresses and counters.

#### SMB.SYS {#smb}

> DEVICE=BD\\SYS\\SMB.SYS [/N] [/V]

Adds a network drive: a drive whose files are a shared directory on a server, which [NET USE](../cmd/external/net/) connects it to (eg, `NET USE D: \\BASICDOS.COM\WORK`).  The drive is the next one (eg, D: on a machine with drives A: through C:), and it isn't ready until it's connected.  With /V, SMB.SYS displays its version and drive when it's loaded (eg, `SMB 2.15 network drive D:`), followed by a blank line; without /V, it displays nothing, unless no drive letters are left, in which case it isn't installed, and with or without /V, it displays the same line, followed by `SMB not installed - no drive available` and a blank line.  The drive reaches its server through the TCP driver (see [FETCH](../cmd/external/fetch/#the-network)), which NET USE loads if it isn't loaded already, and the server must speak the SMB protocol's original "core" dialect, as the BASIC-DOS network's gateway does (see [SMB Server](../cmd/external/net/#smb-server)).

With `/N` (eg, `DEVICE=BD\SYS\SMB.SYS /N`), connections use NetBIOS over TCP/IP, as servers did before Windows 2000 (eg, Windows 95, Windows NT 4.0, and OS/2): a NetBIOS session on port 139, instead of port 445.  A *host* without a dot (eg, `\\SERVER\WORK`) is then the server's NetBIOS name (its computer name, up to 15 characters), which SMB.SYS finds by asking every machine on the PC's own network, so it needs no name server.  A *host* with a dot is a host name or an address, as it is without `/N`, but then the server must accept a session for `*SMBSERVER`, which older ones (eg, Windows 95) don't, so use their NetBIOS names.  NET USE can also give a server a user name and password (see [Passwords](../cmd/external/net/#passwords)).

### FILES

> FILES=*n*

Sets the maximum number of files (and devices) that can be open at once, across all sessions.  The default is 20 (or 8, on a machine with 128K of memory or less, and 6 with 64K), and *n* can range from 6 to 254.

Each session's console counts as an open device, and a program that needs more files than are available may report a missing file instead (eg, MASM's `Include file ... not found`).

### HOTKEY

> HOTKEY=^*char*

Sets the key that switches the focus to the next console, for every console: a caret followed by a character, which together name a control character (eg, `HOTKEY=^T` for **Ctrl-T**, or `HOTKEY=^\` for **Ctrl-\\**).  Any other setting is ignored.  That key then never reaches a program, so choose one that nothing else needs (eg, not `^C`, `^S`, or `^M`, which is ENTER).

Without a HOTKEY line, each kind of console has its own key: **Shift-Tab** on the keyboard (VKD consoles), and **Ctrl-\\** on a terminal (COM consoles), since a terminal's TAB key sends the same character with or without SHIFT.  With one, **Shift-Tab** is an ordinary key again.

HOTKEY doesn't change the key that returns to the [session manager](../intro/#session-manager), which is always **Ctrl-Esc** on the keyboard and **Ctrl-]** on a terminal.

### LIBPATH

> LIBPATH=*path*

Names the directory that holds libraries (DLL files), which protected-mode EXE programs can import functions from (eg, `LIBPATH=C:\LIB`); BASIC-DOS loads a library along with any program that needs it.  The path can be up to 31 characters, and it's a single directory, not a list.  Without a LIBPATH line, libraries are in **BD\\DLL** on the system drive (the drive that BASIC-DOS started from).  If there's more than one LIBPATH line, the last one counts, so a [startup menu](#startup-menus) block can replace an earlier line, as it can a [variable](#variables).  The [BASIC-DOS Release](/disks/release/) Disk 1 has no libraries (they're on Disk 2), so to use them from there, add `LIBPATH=B:\BD\DLL` to its BDSYS; its "Use hard disk" item sets `LIBPATH=C:\BD\DLL`.  In real mode, where programs can't import from libraries, the line has no effect.

### MEMSIZE

> MEMSIZE=*n*

Limits the memory that BASIC-DOS uses to *n* kilobytes (16-640), assuming the machine has at least that much memory; the CPU driver lowers the BIOS's memory size (which INT 12h reports) to *n*, and leaves the rest unused.  This is mainly used for testing BASIC-DOS with different amounts of memory; it doesn't reserve memory for individual sessions, since all sessions share the same memory.

### PRN

> PRN=*device*

Sets the device that PRN refers to (eg, `PRN=LPT2`, or a serial printer, `PRN=COM2:1200,N,8,1`), which [LPRINT](../cmd/device/screen/#lprint) and [LLIST](../cmd/system/#llist) print on.  The default is LPT1.  PRN isn't a driver, but a name for the device, which every session shares, along with its handle STDPRN (4).

PRN is opened after any [DEVICE](#device) drivers are loaded, so it can't be a port that a driver has claimed.  If a PRN line's device can't be opened, a warning is displayed; then, as when there's no LPT1, there's no PRN device: PRN can't be opened, and writing to STDPRN (including LPRINT and LLIST) fails.

### RING

> RING=0

In protected mode (see [CPU](#cpu)), BASIC-DOS runs COMMAND.COM, every BASIC program, and every program they run (COM and EXE files alike) at ring 3, the processor's least privileged level, rather than at ring 0 with BASIC-DOS itself, so that a program can't write to memory that isn't its own (including another session's), or use privileged instructions (eg, IN, OUT, CLI, and STI) or BIOS interrupts; a program that tries is ended with a `CPU fault` message, as an error such as a divide by zero ends it.  RING=0 runs them all at ring 0 instead.  In real mode, everything runs at ring 0, and the line has no effect.

A program's interrupt handlers (eg, an INT 21h hook that passes the calls it doesn't handle on to DOS) run at ring 3, too, for the interrupts that programs in its own session issue, but not for those that BASIC-DOS, its drivers, or the ROM BIOS issue, so some programs don't work at ring 3 yet, and need RING=0: programs that hook such an interrupt (eg, the BIOS disk interrupt, or the timer tick), and programs that call CPU or the ROM BIOS disk functions directly.  DEBUG.COM run as a program works at ring 3, with fewer commands than at ring 0 (see [DEBUG](../cmd/external/debug/#ring-3)), and its driver can debug ring 3 programs.  Programs with their own CTRL-C or critical error handlers work, since those handlers run at ring 3, too.

### SESSIONS

> SESSIONS=*n*

Sets the maximum number of sessions that can be active at once; *n* can range from 1 to 32.  The default is the number of consoles (the number of [SHELL](#shell) lines, or 1 if there aren't any), plus 4 so that pipelines can have up to 4 filters at once (or 1 with 64K of memory), unless the PIPE driver isn't loaded (see [SKIP](#skip)), plus 4 more with more than 256K of memory (eg, for [START](../cmd/system/#start)).  Each session costs only about 80 bytes of the kernel's memory (plus 1K at ring 3).

Sessions are used not only by consoles, but also by [pipes](../intro/#redirection-and-pipes): every command after the first in a pipeline runs in its own session.  So if you set SESSIONS yourself, it should exceed the number of consoles by at least the number of filters you want to run at once.  With 64K of memory or less, the default is also the limit (eg, `SESSIONS=3` with one console gets 2), since unused sessions would only take memory that BASIC programs could use.

### SHELL

> SHELL=*program* [*command*[:*command*]...]

Specifies the program to run in the next session, along with any startup commands.  Each SHELL line starts a session, with a console of its own (see [CON](#con)); the number of SHELL lines can't exceed [SESSIONS](#sessions).  If there are no SHELL lines, `\BD\BIN\COMMAND.COM` is run in the first session.  A session starts on the drive specified by its *program* (eg, `SHELL=C:/BD/BIN/COMMAND.COM` starts on drive C:), or else on the boot drive.

BASIC-DOS doesn't automatically run an AUTOEXEC.BAT file, so a session's startup commands must be specified on its SHELL line, separated by colons.  Every BASIC-DOS disk's BDSYS also sets [PATH$](../cmd/basic/func/#path) before its SHELL lines, so that every session can find the programs in the BD\\BIN and BD\\BAS directories (eg, on a hard disk):

	PATH$="C:\BD\BIN;C:\BD\BAS"
	SHELL=BD\BIN\COMMAND.COM COLOR 7,1:AUTOEXEC.BAT

Lines that set [variables](#variables) (eg, PATH$) set them in the sessions of the SHELL lines that follow them, without adding to their command tails, and PATH$ can also give their programs a drive: a *program* with no drive gets the drive that PATH$ starts with, and its path character if PATH$ has one there (eg, `PATH$="C:\BD\BIN"` makes `SHELL=BD\BIN\COMMAND.COM` run C:\COMMAND.COM).

Everything after the *program* name becomes the program's command tail, which can't exceed 126 characters; a longer SHELL line isn't run (its session reports "SHELL line too long", followed by the start of the line), so put longer startup sequences in a batch file.

### SKIP

> SKIP=*device*[,*device*]...

Lists built-in device drivers that should not be loaded, using their exact device names (eg, `SKIP=VKD,FPU`); there can be more than one SKIP line.  A skipped driver is never initialized, and its memory is reclaimed.  Skipping COM1 also skips the other COM ports, since their drivers use its code (as does a COM1 that the BIOS didn't find), and likewise for LPT1 and the other LPT ports.  The CPU driver, which manages memory, can't be skipped.

For example, a configuration that uses only serial consoles doesn't need the VKD driver, and skipping the FPU driver disables floating-point support (so variables default to integers, and `/` and `^` become integer operations).  On a machine with 64K of memory or less, the FPU driver unloads itself, as if it had been skipped.  So are the COM and LPT drivers, unless BDSYS names one of their ports (eg, `CON=COM1:9600,N,8,1`, `AUX=COM1`, or `PRN=LPT1`), since the COM driver alone would leave too little memory for COMMAND.COM; naming any COM port keeps all of them (and likewise for LPT ports).  Skipping the MOUSE driver avoids the time it takes to look for a PS/2 or serial mouse at boot.

### PATHCHAR

> PATHCHAR=*char*

Changes the character that separates directory names in paths from `\` (the default, as in PC DOS) to `/` (eg, `PATHCHAR=/`, so that `CD /BD` is used instead of `CD \BD`).  Only `\` and `/` are allowed; any other character is ignored.  Either way, DOS functions accept both characters in the paths that programs give them, as PC DOS does (eg, MS Library's `C:\MSLIB/BOOKVIRT.MEM`); it's commands that use the path character, since the other one may be the switch character.

Since the path character can't also be the switch character (which introduces command options), `PATHCHAR=/` also changes the switch character from `/` (the default, as in PC DOS) to `-` (eg, `TIME -P` instead of `TIME /P`).  Both characters remain fixed after boot.

### SWITCHAR

> SWITCHAR=*char*

Changes the character that introduces command options (switches) from `/` (the default, as in PC DOS) to `-` (eg, `SWITCHAR=-`, so that `TIME -P` is used instead of `TIME /P`).  Only `-` and `/` are allowed; any other character is ignored.  Pressing `-` at the boot message has the same effect as `SWITCHAR=-`.  The switch character remains fixed after boot.

The switch character can't also be the path character (see [PATHCHAR](#pathchar)), so if it is (eg, `SWITCHAR=/` with `PATHCHAR=/`), a warning is displayed at boot, and the switch character is left unchanged.

A `-` begins a switch only at the start of an argument, so that it can also appear inside arguments (eg, `TYPE MY-FILE.TXT`).

### SWITCHES

> SWITCHES=/V

Makes every driver that has a /V option act as if its line had /V, like pressing `V` at the boot message, but only for the [DEVICE](#device) lines after the SWITCHES line.  So in a [startup menu](#startup-menus) block, it applies only when that block is chosen:

	[NET]
	SWITCHES=/V
	DEVICE=BD\SYS\NE2000.SYS
	DEVICE=BD\SYS\SMB.SYS

The `/` must be the switch character (eg, `SWITCHES=-V` with [SWITCHAR=-](#switchar)).  `/V` is the only switch; anything else is ignored.

### Variables

> *name*$=*value*

Sets a string variable in the sessions of the SHELL lines that follow it.  The setting goes in the environment of each SHELL line's *program*, without the `$` and the quotes (eg, `PATH$="A:\BD\BIN"` becomes `PATH=A:\BD\BIN`), so it takes no room in the line's command tail, and [COMMAND.COM](../cmd/external/command/#startup-commands) sets the variable before running its startup commands.  For example, after `PATH$="A:\BD\BIN"`, the line `SHELL=BD\BIN\COMMAND.COM DIR` runs A:COMMAND.COM, which sets PATH$ and then runs DIR.  If PATH$ is a string that starts with a drive (as it does here), a SHELL line whose *program* has no drive gets that drive, so its session starts there.  Setting a variable again replaces its setting for the SHELL lines after it, and up to 16 variables can be set.  With too little memory for all of COMMAND.COM (eg, 64K), only PATH$ is set.

With [startup menus](#startup-menus), a chosen block can change a variable for the configuration's SHELL lines, as long as the block comes before them in the file; the [BASIC-DOS Release](/disks/release/) diskette's "Use hard disk" item, for example, sets PATH$ to directories on drive C:, so that every SHELL line runs C:COMMAND.COM, with PATH$ on drive C:.

### Startup Menus

> [*name*[:*conditions*]]  
> MENUITEM=*name*[,*text*]  
> SUBMENU=*name*[,*text*]  
> MENUDEFAULT=*name*[,*seconds*]  
> INCLUDE=*name*

As with MS-DOS 6.0's MultiConfig, a BDSYS can be divided into blocks, each starting with a line that has the block's name in brackets (eg, `[D40]`) and ending at the next block or the end of the file.  When BASIC-DOS starts, it displays a menu of the items in the [MENU] block, and then uses only these lines, in the order they appear in the file:

- the lines before the first block
- every [COMMON] block
- the block of the item chosen from the menu, and the block of each SUBMENU item chosen on the way to it

An INCLUDE line in any of them is replaced by the lines of the block it names, so configurations can share lines.  A block can be included any number of times (eg, to repeat a CON and SHELL pair for each of several consoles), but not within itself, even through another block; an INCLUDE line like that is ignored, as is one that names a block that doesn't exist.  Without a [MENU] block, only the lines before the first block and the [COMMON] blocks are used.

Each MENUITEM line in the [MENU] block adds an item that displays *text* (or the block's *name*, if there's no *text*), and each SUBMENU line adds an item whose block is another menu, with MENUITEM, SUBMENU, and MENUDEFAULT lines of its own; an INCLUDE line in a menu block adds the items of the block it names, so menus can share items.  A menu can have up to 9 items, and one with only 1 item (eg, because the machine meets the conditions of only one item's block) chooses it without being displayed.  To choose one, type its number and press **Enter**.  MENUDEFAULT makes its item the initial choice (otherwise, it's the first item), and with *seconds* (0 to 99), that item is chosen if no key is pressed in that many seconds; the menu displays the time remaining, and pressing any key stops the countdown.  Menu lines are never passed on to the rest of BASIC-DOS, so a SUBMENU item's block can also hold lines for the configurations chosen through it (eg, `CPU=8088` in a "Real mode" menu).

Block names must match exactly, including case (so `[common]` isn't a [COMMON] block), and can't contain spaces or any of `]`, `,`, `:`, or `+`.  The menu is displayed with the ROM BIOS, before any drivers are loaded, so it appears on the video adapter's screen, even when the chosen configuration's consoles are on serial ports, and its keys can be typed at the keyboard; on a machine without a video adapter (see `VIDEO` below), it appears on a terminal connected to COM1 instead, at 9600 baud with no parity, 8 data bits, and 1 stop bit, and its keys can be typed at either one.

#### Conditions

A block's name can be followed by a colon and a list of conditions, separated by commas, at least one of which must be met for the block to be used (eg, `[D40:CGA,EGA,VGA]`); a condition can combine keywords with plus signs, all of which must be met (eg, `[DUAL:MDA+CGA]` for both an MDA and a CGA, or `[TERM2:COM1+COM2]` for two serial ports).  A block whose conditions aren't met is ignored, as if it weren't there: a menu doesn't display an item for it, and INCLUDE doesn't find it.  Blocks can therefore share a name, and the first whose conditions are met is used (eg, `[MENU:286]` followed by `[MENU]` gives an 80286 or later one menu, and other machines another).  The keywords are:

| Keyword | Met if the machine has |
|---------|------------------------|
| MDA | a Monochrome Display Adapter |
| CGA | a Color Graphics Adapter |
| EGA | an Enhanced Graphics Adapter |
| VGA | a VGA |
| VIDEO | any of those adapters |
| COM1, COM2, COM3, COM4 | that serial port |
| LPT1, LPT2, LPT3 | that parallel port |
| HD | a hard disk (that the ROM BIOS reports) |
| 286 | an 80286 or later processor |
| 386 | an 80386 or later processor |
| *n*K | at least *n*K of conventional memory (eg, 256K or 640K) |
| *n*M | at least *n*Mb of extended memory (eg, 1M) |

Any other keyword is never met.  COM3 and COM4 are met by a port at 3E8h or 2E8h, too, as the COM driver finds them, since IBM's ROM BIOS records only COM1 and COM2.  An EGA or VGA counts only as itself, so a machine with a VGA and an MDA meets VGA and MDA, but not CGA.  Memory is what the ROM BIOS reports, before any [MEMSIZE](#memsize) line.

For example, this BDSYS offers two of the [Demos](/machines/demos/) configurations, and after 10 seconds, starts the first, with PATH$ set (see [Variables](#variables)) for every SHELL line:

	PATH$="A:\BD\BIN;B:\BD\BAS"

	[MENU]
	MENUITEM=S80,One 80-column console
	MENUITEM=D40,Two 40-column consoles
	MENUDEFAULT=S80,10

	[S80]
	SHELL=BD\BIN\COMMAND.COM

	[D40]
	CON=VKD:40,25,1
	SHELL=BD\BIN\COMMAND.COM
	CON=VKD:40,25,1
	SHELL=BD\BIN\COMMAND.COM

Changing `[D40]` to `[D40:128K]` offers the second configuration only on a machine with at least 128K of memory (since a machine with 64K has only one video console), and on a 64K machine, the menu then has only one item, so BASIC-DOS starts that configuration without displaying the menu.  The [BASIC-DOS Release](/disks/release/) diskette's BDSYS is a larger example: with a hard disk, it first offers the diskette or the hard disk (see [Variables](#variables)), and on an 80286 or later, real or protected mode, and then a console layout, networking, and a debugger, in turn, each SUBMENU item's block including the next menu.

#### MS-DOS 6 Features Not Supported

These parts of MS-DOS 6's MultiConfig aren't supported (unrecognized lines are ignored, as always):

- **MENUCOLOR** lines: the menu uses the screen's normal colors.
- **NUMLOCK** lines, which turn NUM LOCK on or off.
- **SET** lines: use [variables](#variables) (eg, `PATH$="A:\"`) instead, which a block can set for the SHELL lines that follow it.
- The **CONFIG** environment variable, which MS-DOS sets to the chosen block's name (eg, for `GOTO %CONFIG%` in AUTOEXEC.BAT): each block's SHELL lines can run their own startup commands instead.
- `?` after a keyword (eg, `DEVICE?=`), which asks whether to carry out that line.
- The **F5** and **F8** keys, which skip BDSYS or confirm each line, and the SWITCHES line that controls them.
- The arrow keys: type an item's number instead (and then press **Enter**).
- Ignoring case in block names: names must match exactly, so `[menu]` isn't the [MENU] block, and `[common]` isn't a [COMMON] block.

A MENUDEFAULT time of 0 seconds also works differently: MS-DOS chooses the default without displaying the menu, while BASIC-DOS displays the menu briefly and then chooses the default.

#### Features Beyond MS-DOS 6

These parts of BASIC-DOS's startup menus aren't in MS-DOS 6:

- Blocks can have [conditions](#conditions), so a menu displays only the items that the machine's hardware supports.
- Blocks can share a name, and the first whose conditions are met is used (eg, a different [MENU] block for each kind of machine).
- A menu with only one item (eg, because the machine meets the conditions of only one item's block) chooses that item without being displayed.
- A menu block can have INCLUDE lines, so menus can share items.
- A SUBMENU item's block can also hold configuration lines, which are used by every configuration chosen through that submenu.
- On a machine without a video adapter, the menu appears on a terminal connected to COM1.
- MENUDEFAULT allows up to 99 seconds (MS-DOS allows up to 90).

### Sample Configuration

This BDSYS runs a single console on a terminal connected to COM1, without loading the VKD driver:

	REM Demonstration of a single-console configuration
	SKIP=VKD
	SESSIONS=3
	CON=COM1:9600,N,8,1
	SHELL=BD\BIN\COMMAND.COM AUTOEXEC.BAT

The Terminal Only demo uses a similar configuration on a 64K [IBM PC](/machines/demos/bd/term/pc/) with no video adapter, where a VT100 on COM1 is the only console, and on a 640K [IBM PC XT](/machines/demos/bd/term/xt/), whose shell starts on its 20Mb hard disk.

{% include footer.html prev="BASIC-DOS Programming:../lang/" next="Technical Reference:/docs/bdtech/" %}
