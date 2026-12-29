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
| Programs | FETCH, WEB, FTP, NET, and PING (BASIC programs), and any program with files on a network drive | | DOS handle functions |
| Files | SMB.SYS: a block driver (one drive) and a character device, `SMB:` | A network drive, on a server's shared directory (SMB's core and LANMAN 1.0 dialects) | DDC_FILEOP and the other block driver requests, from the kernel; `SMB:` opens, from NET |
| Connections | TCP.SYS: a character device, `TCP:` | TCP connections and pings, with IPv4, ICMP, ARP, DHCP, and DNS, and statistics | DOS handle functions, from programs; request packets, from SMB.SYS |
| Link | NE2000.SYS, E100.SYS, or RTL8139.SYS: a character device, `ETH` | An Ethernet adapter's frames | ETHX far entries, from TCP.SYS |
| | COM1-COM4 (built in), and optionally a Hayes-compatible modem | SLIP frames (RFC 1055) | IOCTL_COMDEBUG and the port's own interrupt, from TCP.SYS |

Each layer finds the one below it by name, in the driver list (DD_LIST): TCP.SYS looks for `ETH` when it initializes, so an adapter's driver must be loaded first (a DEVICE= line), and SMB.SYS looks for `TCP` each time it connects, so TCP.SYS can be loaded on demand (the first open of `TCP:`, which NET does before it connects a drive).

