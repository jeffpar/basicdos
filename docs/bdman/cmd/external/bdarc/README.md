---
layout: sheet
title: BDARC
permalink: /docs/bdman/cmd/external/bdarc/
---

{% include header.html %}

> BDARC DIR *archive* [/F] [/N] [/R] [/S] [/T] [/V] [/W] [/Z]  
> BDARC COPY *archive* [*output*] [/S] [/Y]

Lists the files in an ARC or ZIP file, or extracts them.  There's usually no need to run it by name, since [DIR and COPY](../../disk/#archives) run it when their input is an archive followed by the path character: `DIR FOO.ZIP\` is the same as `BDARC DIR FOO.ZIP\`.  DIR and COPY need the path character, to tell an archive's contents from the archive itself, but since BDARC only works with their contents, it's optional here (eg, `BDARC DIR FOO.ZIP`).

*archive* is the name of the ARC or ZIP file, which can be followed by the path of a directory or file in it, including wildcards (eg, `FOO.ZIP\SRC\*.ASM`).  Without `/S`, only the files in that directory (or at the top of the archive) are listed or extracted.  For example:

	DIR FOO.ZIP\
	Directory of FOO.ZIP

	README   TXT         5 12-19-26  8:39a
	SUB1             <DIR>
	SUB2             <DIR>
	       3 files          5 bytes

	COPY FOO.ZIP\ SUBDIR /S
	README.TXT
	SUB1\ONE.TXT
	SUB1\DEEP\TWO.ASM
	SUB2\THREE.TXT

The options are the same as [DIR](../../disk/#dir)'s and [COPY](../../disk/#copy)'s:

- `/F`: lists only the full name of each file (eg, `C:\FOO.ZIP\SUB1\ONE.TXT`), one per line
- `/N`, `/T`, or `/Z`: sorts the files in each directory by name, by date and time (newest first), or by size (largest first); with `/S`, `/N` also sorts the directories by name
- `/R`: reverses the sorted files in each directory
- `/S`: includes the files in subdirectories, and for COPY, creates the output directory and its subdirectories
- `/V`: tests each file listed, by decompressing it without writing it anywhere, and displays its CRC-32 after the time (the same one that [DIR /V](../../disk/#dir) displays for the extracted file), if what it checked (an ARC file's 16-bit CRC, or a ZIP file's 32-bit CRC) was correct
- `/W`: lists only names, in columns
- `/Y`: overwrites files without asking

Only one of `/N`, `/T`, and `/Z`, and only one of `/F`, `/V`, and `/W`, can be used.  Without a sort option, files are listed in the order that they're in the archive, and a directory whose files aren't together is listed more than once; with one, all of a directory's files are listed together.

Like COPY, BDARC COPY asks before overwriting a file (`Y` for yes, `N` to skip the file, or `A` for yes to all), unless `/Y` is used, or the COPY is in a BAT or BAS file or run by COMMAND /C.  Each extracted file gets the date and time that the archive has for it.

### Archives

BDARC tells ARC and ZIP files apart by their contents, not their names, and it can also read a self-extracting ZIP file (eg, `DIR FOO.EXE\`).  It supports every method that the original utilities used:

- ARC files: stored, packed, squeezed, crunched (all four versions), and squashed (the methods of SEA's ARC and PKWARE's PKARC)
- ZIP files: stored, shrunk, reduced (all four levels), imploded, and deflated (the methods of PKZIP 0.9 through 2.x)

Other methods (eg, the ones that newer programs use for very large files) aren't supported, and neither are encrypted files, archives split across several disks, or archives of 4Gb or more.

Names in a ZIP file that aren't valid in BASIC-DOS are changed to fit: a name is shortened to 8 characters, and its extension to 3, and any character that can't be in a name becomes an underscore.  Two long names can become the same name, and then COPY asks whether to overwrite the first file with the second.  BDARC never extracts a file outside the output directory, even if its name in the archive begins with a drive, `\`, or `..`.

### Errors

If a file can't be extracted (or tested, with `/V`), BDARC reports it, goes on to the next one, and ends with ERRORLEVEL 1:

- `Data error in` *file*: the file is damaged (its contents don't match the archive's checksum); what was extracted isn't deleted
- `Unable to decrypt` *file*
- `Unable to decompress` *file*: it uses a method that isn't supported

Other errors end the command, also with ERRORLEVEL 1:

- `Unable to find` *archive*, if there's no such file, or nothing in it matches
- `Invalid file format`, if it isn't an ARC or ZIP file
- `Unable to write` *file*, if the output drive fills up (what was written of that file isn't deleted)

An unknown switch or a missing or extra name is a [usage error](../../#usage-errors).  BDARC needs about 53K of free memory, so on a machine with only 64K, it displays `Not enough memory`.  It also displays that if it runs out of memory for sorting an archive's files: it uses up to 64K more for that, which is enough for 3,000 files or more.

Source: [bdarc.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/arc/bdarc.asm) and the other files in [src/os/util/arc](https://github.com/jeffpar/basicdos/tree/main/src/os/util/arc)

{% include footer.html prev="ATTRIB:../attrib/" next="CHKDSK:../chkdsk/" %}
