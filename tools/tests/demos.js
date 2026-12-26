#!/usr/bin/env node
/**
 * Demo exerciser: boots every machine on the Demos page (machines/demos/README.md) and the Software Demos page
 * (src/demos/README.md) in headless Chrome
 * and checks that each one starts BASIC-DOS, runs its demo programs, and answers a command on
 * every console (keyboard and serial ports).
 *
 * usage: tools/tests/demos.js [options] [filter ...]
 *
 *      filter          run only the demos whose path contains a filter (eg, dual hd/at/debug /386/)
 *      --url=URL       site to test (default: http://localhost:4040, the local Jekyll server)
 *      --debug         load each page with "?debug=true", so its machines use the DEBUG disk images in disks/debug
 *                      (see _includes/scripts.html), and fail any page that loads a disk image from disks/current
 *                      that has a DEBUG copy
 *      --jobs=N        machines to run at once (default: 4)
 *      --timeout=N     seconds to wait for each machine's demo to appear (default: 180)
 *      --dump          print each machine's screen and serial port text, pass or fail
 *      --list          list the demos and exit
 *
 * The exit code is non-zero if any demo failed.
 *
 * This needs Node 22 or later (for WebSocket), Google Chrome (set CHROME to its path if it
 * isn't in the usual place), and a developer server, because it relies on the uncompiled
 * PCx86 scripts' globals (eg, Component).  The demo list comes from the table's links, so a
 * new row is run automatically; what a demo should display is in the DEMOS table below.
 */
import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');

const HELLO = /L O V E/, PRIMES = /TOTAL PRIMES < 1000: +168/;
//
// The Dual demo runs PRIMES.BAS 100000000, which never ends while the demo is checked, so it checks for a row of
// PRIMES' output instead: five primes of 4 digits or more, which appears within seconds and stays on the screen.
//
const PRIMES_RUN = /(\d{4,} +){4}\d{4,}/;
const PIPES = /\\BIN\\\w+\.TXT:/, DIR = /Directory of A:/, PROMPT = /[A-C]:\\[^ ]*[>\])]/;
const DONKEY = /Press space bar to continue/;

/**
 * What each demo should do, by path (less any pc/, xt/, at/, or 386/); each value is a
 * function of that hardware name, returning:
 *
 *      screen      patterns that must appear in video memory (default: a prompt)
 *      com         serial ports with consoles, which must show a prompt and answer a command
 *      debug       serial port with the BASIC-DOS debugger, which must show its banner
 *      halt        true if the debugger is loaded with /H, so startup waits at its prompt until we send it a G
 *      keys        false if the keyboard's console isn't at a prompt (or there's no keyboard console)
 *      overlay     true to also type a command that uses a function in COMMAND.OVL (on a machine with 64K)
 *      cycle       true to press SHIFT-TAB while waiting (for consoles that share one video page)
 *      graphics    true if the demo switches to a graphics mode (eg, from its CONFIG.BD SHELL line)
 *      mouse       true if the machine must have a serial mouse; any machine with one (as most do) must have it
 *                  found: either it's powered on (DTR and RTS raised), or BASIC-DOS's MOUSE driver has found it
 *                  and left it powered off until a program calls INT 33h (OUT2 and the receive interrupt enabled
 *                  on its port)
 *      pm          true if the demo runs in protected mode (and with paging, on the 386), or false if it
 *                  runs in real mode (default: true on an AT or 386, which run protected mode unless a
 *                  demo's CONFIG.BD has CPU=8088, and unchecked elsewhere)
 *      claude      true if the page has a modem on COM2 (see _includes/modem.html); the page is opened with
 *                  #claudeecho, so that the gateway answers CLAUDE with the question itself (no API key), and
 *                  CLAUDE and then FETCH are typed on the keyboard's console, or if there isn't one, on the
 *                  first com console
 *      fetch       true to type only FETCH (eg, on the Networking PC page, whose diskette has no CLAUDE)
 *      smb         the network drive's letter (C on a PC, or E with two hard disks), to connect it to the GAMES share on
 *                  the keyboard's console, and list one of its folders (which fetches that disk image)
 *      pair        true if the page has a second machine, whose network drive (E:) is connected to the same share
 *                  as the first's (see _includes/pc-pair.html): it must show the same screen patterns, display
 *                  a file that the first machine copies to the share, and play BROGUE /M:BASICDOS.COM with the
 *                  first machine, through the gateway's pipe server (keys are typed more slowly on both, since
 *                  they share the browser's time, so their BIOS keyboard buffers fill sooner)
 */
