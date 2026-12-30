/*
 * BASIC-DOS Session Manager
 *
 * @author Jeff Parsons <Jeff@pcjs.org>
 * @copyright (c) 2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * This file is part of BASIC-DOS, a pcjs.org retro-programming project
 *
 * SM.EXE divides the screen into four quadrants (see INC\SM.H for the
 * layout), in the VGA's mode 12h, or an EGA's mode 10h, in protected mode (on
 * an 80286 or later).  The top ones list the programs that can be started
 * (see find_progs) and the ones that are running, which are the sessions that
 * DOS reports (see refresh).  The bottom ones show the consoles of the two
 * sessions that were started or selected last, the latest one on the left
 * (see layout).
 *
 * Starting a program (in a new session; see start) or selecting a session
 * gives its console the keyboard, while the manager keeps the screen and the
 * mouse (see select), so the session with the keyboard is always the one on
 * the left.  The switch hotkey (SHIFT-TAB) selects the next session, in the
 * order of the list, which includes the manager's own: when that has the
 * keyboard, the arrow keys, Tab, and Enter work in the lists (see main).
 *
 * A program named on the command line (eg, SM DONKEY.BAS) is started right
 * away.  Esc exits, back to the console's original mode, unless the manager
 * is the SHELL of a session that sysinit loaded (eg, SHELL=SM.EXE), whose
 * exit would close the session (see sm_isshell), so it can't exit.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "sm.h"

/*
 * DOS numbers sessions from 0 (see DOS_UTL_QRYSCB), but users see them
 * numbered from 1 (eg, "@1" is session 0's console), so we show a session's
 * number plus 1.
 */
struct session {
    int psp;                    /* its program's PSP, or 0 if none */
    long mem;                   /* its memory (in bytes) */
    long stamp;                 /* when it was started or selected */
    char name[9];               /* its program's (or BAS file's) name */
} sessions[MAX_SESSIONS];

int nsessions;                  /* SESSIONS= */
int running[MAX_SESSIONS];      /* the session #s that have programs */
long stamp;                     /* the latest stamp */
int mysess;                     /* the manager's session # */
int active;                     /* the session # that has the keyboard */

struct prog {
    char name[13];
    char dir;                   /* its directory (in dirs[]) */
} progs[MAX_PROGS];
int ndirs;
char *path, *dirs[MAX_DIRS];
char pathbuf[128], cmdline[160];

/*
 * The lists, of progs[] and running[], and which one the cursor is in.
 */
struct list {
    char *head;
    int x;                      /* left edge */
    int cols, chars;            /* # of columns, and characters in each */
    int n;                      /* # of items */
    int sel, top;               /* the cursor's item, and the first column */
} lists[LISTS] = {
    { "Programs", 0, 1, PROG_CHARS },
    { "Running", 0, 1, RUN_CHARS }
};
int cur, rows;                  /* (and the # of rows that each one has) */

/*
 * The consoles at the bottom: GFX.DLL's window, the session it shows (or
 * -1), that session's PSP when we opened its console, and our handle for the
 * console (or -1).
 */
struct view {
    int win;
    int ses, psp, h;
} views[VIEWS];

struct sysinfo si;
int hotkey;                     /* the switch hotkey (see sm_trapkeys) */
int mouse;                      /* nonzero if there's a mouse */
int ptron;                      /* nonzero if the pointer is shown */
int scrh = SCR_H;               /* the screen's height */
char buf[84];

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

/*
 * draw_help() describes the keys on the last row, or if msg isn't NULL,
 * shows that and a program's name instead (until the next program starts).
 */
void draw_help(char *msg, char *name)
{
    int n;

    GfxFill(0, HELP_Y, SCR_W, 8, C_BLACK);
    if (msg)
        sprintf(buf, msg, name);
    else {
        n = sprintf(buf, "Enter or click: start or select   ");
        if (si.hotkey)
            n += sprintf(buf + n, "Ctrl-%c", si.hotkey + '@');
        else
            n += sprintf(buf + n, "Shift-Tab");
        n += sprintf(buf + n, ": next session");
        if (!sm_isshell())
            strcpy(buf + n, "   Esc: exit");
    }
    GfxText((SCR_W - strlen(buf) * 8) / 2, HELP_Y, buf,
            msg? C_GRAY : C_CYAN, -1);
}

