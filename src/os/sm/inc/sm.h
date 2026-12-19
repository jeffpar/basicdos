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
 * laid out like a blueprint of a house: a grid of rooms on the left, one
 * for each session (the manager's own is the Entrance Hall, at the bottom
 * center), a window at the top right that shows the selected room's
 * console, and a panel below it with the room's details.  The assembly
 * definitions are in ..\..\INC\SM.INC.
 */

#define SM_MODE         0x12    /* the video mode */
#define SCR_W           640
#define SCR_H           480

/*
 * The grid: GRID_COLS x GRID_ROWS cells of CELL x CELL pixels, each room
 * drawn ROOM_GAP pixels inside its cell, so that walls don't touch.
 */
#define GRID_COLS       5
#define GRID_ROWS       9
#define GRID_X          16
#define GRID_Y          32
#define CELL            48
#define ROOM_GAP        3
#define HALL_COL        2       /* the Entrance Hall (the manager's room) */
#define HALL_ROW        (GRID_ROWS - 1)

/*
 * The window: WIN_COLS x WIN_ROWS console cells of 8x8 pixels (x must be a
 * multiple of 8), and the details panel below it.
 */
#define WIN_X           272
#define WIN_Y           32
#define WIN_COLS        45
#define WIN_ROWS        25
#define INFO_Y          (WIN_Y + WIN_ROWS * 8 + 24)

/*
 * Drafting a room offers DRAFTS programs from PATH, which are BAS files or
 * COMMAND (up to MAX_PROGS of them, from up to MAX_DIRS directories), each
 * on a card in the window, and starts the one chosen in a new session, on a
 * console of DRAFT_CON.
 */
#define DRAFTS          3
#define MAX_PROGS       96
#define MAX_DIRS        12
#define CARD_W          112
#define CARD_H          96
#define CARD_Y          (WIN_Y + 40)
#define DRAFT_CON       "CON:40,25,0,2,0"
#define COMMAND         "COMMAND.COM"
#define FFB_NAME        30      /* the name's offset in an FFB (43 bytes) */

/*
 * Colors (the VGA's default palette)
 */
#define C_BLACK         0
#define C_BLUE          1
#define C_CYAN          3
#define C_GRAY          7
#define C_LTGREEN       10
#define C_LTBLUE        9
#define C_LTCYAN        11
#define C_YELLOW        14
#define C_WHITE         15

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
 * A console's cells, as IOCTL_GETCHAR with CH = GETCELLS reads them (see
 * SM.INC): a header with the console's last column (LO) and row (HI), the
 * rectangle of cells that changed (its right column is left of its left if
 * none did), and whether the console has the keyboard, followed by a row of
 * the console's columns at a time, each cell a character (LO) and its
 * attributes (HI).  CELLS_MAX is enough for 80x50.
 */
#define CELLS_DIM       0
#define CELLS_TL        1
#define CELLS_BR        2
#define CELLS_KBD       3
#define CELLS_HDR       4
#define CELLS_MAX       (CELLS_HDR + 80 * 50)

/*
 * Functions in SMLIB.ASM
 */
int  sm_sysinfo(struct sysinfo *);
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
int  sm_cells(int, int, unsigned *, int);
int  sm_setkeys(int);
int  sm_find(char *, char *, int);
int  sm_start(char *, char *);

/*
 * Functions in GFX.DLL (see SM.DEF's IMPORTS), which every program shares,
 * with a copy of its data for each session (its console and font)
 */
int  far pascal GfxInit(void);
void far pascal GfxFill(int, int, int, int, int);
void far pascal GfxText(int, int, char far *, int, int);
void far pascal GfxCells(int, int, unsigned far *, int);
