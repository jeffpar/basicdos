---
layout: sheet
manual: BASIC-DOS Technical Reference
title: Networking
permalink: /docs/bdtech/net/
---

{% include header.html %}

BASIC-DOS's networking is a stack of installable drivers: an Ethernet adapter's driver or a serial port at the bottom, a TCP/IP driver (TCP.SYS) above it, and a network drive driver (SMB.SYS) above that.  Every one of them runs at ring 0, as the same binary in real mode and in protected mode, and programs reach the network only through DOS's handle functions, on a device (`TCP:`) or on a network drive's files, so a program that uses the network works the same in either mode, and never touches the hardware itself.

This chapter describes how the pieces fit together and what works in each mode.  The drivers' own details are in [Device Drivers](../dev/) (see [Drivers Loaded on Demand](../dev/#demand-drivers) and [Network Drives](../dev/#network-drives)), and the network that PCjs provides for them is in [Running in PCjs](../pcjs/#net).

### Layers {#layers}

| Layer | Component | What it provides | Used through |
|-------|-----------|------------------|--------------|
| Programs | FETCH, WEB, FTP, and NET (BASIC programs), and any program with files on a network drive | | DOS handle functions |
| Files | SMB.SYS: a block driver (one drive) and a character device, `SMB:` | A network drive, on a server's shared directory (SMB's core dialect) | DDC_FILEOP and the other block driver requests, from the kernel; `SMB:` opens, from NET |
| Connections | TCP.SYS: a character device, `TCP:` | TCP connections, with IPv4, ARP, DHCP, and DNS | DOS handle functions, from programs; request packets, from SMB.SYS |
| Link | NE2000.SYS: a character device, `ETH` | An Ethernet adapter's frames | ETHX far entries, from TCP.SYS |
| | COM1-COM4 (built in), and optionally a Hayes-compatible modem | SLIP frames (RFC 1055) | IOCTL_COMDEBUG and the port's own interrupt, from TCP.SYS |

Each layer finds the one below it by name, in the driver list (DD_LIST): TCP.SYS looks for `ETH` when it initializes, so an adapter's driver must be loaded first (a DEVICE= line), and SMB.SYS looks for `TCP` each time it connects, so TCP.SYS can be loaded on demand (the first open of `TCP:`, which NET does before it connects a drive).

