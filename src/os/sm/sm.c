/*
 * BASIC-DOS Session Manager
 *
 * @author Jeff Parsons <Jeff@pcjs.org>
 * @copyright (c) 2026 Jeff Parsons
 * @license MIT <https://basicdos.com/LICENSE.txt>
 *
 * This file is part of BASIC-DOS, a pcjs.org retro-programming project
 *
 * SM.EXE is a text-mode program that works like OS/2 1.0's Program Selector:
 * one list has the programs that can be started (see find_progs), and the
 * other has the ones that are loaded, which are the sessions that DOS reports
 * (see refresh).
 *
 * A program starts in a new session, on a full-screen console (see start),
 * and selecting a loaded one gives its console the screen and the keyboard
 * (see select).  CTRL-ESC returns to our screen from any of the others (see
 * SETKEYS_SWITCH in ..\INC\DEV.INC), and the switch hotkey (SHIFT-TAB) goes
 * from console to console, including ours, without our help.  On a terminal,
 * which can't send those, the COM driver's keys are CTRL-] and CTRL-\.
 *
 * A program named on the command line (eg, SM DONKEY.BAS) is started right
 * away.  Esc exits, unless we're the SHELL of a session that sysinit loaded
 * (eg, SHELL=SM.EXE), whose exit would close the session (see sm_isshell).
 * A switch, or anything after the name, is a usage error, which ends with exit
 * code ERR_USAGE, so that COMMAND displays our usage.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include "sm.h"

/*
 * DOS numbers sessions from 0 (see DOS_UTL_QRYSCB), but users see them
 * numbered from 1 (eg, "@1" is session 0's console), so we show a session's
 * number plus 1.
 */
struct session {
    int psp;                    /* its program's PSP, or 0 if none */
    char name[9];               /* its program's (or BAS file's) name */
    char keep;                  /* nonzero to keep the name (see start) */
    char waiting;               /* nonzero if it's waiting (see sesinfo) */
    char color;                 /* the color for its type of program */
    unsigned kb;                /* its memory, in K */
    char con[14];               /* its console's monitor or terminal */
} sessions[MAX_SESSIONS];

int nsessions;                  /* SESSIONS= */
int loaded[MAX_SESSIONS];      /* the session #s that have programs */
int mysess;                     /* our session # */
int last = -1;                  /* the last session # started or selected */

struct prog {
    char name[9];
    char dir;                   /* its directory (in dirs[]), or -1 if none */
    char color;                 /* the color for its type (eg, C_BAS) */
    unsigned date;              /* its file's date and size */
    long size;
} progs[MAX_PROGS];
int ndirs;
char *path, *dirs[MAX_DIRS];
char pathbuf[128], cmdline[160];

/*
 * The lists, of progs[] and loaded[], and which one the cursor is in.
 */
struct list {
    char *head;
    int x, w;                   /* the box's left edge and width */
    int n;                      /* # of items */
    int sel, top;               /* the cursor's item, and the first shown */
    int used;                   /* # of rows that have items on the screen */
} lists[LISTS] = {
    { "Available Programs", 0, 38 },
    { "Loaded Programs", 39, 41 }
};
int cur, rows;                  /* (and the # of rows that each one has) */

struct sysinfo si;
int bottom;                     /* the last row, for messages */
int color;                      /* the console's current color */
int c_cursor = C_CURSOR;
int terminal;                   /* nonzero if our console is a terminal */
char buf[84];
char shown[LISTS][44];          /* what's on the last row, below each list */
int any;                        /* nonzero if that includes a message */

/*
 * print() displays a string at column x and row y, in color c.
 */
void print(int x, int y, int c, char *s)
{
    if (c != color)
        sm_ioctl(STDOUT, IOCTL_SETCOLOR, color = c, 0xFF);
    sm_ioctl(STDOUT, IOCTL_SETPOS, y << 8 | x, CUR_HIDE);
    sm_print(s);
}

/*
 * box() draws a box, with the line-drawing characters in s: the top left and
 * right corners, the bottom ones, the horizontal line, and the vertical one
 * (which is last, so that it's a string, too).  Only a box that covers
 * something (fill) needs its blanks, which take most of the time.
 */
