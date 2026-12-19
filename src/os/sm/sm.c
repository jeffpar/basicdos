/*
 * BASIC-DOS Session Manager
 *
 * @author Jeff Parsons <Jeff@pcjs.org>
 * @copyright (c) 2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * This file is part of BASIC-DOS, a pcjs.org retro-programming project
 *
 * SM.EXE shows every session as a room in a blueprint of a house (see
 * INC\SM.H for the layout), in the VGA's mode 12h, in protected mode (on
 * an 80286 or later).  This first version draws the rooms from the sessions
 * that DOS reports (DOS_UTL_QRYSCB), keeping each room in its cell while its
 * session lasts, and lets the mouse or the arrow keys select a room, whose
 * details it shows, along with its console in the window (see view_open).
 * Clicking a room, or Enter, enters it: its console gets the keyboard,
 * while the manager keeps the screen and the mouse (see enter), until the
 * switch hotkey (SHIFT-TAB) gives the keyboard back, or another room is
 * entered.
 * Entering an empty room drafts a new one: it offers 3 programs from PATH
 * (BAS files, or COMMAND), and starts the one chosen in a new session, whose
 * room it is (see draft_open).  Esc exits, back to the console's original
 * mode, unless the manager is the SHELL of a session that sysinit loaded
 * (eg, SHELL=SM.EXE), whose exit would close the session (see sm_isshell),
 * so it can't exit.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "sm.h"

/*
 * DOS numbers sessions from 0 (see DOS_UTL_QRYSCB), but users see them
 * numbered from 1 (eg, "@1" is session 0's console), so a room shows its
 * session's number plus 1.
 */
struct room {
    int ses;                    /* session #, or -1 if the cell is empty */
    int psp;                    /* its program's PSP */
    long mem;                   /* its memory (in bytes) */
    char name[9];               /* its program's name */
};

struct room grid[GRID_ROWS][GRID_COLS];
struct sysinfo si;
int mysess;                     /* the manager's session # */
int selrow = HALL_ROW, selcol = HALL_COL;
int mouse;                      /* nonzero if there's a mouse */
int shell;                      /* nonzero if Esc can't exit (see main) */
int ptron;                      /* nonzero if the pointer is shown */
char buf[48];

/*
 * The window's view of the selected room's console: a handle for the
 * console (vh, or -1 if none), a copy of its cells (vcells, which only the
 * cells that change update), its last column and row (vdim), the cursor's
 * position (vcur), and the column and row that the window's top left shows
 * (vx and vy), since a console can be larger than the window.
 */
int vh = -1, vses = -1, vpsp, vdim, vcur, vx, vy;
unsigned vcells[CELLS_MAX];
int vkbd;                       /* nonzero if the console has the keyboard */

/*
 * The programs that drafting offers: COMMAND.COM and every BAS file in
 * PATH's directories, found the first time (nprogs is -1 until then), and
 * the DRAFTS that the window offers (offers[], while drafting is nonzero).
 */
struct prog {
    char name[13];
    char dir;                   /* its directory (in dirs[]) */
} progs[MAX_PROGS];
int nprogs = -1, ndirs, noffers, drafting;
int offers[DRAFTS];
char *path, *dirs[MAX_DIRS];
char pathbuf[128], cmdline[160];

/*
 * The mouse driver draws the pointer (and moves it as the mouse moves), so
 * it's hidden (INT 33h function 02h) around anything we draw, and shown
 * again (function 01h) afterward.
 */
void ptr_hide(void)
{
    int b, x, y;

    if (ptron) {
        sm_mouse(2, &b, &x, &y);
        ptron = 0;
    }
}

void ptr_show(void)
{
    int b, x, y;

    if (mouse && !ptron) {
        sm_mouse(1, &b, &x, &y);
        ptron = 1;
    }
}

