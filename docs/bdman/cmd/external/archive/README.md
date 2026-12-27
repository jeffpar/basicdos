---
layout: sheet
title: ARCHIVE
permalink: /docs/bdman/cmd/external/archive/
---

{% include header.html %}

> ARCHIVE DIR *archive* [/F] [/N] [/R] [/S] [/T] [/V] [/W] [/Z]  
> ARCHIVE COPY *archive* [*output*] [/S] [/Y]  
> ARCHIVE COPY *input* *archive* [/S] [/Y]  
> ARCHIVE TYPE *archive*  
> ARCHIVE LOAD *archive*

Lists the files in an ARC or ZIP file, extracts them, displays their contents, or adds files to it.  It can also list, extract, and display the files in a [disk image](#disk-images) (an IMG file).  There's usually no need to run it by name, since [DIR, COPY, and TYPE](../../disk/#archives) run it when their input (or COPY's output) is an archive followed by the path character: `DIR FOO.ZIP\` is the same as `ARCHIVE DIR FOO.ZIP\`.  They need the path character, to tell an archive's contents from the archive itself, but since ARCHIVE only works with their contents, it's optional for its input (eg, `ARCHIVE DIR FOO.ZIP`).

*archive* is the name of the ARC or ZIP file, which can be followed by the path of a directory or file in it, including wildcards (eg, `FOO.ZIP\SRC\*.ASM`).  Without `/S`, only the files in that directory (or at the top of the archive) are listed, extracted, or displayed.  A listing shows each file's compressed size in parentheses after its size, unless the console has fewer than 53 columns.  For example:

	DIR FOO.ZIP\
	Directory of FOO.ZIP

	README   TXT          5          (5) 12-19-26  8:39a
	SUB1              <DIR>
	SUB2              <DIR>
	       1 files           5 bytes

	COPY FOO.ZIP\ SUBDIR /S
	README.TXT
	SUB1\ONE.TXT
	SUB1\DEEP\TWO.ASM
	SUB2\THREE.TXT

The options are the same as [DIR](../../disk/#dir)'s and [COPY](../../disk/#copy)'s:

- `/F`: lists only the full name of each file (eg, `C:\FOO.ZIP\SUB1\ONE.TXT`), one per line, followed by the total files and bytes
- `/N`, `/T`, or `/Z`: sorts the files in each directory by name, by date and time (newest first), or by size (largest first); with `/S`, `/N` also sorts the directories by name
- `/R`: reverses the sorted files in each directory
- `/S`: includes the files in subdirectories, and for DIR, displays the total files and bytes after the last directory's; for COPY, creates the output directory and its subdirectories
- `/V`: tests each file listed, by decompressing it without writing it anywhere, and displays its CRC-32 between the sizes and the date (the same one that [DIR /V](../../disk/#dir) displays for the extracted file), if what it checked (an ARC file's 16-bit CRC, or a ZIP file's 32-bit CRC) was correct
- `/W`: lists only names, in columns
- `/Y`: overwrites files without asking

Only one of `/N`, `/T`, and `/Z`, and only one of `/F`, `/V`, and `/W`, can be used.  Without a sort option, files are listed in the order that they're in the archive, and a directory whose files aren't together is listed more than once; with one, all of a directory's files are listed together.

Like COPY, ARCHIVE COPY asks before overwriting a file (`Y` for yes, `N` to skip the file, or `A` for yes to all), unless `/Y` is used, or the COPY is in a BAT or BAS file or run by COMMAND /C.  Each extracted file gets the date and time that the archive has for it.

Like TYPE, ARCHIVE TYPE displays the contents of one file, or with wildcards (or just a directory), the name and contents of every matching file, and a CTRL-Z ends the contents of each one.  It has no options.  A damaged file is reported after its contents, except for an imploded one, which is checked before anything is displayed.

ARCHIVE LOAD is what [LOAD](../../disk/#load) runs, to load a program from an archive (eg, `LOAD FOO.ZIP\BAR.BAS`).  It writes one file to its standard output, exactly as it is (a CTRL-Z doesn't end it, since a tokenized BAS file can contain one), and only after checking that all of it can be decompressed.  Wildcards aren't allowed, and if the name has no extension, BAT is tried first, and then BAS.  Any error is displayed on the console, even if the output is redirected.

### Adding Files

When COPY's output is an archive followed by the path character (and an optional path in it), ARCHIVE compresses the input files into it: `COPY *.TXT FOO.ZIP\` runs `ARCHIVE COPY *.TXT FOO.ZIP\`.  The *input* is a file, or with wildcards, every matching file, or a directory, for all its files; with `/S`, the matching files in its subdirectories are added, too, to the same directories in the archive.  Hidden and system files aren't added, and neither are the archive itself or its temporary file.  For example:

	COPY *.TXT FOO.ZIP\
	COPY SRC FOO.ZIP\SRC\ /S
	COPY HELP.TXT FOO.ZIP\DOCS\README.TXT
	COPY *.ASM FOO.ARC\

If the archive doesn't exist, it's created, as a ZIP or ARC file according to its extension (`.ZIP` or `.ARC`); otherwise, its contents decide, as usual.  A path after the archive's name is the directory in a ZIP file that the files go in; for a single file (without wildcards or `/S`), it can also end with a name for the file in the archive, unless the archive has a directory with that name.  An ARC file has no directories, so it can be followed only by a file's name, and not with `/S`.

A file that's already in the archive (with the same path) is replaced, and as when COPY overwrites a file, ARCHIVE asks first (`Y` for yes, `N` to leave that file alone, or `A` for yes to all), unless `/Y` is used, or the COPY is in a BAT or BAS file or run by COMMAND /C.  The files that aren't replaced stay in the same order, and the new ones follow them.  Each file gets its own date and time.

Files are compressed with the methods that PKZIP 1.02 and ARC 5.12 used, so that those programs, and later ones, can extract them: a ZIP file's are "shrunk" (13-bit LZW, which PKZIP 1.02 used with `-es`, and which every version of PKUNZIP, Info-ZIP's unzip, and 7-Zip can extract), and an ARC file's are "crunched" (12-bit LZW after packing repeated bytes, which ARC 5.0 and later wrote).  A file that wouldn't get any smaller is stored as it is.  Compressing takes 32K more memory.

ARCHIVE builds the new archive in a temporary file in the same directory, with the archive's name and a `.$$$` extension, and then replaces the archive with it, so there must be room on the disk for both.  If it fails, the archive is unchanged, and the temporary file is left behind.

### Disk Images

An IMG file (a disk image, such as the ones that [FORMAT](../format/#disk-images) makes) works like an archive whose files are all stored, so DIR, COPY, and TYPE can use its files without a drive for it (eg, `DIR DISK.IMG\ /S` or `COPY DISK.IMG\ B: /S`), even where [MOUNT](../mount/) can't use it (eg, on a diskette or a network drive).  It must be an image that MOUNT could use: one with 512-byte sectors and a FAT12 or FAT16 volume that begins with its first sector, or a 160K or 320K image from DOS 1.x.

A disk image is only read: it can't be COPY's output (that displays `Unable to write` and the image's name), so to change one, use MOUNT.  Hidden and system files, the volume label, and deleted files aren't listed, extracted, or displayed.  A listing has no compressed sizes, and the files are in the same order as [DIR /S](../../disk/#dir) lists them on a drive: each directory's files, and then each of its subdirectories, followed by everything in it.  With `/V`, each file is read, and its CRC-32 is displayed, but there's no checksum to check.

### Archives

ARCHIVE tells ARC and ZIP files (and disk images) apart by their contents, not their names, and it can also read a self-extracting ZIP file (eg, `DIR FOO.EXE\`).  It supports every method that the original utilities used:

- ARC files: stored, packed, squeezed, crunched (all four versions), and squashed (the methods of SEA's ARC and PKWARE's PKARC)
- ZIP files: stored, shrunk, reduced (all four levels), imploded, and deflated (the methods of PKZIP 0.9 through 2.x)

Other methods (eg, the ones that newer programs use for very large files) aren't supported, and neither are encrypted files, archives split across several disks, or archives of 4Gb or more.

Names in a ZIP file that aren't valid in BASIC-DOS are changed to fit: a name is shortened to 8 characters, and its extension to 3, and any character that can't be in a name becomes an underscore.  Two long names can become the same name, and then COPY asks whether to overwrite the first file with the second.  ARCHIVE never extracts a file outside the output directory, even if its name in the archive begins with a drive, `\`, or `..`.

### Errors

If a file can't be extracted (or tested, with `/V`), ARCHIVE reports it, goes on to the next one, and ends with ERRORLEVEL 1:

- `Data error in` *file*: the file is damaged (its contents don't match the archive's checksum); what was extracted isn't deleted
- `Unable to decrypt` *file*
- `Unable to decompress` *file*: it uses a method that isn't supported

Other errors end the command, also with ERRORLEVEL 1:

- `Unable to find` *archive*, if there's no such file, or nothing in it matches (or when adding files, the *input*)
- `Invalid file format`, if it isn't an ARC, ZIP, or IMG file
- `Unable to write` *file*, if the output drive fills up (what was written of that file isn't deleted), or if files are being added to a disk image
- `Invalid output`, if a path in an archive that files are being added to has wildcards, or names a directory in an ARC file (or `/S` is used with one)

An unknown switch or a missing or extra name is a [usage error](../../#usage-errors).  ARCHIVE needs about 57K of free memory (and 32K more to add files), so on a machine with only 64K, it displays `Not enough memory`.  It also displays that if it runs out of memory for sorting an archive's files, or for a disk image's list of files: each uses up to 64K more, which is enough for 3,000 files or more.

Source: [archive.asm](https://github.com/jeffpar/basicdos/blob/main/src/os/util/arc/archive.asm) and the other files in [src/os/util/arc](https://github.com/jeffpar/basicdos/tree/main/src/os/util/arc)

{% include footer.html prev="External Commands:../" next="ATTRIB:../attrib/" %}
