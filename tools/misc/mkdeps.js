#!/usr/bin/env node
/**
 * Keeps the makefiles' dependencies on include files up to date (mk.sh and mkdos.sh run this before every build; see
 * tools/release.sh), so that a change to an include file rebuilds only the modules that use it.
 *
 * Every rule in the makefiles of src/os, src/tests, and src/msbasic that has a source file (.ASM or .C) must list all
 * the include files that the source includes, directly or indirectly (even if they're conditional, since one mode or
 * another may need them).  If a makefile has an INCS macro, it's the include files that most of its modules use, and a
 * rule whose module uses all of them has $(INCS) instead of their names.
 *
 * A rule (or macro) is rewritten only if its list is wrong, and everything else in the makefile is left alone.
 * Include files are looked for as MASM and CL do: in the makefile's folder, and then in the folders that the rule's
 * commands name with /I.  A name in angle brackets (eg, <stdio.h>) is a compiler's own file, so it's ignored.
 * An include file that doesn't exist is ignored, too: MASM reports it, unless it's for a condition that's never true
 * (as in some of src/msbasic's modules).
 *
 * Usage: node tools/misc/mkdeps.js [--check] [--regroup] [--src=folder]
 *
 * --check fails if any list is wrong, instead of rewriting it, --regroup chooses each INCS macro's files again (which
 * otherwise happens only if it's empty, or one of its files no longer exists), and --src names another copy of src.
 */

import fs from "fs";
import path from "path";

const FOLDERS = ["os", "tests", "msbasic"];
const WIDTH = 79;

let src = "src", check = false, regroup = false;
for (let arg of process.argv.slice(2)) {
    if (arg == "--check") {
        check = true;
    } else if (arg == "--regroup") {
        regroup = true;
    } else if (arg.startsWith("--src=")) {
        src = arg.slice(6);
    } else {
        console.error("Usage: node tools/misc/mkdeps.js [--check] [--regroup] [--src=folder]");
        process.exit(1);
    }
}

let errors = 0, folders = new Map(), includes = new Map();

/**
 * resolve(dir, name)
 *
 * @param {string} dir
 * @param {string} name (a DOS path, relative to dir, in any case)
 * @returns {string|undefined} (the file or folder's actual path, if it exists)
 */
function resolve(dir, name)
{
    for (let part of name.split(/[\\/]/)) {
        if (part == "" || part == ".") continue;
        if (part == "..") {
            dir = path.join(dir, part);
            continue;
        }
        let names = folders.get(dir);
        if (!names) {
            names = new Map();
            if (fs.existsSync(dir) && fs.statSync(dir).isDirectory()) {
                for (let n of fs.readdirSync(dir)) names.set(n.toUpperCase(), n);
            }
            folders.set(dir, names);
        }
        let actual = names.get(part.toUpperCase());
        if (!actual) return undefined;
        dir = path.join(dir, actual);
    }
    return dir;
}

/**
 * getIncludes(file)
 *
 * @param {string} file
 * @returns {Array.<string>} (the names that the file includes itself)
 */
function getIncludes(file)
{
    let names = includes.get(file);
    if (!names) {
        let re = /\.[ch]$/i.test(file)? /^[ \t]*#[ \t]*include[ \t]*"([^"]+)"/gim : /^[ \t]*include[ \t]+([^\s;]+)/gim;
        names = Array.from(fs.readFileSync(file, "latin1").matchAll(re), (m) => m[1]);
        includes.set(file, names);
    }
    return names;
}

/**
 * addIncludes(file, dir, dirs, list)
 *
 * @param {string} file
 * @param {string} dir (the makefile's folder)
 * @param {Array.<string>} dirs (the folders to search, as DOS paths relative to dir)
 * @param {Map} list (actual path of each include file -> the DOS path to list)
 */
