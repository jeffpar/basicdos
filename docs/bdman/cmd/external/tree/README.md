---
layout: sheet
title: TREE
permalink: /docs/bdman/cmd/external/tree/
---

{% include header.html %}

> TREE [*drive*:][*path*] [/F] [/A]

Displays the directories below *path* (or the current directory), each one connected to its parent by line-drawing characters.

- `/A` uses ASCII characters instead (eg, for a printer)
- `/F` lists each directory's files, too, before its subdirectories

If there are no subdirectories, TREE displays `No subdirectories exist`.

	TREE C:\ /A
	Directory PATH listing for Volume BD-20MB
	C:\
	+---BD
	|   +---BAS
	|   +---BIN
	|   +---DEMOS
	|   |   \---WOLF3D
	|   +---DLL
	|   +---FNT
	|   +---SAMPLES
	|   \---SYS
	+---SRC
	|   +---BOOT
	|   |   \---OBJ
	|   +---CMD
	|   |   \---OBJ
	...

If a tree is too wide or too deep for TREE to follow, it lists what it can, then displays `Too many subdirectories`, and ERRORLEVEL is set to 1.  A drive that doesn't exist displays `Invalid drive`, and an unknown switch, or a second path, is a [usage error](../../#usage-errors).

Source: [TREE.BAS](https://github.com/jeffpar/basicdos/blob/main/src/os/util/bas/TREE.BAS)

{% include footer.html prev="TR:../tr/" next="UNIQ:../uniq/" %}