void box(int x, int y, int w, int h, int c, char *s, int fill)
{
    int i;

    for (i = 0; i < h; i++) {
        if (!fill && i && i < h - 1) {
            print(x, y + i, c, &s[5]);
            print(x + w - 1, y + i, c, &s[5]);
            continue;
        }
        memset(buf, i && i < h - 1? ' ' : s[4], w);
        buf[0] = !i? s[0] : i < h - 1? s[5] : s[2];
        buf[w - 1] = !i? s[1] : i < h - 1? s[5] : s[3];
        buf[w] = 0;
        print(x, y + i, c, buf);
    }
}

/*
 * show() displays a string on the last row, below list li, if it isn't there
 * already.
 */
void show(int li, char *s)
{
    char *p = shown[li];

    if (strcmp(s, p)) {
        sprintf(p, "%-*.*s", SHOW_LEN, SHOW_LEN, s);
        print(lists[li].x + 2, bottom, C_TEXT, p);
        strcpy(p, s);
    }
}

/*
 * memory() shows how much memory the system has, and how much of it is free
 * (as MEM does), below the list of programs, unless a message is there.  The
 * free amount ends at the last column inside the list's box.
 */
void memory(void)
{
    int n;

    if (!any) {
        n = sprintf(buf, "%uK total", si.memsize);
        sprintf(buf + n, "%*uK free", lists[L_PROGS].w - 9 - n, sm_memfree());
        show(L_PROGS, buf);
    }
}

/*
 * message() shows a message about a program (in place of memory's), or if msg
 * is NULL, erases it.
 */
void message(char *msg, char *name)
{
    if (msg) {
        any = 1;
        sprintf(buf + 40, msg, name);
        show(L_PROGS, buf + 40);
    } else if (any) {
        any = 0;
        memory();
    }
}

/*
 * details() shows what we know about the loaded program that the cursor is on
 * (if it is), below the list of them.
 */
void details(void)
{
    struct session *s = &sessions[loaded[lists[L_LOADED].sel]];

    buf[0] = 0;
    if (cur == L_LOADED)
        sprintf(buf, "Console @%d (%s), %uK used", (int)(s - sessions) + 1,
                s->con, s->kb);
    show(L_LOADED, buf);
}

/*
 * draw_item() draws item i of a list, if it's one that's shown (or erases it,
 * if there's no such item).
 */
void draw_item(int li, int i)
{
    struct list *l = &lists[li];
    int y = i - l->top, n, c;
    char *name;
    struct prog *p;
    struct session *s;

    if (y < 0 || y >= rows)
        return;
    y += LIST_ROW;
    if (i >= l->n) {
        sprintf(buf, "%*s", l->w - 4, "");
        print(l->x + 2, y, C_TEXT, buf);
        return;
    }
    n = sprintf(buf, "%c", terminal? '*' : CH_BULLET);
    if (li == L_LOADED) {
        s = &sessions[loaded[i]];
        name = s->name;
        c = s->color;
        sprintf(buf + n, "%*s[%s]", STATE_COL, "", !s->waiting? "Running" :
                s->waiting == WAITID_MODE? "Blocked" : "Waiting");
    } else {
        p = &progs[i];
        name = p->name;
        c = p->color;
        sprintf(buf + n, "%*ld  %2u-%02u-%02u", SIZE_COL, p->size,
                p->date >> 5 & 15, p->date & 31, ((p->date >> 9) + 80) % 100);
    }
    print(l->x + 2, y, c, buf);
    sprintf(buf, " %-*s ", TITLE_LEN, name);
    print(l->x + 3, y, li == cur && i == l->sel? c_cursor : c, buf);
}

/*
 * draw_list() draws a list's items (and erases any rows after them that had
 * some), and arrows if there are more, above or below them.
 */
void draw_list(int li)
{
    struct list *l = &lists[li];
    int i, n, up = l->top > 0, down = l->top + rows < l->n;

    sprintf(buf, "%s %c %c", up || down? "More:" : "     ",
            !up? ' ' : terminal? '^' : CH_UP,
            !down? ' ' : terminal? 'v' : CH_DOWN);
    print(l->x + l->w - 12, LIST_ROW - 1, C_FRAME, buf);
    n = l->n - l->top;
    if (n > rows)
        n = rows;
    for (i = 0; i < n || i < l->used; i++)
        draw_item(li, l->top + i);
    l->used = n;
}

/*
 * move() moves the cursor to item i of a list, if there is one, scrolling the
 * list if the item isn't shown.
 */