function addIncludes(file, dir, dirs, list)
{
    for (let name of getIncludes(file)) {
        let folder = dirs.find((d) => resolve(dir, d + "\\" + name));
        if (folder === undefined) continue;
        let dosPath = (folder? folder + "\\" : "") + name;
        let actual = resolve(dir, dosPath);
        if (list.has(actual)) continue;
        list.set(actual, dosPath.replace(/\//g, "\\").toUpperCase());
        addIncludes(actual, dir, dirs, list);
    }
}

/**
 * wrap(text, names)
 *
 * @param {string} text (eg, a rule's target and colon)
 * @param {Array.<string>} names
 * @returns {string} (one or more lines, continued with backslashes)
 */
function wrap(text, names)
{
    let lines = [text], columns = text.length;
    names.forEach(function(name, i) {
        let sep = lines.length == 1 && columns == text.length && text.endsWith("=")? "" : " ";
        let room = WIDTH - (i < names.length - 1? 2 : 0);
        if (columns + sep.length + name.length > room) {
            lines[lines.length - 1] += " \\";
            lines.push("\t");
            columns = 8;
            sep = "";
        }
        lines[lines.length - 1] += sep + name;
        columns += sep.length + name.length;
    });
    return lines.join("\n");
}

/**
 * sortNames(list)
 *
 * @param {Array.<string>} list
 * @returns {Array.<string>} (sorted, with the names that have no path first)
 */
function sortNames(list)
{
    return list.sort((a, b) => a.includes("\\") - b.includes("\\") || (a < b? -1 : 1));
}

/**
 * updateMakefile(file)
 *
 * @param {string} file
 */
function updateMakefile(file)
{
    let dir = path.dirname(file);
    let text = fs.readFileSync(file, "latin1");
    /**
     * Join continued lines into items, remembering each one's original text.
     */
    let items = [], macros = {};
    for (let line of text.split("\n")) {
        let last = items[items.length - 1];
        if (last && last.more) {
            last.raw += "\n" + line;
            last.text = last.text.replace(/\\$/, "") + line;
        } else {
            items.push(last = {raw: line, text: line});
        }
        last.more = !/^\s*#/.test(last.text) && line.endsWith("\\");
    }
    let expand = (s) => s.replace(/\$\((\w+)\)/g, (m, name) => name in macros? expand(macros[name]) : m);
    let rules = [], incs = null, rule = null;
    for (let item of items) {
        let m;
        if (/^\s*(#|$)/.test(item.text)) {
            continue;
        } else if (/^\s/.test(item.text)) {
            if (rule) rule.commands += item.text + "\n";
        } else if ((m = item.text.match(/^(\w+)\s*=\s*(.*)$/))) {
            macros[m[1]] = m[2];
            if (m[1] == "INCS") incs = item;
        } else if ((m = item.text.match(/^([^.\s:=][^:=]*?)\s*:\s*(.*)$/))) {
            rule = {item, target: m[1], names: m[2].split(/\s+/).filter(Boolean), commands: ""};
            rules.push(rule);
        } else {
            rule = null;
        }
    }
    /**
     * Find what each rule's sources include.  A source that another one includes is an include file, too.
     */
    rules = rules.filter(function(rule) {
        let dirs = [""].concat(Array.from(expand(rule.commands).matchAll(/\s\/I(\S+)/g), (m) => m[1]));
        rule.includes = new Map();
        rule.sources = rule.names.filter((name) => /\.(asm|c)$/i.test(name));
        for (let name of rule.sources) {
            let source = resolve(dir, name);
            if (source) {
                addIncludes(source, dir, dirs, rule.includes);
            } else {
                console.error("error: " + file + " has no " + name + " for " + rule.target);
                errors++;
            }
        }
        rule.sources = rule.sources.filter((name) => !rule.includes.has(resolve(dir, name)));
        return rule.sources.length > 0;
    });
    /**
     * INCS is whichever of the most common include files make the lists shortest.
     */
    let group = [];
    if (incs) {
        group = macros.INCS.split(/\s+/).filter(Boolean).map((name) => ({name, actual: resolve(dir, name)}));
        if (regroup || !group.length || group.some((inc) => !inc.actual)) {
            let counts = new Map();
            for (let rule of rules) {
                for (let [actual, name] of rule.includes) {
                    let inc = counts.get(actual);
                    if (!inc) counts.set(actual, inc = {name, actual, count: 0});
                    inc.count++;
                }
            }
            let all = Array.from(counts.values()).sort((a, b) => b.count - a.count || (a.name < b.name? -1 : 1));
            let best = 0, saved = 0;
            for (let n = 1; n <= all.length; n++) {
                let users = rules.filter((rule) => all.slice(0, n).every((inc) => rule.includes.has(inc.actual)));
                let saves = users.length * (n - 1) - n;
                if (saves > saved) {
                    saved = saves;
                    best = n;
                }
            }
            group = all.slice(0, best);
            incs.raw = wrap("INCS=", sortNames(group.map((inc) => inc.name)));
        }
    }
    for (let rule of rules) {
        let actuals = new Set(rule.includes.keys()), names = sortNames(Array.from(rule.includes.values()));
        if (group.length && group.every((inc) => actuals.has(inc.actual))) {
            let grouped = new Set(group.map((inc) => inc.actual));
            names = ["$(INCS)"].concat(names.filter((name) => !grouped.has(resolve(dir, name))));
        }
        let others = rule.names.filter((name) => !rule.sources.includes(name) && !/\.(asm|c|inc|h)$/i.test(name) && name != "$(INCS)");
        let old = rule.names.filter((name) => !rule.sources.includes(name) && !others.includes(name));
        if (old.map((name) => name.toUpperCase()).sort().join() == names.slice().sort().join()) continue;
        rule.item.raw = wrap(rule.target + ":", rule.sources.concat(names, others));
    }
    let updated = items.map((item) => item.raw).join("\n");
    if (updated == text) return;
    if (check) {
        console.error("error: " + file + "'s dependencies are out of date (run \"node tools/misc/mkdeps.js\")");
        errors++;
    } else {
        fs.writeFileSync(file, updated, "latin1");
        console.log("Updated the dependencies in " + file);
    }
}

/**
 * findMakefiles(dir)
 *
 * @param {string} dir
 * @returns {Array.<string>}
 */
function findMakefiles(dir)
{
    let files = [];
    for (let entry of fs.readdirSync(dir, {withFileTypes: true})) {
        let name = path.join(dir, entry.name);
        if (entry.isDirectory()) {
            files.push(...findMakefiles(name));
        } else if (/^makefile$/i.test(entry.name)) {
            files.push(name);
        }
    }
    return files;
}

for (let folder of FOLDERS) findMakefiles(path.join(src, folder)).sort().forEach(updateMakefile);
process.exit(errors? 1 : 0);