/*
 * draw_item() draws item i of a list, if its column is one that's shown (or
 * erases it, if there's no such item).  The cursor's is reversed while the
 * manager has the keyboard, and the session that has it is marked.
 */
void draw_item(int li, int i)
{
    struct list *l = &lists[li];
    struct session *s;
    int c = i / rows - l->top, rev;
    char *name;

    if (c < 0 || c >= l->cols)
        return;
    if (i >= l->n)
        sprintf(buf, "%*s", l->chars, "");
    else if (li == L_PROGS) {
        name = progs[i].name;
        sprintf(buf, " %-*.*s", PROG_CHARS - 1, (int)strcspn(name, "."), name);
    } else {
        s = &sessions[running[i]];
        sprintf(buf, "%c%2d  %-8s %5ldK ", running[i] == active? CH_ACTIVE :
                ' ', running[i] + 1, s->name, (s->mem + 1023) / 1024);
    }
    rev = (active == mysess && li == cur && i == l->sel && i < l->n);
    GfxText(l->x + c * l->chars * 8, LIST_Y + i % rows * ROW_H, buf,
            rev? C_BLACK : C_GRAY, rev? C_GRAY : C_BLACK);
}

/*
 * draw_list() draws a list's heading, with an arrow on each side that has
 * more columns (which scrolls the list when it's clicked), and its items.
 */
void draw_list(int li)
{
    struct list *l = &lists[li];
    int i, last = l->top + l->cols;

    sprintf(buf, "%c %s %c", l->top? CH_LEFT : ' ', l->head,
            l->n > last * rows? CH_RIGHT : ' ');
    GfxText(li * LIST_W + (LIST_W - strlen(buf) * 8) / 2, HEAD_Y, buf,
            C_CYAN, C_BLACK);
    for (i = l->top * rows; i < last * rows; i++)
        draw_item(li, i);
    if (!l->n)
        GfxText(li * LIST_W + (LIST_W - 19 * 8) / 2, LIST_Y,
                "No programs in PATH", C_GRAY, C_BLACK);
}

/*
 * move() moves the cursor to item i of a list, if there is one, which
 * scrolls the list if the item's column isn't shown.
 */
void move(int li, int i)
{
    struct list *l = &lists[li];
    int c = i / rows, li0 = cur;

    if (i < 0 || i >= l->n)
        return;
    cur = li;
    if (c < l->top || c >= l->top + l->cols) {
        l->top = c < l->top? c : c - l->cols + 1;
        l->sel = i;
        draw_list(li);
    } else {
        c = l->sel;
        l->sel = i;
        draw_item(li, c);
        draw_item(li, i);
    }
    if (li != li0)
        draw_item(li0, lists[li0].sel);
}

/*
 * draw_title() draws the title of view i, which is reversed if its session
 * has the keyboard.
 */
void draw_title(int i)
{
    int n = views[i].ses, x = i * VIEW_W, key = (n >= 0 && n == active);

    GfxFill(x, TITLE_Y, VIEW_W - 1, TITLE_H, key? C_GRAY : C_BLUE);
    if (n >= 0) {
        sprintf(buf, "%d  %s", n + 1, sessions[n].name);
        GfxText(x + (VIEW_W - strlen(buf) * 8) / 2, TITLE_Y + 2, buf,
                key? C_BLACK : C_GRAY, -1);
    }
}

/*
 * view_close() detaches a view's console, so that nothing more is drawn
 * there, and closes it.
 */
void view_close(struct view *v)
{
    if (v->h >= 0) {
        GfxAttach(v->h, 0);
        sm_close(v->h);
        v->h = -1;
    }
}

/*
 * view_open() opens the console of session n (eg, "@2"), if any, and
 * attaches it to the view's window, which draws all of its text there (see
 * GFXATTACH); from then on, the console's driver draws whatever changes,
 * without us.  A console that has no text to draw (eg, another device's)
 * says so instead.
 */
