---
layout: page
title: PC DOS 2.00 on an IBM PC
permalink: /machines/demos/dos/2.00/
machines:
  - id: ibm5150
    type: pcx86
    config: /machines/pcx86/ibm/ibm-5150-cga-128kb.json
    sizeRAM: 256
    autoType: $date\r$time\r
    autoMount:
      A: "PC DOS 2.00 (Disk 1)"
      B: "PC DOS 2.00 (Disk 2)"
---

The machine below is an IBM PC (Model 5150) with a 4.77Mhz 8088, 256K of memory, a Color Display, and two diskette drives.  It boots PC DOS 2.00 (March 1983), which added subdirectories, installable device drivers (CONFIG.SYS), file handles, I/O redirection, and pipes; Disk 2, in drive B:, has its BASIC samples and other supplemental programs.  The machine types today's date and time at its prompts, and then you can try a pipe (eg, `DIR | SORT`).

PC DOS 2.00 runs each stage of a pipe one after another, using temporary files, while BASIC-DOS runs them all at once, in sessions of their own, with no temporary files (try the same command in the [Single Console](/machines/demos/bd/s80/pc/) demo).

{% include machine.html id="ibm5150" %}

### Directory of PC DOS 2.00 (Disk 1)

```
 Volume in drive A has no label
 Directory of A:\

IBMBIO   COM*     4608   3-08-83  12:00p
IBMDOS   COM*    17152   3-08-83  12:00p
COMMAND  COM     17664   3-08-83  12:00p
ANSI     SYS      1664   3-08-83  12:00p
FORMAT   COM      6016   3-08-83  12:00p
CHKDSK   COM      6400   3-08-83  12:00p
SYS      COM      1408   3-08-83  12:00p
DISKCOPY COM      2444   3-08-83  12:00p
DISKCOMP COM      2074   3-08-83  12:00p
COMP     COM      2523   3-08-83  12:00p
EDLIN    COM      4608   3-08-83  12:00p
MODE     COM      3139   3-08-83  12:00p
FDISK    COM      6177   3-08-83  12:00p
BACKUP   COM      3687   3-08-83  12:00p
RESTORE  COM      4003   3-08-83  12:00p
PRINT    COM      4608   3-08-83  12:00p
RECOVER  COM      2304   3-08-83  12:00p
ASSIGN   COM       896   3-08-83  12:00p
TREE     COM      1513   3-08-83  12:00p
GRAPHICS COM       789   3-08-83  12:00p
SORT     EXE      1280   3-08-83  12:00p
FIND     EXE      5888   3-08-83  12:00p
MORE     COM       384   3-08-83  12:00p
BASIC    COM     16256   3-08-83  12:00p
BASICA   COM     25984   3-08-83  12:00p
       25 file(s)     143469 bytes
                       31232 bytes free
```

### Directory of PC DOS 2.00 (Disk 2)

```
 Volume in drive A has no label
 Directory of A:\

EXE2BIN  EXE      1664   3-08-83  12:00p
LINK     EXE     39936   3-08-83  12:00p
DEBUG    COM     11904   3-08-83  12:00p
ART      BAS      1920   3-08-83  12:00p
SAMPLES  BAS      2304   3-08-83  12:00p
MORTGAGE BAS      6272   3-08-83  12:00p
COLORBAR BAS      1536   3-08-83  12:00p
MUSIC    BAS      8704   3-08-83  12:00p
DONKEY   BAS      3584   3-08-83  12:00p
CIRCLE   BAS      1664   3-08-83  12:00p
PIECHART BAS      2304   3-08-83  12:00p
SPACE    BAS      1920   3-08-83  12:00p
BALL     BAS      2048   3-08-83  12:00p
COMM     BAS      4352   3-08-83  12:00p
       14 file(s)      90112 bytes
                       87040 bytes free
```

### Feature Summary

