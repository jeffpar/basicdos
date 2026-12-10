#!/usr/bin/env node
/**
 * Checks the procedure headers in BASIC-DOS assembly sources (see AGENTS.md):
 * every DEFPROC (or PROC) needs a header of its own (a banner, a "; name" line, a
 * description, and the Inputs, Outputs, Modifies, and Called by sections, in
 * that order), and its Called by list must name every procedure that calls
 * it, jumps to it, falls into it, or enters it at one of its labels, along
 * with any table (or other data) that holds its address.
 *
 * Usage: node tools/misc/chkhdrs.js [--fix] [--list] [files or folders]
 *
 * With no files or folders, every .asm and .inc file in src is checked, except
 * Microsoft's (src/msbasic, and the original tools in src/tools/dos and os2).  --list prints the callers that were found
 * for each procedure, and --fix updates (or adds) the Called by section of
 * every header that has the other sections, keeping the text of any entry that
 * already names a caller (eg, "ddcon_init (installs it)"); nothing else is
 * changed, so a missing header, name, or description must still be written.
 *
 * How callers are found:
 *
 *   - A module is an .asm file plus the .inc files that it includes, so the
 *     callers of a procedure in an .inc file (eg, utilproc.inc) come from every
 *     module that includes it.
 *   - Another module can refer to a procedure only if it's linked with the
 *     procedure's module (according to the folder's makefile LINK lines and
 *     .lrf files) and declares the procedure external (eg, EXTNEAR).
 *   - A reference to a procedure's DEFLBL entry or local label (eg, "jmp cb0")
 *     from another procedure is listed as "caller (via label)".
 *   - A procedure falls into the next one if its last instruction isn't a RET,
 *     JMP, IRET, or DOS terminate call (or one assembled as bytes, eg "db
 *     OP_RETF", or a macro that ends with one), or if its ENDPROC says "fall
 *     into".
 *   - The END directive's entry point isn't a reference, and neither are
 *     equates, lengths (DEFLEN), or memory operands (eg, "[label+1]").
 *   - A reference outside of any procedure belongs to the data label (or
 *     structure instance, or the first of the code labels) above it (eg,
 *     IOCTBL), and a reference inside a macro
 *     belongs to each procedure that invokes the macro.
 *
 * A Called by entry whose name isn't a symbol in the folder (eg, "INT 21h") is
 * taken as a description of a caller that can't be checked, so it's allowed.
 */

import fs from "fs";
import path from "path";

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), "../..");
const SRC = path.join(ROOT, "src");
const INCDIR = path.join(SRC, "os", "inc");
const THIRDPARTY = /^(msbasic|tools\/dos|tools\/os2)$/;
const SECTIONS = ["Inputs", "Outputs", "Modifies", "Called by"];
const BANNER = /^;{79}\s*$/;
const DEFPROC = /^\s*DEFPROC\s+(\w+)|^(\w+)\s+proc\b/i;
const ENDPROC = /^\s*ENDPROC\s+(\w+)|^(\w+)\s+endp\b/i;
const SKIP = /^\s*(ASSUME|even|IF\w*|ENDIF|ELSE|public|\.\w+)\b/i;
//
// Instructions that never fall through, including RETF, IRET, and far JMPs
// assembled as bytes (eg, "db OP_RETF" or "db 0CBh").
//
const NOEND = /^(ret|retf|iret|jmp|RETURN|LEAVE|db\s+(OP_RETF|OP_IRET|OP_JMPF|0CBh|0CFh|0EAh)\b)/i;
const DATADEF = /^\s*(?:DEFLBL|DEFTBL|DEFPTR|DEFWORD|DEFBYTE|DEFLONG|DEFQUAD|DEFSTR|DEFDATA|DEFABS)\s+(\w+)/i;
const KEYWORDS = new Set(["segment", "ends", "group", "macro", "endm", "equ", "proc", "endp", "struc", "record", "assume", "public", "extrn", "end", "include", "if", "ifdef", "ifndef", "else", "endif", "irp", "rept", "db", "dw", "dd", "dq", "label", "org"]);
const TOKEN = /[A-Za-z_@$?][\w@$?]*/g;