void view_open(struct view *v, int n)
{
    int x = (v - views) * VIEW_W;

    v->ses = n;
    if (n >= 0) {
        v->psp = sessions[n].psp;
        sprintf(buf, "@%d", n + 1);
        v->h = sm_open(buf);
        if (v->h >= 0 && !GfxAttach(v->h, v->win))
            return;
    }
    GfxFill(x, VIEW_Y, VIEW_W, VIEW_H, C_BLACK);
    if (n >= 0)
        GfxText(x + 8, VIEW_Y + 8, "No text to show", C_GRAY, -1);
}

/*
 * layout() shows the two sessions that were started or selected last, other
 * than the manager's own, with the latest one first, and draws the titles.
 * It leaves a console alone if it's already in the right view, unless all is
 * nonzero.  Every console that moves is detached before any is attached,
 * since that's what saves its graphics, and a view shows only one console.
 */
void layout(int all)
{
    int i, n, want[VIEWS];
    struct view *v;

    want[0] = want[1] = -1;
    for (i = 0; i < lists[L_RUNNING].n; i++) {
        n = running[i];
        if (n == mysess)
            continue;
        if (want[0] < 0 || sessions[n].stamp > sessions[want[0]].stamp) {
            want[1] = want[0];
            want[0] = n;
        }
        else if (want[1] < 0 || sessions[n].stamp > sessions[want[1]].stamp)
            want[1] = n;
    }
    for (i = 0; i < VIEWS; i++) {
        v = &views[i];
        if (all || v->ses != want[i] ||
            v->ses >= 0 && v->psp != sessions[v->ses].psp) {
            view_close(v);
            v->ses = -2;        /* (what it shows has to be drawn) */
        }
    }
    for (i = 0; i < VIEWS; i++) {
        if (views[i].ses == -2)
            view_open(&views[i], want[i]);
        draw_title(i);
    }
}

/*
 * refresh() asks DOS about every session, and returns nonzero if any changed.
 * A session that uses another's console (eg, a pipeline's) isn't listed.  A
 * new one is the latest, whoever started it, except that the session with
 * the keyboard stays ahead of it, so that it keeps its place on the left.  If
 * that session has ended, the manager has the keyboard, once layout() closes
 * its console.
 */
int refresh(void)
{
    int n, psp, changed = 0;
    long mem;
    char names[16], name[9];
    struct session *s;
    struct list *l = &lists[L_RUNNING];

    l->n = 0;
    for (n = 0; n < nsessions; n++) {
        s = &sessions[n];
        memset(names, 0, sizeof(names));
        psp = sm_qryscb(n, names, &mem);
        if (psp) {
            running[l->n++] = n;
            strncpy(name, names[8]? names + 8 : names, 8);
            name[8] = 0;
            if (s->psp == psp && s->mem == mem && !strcmp(s->name, name))
                continue;
            if (!s->psp) {
                s->stamp = ++stamp;
                if (active != mysess)
                    sessions[active].stamp = ++stamp;
            }
            s->mem = mem;
            strcpy(s->name, name);
        }
        else if (!s->psp)
            continue;
        else if (n == active)
            active = mysess;
        s->psp = psp;
        changed = 1;
    }
    if (l->sel >= l->n)
        l->sel = l->n - 1;
    if (l->top > l->sel / rows)
        l->top = l->sel / rows;
    return changed;
}

/*
 * draw_running() draws what depends on the sessions.
 */
void draw_running(int all)
{
    layout(all);
    draw_list(L_RUNNING);
}

/*
 * select() gives a session the keyboard (see SETKEYS_FOCUS): the manager's
 * own takes it back, and any other becomes the latest, so its console is in
 * the first view, whose handle we need.  If its console can't have the
 * keyboard (eg, it's another device's), the manager has it.
 */
