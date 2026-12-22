---
layout: sheet
title: LINK
permalink: /docs/bdman/cmd/external/link/
---

{% include header.html %}

> LINK [*objects* [,*program* [,*map* [,*libraries* [,*definitions*]]]]]

LINK is Microsoft Segmented-Executable Linker 5.01.17, from the Windows 3.1
Device Development Kit.  It combines one or more object modules into an MS-DOS
(MZ) program, or, with a definitions file, a segmented (NE) program or library.
If a field is omitted, LINK prompts for it; a semicolon after the last field
accepts the remaining defaults.

The definitions file controls the NE program's name, segments, imports,
exports, and protected-mode attributes.  BASIC-DOS uses LINK to build its
MS-DOS programs, and its NE files, such as **TESTS\\MISC\\PRIMES.EXE** (from
**SRC\\TESTS\\MISC\\PRIMES.DEF**) and the libraries in **BD\\DLL**.  The
`/ALIGN:` switch follows the program field (for example,
`PRIMES.EXE/ALIGN:16`) and selects a power-of-two segment alignment.

The hard disk demo provides LINK in **TOOLS\BIN**.  It's an NE executable that
runs at ring 3 in protected mode, and through an NE loader stub in real mode,
and its banner ends in `Version 5.01.17BD`.

The unmodified Microsoft executable is
[LINK.EXE](https://github.com/jeffpar/basicdos/blob/main/src/tools/dos/bin/LINK.EXE),
and [mkne.js](https://github.com/jeffpar/basicdos/blob/main/tools/misc/mkne.js)
creates the BASIC-DOS conversion.

{% include footer.html prev="LABEL:../label/" next="LS:../ls/" %}