/**
 * Returns the code part of a line (without its comment or any quoted string).
 */
function codeOf(line)
{
    let out = "", quote = null;
    for (const c of line) {
        if (quote) {
            if (c == quote) quote = null;
            continue;
        }
        if (c == '"' || c == "'") { quote = c; continue; }
        if (c == ';') break;
        out += c;
    }
    return out;
}

/**
 * Returns the identifiers in a line's code (but not any after a '.', which
 * are structure fields, or any inside brackets).
 */
function tokensOf(code)
{
    //
    // A symbol in a memory operand (eg, "[clk_runtmrs-3]") is data that's
    // read or written (even when it's code that's patched), not a call.
    //
    code = code.replace(/\[[^\]]*\]/g, " ");
    const tokens = [];
    let m;
    TOKEN.lastIndex = 0;
    while ((m = TOKEN.exec(code))) {
        if (m.index > 0 && code[m.index - 1] == '.') continue;
        tokens.push(m[0]);
    }
    return tokens;
}

/**
 * Splits a macro's arguments, which MASM separates with commas or blanks (a
 * <bracketed> argument can contain either).
 */
function macroArgs(text)
{
    const args = [];
    let cur = "", depth = 0, blank = false, any = false;
    for (const c of text.trim()) {
        if (c == '<') depth++;
        if (c == '>') depth--;
        if (!depth && c == ',') { args.push(cur); cur = ""; blank = false; any = false; continue; }
        if (!depth && /\s/.test(c)) { blank = any; continue; }
        if (blank) { args.push(cur); cur = ""; blank = false; }
        cur += c;
        any = true;
    }
    args.push(cur);
    return args.map((a) => a.replace(/^<(.*)>$/, "$1"));
}

const files = new Map();

/**
 * Parses a file once: its procedures (with their headers), labels, data
 * labels, macros, references, and fall-throughs.
 */