void select(int n)
{
    active = n;
    if (n != mysess) {
        sessions[n].stamp = ++stamp;
        layout(0);
        if (views[0].h < 0 || sm_setkeys(views[0].h))
            active = mysess;
    }
    if (active == mysess)
        sm_setkeys(1);          /* (STDOUT is the manager's console) */
    draw_running(0);
    draw_item(L_PROGS, lists[L_PROGS].sel);
}

/*
 * update() checks the sessions, and draws whatever changed.  If a program
 * used START, its new session's console may have the keyboard now, and when
 * that session ends, the console that it took the keyboard from has it again
 * (see open_nofocus and close_focus in the VKD driver), so we select whichever
 * session has it.
 */
void update(void)
{
    int i;

    if (!refresh())
        return;
    ptr_hide();
    draw_running(0);
    for (i = 0; i < VIEWS; i++)
        if (views[i].h >= 0 && views[i].ses != active &&
            sm_haskeys(views[i].h)) {
            select(views[i].ses);
            return;
        }
    if (active == mysess && !sm_haskeys(1))
        sm_setkeys(1);          /* (one that we don't show had it) */
}

/*
 * next() selects the next session in the list (or the first, after the last).
 */
void next(void)
{
    int i, n = lists[L_RUNNING].n;

    for (i = 0; i < n && running[i] != active; i++)
        ;
    select(running[i + 1 < n? i + 1 : 0]);
}

/*
 * find_progs() finds the programs in PATH's directories (see progs[]), in
 * alphabetical order, with each name once (the first that PATH finds, as
 * COMMAND would).
 */
void find_progs(void)
{
    char *p, *q, *name, *ext, spec[80], ffb[44];
    int i, n, len, nprogs = 0;

    path = getenv("PATH");
    if (!path)
        path = "";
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
            ext = strchr(name, '.');
            if (!ext || strcmp(ext, ".BAS") && strcmp(name, COMMAND))
                continue;
            for (i = 0; i < nprogs && (len = strcmp(progs[i].name, name)) < 0;
                 i++)
                ;
            if (i < nprogs) {
                if (!len)
                    continue;
                memmove(&progs[i + 1], &progs[i],
                        (nprogs - i) * sizeof(struct prog));
            }
            strcpy(progs[i].name, name);
            progs[i].dir = (char)ndirs;
            nprogs++;
        }
        ndirs++;
    }
    lists[L_PROGS].n = nprogs;
    n = (nprogs + rows - 1) / rows;
    lists[L_PROGS].cols = n > PROG_COLS? PROG_COLS : n? n : 1;
}

/*
 * start() starts program i in a new session, on a console of its own
 * (NEW_CON), with a COMMAND.COM that runs the program, and then waits for a
 * key (/W) before its session closes, or if the program is COMMAND itself,
 * that stays until EXIT.  It gets our PATH as its PATH$ (if its command tail,
 * which is limited to 126 characters, has room).  COMMAND.COM is on the
 * system drive, as in START; we can't rely on COMSPEC, which COMMAND sets for
 * the programs it runs, but which a SHELL (see sm_isshell) doesn't have.
 */
void start(int i)
{
    struct prog *pg = &progs[i];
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
    n = sm_start(NEW_CON, cmdline);
    if (n < 0) {
        draw_help("Unable to load %s", pg->name);
        return;
    }
    draw_help(NULL, NULL);
    refresh();
    if (n < nsessions && sessions[n].psp)
        select(n);
    else
        draw_running(0);        /* (it has ended already) */
}

/*
 * start_name() starts the program named on our command line, which has to be
 * one of the list's (eg, DONKEY.BAS).
 */
void start_name(char *name)
{
    int i;

    strupr(name);
    for (i = 0; i < lists[L_PROGS].n; i++)
        if (!strcmp(progs[i].name, name)) {
            lists[L_PROGS].sel = i;
            lists[L_PROGS].top = i / rows / lists[L_PROGS].cols *
                                 lists[L_PROGS].cols;
            draw_list(L_PROGS);
            start(i);
            return;
        }
    draw_help("Unable to find %.40s", name);
}

/*
 * act() does what Enter does: starts the cursor's program, or selects its
 * session.
 */
