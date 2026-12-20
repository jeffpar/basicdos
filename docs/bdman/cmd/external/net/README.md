---
layout: sheet
title: NET
permalink: /docs/bdman/cmd/external/net/
---

{% include header.html %}

> NET USE [*drive*: \\\\*host*\\*share* [*password* \| \*] [/U:*user*] \| *drive*: /D]  
> NET STAT

Connects the network drive to a shared directory (a *share*) on a server, or disconnects it.  The network drive is the drive that [SMB.SYS](../../../cfg/#smb) adds when CONFIG.BD loads it (the drive after the others, eg, D: on a machine with drives A: through C:), and it isn't ready until NET USE connects it.  For example:

	NET USE D: \\BASICDOS.COM\WORK
	NET USE
	D: \\BASICDOS.COM\WORK
	DIR D:

- `NET USE` alone displays the network drive and its connection, or just the drive (eg, `D:`) when it isn't connected.
- `NET USE` *drive*: \\\\*host*\\*share* connects the drive to *share* on *host*, replacing any connection it had.
- `NET USE` *drive*: \\\\*host*\\*share* *password* `/U:`*user* connects it with a password and a user name, if the server needs them (see [Passwords](#passwords)).
- `NET USE` *drive*: `/D` disconnects the drive.

Once connected, the drive works like any other: DIR, CD, MD, RD, COPY, REN, DEL, ATTRIB, and programs can find, create, open, read, and write its files.  The server keeps the files, so it decides what's allowed (eg, a file that the server can't change is read-only).

The server is reached through the same TCP driver as [FETCH](../fetch/#the-network), so *host* is a host name or an address on the BASIC-DOS network, and the server must speak one of the SMB protocol's two oldest dialects, the original "core" dialect or LANMAN 1.0, on port 445, or with SMB.SYS's [/N switch](../../../cfg/#smb), on port 139, where *host* can also be the server's NetBIOS name (eg, `NET USE D: \\SERVER\WORK`).  The network's gateway has an SMB server of its own (see [SMB Server](#smb-server)), another BASIC-DOS computer can run [SERVER](../server/), and a Samba server can be set to allow LANMAN 1.0 (see [Samba](#samba)); current Windows servers speak neither.

### Passwords {#passwords}

A server has either users, who each log in with their own password, or shares that each have a password, so a connection may need a user name and password, only a password, or nothing at all.  The password follows the share, and /U: gives the user name:

	NET USE D: \\SERVER\WORK SECRET /U:PAT

With `*` instead of a password, NET asks for it, without displaying what's typed:

	NET USE D: \\SERVER\WORK * /U:PAT
	Password:

A user name or password can have up to 20 characters, and neither can contain a blank (though a password typed at the prompt can).  Without /U:, the user is GUEST, if the server has users.

If the server asks for encryption, the password is never sent: the server sends a random challenge, and gets back the challenge encrypted with the password.  That method, which is LAN Manager's, uses only a password's first 14 characters, ignores their case, and can be broken easily today, so don't use a password that matters anywhere else.  A server that doesn't ask for encryption (eg, any that speaks only the core dialect) gets the password as it was typed.

### Statistics {#stat}

`NET STAT` displays the network's addresses (the PC's, the network's mask, the gateway's, and the name server's, which may have come from a DHCP server; see [TCP.SYS](../../../cfg/#tcp)) and the network adapter's address, or `none (serial link)`, and then the counters that the adapter's driver and TCP.SYS have kept since the system started: the packets received and sent at each layer, the errors, and the reasons that packets were dropped.  For example:

	Address     10.0.2.15
	Mask        255.255.255.0
	Gateway     10.0.2.2
	Name server 10.0.2.3
	Adapter     00:00:E8:50:43:4A
	      Received      Sent    Errors
	ETH         15        19         0
	IP          12        16         0
	ICMP         7         8         0
	UDP          2         2         0
	TCP          3         6         0
	ARP          3         3
	ETH: 0 collisions, 0 missed, 0 overflows, 0 bad frames
	ERR: 0 send errors, 0 CRC errors, 0 alignment errors
	IP: 0 not ours, 0 fragments, 0 other protocols, 0 resends
	ICMP: 1 unreachable, 0 time exceeded, 0 other
	TCP: 0 resets, 1 dropped (no connection, or out of order)

- **ETH** (Ethernet): frames, and the adapter's counts of collisions, frames it missed (no room in its buffer), receive buffer overflows (whose frames are lost), and frames whose header in the buffer wasn't valid.  Its **ERR** line counts frames it couldn't send (eg, too many collisions), and frames received with a bad CRC or alignment (often a bad cable or connection).  An error counts only frames that weren't received or sent, so the error column is the sum of the send errors, CRC errors, and alignment errors.
- **IP**: packets, and the errors: packets that were too short or had a bad checksum.  The packets dropped are those not addressed to the PC, fragments (TCP.SYS doesn't reassemble them, so the other end must send packets that fit in a frame), and other protocols; resends are TCP segments and other packets that TCP.SYS sent again after getting no answer.
- **ICMP**, **UDP**, and **TCP**: each protocol's packets, and those with a bad checksum or length.  ICMP messages include echo requests (which TCP.SYS answers) and replies (see [PING](../ping/)), unreachable messages (a host, protocol, or port that can't be reached; for a connection's port or protocol, its OPEN or READ fails), time exceeded (a packet that was routed too far), and any other message.  TCP's resets are connections that the other end refused or ended, and dropped segments are those for no open connection, or not the next ones expected (the other end resends them).
- **ARP**: requests and replies (see [TCP.SYS](../../../cfg/#tcp)).

The counters are 16-bit numbers, which start over at 0 after 65535.  On a serial link, there's no adapter, so the Ethernet counters are all 0.

### SMB Server

The gateway's SMB server answers at basicdos.com (and any other of its own host names), and with SMB.SYS /N, also by its NetBIOS name, BASICDOS, and its shares are directories that the gateway was given.  With pc.js, the gateway's `--share=`*name*`=`*directory* option shares a directory of the host computer as *name* (separate several shares with commas; without *name*`=`, a share is named after its directory), for anyone to read and write:

	pc.js ibm5160 --com2="node tools/net/gateway.js --share=WORK=/home/user/dos"

Only the names that are valid DOS names (8 characters and an extension of up to 3, in any case) are visible on the drive, and a file's read-only attribute is whether the host lets its owner write it; its other attributes last only as long as the gateway runs.  The option can also share a PCjs disk image (a .json file, eg, `--share=GAMES=games.json`), whose changes are kept in memory, not in the image.

On this site's demo pages that have a network (eg, [Networking](/machines/demos/bd/net/pc/)), the server has two shares: WORK, whose files (up to 8Mb) are kept in your browser, so they're still there the next time you open any of those pages, and GAMES, whose folders are disks from the PCjs diskette library (CASTLE, with Castle Adventure, and MORIA, with Moria); a game can save its files there, but they last only as long as the page.  Every machine on a page connects to the same server, so on the [Shared Network Drive](/machines/demos/bd/net/shared/at/) demo, two machines side by side can use each other's files.

A page's machines can use your computer's directories, too, if the page comes from a web server on the same computer (eg, a local copy of this site).  Start the gateway with `--ws=`*port* instead of connecting it to pc.js, and add `#gateway=` and its address to the page's (and reload the page, if it was already open):

	node tools/net/gateway.js --ws=5151 --share=WORK=/home/user/dos

	http://localhost:4040/machines/demos/bd/net/at/#gateway=ws://localhost:5151

The machines then use that gateway's network instead of the page's, so its shares are the only ones (see [The Network](../fetch/#the-network)).  If the gateway isn't running, NET USE can't find the server, but you can start (or restart) the gateway without reloading the page; connect the drive again afterward.

### Samba {#samba}

Samba refuses the core dialect, and by default it also refuses LANMAN 1.0 and its passwords.  These lines in the [global] section of a server's smb.conf allow them (for every client, so use them only on a network that you trust):

	server min protocol = LANMAN1
	lanman auth = yes
	ntlm auth = ntlmv1-permitted

A user's password must be set (with `smbpasswd`) after `lanman auth` is, since Samba keeps the form of it that LANMAN 1.0 uses only then.  A share that allows guests (`guest ok = yes`) needs no password if `map to guest = Bad User` is also set.  This was tested with Samba 4.25.

Samba makes up a short name for any file whose name isn't a valid DOS name (eg, `LO7JQ0~4.TXT`).

### Limits

Each file system request is a message to the server and a reply, so the drive is much slower than a local one, and while a request waits for the server, every session waits.  CTRL-C stops a program between requests (or, in a long read or write, between its messages, which displays a `Read fault` or `Write fault` error), and the drive stays connected, unless the server has stopped answering.  If the server doesn't answer for 30 seconds (or 5 seconds, after a CTRL-C), the request fails (eg, with a `Not ready` error) and the drive is disconnected, so use NET USE to connect it again.  A connection can have 15 files open at once.  FCBs can open, read, and write files on the drive, but not create, delete, or rename them, and the drive can't be opened as a volume (eg, by [CHKDSK](../chkdsk/) or [FORMAT](../format/)).

### Errors

If SMB.SYS isn't loaded, NET displays `SMB.SYS not installed`, and if it can't load TCP.SYS, it displays `Unable to find TCP.SYS` (ERRORLEVEL 53) or `Unable to load TCP.SYS`.  If *host* can't be found, NET displays `Unable to find` *host* (ERRORLEVEL 53), and if it refuses the connection or doesn't answer, `Unable to connect to` *host* (ERRORLEVEL 71); either way, the drive keeps any connection it had.  If the server has no such share, NET displays `Unable to find` \\\\*host*\\*share* (ERRORLEVEL 75), and if it refuses the password (or a missing one), or doesn't let the user use the share, `Access denied to` \\\\*host*\\*share* (ERRORLEVEL 70); either way, the drive is left disconnected.  A *drive* that isn't the network drive is `Invalid drive` (ERRORLEVEL 77), and a drive with open files can't be connected again or disconnected: `Files are open on` *drive* (ERRORLEVEL 70).  Any other failure is `Unable to connect` *drive*.  An unknown switch, a missing or extra operand, a user name or password that's too long, or a share name without two backslashes, a host, a backslash, and a name is a [usage error](../../#usage-errors).

A request that fails on the drive itself, because it isn't connected or the connection was lost, is a `Not ready` error, which (as for a diskette drive without a diskette) asks `Abort, Retry, Fail?`.

Source: [NET.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/NET.BAS)

{% include footer.html prev="MSDOS:../msdos/" next="PING:../ping/" %}