function parse(file)
{
    if (files.has(file)) return files.get(file);
    const text = fs.readFileSync(file, "latin1");
    const lines = text.split("\n");
    const f = { file, text, lines, procs: [], labels: new Map(), symbols: new Set(), macros: new Map(), macroEnds: new Map(), refs: [], falls: [], externs: new Set(), includes: [] };
    files.set(file, f);
    let proc = null, ctx = null, macro = null, macroName = null, lastIns = null, prevIns = null, ended = null, ctxCode = false;
    const defs = new Map();
    const step = (line, i, depth) => {
        const code = codeOf(line);
        let m;
        if (macro) {
            if (/^\s*endm\b/i.test(code)) {
                if (!/^\s*(IRP|REPT|IRPC)\b/i.test(code)) macro = null;
                return;
            }
            for (const t of tokensOf(code)) macro.add(t);
            if (code.trim()) f.macroEnds.set(macroName, code.trim());
            defs.get(macroName).body.push(line);
            return;
        }
        if ((m = code.match(/^(\w+)\s+macro\b(.*)/i))) {
            macro = new Set();
            macroName = m[1].toUpperCase();
            f.macros.set(macroName, macro);
            defs.set(macroName, { params: m[2].split(",").map((p) => p.trim()).filter(Boolean), body: [] });
            return;
        }
        //
        // A macro (of this file) used outside of any procedure is expanded,
        // since it may define labels that compiled code calls (eg, bdfp.asm's
        // FPLABEL and ENTRY).
        //
        if (!proc && depth < 4 && (m = code.match(/^\s+(\w+)\b\s*(.*)$/)) && defs.has(m[1].toUpperCase())) {
            const def = defs.get(m[1].toUpperCase());
            const args = macroArgs(m[2]);
            for (let l of def.body) {
                def.params.forEach((p, n) => { l = l.replace(new RegExp("&?\\b" + p + "\\b&?", "g"), args[n] || ""); });
                step(l, i, depth + 1);
            }
            return;
        }
        if ((m = code.match(/^\s*include\s+(\S+)/i))) {
            f.includes.push(m[1].toLowerCase());
            return;
        }
        //
        // A PROC repeated for another memory model (eg, under IF and ELSE)
        // is the same procedure.
        //
        if ((m = code.match(DEFPROC)) && proc && proc.name == (m[1] || m[2])) return;
        if ((m = code.match(DEFPROC)) && m[1] != "macro") {
            const name = m[1] || m[2];
            if (ended && !NOEND.test(ended.last || "ret")) {
                f.falls.push({ from: ended.name, to: name, last: ended.last });
            }
            ended = null;
            proc = { name, line: i, file };
            f.procs.push(proc);
            f.symbols.add(name);
            return;
        }
        if ((m = code.match(ENDPROC))) {
            if (proc) {
                const fall = /fall(s)? into/i.test(line);
                //
                // Neither does a DOS terminate call (INT 20h, or AH = 4Ch or
                // DOS_PSP_RETURN, then INT 21h).
                //
                const term = /^int\s+20h\b/i.test(lastIns || "") || /^int\s+21h\b/i.test(lastIns || "") && /^mov\s+a(h,\s*(4Ch|DOS_PSP_RETURN)|x,\s*(4C\w\wh|\(?DOS_PSP_RETURN\s+SHL\s+8))\b/i.test(prevIns || "");
                ended = { name: proc.name, last: fall ? "nop" : term ? "ret" : lastIns };
                proc.end = i;
            }
            proc = null;
            return;
        }
        if (/^\s*(EXT\w*|extrn)\b/i.test(code)) {
            for (const t of tokensOf(code)) f.externs.add(t);
            return;
        }
        if (/^\s*public\b/i.test(code)) return;
        //
        // Equates (and lengths) refer to procedures without calling them.
        //
        if (/^\s*(DEFLEN|DEFABS|ASSERT)\b/i.test(code) || /^\s*\w+\s*(=|equ\b)/i.test(code)) return;
        if ((m = code.match(/^\s*DEFLBL\s+(\w+)\s*(?:,\s*(\w+))?/i))) {
            f.symbols.add(m[1]);
            if (proc && (!m[2] || /near|far/i.test(m[2]))) {
                f.labels.set(m[1], proc.name);
            } else if (!proc) {
                ctx = m[1];
                ctxCode = /near|far/i.test(m[2] || "");
                if (!/near|far/i.test(m[2] || "")) ended = null;
            }
            return;
        }
        if (proc && (m = code.match(/^(\w+)\s+label\s+(near|far)\b/i))) {
            f.labels.set(m[1], proc.name);
            f.symbols.add(m[1]);
            return;
        }
        //
        // The END directive names the program's entry point; that's not a call.
        //
        if (/^\s*end\b/i.test(code)) return;
        if ((m = code.match(DATADEF))) {
            f.symbols.add(m[1]);
            if (!proc) { ctx = m[1]; ctxCode = false; ended = null; }
        } else if (!proc && (m = code.match(/^(\w+)\s+(\w+)/)) && !KEYWORDS.has(m[1].toLowerCase()) && !/^(equ|=|macro|segment|ends|group|struc|record|proc|endp|label)$/i.test(m[2])) {
            ctx = m[1];
            ctxCode = false;
            f.symbols.add(m[1]);
            ended = null;
        } else if (!proc && (m = code.match(/^(\w+)\s+label\s+(near|far)\b/i))) {
            //
            // A code entry outside of any procedure starts a new context,
            // unless code above it falls into it (an ORG doesn't).
            //
            const mend = f.macroEnds.get((lastIns || "").split(/\s/)[0].toUpperCase());
            if (!ctxCode || /^org\b/i.test(lastIns || "") || NOEND.test(lastIns || "") || (mend && NOEND.test(mend))) {
                ctx = m[1];
                ctxCode = true;
                lastIns = null;
            }
            f.symbols.add(m[1]);
        } else if (!proc && (m = code.match(/^(\w+)\s+label\b/i))) {
            ctx = m[1];
            ctxCode = false;
            f.symbols.add(m[1]);
        }
        if (/^\s*\w+\s+(segment|ends)\b/i.test(code)) { ctx = null; ctxCode = false; }
        let body = code;
        if ((m = code.match(/^(\w+):/))) {
            if (proc) f.labels.set(m[1], proc.name);
            //
            // Code outside of any procedure (eg, a program's start label and
            // the labels after it) belongs to its first label.
            //
            else if (!ctxCode) { ctx = m[1]; ctxCode = true; f.symbols.add(m[1]); }
            body = code.slice(m[0].length);
        }
        const s = body.trim();
        //
        // A far JMP assembled as bytes ("db OP_JMPF" and its "dw" operands) is
        // one instruction.
        //
        if (s && !/^(ASSUME|even|IF\w*|ENDIF|ELSE|ASSERT|DBG\w*)\b/i.test(s) && !(/^dw\b/i.test(s) && /^db\s+(OP_JMPF|0EAh)\b/i.test(lastIns || ""))) { prevIns = lastIns; lastIns = s; }
        const tokens = tokensOf(body);
        if (!tokens.length) return;
        f.refs.push({ who: proc ? proc.name : ctx, tokens, line: i, inProc: !!proc });
    };
    for (let i = 0; i < lines.length; i++) step(lines[i], i, 0);
    return f;
}

/**
 * Resolves an include name to a file (in the including file's folder, or in
 * src/os/inc).
 */
function resolveInclude(dir, name)
{
    for (const d of [dir, INCDIR]) {
        const p = path.join(d, name);
        if (fs.existsSync(p)) return p;
        const q = fs.existsSync(d) && fs.readdirSync(d).find((n) => n.toLowerCase() == name);
        if (q) return path.join(d, q);
    }
    return null;
}

/**
 * Returns a module's files: an .asm file and every .inc file it includes.
 */
function moduleOf(file)
{
    const seen = [file];
    for (let i = 0; i < seen.length; i++) {
        const f = parse(seen[i]);
        for (const inc of f.includes) {
            const p = resolveInclude(path.dirname(seen[i]), inc);
            if (p && !seen.includes(p)) seen.push(p);
        }
    }
    return seen.map(parse);
}

/**
 * Returns a folder's link groups: a map from each module's name (eg, "convid")
 * to the names of the modules linked with it, from the makefile's LINK lines
 * that join OBJ files with "+" and from any .lrf files.
 */
function linkGroups(dir)
{
    const groups = new Map();
    const addGroup = (list) => {
        const names = list.map((n) => n.split(/[\\/]/).pop().replace(/\.obj$/i, "").toLowerCase()).filter((n) => /^\w+$/.test(n));
        for (const n of names) groups.set(n, new Set([...(groups.get(n) || []), ...names]));
    };
    for (const n of fs.readdirSync(dir)) {
        const p = path.join(dir, n);
        if (/\.lrf$/i.test(n)) {
            const objs = [];
            for (const l of fs.readFileSync(p, "latin1").split(/\r?\n/)) {
                objs.push(...l.split(/[\s+]+/).filter(Boolean));
                if (!/\+\s*$/.test(l)) break;
            }
            addGroup(objs);
        } else if (n.toLowerCase() == "makefile") {
            for (const l of fs.readFileSync(p, "latin1").split(/\r?\n/)) {
                const m = l.match(/^\s+(?:\$\(LINK4?\)|link4?)\s+([^,]*)/i);
                if (m && m[1].includes("+")) addGroup(m[1].split("+").map((s) => s.trim()));
            }
        }
    }
    return groups;
}

const folders = new Map();

/**
 * Finds the callers of every procedure in a folder (and in the .inc files
 * that its modules include).
 */
function analyze(dir)
{
    if (folders.has(dir)) return folders.get(dir);
    const names = fs.readdirSync(dir).filter((n) => /\.(asm|inc)$/i.test(n)).sort();
    const callers = new Map();          // proc file:name -> Map(caller -> Set(notes))
    const symbols = new Set();
    const add = (proc, who, note) => {
        const key = proc.file + ":" + proc.name;
        if (!callers.has(key)) callers.set(key, new Map());
        const m = callers.get(key);
        if (!m.has(who)) m.set(who, new Set());
        m.get(who).add(note);
    };
    const modules = names.filter((n) => /\.asm$/i.test(n)).map((n) => moduleOf(path.join(dir, n)));
    const groups = linkGroups(dir);
    for (const n of names) parse(path.join(dir, n));
    const all = [...new Set(modules.flat())];
    for (const f of all) for (const s of f.symbols) symbols.add(s);
    for (const f of all) for (const l of f.labels.keys()) symbols.add(l);
    for (const mod of modules) {
        //
        // The names this module can see: its own procedures and labels, and
        // the procedures (and DEFLBL entries) of the folder's other modules
        // that it declares external.
        //
        const procs = new Map(), labels = new Map(), macros = new Map(), macroEnds = new Map();
        for (const f of mod) {
            for (const p of f.procs) procs.set(p.name, p);
            for (const [l, p] of f.labels) labels.set(l, { file: f.file, proc: p });
            for (const [k, v] of f.macros) macros.set(k, v);
            for (const [k, v] of f.macroEnds) macroEnds.set(k, v);
        }
        const externs = new Set(mod.flatMap((f) => [...f.externs]));
        const base = (m) => path.basename(m[0].file).replace(/\.asm$/i, "").toLowerCase();
        const group = groups.get(base(mod)) || new Set([base(mod)]);
        for (const other of modules) {
            if (other === mod || !group.has(base(other))) continue;
            for (const f of other) {
                for (const p of f.procs) if (externs.has(p.name) && !procs.has(p.name)) procs.set(p.name, p);
                for (const [l, p] of f.labels) {
                    if (externs.has(l) && !labels.has(l) && new RegExp("^\\s*DEFLBL\\s+" + l + "\\b", "im").test(f.text)) labels.set(l, { file: f.file, proc: p });
                }
            }
        }
        const procOf = (file, name) => parse(file).procs.find((p) => p.name == name);
        for (const f of mod) {
            for (const r of f.refs) {
                if (!r.who) continue;
                let tokens = r.tokens;
                //
                // A macro's tokens include those of the macros it uses (eg,
                // FCALLD's FCALL).
                //
                if (r.inProc && macros.has(tokens[0].toUpperCase())) {
                    const seen = new Set([tokens[0].toUpperCase()]);
                    for (let n = 0; n < tokens.length; n++) {
                        const mac = macros.get(tokens[n].toUpperCase());
                        if (!mac || (n && seen.has(tokens[n].toUpperCase()))) continue;
                        seen.add(tokens[n].toUpperCase());
                        tokens = tokens.concat([...mac]);
                    }
                }
                for (const t of tokens) {
                    let target = procs.get(t), note = "";
                    if (!target) {
                        const l = labels.get(t);
                        if (!l) continue;
                        if (l.file != f.file && !externs.has(t)) continue;
                        target = procOf(l.file, l.proc);
                        note = "via " + t;
                    }
                    if (!target || target.name == r.who) continue;
                    if (target.file != f.file && !mod.some((g) => g.file == target.file) && !externs.has(t)) continue;
                    add(target, r.who, note);
                }
            }
            for (const fl of f.falls) {
                //
                // A macro whose last instruction never falls through (eg,
                // UNLOCK_SCB_RET's JMP) doesn't either.
                //
                const mend = macroEnds.get((fl.last.match(/^\w+/) || [""])[0].toUpperCase());
                if (mend && NOEND.test(mend)) continue;
                const target = procOf(f.file, fl.to);
                if (target) add(target, fl.from, "falls");
            }
        }
    }
    const result = { callers, symbols };
    folders.set(dir, result);
    return result;
}

/**
 * Formats a procedure's callers as Called by entries.
 */
function entries(map)
{
    const items = [];
    for (const who of [...map.keys()].sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()) || a.localeCompare(b))) {
        const notes = map.get(who);
        let via = [...notes].filter((n) => n.startsWith("via ")).sort();
        if (notes.has("") && via.length) via[0] = "also " + via[0];
        if (notes.has("falls")) via.push(notes.has("") || via.length ? "also falls into it" : "falls into it");
        items.push(via.length ? who + " (" + via.join(", ") + ")" : who);
    }
    return items;
}