void act(void)
{
    int i = lists[cur].sel;

    if (cur == L_RUNNING)
        select(running[i]);
    else if (i < lists[cur].n)
        start(i);
}

/*
 * click() handles a click at x and y: in a view, it selects the view's
 * session; on an item, it does what Enter does there; and on a heading, it
 * scrolls the list, left or right.
 */
void click(int x, int y)
{
    int li = x / LIST_W, c;
    struct list *l = &lists[li];

    if (y >= TITLE_Y) {
        if (y < HELP_Y && views[li].ses >= 0)
            select(views[li].ses);
        return;
    }
    if (y >= HEAD_Y && y < LIST_Y) {
        c = l->top + (x < li * LIST_W + LIST_W / 2? -1 : 1);
        if (c >= 0 && l->n > (c + l->cols - 1) * rows) {
            l->top = c;
            draw_list(li);
        }
        return;
    }
    x -= l->x;
    y -= LIST_Y;
    if (x < 0 || y < 0)
        return;
    c = x / (l->chars * 8);
    y /= ROW_H;
    if (c < l->cols && y < rows) {
        c = (l->top + c) * rows + y;
        if (c < l->n) {
            move(li, c);
            act();
        }
    }
}

/*
 * arrow() moves the cursor for an arrow key: left and right move between a
 * list's columns, and from the last one, to the other list.
 */
void arrow(int scan)
{
    struct list *l = &lists[cur];
    int i = l->sel, last = l->n - 1;

    if (scan == SCAN_UP)
        move(cur, i - 1);
    else if (scan == SCAN_DOWN)
        move(cur, i + 1);
    else if (scan == SCAN_LEFT)
        move(L_PROGS, cur == L_PROGS? i - rows : lists[L_PROGS].sel);
    else if (scan == SCAN_RIGHT && cur == L_PROGS) {
        if (i / rows < last / rows)
            move(cur, i + rows > last? last : i + rows);
        else
            move(L_RUNNING, lists[L_RUNNING].sel);
    }
}

/*
 * set_hotkey() has our console trap the switch hotkey while the manager has
 * the keyboard (see sm_trapkeys), or it would switch the screen to another
 * console; while a session has it, the hotkey gives it back to us (see
 * SETKEYS_FOCUS).  It's SHIFT-TAB, unless there's a HOTKEY setting, which is
 * a control character, whose scan code depends on its key's place on the
 * keyboard.
 */
void set_hotkey(void)
{
    static char keys[] = "QWERTYUIOP\1]\1\1ASDFGHJKL\1\1\1\1\\ZXCVBNM";
    char *p;

    hotkey = SCAN_TAB | TRAP_SHIFT;
    if (si.hotkey) {
        p = strchr(keys, si.hotkey + '@');
        if (!p)
            return;
        hotkey = 0x10 + (p - keys) | TRAP_CTRL;
    }
    sm_trapkeys(1, &hotkey);
}

void draw_all(void)
{
    int n, cx;

    GfxFill(0, 0, SCR_W, scrh, C_BLACK);
    n = sm_version(&cx);        /* (as COMMAND's VER displays it) */
    n = sprintf(buf, "BASIC-DOS %d.%02d", n & 0xFF, n >> 8);
    if (cx >> 8)
        buf[n++] = (char)(cx >> 8);
    strcpy(buf + n, cx & 1? " DEBUG" : "");
    GfxText(0, VER_Y, buf, C_GRAY, -1);
    draw_help(NULL, NULL);
    draw_list(L_PROGS);
    draw_running(1);
}

/*
 * set_mode() sets our console's video mode, and returns nonzero if the
 * adapter has it.
 */
int set_mode(int m)
{
    return !sm_setmode(m) && (sm_getmode(0) & 0xFF) == m;
}