void frame(int x, int y, int w, int h, int color)
{
    GfxFill(x, y, w, 1, color);
    GfxFill(x, y + h - 1, w, 1, color);
    GfxFill(x, y, 1, h, color);
    GfxFill(x + w - 1, y, 1, h, color);
}

/*
 * draw_cell() draws a cell of the grid: an empty cell is an outline, and a
 * room has walls (yellow if it's selected) around its name and session #.
 */
void draw_cell(int r, int c)
{
    struct room *rm = &grid[r][c];
    int x = GRID_X + c * CELL, y = GRID_Y + r * CELL;
    int wall = (r == selrow && c == selcol)? C_YELLOW : C_WHITE;

    GfxFill(x, y, CELL, CELL, C_BLUE);
    if (rm->ses < 0) {
        frame(x + ROOM_GAP, y + ROOM_GAP, CELL - ROOM_GAP * 2,
              CELL - ROOM_GAP * 2, wall == C_YELLOW? wall : C_CYAN);
        return;
    }
    GfxFill(x + ROOM_GAP, y + ROOM_GAP, CELL - ROOM_GAP * 2,
            CELL - ROOM_GAP * 2, C_LTBLUE);
    frame(x + ROOM_GAP, y + ROOM_GAP, CELL - ROOM_GAP * 2,
          CELL - ROOM_GAP * 2, wall);
    if (wall == C_YELLOW)
        frame(x + ROOM_GAP + 1, y + ROOM_GAP + 1, CELL - ROOM_GAP * 2 - 2,
              CELL - ROOM_GAP * 2 - 2, wall);
    strncpy(buf, rm->name, 5);
    buf[5] = 0;
    GfxText(x + 5, y + 12, buf, C_WHITE, -1);
    sprintf(buf, "#%d", rm->ses + 1);
    GfxText(x + 5, y + 26, buf, C_WHITE, -1);
}

/*
 * draw_kbd() shows whether the window's console has the keyboard: the
 * window's frame is yellow, and the line below the details says how to get
 * the keyboard back.
 */
void draw_kbd(void)
{
    struct room *rm = &grid[selrow][selcol];

    ptr_hide();
    frame(WIN_X - 3, WIN_Y - 3, WIN_COLS * 8 + 6, WIN_ROWS * 8 + 6,
          vkbd? C_YELLOW : C_WHITE);
    GfxFill(WIN_X, SCR_H - 16, SCR_W - WIN_X, 8, C_BLUE);
    if (vkbd)
        sprintf(buf, "Typing goes to session %d; %s returns", rm->ses + 1,
                si.hotkey? "the hotkey" : "Shift-Tab");
    else
        strcpy(buf, shell? "Click a room, or arrows and Enter" :
               "Click a room, or arrows and Enter; Esc exits");
    GfxText(WIN_X, SCR_H - 16, buf, vkbd? C_YELLOW : C_LTCYAN, -1);
}

/*
 * view_cells() draws the cells in a rectangle of the console (columns c0 to
 * c1 of rows r0 to r1) that the window shows, and the cursor, if it's in
 * the rectangle.
 */
void view_cells(int c0, int r0, int c1, int r1)
{
    int r, cols = (vdim & 0xFF) + 1, cx = vcur & 0xFF, cy = vcur >> 8;
    unsigned *p;

    if (c0 < vx)
        c0 = vx;
    if (c1 >= vx + WIN_COLS)
        c1 = vx + WIN_COLS - 1;
    if (r0 < vy)
        r0 = vy;
    if (r1 >= vy + WIN_ROWS)
        r1 = vy + WIN_ROWS - 1;
    if (c0 > c1 || r0 > r1)
        return;
    ptr_hide();
    for (r = r0; r <= r1; r++)
        GfxCells(WIN_X + (c0 - vx) * 8, WIN_Y + (r - vy) * 8,
                     (&vcells[CELLS_HDR + r * cols + c0]), c1 - c0 + 1);
    if (cx >= c0 && cx <= c1 && cy >= r0 && cy <= r1) {
        p = &vcells[CELLS_HDR + cy * cols + cx];
        GfxFill(WIN_X + (cx - vx) * 8, WIN_Y + (cy - vy) * 8 + 6, 8, 2,
                (*p >> 8) & 0x0F);
    }
}