/**
 * Splits a Called by list into entries (at commas outside parentheses).
 */
function splitEntries(text)
{
    const out = [];
    let depth = 0, cur = "";
    for (const c of text) {
        if (c == '(') depth++;
        if (c == ')') depth--;
        if (c == ',' && !depth) { out.push(cur.trim()); cur = ""; continue; }
        cur += c;
    }
    if (cur.trim()) out.push(cur.trim());
    return out;
}

/**
 * Wraps entries into tab-indented comment lines (79 columns at most), at
 * spaces, so that even an entry with many notes fits.
 */
function wrap(items)
{
    const lines = [];
    let cur = "";
    for (const word of items.join(", ").split(" ")) {
        if (cur && 8 + cur.length + 1 + word.length > 79) { lines.push(cur); cur = word; }
        else cur = cur ? cur + " " + word : word;
    }
    if (cur) lines.push(cur);
    return lines.map((l) => ";\t" + l);
}

/**
 * Finds a procedure's header: the comment block above its DEFPROC (skipping
 * blank lines, ASSUME, and the like), with the banner above that.
 */
function headerOf(lines, at)
{
    let j = at - 1;
    while (j >= 0 && (!lines[j].trim() || SKIP.test(lines[j]))) j--;
    if (j < 0 || !lines[j].startsWith(";")) return null;
    let k = j;
    while (k > 0 && lines[k - 1].startsWith(";")) k--;
    return { start: k, end: j };
}

