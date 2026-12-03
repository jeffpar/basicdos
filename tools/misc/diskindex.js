#!/usr/bin/env node
/**
 * Builds the file indexes that a program in a PCjs machine can search with a LOAD request (see FDC.intDOS() and
 * DiskMenu.getFiles() in machines/pcx86/modules/v2), which the disk lists name with "@files":
 *
 *      node tools/misc/diskindex.js diskettes
 *      node tools/misc/diskindex.js discs [--cache=folder] [--max=n] [--only=regex] [--parallel=n]
 *
 * "diskettes" reads every diskette in the lists of machines/pcx86/diskettes.json (and the lists it names), from
 * the local disk repositories (this repository's disks folder, and ../pcjs/disks for the others), and writes
 * disks/indexes/diskette-files.json:
 *
 *      {"disks": [path, ...], "dirs": [dir, ...], "files": {"NAME.EXT": [disk, dir, date, ...], ...}}
 *
 * where each file name's array has three numbers for each file of that name: disk, an index into "disks" (each a
 * disk's path, as the lists give it), dir, an index into "dirs" (each a directory, with "/" separators and no
 * leading "/", or "" for the root), and date, the file's date as a number (YYYYMMDD), or 0 if it's unknown.
 *
 * "discs" reads the directories of every disc in the lists of machines/pcx86/discs.json (an ISO 9660 or High Sierra
 * image read with Range requests, or a folder of 32K chunk files), and writes disks/indexes/cdrom-files.json, which
 * has the "disks" but whose "@shards" ("cdrom-files/") names the folder of its "dirs" and "files", one file per first
 * character of a file name ("A.json" through "Z.json", "0.json" through "9.json", and "_.json" for any other character).  Each
 * disc's files are cached in the --cache folder (default tools/pc/disks/tmp-cdindex), so a run reads only discs that
 * aren't cached (at most --max of them, and only those whose names match --only), and then writes the index from
 * every cached disc; delete a disc's cache file to read it again.  To keep the index small, it has only the files
 * whose extensions are in DISC_EXTS (programs, BASIC programs, and ZIP files), and only the discs that have any.
 */

import fs from "fs";
import path from "path";
import { fileURLToPath } from "url";
import JSONLib from "../../machines/modules/v2/jsonlib.js";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const PCJS = path.resolve(ROOT, "../pcjs");
const INDEXES = path.join(ROOT, "disks/indexes");
const DISC_EXTS = /\.(EXE|COM|BAS|ZIP)$/i;

let args = {};
for (let arg of process.argv.slice(2)) {
    let m = arg.match(/^--([a-z]+)(?:=(.*))?$/);
    if (m) args[m[1]] = m[2] ?? true; else args._ = arg;
}
const CACHE = path.resolve(args.cache || path.join(ROOT, "tools/pc/disks/tmp-cdindex"));

/**
 * localPath(url)
 *
 * Returns the local file for a list's or disk's server path (eg, "/disks/pcsigdisks/..." is in ../pcjs/disks).
 */