/*
 * view_update() reads the cells of the console that changed (or all of
 * them), and draws those that the window shows.  The window follows the
 * cursor in a console that's larger than it, and is drawn again when it
 * moves, and when the console's dimensions change.  A console that has no
 * cells (eg, in a graphics mode) says so instead.
 */
void view_update(int all)
{
    int pos, dim, cols, rows, x, y, cx, cy, ocur;
    unsigned tl, br;

    if (vh < 0)
        return;
    pos = sm_cells(vh, all, vcells, sizeof(vcells));
    if (pos >= 0 && vcells[CELLS_DIM] != vdim) {
        all = 1;                /* (a new layout for vcells) */
        pos = sm_cells(vh, 1, vcells, sizeof(vcells));
    }
    if (pos < 0) {
        if (all) {
            ptr_hide();
            GfxFill(WIN_X, WIN_Y, WIN_COLS * 8, WIN_ROWS * 8, C_BLACK);
            GfxText(WIN_X + 8, WIN_Y + 8, "No text to show", C_GRAY,
                    C_BLACK);
            vdim = -1;
        }
        return;
    }
    if (vcells[CELLS_KBD] != vkbd) {
        vkbd = vcells[CELLS_KBD];
        draw_kbd();
    }
    dim = vcells[CELLS_DIM];
    cols = (dim & 0xFF) + 1;
    rows = (dim >> 8) + 1;
    cx = pos & 0xFF;
    cy = pos >> 8;
    x = vx;
    y = vy;
    if (cx < x)
        x = cx;
    if (cx >= x + WIN_COLS)
        x = cx - WIN_COLS + 1;
    if (x > cols - WIN_COLS)
        x = cols - WIN_COLS;
    if (x < 0)
        x = 0;
    if (cy < y)
        y = cy;
    if (cy >= y + WIN_ROWS)
        y = cy - WIN_ROWS + 1;
    if (y > rows - WIN_ROWS)
        y = rows - WIN_ROWS;
    if (y < 0)
        y = 0;
    if (x != vx || y != vy || dim != vdim)
        all = 1;
    ocur = vcur;
    vdim = dim;
    vcur = pos;
    vx = x;
    vy = y;
    if (all) {
        ptr_hide();
        if (cols < WIN_COLS || rows < WIN_ROWS)
            GfxFill(WIN_X, WIN_Y, WIN_COLS * 8, WIN_ROWS * 8, C_BLACK);
        view_cells(0, 0, cols - 1, rows - 1);
        return;
    }
    tl = vcells[CELLS_TL];
    br = vcells[CELLS_BR];
    if ((br & 0xFF) >= (tl & 0xFF) && (br >> 8) >= (tl >> 8))
        view_cells(tl & 0xFF, tl >> 8, br & 0xFF, br >> 8);
    if (pos != ocur) {
        vcur = -1;              /* (the old cursor's cell, without it) */
        view_cells(ocur & 0xFF, ocur >> 8, ocur & 0xFF, ocur >> 8);
        vcur = pos;
        view_cells(cx, cy, cx, cy);
    }
}

/*
 * view_open() opens the console of a room's session (eg, "@2"), unless the
 * window already shows it, and draws all of it; the manager's own console
 * is in a graphics mode, so the Entrance Hall has nothing to show, and an
 * empty room has no console.  Returns nonzero if the window shows one.
 */
