---
layout: sheet
title: SERVER
permalink: /docs/bdman/cmd/external/server/
---

{% include header.html %}

> SERVER *path*[=*name*][,*password*]... [/N[:*name*]] [/R]

Shares directories with other computers on the network, so that they can use the files as if they were on a drive of their own (eg, with [NET USE](../net/)).  SERVER is an SMB file server, which runs until CTRL-C ends it, and displays the address that other computers connect to:

	SERVER C:\WORK C:\GAMES=FUN /R
	Server is at 192.168.1.50

Each *path* is a directory or a drive (eg, `C:`), and up to 8 can be shared.  The share's name is *name*, or else the last name in the path (or the drive's letter), so the example above shares WORK and FUN, and on another BASIC-DOS computer, `NET USE D: \\192.168.1.50\WORK` connects drive D: to the first one.

- `/N` uses port 139 instead of 445, for clients that need NetBIOS sessions (any SMB client from before Windows 2000, or SMB.SYS with its own [/N switch](../../../cfg/#smb)), and answers when one of them looks for the server by name: *name* is the server's NetBIOS name (up to 15 characters, in upper or lower case), or BASICDOS if there's no *name* (see [Names](#names)).
- `/R` shares the directories for reading only; a client that tries to change anything is refused.

On the [release diskettes](/disks/release/), SERVER.COM is in Disk 2's BD\\BIN directory, so with Disk 2 in drive B:, run `B:\BD\BIN\SERVER`.

**Anyone on the network can use a share that has no password** (see [Passwords](#passwords)), and without /R, can change or delete its files, so use SERVER only on a network that you trust.  A client can't reach anything outside of the directories that are shared.

To keep using the computer in the meantime, run the server in a session of its own: `START /B SERVER C:\WORK` (see [START](../../system/#start)), which [KILL](../../system/#kill) ends.

The network is whichever one [TCP.SYS](../../../cfg/#tcp) uses, so a computer with a network adapter needs the adapter's driver in BDSYS.  A server should have an address that doesn't change, so give TCP.SYS one with its /I: switch, unless the network's DHCP server always gives it the same one.

### Names {#names}

Clients from before Windows 2000 know a server by its NetBIOS name instead of its address, and find it by asking every computer on the network which one has that name.  With `/N`, SERVER's name is whatever follows the colon:

	SERVER C:\WORK /N:OFFICE

On another BASIC-DOS computer, whose SMB.SYS also has [/N](../../../cfg/#smb), `NET USE D: \\OFFICE\WORK` connects to it.  Without a name, as in `SERVER C:\WORK /N`, it's BASICDOS.

Every computer on the network must have a different name, and SERVER doesn't check that no other one has the same name, so when there are several servers, give each one its own.  The question reaches only the computers on the server's own network, so a client anywhere else needs the server's address.  SERVER accepts a connection no matter which name the client uses.

### Passwords {#passwords}

A *password* after a comma is needed to connect to that share, and each share can have its own.  For example, this shares WORK with anyone who knows its password, and GAMES with everyone:

	SERVER C:\WORK,SECRET C:\GAMES

On another BASIC-DOS computer, `NET USE D: \\192.168.1.50\WORK SECRET` connects to it (or with `*` instead of the password, NET USE asks for it).  A password is up to 14 characters, without blanks, colons, or any character that has a special meaning on a command line (eg, `|` or `>`), and upper and lower case are the same.  It belongs to the share, not to a user, so any user name that a client sends is ignored.

Most clients, including BASIC-DOS's, send a password encrypted, in a form that's different for each connection, but one that speaks only the core dialect (see [Clients](#clients)) sends it as is.  The encryption is the original LAN Manager's, which is weak by today's standards, and the files themselves aren't encrypted at all, so a password keeps out other people on a network that you trust, but doesn't make an untrusted one safe.  The password is also visible on the server's screen when you type the command.

### Clients {#clients}

A client must speak one of the two oldest dialects of the SMB protocol: the "core" dialect ("PC NETWORK PROGRAM 1.0"), or LANMAN 1.0 (which DOS and Windows 9x clients call "MICROSOFT NETWORKS 3.0"), as BASIC-DOS's own [SMB.SYS](../../../cfg/#smb) does.  Older DOS, Windows, and OS/2 network clients offer one or both, but they haven't been tested; current versions of Windows and macOS support neither.

Samba's smbclient (tested with version 4.25) works if its smb.conf has these lines in the [global] section; it sees files' times as if the server's clock were set to UTC:

	client min protocol = LANMAN1
	client lanman auth = yes
	client ntlmv2 auth = no

A client that connects by name needs `/N` (see [Names](#names)), and the name of one of the shares, since SERVER can't list its shares, or appear in a list of the network's computers (eg, Windows' Network Neighborhood).

Up to 4 clients can be connected at once, and any more wait until one disconnects.  A client that's turned off without disconnecting keeps its connection until SERVER is restarted.  All of the clients together can have about 10 files open at once.

Clients' requests are handled one at a time, and one that fails (eg, because a diskette isn't ready) is an error on the client, not on the server.

### With PCjs

With pc.js, the network gateway's `--listen=`*port*`:`*port* option connects a port of the host computer to one of the PC's, so that a program on the host can be a client (here, at port 4450 of the host):

	pc.js ibm5160 --com2="node tools/net/gateway.js --listen=4450:445"

Only programs on the host itself can connect, unless an address to listen at comes first (eg, `--listen=0.0.0.0:4450:445` for any computer that can reach the host).

### Errors

If a *path* isn't a directory, SERVER displays `Unable to find` *path* (or `Invalid drive`), and if the network isn't available, `Unable to find TCP.SYS`, `Unable to load TCP.SYS`, or `Unable to open TCP:` (eg, if there's no DHCP server to provide an address); in each case, it ends with ERRORLEVEL 1.  An unknown switch, no path at all, too many of them, or a name (after `/N:`) or password that's empty or too long is a [usage error](../../#usage-errors).

Source: [server.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/server/server.asm), [srvcmd.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/server/srvcmd.asm), and [lmresp.inc](https://github.com/jeffpar/basicdos/blob/main/src/os/inc/lmresp.inc)

{% include footer.html prev="SED:../sed/" next="SLEEP:../sleep/" %}