- **ETH to TCP.SYS**: five far entries follow the adapter driver's DDH (ETHX, in eth.inc): get the adapter's address, send a frame (in two parts, so a header and its data needn't be copied together), and start reading, read, and finish a received frame (a piece at a time, from the adapter's memory, so neither driver needs a buffer for a whole frame).  TCP.SYS polls ETHX_RECV, rather than using the adapter's interrupt.
- **TCP.SYS to programs**: each open of `TCP:`*host*`:`*port* (with `,NOWAIT` for polling) is a connection; READ, WRITE, IOCTL_INSTATUS, and CLOSE do what a program expects of a file or a serial port (see [Drivers Loaded on Demand](../dev/#demand-drivers)).
- **TCP.SYS to SMB.SYS**: SMB.SYS sends TCP.SYS the same request packets that the kernel would, calling its DDH_REQUEST directly, since a driver can't call DOS while the kernel is in the middle of a request.
- **SMB.SYS to the kernel**: a network drive is a volume without a FAT, which the kernel changes with DDC_FILEOP requests, each a DOS function (see [Changing a Volume](../dev/#fileop)), so the kernel still parses paths and keeps every open file's SFB and handles.

### Links {#links}

TCP.SYS chooses its link when it initializes: an `ETH` driver if there is one, or else a COM port (COM2 at 115200 baud, unless its DEVICE= line names another port and its settings).

- **Ethernet**: the adapter is always TCP.SYS's.  Unless its DEVICE= line gives an address (/I:), the first open gets one, along with the network's mask, the gateway's address, and the name server's, from a DHCP server.  Each packet goes to its next hop (the destination, if it's on the same network, or else the gateway), whose Ethernet address TCP.SYS finds with ARP, and it answers ARP requests for its own address.
- **Serial (SLIP)**: TCP.SYS takes the port only while a connection is open, the way DEBUG.COM's driver mode does (an open with MODE_DENY_RW, and then IOCTL_COMDEBUG, which leaves the port to the driver's own interrupt handler), and gives it back when the last connection closes, so other programs (eg, TERM) can use the port in between.  If a modem answers, TCP.SYS dials the gateway first.  The addresses are its switches', or else the defaults (10.0.2.15/24, gateway 10.0.2.2, and name server 10.0.2.3), since a SLIP link has no DHCP.

### Mode-Independent Drivers {#modeless}

The network drivers follow the same rules as every other driver (see [Mode-Independent Code](../mmu/#modeless)), which is why each one is a single binary for both modes:

- **Ports, not memory**: an NE2000's buffer memory is reached only through its data port (remote DMA), so its driver needs no memory window, and works the same in either mode.  A driver for an adapter with shared memory would get a selector for that memory from CPU (CPU_MAP), which in real mode is just its segment.
- **Interrupts through DDINT_SETVEC**: TCP.SYS hooks a COM port's interrupt that way (in protected mode, that sets the IDT gate), and NE2000.SYS hooks nothing.
- **Driver-to-driver calls through DD_LIST**: each link in the driver list is a driver's code segment (in protected mode, its code alias), and its DDH_DATA is its data segment (or selector), so a far call to an ETHX entry, or to TCP.SYS's DDH_REQUEST, works in either mode.
- **Memory from CPU**: TCP.SYS allocates each connection's context (CPU_ALLOC), and a request's buffer is whatever the kernel passed it, which in protected mode the kernel has already checked.
- **Waiting through DOSUTIL**: a request that waits for the network sleeps (DOS_UTL_SLEEP) or waits for an event (DOS_UTL_WAIT, which an interrupt handler ends with DOS_UTL_ENDWAIT), so other sessions run in the meantime, and DOS_UTL_LOCK makes requests from different sessions take turns, since they share the link and its buffers.

Programs follow the rules for ring 3 (see [Running Programs at Ring 3](../mmu/#ring3)) without trying: they never use a port or an interrupt vector, only handles.

### What Works in Each Mode {#modes}

| | Real mode | Protected mode (80286) | Protected mode (80386) | V86 machine (80386) |
|---|---|---|---|---|
| NE2000.SYS, TCP.SYS, and SMB.SYS | Yes | Yes | Yes | (They run outside the machine, at ring 0) |
| BASIC-DOS programs on `TCP:` (eg, FETCH, WEB, FTP, NET) | Yes | Yes, at ring 3 | Yes, at ring 3 | |
| Files on a network drive | Yes | Yes | Yes | Yes: V86.COM passes DOS's file functions on (eg, a game run from the GAMES share) |
| DOS programs on `TCP:` | Yes | Only NE and COM programs | Only NE and COM programs | Yes: V86.COM passes those file functions on, too (eg, COMMAND.COM running FETCH in the machine) |
| DOS programs with their own hardware drivers (eg, KA9Q NOS, with its SLIP driver on COM2) | Yes, if the port isn't TCP.SYS's at the time | No: MZ EXE files don't load, and ring 3 has no port access | No (COMMAND runs MZ EXE files in a V86 machine instead) | No: the machine has no serial or network adapter ports (an IN or OUT at one ends the program), and an INT 14h ends it, too |
| Packet drivers and ODI drivers (TSRs) | No: the kernel has no TSRs (INT 27h does nothing, and function 31h isn't supported) | No | No | No: they can stay resident (V86.COM supports INT 27h and function 31h), but can't reach the adapter's ports or interrupt |

In short, BASIC-DOS's own drivers and programs work in every mode, network drives and `TCP:` work for every program (even in a V86 machine), and third-party network software works only in real mode, and only if it brings its own hardware driver and doesn't need to stay resident.  The Networking demo runs its PC AT in real mode for that reason (so that MZ EXE files run directly), and its DeskPro 386 in protected mode.

On a machine with 64K or less, the kernel drops its code for drivers loaded on demand and for network drives, so `TCP:` works only if a DEVICE= line loads TCP.SYS, and SMB.SYS's drive can't be used.

### Sessions {#sessions}

A V86 machine's programs, and every session's ring 3 programs, share the same drivers, so every session can have connections open at once, each a context of its own, and a network drive's files can be open in several sessions.  While a request waits for an answer, other sessions run, except during a network drive's requests: the kernel finishes each file system function before it lets another session run, so every session waits while SMB.SYS waits for the server.

### Limitations {#limits}

- **One adapter, one link**: TCP.SYS uses the first `ETH` driver it finds, or one COM port, and has one address.
- **One adapter driver**: NE2000.SYS supports only an NE2000 (or a compatible adapter); an NE1000 isn't installed.  Any driver that provides `ETH` and its ETHX entries would work with TCP.SYS as it is.
- **Polling**: TCP.SYS reads frames only while a request is running (eg, a READ waiting for data, or IOCTL_INSTATUS), so frames that arrive in between wait in the adapter's receive ring, which can overflow (the frames are then lost, and TCP resends them).  On a serial link, TCP.SYS holds one frame at a time, stopping the UART's receive interrupt until a request has processed it, which loses nothing in PCjs, whose UART holds the bytes that follow, but on a real PC needs an other end that resends.
- **TCP.SYS is a client**: it opens connections, but doesn't accept them, so BASIC-DOS can't be a server (eg, an SMB server for other machines).  Programs can't send UDP or ICMP, and TCP.SYS doesn't answer pings.  Each connection has a 1K receive buffer, and sends and receives segments of at most 536 bytes (no IP options or fragments).  It doesn't keep segments that arrive out of order, resend a FIN, or renew its DHCP lease.
- **SMB.SYS** speaks SMB's core dialect, which current Windows and Samba servers no longer enable, so its server is in practice the PCjs gateway's (see [SMB Server](../dev/#smb-server)), and it provides one drive.
- **Third-party drivers and network software**: see [What Works in Each Mode](#modes).  Packet drivers and ODI drivers are real-mode TSRs that own the adapter's ports and interrupt, which neither real mode (no TSRs) nor a V86 machine (no adapter) gives them.

{% include footer.html prev="Device Drivers:../dev/" next="Floating-Point Interface:../fpu/" %}
