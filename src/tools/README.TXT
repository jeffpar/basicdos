BASIC-DOS Build Tools
=====================

This is a collection of DOS-compatible tools used to build BASIC-DOS as well
as programs that run on BASIC-DOS.

Originally, these tools were run on MS-DOS (ie, MS-DOS 3.20) to build all
the BASIC-DOS binaries, but once BASIC-DOS was able to run the same tools, the
BASIC-DOS build process is now run entirely on BASIC-DOS.  You can do the
same on a BASIC-DOS hard disk with the BASIC-DOS sources in C:\SRC; just run
the MK.BAT file in that directory.

Either way, building BASIC-DOS (MKDOS.BAT on MS-DOS, MK.BAT on BASIC-DOS) runs
only MAKE, MASM5, LINK, CL (for SM.EXE), EXE2BIN, EXEMOD (for MSBASIC.EXE), and
MAPSYM, all from this collection: on BASIC-DOS, MK finds their BASIC-DOS
versions in TOOLS\BD\BIN, and on MS-DOS, MKDOS.BAT puts the originals
(D:\TOOLS\DOS\BIN) first in the PATH.

Over time, this collection has expanded to include some tools needed to
build protected-mode binaries, first in assembly (using Microsoft MASM 4.00)
and later in C (using Microsoft C 5.10), and a few vintage DOS tools that
aren't used to build anything.

These files, in TOOLS\BIN with the tools, describe them and where they came
from:

    DOS.TXT   the original DOS tools: Microsoft's MASM 4.00 and 5.10B, C 5.10,
              LINK, and EXE2BIN, and vintage DOS tools (PKZIP, ARC, and NET)
    OS2.TXT   Microsoft's OS/2 tools: the 386 C compiler, LINK386, and
              MASM386, and the OS/2 programs in TOOLS\DEMOS\OS2
    BD.TXT    the BASIC-DOS versions of those tools, and BDC and STUB

In the BASIC-DOS repository, they're the README.TXT files in the dos, os2, and
bd folders of src/tools.
