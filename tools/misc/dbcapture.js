#!/usr/bin/env node
/**
 * Converts captured output from DEBUG's DB command (eg, a terminal program's log of a serial console or debugger) to a
 * binary file.
 *
 * Usage: node tools/misc/dbcapture.js capture... [--range=first-last] [--out=file]
 *
 * For example, to save a PC's 128K flash chip, which ends at 4Gb, log these commands (L is at most FFFF), and then
 * convert the log:
 *
 *      DB %%FFFE0000 L8000
 *      DB %%FFFE8000 L8000
 *      DB %%FFFF0000 L8000
 *      DB %%FFFF8000 L8000
 *
 *      node tools/misc/dbcapture.js flash.log --range=FFFE0000-FFFFFFFF --out=flash.bin
 *
 * It uses every line that begins with a linear or physical address (% or %%), and ignores the rest.  A line whose bytes
 * don't match its text column was damaged in transit, and so was a line that doesn't have DB's format, so both are
 * errors, as are unreadable bytes (??), missing addresses, and different values for the same address, whether they're
 * in one capture or several (so a second capture, eg, flash2.log, verifies the first).  If there are any errors, the
 * exit code is 1, and no file is written.
 *
 * Without --range, the addresses are the first through the last that were captured, so a capture that ends early isn't
 * an error.  Without --out, it only checks the captures.  An existing output file is never replaced.
 */

import crypto from "node:crypto";
import fs from "node:fs";

const hex = (n) => n.toString(16).toUpperCase().padStart(8, "0");

function usage(message)
{
    if (message) console.error("error: " + message);
    console.error("usage: node tools/misc/dbcapture.js capture... [--range=first-last] [--out=file]");
    process.exit(1);
}

let files = [], range, out;
for (let arg of process.argv.slice(2)) {
    let match;
    if ((match = arg.match(/^--range=([0-9A-F]{1,8})-([0-9A-F]{1,8})$/i))) {
        range = [parseInt(match[1], 16), parseInt(match[2], 16)];
        if (range[0] > range[1]) usage("invalid range");
    } else if ((match = arg.match(/^--out=(.+)$/))) {
        out = match[1];
    } else if (arg.startsWith("-")) {
        usage("invalid option: " + arg);
    } else {
        files.push(arg);
    }
}
if (!files.length) usage();

let errors = 0;
function error(message)
{
    if (++errors <= 20) console.error("error: " + message);
    if (errors == 21) console.error("(more errors not shown)");
}

/*
 * A line is an address, a space, 16 cells of 3 characters (2 digits, and then a space, or a hyphen after the 8th), a
 * space, and 16 characters of text, where anything but 20h-7Eh is a period.  The cells and characters before the first
 * address and after the last are blank (and a terminal's log may drop the blanks at the end of the line).
 */
let bytes = new Map();
for (let file of files) {
    let lines = fs.readFileSync(file, "latin1").replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "").split(/[\r\n]+/), count = 0;
    lines.forEach((line, i) => {
        let match = line.match(/^%%?([0-9A-F]{8}|[0-9A-F]{6}) (.*)$/);
        if (!match) {
            if (line.startsWith("%")) error(file + ": invalid line " + (i + 1) + ": " + line);
            return;
        }
        let base = parseInt(match[1], 16), row = match[2].padEnd(65), text = row.slice(49), valid = row.length == 65 && !(base & 15);
        let row16 = [];
        for (let col = 0; valid && col < 16; col++) {
            let cell = row.substr(col * 3, 2), end = row[col * 3 + 2];
            if (end != (col == 7? "-" : " ")) valid = false;
            if (cell == "  ") {
                if (text[col] != " ") valid = false;
            } else if (cell == "??") {
                error(file + ": unable to read " + hex(base + col));
            } else if (cell.match(/^[0-9A-F]{2}$/)) {
                let b = parseInt(cell, 16);
                if (text[col] != (b >= 0x20 && b < 0x7F? String.fromCharCode(b) : ".")) valid = false;
                row16.push([base + col, b]);
            } else {
                valid = false;
            }
        }
        if (!valid) {
            error(file + ": invalid line " + (i + 1) + ": " + line);
            return;
        }
        for (let [addr, b] of row16) {
            let prev = bytes.get(addr);
            if (prev !== undefined && prev != b) {
                error(file + ": " + hex(addr) + " is " + hex(b).slice(6) + " instead of " + hex(prev).slice(6));
            }
            bytes.set(addr, b);
            count++;
        }
    });
    console.log(file + ": " + count + " bytes");
}

if (!range) {
    if (!bytes.size) usage("no DB output found");
    let first = Infinity, last = 0;
    for (let addr of bytes.keys()) {
        if (addr < first) first = addr;
        if (addr > last) last = addr;
    }
    range = [first, last];
}
if (range[1] - range[0] >= 0x10000000) usage("range too large");

let data = Buffer.alloc(range[1] - range[0] + 1), missing = -1;
for (let i = 0; i <= data.length; i++) {
    let b = i < data.length? bytes.get(range[0] + i) : 0;
    if (b === undefined) {
        if (missing < 0) missing = i;
        continue;
    }
    if (missing >= 0) {
        error("missing " + hex(range[0] + missing) + "-" + hex(range[0] + i - 1));
        missing = -1;
    }
    data[i] = b;
}
if (errors) {
    console.error(errors + " error" + (errors == 1? "" : "s") + (out? "; " + out + " not written" : ""));
    process.exit(1);
}
console.log(hex(range[0]) + "-" + hex(range[1]) + ": " + data.length + " bytes, SHA-256 " + crypto.createHash("sha256").update(data).digest("hex"));
if (out) {
    try {
        fs.writeFileSync(out, data, { flag: "wx" });
    } catch (err) {
        console.error("error: " + (err.code == "EEXIST"? out + " already exists" : err.message));
        process.exit(1);
    }
    console.log("wrote " + out);
}