const DEMOS = {
    'm64':          () => ({ overlay: true }),
    'term':         (hw) => ({ screen: [], keys: false, com: hw == 'at' ? [1, 2] : [1], claude: hw == 'xt' }),
    's80':          () => ({ screen: [HELLO] }),
    'fpu':          () => ({ screen: [HELLO] }),
    'd40':          () => ({ screen: [HELLO, DIR] }),
    'd80':          () => ({ screen: [HELLO, />[^>]*>/] }),
    'p80':          (hw) => ({ screen: [HELLO, PIPES, PRIMES], cycle: hw == 'pc' }),
    'd40/debug':    (hw) => ({ ...DEMOS['d40'](hw), debug: 2 }),
    'd80/debug':    (hw) => ({ ...DEMOS['d80'](hw), debug: 2 }),
    'p80/debug':    (hw) => ({ ...DEMOS['p80'](hw), debug: 2 }),
    'dual':         () => ({ screen: [PRIMES_RUN, DONKEY], keys: false }),
    'dual/debug':   () => ({ ...DEMOS['dual'](), debug: 2 }),
    'dual/multi':   () => ({ screen: [HELLO, DIR, PRIMES, PIPES] }),
    'debug':        () => ({ screen: [HELLO], debug: 2 }),
    'hd/debug':     () => ({ screen: [HELLO], debug: 2, choose: /(\d)\. Install debugger on COM2/ }),
    'serial':       () => ({ screen: [HELLO], com: [1] }),
    'serial/debug': () => ({ screen: [HELLO], com: [1], debug: 2 }),
    'parallel':     () => ({ screen: [HELLO] }),
    'hd':           () => ({ screen: [HELLO], claude: true }),
    //
    // The Software Demos page's programs (see src/demos/README.md), by folder
    //
    'src/demos/ataxx':  () => ({ screen: [/Your move|Thinking/], keys: false }),
    //
    // (PIPES.BAT runs for a while, so the batch page waits for the prompt after its output, before typing a command)
    //
    'src/demos/batch':  () => ({ screen: [HELLO, new RegExp(PIPES.source + '[^]*' + PROMPT.source)] }),
    'src/demos/brogue': () => ({ screen: [/Welcome tae this wee dungeon/], keys: false }),
    'src/demos/claude': () => ({ screen: [HELLO], claude: true }),
    'src/demos/daleks': () => ({ screen: [/Reach the way out/], keys: false }),
    'src/demos/dir':    () => ({ screen: [/Directory of C:\\BD\\DEMOS[^]*files +[\d,]+ bytes/] }),
    'src/demos/paint':  () => ({ screen: [], keys: false, graphics: true, mouse: true }),
    'src/demos/primes': () => ({ screen: [PRIMES] }),
    'src/demos/sieve':  () => ({ screen: [/1899 +PRIMES/] }),
    'src/demos/other/clock':  () => ({ screen: [/DIGITAL  CLOCK/], keys: false }),
    'src/demos/other/tetris': () => ({ screen: [/\.{10}/], keys: false }),
    'vt100':        () => ({ screen: [HELLO], com: [1] }),
    'vt100/debug':  () => ({ screen: [HELLO], com: [1], debug: 2 }),
    'cdrom':        (hw) => ({ screen: [HELLO], claude: true, pm: hw != 'at', mouse: true }),
    'cdrom/debug':  () => ({ screen: [HELLO], pm: true, mouse: true, debug: 2 }),
    'cdrom/dual':   (hw) => ({ screen: [HELLO], pm: hw != 'at' }),
    'cdrom/dual/debug': (hw) => ({ ...DEMOS['cdrom/dual'](hw), debug: 2 }),
    'mpc':          (hw) => ({ screen: [], keys: false, graphics: true, pm: hw != 'at', mouse: true }),
    'lfn':          () => ({ screen: [/Read Me First\.txt/], keys: false, pm: true, mouse: true }),
    'lfn/debug':    () => ({ ...DEMOS['lfn'](), debug: 2 }),
    'sm':           () => ({ screen: [], keys: false, graphics: true, pm: true, mouse: true }),
    'sm/debug':     () => ({ ...DEMOS['sm'](), debug: 2 }),
    'net':          (hw) => ({ screen: [HELLO], claude: hw != 'pc', fetch: true, smb: hw == 'pc' ? 'c' : 'e' }),
    'net/debug':    (hw) => ({ ...DEMOS['net'](hw), debug: 3 }),
    'net/shared':   () => ({ screen: [HELLO, WORK], pair: true }),
    'net/shared/debug': () => ({ screen: [HELLO, WORK], pair: true, debug: 3 }),
    'hd/at/47mb':   () => ({ screen: [HELLO], pm: true, debug: 2 })
};

