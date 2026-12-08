---
layout: sheet
title: NET
permalink: /docs/bdman/cmd/external/net/
---

{% include header.html %}

> NET USE [*drive*: \\\\*host*\\*share* | *drive*: /D]

Connects the network drive to a shared directory (a *share*) on a server, or disconnects it.  The network drive is the drive that [SMB.SYS](../../../cfg/#smb) adds when CONFIG.SYS loads it (the drive after the others, eg, D: on a machine with drives A: through C:), and it isn't ready until NET USE connects it.  For example:

	NET USE D: \\BASICDOS.COM\WORK
	NET USE
	D: \\BASICDOS.COM\WORK
	DIR D:

- `NET USE` alone displays the network drive and its connection, or just the drive (eg, `D:`) when it isn't connected.
- `NET USE` *drive*: \\\\*host*\\*share* connects the drive to *share* on *host*, replacing any connection it had.
- `NET USE` *drive*: `/D` disconnects the drive.

Once connected, the drive works like any other: DIR, CD, MD, RD, COPY, REN, DEL, ATTRIB, and programs can find, create, open, read, and write its files.  The server keeps the files, so it decides what's allowed (eg, a file that the server can't change is read-only).

The server is reached through the same TCP driver as [FETCH](../fetch/#the-network), so *host* is a host name or an address on the BASIC-DOS network, and the server must speak the SMB protocol's original "core" dialect, on port 445; current Windows and Samba servers no longer do, but the network's gateway has an SMB server of its own (see [SMB Server](#smb-server)).

### SMB Server

The gateway's SMB server answers at basicdos.com (and any other of its own host names), and its shares are directories that the gateway was given.  With pc.js, the gateway's `--share=`*name*`=`*directory* option shares a directory of the host computer as *name* (separate several shares with commas; without *name*`=`, a share is named after its directory), for anyone to read and write:

	pc.js ibm5160 --com2="node tools/net/gateway.js --share=WORK=/home/user/dos"

Only the names that are valid DOS names (8 characters and an extension of up to 3, in any case) are visible on the drive, and a file's read-only attribute is whether the host lets its owner write it; its other attributes last only as long as the gateway runs.  The option can also share a PCjs disk image (a .json file, eg, `--share=GAMES=games.json`), whose changes are kept in memory, not in the image.

On this site's demo pages that have a network (eg, [Networking](/machines/demos/bd/net/pc/)), the server has two shares: WORK, whose files (up to 8Mb) are kept in your browser, so they're still there the next time you open any of those pages, and GAMES, whose folders are disks from the PCjs diskette library (CASTLE, with Castle Adventure, and MORIA, with Moria); a game can save its files there, but they last only as long as the page.  Every machine on a page connects to the same server, so on the [Shared Network Drive](/machines/demos/bd/net/shared/at/) demo, two machines side by side can use each other's files.

### Limits

Each file system request is a message to the server and a reply, so the drive is much slower than a local one, and while a request waits for the server, every session waits.  A connection can have 15 files open at once, and the drive keeps track of up to 32 subdirectories that it has seen (eg, listed by DIR, or named in a path); one seen past that limit appears empty (and can't be changed) until the drive is connected again.  FCBs can open, read, and write files on the drive, but not create, delete, or rename them, and the drive can't be opened as a volume (eg, by [CHKDSK](../chkdsk/) or [FORMAT](../format/)).

### Errors

If SMB.SYS isn't loaded, NET displays `SMB.SYS not installed`.  If *host* can't be found, NET displays `Unable to find` *host* (ERRORLEVEL 53), and if it refuses the connection or doesn't answer, `Unable to connect to` *host* (ERRORLEVEL 70 or 71).  If the server has no such share, NET displays `Unable to find` \\\\*host*\\*share* (ERRORLEVEL 75).  A *drive* that isn't the network drive is `Invalid drive` (ERRORLEVEL 77), and a drive with open files can't be connected again or disconnected: `Files are open on` *drive* (ERRORLEVEL 70).  Any other failure is `Unable to connect` *drive*.  An unknown switch, a missing or extra operand, or a share name without two backslashes, a host, a backslash, and a name is a [usage error](../../#usage-errors).

A request that fails on the drive itself, because it isn't connected or the connection was lost, is a `Not ready` error, which (as for a diskette drive without a diskette) asks `Abort, Retry, Fail?`.

Source: [NET.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/NET.BAS)

{% include footer.html prev="MSDOS:../msdos/" next="SED:../sed/" %}