int view_open(struct room *rm)
{
    if (vh >= 0) {
        if (rm->ses == vses && rm->psp == vpsp)
            return 1;
        sm_close(vh);
        vh = -1;
    }
    if (vkbd) {
        vkbd = 0;
        draw_kbd();
    }
    if (rm->ses < 0 || rm->ses == mysess)
        return 0;
    sprintf(buf, "@%d", rm->ses + 1);
    vh = sm_open(buf);
    if (vh < 0)
        return 0;
    vses = rm->ses;
    vpsp = rm->psp;
    vdim = -1;
    vx = vy = 0;
    view_update(1);
    return 1;
}

/*
 * draw_info() fills the window and the details panel for the selected
 * cell.
 */
void draw_info(void)
{
    struct room *rm = &grid[selrow][selcol];
    int y = INFO_Y;

    drafting = 0;
    if (!view_open(rm)) {
        GfxFill(WIN_X, WIN_Y, WIN_COLS * 8, WIN_ROWS * 8, C_BLACK);
        if (rm->ses < 0)
            strcpy(buf, "Empty room");
        else
            sprintf(buf, "Session %d: %s", rm->ses + 1, rm->name);
        GfxText(WIN_X + 8, WIN_Y + 8, buf, C_GRAY, C_BLACK);
    }
    GfxFill(WIN_X, INFO_Y, WIN_COLS * 8, SCR_H - INFO_Y - 16, C_BLUE);
    if (rm->ses < 0)
        return;
    GfxText(WIN_X, y, rm->ses == mysess? "Entrance Hall" : "Room",
            C_YELLOW, C_BLUE);
    sprintf(buf, "Session  %d", rm->ses + 1);
    GfxText(WIN_X, y += 16, buf, C_WHITE, C_BLUE);
    sprintf(buf, "Program  %s", rm->name);
    GfxText(WIN_X, y += 12, buf, C_WHITE, C_BLUE);
    sprintf(buf, "Memory   %ldK", (rm->mem + 1023) / 1024);
    GfxText(WIN_X, y += 12, buf, C_WHITE, C_BLUE);
}

void draw_all(void)
{
    int r, c;

    GfxFill(0, 0, SCR_W, SCR_H, C_BLUE);
    GfxText(GRID_X, 12, "BASIC-DOS", C_WHITE, -1);
    sprintf(buf, "%u sessions", si.sessions);
    GfxText(WIN_X, 12, buf, C_LTCYAN, -1);
    for (r = 0; r < GRID_ROWS; r++)
        for (c = 0; c < GRID_COLS; c++)
            draw_cell(r, c);
    draw_kbd();
    draw_info();
}

/*
 * refresh() asks DOS about every session, and keeps each one's room in its
 * cell: a new session gets the first empty cell, from the bottom row up
 * (the manager's own gets the Entrance Hall), and a room whose session has
 * ended is emptied.  Returns nonzero if the selected cell changed.
 */
int refresh(int draw)
{
    int n, r, c, psp, sel = 0;
    long mem;
    char name[9];
    char seen[GRID_ROWS][GRID_COLS];
    struct room *rm;

    memset(seen, 0, sizeof(seen));
    for (n = 0; n < (int)si.sessions; n++) {
        memset(name, 0, sizeof(name));
        psp = sm_qryscb(n, name, &mem);
        if (psp <= 0)
            continue;
        rm = NULL;
        for (r = 0; r < GRID_ROWS && !rm; r++)
            for (c = 0; c < GRID_COLS; c++)
                if (grid[r][c].ses == n) {
                    rm = &grid[r][c];
                    break;
                }
        if (rm)
            r--;
        else if (n == mysess) {
            r = HALL_ROW;
            c = HALL_COL;
        } else {
            for (r = GRID_ROWS - 1; r >= 0 && !rm; r--)
                for (c = 0; c < GRID_COLS; c++)
                    if (grid[r][c].ses < 0 &&
                        !(r == HALL_ROW && c == HALL_COL)) {
                        rm = &grid[r][c];
                        break;
                    }
            if (!rm)
                continue;       /* the house is full */
            r++;
        }
        rm = &grid[r][c];
        seen[r][c] = 1;
        if (rm->ses == n && rm->psp == psp && rm->mem == mem &&
            !strcmp(rm->name, name))
            continue;
        rm->ses = n;
        rm->psp = psp;
        rm->mem = mem;
        strcpy(rm->name, name);
        if (draw)
            draw_cell(r, c);
        if (r == selrow && c == selcol)
            sel = 1;
    }
    for (r = 0; r < GRID_ROWS; r++)
        for (c = 0; c < GRID_COLS; c++)
            if (!seen[r][c] && grid[r][c].ses >= 0) {
                grid[r][c].ses = -1;
                if (draw)
                    draw_cell(r, c);
                if (r == selrow && c == selcol)
                    sel = 1;
            }
    return sel;
}