void move(int li, int i)
{
    struct list *l = &lists[li];
    int li0 = cur, i0 = l->sel, top = l->top;

    if (i < 0 || i >= l->n)
        return;
    cur = li;
    l->sel = i;
    if (li != li0)
        draw_item(li0, lists[li0].sel);
    if (i < top)
        top = i;
    else if (i >= top + rows)
        top = i - rows + 1;
    if (top != l->top) {
        l->top = top;
        draw_list(li);
    } else {
        draw_item(li, i0);
        draw_item(li, i);
    }
}

/*
 * draw_all() draws the entire screen.
 */
void draw_all(void)
{
    int i, n, cx;
    struct list *l;

    sm_ioctl(STDOUT, IOCTL_SETCOLOR, color = C_TEXT, 0xFF);
    sm_ioctl(STDOUT, IOCTL_SCROLL, 0, 0);
    n = sm_version(&cx);        /* (as COMMAND's VER displays it) */
    n = sprintf(buf, "   BASIC-DOS %d.%02d", n & 0xFF, n >> 8);
    if (cx >> 8)
        buf[n++] = (char)(cx >> 8);
    n += sprintf(buf + n, cx & 1? " DEBUG" : "");
    sprintf(buf + n, "%*s%c  F1=Help%*s", 64 - n,
            sm_isshell()? "" : "Esc=Exit   ", CH_BAR, 6, "");
    print(0, 0, C_BAR, buf);
    print(32, TITLE_ROW, C_FRAME, "Session Manager");
    print(6, HELP_ROW, C_FRAME, "To start a new session, "
            "select an available program and press Enter.");
    for (i = 0; i < LISTS; i++) {
        l = &lists[i];
        box(l->x, BOX_ROW, l->w, rows + 4, C_FRAME,
            "\xDA\xBF\xC0\xD9\xC4\xB3", 0);
        print(l->x + 4, BOX_ROW + 1, C_FRAME, l->head);
        l->used = 0;
        draw_list(i);
    }
    shown[L_PROGS][0] = shown[L_LOADED][0] = any = 0;
    memory();
    details();
}

/*
 * help() displays what the keys do, until a key is pressed.  The first line
 * that begins with a key's name (%) is for the one that returns to our screen,
 * and the second is for the switch hotkey.
 */
void help(void)
{
    static char *lines[] = {
        "                 Help",
        "Enter      Start or switch to a program",
        "Tab        Go to the other list",
        "A to Z     Find a program by its name",
        "%-9s  Return to this screen",
        "%-9s  Go to the next session",
        "",
        "[Waiting] programs need something (eg,",
        "a key).  [Blocked] ones need the screen",
        "for graphics, but another is using it.",
        "",
        "When a program ends, press any key to",
        "return to this screen.",
        "",
        "Esc=Cancel"
    };
    int i, n = sizeof(lines) / sizeof(lines[0]);
    char *key = terminal? KEY_HOME_COM : KEY_HOME_VKD, next[10];

    strcpy(next, terminal? "Ctrl-\\" : "Shift-Tab");
    if (si.hotkey)
        sprintf(next, "Ctrl-%c", si.hotkey + '@');
    box(36, BOX_ROW - 3, 43, n + 2, C_HELP, "\xC9\xBB\xC8\xBC\xCD\xBA", 1);
    for (i = 0; i < n; i++) {
        sprintf(buf, lines[i], key);
        print(38, BOX_ROW - 2 + i, C_HELP, buf);
        if (lines[i][0] == '%')
            key = next;
    }
    while ((i = sm_key()) == -1)
        sm_sleep(50);
    if (!i)
        sm_key();
    draw_all();
}

/*
 * console() describes the monitor or terminal of session n's console, which
 * is its COM port, or the adapter, which IOCTL_GETMODE identifies: an EGA or
 * VGA has the modes that GETMODE_HAS asks for, and an MDA's mode is always
 * MODE_MONO.
 */
void console(int n, char *con)
{
    char info[FILEINFO_LEN];
    int h;

    strcpy(con, "unknown");
    sprintf(buf, "@%d", n + 1);
    h = sm_open(buf);
    if (h < 0)
        return;
    if (!sm_fileinfo(h, info)) {
        if (!strncmp(info, "COM", 3))
            sprintf(con, "%.4s terminal", info);
        else
            sprintf(con, "%s monitor",
                (sm_ioctl(h, IOCTL_GETMODE, GETMODE_MODE, 0) & 0xFF)
                    == MODE_MONO? "MDA" :
                sm_ioctl(h, IOCTL_GETMODE, GETMODE_HAS, MODE_VGA)
                    == MODE_VGA? "VGA" :
                sm_ioctl(h, IOCTL_GETMODE, GETMODE_HAS, MODE_EGA)
                    == MODE_EGA? "EGA" : "CGA");
    }
    sm_close(h);
}

