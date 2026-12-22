/*
 * BASIC-DOS OS/2 Demos: FCOPY, a 16-bit OS/2 program
 *
 * @author Jeff Parsons <Jeff@pcjs.org>
 * @copyright (c) 2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * This file is part of BASIC-DOS, a pcjs.org retro-programming project
 *
 * Usage: FCOPY source target
 *
 * Copies a file, and gives the copy the original's date and time.  The other
 * demos here are Microsoft's, and this one shows the file functions that
 * they don't: each one below is followed by the DOS (INT 21h) functions that
 * BASIC-DOS's DOSCALLS.DLL turns it into.
 *
 *      DosAllocSeg     48h     allocate memory (for the buffer)
 *      DosFreeSeg      49h     free memory
 *      DosQCurDisk     19h     get the current drive
 *      DosQCurDir      47h     get the current directory
 *      DosOpen         3Dh     open a file (or 3Ch, to create or replace it)
 *      DosQFileInfo    57h     get a file's date and time (and 42h, its size)
 *      DosSetFileInfo  57h     set a file's date and time
 *      DosNewSize      40h     set a file's size (a zero-length write)
 *      DosRead         3Fh     read a file
 *      DosWrite        40h     write a file
 *      DosChgFilePtr   42h     get or set a file's position
 *      DosClose        3Eh     close a file
 *      DosExit         4Ch     end the program
 *
 * The exit code is 0 if the file was copied, and 1 if not.
 */
#include <doscalls.h>
#include <dos.h>
#include <stdio.h>

#define BUFLEN      0x4000      /* size of the buffer */

#define OPEN_EXISTS 0x0001      /* open flags: open the file if it exists */
#define OPEN_NEW    0x0012      /* replace the file, or create it */
#define MODE_READ   0x0040      /* open modes: read, sharing the file */
#define MODE_WRITE  0x0012      /* read and write, sharing nothing */

#define SEEK_CURPOS 1           /* DosChgFilePtr: from the current position */

/*
 * Every OS/2 function returns 0 or an error code, so every call is checked
 * here, and any error ends the program (which closes its files and frees its
 * memory).
 */
void check(rc, func, name)
unsigned rc;
char *func, *name;
{
    if (rc) {
        printf("%s: error %u (%s)\n", name, rc, func);
        DOSEXIT(1, 1);
    }
}

main(argc, argv)
int argc;
char *argv[];
{
    unsigned hin, hout;         /* file handles */
    unsigned action;            /* 1 if a file existed, 2 new, 3 replaced */
    unsigned sel;               /* the buffer's selector */
    unsigned drive, len, cb, written;
    unsigned long drives, pos;
    struct FileStatus info;
    char far *buf;
    char dir[64];

    if (argc != 3) {
        printf("Syntax error\n");
        DOSEXIT(1, 1);
    }
    check(DOSQCURDISK(&drive, &drives), "DosQCurDisk", "drive");
    len = sizeof(dir);
    check(DOSQCURDIR(drive, dir, &len), "DosQCurDir", "directory");
    printf("Current directory is %c:\\%s\n", 'A' + drive - 1, dir);

    check(DOSOPEN(argv[1], &hin, &action, 0L, 0, OPEN_EXISTS, MODE_READ, 0L),
        "DosOpen", argv[1]);
    check(DOSQFILEINFO(hin, 1, (char far *)&info, sizeof(info)),
        "DosQFileInfo", argv[1]);

    check(DOSOPEN(argv[2], &hout, &action, 0L, 0, OPEN_NEW, MODE_WRITE, 0L),
        "DosOpen", argv[2]);
    printf("%s %s\n", action == 3? "Replacing" : "Creating", argv[2]);
    /*
     * Setting the new file's size first finds out whether there's room for
     * all of it before we copy any of it.
     */
    check(DOSNEWSIZE(hout, info.file_size), "DosNewSize", argv[2]);

    check(DOSALLOCSEG(BUFLEN, &sel, 0), "DosAllocSeg", "buffer");
    FP_SEG(buf) = sel;
    FP_OFF(buf) = 0;
    do {
        check(DOSREAD(hin, buf, BUFLEN, &cb), "DosRead", argv[1]);
        check(DOSWRITE(hout, buf, cb, &written), "DosWrite", argv[2]);
        /*
         * A full disk isn't an error, but fewer bytes than we asked for.
         */
        check(written == cb? 0 : 112, "DosWrite", argv[2]);
    } while (cb == BUFLEN);
    check(DOSFREESEG(sel), "DosFreeSeg", "buffer");

    check(DOSCHGFILEPTR(hout, 0L, SEEK_CURPOS, &pos),
        "DosChgFilePtr", argv[2]);
    check(DOSSETFILEINFO(hout, 1, (char far *)&info, sizeof(info)),
        "DosSetFileInfo", argv[2]);
    check(DOSCLOSE(hout), "DosClose", argv[2]);
    check(DOSCLOSE(hin), "DosClose", argv[1]);
    printf("%lu bytes copied\n", pos);
    DOSEXIT(1, 0);
}