/**
 * The command typed on every console, and the answer it should display (the command has
 * no shifted characters, which are the ones most likely to be mistyped by key injection), and
 * the question asked on a claude demo, whose answer (with #claudeecho) repeats the question
 * (followed by the next prompt, since keys typed before CLAUDE ends could overflow the BIOS's buffer),
 * and the page that a claude demo then fetches (which doesn't exist, so the answer, after
 * dialing the net gateway, comes from the page's server; see _includes/modem.html).
 */
const COMMAND = 'print 61000-4912\r', ANSWER = /56088/;
const OVERLAY = 'print time$\r', LOADED = /print time\$\s+\d\d:\d\d:\d\d/i;
const QUESTION = 'claude zebra quokka\r', ECHO = /zebra quokka[^]*zebra quokka[^]*[A-C]:\\[^ ]*[>\])]/;
const FETCH = 'fetch basicdos.com/zebra\r', FETCHED = /Unable to find \/zebra/;
const SHARE = (drive) => `net use ${drive}: \\\\basicdos.com\\games\r`, CONNECTED = /\\games[^]*[A-C]:\\[^ ]*[>\])]/;
const LIST = (drive) => `dir ${drive}:castle\r`, LISTED = /CASTLE(\s+|\.)RAN/;
const WORK = /\\WORK[^]*[A-C]:\\[^ ]*[>\])]/;
const SAVE = 'copy a:config.bd e:quokka.txt\r', SAVED = /quokka\.txt[^]*[A-C]:\\[^ ]*[>\])]/;
const SHOW = 'type e:quokka.txt\r', SHOWN = /INCLUDE=PATH[^]*\[PATH\]/;  // (the file's end, which can't scroll off)
const BROGUE = 'b:\rbd\\demos\\brogue /m:basicdos.com\r', STARTED = /Welcome tae this wee dungeon!/, PLAYER2 = /[.Ou ] 2 [.Ou ]/;
//
// BROGUE leaves its map's seed in SEED$ when it quits, so each machine quits and prints SEED$ to compare their maps.
//
const QUIT = 'q', ENDED = /try again[^]*[A-C]:\\[^ ]*[>\])]/, SEED = 'print seed$\r', SEEDED = /print seed\$\s+([0-9A-F]{8})\b/i;

/**
 * Runs in each page: records what the PC sends to its serial ports, and provides the
 * functions used to read and drive the machine.
 */
const HOOKS = `(() => {
    const dx = window.__dx = { com: {} };
    const isText = (m) => m <= 3 || m == 7;
    const all = (t) => (typeof Component == 'undefined'? [] : Component.getComponents().filter((c) => c.type == t));
    setInterval(() => {
        for (const s of all('SerialPort')) {
            if (s.__dx) continue;
            s.__dx = true;
            const n = s.iAdapter, f = s.transmitByte;
            dx.com[n] = '';
            s.transmitByte = function(b) {
                dx.com[n] = (dx.com[n] + String.fromCharCode(b & 0x7f)).slice(-65536);
                return f.call(this, b);
            };
        }
    }, 50);
    const text = (bus, addr, len) => {
        let s = '';
        for (let i = 0; i < len; i += 2) {
            let b = 0;
            try { b = bus.getByteDirect(addr + i); } catch (e) {}
            s += (b >= 32 && b < 127)? String.fromCharCode(b) : ' ';
        }
        return s;
    };
    dx.state = (i = 0) => {
        const cpu = all('CPU')[i], kbd = all('Keyboard')[i];
        if (!cpu) return null;
        return {
            cycles: cpu.getCycles(), running: cpu.isRunning(), cr0: cpu.regCR0 >>> 0,
            graphics: all('Video').some((v) => !isText(v.nMode)),
            mice: all('Mouse').length,
            mouse: all('Mouse').some((m) => m.fActive || !!(m.componentDevice && (m.componentDevice.bMCR & 0x08) && (m.componentDevice.bIER & 0x01))),
            typing: kbd? (kbd.sInjectBuffer || '').length : 0,
            screen: text(cpu.bus, 0xB0000, 4000) + text(cpu.bus, 0xB8000, 0x8000),
            com: dx.com
        };
    };
    dx.type = (s, i = 0, ms = 60) => all('Keyboard')[i].injectKeys(s, ms);
    dx.send = (n, s) => all('SerialPort').filter((c) => c.iAdapter == n)[0].receiveData(s);
    dx.shiftTab = () => { for (const b of [0x2a, 0x0f, 0x8f, 0xaa]) all('Keyboard')[0].addScanCode(b); };
})();`;