/*
 * refresh() asks DOS about every session, and draws whatever changed in the
 * list of the loaded ones.  Our own isn't listed, and neither is one that uses
 * another's console (eg, a pipeline's).  When the session that was started or
 * selected last ends, the cursor goes back to the programs; until then, it's
 * on that session, so Enter returns to it.
 */
void refresh(int draw)
{
    int n, psp, changed = 0;
    char *name;
    struct sesinfo info;
    struct session *s;
    struct list *l = &lists[L_LOADED];
    int item = loaded[l->sel];

    l->n = 0;
    for (n = 0; n < nsessions; n++) {
        s = &sessions[n];
        if (n == mysess)
            continue;
        memset(&info, 0, sizeof(info));
        psp = sm_qryscb(n, &info);
        s->kb = info.kb;        /* (before we terminate info.bas) */
        if (psp) {
            if (n == item)
                l->sel = l->n;
            loaded[l->n++] = n;
            if (!s->psp)
                console(n, s->con);
        }
        name = info.bas[0]? info.bas : info.name;
        name[8] = 0;
        name[strcspn(name, " ")] = 0;
        if (s->psp == psp && (!strcmp(s->name, name) ||
            s->keep && !strcmp(name, COMMAND))) {
            if (s->waiting != info.waiting) {
                s->waiting = info.waiting;
                if (draw && !changed)
                    draw_item(L_LOADED, l->n - 1);
            }
            continue;
        }
        s->waiting = info.waiting;
        s->color = info.bas[0]? C_BAS : C_TEXT;
        s->keep = 0;
        if (!psp && n == last) {
            last = -1;
            cur = L_PROGS;
        }
        s->psp = psp;
        strcpy(s->name, name);
        changed = 1;
    }
    if (l->sel >= l->n)
        l->sel = l->n? l->n - 1 : 0;
    if (l->top > l->sel)
        l->top = l->sel;
    if (!l->n)
        cur = L_PROGS;
    if (changed && draw) {
        draw_list(L_LOADED);
        draw_item(L_PROGS, lists[L_PROGS].sel);
    }
    if (draw) {
        memory();
        details();
    }
}

/*
 * set_info() gives progs[i] the date and size of the file in an FFB.
 */
void set_info(int i, char *ffb)
{
    progs[i].date = *(unsigned *)(ffb + FFB_DATE);
    progs[i].size = *(long *)(ffb + FFB_SIZE);
}

/*
 * find_progs() finds the programs in PATH's directories (see progs[]), in
 * alphabetical order (with COMMAND, which starts a prompt), and each name once
 * (the first that PATH finds, as COMMAND would).
 */
void find_progs(void)
{
    char *p, *q, *name, *ext, spec[80], ffb[44];
    int i, n, len, nprogs = 1;

    strcpy(progs[0].name, COMMAND);
    progs[0].dir = -1;
    progs[0].color = C_TEXT;
    sprintf(spec, COMMAND_COM, sm_sysdrive());
    if (!sm_find(spec, ffb, 0))
        set_info(0, ffb);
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
        if (!len || len > sizeof(spec) - 7)
            continue;
        dirs[ndirs] = p;
        sprintf(spec, "%s%s*.BAS", p,
                (p[len - 1] == '\\' || p[len - 1] == ':')? "" : "\\");
        name = ffb + FFB_NAME;
        for (n = sm_find(spec, ffb, 0); !n && nprogs < MAX_PROGS;
             n = sm_find(spec, ffb, 1)) {
            ext = strchr(name, '.');
            if (!ext)
                continue;
            *ext = 0;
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
            progs[i].color = C_BAS;
            set_info(i, ffb);
            nprogs++;
        }
        ndirs++;
    }
    lists[L_PROGS].n = nprogs;
}

/*
 * follow() moves the cursor to session n, which has just been started or
 * selected (see refresh).
 */
void follow(int n)
{
    int i;

    for (i = 0; i < lists[L_LOADED].n; i++)
        if (loaded[i] == n) {
            last = n;
            move(L_LOADED, i);
        }
}