void select(int r, int c)
{
    int r0 = selrow, c0 = selcol;

    if (r < 0 || r >= GRID_ROWS || c < 0 || c >= GRID_COLS)
        return;
    selrow = r;
    selcol = c;
    draw_cell(r0, c0);
    draw_cell(r, c);
    draw_info();
}

/*
 * find_progs() finds the programs in PATH's directories (see progs[]), each
 * name once (the first that PATH finds, as COMMAND would).
 */
void find_progs(void)
{
    char *p, *q, *name, spec[80], ffb[44];
    int i, n, len;

    nprogs = 0;
    path = getenv("PATH");
    if (!path)
        return;
    strncpy(pathbuf, path, sizeof(pathbuf) - 1);
    for (p = pathbuf; *p && ndirs < MAX_DIRS; p = q) {
        q = strchr(p, ';');
        if (q)
            *q++ = 0;
        else
            q = p + strlen(p);
        len = strlen(p);
        if (!len || len > sizeof(spec) - 6)
            continue;
        dirs[ndirs] = p;
        sprintf(spec, "%s%s*.*", p,
                (p[len - 1] == '\\' || p[len - 1] == ':')? "" : "\\");
        name = ffb + FFB_NAME;
        for (n = sm_find(spec, ffb, 0); !n && nprogs < MAX_PROGS;
             n = sm_find(spec, ffb, 1)) {
            char *ext = strchr(name, '.');
            if (!ext || strcmp(ext, ".BAS") && strcmp(name, COMMAND))
                continue;
            for (i = 0; i < nprogs; i++)
                if (!strcmp(progs[i].name, name))
                    break;
            if (i < nprogs)
                continue;
            strcpy(progs[nprogs].name, name);
            progs[nprogs++].dir = (char)ndirs;
        }
        ndirs++;
    }
}

/*
 * draw_card() draws offer i: its number, its program's name, and what kind
 * of program it is.
 */
void draw_card(int i)
{
    struct prog *pg = &progs[offers[i]];
    int x = WIN_X + 6 + i * (CARD_W + 6);
    char *ext = strchr(pg->name, '.');

    GfxFill(x, CARD_Y, CARD_W, CARD_H, C_BLUE);
    frame(x, CARD_Y, CARD_W, CARD_H, C_WHITE);
    sprintf(buf, "%d", i + 1);
    GfxText(x + 6, CARD_Y + 6, buf, C_YELLOW, -1);
    strncpy(buf, pg->name, ext - pg->name);
    buf[ext - pg->name] = 0;
    GfxText(x + 6, CARD_Y + 40, buf, C_WHITE, -1);
    GfxText(x + 6, CARD_Y + 56, !strcmp(ext, ".BAS")? "BASIC program" :
            "Program", C_LTCYAN, -1);
}

/*
 * draft_open() offers DRAFTS different programs, chosen at random, on cards
 * in the window, for the selected (empty) room; the manager takes the
 * keyboard back, so that 1-3 can choose one (or Esc, cancel).
 */
