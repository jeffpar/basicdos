/*
 * BASIC-DOS Session Manager Definitions
 *
 * @author Jeff Parsons <Jeff@pcjs.org>
 * @copyright (c) 2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * This file is part of BASIC-DOS, a pcjs.org retro-programming project
 *
 * The screen is like OS/2 1.0's Program Selector: a title, a line of help, and
 * two boxes, with the programs that can be started on the left, and the ones
 * that are loaded on the right.  The boxes end above the last row, which has
 * the system's memory (or a message) and the selected program's details.
 */

#define SCR_COLS        80      /* the size of the console that we need */
#define MIN_ROWS        20

#define TITLE_ROW       2
#define HELP_ROW        4
#define BOX_ROW         6       /* the top of both boxes */
#define LIST_ROW        9       /* the first item of both lists */
#define LIST_ROOM       (LIST_ROW + 2)  /* rows that aren't for items */

#define LISTS           2
#define L_PROGS         0
#define L_LOADED        1

/*
 * The programs are COMMAND and the BAS files in PATH (up to MAX_PROGS of
 * them, from up to MAX_DIRS directories), and each one starts in a new
 * session, on a console of NEW_CON, which takes the screen, and gives it back
 * when it closes (as START's does).
 */
#define MAX_PROGS       96
#define MAX_DIRS        12
#define MAX_SESSIONS    64
#define NEW_CON         "CON:80,25,0,2,1"
#define COMMAND         "COMMAND"
#define COMMAND_COM     "%c:\\BD\\BIN\\COMMAND.COM"
#define TITLE_LEN       8       /* the length of the longest name */
#define STATE_COL       26      /* where a loaded program's state is */
#define SIZE_COL        23      /* where a program's size ends */
#define SHOW_LEN        38      /* the room below each list (see show) */
#define FIND_TICKS      9       /* the longest delay (0.5 sec) in a search */
#define FFB_DATE        24      /* offsets in an FFB (43 bytes) */
#define FFB_SIZE        26
#define FFB_NAME        30

/*
 * Colors (attributes), which are OS/2 1.0's, except that a monochrome adapter
 * or a terminal needs C_REV for the item with the cursor.
 */
#define C_TEXT          0x07
#define C_BAS           0x02    /* BAS programs (an MDA shows it as C_TEXT) */
#define C_FRAME         0x03    /* boxes, headings, and help */
#define C_BAR           0x70    /* the top row */
#define C_CURSOR        0x5E
#define C_REV           0x70
#define C_HELP          0x13
#define MODE_MONO       7

/*
 * Characters
 */
#define CH_BULLET       0xFE
#define CH_UP           0x18
#define CH_DOWN         0x19
#define CH_BAR          0xB3

/*
 * Keys: the scan codes that follow a zero (see sm_key)
 */
#define KEY_TAB         9
#define KEY_ENTER       13
#define KEY_CTRLD       4
#define KEY_CTRLE       5
#define KEY_CTRLS       19
#define KEY_CTRLX       24
#define KEY_ESC         27
#define KEY_HOME_VKD    "Ctrl-Esc"      /* the names of the drivers' keys */
#define KEY_HOME_COM    "Ctrl-]"        /* for returning to our screen */
#define SCAN_F1         0x3B
#define SCAN_HOME       0x47
#define SCAN_UP         0x48
#define SCAN_PGUP       0x49
#define SCAN_LEFT       0x4B
#define SCAN_RIGHT      0x4D
#define SCAN_END        0x4F
#define SCAN_DOWN       0x50
#define SCAN_PGDN       0x51

/*
 * The console's IOCTLs (see devapi.inc and dev.inc, and sm_ioctl)
 */
#define IOCTL_GETDIM    0xD1    /* returns columns (LO) and rows (HI) */
#define IOCTL_SCROLL    0xD6    /* clears the screen, if both are 0 */
#define IOCTL_GETCOLOR  0xD7    /* returns the attributes */
#define IOCTL_SETCOLOR  0xD8    /* attributes; bits to set */
#define IOCTL_SETPOS    0xD9    /* column (LO), row (HI); cursor */
#define CUR_HIDE        0
#define CUR_SHOW        1
#define IOCTL_GETMODE   0xDA    /* what to return */
#define GETMODE_MODE    0
#define GETMODE_BIOS    3       /* (which only a video console returns) */
#define GETMODE_HAS     5       /* the mode, if the adapter has it */
#define MODE_EGA        0x0D    /* modes that an EGA or VGA has */
#define MODE_VGA        0x12
#define IOCTL_SETKEYS   0xDD    /* SETKEYS_* */
#define SETKEYS_RAW     0x01
#define SETKEYS_SWITCH  0x10
#define STDOUT          1
#define ERR_USAGE       80      /* (see dosapi.inc) */

/*
 * SYSINFO (see DOS_UTL_QRYSCB in dosapi.inc)
 */
struct sysinfo {
    unsigned memsize;           /* total memory (in Kb) */
    unsigned buffers;           /* BUFFERS= */
    unsigned files;             /* FILES= */
    unsigned sessions;          /* SESSIONS= */
    unsigned char cputype;      /* CPUTYPE_* (3 for an 80386) */
    unsigned char cpuflags;     /* CPUF_* (bit 0 set in protected mode) */
    unsigned char hotkey;
    unsigned char reserved;
    unsigned sfbrefs;
    unsigned bufsize;           /* size of a buffer (with its header) */
    unsigned sfbsize;           /* size of an SFB */
};

/*
 * What sm_qryscb returns: the names are padded with spaces (see refresh)
 */
struct sesinfo {
    char name[8];               /* its program's name */
    char bas[8];                /* the BAS or BAT file's, if any */
    unsigned kb;                /* its memory, in K */
    char waiting;               /* nonzero if it's waiting (eg, for a key) */
#define WAITID_MODE       1       /* (for another to give up the screen) */
    char pad;
};
#define FILEINFO_LEN    22      /* (see query.inc) */

/*
 * Functions in SMLIB.ASM
 */
int  sm_sysinfo(struct sysinfo *);
int  sm_version(int *);
int  sm_qryscb(int, struct sesinfo *);
unsigned sm_memfree(void);
int  sm_fileinfo(int, char *);
int  sm_getcsn(void);
int  sm_isshell(void);
int  sm_sysdrive(void);
int  sm_switchar(void);
int  sm_ioctl(int, int, int, int);
void sm_print(char *);
int  sm_key(void);
void sm_sleep(int);
unsigned sm_ticks(void);
int  sm_open(char *);
void sm_close(int);
int  sm_find(char *, char *, int);
int  sm_start(char *, char *);
