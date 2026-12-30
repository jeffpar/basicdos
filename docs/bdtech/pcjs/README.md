---
layout: sheet
manual: BASIC-DOS Technical Reference
title: Running in PCjs
permalink: /docs/bdtech/pcjs/
---

{% include header.html %}

BASIC-DOS runs on real IBM PCs and compatibles, but most people run it in PCjs, in a browser or with pc.js.  This page lists every way that BASIC-DOS (or a program running on it) and PCjs work together beyond emulating the hardware.  Every one of them is optional: without PCjs, BASIC-DOS behaves as it does on real hardware.

The PCjs side of each is in the pcjs repository (machines/pcx86/modules/v2 for the emulator, machines/pcx86/modules/v3 for disk images, and tools/pc for pc.js), which BASIC-DOS's repository mirrors (see [Conventions](#conventions)).

### At a Glance {#glance}

| Interface | Direction | BASIC-DOS | PCjs |
|-----------|-----------|-----------|------|
| [Date and time](#clock) | PCjs supplies data at boot | ddclk_init (clkdev.asm), INT_CLKDATA (pcjs.inc) | ChipSet.setBDClock (chipset.js) |
| [Disk requests](#requests) | Program asks PCjs | INT 21h AX = PCJS_REQ or PCJS_REPLY (pcjs.inc): COMMAND's `LOAD drive:` (loadDisk, editcmd.asm), a DOS statement (eg, in CDTESTS.BAS); call_dos (v86dos.asm) | FDC.intDOS (fdc.js), HDC.mountNamedDisc (hdc.js), DiskMenu.searchDisks (diskmenu.js) |
| [Disk indexes](#indexes) | PCjs searches files on disks | | disks/indexes (tools/misc/diskindex.js), DiskMenu.getFiles (diskmenu.js) |
| [Typed input](#autotype) | PCjs watches | DOS_UTL_EDITLN (INT 2Bh AH = 25h) | KeyboardX86.intDOS (keyboard.js) |
| [Mouse pointer](#mouse) | PCjs reacts to hardware | MOUSE driver (INT 33h function 1Fh) | Mouse.releaseAll (mouse.js) |
| [Memory arena](#debugger) | PCjs Debugger reads memory | CPU_ARENA, DD_LIST (bios.inc) | DebuggerX86.dumpArena (debugger.js) |
| [Disk images](#disks) | PCjs reads and writes disks | boot sector, BPB (disk.inc), MBR (hdddev.asm) | DiskInfo (diskinfo.js), HDC (hdc.js), pcjs.mbr |
| [Claude gateway](#claude) | Program talks to the host over COM2 | CLAUDE.BAS | assets/js/claude-gateway.js, tools/claude/gateway.js |
| [Network gateway](#net) | Driver talks to the host over COM2, an NE2000, an E100, or an RTL8139 | TCP.SYS (tcp.asm), SMB.SYS (smb.asm), FETCH.BAS, WEB.BAS, NET.BAS | assets/js/net-gateway.js, assets/js/net-smb.js, tools/net/gateway.js, tools/cdproxy/worker.js |
| [Modem](#modem) | Program dials the host on COM2 | CLAUDE.BAS, TCP.SYS (link_up), TERM.BAS | Modem (modem.js), SerialPort.addNumber and addHost (serial.js), assets/js/serial-line.js, _includes/modem.html, tools/cdproxy (TCP relay) |
| [NE2000](#ne2000) | Driver talks to the host over Ethernet | NE2000.SYS (ne2000.asm), TCP.SYS (eth_poll), eth.inc | NE2000 (ne2000.js), connectNIC (net-gateway.js) |
| [E100](#e100) | Driver finds a PCI adapter, which reads and writes the PC's memory | E100.SYS (e100.asm, e100.inc), eth.inc | PCI (pci.js), E100 (e100.js), connectNIC (net-gateway.js) |
| [RTL8139](#rtl8139) | Driver finds another PCI adapter | RTL8139.SYS (rtl8139.asm, rtl8139.inc), eth.inc | PCI (pci.js), RTL8139 (rtl8139.js), connectNIC (net-gateway.js) |
| [pc.js](#pcjs-tool) | pc.js builds disks and runs tests | --sys=bd entry (pc.json5) | pc.js |

### Date and Time {#clock}

A PC or PC XT has no real-time clock, so DOS normally asks for the date and time at startup.  In PCjs, those machines (models before the 5170) watch for an INT 13h function 02h read into 0:7C00h, and when it returns with carry clear and the sector is a BASIC-DOS boot sector (its system file names, `BDIO    SYSBDOS    SYS`, or `BDIO    COMBDSYS   COM` in BASIC-DOS 2.35 and 2.35A, or `BASDEV  COMBASDOS  COM` before that, follow the BPB at offset 2Bh), PCjs stores the host's date and time in vectors 58h-5Bh:

| Address | Contents |
|---------|----------|
| 0:160h | "PCJS" (PCJS_SIG1 = 4350h, PCJS_SIG2 = 534Ah) |
| 0:164h | Day (1-31) and month (1-12), one byte each |
| 0:166h | Year (word) |
| 0:168h | Ticks since midnight (dword; 1800B0h ticks per day) |
| 0:16Ch | The BIOS tick count when they were saved (dword, from TIMER_LOW and TIMER_HIGH) |

When CLOCK initializes, it adds the ticks since then (the BIOS tick count less the saved one) to the saved time, and uses the result, unless:

- a letter was pressed at the boot message (BOOT_KEY >= 'A'; `-` still sets the switch character without discarding them), which is how a user asks to be prompted;
- the result is within 10 seconds of midnight, so the timer interrupt can't advance the date before DOS loads; or
- CLOCK is initializing in protected mode, where DDINT_GETVEC returns 0:0 for vectors that aren't the ROM's.

Either a real-time clock's date or PCjs's makes IOCTL_CLOCK (see [CLOCK](../dev/#clock)) and DOS_UTL_GETDATE with AL = 1 (see [Utility Functions](../util/)) return 1, and COMMAND.COM then skips the startup prompts.  Nothing else in BASIC-DOS reads these vectors, and they aren't cleared.

### Disk Requests {#requests}

A program can ask PCjs to put a disk in a drive, as if the user had chosen it from the page's drive list, with an INT 21h function that DOS doesn't have (its equates are in pcjs.inc):

| Register | Value |
|----------|-------|
| AX | 7F00h (PCJS_REQ), or 7F01h (PCJS_REPLY) for a reply |
| BX:CX | "PCJS" (BX = PCJS_SIG1 = 4350h, CX = PCJS_SIG2 = 534Ah) |
| DS:DX | the request: a string of up to 255 characters, ending with a null or a CR |
| ES:DI | PCJS_REPLY only: a buffer for the reply |
| SI | PCJS_REPLY only: the buffer's size |

COMMAND's `LOAD drive: [disk]` (see [LOAD](../../bdman/cmd/disk/#load)) makes a PCJS_REPLY request of `LOAD` and its arguments, displays the reply, and reports any error; it's loadDisk in editcmd.asm, outside COMMAND's core, which cmdLoad reaches through genUpper when LOAD's argument is just a drive.  In BASIC, the DOS statement can also make a request (without a reply); eg:

	DOS &H7F00, &H4350, &H534A, "LOAD D: PC-SIG Library CD-ROM 8th Edition (April 1990)"

The only request is `LOAD drive: [disk]`.  Drives A: and B: (and any other diskette drives) belong to the FDC component; any other letter is matched against the drives of other controllers (eg, a CD-ROM drive, whose letter is the one after the hard disks; see HDC.getDriveLetter()).  The *disk* is found in the drive's lists (the drop-down menus' lists, all of which PCjs fetches if it has to; see DiskMenu.searchDisks()):

- Without a *disk*, the reply is the name of the drive's current disk (or `None`).
- A number picks that disk from the drive's last list of matches.
- `None` removes the disk, and a *disk* containing `/` is a path or URL.
- A disk whose name matches exactly (in any case) is loaded.
- Otherwise, every word must appear in a disk's name, in any order (a quoted phrase is one word).  A word with a wildcard (`*` or `?`), or that looks like an 8.3 file name with a letter (eg, `ADVENT.EXE`, but not `2.00`), is a file word instead: PCjs looks for disks with a matching file in the list's [disk index](#indexes), and the other words must appear in those disks' names.  If no disk has the file, the file words are treated as ordinary words.

PCjs handles the interrupt itself, and DOS never sees it:

- While PCjs is still looking for the disk (eg, fetching a disk list or index) or loading it, it backs IP up to the INT, so the program executes it again; interrupts are taken in between, so other sessions keep running.
- If one disk matched and was loaded (or removed), or the request had no *disk*, carry is clear and AX = 0, and a reply describes the disk: its name alone for a request with no *disk*, or `Loaded "name" in X:` (followed for a file search by the file's path and date) or `Removed the disk in X:`.
- If several disks matched, none is loaded, carry is clear, and AX = their number; a reply lists them, numbered, as many as fit (followed by "and *n* more" if some didn't), and then how to load one (`Use "LOAD [drive] [number]" to load one of the numbered disks above`), and they become the drive's list for a later `LOAD drive: n`.
- If no disk matched or it couldn't be loaded, carry is set and AX = 2 (ERR_NOFILE), which the DOS statement reports as BASIC error 53; if there's no such drive, AX = 15 (ERR_BADDRIVE), error 77.

A reply is a null-terminated string of lines, each ending with CR LF, cut to fit the buffer (SI includes the null), with any character above 7Eh replaced by `?`.  Without PCjs, or for any request that isn't a LOAD (or that lacks the signature), the INT goes to DOS, which fails function 7Fh with ERR_INVALID (BASIC's "Illegal function call"; COMMAND's LOAD reports "Unable to load X").  So a program can't tell "no PCjs" from "a request this PCjs doesn't understand".

PCjs sees the request only when an INT 21h instruction executes, through a CPU notification (CPUX86.addIntNotify), and it reads the string through DS (and writes a reply through ES), so the request works in real mode and from ring 3 in protected mode (DS and ES can be selectors).  In a [V86 machine](../mmu/#v86), whose IOPL is 0, the program's INT faults to CPU before PCjs is notified, but V86.COM passes the function on to BASIC-DOS (see call_dos in v86dos.asm) with an INT 21h of its own, with the same registers and a selector for the machine's DS, and that's the one PCjs answers (and repeats, while it waits).  PCjs never sees an interrupt that's simulated (eg, PUSHF and a far call), or a V86 machine's INT that its host doesn't repeat.

PCjs keeps each pending request by its function and text, so different requests (eg, from two sessions) can be pending at once; a finished request's result waits for the program to repeat the INT (for up to 10 seconds).  Two sessions making the same request at the same time share it.

TESTS\MISC\CDTESTS.BAS uses these requests to load blank diskettes before it runs every program on a disc (see [Testing with CDTESTS](../dev/#cdtests)).

### Disk Indexes {#indexes}

File searches use indexes of the files on every disk in the lists, which tools/misc/diskindex.js builds in disks/indexes, and which each list names with an `@files` property (eg, diskettes.json's is `/disks/indexes/diskette-files.json`; a relative name is relative to the list):

	{"disks": [disk paths], "dirs": [directory names], "files": {"NAME.EXT": [disk, dir, date, ...]}}

Each file name maps to triples: the index of a disk in `disks`, the index of a directory in `dirs` (eg, `GAMES/ADV`, without a leading slash; `""` is the root), and the file's date as a number (YYYYMMDD, or 0 if it's unknown).  An index that would be too large to fetch at once is sharded: its `files` is replaced by `"@shards": "folder/"`, and the folder has a file for each first character (A-Z, 0-9, or `_` for any other), with its own `dirs` and `files`; a search fetches only the shards that its file words need (so a word that begins with a wildcard can't search a sharded index).

`node tools/misc/diskindex.js diskettes` reads every diskette image in the diskette lists (skipping volume labels and directories), and `node tools/misc/diskindex.js discs` reads the directories of every disc in the CD-ROM list with HTTP Range requests (caching each disc's directories in tools/pc/disks/tmp-cdindex, so a later run reads only new discs).  To keep the CD-ROM index small (about 28Mb, or 7.5Mb compressed, with no shard over 2.7Mb), it has only EXE, COM, BAS, and ZIP files (DISC_EXTS in diskindex.js), and only the discs that have any; the diskette index has every file.

### Typed Input {#autotype}

A machine on a page can have an `autoType` string (eg, `DATE\rTIME\rDIR\r` on the preview pages), which PCjs types for the user once the machine is ready for input.  PCjs learns that from the line-input functions: INT 21h AH = 0Ah (DOS buffered input), and INT 2Bh AH = 25h (DOS_UTL_EDITLN), which COMMAND.COM uses instead.  When either executes, the Keyboard component starts typing (or calls a callback that's waiting for the first prompt).  As with [disk requests](#requests), only an INT instruction that executes is seen.

### Mouse Pointer {#mouse}

The MOUSE driver turns a serial mouse's power (DTR and RTS) or a PS/2 mouse's reporting off when no program is using it, and back on with any INT 33h call other than function 1Fh (see [MOUSE](../dev/#mouse)).  PCjs treats that as "done" and releases the browser's pointer if it locked it; it captures the pointer again only when the mouse is enabled.  This is ordinary hardware behavior, so any mouse driver that does the same gets it, but BASIC-DOS is why PCjs has it: without it, the pointer would stay captured after a program that used the mouse ended.  A DeskPro 386's emulated 8042 has an auxiliary port whether or not a PS/2 mouse component is connected, so its POST still completes with the mouse unplugged.

### Memory Arena {#debugger}

The PCjs Debugger's `d dos` command, with no MCB address, lists BASIC-DOS's memory the way DEBUG.COM's DM command does (see [Physical Memory Arena](../mmu/#arena)).  It reads these locations, which DebuggerX86.BASICDOS defines, and which must match BASIC-DOS's:

| Name | Value | BASIC-DOS definition |
|------|-------|----------------------|
| DD_LIST | 0:50Ah | bios.inc: the first device driver (to name system blocks by driver) |
| CPU_ARENA | 0:514h | bios.inc: the real-mode address of the arena: an MCB (offset 0) or the 80386 driver's PMB table (nonzero offset) |
| LIN_BASE | C0000000h | the linear address of physical memory when paging is on |
| PMB_USED | 01h | cpu.inc: PMBTYPE_USED |
| OWNER_SYS | 08h | dosapi.inc: MCBOWNER_SYSTEM |
| TYPES | FREE, CPU, RSVD, SYS, ARR, CODE, ENV, FUNC, STR, TEXT, VAR, DATA | dbgdev.asm: MA_TYPES |

With an MCB segment (`d dos seg`), it walks an ordinary DOS MCB chain instead.

In protected mode, the Debugger treats an INT 20h as a Windows VxD service call (INT 20h followed by a service ID), and sets a temporary breakpoint there so that it can label the call once Windows patches it.  It does so only in 32-bit code, where VxD calls are made, so that it doesn't confuse the INT 20h that ends a 16-bit BASIC-DOS program in protected mode with one; otherwise, the breakpoint would stop the machine whenever other code later ran at that address.

### Disk Images {#disks}

PCjs builds, reads, and writes disk images (diskinfo.js, used by both the emulator and pc.js), and it knows these BASIC-DOS formats:

- **Boot sectors**: a BASIC-DOS boot sector starts with a near JMP to a CLD and has the OEM name "PCJS.ORG" (BPB_OEM in disk.inc); older ones start with the CLD itself.  When PCjs writes one (eg, building a hard disk image), it fills in all four HIDDENSECS bytes (BASIC-DOS uses DOS 2.x's boot drive byte as part of them), and BASIC-DOS's extended BPB fields after the standard ones: DRIVE (24h), CYLSECS (25h), LBAROOT (27h), and LBADATA (29h), ending at 2Bh, where the system file names begin.
- **FAT32 volumes**: PCjs reads and builds them (eg, `pc.js --sys=bd:2` builds a hard disk over 32Mb as a FAT32 volume, with 32 reserved sectors, FSINFO in sector 1, and copies of the boot sector and FSINFO in sectors 6 and 7), and when it writes a FAT32 volume's boot sector, it keeps the BPB through 59h; pc.js gets the boot sector and sector 3 from BDBOOT32.SYS, and adds that file and BDOS32.SYS to the volume (and to any other hard disk over 32Mb, such as a FAT16 volume built with `--fat=16`).
- **The pc.js MBR** (pcjs.mbr) has "PCJS" at offset 199h and two drive parameter tables, which it installs at boot (INT 41h and INT 46h), so a machine can boot a hard disk whose geometry isn't one of its controller's drive types (eg, a disk built with `--drivetype=615:4:17` on a PC XT).  HDD gets the geometry from INT 13h AH = 08h, so it needs nothing else.  The MBR that HDD's set_part writes is modeled on it, without the tables.
- **PCJS controller types**: an HDC whose type starts with PCJS (eg, `PCJS-XT`) adopts a disk image's geometry instead of warning that it doesn't match the drive type.
- **CD-ROM drives** identify themselves as "PCJS CD-ROM" (ATA IDENTIFY) and "PCJS.ORG" (SCSI INQUIRY).  CDC doesn't check either; it waits up to a minute for a command, since a disc's data may still be arriving over the network (see [CDD](../dev/#cdd)).

### Claude Gateway {#claude}

CLAUDE.BAS (see [CLAUDE](../../bdman/cmd/external/claude/)) sends questions through COM2 (9600 baud, 8 data bits, no parity, 1 stop bit) to a gateway, which asks Claude and returns the answer in chunks.  The protocol uses only ASCII control codes that never appear in the text:

| From | Bytes | Meaning |
|------|-------|---------|
| PC | ENQ | End any answer in progress, and reply with ACK |
| PC | *text* EOT | A question: a parameter line (the console's columns, and NEW to start a new conversation), CR, and the question |
| PC | ACK | Send the next chunk |
| Gateway | ACK | The reply to ENQ |
| Gateway | *text* ETB | A chunk of the answer (at most 100 bytes); wait for ACK |
| Gateway | *text* EOT | The last chunk |
| Gateway | NAK | (anywhere in a chunk) the rest of the answer is an error message |

Chunks keep the COM driver's input buffer (256 bytes by default) from overflowing.  The gateway converts answers to code page 437 with CR LF line endings, wraps them to the console's width, and never sends CTRL-C, CTRL-Q, or CTRL-S, which the COM driver handles itself.

The gateway is assets/js/claude-gateway.js.  On a demo page that includes it (see _includes/modem.html), connectPage() gives it a number (555-0101) on the machine's [modem](#modem) on COM2, and gets an API key from the page's `#claudekey=` fragment or a prompt; in Node, tools/claude/gateway.js runs it on stdin and stdout, and pc.js's `--com2="command"` connects a command to COM2 (or `--modem="555-0101=command"` gives it a number on the modem).  Unlike a [disk request](#requests), this is ordinary serial I/O, so CLAUDE.BAS works the same on a real PC connected to another computer with a null-modem cable.

### Network Gateway {#net}

TCP.SYS (see [Drivers Loaded on Demand](../dev/#demand-drivers)) sends IPv4 packets through an [NE2000](#ne2000), an [E100](#e100), or an [RTL8139](#rtl8139), if its driver is loaded, or else through COM2 at 115200 baud (dialing 555-0100 first if a [modem](#modem) answers), as SLIP frames (RFC 1055: each frame ends with C0h, and a C0h or DBh in a packet is sent as DBh DCh or DBh DDh), to a gateway that plays the part of a small network:

| Address | Role |
|---------|------|
| 10.0.2.15 | The PC (TCP.SYS's default address, which the gateway's DHCP server also gives it on an NE2000) |
| 10.0.2.2 | The server: HTTP on port 80, echo on port 7, with shares, SMB on ports 445 and 139, and with pipes, a pipe server on port 5150; any other port refuses the connection with RST |
| 10.0.2.3 | The name server: it answers a DNS query (type A, over UDP port 53) for the FTP server's name (ftp.bitsavers.org) with 10.0.2.4, and for any other name with 10.0.2.2 (or without web mapping, only for one of the gateway's host names, basicdos.com and www.basicdos.com by default, and any other name with NXDOMAIN) |
| 10.0.2.4 | The FTP server: FTP on port 21 (with passive data ports 40000-40999, and active data connections from port 20); any other port refuses the connection with RST.  Only the FTP server's name resolves to it, so FTP to any other name (eg, ftp.bitsavers.com) is refused |

The gateway is the other end of each TCP connection: it completes the handshake (with an MSS of 536 and a 4K window), sends no more than the PC's window allows (probing a zero window with 1 byte), resends what isn't acknowledged (after 1 second, doubling up to 8 seconds, at most 8 times), and answers ICMP echo requests.  Its web server answers each HTTP/1.0 GET or HEAD request (the request line and headers, up to a blank line) with a status line, Content-Type, Content-Length, and Connection: close headers, and the page, and then closes the connection; a malformed request gets 400, and any other method 501.  It doesn't need to handle IP options or fragments, since TCP.SYS never sends them (and drops any that arrive).

The gateway is assets/js/net-gateway.js, which gets each page from a function that its host supplies: in Node, tools/net/gateway.js runs it on stdin and stdout and reads pages from a directory (`--root`, by default `_site`, where a directory's page is its index.html), and pc.js's `--com2="command"` connects it to COM2 (`--modem="555-0100=command"` gives it a number on the modem, and `--ne2000="command"` connects it, with `--ethernet`, to an NE2000).  On the 20Mb Drive and Networking demo pages, _includes/modem.html calls its connectPage() with the modem's number, and on the pages whose machines have an NE2000 (the DeskPro 386's, and on the Networking demo, the PC AT's too) (which the disk's BDSYS loads NE2000.SYS for), also connectNIC(); either way, its own pages are the site's.  Like the Claude gateway, the serial link is ordinary serial I/O, except that TCP.SYS stops receiving while it processes each frame, which loses nothing in PCjs, whose UART holds received bytes until they're read; for that, PCjs raises the UART's interrupt as soon as IER enables one whose condition already exists (eg, data received while it was disabled), as the 8250 does.

#### Web Mapping {#web}

With web mapping (the gateway's getWeb option, which both hosts give it unless tools/net/gateway.js has `--noweb`), the name server finds every name, and a request whose Host header (or absolute request URL) names a host other than the gateway's own (or 10.0.2.2) gets the Internet Archive's capture of that page: the gateway asks the Wayback Machine for `https://web.archive.org/web/`*time*`id_/http://`*host*/*path*, whose `id_` form is the page exactly as it was captured (without the Archive's banner or rewritten links), and which the Wayback Machine redirects to the nearest capture.  The *time* comes from the request's `Accept-Datetime` header (RFC 7089, eg, `Accept-Datetime: Sun, 01 Dec 1996 00:00:00 GMT`, which WEB.BAS's `/D:` sends; a Wayback timestamp of 4 to 14 digits is accepted too), or else from the gateway's era (`--era=`*time* in Node, `1998` by default; on a page, connectPage's and connectNIC's era argument, which _includes/modem.html's `era` parameter sets, or the page's `#webera=` fragment).  The response keeps the capture's status, Content-Type, and body, and adds Memento-Datetime (the capture's date) and, if the capture is another address's (eg, a redirect from yahoo.com to www.yahoo.com), Content-Location (that address, which WEB.BAS makes its links relative to); a capture that can't be fetched gets 502.  In Node, when the Wayback Machine has no capture (a 404 without a Memento-Datetime header), excludes the address (a 403 without one), or is refusing requests (a 429), getWeb() in tools/net/gateway.js gets the page from the live site instead, without Memento-Datetime; it refuses files over 16Mb, and any host (including one that a redirect names) whose address is private or loopback, since the request comes from the gateway's computer.  A web page can't do the same, because most sites have no CORS headers, and the proxy below forwards requests only to the hosts it allows.  One of those is archive.org, whose own files the Wayback Machine excludes, so on a web page, getDownload() reads a file that an `archive.org/download/`*item*`/`*file* address names from archive.org itself, through the proxy, with Range requests of 1Mb, up to 16Mb.

Captures don't have CORS headers, so on a web page, getWayback() fetches them through the same Cloudflare Worker as the CD-ROM images (tools/cdproxy/worker.js, WAYBACK_PROXY, or the page's `#webproxy=` fragment, eg, a local copy run with `node tools/cdproxy/worker.js --port=8732`): it forwards a GET of a Wayback `id_` address without a Range, follows the Wayback Machine's redirects only to other `id_` addresses, cuts the response off at 1Mb, and returns the final address in an X-Wayback-URL header (exposed to the page, with Memento-Datetime).  Its responses are cacheable, except for errors that aren't captures (eg, a 429).

#### FTP Server {#ftp}

With the gateway's getFile option (which both hosts give it unless tools/net/gateway.js has `--noftp`), port 21 is an anonymous, read-only FTP server (assets/js/net-ftp.js, an FTPSession for each control connection) whose files are a web site's (`--ftpsite=`*url*, https://bitsavers.org/ by default), and whose name (`--ftphost=`*name*, ftp.bitsavers.org by default) the name server finds (as 10.0.2.4, FTP_IP) even without web mapping.  A directory is the site's index page for it, whose relative links are its entries (a link that ends with `/` is a directory), with the date and size on the rest of each link's line, as Apache's index pages have them (so a size of 1K or more, eg, `30M`, is approximate); a file is read with HTTP Range requests of 256K, as the data connection has room for them (the connection drops acknowledged data, 64K at a time, so a large file doesn't stay in memory).  Each listing that's read is kept (the last 64), and nothing is read before the PC asks for it.

It accepts any USER and PASS, and supports the commands that DOS clients use: CWD, CDUP, PWD (and XCWD, XCUP, XPWD), TYPE A or I (ASCII mode sends each LF that doesn't follow a CR as CR LF), MODE S, STRU F, PASV and EPSV (the PC connects to a port in 40000-40999), PORT and EPRT (the server connects from port 20 to the PC's port, which must be at the PC's own address), LIST and NLST (with any options ignored, and * and ? matched without regard to case), RETR, REST (for the next RETR), SIZE, MDTM, ABOR, SYST (UNIX Type: L8), FEAT, HELP, NOOP, and QUIT; commands that would change anything get 550, and others 500.  A name that isn't found as given is found without regard to case (eg, `CWD /BITS/IBM/PC`).  A transfer ends with 226 when the PC acknowledges the end of its data connection, 426 if the connection fails, and 451 if the site can't be read.

On a web page, getRemote() reads the site through the same proxy as web mapping: bitsavers.org has no CORS headers, and refuses some clients' User-Agents (eg, curl's and Wget's), so the proxy forwards a GET of a bitsavers.org directory (an address that ends with `/`) without a Range, cut off at 1Mb, and a file's Range requests as it does a CD-ROM image's, with its own User-Agent.

#### SMB Server {#smb}

With the gateway's shares option, ports 445 and 139 of the server are an SMB file server (assets/js/net-smb.js, an SMBSession for each connection) for SMB.SYS (see [SMB Server](../dev/#smb-server)), which speaks the core dialect ("PC NETWORK PROGRAM 1.0") with SMB's 4-byte message lengths instead of NetBIOS sessions, and accepts any client without a password.  Port 139, for SMB.SYS /N, needs a NetBIOS session request first, for the server's NetBIOS name (the first part of any of the gateway's host names, eg, BASICDOS) or `*SMBSERVER`, and refuses any other name, as older servers do; the gateway also answers a broadcast query for that name (to 10.0.2.255, UDP port 137).  A share is a backend object with functions (list, stat, read, write, truncate, create, mkdir, rmdir, unlink, rename, setTime, setAttr, and space; see net-smb.js), any of which may return a Promise (each connection answers one message at a time, in order), and tools/net/gateway.js's `--share=`*name*`=`*directory* (several separated by commas) gives it backends for host directories, or for a PCjs disk image (a .json file), a DiskShare, whose changes stay in memory.  On a demo page, connectPage and connectNIC give every gateway the page's shares (pageShares in assets/js/net-gateway.js): WORK, a BrowserShare (kept in the IndexedDB database basicdos-smb, and saved shortly after each change), and GAMES, a MountShare whose directories are DiskShares of the disk images in GAME_DISKS (fetched from gamedisks.pcjs.org the first time each is used).

tools/net/gateway.js's `--listen=`*port*`:`*port* option (several separated by commas) connects programs on the host to a server on the PC (see [Listening](../net/#listen)): it listens at the first port, on the host's loopback address (or the address given before it, eg, `0.0.0.0:4450:445`), and for each connection, uses the gateway's connect() to open one from the server's address to the PC's second port, and passes data both ways until either end closes.

tools/net/gateway.js's `--ws=`*port* option serves the machines on web pages instead of a program's pipe: a page whose fragment has `#gateway=`*url* (eg, `#gateway=ws://localhost:5151`) gets a RemoteGateway (in assets/js/net-gateway.js) from connectPage and connectNIC in place of a NetGateway, which passes the link's frames through a WebSocket, one to a message: Ethernet frames if the URL it opens ends with `?ethernet`, or with `?serial`, SLIP frames, including the END.  Each WebSocket gets a NetGateway of its own, so every machine can be 10.0.2.15, but they all have the same shares and PipeHub, like the gateways of one page.  RemoteGateway connects when the page loads (or on the modem, when a call begins), and again when there's a frame to send and no connection, at most once a second; meanwhile, frames are dropped, and TCP.SYS resends them.  The server (tools/net/websocket.js) listens only on the loopback address, and since any page in the computer's browsers could open a WebSocket there, it refuses (403) any whose Origin isn't also a loopback host (localhost, 127.0.0.1, or [::1], on any port) or one of `--origin`'s.

With the gateway's pipes option (a PipeHub, in assets/js/net-gateway.js), port 5150 of the server is a pipe server: a connection's first line (up to 80 characters, ending with LF, CR, or both; any case) names a pipe, and then the data of each segment it sends (a message) goes, as is, to every other connection with that pipe open, unless that connection already has 64K that it hasn't acknowledged, in which case it misses the message.  So a message that a program writes all at once (eg, one BASIC PRINT # ending with a semicolon, which TCP.SYS sends in one segment) arrives whole, as it does on a BASIC-DOS named pipe; and as a named pipe refuses a write of more than 127 bytes, a message of more than 127 bytes resets the connection, so a program that works with one kind of pipe works with the other.  tools/net/gateway.js gives its gateway a PipeHub of its own, and on a demo page, connectPage and connectNIC give every gateway the page's (pagePipes), so the machines on a page (eg, the two of the Shared Network Drive demo) share its pipes.  TCP.SYS's `,NOWAIT` option (eg, `TCP:basicdos.com:5150,NOWAIT`) makes IOCTL_INSTATUS wait only a tick for data, so that a program like BROGUE.BAS (with `/M:`*host*) can poll the connection with LOC as it does a named pipe, and once the connection has ended (and its data has been read), IOCTL_INSTATUS fails (DDERR_RDFAULT), which COMMAND's LOC and EOF report as a runtime error (any IOCTL_INSTATUS error but ERR_BADCMD is one; see inCount).

### Modem {#modem}

PCjs's Modem (machines/pcx86/modules/v2/modem.js) is a Hayes-compatible modem that a SerialPort creates the first time a number is added to its phone book (SerialPort.addNumber(number, service), in its exports), and that then takes the place of whatever the port would otherwise connect to.  It answers the usual AT commands (A/, A, D (with T, P, W, punctuation, and @ ignored, L to redial, and a trailing `;` to stay in command mode), E, H, I (I0 is its name and I3 its phone book), O, Q, S*n*? and S*n*=*v* (S2 escape character, S3 CR, S4 LF, S5 BACKSPACE, S12 escape guard time), V, X, Z, and &F, and ignores the other common settings), with verbal or numeric results (OK 0, CONNECT 1, NO CARRIER 3, ERROR 4, NO ANSWER 8; X0 reports any result above 4 as NO CARRIER, and CONNECT without a speed).  Dialing a number in the phone book (digits only are compared) connects after a second, raising DCD (MSR RLSD), and the service's connect(send, hangup) function gets the function that sends data to the PC; anything else gets NO ANSWER.  Online, the PC's bytes go to the service's receive(data), until `+++` (with a guard time before and after) returns to command mode (ATO goes back online), or the call ends: ATH, dropping DTR (as the COM driver does when its port's last open closes), or the service's hangup() (NO CARRIER).  Timing uses the CPU's timers, so it's in machine time.

A host service (SerialPort.addHost(service), which also creates the modem) lets the modem dial hosts as well: a dial string with a `.` or a `:` in it (eg, `ATDT bbs.example.com:2323`, or `ATDT 10.1.2.3:23`; quotes and a leading T or P are ignored) is a host name or address with an optional port (23 by default), and the service's connect(send, hangup, address) gets *host*:*port*, and returns a Promise that resolves when the connection is made (CONNECT) or rejects if it can't be (NO ANSWER).  The modem speaks Telnet (RFC 854) on the PC's behalf: it answers the host's negotiation (agreeing only to the host's ECHO and SUPPRESS-GO-AHEAD, and to suppressing its own go-aheads), removes Telnet commands from what the PC receives (and the NUL after a CR), and sends the PC's CR as CR NUL and FFh as FFh FFh, so a terminal program like TERM.BAS needs no Telnet code of its own.  The modem also uses RTS/CTS flow control once the PC raises RTS (like a Hayes modem after `AT&K3`): while RTS is low, the SerialPort holds received data (its fAutoFlow), until DTR drops, so a program that only raises DTR (eg, TCP.SYS) receives as before, and one whose COM port has the RTS option (eg, TERM.BAS's) loses nothing when it falls behind.

On a web page, assets/js/serial-line.js's connectLine() waits for the machine's serial port and adds a gateway's number (resetting the gateway whenever a call begins or ends), or with no number, binds the gateway to the port directly; _includes/modem.html adds both CLAUDE_NUMBER (555-0101) and NET_NUMBER (555-0100) to COM2.  Its connectHost() gives the modem a host service that opens a WebSocket to a relay (HOST_RELAY: the cdproxy worker's `?tcp=`*host*:*port*, which connects to the host with Cloudflare's connect(), and accepts the WebSocket only once that succeeds), and _includes/modem.html calls it for COM2 too.  The relay allows only ports 23 and 1024-65535, from the origins it allows for its other requests, and closes a connection that's idle for 15 minutes.  In Node, pc.js's `--modem="number=command;..."` starts the command for each call to its number, connected to the call through stdin and stdout, and hangs up when the command exits.  pc.js's modem also has a host service, which connects each call to a host over TCP (`--modem` alone creates a modem with no numbers, for that).

CLAUDE.BAS and TCP.SYS find out whether a modem is there the same way: they send `ATE0V0X0` (no echo, numeric results, basic results) and a CR, and if `0` and a CR (OK) comes back within half a second, they dial; a gateway connected directly ignores it (CLAUDE's protocol ignores other characters, and TCP.SYS's gateway drops an incomplete SLIP frame when the next one begins).

### NE2000 {#ne2000}

PCjs's NE2000 (machines/pcx86/modules/v2/ne2000.js, the "ne2000" component class, with port, irq, and mac settings; by default, 300h, IRQ 3, and 00:00:E8:50:43:4A) emulates a Novell NE2000: a DP8390 with its three register pages, remote DMA through the data port (byte or word transfers, per DCR), the reset port, 16K of buffer memory (4000h-7FFFh), a PROM with each address byte doubled (and 57h at bytes 28-31, as NE2000 drivers expect), and a receive ring whose 4-byte headers and full rule follow the DP8390's.  Its exports are bind(connection, sendFrame), which gets every frame the machine transmits, receiveFrame(frame), which stores one for the machine (if it's started and the frame is for its address, or a broadcast it accepts), and getMAC().  Transmission completes immediately, with no CRC or collisions, and it changes its IRQ line only when its own request changes, so it can share one with another device.

The network on the other side is the network gateway with its Ethernet option: it answers ARP requests for any 10.0.2.x address but the PC's with its own address (02:50:43:4A:00:02), learns the PC's address from its frames, and sends its packets in frames of at least 60 bytes.  It's also a DHCP server (receiveDHCP): a DISCOVER gets an offer of 10.0.2.15 from 10.0.2.2, with a mask of 255.255.255.0, 10.0.2.2 as the gateway, 10.0.2.3 as the name server, and a lease of a day, and a REQUEST for 10.0.2.15 gets an acknowledgment (any other address, a refusal), each broadcast, since the PC has no address yet.  On a page, net-gateway.js's connectNIC(machineID, nicID) connects one to the machine's NE2000; in Node, pc.js's `--ne2000="command"` adds an NE2000 to a machine that doesn't have one (whose BDSYS must still load NE2000.SYS) and connects the command, SLIP-encoding the frames in both directions, since a pipe has no frames of its own.  TCP.SYS gets its address from DHCP, unless its DEVICE= line gives one, and sends each packet to its next hop's address, which it finds with ARP (see [Drivers Loaded on Demand](../dev/#demand-drivers)).

### E100 {#e100}

PCjs's PCI component (machines/pcx86/modules/v2/pci.js, the "pci" component class) gives a machine a PCI bus 0 with configuration mechanism #1 (a 32-bit address register at port CF8h, and the selected register at ports CFCh-CFFh, a byte, a word, or a dword at a time), an Intel 82441FX host bridge at device 0, and a slot for each device that calls addDevice(), whose base address registers report their sizes as usual.  There's no PCI BIOS, so each device's BARs start where a BIOS might have put them, with I/O and memory decoding enabled, but not bus mastering, which a driver must enable.

PCjs's E100 (machines/pcx86/modules/v2/e100.js, the "e100" component class, with port, irq, and mac settings; by default, C000h, IRQ 11, and 00:A0:C9:50:43:4A) is an Intel EtherExpress PRO/100 in one of those slots: an 82557 (8086h:1229h, revision 3) with its 32 bytes of control/status registers at BAR 1 (BAR 0, the memory-mapped registers, and BAR 2, the flash, aren't decoded), a 93C46 EEPROM (64 words, with the address in words 0-2 and a checksum that makes them all add up to BABAh) on the serial interface that drivers clock, and an 82555 PHY at address 1, whose link is always up.  The 82557 is a bus master, so its command unit reads command blocks (NOP, IA setup, configure, multicast setup, transmit in simplified or flexible mode, load microcode, dump, and diagnose) and its receive unit writes received frames to simplified RFDs, in the PC's physical memory (BusX86's getByte and setByte, which bypass paging), and only while the PCI command register enables bus mastering.  A CU start or resume runs every CB in the list at once, until one ends the list or suspends the CU, so a CB is complete by the time its command byte reads zero, and the 16 statistical counters (of which only good frames sent and received and receive resource errors ever count) dump with a signature of A005h, or A007h for a dump and reset.  Its exports are the same as NE2000's, so connectNIC(machineID, "e100") connects one on a page, and in Node, pc.js's `--e100="command"` adds a PCI bus and an E100 to a machine that doesn't have them (whose BDSYS must still load E100.SYS, which needs an 80386) and connects the command the way `--ne2000` does.  The DeskPro 386 Networking demos have a PCI bus and an E100 (compaq-deskpro386-vga-2mb-e100.json), and their ne2000 pages have an NE2000 instead.

### RTL8139 {#rtl8139}

PCjs's RTL8139 (machines/pcx86/modules/v2/rtl8139.js, the "rtl8139" component class, with port, irq, and mac settings; by default, D000h, IRQ 10, and 00:50:BA:50:43:4A) is a D-Link DFE-530TX+ in a slot of the same PCI bus: a Realtek RTL8139 with D-Link's IDs (1186h:1300h) and its 256 bytes of registers at BAR 0 (BAR 1, the memory-mapped registers, isn't decoded).  It's also a bus master, so it needs bus mastering enabled: writing a frame's length to a TSD sends the frame at once, so there are never any collisions, and received frames go in the ring that RBSTART and RCR describe (8K to 64K, with or without WRAP), as long as there's room between its position (CBR) and the driver's (CAPR); otherwise, it counts a missed frame in MPC, and sets ISR's RXOVW bit.  As on the real adapter, TCR and RCR can be written only once the transmitter and receiver are enabled.  There's no access to the serial EEPROM, no loopback, and no timer.  Its exports are the same as NE2000's, and in Node, pc.js's `--rtl8139="command"` adds a PCI bus and an RTL8139, as `--e100` does.  No demo page has one.

### pc.js {#pcjs-tool}

pc.js runs PCjs machines in Node, and builds their disks.  With `--sys=bd`, the "bd" entry in pc.json5 builds a BASIC-DOS 2.x disk from src: the boot sector (BOOT1.COM), BDSYS (src/configs/console/serial/fpe's, which puts the console on COM1), and BDIO.SYS and BDOS.SYS (HIDDEN, SYSTEM, and READONLY) and COMMAND.COM (READONLY, so DIR still lists it), which the entry's "folders" put first in BD\\BIN.  For BASIC-DOS, pc.js also:

- marks its helper programs (eg, LOAD.COM and QUIT.COM) HIDDEN and SYSTEM (BASIC-DOS runs hidden files), so DIR doesn't list them, and puts them in BD\\BIN (after COMMAND.COM; the entry's "helpers"), which every PATH$ includes;
- adds its startup commands (from `--commands`, `--test`, and the current drive and directory) to the first SHELL line, separated by ` : `, as long as the command tail fits in a PSP (126 characters) and no IF precedes the last command; otherwise it puts them in AUTOEXEC.BAT (starting with @ECHO OFF) and adds that to the SHELL line, since BASIC-DOS doesn't run AUTOEXEC.BAT itself;
- writes program paths with `/`, and with no path for a program in the root;
- replaces the boot message with "Hard disk loading..." when building a hard disk (as SYS and FORMAT do);
- makes the volume label the root's first entry, ahead of the system files, as on the diskettes that diskimage.js builds (the entry's "labelFirst"; PC DOS needs its system files first);
- accepts FAT16 volumes of any size, which BASIC-DOS 2.x supports (DOS needed 3.00, or 3.31 over 32Mb), and puts the sector count of one over 32Mb in its boot sector;
- with `--floppy`, removes a PC XT's hard disk controller, whose empty drive would make the BASIC-DOS boot sector wait for a key;
- with `--serial`, translates the terminal's arrow, function, and editing keys to the control characters that BASIC-DOS treats as their aliases (see the scan code table in vkddev.asm); and
- when it saves a disk after running faster than real time (eg, `--speed`), scales file dates that are in the future back into the time since the machine loaded, keeping their order, so MAKE doesn't rebuild everything.

pc.js's own programs, which it puts on the disks it builds, end with "PCJS" after an INT, which pc.js intercepts:

| Program | Interrupt | Action |
|---------|-----------|--------|
| QUIT.COM | INT 19h at offset 102h | Quit pc.js; `QUIT /S [drive:] file` saves the drive as a disk image first, and `QUIT /R` reboots (on a BASIC-DOS disk, with the RESTART utility call, INT 2Bh function 21h, since INT 19h can't restart BASIC-DOS) |
| LOAD.COM | INT 20h at offset 102h | Run a pc.js `load` command |
| Helper programs (eg, LS.COM) | INT 20h | Run the host command of the same name in the current drive's directory (not in a browser) |

### Conventions {#conventions}

These are the conventions that the interfaces above follow, for adding others:

- **Optional**: everything must still work without PCjs (eg, the clock prompts as on real hardware, and a request fails with ERR_INVALID), and the user should be able to decline what PCjs supplies (eg, a letter at the boot message).
- **The signature**: "PCJS" is the same 4 bytes everywhere (4350h and 534Ah as words): the clock data, BX:CX in a request, after the INT in pc.js's programs, and in pcjs.mbr; BASIC-DOS's boot sectors use "PCJS.ORG".
- **Two kinds of channel**: an INT 21h request (function 7Fh) reaches only PCjs, and can do things only an emulator can (eg, change disks); a serial port (like the Claude gateway's) reaches anything on the other end of a cable, so a real PC can use it too.
- **Requests are text**, so a new verb needs no new registers.  FDC handles the only verb (LOAD), so a verb that isn't about disks needs a handler of its own (eg, in another component), which must return true (pass the INT on) for requests it doesn't recognize.
- **Data PCjs supplies at boot** goes in low memory that BASIC-DOS owns at that point (vectors 58h-5Bh) with a signature, and its equates go in pcjs.inc, with the other equates for PCjs interfaces.
- **PCjs sees only executed INT instructions**, so a V86 program's request reaches it only because V86.COM repeats the call (see [Disk Requests](#requests)).
- **Constants that PCjs keeps** (DebuggerX86.BASICDOS, the boot sector signature in ChipSet.setBDClock, and DiskInfo's extended BPB) must change when BASIC-DOS's definitions do.
- **Both repositories**: emulator changes go in pcjs (machines/pcx86 or tools/pc) and in BASIC-DOS's copy, and the site needs the compiled pcx86.js rebuilt.

{% include footer.html prev="BASIC-DOS vs. DOS Extenders:../ext/" next="" %}
