/*
 * BASIC-DOS Session Manager Definitions
 *
 * @author Jeff Parsons <Jeff@pcjs.org>
 * @copyright (c) 2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * This file is part of BASIC-DOS, a pcjs.org retro-programming project
 *
 * The session manager's screen is the VGA's mode 12h (640x480, 16 colors),
 * in four quadrants: the programs that can be started, at the top left (below
 * the BASIC-DOS version), the ones that are running, at the top right, and
 * two sessions' consoles, at the bottom.  The assembly definitions are in
 * ..\..\INC\SM.INC.
 */

#define SM_MODE         0x12    /* the video mode */
#define SCR_W           640
#define SCR_H           480

/*
 * Without a VGA, it's an EGA's mode 10h (640x350, 16 colors if the EGA has
 * more than 64K), which has fewer rows for the lists.
 */
#define SM_EGAMODE      0x10
#define EGA_H           350

/*
 * The bottom quadrants: each one shows a console of 40x25 cells of 8x8
 * pixels (as wide as the quadrant), below a title.  VIEW_H is the height
 * of the console, and VIEW_Y and TITLE_Y are where it and its title start,
 * measured from the bottom of the screen, whose last row of text (HELP_Y)
 * describes the keys.
 */
#define VIEWS           2
#define VIEW_W          (SCR_W / VIEWS)
#define VIEW_H          200
#define VIEW_Y          (scrh - 214)
#define TITLE_Y         (VIEW_Y - 14)
#define TITLE_H         12
#define HELP_Y          (scrh - 11)

/*
 * The top quadrants: each one has a list, in columns of (scrh - LIST_ROOM) /
 * ROW_H rows, centered below its heading (HEAD_Y).
 */
#define LISTS           2
#define L_PROGS         0
#define L_RUNNING       1
#define LIST_W          (SCR_W / LISTS)
#define VER_Y           4
#define HEAD_Y          20
#define LIST_Y          36
#define ROW_H           10
#define LIST_ROOM       (LIST_Y + 214 + 14 + 6)

#define PROG_COLS       3       /* columns of programs, */
#define PROG_CHARS      10      /* and the characters in each one */
#define RUN_CHARS       21      /* (the running programs have one column) */

/*
 * The programs are COMMAND and the BAS files in PATH (up to MAX_PROGS of
 * them, from up to MAX_DIRS directories), and each one starts in a new
 * session, on a console of NEW_CON.
 */
#define MAX_PROGS       96
#define MAX_DIRS        12
#define MAX_SESSIONS    64
#define NEW_CON         "CON:40,25,0,2,0"
#define COMMAND         "COMMAND.COM"
#define FFB_NAME        30      /* the name's offset in an FFB (43 bytes) */

/*
 * Colors (the VGA's default palette).  Colors 8-15 aren't ours: they change
 * while a console in a window is in a graphics mode (see WGFX_COLOR).
 */
#define C_BLACK         0
#define C_BLUE          1
#define C_CYAN          3
#define C_GRAY          7

/*
 * Characters (in the 8x8 font)
 */
#define CH_ACTIVE       0x10    /* marks the session that has the keyboard */
#define CH_RIGHT        0x1A    /* there are more columns to the right, */
#define CH_LEFT         0x1B    /* or the left */

/*
 * Keys: the scan codes that follow a zero (see sm_key), and a trapped key's
 * SHIFT and CTRL states (see sm_trapkeys)
 */
#define KEY_TAB         9
#define KEY_ENTER       13
#define KEY_ESC         27
#define SCAN_TAB        0x0F
#define SCAN_UP         0x48
#define SCAN_LEFT       0x4B
#define SCAN_RIGHT      0x4D
#define SCAN_DOWN       0x50
#define TRAP_SHIFT      0x0300
#define TRAP_CTRL       0x0400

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
 * Functions in SMLIB.ASM
 */
int  sm_sysinfo(struct sysinfo *);
int  sm_version(int *);
int  sm_qryscb(int, char *, long *);
int  sm_getcsn(void);
int  sm_isshell(void);
int  sm_sysdrive(void);
int  sm_getmode(int);
int  sm_setmode(int);
int  sm_mouse(int, int *, int *, int *);
int  sm_key(void);
void sm_sleep(int);
int  sm_tick(void);
int  sm_open(char *);
void sm_close(int);
int  sm_haskeys(int);
int  sm_setkeys(int);
int  sm_trapkeys(int, int *);
int  sm_find(char *, char *, int);
int  sm_start(char *, char *);

/*
 * Functions in GFX.DLL (see SM.DEF's IMPORTS), which every program shares,
 * with a copy of its data for each session (its console)
 */
int  far pascal GfxInit(void);
void far pascal GfxFill(int, int, int, int, int);
void far pascal GfxText(int, int, char far *, int, int);
int  far pascal GfxAttach(int, int);
int  far pascal GfxOpen(int, int, int, int);
void far pascal GfxClose(int);