int main(int argc, char **argv)
{
    int i, key, mode, b, x, y, ticks = 0, hidden = 0;
    int tick, last = -1;

    mode = sm_getmode(0);       /* (the mode is in the low byte) */
    sm_sysinfo(&si);            /* (PMSTUB runs in real mode instead) */
    if (mode != -1 && !set_mode(SM_MODE)) {
        scrh = EGA_H;           /* (no VGA, so try an EGA's mode) */
        if (!set_mode(SM_EGAMODE))
            mode = -1;
    }
    if (mode == -1) {
        printf("This program requires an EGA or VGA\n");
        return 1;
    }
    mode &= 0xFF;
    i = GfxInit();
    for (x = 0; x < VIEWS; x++) {
        views[x].ses = views[x].h = -1;
        if (!i && !(views[x].win = GfxOpen(x * VIEW_W, VIEW_Y, VIEW_W,
                                           VIEW_H)))
            i = -1;
    }
    if (i) {
        for (x = 0; x < VIEWS; x++)
            if (views[x].win)
                GfxClose(views[x].win);
        sm_setmode(mode);
        printf("Unable to load SM\n");
        return 1;
    }
    active = mysess = sm_getcsn();
    nsessions = si.sessions > MAX_SESSIONS? MAX_SESSIONS : si.sessions;
    rows = (scrh - LIST_ROOM) / ROW_H;
    refresh();
    find_progs();
    if (!lists[L_PROGS].n)
        cur = L_RUNNING;
    for (i = 0; i < LISTS; i++)
        lists[i].x = i * LIST_W +
                     (LIST_W / 8 - lists[i].cols * lists[i].chars) / 2 * 8;
    set_hotkey();
    b = 0;
    mouse = (sm_mouse(0, &b, &x, &y) == -1);
    if (mouse) {
        x = 0; y = SCR_W - 1;
        sm_mouse(7, &b, &x, &y);
        x = 0; y = scrh - 1;
        sm_mouse(8, &b, &x, &y);
        x = SCR_W / 2; y = LIST_Y;
        sm_mouse(4, &b, &x, &y);
    }
    draw_all();
    if (argc > 1)
        start_name(argv[1]);
    ptr_show();
    for (;;) {
        /*
         * Once a timer tick, we check whether another console has the
         * screen, since our video memory and the VGA's ports aren't ours
         * then, so we draw nothing (IOCTL_GETMODE with CL = 2 returns DH =
         * 0), and draw all of it again when we're back, with the keyboard
         * (which goes with the screen); and every 9 ticks, we check the
         * sessions.
         */
        tick = sm_tick();
        if (tick != last) {
            last = tick;
            if (!(sm_getmode(2) & 0xFF00)) {
                hidden = 1;
                sm_sleep(100);
                continue;
            }
            if (hidden) {
                hidden = 0;
                b = 0;
                sm_mouse(5, &b, &x, &y);    /* (discard presses meanwhile) */
                ptr_hide();
                active = mysess;
                refresh();
                draw_all();
            }
            if (++ticks >= 9) {
                ticks = 0;
                update();
            }
            ptr_show();
        }
        /*
         * If our console trapped the hotkey, or if we have the keyboard,
         * although we gave it to a session, then the hotkey was pressed.
         * (STDOUT is our console.)
         */
        if (active == mysess? sm_trapkeys(0, &hotkey) : sm_haskeys(1)) {
            ptr_hide();
            next();
            ptr_show();
        }
        key = active == mysess? sm_key() : -1;
        if (key == KEY_ESC && !sm_isshell())
            break;
        if (key != -1) {
            ptr_hide();
            if (key == 0)
                arrow(sm_key());
            else if (key == KEY_TAB)
                move(!cur, lists[!cur].sel);
            else if (key == KEY_ENTER)
                act();
            ptr_show();
        }
        /*
         * Function 05h returns the left button's presses since the last
         * call (in b), and where the last one was, so no click is missed
         * while we sleep.
         */
        b = 0;
        if (mouse && (sm_mouse(5, &b, &x, &y), b)) {
            ptr_hide();
            click(x, y);
            ptr_show();
        }
        sm_sleep(20);
    }
    ptr_hide();
    for (i = 0; i < VIEWS; i++) {
        view_close(&views[i]);
        GfxClose(views[i].win);
    }
    hotkey = 0;
    sm_trapkeys(1, &hotkey);    /* (no key) */
    sm_setmode(mode);
    return 0;
}