/*
 * start() starts program i in a new session, on a console of its own
 * (NEW_CON), with a COMMAND.COM that runs the program, and then waits for a
 * key (/W) before its session closes, or if the program is COMMAND itself,
 * that stays until EXIT.  It gets our PATH as its PATH$ (if its command tail,
 * which is limited to 126 characters, has room).  COMMAND.COM is on the
 * system drive, as in START; we can't rely on COMSPEC, which COMMAND sets for
 * the programs it runs, but which a SHELL (see sm_isshell) doesn't have.
 *
 * The session's name is COMMAND before the program runs and after it ends
 * (while it waits for a key), so we keep the program's.
 */
void start(int i)
{
    struct prog *pg = &progs[i];
    char *dir, prog[96];
    int n, len, bas = pg->dir >= 0;

    prog[0] = 0;
    if (bas) {
        dir = dirs[pg->dir];
        len = strlen(dir);
        sprintf(prog, "%s%s%s.BAS", dir,
                (dir[len - 1] == '\\' || dir[len - 1] == ':')? "" : "\\",
                pg->name);
    }
    n = sprintf(cmdline, COMMAND_COM, sm_sysdrive());
    n += sprintf(cmdline + n, bas? " /W " : " ");
    if (strlen(path) + strlen(prog) + 14 <= 126)
        n += sprintf(cmdline + n, "PATH$=\"%s\": ", path);
    strcpy(cmdline + n, prog);
    n = sm_start(NEW_CON, cmdline);
    if (n < 0) {
        message("Unable to load %s", pg->name);
        return;
    }
    refresh(0);
    if (bas) {
        strcpy(sessions[n].name, pg->name);
        sessions[n].color = pg->color;
        sessions[n].keep = 1;
    }
    draw_list(L_LOADED);
    follow(n);
}

/*
 * start_name() starts the program named on our command line, which has to be
 * one of the list's (eg, DONKEY.BAS or DONKEY).
 */
void start_name(char *name)
{
    int i;
    char *ext;

    strupr(name);
    ext = strchr(name, '.');
    if (ext && !strcmp(ext, ".BAS"))
        *ext = 0;
    for (i = 0; i < lists[L_PROGS].n; i++)
        if (!strcmp(progs[i].name, name)) {
            move(L_PROGS, i);
            start(i);
            return;
        }
    message("Unable to find %.20s", name);
}

/*
 * select() gives the console of loaded[i] the screen and the keyboard.  A
 * console on another screen (eg, a terminal's) can't have ours, so its driver
 * refuses.
 */
void select(int i)
{
    int n = loaded[i], h, rc = -1;

    sprintf(buf, "@%d", n + 1);
    h = sm_open(buf);
    if (h >= 0) {
        rc = sm_ioctl(h, IOCTL_SETKEYS, SETKEYS_SWITCH, 0);
        sm_close(h);
    }
    if (rc != -1)
        last = n;
    else
        message("Unable to switch to %s", buf);
}

/*
 * find() moves the cursor to the first program that starts with the characters
 * typed so far, which are c and, if more is nonzero, the ones before it.  One
 * character by itself finds the next program after the cursor's, if it's in
 * that list, so that typing it again (after a pause) finds each one.
 */
void find(int c, int more)
{
    static char typed[TITLE_LEN + 1];   /* (one more than a name can match) */
    static int len;
    struct list *l = &lists[L_PROGS];
    int i, j;

    if (!more)
        len = 0;
    if (len < sizeof(typed))
        typed[len++] = (char)c;
    j = len == 1 && cur == L_PROGS? l->sel : l->n - 1;
    for (i = 0; i < l->n; i++) {
        j = j + 1 < l->n? j + 1 : 0;
        if (!strncmp(progs[j].name, typed, len)) {
            move(L_PROGS, j);
            break;
        }
    }
}

/*
 * arrow() moves the cursor for a cursor key: up and down go from the end of a
 * list to the other one (or to the list's other end, if that's empty), and
 * left and right go to the other list.
 */
