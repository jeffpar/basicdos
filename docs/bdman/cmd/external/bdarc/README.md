---
layout: sheet
title: BDARC
permalink: /docs/bdman/cmd/external/bdarc/
---

{% include header.html %}

> BDARC DIR *archive* [/S]  
> BDARC COPY *archive* [*output*] [/S] [/Y]

Lists the files in an ARC or ZIP file, or extracts them.  There's usually no need to run it by name, since [DIR /X and COPY /X](../../disk/#archives) run it: `DIR FOO.ZIP/X` is the same as `BDARC DIR FOO.ZIP`.  DIR and COPY need `/X` to treat a file as an archive, but since that's all BDARC does, `/X` is implied here (and has no effect if it's used).

*archive* is the name of the ARC or ZIP file, which can be followed by the path of a directory or file in it, including wildcards (eg, `FOO.ZIP\SRC\*.ASM`).  Without `/S`, only the files in that directory (or at the top of the archive) are listed or extracted.  For example:

	DIR FOO.ZIP/X
	Directory of FOO.ZIP

	README   TXT        5 12-19-26  8:39a
	SUB1            <DIR>
	SUB2            <DIR>
	       3 files          5 bytes

	COPY FOO.ZIP/X/S SUBDIR
	README.TXT
	SUB1\ONE.TXT
	SUB1\DEEP\TWO.ASM
	SUB2\THREE.TXT

The options are:

- `/S`: includes the files in subdirectories, and for COPY, creates the output directory and its subdirectories
- `/Y`: overwrites files without asking

Like COPY, BDARC COPY asks before overwriting a file (`Y` for yes, `N` to skip the file, or `A` for yes to all), unless `/Y` is used, or COPY `/X` is run by a BAT or BAS file or by COMMAND /C.  Each extracted file gets the date and time that the archive has for it.

### Archives

BDARC tells ARC and ZIP files apart by their contents, not their names, and it can also read a self-extracting ZIP file (eg, `DIR FOO.EXE/X`).  It supports every method that the original utilities used:

- ARC files: stored, packed, squeezed, crunched (all four versions), and squashed (the methods of SEA's ARC and PKWARE's PKARC)
- ZIP files: stored, shrunk, reduced (all four levels), imploded, and deflated (the methods of PKZIP 0.9 through 2.x)

Other methods (eg, the ones that newer programs use for very large files) aren't supported, and neither are encrypted files, archives split across several disks, or archives of 4Gb or more.

Names in a ZIP file that aren't valid in BASIC-DOS are changed to fit: a name is shortened to 8 characters, and its extension to 3, and any character that can't be in a name becomes an underscore.  Two long names can become the same name, and then COPY asks whether to overwrite the first file with the second.  BDARC never extracts a file outside the output directory, even if its name in the archive begins with a drive, `\`, or `..`.

### Errors

If a file can't be extracted, BDARC reports it, goes on to the next one, and ends with ERRORLEVEL 1:

- `Data error in` *file*: the file is damaged (its contents don't match the archive's checksum); what was extracted isn't deleted
- `Unable to decrypt` *file*
- `Unable to decompress` *file*: it uses a method that isn't supported

Other errors end the command, also with ERRORLEVEL 1:

- `Unable to find` *archive*, if there's no such file, or nothing in it matches
- `Invalid file format`, if it isn't an ARC or ZIP file
- `Unable to write` *file*, if the output drive fills up (what was written of that file isn't deleted)

An unknown switch or a missing or extra name is a [usage error](../../#usage-errors).  BDARC needs about 50K of free memory, so on a machine with only 64K, it displays `Not enough memory`.

Source: [bdarc.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/arc/bdarc.asm) and the other files in [src/os/util/arc](https://github.com/jeffpar/basicdos/tree/main/src/os/util/arc)

{% include footer.html prev="ATTRIB:../attrib/" next="CHKDSK:../chkdsk/" %}