void draft_open(void)
{
    int i, j, n;

    if (nprogs < 0) {
        srand((unsigned)time(NULL));
        find_progs();
    }
    sm_setkeys(1);              /* (STDOUT is the manager's console) */
    ptr_hide();
    GfxFill(WIN_X, WIN_Y, WIN_COLS * 8, WIN_ROWS * 8, C_BLACK);
    if (!nprogs) {
        GfxText(WIN_X + 8, WIN_Y + 8, "No programs in PATH", C_GRAY, C_BLACK);
        return;
    }
    GfxText(WIN_X + 8, WIN_Y + 8, "Draft a room", C_YELLOW, C_BLACK);
    noffers = nprogs < DRAFTS? nprogs : DRAFTS;
    for (i = 0; i < noffers; i++) {
        do {
            n = rand() % nprogs;
            for (j = 0; j < i && offers[j] != n; j++)
                ;
        } while (j < i);
        offers[i] = n;
        draw_card(i);
    }
    GfxText(WIN_X + 8, WIN_Y + WIN_ROWS * 8 - 16,
            "Press 1-3 or click a card; Esc cancels", C_GRAY, C_BLACK);
    drafting = 1;
}

/*
 * draft_room() starts offer i in a new session, on a console of its own
 * (DRAFT_CON), with a COMMAND.COM that runs the program, and then waits for a
 * key (/W) before its session (and the room) closes, or if the offer is
 * COMMAND itself, that stays until EXIT.  It gets our PATH as its PATH$ (if
 * its command tail, which is limited to 126 characters, has room).  The
 * selected room is the session's, which then gets the keyboard.  COMMAND.COM
 * is on the system drive, as in START; we can't rely on COMSPEC, which
 * COMMAND sets for the programs it runs, but which a SHELL (see sm_isshell)
 * doesn't have.
 */
void draft_room(int i)
{
    struct prog *pg = &progs[offers[i]];
    struct room *rm = &grid[selrow][selcol];
    char *dir = dirs[pg->dir], prog[96];
    int n, len = strlen(dir);

    prog[0] = 0;
    if (strcmp(pg->name, COMMAND))
        sprintf(prog, "%s%s%s", dir,
                (dir[len - 1] == '\\' || dir[len - 1] == ':')? "" : "\\",
                pg->name);
    n = sprintf(cmdline, "%c:\\BD\\BIN\\%s %s", sm_sysdrive(), COMMAND,
                prog[0]? "/W " : "");
    if (strlen(path) + strlen(prog) + 14 <= 126)
        n += sprintf(cmdline + n, "PATH$=\"%s\": ", path);
    strcpy(cmdline + n, prog);
    n = sm_start(DRAFT_CON, cmdline);
    if (n < 0) {
        ptr_hide();
        GfxFill(WIN_X, WIN_Y, WIN_COLS * 8, WIN_ROWS * 8, C_BLACK);
        sprintf(buf, "Unable to start %s", pg->name);
        GfxText(WIN_X + 8, WIN_Y + 8, buf, C_GRAY, C_BLACK);
        drafting = 0;
        return;
    }
    rm->ses = n;
    rm->psp = 0;
    rm->name[0] = 0;
    refresh(1);
    draw_info();
    sm_setkeys(vh >= 0? vh : 1);
    view_update(0);
}

/*
 * enter() gives the window's console the keyboard (see SETKEYS_FOCUS), or
 * if there's none (eg, in the Entrance Hall), takes it back for the
 * manager's own console; an empty room drafts a new one instead.  The next
 * view_update() shows which has it.
 */
void enter(void)
{
    if (grid[selrow][selcol].ses < 0) {
        draft_open();
        return;
    }
    sm_setkeys(vh >= 0? vh : 1);    /* (STDOUT is the manager's console) */
    view_update(0);
}