const opts = { url: 'http://localhost:4040', jobs: 4, timeout: 180 }, filters = [];
//
// The disk images that have DEBUG copies (see writeDiskettes() in gulpfile.js), for --debug.
//
const DEBUG_DISKS = JSON.parse(readFileSync(join(root, 'machines', 'pcx86', 'diskettes', 'basic-dos.json'), 'utf8'))['@debug'];
for (const arg of process.argv.slice(2)) {
    const m = arg.match(/^--(\w+)(?:=(.*))?$/);
    if (!m) filters.push(arg);
    else opts[m[1]] = m[2] === undefined? true : (isNaN(m[2])? m[2] : +m[2]);
}
const chromePath = process.env.CHROME || [
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser'
].find(existsSync);

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const children = new Set();

/**
 * getDemos()
 *
 * @returns {Array} the demo table's links, as { path, key, hw }
 */
function getDemos()
{
    const demos = [];
    const rows = (...path) => readFileSync(join(root, ...path, 'README.md'), 'utf8').split('\n').filter((line) => line[0] == '|');
    for (const line of rows('machines', 'demos')) {
        for (const m of line.matchAll(/\]\(([^)]+\/)\)/g)) {
            const parts = m[1].match(/^(?:bd\/)?(.*?)\/?(pc|xt|at|386)?\/$/);
            demos.push({ path: m[1], key: parts[1], hw: parts[2] || '' });
        }
    }
    //
    // The Software Demos page's links are to its programs' folders (eg, brogue/), each with one machine.
    //
    for (const line of rows('src', 'demos')) {
        for (const m of line.matchAll(/\]\(([^)]+)\/\)/g)) {
            demos.push({ path: `../../src/demos/${m[1]}/`, key: `src/demos/${m[1]}`, hw: '' });
        }
    }
    //
    // The pages in other pages' lists of additional demo configurations aren't in the table: the VT100
    // Console (with and without the AVO), VT100 Debugger, and empty 47Mb hard disk configurations of the Hard Disk
    // demo (its VT100 Debugger boots the hard disk, and installs the debugger from its startup menus), and the
    // CD-ROM and Multimedia PC demos' VT100 Debuggers (which boot the Serial Debugger diskette).
    //
    for (const hw of ['xt', 'at', '386']) {
        for (const sub of ['vt100/', 'vt100/noavo/']) demos.push({ path: `bd/hd/${hw}/${sub}`, key: 'vt100', hw });
        demos.push({ path: `bd/hd/${hw}/debug/`, key: 'hd/debug', hw });
    }
    //
    // (the VT100 Debugger versions of the other demos' machines, which boot the Serial Debugger diskette, or one of
    // the diskettes with another demo's own configuration and DEBUG.COM: the 40-Col, 80-Col, and Multiple Pages
    // demos' (except on the IBM PC's Multiple Pages machine, which has no COM2), the Dual Monitors and CD-ROM with
    // Dual Monitors demos', and the Serial Console's, VT100 Console's, and Networking demos')
    //
    for (const hw of ['pc', 'xt', 'at', '386']) {
        for (const demo of ['s80', 'fpu']) demos.push({ path: `bd/${demo}/${hw}/debug/`, key: 'debug', hw });
        demos.push({ path: `bd/dual/${hw}/debug/`, key: 'dual/debug', hw });
    }
    for (const path of ['m64/xt/debug', 'parallel/debug']) demos.push({ path: `bd/${path}/`, key: 'debug', hw: 'xt' });
    for (const hw of ['at', '386']) demos.push({ path: `bd/cdrom/dual/${hw}/debug/`, key: 'cdrom/dual/debug', hw });
    for (const hw of ['at', '386']) {
        for (const demo of ['cdrom', 'mpc']) demos.push({ path: `bd/${demo}/${hw}/debug/`, key: 'cdrom/debug', hw });
    }
    for (const hw of ['xt', 'at', '386']) demos.push({ path: `bd/hd/${hw}/vt100/debug/`, key: 'vt100/debug', hw });
    for (const demo of ['d40', 'd80', 'p80']) {
        for (const hw of ['pc', 'xt', 'at', '386']) {
            if (demo != 'p80' || hw != 'pc') demos.push({ path: `bd/${demo}/${hw}/debug/`, key: demo + '/debug', hw });
        }
    }
    for (const hw of ['pc', 'xt', 'at', '386']) {
        demos.push({ path: `bd/net/${hw}/debug/`, key: 'net/debug', hw });
    }
    for (const hw of ['at', '386']) demos.push({ path: `bd/net/shared/${hw}/debug/`, key: 'net/shared/debug', hw });
    demos.push({ path: 'bd/serial/debug/', key: 'serial/debug', hw: '' });
    //
    // (the Session Manager demo, which is in the Demos page's list of featured demos, and its VT100 Debugger,
    // which boots a diskette whose CONFIG.BD loads DEBUG.COM and runs SM.EXE from the hard disk; and the Long
    // Filenames demo, from the same list, whose prompt is in a directory with a space in its name, so nothing
    // is typed there, and its VT100 Debugger)
    //
    demos.push({ path: 'bd/lfn/', key: 'lfn', hw: '386' });
    demos.push({ path: 'bd/lfn/debug/', key: 'lfn/debug', hw: '386' });
    for (const [dir, hw] of [['', '386'], ['at/', 'at']]) {
        demos.push({ path: `bd/sm/${dir}`, key: 'sm', hw });
        demos.push({ path: `bd/sm/${dir}debug/`, key: 'sm/debug', hw });
    }
    for (const hw of ['pc', 'xt', 'at', '386']) demos.push({ path: `bd/dual/multi/${hw}/`, key: 'dual/multi', hw });
    for (const path of ['serial', 'parallel', 'hd/at/47mb']) demos.push({ path: `bd/${path}/`, key: path, hw: '' });
    return demos;
}