function localPath(url)
{
    let m = url.match(/^\/disks\/(current|historical|debug|release|indexes)\//);
    if (m || /^\/(machines|disks\/20)/.test(url)) return path.join(ROOT, url);
    if (url.startsWith("/disks/")) return path.join(PCJS, url);
    return null;
}

/**
 * readLists(url, select, disks)
 *
 * Adds the disks of the list at url (and of the lists it names) to disks, as DiskMenu would list them.
 */
function readLists(url, select, disks)
{
    let data = JSON.parse(fs.readFileSync(localPath(url), "utf8"));
    let menus = data['@menus'] || {};
    for (let title in menus) {
        let entry = menus[title];
        let sURL = typeof entry == "string" ? entry : entry['@menu'];
        if (!/^(\/|[a-z]+:)/i.test(sURL)) sURL = url.replace(/[^/]*$/, "") + sURL;
        if (!sURL.startsWith("/") || sURL.includes("private")) continue;
        readLists(sURL, typeof entry == "string" ? "" : entry['@select'] || "", disks);
    }
    JSONLib.parseDiskettes(disks, JSONLib.selectLibrary(data, select), "/pcx86", "", "", []);
}

/**
 * listDisks(url)
 *
 * Returns the disks of a top-level list, one per path.
 */
function listDisks(url)
{
    let disks = [], seen = new Set();
    readLists(url, "", disks);
    return disks.filter((disk) => !seen.has(disk.path) && seen.add(disk.path));
}

/**
 * addFile(table, disk, file)
 *
 * Adds a file (path and date) of disk number disk to a table of "dirs" and "files" (see makeTable()).
 */
function addFile(table, disk, file)
{
    let parts = file.path.replace(/^\/+/, "").split("/");
    let name = parts.pop().toUpperCase();
    if (!name) return;
    let dir = parts.join("/"), iDir = table.dirMap.get(dir);
    if (iDir === undefined) table.dirMap.set(dir, iDir = table.dirs.push(dir) - 1);
    let m = (file.date || "").match(/^(\d{4})-(\d\d)-(\d\d)/);
    (table.files[name] ||= []).push(disk, iDir, m ? +(m[1] + m[2] + m[3]) : 0);
}

/**
 * makeTable()
 */
function makeTable()
{
    return {dirs: [], dirMap: new Map(), files: {}};
}

/**
 * writeIndex(file, data)
 */
function writeIndex(file, data)
{
    fs.mkdirSync(path.dirname(file), {recursive: true});
    let text = JSON.stringify(data);
    fs.writeFileSync(file, text);
    return text.length;
}

/**
 * tableData(table)
 *
 * Returns a table's "dirs" and "files", with the file names sorted, and each name's files sorted by date.
 */
function tableData(table)
{
    let files = {};
    for (let name of Object.keys(table.files).sort()) {
        let a = table.files[name], triples = [];
        for (let i = 0; i < a.length; i += 3) triples.push(a.slice(i, i + 3));
        triples.sort((x, y) => x[2] - y[2] || x[0] - y[0]);
        files[name] = triples.flat();
    }
    return {dirs: table.dirs, files};
}

/**
 * indexDiskettes()
 */
function indexDiskettes()
{
    let disks = listDisks("/machines/pcx86/diskettes.json");
    let paths = [], table = makeTable(), missing = 0, entries = 0;
    for (let disk of disks) {
        let file = localPath(disk.path);
        if (!file || !file.endsWith(".json") || !fs.existsSync(file)) {
            missing++;
            continue;
        }
        let fileTable;
        try {
            fileTable = JSON.parse(fs.readFileSync(file, "utf8"))['fileTable'];
        } catch (err) {
            console.error(disk.path + ": " + err.message);
        }
        if (!fileTable) {
            missing++;
            continue;
        }
        let iDisk = paths.length;
        paths.push(disk.path);
        for (let entry of fileTable) {
            let attr = parseInt(entry.attr, 16) || 0;
            if (attr & 0x18) continue;                  // skip directories and volume labels
            addFile(table, iDisk, entry);
            entries++;
        }
    }
    let size = writeIndex(path.join(INDEXES, "diskette-files.json"), {disks: paths, ...tableData(table)});
    console.log("%d diskettes (%d without file tables), %d names, %d files, %s bytes",
        paths.length, missing, Object.keys(table.files).length, entries, size.toLocaleString());
}

/**
 * request(url, options)
 *
 * fetch() with a few retries, since archive.org sometimes stalls or refuses a burst of requests.
 */
async function request(url, options = {})
{
    for (let tries = 1; ; tries++) {
        try {
            let response = await fetch(url, {...options, signal: AbortSignal.timeout(120000)});
            if (response.status < 500 && response.status != 429) return response;
            if (response.body) await response.body.cancel();
            throw new Error("status " + response.status);
        } catch (err) {
            if (tries >= 4) throw err;
            await new Promise((resolve) => setTimeout(resolve, 3000 * tries));
        }
    }
}

/**
 * discURL(diskPath)
 *
 * Returns the URL to read a disc from (an "ia:id/file" path, which the lists give already encoded, is read from
 * archive.org directly).
 */
function discURL(diskPath)
{
    return diskPath.replace(/^ia:/, "https://archive.org/download/");
}

/**
 * makeReader(diskPath)
 *
 * Returns an async read(offset, length) function for a disc: an image is read with Range requests, and a folder
 * of chunk files a chunk at a time.
 */
function makeReader(diskPath)
{
    let url = discURL(diskPath);
    if (/\.(iso|cdr|img)$/i.test(diskPath)) {
        return async function(offset, length) {
            let response = await request(url, {headers: {Range: "bytes=" + offset + "-" + (offset + length - 1)}});
            if (response.status != 206) {
                if (response.body) await response.body.cancel();
                throw new Error("no Range support (status " + response.status + ")");
            }
            return Buffer.from(await response.arrayBuffer());
        };
    }
    let chunks = new Map();
    return async function(offset, length) {
        let parts = [];
        for (let i = Math.floor(offset / 32768); i * 32768 < offset + length; i++) {
            if (!chunks.has(i)) {
                let response = await request(url + "/x" + String(i).padStart(5, "0"));
                if (!response.ok) throw new Error("chunk " + i + " status " + response.status);
                chunks.set(i, Buffer.from(await response.arrayBuffer()));
            }
            parts.push(chunks.get(i));
        }
        let start = offset % 32768;
        return Buffer.concat(parts).subarray(start, start + length);
    };
}

/**
 * readDisc(diskPath)
 *
 * Returns the files of an ISO 9660 or High Sierra disc, each [path, size, date] (cached as is), reading each level of its
 * directory tree with as few requests as possible (nearby directories are read together).
 */
async function readDisc(diskPath)
{
    let read = makeReader(diskPath);
    let pvd = await read(32768, 2048);
    let hs = 0;
    if (pvd[0] == 1 && pvd.toString("latin1", 1, 6) == "CD001") {
        hs = 0;
    } else if (pvd[8] == 1 && pvd.toString("latin1", 9, 14) == "CDROM") {
        hs = 8;
    } else {
        throw new Error("no ISO 9660 or High Sierra volume descriptor");
    }
    let blkSize = pvd.readUInt16LE(128 + hs);
    if (blkSize != 512 && blkSize != 1024 && blkSize != 2048) throw new Error("block size " + blkSize);
    let root = pvd.subarray(156 + hs * 3, 156 + hs * 3 + 34);
    let files = [], level = [{dir: "", lba: root.readUInt32LE(2), len: root.readUInt32LE(10)}], seen = new Set();
    let cDirs = 0;
    while (level.length) {
        let next = [];
        level.sort((a, b) => a.lba - b.lba);
        for (let i = 0; i < level.length;) {
            /**
             * Read a run of directories whose extents are within 64K of each other (and at most 1Mb in all).
             */
            let start = level[i].lba * blkSize, end = start + level[i].len, j = i + 1;
            while (j < level.length) {
                let s = level[j].lba * blkSize, e = s + level[j].len;
                if (s - end > 65536 || Math.max(e, end) - start > 1048576) break;
                end = Math.max(end, e);
                j++;
            }
            let data = await read(start, end - start);
            for (; i < j; i++) {
                let d = level[i], off = d.lba * blkSize - start;
                let extent = data.subarray(off, off + d.len);
                for (let p = 0; p < extent.length;) {
                    let len = extent[p];
                    if (!len) {
                        p = (Math.floor(p / 2048) + 1) * 2048;
                        continue;
                    }
                    if (p + 33 > extent.length) break;
                    let lba = extent.readUInt32LE(p + 2), size = extent.readUInt32LE(p + 10);
                    let flags = extent[p + (hs ? 24 : 25)], nameLen = extent[p + 32];
                    let name = extent.toString("latin1", p + 33, p + 33 + nameLen);
                    let y = 1900 + extent[p + 18], m = extent[p + 19], dd = extent[p + 20];
                    p += len;
                    if (nameLen == 1 && name.charCodeAt(0) < 2) continue;
                    name = name.replace(/;\d*$/, "").replace(/\.$/, "");
                    let sub = d.dir ? d.dir + "/" + name : name;
                    if (flags & 2) {
                        if (!seen.has(lba) && ++cDirs < 50000) {
                            seen.add(lba);
                            next.push({dir: sub, lba, len: size});
                        }
                    } else {
                        let date = m >= 1 && m <= 12 && dd >= 1 && dd <= 31 ?
                            y + "-" + String(m).padStart(2, "0") + "-" + String(dd).padStart(2, "0") : "";
                        files.push([sub, size, date]);
                    }
                }
            }
        }
        level = next;
    }
    return files;
}

/**
 * cacheFile(diskPath)
 */
function cacheFile(diskPath)
{
    return path.join(CACHE, diskPath.replace(/^[a-z]+:\/*/i, "").replace(/[^A-Za-z0-9._-]+/g, "_") + ".json");
}

/**
 * indexDiscs()
 */
async function indexDiscs()
{
    let discs = listDisks("/machines/pcx86/discs.json");
    let only = args.only ? new RegExp(args.only, "i") : null;
    let todo = discs.filter((disc) => !fs.existsSync(cacheFile(disc.path)) && (!only || only.test(disc.name)));
    if (args.max) todo = todo.slice(0, +args.max);
    fs.mkdirSync(CACHE, {recursive: true});
    let next = 0, done = 0;
    let worker = async () => {
        while (next < todo.length) {
            let disc = todo[next++], result;
            let t = Date.now();
            try {
                result = {files: await readDisc(disc.path)};
            } catch (err) {
                result = {error: err.message};
            }
            fs.writeFileSync(cacheFile(disc.path), JSON.stringify(result));
            console.error("%d/%d %s: %s (%ds)", ++done, todo.length, disc.name,
                result.error || result.files.length + " files", Math.round((Date.now() - t) / 1000));
        }
    };
    await Promise.all(Array.from({length: +args.parallel || 4}, worker));
    let paths = [], shards = {}, entries = 0, errors = 0;
    for (let disc of discs) {
        let file = cacheFile(disc.path);
        if (!fs.existsSync(file)) continue;
        let result = JSON.parse(fs.readFileSync(file, "utf8"));
        if (!result.files) {
            errors++;
            continue;
        }
        let iDisk = paths.length;
        for (let [p, size, date] of result.files) {
            let name = p.replace(/^.*\//, "");
            if (!DISC_EXTS.test(name)) continue;
            if (paths.length == iDisk) paths.push(disc.path);
            let key = /^[A-Z0-9]/i.test(name) ? name[0].toUpperCase() : "_";
            addFile(shards[key] ||= makeTable(), iDisk, {path: p, date});
            entries++;
        }
    }
    let total = writeIndex(path.join(INDEXES, "cdrom-files.json"), {disks: paths, "@shards": "cdrom-files/"});
    let dir = path.join(INDEXES, "cdrom-files");
    if (fs.existsSync(dir)) {
        for (let f of fs.readdirSync(dir)) if (f.endsWith(".json")) fs.unlinkSync(path.join(dir, f));
    }
    let largest = 0;
    for (let key of Object.keys(shards).sort()) {
        let size = writeIndex(path.join(dir, key + ".json"), tableData(shards[key]));
        largest = Math.max(largest, size);
        total += size;
    }
    console.log("%d of %d discs indexed (%d unreadable), %d files, %s bytes (largest shard %s)",
        paths.length, discs.length, errors, entries, total.toLocaleString(), largest.toLocaleString());
}

if (args._ == "diskettes") {
    indexDiskettes();
} else if (args._ == "discs") {
    await indexDiscs();
} else {
    console.error("usage: node tools/misc/diskindex.js diskettes | discs [--cache=folder] [--max=n] [--only=regex] [--parallel=n]");
    process.exit(1);
}