int main(void)
{
    int r, c, key, mode, b, x, y, ticks = 0, hidden = 0;
    int tick, last = -1;

    mode = sm_getmode(0);       /* (the mode is in the low byte) */
    sm_sysinfo(&si);            /* (PMSTUB runs in real mode instead) */
    if (mode == -1 || sm_setmode(SM_MODE) ||
        (sm_getmode(0) & 0xFF) != SM_MODE) {
        printf("This program requires a VGA\n");
        return 1;
    }
    mode &= 0xFF;
    if (GfxInit()) {
        sm_setmode(mode);
        printf("Unable to load SM\n");
        return 1;
    }
    mysess = sm_getcsn();
    shell = sm_isshell();
    for (r = 0; r < GRID_ROWS; r++)
        for (c = 0; c < GRID_COLS; c++)
            grid[r][c].ses = -1;
    refresh(0);
    b = 0;
    mouse = (sm_mouse(0, &b, &x, &y) == -1);
    if (mouse) {
        x = 0; y = SCR_W - 1;
        sm_mouse(7, &b, &x, &y);
        x = 0; y = SCR_H - 1;
        sm_mouse(8, &b, &x, &y);
        x = SCR_W / 2; y = SCR_H / 2;
        sm_mouse(4, &b, &x, &y);
    }
    draw_all();
    ptr_show();
    for (;;) {
        /*
         * Once a timer tick, we check whether another console has the
         * screen (eg, after SHIFT-TAB), since our video memory and the
         * VGA's ports aren't ours then, so we draw nothing (IOCTL_GETMODE
         * with CL = 2 returns DH = 0), and draw all of it again when we're
         * back; and we update the window, and every 25 ticks, the rooms.
         */
        tick = sm_tick();
        if (tick != last) {
            last = tick;
            if (!(sm_getmode(2) & 0xFF00)) {
                hidden = 1;
                refresh(0);
                sm_sleep(100);
                continue;
            }
            if (hidden) {
                hidden = 0;
                b = 0;
                sm_mouse(5, &b, &x, &y);    /* (discard presses meanwhile) */
                ptr_hide();
                draw_all();
                view_update(1);
            }
            if (++ticks >= 25) {
                ticks = 0;
                ptr_hide();
                if (refresh(1))
                    draw_info();
            }
            view_update(0);
            ptr_show();
        }
        key = sm_key();
        if (key == 27 && drafting) {
            ptr_hide();
            draw_info();        /* (which ends the draft) */
        }
        else if (key == 27 && !shell)
            break;
        if (drafting && key >= '1' && key < '1' + noffers) {
            ptr_hide();
            draft_room(key - '1');
        }
        if (key == 0) {
            key = sm_key();
            ptr_hide();
            if (key == 72)
                select(selrow - 1, selcol);
            else if (key == 80)
                select(selrow + 1, selcol);
            else if (key == 75)
                select(selrow, selcol - 1);
            else if (key == 77)
                select(selrow, selcol + 1);
            ptr_show();
        }
        if (key == 13)
            enter();
        /*
         * Function 05h returns the left button's presses since the last
         * call (in b), and where the last one was, so no click is missed
         * while we sleep.
         */
        b = 0;
        if (mouse && (sm_mouse(5, &b, &x, &y), b)) {
            ptr_hide();
            c = (x - WIN_X - 6) / (CARD_W + 6);
            if (drafting && y >= CARD_Y && y < CARD_Y + CARD_H &&
                x >= WIN_X + 6 && c < noffers &&
                (x - WIN_X - 6) % (CARD_W + 6) < CARD_W)
                draft_room(c);
            else if (x >= GRID_X && y >= GRID_Y &&
                     x < GRID_X + GRID_COLS * CELL) {
                select((y - GRID_Y) / CELL, (x - GRID_X) / CELL);
                enter();
            }
            ptr_show();
        }
        sm_sleep(20);
    }
    if (vh >= 0)
        sm_close(vh);
    sm_setmode(mode);
    return 0;
}
