## BASIC-DOS Archive Utility

This directory contains the sources for `ARCHIVE.COM` (`ARCHIVE DIR archive [/F] [/N] [/R] [/S] [/T] [/V] [/W] [/Z]` or `ARCHIVE COPY archive [output] [/S] [/Y]` or `ARCHIVE TYPE archive`), which lists, extracts, and prints the files in ARC and ZIP files.  COMMAND.COM runs it when the input of DIR, COPY, or TYPE is an archive followed by a path character (eg, `DIR FOO.ZIP\`), passing along the entire command (see `arcSpec` in [copyopt.asm](../../cmd/copyopt.asm)).  It only reads archives; it can't create or change them.

- `archive.asm`: the arguments, the DIR, COPY, and TYPE commands, and their messages
- `arcdir.asm`: finds an archive's entries (the local headers of an ARC file, or the central directory of a ZIP file) and converts their names
- `arcsort.asm`: sorts the entries for `DIR /N`, `/T`, and `/Z`
- `arcio.asm`: reads the input, writes the output (through a window of up to 32K, which the decompressors copy earlier data from), and updates the CRC (`decode`, whose `METHODS` table lists the decompressors)
- `unarc.asm`: ARC's methods (stored, packed, squeezed, crunched, and squashed), and the LZW code that PKZIP's shrinking shares
- `unzip.asm`: ZIP's other methods (reduced, imploded, and deflated)
- `arcdata.asm`: the buffers in the heap that follows the program, so it must be linked last

The decompressors are based on PCjs's [legacyzip.js](../../../../tools/modules/legacyzip.js) and [streamzip.js](../../../../tools/modules/streamzip.js).  The test is [ARCS.BAS](../../../tests/regress/ARCS.BAS), with an ARC and a ZIP file that use every method.