- **ETH to TCP.SYS**: six far entries follow the adapter driver's DDH (ETHX, in eth.inc): get the adapter's address, send a frame (in two parts, so a header and its data needn't be copied together), start reading, read, and finish a received frame (a piece at a time, from the adapter's memory, so neither driver needs a buffer for a whole frame), and copy the adapter's counters (ETHS).  TCP.SYS polls ETHX_RECV, rather than using the adapter's interrupt.
- **TCP.SYS to programs**: each open of `TCP:`*host*`:`*port* (with `,NOWAIT` for polling, or `,COM`*n* to choose the serial port, which matters only if there's no adapter and no other connection has a port open) is a connection; READ, WRITE, IOCTL_INSTATUS, IOCTL_INSCAN, and CLOSE do what a program expects of a file or a serial port (see [Drivers Loaded on Demand](../dev/#demand-drivers)), and IOCTL_OUTSTATUS fails with the context's last write error, if any, and clears it, as a printer's driver does, which is how COMMAND reports a failed PRINT # (its writes to STDOUT ignore errors).  `TCP::`*port* is a connection that another host makes (see [Listening](#listen)), `TCP:`*host*`:PING` is an echo context instead (see [ICMP](#icmp)), `TCP::RAW` is a raw context, for an adapter's frames (see [Raw Frames](#raw)), and `TCP:` alone is a handle for statistics only.
- **TCP.SYS to SMB.SYS**: SMB.SYS sends TCP.SYS the same request packets that the kernel would, calling its DDH_REQUEST directly, since a driver can't call DOS while the kernel is in the middle of a request.
- **SMB.SYS to the kernel**: a network drive is a volume without a FAT, which the kernel changes with DDC_FILEOP requests, each a DOS function (see [Changing a Volume](../dev/#fileop)), so the kernel still parses paths and keeps every open file's SFB and handles.

### Links {#links}

TCP.SYS chooses its link when it initializes: an `ETH` driver if there is one, or else a COM port (COM2 at 115200 baud, unless its DEVICE= line names another port and its settings).

- **Ethernet**: the adapter is always TCP.SYS's.  Unless its DEVICE= line gives an address (/I:), the first open gets one, along with the network's mask, the gateway's address, and the name server's, from a DHCP server.  Each packet goes to its next hop (the destination, if it's on the same network, or else the gateway), whose Ethernet address TCP.SYS finds with ARP, and it answers ARP requests for its own address.
- **Serial (SLIP)**: TCP.SYS takes the port only while a connection is open, the way DEBUG.COM's driver mode does (an open with MODE_DENY_RW, and then IOCTL_COMDEBUG, which leaves the port to the driver's own interrupt handler), and gives it back when the last connection closes, so other programs (eg, TERM) can use the port in between.  If a modem answers, TCP.SYS dials the gateway first.  The addresses are its switches', or else the defaults (10.0.2.15/24, gateway 10.0.2.2, and name server 10.0.2.3), since a SLIP link has no DHCP.

### Listening {#listen}

An open of `TCP::`*port* (a descriptor without a host) makes a context that listens at the PC's *port*.  The first SYN for that port that doesn't belong to another connection takes the first listening context it finds, which sends the SYN+ACK (to whichever Ethernet address the SYN came from, so it needs no ARP), and the ACK that follows completes the connection.  The SYN+ACK is sent again only if the other host sends its SYN again, and if that host resets the connection first, or doesn't complete it within 5 seconds, the context listens again.  A SYN that finds no listening context is dropped, not refused, so a host that connects while a server is busy tries again by itself.

The open waits for the connection, however long it takes.  With `,NOWAIT`, it returns at once, and a program can have several contexts at the same port, one for each client it can serve: IOCTL_INSTATUS returns zero until a host connects (a WRITE fails until then), and once connected, unlike other NOWAIT connections, it never waits a tick, since the program is expected to check all of its connections and then sleep.  After the end of the data (a read fault), the program closes the handle and opens another.

A descriptor can also give the PC a NetBIOS name, before the port, in the same encoded form that SMB.SYS uses to look one up (see [SMB Driver](../dev/#smb)): a space and 32 letters, two for each of the name's 16 bytes (eg, `TCP:: ECEBFDEJEDEEEPFDCACACACACACACACA:139,NOWAIT` for BASICDOS).  While any connection is open at port 139 (listening or not), TCP.SYS answers queries for that name (RFC 1002, UDP port 137), whether they're broadcast to its network or sent to its address, and whatever the type in the name's 16th byte.  There's one name for the PC, the last one given.  TCP.SYS doesn't register it, so it doesn't notice if another host has the same name, and it doesn't answer node status queries.  Like everything else it receives, queries are processed only during requests, which a server that checks its connections every tick makes often enough.

SERVER.COM (see [SERVER](../../bdman/cmd/external/server/)) is an SMB server that works this way, with 4 connections.  It speaks the core dialect, whose requests are nearly DOS functions, so each client's path becomes one of the server's own (resolving `.` and `..`, and refusing any that leaves the share, any name with a colon, and any that begins with a period), and a file ID is the DOS handle.  DOS's find next needs only the state in the DTA, so the server keeps that for the last 8 unfinished searches, and puts an entry's position in its resume key; if a search is no longer one of the 8, and the client sends its path again (SMB.SYS does), the server begins it again from that position.  Every client's requests are from one program, so DOS's file sharing rules apply between clients as they would between that program's own opens.

It also speaks LANMAN 1.0 (a client that offers both gets this one), with SMB's share-level security, where a password belongs to a share and SESSION SETUP accepts any user, since the core dialect has no users.  A connection's challenge is the number of challenges so far and the date and time, so it's never one that the server has used before, and a client's answer to it is no use on another connection; the server computes its own LM response (see [SMB Driver](../dev/#smb)) and compares them.  A core client's TREE CONNECT has the password itself.  Each connection has a list of the shares that its client has connected to, and any other tree ID is an error, as is a resume key from a search in another share.

Of the requests that LANMAN 1.0 adds, SERVER has those that a file client needs: SESSION SETUP, TREE CONNECT, OPEN, READ, and WRITE ANDX (which can be chained in one message, with the opened file as the rest of the chain's), QUERY and SET INFORMATION2, FIND, FIND UNIQUE, FIND CLOSE, and ECHO.  The others are ERR_INVALID, including raw reads and writes (which the NEGOTIATE reply says it doesn't have), record locks (DOS has none here), COPY and MOVE, and transactions, so it can't list its shares for a client.

### Raw Frames {#raw}

An open of `TCP::RAW` makes a raw context, which gives a program the adapter's frames without changing the ETHX interface or letting programs open `ETH`: TCP.SYS still owns the adapter, and still polls it.  A raw context has no ports or address (so no packet is ever for it), needs no address for the PC (so its open doesn't start DHCP), and has a 2K buffer instead of a connection's 1K, so that it can hold a frame of any length.  There's at most one, so that each frame is read from the adapter once.

Whenever TCP.SYS polls the adapter (in any context's request), each frame goes to the raw context first: a word with its length, its header and data (read from the adapter into the buffer, since the driver's own frame buffer holds only 576 bytes), and a pad byte if the length is odd, so that every frame starts at an even offset (ETHX_READ allows an odd count only for a frame's last read).  A frame that doesn't fit in the buffer's free space is dropped for the raw context only; the rest of TCP.SYS processes it as usual, so a program that reads slowly can't stall other programs' connections.  A write is sent as one frame, exactly as written (14 to 1514 bytes; any other length is a write fault), so the program supplies the header, including the source address.

An adapter's driver loaded with /P puts the adapter in promiscuous mode (and has it accept every group address), so the raw context sees every frame on the segment.  TCP.SYS itself then discards frames that aren't addressed to the adapter, to every host, or to a group before IP and ARP see them; otherwise, while it has no address yet, it would take other hosts' packets as its own.

### ICMP and Statistics {#icmp}

TCP.SYS handles the ICMP messages (RFC 792 and RFC 1122) that a host needs:

- **Echo requests** (pings) to its address are answered in place: the request becomes the reply (the type changes, and the checksum is adjusted rather than recomputed), and goes back to the frame's sender.  Like every received packet, a request is answered only while a request of TCP.SYS's is running (see [Limitations](#limits)).
- **Destination unreachable**: a protocol or port unreachable message (codes 2 and 3) for a TCP connection ends it, so an OPEN fails at once (ERR_ACCDENIED, as for a reset) instead of waiting 5 seconds, and a READ or WRITE fails.  Net and host unreachable messages (codes 0 and 1) are only counted, since RFC 1122 says they may be temporary.
- **Time exceeded** and every other message are counted, and otherwise ignored.

TCP.SYS never sets IP's Don't Fragment bit: its packets are at most 576 bytes, the size that every IPv4 network must carry, so it doesn't need path MTU discovery, and a router may fragment them if it must.  It doesn't reassemble fragments that it receives; they're counted and dropped, so the other end must keep its segments within the MSS that TCP.SYS advertises (536 bytes).

An open of `TCP:`*host*`:PING` makes an echo context: it finds *host* (a name or an address) and its next hop, like any open, but has no connection, so it never waits (as with `,NOWAIT`) and CLOSE just frees it.  Each WRITE sends one echo request, whose data is the WRITE's bytes (at most 548, the rest of a 576-byte packet), whose identifier is the context's local port, and whose sequence number is the next one; each echo reply that matches the identifier and comes from *host* puts its data in the context's receive buffer, for READ (and IOCTL_INSTATUS) as usual.  [PING](../../bdman/cmd/external/ping/) times the replies.

Every layer keeps 16-bit counters, which wrap and are never reset: the adapter's driver keeps ETHS (frames received and sent, and its errors: frames not sent, collisions, CRC and alignment errors, frames missed, receive ring overflows, and bad ring headers; NE2000.SYS reads the DP8390's tally counters and transmit status for them), and TCP.SYS keeps packets received, sent, and with errors (a bad length or checksum) for IP, ICMP, UDP, and TCP, and the reasons that it dropped packets (not its address, fragments, other protocols, unreachable and time exceeded messages, other ICMP messages, TCP resets, segments for no connection or out of order), along with resends and ARP packets.  An IOCTL_RCVCDATA request on any `TCP:` handle (BASIC's `IOCTL$(`*n*`, 3)`) copies them, after the PC's addresses (the IP address, mask, gateway, and name server, 4 bytes each, and the adapter's 6-byte Ethernet address, or zeros on a serial link) and the adapter's ETHS (zeros on a serial link), as an 86-byte record (NS_LEN in tcp.asm); a smaller buffer is DDERR_BADREQ.  [NET STAT](../../bdman/cmd/external/net/#stat) displays them.

### Mode-Independent Drivers {#modeless}

The network drivers follow the same rules as every other driver (see [Mode-Independent Code](../mmu/#modeless)), which is why each one is a single binary for both modes:

- **Ports, or physical addresses**: an NE2000's buffer memory is reached only through its data port (remote DMA), so its driver needs no memory window, and works the same in either mode.  A PRO/100 is a bus master, which reads and writes the PC's memory itself, so E100.SYS gets a block from CPU (CPU_ALLOC), which returns both the block's selector (in real mode, its segment) and its physical address, and gives the adapter only physical addresses (its CU and RU bases are zero), which paging doesn't change (with paging, a selector's base is a linear address, but a block's physical memory is still contiguous).  RTL8139.SYS does the same.  A driver for an adapter with shared memory would get a selector for that memory from CPU (CPU_MAP), which in real mode is just its segment.
- **Interrupts through DDINT_SETVEC**: TCP.SYS hooks a COM port's interrupt that way (in protected mode, that sets the IDT gate), and NE2000.SYS hooks nothing.
- **Driver-to-driver calls through DD_LIST**: each link in the driver list is a driver's code segment (in protected mode, its code alias), and its DDH_DATA is its data segment (or selector), so a far call to an ETHX entry, or to TCP.SYS's DDH_REQUEST, works in either mode.
- **Memory from CPU**: TCP.SYS allocates each connection's context (CPU_ALLOC), and a request's buffer is whatever the kernel passed it, which in protected mode the kernel has already checked.
- **Waiting through DOSUTIL**: a request that waits for the network sleeps (DOS_UTL_SLEEP) or waits for an event (DOS_UTL_WAIT, which an interrupt handler ends with DOS_UTL_ENDWAIT), so other sessions run in the meantime, and DOS_UTL_LOCK makes requests from different sessions take turns, since they share the link and its buffers.

Programs follow the rules for ring 3 (see [Running Programs at Ring 3](../mmu/#ring3)) without trying: they never use a port or an interrupt vector, only handles.

### What Works in Each Mode {#modes}

| | Real mode | Protected mode (80286) | Protected mode (80386) | V86 machine (80386) |
|---|---|---|---|---|
| NE2000.SYS, TCP.SYS, and SMB.SYS | Yes | Yes | Yes | (They run outside the machine, at ring 0) |
| E100.SYS | Yes, on an 80386 or later | (No 80286 has a PCI bus) | Yes | (Likewise) |
| RTL8139.SYS | Yes, on an 80386 or later | (No 80286 has a PCI bus) | Yes | (Likewise) |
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
- **Three adapter drivers**: NE2000.SYS supports only an NE2000 (or a compatible adapter; an NE1000 isn't installed), E100.SYS only an Intel PRO/100 (an 82557, 82558, or 82559, or an 82562 on an ICH2), and RTL8139.SYS only a Realtek RTL8139 (with Realtek's, D-Link's, or Accton's IDs); the last two need the adapter to be on one of the first 16 PCI buses, and use its I/O ports.  Any driver that provides `ETH` and its ETHX entries would work with TCP.SYS as it is.
- **Polling**: TCP.SYS reads frames only while a request is running (eg, a READ waiting for data, or IOCTL_INSTATUS), so frames that arrive in between wait in the adapter's receive ring, which can overflow (the frames are then lost, and TCP resends them).  On a serial link, TCP.SYS holds one frame at a time, stopping the UART's receive interrupt until a request has processed it, which loses nothing in PCjs, whose UART holds the bytes that follow, but on a real PC needs an other end that resends.
- **TCP only**: programs can't send UDP, and the only ICMP messages they can send are echo requests (see [ICMP](#icmp)).  Each connection has a 1K receive buffer, and sends and receives segments of at most 536 bytes (no IP options, and fragments are dropped).  It doesn't keep segments that arrive out of order, resend a FIN, or renew its DHCP lease.
- **SMB.SYS** speaks only SMB's core and LANMAN 1.0 dialects, which current Windows servers don't support, so its server is in practice the PCjs gateway's (see [SMB Server](../dev/#smb-server)), a Samba server that's set to allow LANMAN 1.0 (see [Samba](../../bdman/cmd/external/net/#samba)), or with /N, one from before Windows 2000 (see [SMB Driver](../dev/#smb)).  Its only encrypted password is the LM response (see [SMB Driver](../dev/#smb)), and it provides one drive.
- **Third-party drivers and network software**: see [What Works in Each Mode](#modes).  Packet drivers and ODI drivers are real-mode TSRs that own the adapter's ports and interrupt, which neither real mode (no TSRs) nor a V86 machine (no adapter) gives them.  Their client interfaces are small (eg, ODI's, which a protocol stack finds through INT 2Fh, as the LSL's `LINKSUP$` signature, and then registers a receive handler and sends ECBs), so the obstacle is running the TSRs themselves, not talking to them.

{% include footer.html prev="Device Drivers:../dev/" next="Floating-Point Interface:../fpu/" %}