What changed since [PC DOS 1.00](../1.00/), courtesy of [PC DOS Retro](https://pcdosretro.github.io/doshist.txt) (a few of these first appeared in PC DOS 1.10, as noted):

  - distributed on 2 180KB floppy disks
  - subdirectory support
  - volume label support
  - device driver support (device driver command codes 00h-0Ch), and an internal block device driver for disks
  - file handle support (and a job file table in each PSP)
  - I/O redirection and pipes
  - simple memory management and MCBs
  - environment variables (COMMAND.COM uses COMSPEC, PATH and PROMPT)
  - BIOS parameter block (BPB) support
  - 180KB single-sided and 360KB double-sided floppy disk support (and PC DOS 1.10's 320KB double-sided disks)
  - hard disk support up to 10MB (FAT12: partition type 01h)
  - directory entries also include the time last written (PC DOS 1.10)
  - file attributes volume label (08h), subdirectory (10h) and archive (20h) added
  - print spooler (PRINT)
  - disk buffering
  - CONFIG.SYS, with BREAK, BUFFERS, DEVICE, FILES and SHELL (and the undocumented AVAILDEV and SWITCHAR)
  - the special device names became internal character devices, and CLOCK$, COM2, LPT2 and LPT3 were added
  - ANSI.SYS, a console device driver with ANSI escape sequences
  - INT 21h functions 2Fh-57h, with INT 21h function 4Bh (execute or load program) implemented in COMMAND.COM
  - INT 25h, INT 26h, INT 27h now implemented in the DOS kernel
  - INT 28h idle call, INT 29h fast console output, INT 2Eh reload transient (COMMAND.COM), INT 2Fh PRINT support

### Summary of Internal Commands

New commands:

  - BREAK
      - Turns extended CTRL-BREAK checking on or off, so that CTRL-BREAK can stop a program during any DOS call, and not just during console, printer, and serial port I/O.
  - CHDIR (CD)
      - Changes the current directory of the specified or default drive, or displays it.
  - CLS
      - Clears the screen.
  - CTTY
      - Moves the console to another device (eg, `CTTY AUX` for a terminal on the serial port), or back to CON.
  - DATE and TIME (internal since PC DOS 1.10)
      - Display and change the system date and time.
  - ECHO
      - Turns the display of batch file commands on or off, or displays a message.
  - EXIT
      - Ends a secondary copy of COMMAND.COM, returning to the program that started it.
  - FOR
      - Runs a command once for each file in a set (eg, `FOR %%F IN (*.BAS) DO TYPE %%F` in a batch file).
  - GOTO
      - Continues a batch file at the line following the specified label.
  - IF
      - Runs a command in a batch file only if a condition is met: an ERRORLEVEL, matching strings, or a file that EXISTs.
  - MKDIR (MD)
      - Creates a directory.
  - PATH
      - Sets or displays the directories that are searched for commands not found in the current directory.
  - PROMPT
      - Sets the command prompt, which can include the current directory, the date and time, and other information.
  - RMDIR (RD)
      - Removes an empty directory.
  - SET
      - Sets, removes, or displays environment variables.
  - SHIFT
      - Shifts a batch file's parameters, so that it can use more than ten (%0 through %9).
  - VER
      - Displays the DOS version.
  - VERIFY
      - Turns verification of disk writes on or off, or displays the setting.
  - VOL
      - Displays the volume label of the specified or default drive.

Changed commands:

  - COPY, DIR, ERASE, RENAME, and TYPE accept paths
  - DEL and REN are other names for ERASE and RENAME (PC DOS 1.10)
  - DIR /P pauses after each screenful, and DIR /W displays only the names, five per line (PC DOS 1.10)

### Summary of External Commands

New commands:

  - ASSIGN
      - Routes requests for one drive to another drive.
  - BACKUP
      - Backs up one or more files from a hard disk to diskettes.
  - FDISK
      - Creates a DOS partition on a hard disk.
  - FIND
      - Searches files (or its input) for a string, displaying the lines that contain it.
  - GRAPHICS
      - Lets the PrtSc key print the contents of a graphics screen on an IBM Graphics Printer.
  - MORE
      - Displays its input one screenful at a time.
  - PRINT
      - Prints files in the background, while other commands run.
  - RECOVER
      - Recovers a file, or a whole disk, from a disk with defective sectors.
  - RESTORE
      - Restores files that BACKUP backed up.
  - SORT
      - Sorts its input.
  - TREE
      - Displays the directories on a disk, and optionally the files in each.

Changed commands:

  - DATE and TIME are now internal commands, so DATE.COM and TIME.COM are gone (PC DOS 1.10)
  - FORMAT can give a disk a volume label (/V)
  - CHKDSK can fix errors that it finds (/F) and list every file (/V)

### Additional Utilities

  - DEBUG, EDLIN, and LINK (DEBUG and LINK are now on Disk 2) accept paths, and DEBUG can also:
      - Assemble instructions (the A command).
  - EXE2BIN (PC DOS 1.10, and also on Disk 2) is a program that:
      - Converts an EXE file into a COM file (if it needs no relocation) or a binary image (relocated for a segment that you specify).