/**
 * openPage(url)
 *
 * Starts a headless Chrome of our own (with its own profile) on the page.
 *
 * @returns {Object} { evaluate(expr), problems, close() }
 */
async function openPage(url)
{
    const profile = mkdtempSync(join(tmpdir(), 'demos-'));
    const chrome = spawn(chromePath, [
        '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
        '--disable-background-timer-throttling', '--disable-renderer-backgrounding',
        '--disable-backgrounding-occluded-windows', '--window-size=1600,1200', 'about:blank'
    ], { stdio: 'ignore' });
    children.add(chrome);
    const close = () => {
        chrome.kill('SIGKILL');
        children.delete(chrome);
        try { rmSync(profile, { recursive: true, force: true, maxRetries: 5 }); } catch (e) { /* Chrome may still be exiting */ }
    };
    try {
        let target;
        for (let i = 0; i < 100 && !target; i++) {
            await sleep(100);
            try {
                const port = readFileSync(join(profile, 'DevToolsActivePort'), 'utf8').split('\n')[0];
                const list = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
                target = list.find((t) => t.type == 'page');
            } catch (e) { /* not up yet */ }
        }
        if (!target) throw new Error('Chrome did not start');
        const ws = new WebSocket(target.webSocketDebuggerUrl);
        await new Promise((resolve, reject) => {
            ws.addEventListener('open', resolve);
            ws.addEventListener('error', reject);
        });
        let id = 0;
        const pending = new Map(), problems = [];
        const send = (method, params = {}) => new Promise((resolve) => {
            pending.set(++id, resolve);
            ws.send(JSON.stringify({ id, method, params }));
        });
        ws.addEventListener('message', (ev) => {
            const msg = JSON.parse(ev.data);
            if (msg.id && pending.has(msg.id)) {
                pending.get(msg.id)(msg);
                pending.delete(msg.id);
            } else if (msg.method == 'Page.javascriptDialogOpening') {
                problems.push('alert: ' + msg.params.message);
                send('Page.handleJavaScriptDialog', { accept: true });
            } else if (msg.method == 'Runtime.exceptionThrown') {
                const d = msg.params.exceptionDetails;
                problems.push('exception: ' + (d.exception?.description || d.text).split('\n')[0]);
            }
        });
        await send('Runtime.enable');
        await send('Page.enable');
        await send('Network.enable');
        await send('Network.setCacheDisabled', { cacheDisabled: true });
        await send('Page.addScriptToEvaluateOnNewDocument', { source: HOOKS });
        await send('Page.navigate', { url });
        const evaluate = async (expr) => {
            const r = await send('Runtime.evaluate', { expression: expr, returnByValue: true });
            return r.result?.exceptionDetails? undefined : r.result?.result?.value;
        };
        return { evaluate, problems, close: () => { ws.close(); close(); } };
    } catch (e) {
        close();
        throw e;
    }
}