const opts = { fix: false, list: false };
const targets = [];
for (const arg of process.argv.slice(2)) {
    if (arg == "--fix") opts.fix = true;
    else if (arg == "--list") opts.list = true;
    else targets.push(path.resolve(arg));
}
if (!targets.length) targets.push(SRC);
const todo = [];
const walk = (p) => {
    if (fs.statSync(p).isDirectory()) {
        if (THIRDPARTY.test(path.relative(SRC, p)) || path.basename(p) == "OBJ") return;
        for (const n of fs.readdirSync(p).sort()) walk(path.join(p, n));
    } else if (/\.(asm|inc)$/i.test(p)) {
        todo.push(p);
    }
};
targets.forEach(walk);

/**
 * The callers of an .inc file's procedures come from every folder whose
 * modules include it, so for src/os/inc, the folders that include it are
 * analyzed too.
 */
function callersOf(proc)
{
    const key = proc.file + ":" + proc.name;
    const map = new Map();
    let dirs = [path.dirname(proc.file)];
    if (path.dirname(proc.file) == INCDIR) {
        dirs = [];
        const base = path.basename(proc.file).toLowerCase();
        const scan = (p) => {
            if (fs.statSync(p).isDirectory()) {
                if (path.basename(p) == "msbasic" || path.basename(p) == "OBJ") return;
                if (fs.readdirSync(p).some((n) => /\.asm$/i.test(n) && parse(path.join(p, n)).includes.includes(base))) dirs.push(p);
                for (const n of fs.readdirSync(p)) if (fs.statSync(path.join(p, n)).isDirectory()) scan(path.join(p, n));
            }
        };
        scan(SRC);
    }
    const symbols = new Set();
    for (const d of dirs) {
        const a = analyze(d);
        for (const s of a.symbols) symbols.add(s);
        const m = a.callers.get(key);
        if (m) for (const [who, notes] of m) {
            if (!map.has(who)) map.set(who, new Set());
            for (const n of notes) map.get(who).add(n);
        }
    }
    return { map, symbols };
}

