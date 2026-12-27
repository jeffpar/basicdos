## BASIC-DOS Archive Utility

This directory contains the sources for `ARCHIVE.COM` (`ARCHIVE DIR archive [/F] [/N] [/R] [/S] [/T] [/V] [/W] [/Z]` or `ARCHIVE COPY archive [output] [/S] [/Y]` or `ARCHIVE TYPE archive`), which lists, extracts, and prints the files in ARC, ZIP, and IMG (disk image) files, and adds files to ARC and ZIP files.  COMMAND.COM runs it when the input of DIR, COPY, or TYPE (or the output of COPY) is an archive followed by a path character (eg, `DIR FOO.ZIP\` or `COPY *.TXT FOO.ZIP\`), passing along the entire command (see `arcSpec` in [copyopt.asm](../../cmd/copyopt.asm)).

- `archive.asm`: the arguments, the DIR, COPY, TYPE, and LOAD commands, and their messages
- `arcdir.asm`: finds an archive's entries (the local headers of an ARC file, or the central directory of a ZIP file) and converts their names
- `arcsort.asm`: sorts the entries for `DIR /N`, `/T`, and `/Z`
- `arcio.asm`: reads the input, writes the output (through a window of up to 32K, which the decompressors copy earlier data from), and updates the CRC (`decode`, whose `METHODS` table lists the decompressors)
- `unarc.asm`: ARC's methods (stored, packed, squeezed, crunched, and squashed), and the LZW code that PKZIP's shrinking shares
- `unzip.asm`: ZIP's other methods (reduced, imploded, and deflated)
- `arcadd.asm`: adds files to an archive (when COPY's output is one), by copying the entries it keeps and then the new ones to a temporary file, which replaces the archive
- `arcenc.asm`: the compressors, ZIP's shrinking and ARC's crunching, whose LZW follows the decompressors' table rules exactly (including PKZIP's partial clearing), or storing a file that doesn't get smaller
- `arcimg.asm`: reads an IMG file (a FAT12 or FAT16 disk image), whose directories it walks into a list of entries that `nextEntry` goes through, and whose files' data `fill` reads from their chains of clusters
- `arcdata.asm`: the buffers in the heap that follows the program, so it must be linked last

The decompressors are based on PCjs's [legacyzip.js](../../../../tools/modules/legacyzip.js) and [streamzip.js](../../../../tools/modules/streamzip.js).  The test is [ARCS.BAS](../../../tests/regress/ARCS.BAS), with an ARC and a ZIP file that use every method that PKZIP 1.02 and ARC 5.12 can extract (so not deflating or squashing, since every archive on the BASIC-DOS disks must work with them, too), which also adds files to new archives and to a disk image, and checks them.
