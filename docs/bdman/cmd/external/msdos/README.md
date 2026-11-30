---
layout: sheet
title: MSDOS
permalink: /docs/bdman/cmd/external/msdos/
---

{% include header.html %}

> MSDOS [*program* [*arguments*]]

Runs *program* (any command, including a BAT file, since MSDOS runs it as `COMMAND /C` *program* [*arguments*]), or without one, a command shell (until `EXIT`), with DOS services that some real-mode programs need but BASIC-DOS doesn't provide itself.  So far, there's one: Load Overlay (DOS function 4B03h), which programs built with Borland C use to replace themselves with another program (the C runtime's `exec` functions).  For example, the VIEW program on the Simtel CD-ROMs unzips a file by replacing itself with UNZIP, so on a Simtel disc, run `MSDOS GO` instead of `GO`, or run `MSDOS` and then `GO`.  Without MSDOS, such a program fails when it tries to run the other one, usually after it has released its own memory, so it just ends (VIEW displays a few garbage characters first).

MSDOS provides these services in real mode, by hooking INT 21h for as long as it runs (so programs in other sessions get them, too), and BASIC-DOS removes the hook when MSDOS ends, however it ends (eg, CTRL-ALT-DEL or [KILL](../../internal/kill/)).  In protected mode, MSDOS simply runs the command: protected mode can't load the real-mode programs that need these services, and a [V86](../v86/) machine provides them itself.  Any switch before *program* is a [usage error](../../#usage-errors).

ERRORLEVEL is set to the command's exit code (COMMAND's, which is the program's), or 1 if MSDOS couldn't run COMMAND.COM (which it finds through COMSPEC in its environment).

Source: [msdos.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/misc/msdos.asm)

{% include footer.html prev="MORE:../more/" next="SED:../sed/" %}