/**
 * runDemo(demo)
 *
 * @returns {Object} { failures, seconds, state, state2 } (state2 is a second machine's, if checked)
 */
async function runDemo(demo)
{
    const spec = DEMOS[demo.key]?.(demo.hw);
    if (!spec) return { failures: [`no entry for "${demo.key}" in the DEMOS table`], seconds: 0 };
    const start = Date.now(), failures = [], ms = spec.pair? 200 : 60;
    const page = await openPage(`${opts.url}/machines/demos/${demo.path}${opts.debug? '?debug=true' : ''}${spec.claude? '#claudeecho' : ''}`);
    let state = null, state2 = null;
    const strip = (s) => (s || '').replace(/\x1b\[[0-9;?]*[A-Za-z]/g, '');
    const getState = async (m = 0) => {
        const s = await page.evaluate(`window.__dx && __dx.state(${m})`);
        if (s) {
            for (const n in s.com) s.com[n] = strip(s.com[n]);
            if (!m) state = s; else state2 = s;
        }
        return s;
    };
    /**
     * Wait until every check passes on machine m (once it has, it stays passed); returns those that didn't.
     */
    const waitFor = async (checks, seconds, tick, m = 0) => {
        let left = checks;
        for (let i = 0; i < seconds && left.length; i++) {
            await sleep(1000);
            const s = await getState(m);
            if (!s) continue;
            left = left.filter((c) => !c.test(s));
            if (left.length && tick) await tick(i, s);
        }
        return left.map((c) => c.name);
    };
    try {
        const keys = spec.keys !== false;
        const checks = (spec.screen || []).map((re) => ({ name: `screen ${re}`, test: (s) => re.test(s.screen) }));
        if (keys) checks.push({ name: 'screen prompt', test: (s) => PROMPT.test(s.screen) && !s.typing });
        for (const n of spec.com || []) {
            checks.push({ name: `COM${n} prompt`, test: (s) => PROMPT.test(s.com[n]) });
        }
        if (spec.debug) {
            checks.push({ name: `COM${spec.debug} debugger`, test: (s) => /BASIC-DOS Debugger/.test(s.com[spec.debug]) });
        }
        if (spec.graphics) {
            checks.push({ name: 'graphics mode', test: (s) => s.graphics });
        }
        checks.push({ name: 'serial mouse', test: (s) => s.mouse || (!spec.mouse && !s.mice) });
        const pm = spec.pm ?? ((demo.hw == 'at' || demo.hw == '386') || undefined);
        if (pm !== undefined) {
            const bits = demo.hw == '386'? 0x80000001 : 1;
            checks.push({ name: pm? 'protected mode' : 'real mode', test: (s) => ((s.cr0 & bits) >>> 0 == bits) == pm });
        }
        //
        // PCjs supplies a PC or XT's date and time, so its first SHELL shouldn't prompt for them, but if one
        // does on a serial console (eg, the Terminal demo), we press Enter.
        //
        let halted = spec.halt, menus = 0, chosen = false;
        const tick = async (i, s) => {
            //
            // The hard disk's CONFIG.BD has startup menus, which wait for a choice, so at each one, we press Enter
            // for its default (together, the configuration that these checks expect: protected mode where the
            // machine has it, one video console that runs HELLO, no networking drivers, and no debugger); the screen keeps
            // every menu's prompt until the system starts, so a new one is one more than we've answered.  A demo
            // that needs another item (eg, the debugger) has a pattern for it, whose number we type first, at the
            // menu that first displays it.
            //
            const prompts = (s.screen.match(/Enter a choice: \d/g) || []).length;
            if (prompts > menus && !s.typing) {
                menus = prompts;
                const item = !chosen && spec.choose && s.screen.match(spec.choose);
                if (item) chosen = true;
                await page.evaluate(`__dx.type(${JSON.stringify((item? item[1] : '') + '\r')}, 0, ${ms})`);
            }
            //
            // A debugger loaded with /H stops the machine as it starts, and waits at its prompt (eg, "[1]") for a G.
            //
            if (halted && /BASIC-DOS Debugger[^]*[<\[(]\w*[>\])]$/.test(s.com[spec.debug] || '')) {
                halted = false;
                await page.evaluate(`__dx.send(${spec.debug}, "G\\r")`);
            }
            //
            // Switching consoles (eg, on the IBM PC's Multiple Pages demo, whose MDA shows one at a time) waits
            // for a prompt, so that the first console has finished starting.
            //
            if (spec.cycle && i % 10 == 9 && PROMPT.test(s.screen)) await page.evaluate('__dx.shiftTab()');
            for (const n of spec.com || []) {
                if (/Enter new (date|time): $/.test(s.com[n] || '')) await page.evaluate(`__dx.send(${n}, "\\r")`);
            }
        };
        const missing = await waitFor(checks, opts.timeout, tick);
        if (!state) {
            failures.push('the machine never loaded');
        } else if (missing.length) {
            failures.push('missing ' + missing.join(', '));
        } else {
            if (keys) {
                await page.evaluate(`__dx.type(${JSON.stringify(COMMAND)}, 0, ${ms})`);
                if ((await waitFor([{ test: (s) => ANSWER.test(s.screen) }], 45)).length) {
                    failures.push('no answer to a command typed on the keyboard');
                }
                if (spec.overlay) {
                    await page.evaluate(`__dx.type(${JSON.stringify(OVERLAY)}, 0, ${ms})`);
                    if ((await waitFor([{ test: (s) => LOADED.test(s.screen) }], 45)).length) {
                        failures.push('no answer to a command that needs COMMAND.OVL');
                    }
                }
            }
            for (const n of spec.com || []) {
                await page.evaluate(`__dx.send(${n}, ${JSON.stringify(COMMAND)})`);
                if ((await waitFor([{ test: (s) => ANSWER.test(s.com[n]) }], 45)).length) {
                    failures.push(`no answer to a command sent to COM${n}`);
                }
            }
            if (spec.claude || spec.fetch) {
                const n = keys? 0 : spec.com[0], q = JSON.stringify(QUESTION);
                if (spec.claude) {
                    await page.evaluate(n? `__dx.send(${n}, ${q})` : `__dx.type(${q})`);
                    if ((await waitFor([{ test: (s) => ECHO.test(n? s.com[n] : s.screen) }], 60)).length) {
                        failures.push('no answer from CLAUDE');
                    }
                }
                await page.evaluate(n? `__dx.send(${n}, ${JSON.stringify(FETCH)})` : `__dx.type(${JSON.stringify(FETCH)})`);
                if ((await waitFor([{ test: (s) => FETCHED.test(n? s.com[n] : s.screen) }], 60)).length) {
                    failures.push('no answer from FETCH');
                }
            }
            if (spec.smb) {
                await page.evaluate(`__dx.type(${JSON.stringify(SHARE(spec.smb))})`);
                if ((await waitFor([{ test: (s) => CONNECTED.test(s.screen) && !s.typing }], 90)).length) {
                    failures.push('no prompt after NET USE');
                } else {
                    await page.evaluate(`__dx.type(${JSON.stringify(LIST(spec.smb))})`);
                    if ((await waitFor([{ test: (s) => LISTED.test(s.screen) }], 90)).length) {
                        failures.push('no listing of the GAMES share');
                    }
                }
            }
            if (spec.pair) {
                const screens = (spec.screen || []).map((re) => ({ name: `second machine's screen ${re}`, test: (s) => re.test(s.screen) && !s.typing }));
                const missing2 = await waitFor(screens, opts.timeout, null, 1);
                if (missing2.length) {
                    failures.push('missing ' + missing2.join(', '));
                } else {
                    await page.evaluate(`__dx.type(${JSON.stringify(SAVE)}, 0, ${ms})`);
                    if ((await waitFor([{ test: (s) => SAVED.test(s.screen) && !s.typing }], 60)).length) {
                        failures.push('no prompt after copying a file to the share');
                    } else {
                        await page.evaluate(`__dx.type(${JSON.stringify(SHOW)}, 1, ${ms})`);
                        if ((await waitFor([{ test: (s) => SHOWN.test(s.screen) }], 60, null, 1)).length) {
                            failures.push("the second machine didn't display the first machine's file");
                        } else {
                            await page.evaluate(`__dx.type(${JSON.stringify(BROGUE)}, 0, ${ms})`);
                            if ((await waitFor([{ test: (s) => STARTED.test(s.screen) }], 60)).length) {
                                failures.push("BROGUE didn't start on the first machine");
                            } else {
                                await page.evaluate(`__dx.type(${JSON.stringify(BROGUE)}, 1, ${ms})`);
                                if ((await waitFor([{ test: (s) => STARTED.test(s.screen) }], 60, null, 1)).length) {
                                    failures.push("BROGUE didn't start on the second machine");
                                } else if ((await waitFor([{ test: (s) => PLAYER2.test(s.screen) }], 30)).length) {
                                    failures.push("the first machine's BROGUE didn't show the second machine's player");
                                } else {
                                    let ended = true;
                                    for (const m of [0, 1]) {
                                        await page.evaluate(`__dx.type(${JSON.stringify(QUIT)}, ${m}, ${ms})`);
                                        if ((await waitFor([{ test: (s) => ENDED.test(s.screen) && !s.typing }], 60, null, m)).length) {
                                            failures.push(`BROGUE didn't quit on machine ${m + 1}`);
                                            ended = false;
                                            break;
                                        }
                                        await page.evaluate(`__dx.type(${JSON.stringify(SEED)}, ${m}, ${ms})`);
                                        if ((await waitFor([{ test: (s) => SEEDED.test(s.screen) }], 30, null, m)).length) {
                                            failures.push(`no SEED$ on machine ${m + 1}`);
                                            ended = false;
                                            break;
                                        }
                                    }
                                    if (ended) {
                                        const seeds = await page.evaluate(`[0, 1].map((m) => (__dx.state(m).screen.match(${SEEDED}) || [])[1])`);
                                        if (!seeds || seeds[0] != seeds[1]) failures.push(`the BROGUEs have different maps (${seeds})`);
                                    }
                                }
                            }
                        }
                    }
                }
            }
            const cycles = state.cycles;
            await sleep(1000);
            await getState();
            if (!state.running || state.cycles == cycles) failures.push('the machine stopped');
        }
        if (opts.debug) {
            const loaded = await page.evaluate(`performance.getEntriesByType('resource').map((e) => new URL(e.name).pathname)`) || [];
            for (const path of new Set(loaded)) {
                if (path.startsWith('/disks/current/') && DEBUG_DISKS[path.replace('/current/', '/debug/')]) failures.push('loaded ' + path);
            }
        }
        failures.push(...new Set(page.problems));
    } finally {
        page.close();
    }
    return { failures, seconds: Math.round((Date.now() - start) / 1000), state, state2 };
}

/**
 * dump(state)
 *
 * Prints the non-blank rows of video memory (as 80-column rows) and each serial port's text.
 */
function dump(state)
{
    if (!state) return;
    const show = (name, text) => (text.match(/.{80}/g) || []).forEach((row, i) => {
        if (row.trim()) console.log(`      ${name} ${String(i).padStart(3)}  ${row.trimEnd()}`);
    });
    const color = state.screen.slice(2000), half = color.length / 2;
    show('B000', state.screen.slice(0, 2000));
    show('B800', color.slice(half) == color.slice(0, half)? color.slice(0, half) : color);  // (a CGA's 16K repeats)
    for (const n in state.com) {
        if (state.com[n].trim()) console.log(`      COM${n}: ${JSON.stringify(state.com[n].slice(-600))}`);
    }
}

const demos = getDemos().filter((d) => !filters.length || filters.some((f) => ('/' + d.path).includes(f)));
if (opts.list) {
    demos.forEach((d) => console.log(d.path));
    process.exit(0);
}
if (!chromePath) {
    console.error('Google Chrome not found; set CHROME to its path');
    process.exit(2);
}
try {
    if (!(await fetch(`${opts.url}/machines/demos/`)).ok) throw new Error();
} catch (e) {
    console.error(`${opts.url}/machines/demos/ isn't responding; start the Jekyll server first`);
    process.exit(2);
}
for (const sig of ['SIGINT', 'SIGTERM']) {
    process.on(sig, () => {
        children.forEach((c) => c.kill('SIGKILL'));
        process.exit(130);
    });
}

let next = 0, failed = 0;
await Promise.all(Array.from({ length: Math.min(opts.jobs, demos.length) }, async () => {
    while (next < demos.length) {
        const demo = demos[next++];
        let result;
        try {
            result = await runDemo(demo);
        } catch (e) {
            result = { failures: [e.message], seconds: 0 };
        }
        const ok = !result.failures.length;
        if (!ok) failed++;
        console.log(`${ok? 'PASS' : 'FAIL'}  ${demo.path.padEnd(20)} ${String(result.seconds).padStart(4)}s`);
        result.failures.forEach((f) => console.log(`      ${f}`));
        if (!ok || opts.dump) {
            dump(result.state);
            if (result.state2) {
                console.log('      (second machine)');
                dump(result.state2);
            }
        }
    }
}));
console.log(`\n${demos.length - failed} of ${demos.length} demos passed`);
process.exit(failed? 1 : 0);