void arrow(int scan)
{
    struct list *l = &lists[cur];
    int i = l->sel, li = lists[!cur].n? !cur : cur;

    switch (scan) {
    case SCAN_UP:
        if (i)
            move(cur, i - 1);
        else
            move(li, lists[li].n - 1);
        break;
    case SCAN_DOWN:
        if (i + 1 < l->n)
            move(cur, i + 1);
        else
            move(li, 0);
        break;
    case SCAN_LEFT:
    case SCAN_RIGHT:
        move(li, lists[li].sel);
        break;
    case SCAN_PGUP:
        move(cur, i > rows? i - rows : 0);
        break;
    case SCAN_PGDN:
        move(cur, i + rows < l->n? i + rows : l->n - 1);
        break;
    case SCAN_HOME:
        move(cur, 0);
        break;
    case SCAN_END:
        move(cur, l->n - 1);
        break;
    case SCAN_F1:
        help();
        break;
    }
}

int main(int argc, char **argv)
{
    static char aliases[] = {   /* DOS's control keys (see EDIT_KEYS) */
        KEY_CTRLE, SCAN_UP, KEY_CTRLX, SCAN_DOWN,
        KEY_CTRLS, SCAN_LEFT, KEY_CTRLD, SCAN_RIGHT, 0
    };
    char *p, c;
    int key, color0, ticks = 0, idle = 0, typing = 0, more;
    unsigned now, then = 0;

    c = (char)sm_switchar();
    if (argc > 2 || argc > 1 &&
        (argv[1][0] == c || c == '/' && strchr(argv[1], c))) {
        if (sm_isshell())       /* there's no COMMAND to display it */
            printf("Usage error\n");
        return ERR_USAGE;
    }
    /*
     * Raw keys keep CTRL-C from ending us, and switching to our own console
     * does nothing else but make CTRL-ESC return to it.
     */
    bottom = sm_ioctl(STDOUT, IOCTL_GETDIM, 0, 0);
    rows = (bottom >> 8) - LIST_ROOM;
    if ((bottom & 0xFF) < SCR_COLS || rows + LIST_ROOM < MIN_ROWS ||
        sm_ioctl(STDOUT, IOCTL_SETPOS, 0, CUR_HIDE) == -1 ||
        sm_ioctl(STDOUT, IOCTL_SETKEYS, SETKEYS_RAW, 0) == -1 ||
        sm_ioctl(STDOUT, IOCTL_SETKEYS, SETKEYS_SWITCH, 0) == -1) {
        printf("This program requires an 80-column console\n");
        return 1;
    }
    bottom = (bottom >> 8) - 1;
    terminal = sm_ioctl(STDOUT, IOCTL_GETMODE, GETMODE_BIOS, 0) == -1;
    if (terminal || (sm_ioctl(STDOUT, IOCTL_GETMODE, GETMODE_MODE, 0) & 0xFF)
        == MODE_MONO)
        c_cursor = C_REV;
    color0 = sm_ioctl(STDOUT, IOCTL_GETCOLOR, 0, 0) & 0xFF;
    sm_sysinfo(&si);
    mysess = sm_getcsn();
    nsessions = si.sessions > MAX_SESSIONS? MAX_SESSIONS : si.sessions;
    find_progs();
    refresh(0);
    draw_all();
    if (argc > 1)
        start_name(argv[1]);
    for (;;) {
        key = sm_key();
        if (key == -1) {
            idle = 1;
            sm_sleep(50);
            if (++ticks >= 10) {
                ticks = 0;
                refresh(1);
            }
            continue;
        }
        if (key == KEY_ESC && !sm_isshell())
            break;
        /*
         * A character continues the search that the last key began, if it was
         * typed soon enough, which one that was already waiting was, no matter
         * how long that key took us.
         */
        now = sm_ticks();
        more = typing && (!idle || now - then <= FIND_TICKS);
        then = now;
        idle = typing = 0;
        message(NULL, "");
        if (!key)
            arrow(sm_key());
        else if (key == KEY_TAB)
            arrow(SCAN_RIGHT);
        else if (key < ' ' && (p = strchr(aliases, key)) != NULL)
            arrow(p[1]);
        else if (key > ' ') {
            find(toupper(key), more);
            typing = 1;
        } else if (key == KEY_ENTER) {
            refresh(1);
            key = lists[cur].sel;
            if (cur == L_PROGS)
                start(key);
            else
                select(key);
        }
        details();
    }
    sm_ioctl(STDOUT, IOCTL_SETCOLOR, color0, 0xFF);
    sm_ioctl(STDOUT, IOCTL_SCROLL, 0, 0);
    sm_ioctl(STDOUT, IOCTL_SETPOS, 0, CUR_SHOW);
    return 0;
}
