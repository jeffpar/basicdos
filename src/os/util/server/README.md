## BASIC-DOS SMB Server

This directory contains the sources for `SERVER.COM` (`SERVER path[=name][,password]... [/N[:name]] [/R]`), a file server for SMB's core dialect and LANMAN 1.0, which BASIC-DOS's SMB.SYS (see [smb](../../dd/smb/)) and other old SMB clients speak.  `server.asm` sets up the shares and connections (TCP.SYS's `TCP::port,NOWAIT`, which waits for a client to connect) reads each client's messages, and checks LANMAN passwords (with `lmresp.inc`, as SMB.SYS does), and `srvcmd.asm` carries out their commands.