let problems = 0;
for (const file of todo) {
    const f = parse(file);
    const rel = path.relative(ROOT, file);
    let lines = f.lines.slice();
    let changed = false;
    const report = (line, name, msg) => { problems++; console.log(`${rel}:${line + 1}: ${name}: ${msg}`); };
    //
    // Work from the last procedure to the first, so that --fix's changes
    // don't move the headers that are still to be checked.
    //
    for (const proc of f.procs.slice().reverse()) {
        const { map, symbols } = callersOf(proc);
        const want = entries(map);
        if (opts.list) console.log(`${rel}: ${proc.name}: ${want.join(", ") || "(none)"}`);
        const at = lines.findIndex((l, i) => { const m = i >= proc.line && codeOf(l).match(DEFPROC); return m && (m[1] || m[2]) == proc.name; });
        const hdr = headerOf(lines, at);
        if (!hdr) { report(at, proc.name, "no header"); continue; }
        const block = lines.slice(hdr.start, hdr.end + 1);
        if (!BANNER.test(block[0])) report(at, proc.name, "no banner");
        let n = BANNER.test(block[0]) ? 1 : 0;
        while (n < block.length && block[n].trim() == ";") n++;
        const nameLine = block[n] || "";
        if (!new RegExp("^; " + proc.name + "(\\s+\\(.*\\))?\\s*$").test(nameLine)) {
            report(at, proc.name, `name line is "${nameLine}"`);
        }
        const secs = [];
        block.forEach((l, i) => {
            const m = l.match(/^; ([A-Z][\w ]*):\s*$/);
            if (m) secs.push({ name: m[1], at: i });
        });
        const first = secs.length ? secs[0].at : block.length;
        if (!block.slice(n + 1, first).some((l) => l.trim() != ";")) report(at, proc.name, "no description");
        const found = secs.filter((s) => SECTIONS.includes(s.name));
        const missing = SECTIONS.filter((s) => !found.some((x) => x.name == s));
        for (const s of missing) if (s != "Called by" || !opts.fix) report(at, proc.name, `no ${s}`);
        const order = found.map((s) => SECTIONS.indexOf(s.name));
        if (order.some((v, i) => i && v < order[i - 1])) report(at, proc.name, "sections out of order");
        for (const s of found) {
            if (!/^;\t\S/.test(block[s.at + 1] || "")) report(at, proc.name, `${s.name} is empty`);
        }
        //
        // Compare the Called by list with the callers found.
        //
        const cb = found.find((s) => s.name == "Called by");
        let have = [];
        let cbEnd = -1;
        if (cb) {
            cbEnd = cb.at + 1;
            while (cbEnd < block.length && /^;\t/.test(block[cbEnd])) cbEnd++;
            have = splitEntries(block.slice(cb.at + 1, cbEnd).map((l) => l.slice(2)).join(" "));
        }
        const lead = (e) => (e.match(/^[A-Za-z_@$?][\w@$?]*/) || [""])[0];
        const haveNames = new Set(have.map(lead));
        const wantNames = new Set(want.map(lead));
        const absent = [...wantNames].filter((w) => !haveNames.has(w));
        const stale = have.filter((e) => { const l = lead(e); return l && !wantNames.has(l) && symbols.has(l); });
        if (cb || !missing.includes("Called by") || opts.fix) {
            if (absent.length && !opts.fix) report(at, proc.name, `Called by lacks ${absent.join(", ")}`);
            if (stale.length && !opts.fix) report(at, proc.name, `Called by has non-callers: ${stale.map(lead).join(", ")}`);
        }
        if (!want.length && !have.length && !(missing.includes("Called by") && !opts.fix)) {
            report(at, proc.name, "no callers found (describe how it's reached)");
        }
        if (opts.fix && (absent.length || stale.length || !cb) && missing.length <= 1) {
            //
            // Keep any entry the list already has for a caller that was found
            // (unless the generated entry has notes of its own), and any that
            // describes a caller that can't be checked.
            //
            const keep = new Map(have.map((e) => [lead(e), e]));
            const items = want.map((w) => {
                const old = keep.get(lead(w));
                return old && w == lead(w) ? old : w;
            });
            for (const e of have) { const l = lead(e); if (!wantNames.has(l) && !symbols.has(l)) items.push(e); }
            if (!items.length) continue;
            const text = [";", "; Called by:", ...wrap(items)];
            if (cb) {
                lines.splice(hdr.start + cb.at - 1, cbEnd - cb.at + 1, ...text);
            } else {
                lines.splice(hdr.end, 0, ...text);
            }
            changed = true;
        }
    }
    if (changed) {
        fs.writeFileSync(file, lines.join("\n"), "latin1");
        console.log(`${rel}: updated`);
    }
}
if (problems) {
    console.log(`${problems} problem(s)`);
    process.exit(1);
}
